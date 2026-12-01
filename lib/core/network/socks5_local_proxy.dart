// lib/core/network/socks5_local_proxy.dart
//
// SRC-03: локальный HTTP CONNECT-прокси для SOCKS5.
//
// Зачем: Dart HttpClient умеет только HTTP-прокси, а SecureSocket.secure
// требует настоящий dart:io Socket. Локальный прокси принимает штатный
// CONNECT от HttpClient, открывает SOCKS5-туннель и перекладывает байты.
// TLS и HTTP остаются на настоящем Socket, поэтому HTTPS работает штатно.
//
// Слушает только loopback, требует случайный Basic-токен. Останавливается
// при переключении на Direct/HTTP.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:flutter/foundation.dart';

import 'proxy_settings.dart';
import 'socks5_tunnel.dart';

class Socks5LocalProxy {
  Socks5LocalProxy._();

  static final Socks5LocalProxy instance = Socks5LocalProxy._();

  static const String _username = 'player';
  static const int _maxHeaderBytes = 64 * 1024;

  ServerSocket? _server;
  ProxySettings? _settings;
  String? _token;
  int? _port;
  int _generation = 0;
  final Set<Socket> _clients = {};

  int? get port => _port;
  String? get token => _token;
  bool get isRunning => _server != null;

  /// Растёт при каждом фактическом перезапуске loopback-сервера. Адаптеры
  /// источников сравнивают её с той, для которой построен их `HttpClient`:
  /// так откат Save замечает новый порт, а повторное чтение того же профиля
  /// не закрывает активные запросы.
  int get generation => _generation;

  /// Запускает локальный прокси для [settings]. Повторный вызов с теми же
  /// настройками переиспользует сервер.
  Future<int> start(ProxySettings settings) async {
    if (_server != null && _settings == settings && _port != null) {
      return _port!;
    }
    await stop();

    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _generation++;
    _server = server;
    _settings = settings;
    _token = _newToken();
    _port = server.port;
    server.listen(_accept);
    return server.port;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _settings = null;
    _token = null;
    _port = null;

    if (server != null) {
      await server.close();
    }
    for (final client in _clients.toList(growable: false)) {
      client.destroy();
    }
    _clients.clear();
  }

  void _accept(Socket client) {
    _clients.add(client);
    unawaited(
      client.done.catchError((_) {}).whenComplete(() {
        _clients.remove(client);
      }),
    );
    unawaited(_serve(client));
  }

  Future<void> _serve(Socket client) async {
    final settings = _settings;
    final token = _token;
    if (settings == null || token == null) {
      client.destroy();
      return;
    }

    final reader = _ProxyRequestReader(client);
    try {
      final head = await reader.readHeader();
      if (head == null) {
        client.destroy();
        return;
      }
      final request = _ProxyRequest.parse(head);
      if (request == null) {
        await _respond(client, 400, 'Bad Request');
        return;
      }
      if (!request.isAuthorized(_username, token)) {
        await _respond(
          client,
          407,
          'Proxy Authentication Required',
          authenticate: true,
        );
        return;
      }

      final connectTarget = request.connectTarget;
      if (connectTarget != null) {
        final tunnel = await connectSocks5Tunnel(settings, connectTarget);
        client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
        await client.flush();
        _bridge(reader.remaining, client, tunnel);
        return;
      }

      final absoluteUri = request.absoluteUri;
      if (absoluteUri == null) {
        await _respond(client, 400, 'Bad Request');
        return;
      }
      final tunnel = await connectSocks5Tunnel(settings, absoluteUri);
      tunnel.socket.write(request.rewrittenForOrigin());
      await tunnel.socket.flush();
      _bridge(reader.remaining, client, tunnel);
    } catch (e) {
      if (kDebugMode) debugPrint('[Socks5LocalProxy] ${_safeError(e)}');
      await _respond(client, 502, 'Bad Gateway');
    }
  }

  /// Перекладывает байты между клиентом и SOCKS5-туннелем. Закрытие одной
  /// стороны закрывает запись в другую, но не рвёт чтение ответа.
  void _bridge(
    Stream<Uint8List> clientInput,
    Socket client,
    Socks5Tunnel tunnel,
  ) {
    var failed = false;
    void fail() {
      if (failed) return;
      failed = true;
      client.destroy();
      tunnel.destroy();
    }

    clientInput.listen(
      (data) {
        if (failed) return;
        tunnel.socket.add(data);
      },
      onError: (_) => fail(),
      onDone: () {
        tunnel.socket.close().ignore();
      },
      cancelOnError: true,
    );
    tunnel.input.listen(
      (data) {
        if (failed) return;
        client.add(data);
      },
      onError: (_) => fail(),
      onDone: () {
        client.close().ignore();
      },
      cancelOnError: true,
    );
  }

  Future<void> _respond(
    Socket client,
    int status,
    String reason, {
    bool authenticate = false,
  }) async {
    final body = utf8.encode(reason);
    final head = StringBuffer()
      ..write('HTTP/1.1 $status $reason\r\n')
      ..write('Content-Type: text/plain; charset=utf-8\r\n')
      ..write('Content-Length: ${body.length}\r\n')
      ..write('Connection: close\r\n');
    if (authenticate) {
      head.write('Proxy-Authenticate: Basic realm="player"\r\n');
    }
    head.write('\r\n');
    try {
      client.add(utf8.encode(head.toString()));
      client.add(body);
      await client.flush();
      await client.close();
    } catch (_) {
      // Клиент уже ушёл.
      client.destroy();
    }
  }
}

