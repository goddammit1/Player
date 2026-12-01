import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/network/proxy_settings.dart';

void main() {
  group('ProxySettings JSON', () {
    test('direct round-trips and carries no credentials', () {
      const settings = ProxySettings.direct();
      final parsed = ProxySettings.tryParse(settings.toJson());
      expect(parsed, settings);
      expect(settings.toJson(), '{"type":"direct"}');
    });

    test('HTTP settings round-trip without the password', () {
      const settings = ProxySettings(
        type: ProxyType.http,
        host: '127.0.0.1',
        port: 8080,
        username: 'alice',
        password: 'secret',
      );
      final json = settings.toJson();
      expect(json, isNot(contains('secret')));
      final parsed = ProxySettings.tryParse(json);
      expect(parsed?.type, ProxyType.http);
      expect(parsed?.host, '127.0.0.1');
      expect(parsed?.port, 8080);
      expect(parsed?.username, 'alice');
      expect(parsed?.password, isEmpty);
    });

    test('SOCKS5 settings round-trip', () {
      const settings = ProxySettings(
        type: ProxyType.socks5,
        host: 'proxy.example.com',
        port: 1080,
      );
      final parsed = ProxySettings.tryParse(settings.toJson());
      expect(parsed, settings);
    });

    test('stored SOCKS5 profile with username parses without a password', () {
      const settings = ProxySettings(
        type: ProxyType.socks5,
        host: 'proxy.example.com',
        port: 1080,
        username: 'alice',
        password: 's3cret',
      );
      final parsed = ProxySettings.tryParse(settings.toJson());
      expect(parsed?.username, 'alice');
      expect(parsed?.password, isEmpty);
    });

    test('malformed values are rejected', () {
      expect(ProxySettings.tryParse('not json'), isNull);
      expect(ProxySettings.tryParse('{"type":"http"}'), isNull);
      expect(
        ProxySettings.tryParse(
          jsonEncode({'type': 'http', 'host': 'a', 'port': 0}),
        ),
        isNull,
      );
      expect(
        ProxySettings.tryParse(
          jsonEncode({'type': 'http', 'host': 'a', 'port': 70000}),
        ),
        isNull,
      );
      expect(
        ProxySettings.tryParse(
          jsonEncode({'type': 'unknown', 'host': 'a', 'port': 1}),
        ),
        isNull,
      );
    });

    test('empty value means direct', () {
      expect(ProxySettings.tryParse(null)?.isDirect, isTrue);
      expect(ProxySettings.tryParse('')?.isDirect, isTrue);
    });
  });

  group('ProxySettings.normalizeHost', () {
    test('trims, lowercases and strips IPv6 brackets', () {
      expect(
        ProxySettings.normalizeHost('  Proxy.Example.COM '),
        'proxy.example.com',
      );
      expect(ProxySettings.normalizeHost('[::1]'), '::1');
      expect(ProxySettings.normalizeHost('192.168.0.1'), '192.168.0.1');
    });

    test('rejects schemes, paths, bad labels and empty values', () {
      for (final value in [
        '',
        'http://proxy',
        'proxy/path',
        'bad_host',
        'a..b',
        '.proxy',
        'proxy.',
        '-proxy',
        'proxy-',
        'a' * 64,
      ]) {
        expect(ProxySettings.normalizeHost(value), isNull, reason: value);
      }
    });
  });

  group('ProxySettings.validate', () {
    test('direct is always valid', () {
      expect(const ProxySettings.direct().validate(), isNull);
    });

    test('requires a host and a valid port', () {
      expect(
        const ProxySettings(type: ProxyType.http).validate(),
        contains('host'),
      );
      expect(
        const ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: 0,
        ).validate(),
        contains('Port'),
      );
      expect(
        const ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: 65536,
        ).validate(),
        contains('Port'),
      );
    });

    test('password without username is rejected', () {
      expect(
        const ProxySettings(
          type: ProxyType.socks5,
          host: '127.0.0.1',
          port: 1080,
          password: 'secret',
        ).validate(),
        contains('username'),
      );
    });

    test('line breaks are rejected', () {
      expect(
        const ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: 8080,
          username: 'a\nb',
          password: 'x',
        ).validate(),
        isNotNull,
      );
    });

    test('HTTP Basic username cannot contain a colon', () {
      expect(
        const ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: 8080,
          username: 'a:b',
          password: 'x',
        ).validate(),
        contains('colon'),
      );
    });

    test('SOCKS5 rejects an empty password when a username is set', () {
      expect(
        const ProxySettings(
          type: ProxyType.socks5,
          host: '127.0.0.1',
          port: 1080,
          username: 'alice',
        ).validate(),
        contains('password'),
      );
    });
  });

  test('authority brackets IPv6 hosts', () {
    const v4 = ProxySettings(
      type: ProxyType.http,
      host: '127.0.0.1',
      port: 8080,
    );
    const v6 = ProxySettings(type: ProxyType.socks5, host: '::1', port: 1080);
    expect(v4.authority, '127.0.0.1:8080');
    expect(v6.authority, '[::1]:1080');
  });
}
