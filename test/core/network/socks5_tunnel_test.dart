import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/network/proxy_http_client.dart';
import 'package:player/core/network/proxy_settings.dart';
import 'package:player/core/network/socks5_local_proxy.dart';
import 'package:player/core/network/socks5_tunnel.dart';

/// Минимальный SOCKS5-сервер для тестов: приветствие, опциональная
/// RFC 1929-аутентификация, CONNECT и режим эха/фиксированного HTTP-ответа.
class _Socks5TestServer {
  _Socks5TestServer({
    this.requireAuth = false,
    this.username = 'user',
    this.password = 'pass',
    this.replyCode = 0,
    this.echo = false,
    this.httpResponse,
    this.relay = false,
  });

  final bool requireAuth;
  final String username;
  final String password;
  final int replyCode;
  final bool echo;
  final String? httpResponse;
  final bool relay;

  late final ServerSocket _server;
  final List<({String host, int port})> connects = [];
  final List<String> authenticatedUsers = [];

  int get port => _server.port;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> stop() => _server.close();

  void _handle(Socket socket) {
    final reader = _TestReader(socket);
    unawaited(() async {
      try {
        final greeting = await reader.read(2);
        if (greeting[0] != 0x05) throw StateError('bad greeting version');
        final methods = await reader.read(greeting[1]);

        if (requireAuth && methods.contains(0x02)) {
          socket.add(const [0x05, 0x02]);
          await socket.flush();
          final authHead = await reader.read(2);
          if (authHead[0] != 0x01) throw StateError('bad auth version');
          final user = utf8.decode(await reader.read(authHead[1]));
          final passLength = (await reader.read(1))[0];
          final pass = utf8.decode(await reader.read(passLength));
          authenticatedUsers.add(user);
          if (user != username || pass != password) {
            socket.add(const [0x01, 0x01]);
            await socket.flush();
            await socket.close();
            return;
          }
          socket.add(const [0x01, 0x00]);
          await socket.flush();
        } else {
          socket.add(const [0x05, 0x00]);
          await socket.flush();
        }

        final head = await reader.read(4);
        if (head[0] != 0x05 || head[1] != 0x01) {
          throw StateError('bad CONNECT');
        }
        final atyp = head[3];
        late final String host;
        switch (atyp) {
          case 0x01:
            host = InternetAddress.fromRawAddress(await reader.read(4)).address;
          case 0x03:
            final length = (await reader.read(1))[0];
            host = utf8.decode(await reader.read(length));
          case 0x04:
            host = InternetAddress.fromRawAddress(
              await reader.read(16),
            ).address;
          default:
            throw StateError('bad address type $atyp');
        }
        final portBytes = await reader.read(2);
        final targetPort = (portBytes[0] << 8) | portBytes[1];
        connects.add((host: host, port: targetPort));

        if (replyCode != 0) {
          socket.add([0x05, replyCode, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
          await socket.flush();
          await socket.close();
          return;
        }

        if (relay) {
          final upstream = await Socket.connect(host, targetPort);
          socket.add(const [0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 0]);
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

        socket.add(const [0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 0]);
        await socket.flush();

        if (httpResponse != null) {
          // Ждём HTTP-запрос и отвечаем фиксированным ответом.
          await reader.readAvailable();
          socket.write(httpResponse);
          await socket.flush();
          await socket.close();
          return;
        }

        if (echo) {
          while (true) {
            final chunk = await reader.readAvailable();
            socket.add(chunk);
            await socket.flush();
          }
        }
      } catch (_) {
        socket.destroy();
      }
    }());
  }
}

class _TestReader {
  _TestReader(Socket socket) : _queue = StreamQueue<Uint8List>(socket);

  final StreamQueue<Uint8List> _queue;
  final List<int> _pending = [];

  Future<Uint8List> read(int count) async {
    while (_pending.length < count) {
      if (!await _queue.hasNext) throw StateError('connection closed');
      _pending.addAll(await _queue.next);
    }
    final out = Uint8List.fromList(_pending.sublist(0, count));
    _pending.removeRange(0, count);
    return out;
  }

  Future<Uint8List> readAvailable() async {
    if (_pending.isNotEmpty) {
      final out = Uint8List.fromList(_pending);
      _pending.clear();
      return out;
    }
    if (!await _queue.hasNext) throw StateError('connection closed');
    return _queue.next;
  }

  Stream<Uint8List> get remaining async* {
    if (_pending.isNotEmpty) {
      yield Uint8List.fromList(_pending);
      _pending.clear();
    }
    yield* _queue.rest;
  }
}

ProxySettings _socks({
  String host = '127.0.0.1',
  int port = 1080,
  String username = '',
  String password = '',
}) => ProxySettings(
  type: ProxyType.socks5,
  host: host,
  port: port,
  username: username,
  password: password,
);

void main() {
  test('SOCKS5 no-auth handshake, CONNECT target and byte handoff', () async {
    final server = _Socks5TestServer(echo: true);
    await server.start();
    addTearDown(server.stop);

    final tunnel = await connectSocks5Tunnel(
      _socks(port: server.port),
      Uri.parse('http://api.example.test:8080/search?q=1'),
    );
    addTearDown(tunnel.destroy);

    expect(server.connects, [(host: 'api.example.test', port: 8080)]);

    tunnel.socket.add(utf8.encode('ping'));
    final reply = await tunnel.input.first;
    expect(utf8.decode(reply), 'ping');
  });

  test('SOCKS5 username/password authentication', () async {
    final server = _Socks5TestServer(
      requireAuth: true,
      username: 'alice',
      password: 's3cret',
      echo: true,
    );
    await server.start();
    addTearDown(server.stop);

    final tunnel = await connectSocks5Tunnel(
      _socks(port: server.port, username: 'alice', password: 's3cret'),
      Uri.parse('https://i1.sndcdn.com/art.jpg'),
    );
    addTearDown(tunnel.destroy);

    expect(server.authenticatedUsers, ['alice']);
    expect(server.connects, [(host: 'i1.sndcdn.com', port: 443)]);
  });

  test('SOCKS5 rejects wrong credentials', () async {
    final server = _Socks5TestServer(
      requireAuth: true,
      username: 'alice',
      password: 's3cret',
    );
    await server.start();
    addTearDown(server.stop);

    await expectLater(
      connectSocks5Tunnel(
        _socks(port: server.port, username: 'alice', password: 'wrong'),
        Uri.parse('http://example.test/'),
      ),
      throwsA(
        isA<Socks5Exception>().having(
          (e) => e.message,
          'message',
          contains('username or password'),
        ),
      ),
    );
  });

  test('SOCKS5 surfaces the CONNECT reply code', () async {
    final server = _Socks5TestServer(replyCode: 0x05);
    await server.start();
    addTearDown(server.stop);

    await expectLater(
      connectSocks5Tunnel(
        _socks(port: server.port),
        Uri.parse('http://example.test/'),
      ),
      throwsA(
        isA<Socks5Exception>().having(
          (e) => e.message,
          'message',
          contains('refused'),
        ),
      ),
    );
  });

  test('SOCKS5 handshake times out on a silent proxy', () async {
    final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = <Socket>[];
    raw.listen(accepted.add);
    addTearDown(() async {
      for (final socket in accepted) {
        socket.destroy();
      }
      await raw.close();
    });

    await expectLater(
      connectSocks5Tunnel(
        _socks(port: raw.port),
        Uri.parse('http://example.test/'),
        timeout: const Duration(milliseconds: 250),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('Dio request goes through the SOCKS5 tunnel end to end', () async {
    final server = _Socks5TestServer(
      httpResponse:
          'HTTP/1.1 200 OK\r\n'
          'Content-Type: text/plain\r\n'
          'Content-Length: 5\r\n'
          'Connection: close\r\n'
          '\r\n'
          'hello',
    );
    await server.start();
    addTearDown(server.stop);

    final settings = _socks(port: server.port);
    await Socks5LocalProxy.instance.start(settings);
    addTearDown(() => Socks5LocalProxy.instance.stop());

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 3),
      ),
    );
    dio.httpClientAdapter = createProxyHttpClientAdapter(settings);
    addTearDown(() => dio.close(force: true));

    final response = await dio.get<String>('http://api.example.test/hello');

    expect(response.statusCode, 200);
    expect(response.data, 'hello');
    expect(server.connects, [(host: 'api.example.test', port: 80)]);
  });

  test('HTTPS through SOCKS5 local proxy and real TLS', () async {
    final server = _Socks5TestServer(relay: true);
    await server.start();
    addTearDown(server.stop);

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

    final settings = _socks(port: server.port);
    await Socks5LocalProxy.instance.start(settings);
    addTearDown(() => Socks5LocalProxy.instance.stop());

    final client = createProxiedHttpClient(settings);
    client.badCertificateCallback = (_, _, _) => true;
    addTearDown(() => client.close(force: true));

    final request = await client.getUrl(
      Uri(scheme: 'https', host: 'localhost', port: tls.port, path: '/'),
    );
    final response = await request.close();
    final body = await utf8.decodeStream(response);

    expect(response.statusCode, 200);
    expect(body, 'secure-ok');
    expect(server.connects, [(host: 'localhost', port: tls.port)]);
  });
}
