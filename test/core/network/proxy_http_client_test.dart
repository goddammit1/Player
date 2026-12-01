import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/network/proxy_http_client.dart';
import 'package:player/core/network/proxy_settings.dart';
import 'package:player/core/network/socks5_local_proxy.dart';

class _HttpProxyStub {
  _HttpProxyStub({this.requireAuth = false, this.relay = false});

  final bool requireAuth;
  final bool relay;
  late final ServerSocket _server;
  final List<String> requestLines = [];
  final List<String?> proxyAuth = [];

  int get port => _server.port;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> stop() => _server.close();

  void _handle(Socket socket) {
    final reader = _HeaderReader(socket);
    unawaited(() async {
      try {
        final text = await reader.readHeader();
        if (text == null) {
          socket.destroy();
          return;
        }
        final lines = text.split('\r\n');
        requestLines.add(lines.first);
        String? auth;
        for (final line in lines) {
          if (line.toLowerCase().startsWith('proxy-authorization:')) {
            auth = line.substring(line.indexOf(':') + 1).trim();
          }
        }
        proxyAuth.add(auth);

        if (requireAuth &&
            auth != 'Basic ${base64Encode(utf8.encode('alice:s3cret'))}') {
          socket.write(
            'HTTP/1.1 407 Proxy Authentication Required\r\n'
            'Proxy-Authenticate: Basic realm="test"\r\n'
            'Content-Length: 0\r\n'
            'Connection: close\r\n'
            '\r\n',
          );
          await socket.flush();
          await socket.close();
          return;
        }

        if (relay) {
          final parts = lines.first.split(' ');
          if (parts.length < 2 || parts[0] != 'CONNECT') {
            socket.write('HTTP/1.1 405 Method Not Allowed\r\n\r\n');
            await socket.flush();
            await socket.close();
            return;
          }
          final authority = parts[1];
          final colon = authority.lastIndexOf(':');
          final host = authority.substring(0, colon);
          final port = int.parse(authority.substring(colon + 1));
          final upstream = await Socket.connect(host, port);
          socket.write('HTTP/1.1 200 Connection Established\r\n\r\n');
          await socket.flush();
          reader.remaining.listen(
            upstream.add,
            onDone: () => upstream.close().ignore(),
            onError: (_) => upstream.destroy(),
          );
          upstream.listen(
            socket.add,
            onDone: () => socket.close().ignore(),
            onError: (_) => socket.destroy(),
          );
          return;
        }

        socket.write(
          'HTTP/1.1 200 OK\r\n'
          'Content-Type: text/plain\r\n'
          'Content-Length: 2\r\n'
          'Connection: close\r\n'
          '\r\n'
          'ok',
        );
        await socket.flush();
        await socket.close();
      } catch (_) {
        socket.destroy();
      }
    }());
  }
}

class _HeaderReader {
  _HeaderReader(Socket socket) : _queue = StreamQueue<Uint8List>(socket);

  final StreamQueue<Uint8List> _queue;
  final List<int> _pending = [];

  Future<String?> readHeader() async {
    final header = <int>[];
    while (true) {
      if (!await _queue.hasNext) return null;
      final chunk = await _queue.next;
      header.addAll(chunk);
      final end = _headerEnd(header);
      if (end != -1) {
        _pending.addAll(header.sublist(end));
        return latin1.decode(header.sublist(0, end));
      }
      if (header.length > 64 * 1024) return null;
    }
  }

  Stream<Uint8List> get remaining async* {
    if (_pending.isNotEmpty) {
      yield Uint8List.fromList(_pending);
      _pending.clear();
    }
    yield* _queue.rest;
  }

  static int _headerEnd(List<int> bytes) {
    for (var i = 0; i + 3 < bytes.length; i++) {
      if (bytes[i] == 13 &&
          bytes[i + 1] == 10 &&
          bytes[i + 2] == 13 &&
          bytes[i + 3] == 10) {
        return i + 4;
      }
    }
    return -1;
  }
}

Dio _dioThrough(ProxySettings settings, {HttpClient? client}) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 3),
    ),
  );
  if (client == null) {
    dio.httpClientAdapter = createProxyHttpClientAdapter(settings);
  } else {
    dio.httpClientAdapter = IOHttpClientAdapter(createHttpClient: () => client);
  }
  return dio;
}

