import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/network/proxy_http_client.dart';
import 'package:player/core/network/proxy_settings.dart';
import 'package:player/core/network/socks5_local_proxy.dart';
import 'package:player/sources/soundcloud_source.dart';
import 'package:player/sources/source_exceptions.dart';

const _site = 'https://soundcloud.com';
const _script = 'https://soundcloud.com/assets/app-123.js';
const _apiHost = 'api-v2.soundcloud.com';
const _clientId = 'abcdefghij1234567890';

class _FakeAdapter implements HttpClientAdapter {
  int pageCalls = 0;
  int scriptCalls = 0;
  int apiCalls = 0;
  int apiStatus = 200;

  /// Статусы для последовательных API-ответов; исчерпав очередь, адаптер
  /// отвечает [apiStatus].
  final List<int> apiStatusQueue = [];
  bool serveScript = false;
  bool apiTransportError = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    if (uri.toString() == _site) {
      pageCalls++;
      return _text(
        serveScript
            ? '<script src="$_script"></script>'
            : '<html>no scripts here</html>',
      );
    }
    if (uri.toString() == _script) {
      scriptCalls++;
      return _text('client_id:"$_clientId"');
    }
    if (uri.host == _apiHost && uri.path == '/search/tracks') {
      apiCalls++;
      if (apiTransportError) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }
      final status = apiStatusQueue.isEmpty
          ? apiStatus
          : apiStatusQueue.removeAt(0);
      return _json(
        status,
        status == 200 ? {'collection': <Object>[]} : {'error': 'nope'},
      );
    }
    return _text('not found', status: 404);
  }

  static ResponseBody _text(String body, {int status = 200}) =>
      ResponseBody.fromString(
        body,
        status,
        headers: {
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        },
      );

  static ResponseBody _json(int status, Object body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  late Dio dio;
  late _FakeAdapter adapter;
  late SoundCloudSource source;

  setUp(() {
    dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 2),
        receiveTimeout: const Duration(seconds: 2),
        // Как в проде: 5xx Dio отклоняет до проверки statusCode.
        validateStatus: (code) => code != null && code < 500,
      ),
    );
    adapter = _FakeAdapter();
    dio.httpClientAdapter = adapter;
    source = SoundCloudSource(dio: dio);
  });

  tearDown(() async {
    await source.dispose();
  });

  test('a successful empty response is an empty list, not a failure', () async {
    source.setClientIdForTesting(_clientId);

    expect(await source.search('nothing'), isEmpty);
    expect(adapter.apiCalls, 1);
  });

  test('HTTP 403 becomes SourceHttpException', () async {
    source.setClientIdForTesting(_clientId);
    adapter.apiStatus = 403;

    await expectLater(
      source.search('query'),
      throwsA(
        isA<SourceHttpException>().having(
          (e) => e.statusCode,
          'statusCode',
          403,
        ),
      ),
    );
  });

  test('HTTP 5xx rejected by Dio becomes SourceHttpException', () async {
    source.setClientIdForTesting(_clientId);
    adapter.apiStatus = 503;

    await expectLater(
      source.search('query'),
      throwsA(
        isA<SourceHttpException>().having(
          (e) => e.statusCode,
          'statusCode',
          503,
        ),
      ),
    );
  });

  test('setProxy keeps the adapter for an unchanged profile', () async {
    const profile = ProxySettings(
      type: ProxyType.http,
      host: '127.0.0.1',
      port: 8080,
    );

    source.setProxy(profile);
    final first = dio.httpClientAdapter;
    source.setProxy(profile);

    // Открытие Network с тем же профилем не должно закрывать активные
    // соединения.
    expect(identical(first, dio.httpClientAdapter), isTrue);
  });

  test(
    'setProxy rebuilds the adapter after the SOCKS5 transport restarts',
    () async {
      const profile = ProxySettings(
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 1080,
      );
      await prepareProxyTransport(profile);
      addTearDown(Socks5LocalProxy.instance.stop);

      source.setProxy(profile);
      final first = dio.httpClientAdapter;
      source.setProxy(profile);
      expect(identical(first, dio.httpClientAdapter), isTrue);

      // Откат Save перезапускает loopback на новом порту: адаптер обязан
      // перейти на него, хотя профиль совпадает.
      await prepareProxyTransport(const ProxySettings.direct());
      await prepareProxyTransport(profile);
      source.setProxy(profile);
      expect(identical(first, dio.httpClientAdapter), isFalse);
    },
  );

  test('a failure after a client_id refresh keeps its HTTP status', () async {
    source.setClientIdForTesting(_clientId);
    adapter.serveScript = true;
    adapter.apiStatusQueue.addAll([401, 503]);

    await expectLater(
      source.search('query'),
      throwsA(
        isA<SourceHttpException>().having(
          (e) => e.statusCode,
          'statusCode',
          503,
        ),
      ),
    );
    expect(adapter.apiCalls, 2);
    expect(adapter.scriptCalls, 1);
  });

  test('a transport error becomes SourceUnavailableException', () async {
    source.setClientIdForTesting(_clientId);
    adapter.apiTransportError = true;

    await expectLater(
      source.search('query'),
      throwsA(isA<SourceUnavailableException>()),
    );
  });

  test(
    'client_id failure is reported and retried after the cooldown',
    () async {
      source.clientIdRetryCooldown = const Duration(seconds: 30);

      await expectLater(
        source.search('query'),
        throwsA(
          isA<SourceUnavailableException>().having(
            (e) => e.message,
            'message',
            contains('client_id'),
          ),
        ),
      );
      expect(adapter.pageCalls, 3);

      // Немедленный повтор не должен снова долбить сайт.
      await expectLater(
        source.search('query again'),
        throwsA(isA<SourceUnavailableException>()),
      );
      expect(adapter.pageCalls, 3);

      // После cooldown источник восстанавливается без перезапуска.
      source.clientIdRetryCooldown = Duration.zero;
      source.setClientIdForTesting(null);
      adapter.serveScript = true;

      expect(await source.search('recovered'), isEmpty);
      expect(adapter.pageCalls, 4);
      expect(adapter.scriptCalls, 1);
      expect(adapter.apiCalls, 1);
    },
  );
}