String _newToken() {
  final random = Random.secure();
  return List.generate(
    24,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

String _safeError(Object error) {
  final text = error.toString();
  return text.length > 300 ? '${text.substring(0, 300)}…' : text;
}

class _ProxyRequest {
  const _ProxyRequest({
    required this.method,
    required this.target,
    required this.version,
    required this.headerLines,
    required this.headers,
  });

  final String method;
  final String target;
  final String version;
  final List<String> headerLines;
  final Map<String, String> headers;

  static _ProxyRequest? parse(Uint8List bytes) {
    final text = latin1.decode(bytes, allowInvalid: true);
    final lines = text.split('\r\n');
    if (lines.isEmpty) return null;
    final first = lines.first.split(' ');
    if (first.length < 3) return null;
    final method = first[0].toUpperCase();
    final target = first[1];
    final version = first.sublist(2).join(' ');
    if (!version.startsWith('HTTP/')) return null;

    final headerLines = <String>[];
    final headers = <String, String>{};
    for (final line in lines.skip(1)) {
      if (line.isEmpty) continue;
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      headerLines.add(line);
      headers[line.substring(0, colon).trim().toLowerCase()] = line
          .substring(colon + 1)
          .trim();
    }
    return _ProxyRequest(
      method: method,
      target: target,
      version: version,
      headerLines: headerLines,
      headers: headers,
    );
  }

  bool isAuthorized(String username, String token) {
    final value = headers['proxy-authorization'];
    if (value == null || !value.toLowerCase().startsWith('basic ')) {
      return false;
    }
    try {
      final decoded = utf8.decode(base64Decode(value.substring(6).trim()));
      return decoded == '$username:$token';
    } catch (_) {
      return false;
    }
  }

  /// Цель CONNECT в виде [Uri] с явной схемой/портом.
  Uri? get connectTarget {
    if (method != 'CONNECT') return null;
    final parsed = _parseAuthority(target);
    if (parsed == null) return null;
    return Uri(scheme: 'tcp', host: parsed.host, port: parsed.port);
  }

  /// Абсолютный URL для обычного HTTP-запроса через прокси.
  Uri? get absoluteUri {
    if (method == 'CONNECT') return null;
    final uri = Uri.tryParse(target);
    if (uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https')) ||
        uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  /// Переписывает absolute-form в origin-form и убирает hop-by-hop заголовки
  /// локального прокси.
  String rewrittenForOrigin() {
    final uri = absoluteUri;
    if (uri == null) return '';
    final path = uri.hasQuery
        ? '${uri.path.isEmpty ? '/' : uri.path}?${uri.query}'
        : (uri.path.isEmpty ? '/' : uri.path);
    final out = StringBuffer('$method $path $version\r\n');
    for (final line in headerLines) {
      final lower = line.toLowerCase();
      if (lower.startsWith('proxy-authorization:') ||
          lower.startsWith('proxy-connection:')) {
        continue;
      }
      out.write('$line\r\n');
    }
    out.write('\r\n');
    return out.toString();
  }
}

({String host, int port})? _parseAuthority(String value) {
  String host;
  String portText;
  if (value.startsWith('[')) {
    final close = value.indexOf(']');
    if (close == -1) return null;
    host = value.substring(1, close);
    if (close + 1 >= value.length || value[close + 1] != ':') return null;
    portText = value.substring(close + 2);
  } else {
    final colon = value.lastIndexOf(':');
    if (colon <= 0) return null;
    host = value.substring(0, colon);
    portText = value.substring(colon + 1);
  }
  final port = int.tryParse(portText);
  if (host.isEmpty || port == null || port < 1 || port > 65535) return null;
  return (host: host, port: port);
}

/// Читает заголовки запроса, сохраняя байты после `\r\n\r\n` для туннеля.
class _ProxyRequestReader {
  _ProxyRequestReader(Socket socket) : _queue = StreamQueue<Uint8List>(socket);

  final StreamQueue<Uint8List> _queue;
  final BytesBuilder _header = BytesBuilder(copy: false);
  Uint8List? _pending;

  Future<Uint8List?> readHeader() async {
    while (true) {
      if (!await _queue.hasNext) return null;
      _header.add(await _queue.next);
      final bytes = _header.toBytes();
      final end = _headerEnd(bytes);
      if (end != -1) {
        _pending = Uint8List.fromList(bytes.sublist(end));
        return Uint8List.fromList(bytes.sublist(0, end));
      }
      if (bytes.length > Socks5LocalProxy._maxHeaderBytes) {
        throw const HttpException('proxy request headers too large');
      }
    }
  }

  /// Оставшееся тело запроса/туннельные байты.
  Stream<Uint8List> get remaining async* {
    final pending = _pending;
    if (pending != null && pending.isNotEmpty) yield pending;
    yield* _queue.rest;
  }

  static int _headerEnd(Uint8List bytes) {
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