void main() {
  test(
    'HTTP proxy receives absolute-form request and returns the body',
    () async {
      final proxy = _HttpProxyStub();
      await proxy.start();
      addTearDown(proxy.stop);

      final dio = _dioThrough(
        ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: proxy.port,
        ),
      );
      addTearDown(() => dio.close(force: true));

      final response = await dio.get<String>(
        'http://api.example.test/path?q=1',
      );

      expect(response.statusCode, 200);
      expect(response.data, 'ok');
      expect(proxy.requestLines, [
        'GET http://api.example.test/path?q=1 HTTP/1.1',
      ]);
      expect(proxy.proxyAuth, [null]);
    },
  );

  test('HTTP proxy authenticates with Basic credentials', () async {
    final proxy = _HttpProxyStub(requireAuth: true);
    await proxy.start();
    addTearDown(proxy.stop);

    final dio = _dioThrough(
      ProxySettings(
        type: ProxyType.http,
        host: '127.0.0.1',
        port: proxy.port,
        username: 'alice',
        password: 's3cret',
      ),
    );
    addTearDown(() => dio.close(force: true));

    final response = await dio.get<String>('http://api.example.test/');

    expect(response.statusCode, 200);
    expect(response.data, 'ok');
    expect(
      proxy.proxyAuth.single,
      'Basic ${base64Encode(utf8.encode('alice:s3cret'))}',
    );
  });

  test('HTTPS through HTTP CONNECT with Basic auth reaches real TLS', () async {
    final proxy = _HttpProxyStub(requireAuth: true, relay: true);
    await proxy.start();
    addTearDown(proxy.stop);

    final context = SecurityContext()
      ..useCertificateChain('test/core/network/fixtures/localhost-cert.pem')
      ..usePrivateKey('test/core/network/fixtures/localhost-key.pem');
    final tls = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    tls.listen((request) async {
      request.response
        ..headers.contentType = ContentType.text
        ..write('secure-ok');
      await request.response.close();
    });
    addTearDown(tls.close);

    final settings = ProxySettings(
      type: ProxyType.http,
      host: '127.0.0.1',
      port: proxy.port,
      username: 'alice',
      password: 's3cret',
    );
    final client = createProxiedHttpClient(settings)
      ..badCertificateCallback = (_, _, _) => true;

    final dio = _dioThrough(settings, client: client);
    addTearDown(() => dio.close(force: true));

    final response = await dio.get<String>('https://localhost:${tls.port}/');

    expect(response.statusCode, 200);
    expect(response.data, 'secure-ok');
    expect(proxy.requestLines.single, startsWith('CONNECT localhost:'));
    expect(
      proxy.proxyAuth.single,
      'Basic ${base64Encode(utf8.encode('alice:s3cret'))}',
    );
  });

  test('proxy tunnel status is recovered from HttpException', () {
    expect(
      proxyTunnelStatus(
        HttpException(
          'Proxy failed to establish tunnel (407 Proxy Authentication Required)',
        ),
      ),
      407,
    );
    expect(proxyTunnelStatus(Exception('nope')), isNull);
  });

  test(
    'HTTP proxy CONNECT probe reports 407 and accepts credentials',
    () async {
      final proxy = _HttpProxyStub(requireAuth: true);
      await proxy.start();
      addTearDown(proxy.stop);

      ProxySettings profile({String username = '', String password = ''}) =>
          ProxySettings(
            type: ProxyType.http,
            host: '127.0.0.1',
            port: proxy.port,
            username: username,
            password: password,
          );

      expect(
        await probeHttpProxyConnect(profile(), host: 'localhost', port: 443),
        407,
      );
      expect(
        await probeHttpProxyConnect(
          profile(username: 'alice', password: 's3cret'),
          host: 'localhost',
          port: 443,
        ),
        200,
      );
      expect(
        await probeHttpProxyConnect(
          profile(username: 'alice', password: 'wrong'),
          host: 'localhost',
          port: 443,
        ),
        407,
      );
    },
  );

  test('a 407 CONNECT rejection keeps its proxy status', () async {
    final proxy = _HttpProxyStub(requireAuth: true, relay: true);
    await proxy.start();
    addTearDown(proxy.stop);

    final context = SecurityContext()
      ..useCertificateChain('test/core/network/fixtures/localhost-cert.pem')
      ..usePrivateKey('test/core/network/fixtures/localhost-key.pem');
    final tls = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    tls.listen((request) async {
      request.response
        ..headers.contentType = ContentType.text
        ..write('unreachable');
      await request.response.close();
    });
    addTearDown(tls.close);

    final settings = ProxySettings(
      type: ProxyType.http,
      host: '127.0.0.1',
      port: proxy.port,
    );
    final client = createProxiedHttpClient(settings)
      ..badCertificateCallback = (_, _, _) => true;
    final dio = _dioThrough(settings, client: client);
    addTearDown(() => dio.close(force: true));

    try {
      await dio.get<String>('https://localhost:${tls.port}/');
      fail('expected the proxy to reject CONNECT');
    } on DioException catch (e) {
      // Dart не создаёт Response для отказа CONNECT; код 407 есть только
      // в тексте HttpException.
      expect(proxyTunnelStatus(e), 407);
    }
  });

  test('SOCKS5 generation changes only when the loopback restarts', () async {
    const first = ProxySettings(
      type: ProxyType.socks5,
      host: '127.0.0.1',
      port: 1080,
    );
    const other = ProxySettings(
      type: ProxyType.socks5,
      host: '127.0.0.1',
      port: 1081,
    );
    addTearDown(Socks5LocalProxy.instance.stop);

    await prepareProxyTransport(first);
    final generation = proxyTransportGeneration;
    // Повторный loadAndApply с тем же профилем переиспользует сервер.
    await prepareProxyTransport(first);
    expect(proxyTransportGeneration, generation);

    // Смена профиля и возврат перезапускают loopback.
    await prepareProxyTransport(other);
    await prepareProxyTransport(first);
    expect(proxyTransportGeneration, generation + 2);
  });
}
