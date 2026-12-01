// lib/core/network/proxy_http_client.dart
//
// SRC-03: единая точка создания HttpClient/Dio-адаптера с прокси.
// HTTP-прокси настраивается через HttpClient.findProxy. Для SOCKS5
// используется локальный HTTP CONNECT-прокси (socks5_local_proxy.dart):
// так HTTPS идёт через настоящий Socket и штатный TLS Dart.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'proxy_settings.dart';
import 'socks5_local_proxy.dart';

/// Готовит транспорт для [settings]. Для SOCKS5 поднимает локальный
/// прокси; для Direct/HTTP останавливает его. Должен вызываться до
/// создания адаптеров.
Future<void> prepareProxyTransport(ProxySettings settings) async {
  if (settings.type == ProxyType.socks5) {
    await Socks5LocalProxy.instance.start(settings);
  } else {
    await Socks5LocalProxy.instance.stop();
  }
}

/// Версия локального SOCKS5-транспорта. Меняется при перезапуске
/// loopback-прокси (например, после отката Save), даже если профиль тот же.
/// Источники пересоздают адаптер при смене версии; при том же профиле и той
/// же версии активный `HttpClient` сохраняется.
int get proxyTransportGeneration => Socks5LocalProxy.instance.generation;

/// Достаёт HTTP-код отказа CONNECT-прокси из ошибки. Dart не создаёт
/// `Response` и бросает `HttpException("Proxy failed to establish tunnel
/// (407 Proxy Authentication Required)")`; Dio кладёт её в `error`.
int? proxyTunnelStatus(Object? error) {
  if (error == null) return null;
  if (error is DioException) {
    return proxyTunnelStatus(error.error) ?? proxyTunnelStatus(error.message);
  }
  final text = error is HttpException ? error.message : error.toString();
  final match = RegExp(
    r'proxy failed to establish tunnel\s*\((\d{3})',
    caseSensitive: false,
  ).firstMatch(text);
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// Проверяет CONNECT через HTTP-прокси и возвращает код ответа прокси.
/// `null` — соединение не установлено или ответ не разобран.
///
/// Нужен Check: dart:io при неверных credentials повторяет CONNECT до
/// connectTimeout и теряет исходный `407`.
Future<int?> probeHttpProxyConnect(
  ProxySettings settings, {
  required String host,
  required int port,
  Duration timeout = const Duration(seconds: 4),
}) async {
  if (settings.type != ProxyType.http) return null;
  Socket? socket;
  try {
    socket = await Socket.connect(
      settings.host,
      settings.port,
      timeout: timeout,
    );
    final authority = '$host:$port';
    final auth = settings.hasCredentials
        ? 'Proxy-Authorization: Basic '
              '${base64Encode(utf8.encode('${settings.username}:${settings.password}'))}\r\n'
        : '';
    socket.write(
      'CONNECT $authority HTTP/1.1\r\n'
      'Host: $authority\r\n'
      '$auth'
      '\r\n',
    );
    await socket.flush();
    final head = await _readProxyHead(socket, timeout);
    final match = RegExp(r'^HTTP/\d\.\d\s+(\d{3})').firstMatch(head);
    return match == null ? null : int.tryParse(match.group(1)!);
  } catch (_) {
    return null;
  } finally {
    socket?.destroy();
  }
}

Future<String> _readProxyHead(Socket socket, Duration timeout) async {
  final queue = StreamQueue<Uint8List>(socket);
  final bytes = <int>[];
  try {
    while (await queue.hasNext.timeout(timeout)) {
      bytes.addAll(await queue.next.timeout(timeout));
      final end = _proxyHeaderEnd(bytes);
      if (end != -1) return latin1.decode(bytes.sublist(0, end));
      if (bytes.length > 16 * 1024) return '';
    }
  } on TimeoutException {
    return '';
  } finally {
    await queue.cancel(immediate: true);
  }
  return '';
}

int _proxyHeaderEnd(List<int> bytes) {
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

/// Создаёт HttpClient, который ходит через [settings].
///
/// Для SOCKS5 [prepareProxyTransport] уже должен быть выполнен.
HttpClient createProxiedHttpClient(ProxySettings settings) {
  final client = HttpClient()..idleTimeout = const Duration(seconds: 3);

  switch (settings.type) {
    case ProxyType.direct:
      break;
    case ProxyType.http:
      client.findProxy = (_) => 'PROXY ${settings.authority}';
      if (settings.hasCredentials) {
        client.addProxyCredentials(
          settings.host,
          settings.port,
          '',
          HttpClientBasicCredentials(settings.username, settings.password),
        );
      }
    case ProxyType.socks5:
      final proxy = Socks5LocalProxy.instance;
      final port = proxy.port;
      final token = proxy.token;
      if (!proxy.isRunning || port == null || token == null) {
        throw StateError(
          'SOCKS5 local proxy is not running; call prepareProxyTransport',
        );
      }
      client.findProxy = (_) => 'PROXY 127.0.0.1:$port';
      client.addProxyCredentials(
        '127.0.0.1',
        port,
        '',
        HttpClientBasicCredentials('player', token),
      );
  }

  return client;
}

/// Dio-адаптер с теми же настройками. Direct возвращает обычный адаптер
/// (поведение платформы по умолчанию не меняется).
HttpClientAdapter createProxyHttpClientAdapter(ProxySettings settings) {
  if (settings.isDirect) return IOHttpClientAdapter();
  return IOHttpClientAdapter(
    createHttpClient: () => createProxiedHttpClient(settings),
  );
}

/// Подменяет адаптер [dio] и закрывает прежний, чтобы не оставлять
/// пул соединений со старыми настройками.
void applyProxyToDio(Dio dio, ProxySettings settings) {
  final previous = dio.httpClientAdapter;
  dio.httpClientAdapter = createProxyHttpClientAdapter(settings);
  if (previous is IOHttpClientAdapter) {
    previous.close(force: true);
  }
}
