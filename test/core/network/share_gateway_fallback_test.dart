import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/network/share_gateway_fallback.dart';

const _gateway = 'https://d5ddedalnmnbd6i38e3c.sk0vql13.apigw.yandexcloud.net';
const _worker = 'https://player-share-server.player-share-server.workers.dev';
const _path = '/api/genius/search';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.firstResult, {this.fallbackResult});

  final Future<ResponseBody> Function(RequestOptions) firstResult;
  final Future<ResponseBody> Function(RequestOptions)? fallbackResult;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requests.length == 1) return firstResult(options);
    if (fallbackResult case final fallback?) return fallback(options);
    return ResponseBody.fromString('worker', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Dio dio;

  setUp(() => dio = Dio());
  tearDown(() => dio.close(force: true));

  _RecordingAdapter configure(
    Future<ResponseBody> Function(RequestOptions) response,
  ) {
    final adapter = _RecordingAdapter(response);
    dio.httpClientAdapter = adapter;
    return adapter;
  }

  for (final status in [500, 502, 503, 504]) {
    test('HTTP $status on the gateway preserves options on fallback', () async {
      final adapter = configure(
        (_) async => ResponseBody.fromString('error', status),
      );

      final response = await getWithShareGatewayFallback<String>(
        dio,
        '$_gateway$_path',
        queryParameters: {'q': 'a + b & c', 'page': 2},
        options: Options(
          responseType: ResponseType.plain,
          headers: {'X-Client-Test': 'present'},
          receiveTimeout: const Duration(seconds: 3),
          extra: {'source': 'lyrics'},
          // Test both returned HTTP errors and thrown badResponse exceptions.
          validateStatus: status == 500 ? (_) => true : null,
        ),
      );

      expect(response.data, 'worker');
      expect(adapter.requests.map((request) => request.uri.origin), [
        _gateway,
        _worker,
      ]);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.uri.path, _path);
        expect(request.uri.queryParameters, {'q': 'a + b & c', 'page': '2'});
        expect(request.headers['X-Client-Test'], 'present');
        expect(request.receiveTimeout, const Duration(seconds: 3));
        expect(request.extra['source'], 'lyrics');
        expect(request.responseType, ResponseType.plain);
      }
    });
  }

  test('merged private headers prevent fallback regardless of case', () async {
    dio.options.headers['AuThOrIzAtIoN'] = 'Bearer test';
    final adapter = configure(
      (_) async => ResponseBody.fromString('Unavailable', 503),
    );

    await expectLater(
      getWithShareGatewayFallback<dynamic>(
        dio,
        '$_gateway$_path',
        options: Options(headers: {'X-Client-Test': 'present'}),
      ),
      throwsA(isA<DioException>()),
    );

    expect(adapter.requests, hasLength(1));
    expect(adapter.requests.single.uri.origin, _gateway);
  });

  test('a failing Worker is attempted once without retrying again', () async {
    final adapter = _RecordingAdapter(
      (_) async => ResponseBody.fromString('Gateway unavailable', 503),
      fallbackResult: (_) async =>
          ResponseBody.fromString('Worker unavailable', 503),
    );
    dio.httpClientAdapter = adapter;

    await expectLater(
      getWithShareGatewayFallback<dynamic>(dio, '$_gateway$_path'),
      throwsA(
        isA<DioException>().having(
          (e) => e.requestOptions.uri.origin,
          'origin',
          _worker,
        ),
      ),
    );

    expect(adapter.requests.map((request) => request.uri.origin), [
      _gateway,
      _worker,
    ]);
  });

  for (final status in [400, 401, 403, 404, 429]) {
    test('HTTP $status is returned to the caller without fallback', () async {
      final adapter = configure(
        (_) async => ResponseBody.fromString('error', status),
      );

      await expectLater(
        getWithShareGatewayFallback<dynamic>(dio, '$_gateway$_path'),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            status,
          ),
        ),
      );

      expect(adapter.requests, hasLength(1));
    });
  }

  for (final type in [
    DioExceptionType.connectionError,
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
    DioExceptionType.cancel,
    DioExceptionType.badCertificate,
  ]) {
    test('handles transport result $type appropriately', () async {
      final adapter = configure(
        (request) async =>
            throw DioException(requestOptions: request, type: type),
      );
      final result = getWithShareGatewayFallback<String>(
        dio,
        '$_gateway$_path',
        options: Options(responseType: ResponseType.plain),
      );

      if (type == DioExceptionType.cancel ||
          type == DioExceptionType.badCertificate) {
        await expectLater(
          result,
          throwsA(isA<DioException>().having((e) => e.type, 'type', type)),
        );
        expect(adapter.requests, hasLength(1));
      } else {
        expect((await result).data, 'worker');
        expect(adapter.requests, hasLength(2));
        expect(adapter.requests.last.uri.origin, _worker);
      }
    });
  }

  for (final url in [
    'https://custom.example$_path',
    '$_worker$_path',
    '$_gateway/private',
    '${_gateway.replaceFirst('https:', 'http:')}$_path',
    '$_gateway:8443$_path',
  ]) {
    test(
      'no fallback outside the official gateway read routes: $url',
      () async {
        final adapter = configure(
          (_) async => ResponseBody.fromString('Unavailable', 503),
        );

        await expectLater(
          getWithShareGatewayFallback<dynamic>(dio, url),
          throwsA(isA<DioException>()),
        );

        expect(adapter.requests, hasLength(1));
      },
    );
  }
}
