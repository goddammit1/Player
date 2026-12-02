// lib/core/network/proxy_settings.dart
//
// SRC-03: настройки сетевого прокси для Dio-клиентов источников.
//
// Поддерживаются два типа прокси:
//  - HTTP  — CONNECT-туннель для https и absolute-form для http (Dart
//            HttpClient умеет это сам через findProxy);
//  - SOCKS5 — туннель реализован в [Socks5Tunnel] поверх connectionFactory.
//
// Пароль в JSON не попадает: он хранится отдельно в системном keystore
// (см. NetworkProxyRepository).

import 'dart:convert';
import 'dart:io';

enum ProxyType {
  direct('direct', 'Direct'),
  http('http', 'HTTP'),
  socks5('socks5', 'SOCKS5');

  const ProxyType(this.id, this.label);

  final String id;
  final String label;

  static ProxyType? fromId(String? id) {
    for (final type in values) {
      if (type.id == id) return type;
    }
    return null;
  }
}

enum ProxyValidationError {
  invalidHost,
  invalidPort,
  usernameMissing,
  httpUsernameColon,
  socks5PasswordMissing,
  lineBreaks,
  socks5TooLong,
}

/// Снимок настроек прокси. Неизменяемый: применяется к источникам целиком.
class ProxySettings {
  const ProxySettings({
    required this.type,
    this.host = '',
    this.port = 0,
    this.username = '',
    this.password = '',
  });

  const ProxySettings.direct()
    : type = ProxyType.direct,
      host = '',
      port = 0,
      username = '',
      password = '';

  final ProxyType type;

  /// Хост без схемы и без квадратных скобок у IPv6.
  final String host;
  final int port;
  final String username;

  /// Секрет: в settings-таблицу и бэкап не пишется.
  final String password;

  bool get isDirect => type == ProxyType.direct;
  bool get hasCredentials => username.isNotEmpty;

  /// `host:port`, с квадратными скобками для IPv6.
  String get authority {
    final h = host.contains(':') ? '[$host]' : host;
    return '$h:$port';
  }

  /// Короткое описание для UI и логов — без пароля.
  String get description {
    if (isDirect) return 'Direct connection';
    return '${type.label} · $authority';
  }

  ProxySettings copyWith({
    ProxyType? type,
    String? host,
    int? port,
    String? username,
    String? password,
  }) => ProxySettings(
    type: type ?? this.type,
    host: host ?? this.host,
    port: port ?? this.port,
    username: username ?? this.username,
    password: password ?? this.password,
  );

  /// Валидация пользовательского ввода. `null` — всё в порядке.
  /// [requirePassword] false используется при разборе сохранённого JSON:
  /// пароль там не хранится и подставляется из keystore отдельно.
  ///
  /// Текст ошибки здесь английский — это контракт слоя данных и тестов.
  /// UI берёт [validateError] и переводит его сам.
  String? validate({bool requirePassword = true}) {
    return switch (validateError(requirePassword: requirePassword)) {
      null => null,
      ProxyValidationError.invalidHost =>
        'Enter a proxy host, for example 127.0.0.1',
      ProxyValidationError.invalidPort => 'Port must be between 1 and 65535',
      ProxyValidationError.usernameMissing =>
        'Enter a username or clear the password',
      ProxyValidationError.httpUsernameColon =>
        'HTTP Basic username cannot contain a colon',
      ProxyValidationError.socks5PasswordMissing =>
        'SOCKS5 password cannot be empty when a username is set',
      ProxyValidationError.lineBreaks =>
        'Username and password cannot contain line breaks',
      ProxyValidationError.socks5TooLong =>
        'SOCKS5 username and password must be 255 bytes or shorter',
    };
  }

  /// Типизированная причина отказа для локализованного UI.
  ProxyValidationError? validateError({bool requirePassword = true}) {
    if (isDirect) return null;
    if (normalizeHost(host) == null) {
      return ProxyValidationError.invalidHost;
    }
    if (port < 1 || port > 65535) {
      return ProxyValidationError.invalidPort;
    }
    if (username.trim().isEmpty && password.isNotEmpty) {
      return ProxyValidationError.usernameMissing;
    }
    if (type == ProxyType.http && username.contains(':')) {
      return ProxyValidationError.httpUsernameColon;
    }
    if (requirePassword &&
        type == ProxyType.socks5 &&
        username.isNotEmpty &&
        password.isEmpty) {
      return ProxyValidationError.socks5PasswordMissing;
    }
    if (username.contains(RegExp(r'[\r\n\x00]')) ||
        password.contains(RegExp(r'[\r\n\x00]'))) {
      return ProxyValidationError.lineBreaks;
    }
    if (type == ProxyType.socks5 &&
        (utf8.encode(username).length > 255 ||
            utf8.encode(password).length > 255)) {
      return ProxyValidationError.socks5TooLong;
    }
    return null;
  }

  /// JSON для таблицы settings. Пароль намеренно не сериализуется.
  String toJson() {
    final map = <String, Object>{'type': type.id};
    if (!isDirect) {
      map['host'] = host;
      map['port'] = port;
      if (username.isNotEmpty) map['username'] = username;
    }
    return jsonEncode(map);
  }

  /// Разбирает значение из settings. Битое/неполное значение — `null`,
  /// вызывающий решает, откатиться ли на direct.
  static ProxySettings? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const ProxySettings.direct();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final type = ProxyType.fromId(decoded['type'] as String?);
      if (type == null) return null;
      if (type == ProxyType.direct) return const ProxySettings.direct();

      final host = normalizeHost(decoded['host'] as String? ?? '');
      final port = decoded['port'];
      final username = (decoded['username'] as String? ?? '').trim();
      if (host == null ||
          port is! int ||
          port < 1 ||
          port > 65535 ||
          username.contains(RegExp(r'[\r\n\x00]'))) {
        return null;
      }
      final settings = ProxySettings(
        type: type,
        host: host,
        port: port,
        username: username,
      );
      if (settings.validate(requirePassword: false) != null) return null;
      return settings;
    } catch (_) {
      return null;
    }
  }

  /// Нормализует хост: обрезает пробелы и IPv6-скобки, проверяет формат.
  /// Возвращает `null` для пустого/некорректного значения.
  static String? normalizeHost(String raw) {
    var host = raw.trim();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty || host.length > 253) return null;

    // IPv4/IPv6.
    if (InternetAddress.tryParse(host) != null) return host.toLowerCase();

    // DNS-имя: буквы, цифры, дефис и точки; без пустых меток и подчёркиваний.
    if (!RegExp(r'^[A-Za-z0-9.-]+$').hasMatch(host)) return null;
    if (host.startsWith('.') || host.endsWith('.') || host.contains('..')) {
      return null;
    }
    for (final label in host.split('.')) {
      if (label.isEmpty || label.length > 63) return null;
      if (label.startsWith('-') || label.endsWith('-')) return null;
    }
    return host.toLowerCase();
  }

  @override
  bool operator ==(Object other) =>
      other is ProxySettings &&
      other.type == type &&
      other.host == host &&
      other.port == port &&
      other.username == username &&
      other.password == password;

  @override
  int get hashCode => Object.hash(type, host, port, username, password);

  @override
  String toString() => 'ProxySettings($description)';
}
