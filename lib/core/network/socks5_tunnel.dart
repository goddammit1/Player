// lib/core/network/socks5_tunnel.dart
//
// SRC-03: SOCKS5-туннель.
//
// Dart HttpClient не умеет SOCKS5 (findProxy принимает только PROXY/DIRECT),
// а SecureSocket.secure требует настоящий dart:io Socket и не работает с
// обёрткой. Поэтому SOCKS5 обслуживает локальный HTTP CONNECT-прокси
// (socks5_local_proxy.dart): он делает рукопожатие:
//   1. приветствие → выбор метода аутентификации (no-auth / user+pass);
//   2. RFC 1929, если прокси требует логин и пароль;
//   3. CONNECT по RFC 1928 на целевой host:port;
//   4. остаток принятых байтов отдаётся вызывающему без потерь.
//
// Наружу отдаётся настоящий Socket и поток входящих байтов; TLS и HTTP
// остаются на штатном HttpClient.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:async/async.dart';

import 'proxy_settings.dart';

/// Ошибка SOCKS5-рукопожатия. Сообщение пригодно для диагностики, но не
/// содержит логина/пароля.
class Socks5Exception implements Exception {
  const Socks5Exception(this.message);

  final String message;

  @override
  String toString() => 'Socks5Exception: $message';
}

/// Открытый SOCKS5-туннель: реальный сокет и поток байтов от цели.
class Socks5Tunnel {
  const Socks5Tunnel(this.socket, this.input);

  final Socket socket;

  /// Байты, уже прочитанные во время рукопожатия, затем остаток сокета.
  final Stream<Uint8List> input;

  void destroy() => socket.destroy();
}

/// Подключается к [settings] (SOCKS5) и открывает туннель до [target].
Future<Socks5Tunnel> connectSocks5Tunnel(
  ProxySettings settings,
  Uri target, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  if (settings.type != ProxyType.socks5) {
    throw ArgumentError.value(settings.type, 'settings', 'not SOCKS5');
  }
  final targetHost = target.host;
  if (targetHost.isEmpty) {
    throw ArgumentError.value(target, 'target', 'host is empty');
  }
  final targetPort = target.port == 0
      ? (target.isScheme('https') ? 443 : 80)
      : target.port;

  final socket = await Socket.connect(
    settings.host,
    settings.port,
    timeout: timeout,
  );

  final queue = StreamQueue<Uint8List>(socket);
  final reader = _ByteReader(queue);
  try {
    await _handshake(settings, socket, reader, targetHost, targetPort).timeout(
      timeout,
      onTimeout: () =>
          throw TimeoutException('SOCKS5 handshake timed out', timeout),
    );
  } catch (_) {
    socket.destroy();
    rethrow;
  }

  return Socks5Tunnel(socket, _handoffStream(queue, reader.takePending()));
}

Future<void> _handshake(
  ProxySettings settings,
  Socket socket,
  _ByteReader reader,
  String targetHost,
  int targetPort,
) async {
  final useAuth = settings.hasCredentials;
  final methods = useAuth ? const [0x00, 0x02] : const [0x00];

  socket.add(<int>[0x05, methods.length, ...methods]);
  await socket.flush();

  final greeting = await reader.read(2);
  if (greeting[0] != 0x05) {
    throw const Socks5Exception('proxy did not answer with SOCKS5');
  }
  final method = greeting[1];

  if (method == 0x02) {
    if (!useAuth) {
      throw const Socks5Exception('proxy requires username/password');
    }
    await _authenticate(settings, socket, reader);
  } else if (method != 0x00) {
    throw const Socks5Exception('proxy rejected all authentication methods');
  }

  final address = _encodeTargetHost(targetHost);
  socket.add(<int>[
    0x05,
    0x01, // CONNECT
    0x00, // reserved
    address.type,
    ...address.bytes,
    (targetPort >> 8) & 0xff,
    targetPort & 0xff,
  ]);
  await socket.flush();

  final reply = await reader.read(4);
  if (reply[0] != 0x05) {
    throw const Socks5Exception('proxy replied with an unknown SOCKS version');
  }
  if (reply[1] != 0x00) {
    throw Socks5Exception(_replyMessage(reply[1]));
  }

  // BND.ADDR/BND.PORT в ответе не используются, но их нужно дочитать,
  // иначе они попадут в HTTP-поток.
  final atyp = reply[3];
  switch (atyp) {
    case 0x01:
      await reader.read(4);
      break;
    case 0x04:
      await reader.read(16);
      break;
    case 0x03:
      final length = await reader.read(1);
      await reader.read(length[0]);
      break;
    default:
      throw Socks5Exception('proxy returned unsupported address type $atyp');
  }
  await reader.read(2);
}

Future<void> _authenticate(
  ProxySettings settings,
  Socket socket,
  _ByteReader reader,
) async {
  final username = utf8.encode(settings.username);
  final password = utf8.encode(settings.password);
  if (username.length > 255 || password.length > 255) {
    throw const Socks5Exception('credentials are too long for SOCKS5');
  }
  socket.add(<int>[
    0x01,
    username.length,
    ...username,
    password.length,
    ...password,
  ]);
  await socket.flush();

  final reply = await reader.read(2);
  if (reply[0] != 0x01) {
    throw const Socks5Exception('proxy rejected username/password subprotocol');
  }
  if (reply[1] != 0x00) {
    throw const Socks5Exception('proxy rejected username or password');
  }
}

({int type, List<int> bytes}) _encodeTargetHost(String host) {
  final ip = InternetAddress.tryParse(host);
  if (ip != null) {
    if (ip.type == InternetAddressType.IPv4) {
      return (type: 0x01, bytes: ip.rawAddress);
    }
    if (ip.type == InternetAddressType.IPv6) {
      return (type: 0x04, bytes: ip.rawAddress);
    }
  }
  final encoded = utf8.encode(host);
  if (encoded.isEmpty || encoded.length > 255) {
    throw const Socks5Exception('target host is too long for SOCKS5');
  }
  return (type: 0x03, bytes: [encoded.length, ...encoded]);
}

String _replyMessage(int code) => switch (code) {
  0x01 => 'general SOCKS server failure',
  0x02 => 'connection not allowed by ruleset',
  0x03 => 'network unreachable',
  0x04 => 'host unreachable',
  0x05 => 'connection refused',
  0x06 => 'TTL expired',
  0x07 => 'command not supported',
  0x08 => 'address type not supported',
  _ => 'proxy refused the connection (code $code)',
};

/// Читает ровно N байт из [StreamQueue], сохраняя неиспользованный хвост
/// последнего события — он затем переносится в HTTP-поток.
class _ByteReader {
  _ByteReader(this._queue);

  final StreamQueue<Uint8List> _queue;
  final List<int> _pending = [];

  Future<Uint8List> read(int count) async {
    while (_pending.length < count) {
      if (!await _queue.hasNext) {
        throw const Socks5Exception(
          'proxy closed the connection mid-handshake',
        );
      }
      _pending.addAll(await _queue.next);
    }
    final out = Uint8List.fromList(_pending.sublist(0, count));
    _pending.removeRange(0, count);
    return out;
  }

  Uint8List takePending() => Uint8List.fromList(_pending);
}

Stream<Uint8List> _handoffStream(
  StreamQueue<Uint8List> queue,
  Uint8List pending,
) async* {
  if (pending.isNotEmpty) yield pending;
  yield* queue.rest;
}
