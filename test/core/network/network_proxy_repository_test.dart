import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/network/network_proxy_repository.dart';
import 'package:player/core/network/proxy_settings.dart';
import 'package:player/sources/artwork_provider.dart';

import '../../setup/test_harness.dart';

class _FakeSecretStore implements ProxySecretStore {
  ProxySecret? secret;
  bool failReads = false;
  bool failWrites = false;
  Completer<void>? writeGate;

  @override
  Future<ProxySecret?> readSecret() async {
    if (failReads) throw StateError('keystore unavailable');
    return secret;
  }

  @override
  Future<void> writeSecret(ProxySecret? secret) async {
    if (writeGate != null) await writeGate!.future;
    if (failWrites) throw StateError('keystore unavailable');
    this.secret = secret;
  }
}

ProxySettings _http({
  String host = '127.0.0.1',
  int port = 8080,
  String username = '',
  String password = '',
}) => ProxySettings(
  type: ProxyType.http,
  host: host,
  port: port,
  username: username,
  password: password,
);

void main() {
  TestHarness.ensureInitialized();

  setUp(() async => await TestHarness.setUpDb());
  tearDown(() async {
    ArtworkProvider.instance.setProxy(const ProxySettings.direct());
    await TestHarness.tearDownDb();
  });

  test('save keeps the password out of SQLite and load restores it', () async {
    final secrets = _FakeSecretStore();
    final repo = NetworkProxyRepository(secretStore: secrets);

    await repo.save(
      _http(host: 'Proxy.Example.COM', username: 'alice', password: 's3cret'),
    );

    final raw = await AppDatabase.instance.getSetting(
      NetworkProxyRepository.settingsKey,
    );
    expect(raw, isNotNull);
    expect(raw, isNot(contains('s3cret')));
    expect(raw, contains('proxy.example.com'));
    expect(secrets.secret?.binding, 'http|proxy.example.com|8080|alice');
    expect(secrets.secret?.password, 's3cret');

    final loaded = await NetworkProxyRepository(secretStore: secrets).load();
    expect(loaded.needsPassword, isFalse);
    expect(loaded.stored.host, 'proxy.example.com');
    expect(loaded.stored.username, 'alice');
    expect(loaded.applied.password, 's3cret');
    expect(loaded.applied.host, 'proxy.example.com');
  });

  test('an HTTP profile may keep a username with an empty password', () async {
    final secrets = _FakeSecretStore();
    final repo = NetworkProxyRepository(secretStore: secrets);
    await repo.save(_http(username: 'alice', password: ''));

    final loaded = await NetworkProxyRepository(secretStore: secrets).load();

    expect(loaded.needsPassword, isFalse);
    expect(loaded.applied.username, 'alice');
    expect(loaded.applied.password, isEmpty);
  });

  test('a secret from another proxy profile is not reused', () async {
    final secrets = _FakeSecretStore();
    final repo = NetworkProxyRepository(secretStore: secrets);
    await repo.save(_http(host: 'a.example', username: 'alice', password: 'a'));
    // Имитация импорта чужого бэкапа: SQLite получил профиль B, а секрет
    // остался от профиля A.
    await AppDatabase.instance.setSetting(
      NetworkProxyRepository.settingsKey,
      _http(host: 'b.example', username: 'bob', password: '').toJson(),
    );

    final loaded = await NetworkProxyRepository(secretStore: secrets).load();

    expect(loaded.needsPassword, isTrue);
    expect(loaded.stored.host, 'b.example');
    expect(loaded.stored.username, 'bob');
    expect(loaded.applied.isDirect, isTrue);
    expect(loaded.error, contains('another proxy'));
  });

  test('a restored proxy without a secret is not activated', () async {
    final secrets = _FakeSecretStore();
    await AppDatabase.instance.setSetting(
      NetworkProxyRepository.settingsKey,
      _http(username: 'alice', password: '').toJson(),
    );

    final loaded = await NetworkProxyRepository(secretStore: secrets).load();

    expect(loaded.needsPassword, isTrue);
    expect(loaded.applied.isDirect, isTrue);
    expect(loaded.error, contains('missing'));
  });

  test('secret read failure is reported and falls back to direct', () async {
    final secrets = _FakeSecretStore()..failReads = true;
    await AppDatabase.instance.setSetting(
      NetworkProxyRepository.settingsKey,
      _http(username: 'alice', password: '').toJson(),
    );

    final loaded = await NetworkProxyRepository(secretStore: secrets).load();

    expect(loaded.needsPassword, isTrue);
    expect(loaded.applied.isDirect, isTrue);
    expect(loaded.error, contains('unavailable'));
  });

  test('invalid settings are rejected before writing', () async {
    final secrets = _FakeSecretStore();
    final repo = NetworkProxyRepository(secretStore: secrets);

    await expectLater(
      repo.save(
        const ProxySettings(
          type: ProxyType.socks5,
          host: 'not a host',
          port: 1080,
        ),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      await AppDatabase.instance.getSetting(NetworkProxyRepository.settingsKey),
      isNull,
    );
    expect(secrets.secret, isNull);
  });

  test('reset removes the setting and the secret', () async {
    final secrets = _FakeSecretStore();
    final repo = NetworkProxyRepository(secretStore: secrets);
    await repo.save(_http(username: 'alice', password: 's3cret'));

    await repo.reset();

    expect(
      await AppDatabase.instance.getSetting(NetworkProxyRepository.settingsKey),
      isNull,
    );
    expect(secrets.secret, isNull);
    expect(repo.current.isDirect, isTrue);
  });

  test('switching back to direct clears the stored password', () async {
    final secrets = _FakeSecretStore();
    final repo = NetworkProxyRepository(secretStore: secrets);
    await repo.save(_http(username: 'alice', password: 's3cret'));

    await repo.save(const ProxySettings.direct());

    expect(secrets.secret, isNull);
    final raw = await AppDatabase.instance.getSetting(
      NetworkProxyRepository.settingsKey,
    );
    expect(raw, '{"type":"direct"}');
  });

  test(
    'direct save does not fail when the secret store is unavailable',
    () async {
      final secrets = _FakeSecretStore()..failWrites = true;
      final repo = NetworkProxyRepository(secretStore: secrets);

      await repo.save(const ProxySettings.direct());

      expect(
        await AppDatabase.instance.getSetting(
          NetworkProxyRepository.settingsKey,
        ),
        '{"type":"direct"}',
      );
    },
  );

  test(
    'credential save fails without changing SQLite when keystore fails',
    () async {
      final secrets = _FakeSecretStore()..failWrites = true;
      final repo = NetworkProxyRepository(secretStore: secrets);

      await expectLater(
        repo.save(_http(username: 'alice', password: 's3cret')),
        throwsA(isA<NetworkProxyException>()),
      );

      expect(
        await AppDatabase.instance.getSetting(
          NetworkProxyRepository.settingsKey,
        ),
        isNull,
      );
    },
  );

  test('reset reports a secret that could not be removed', () async {
    final secrets = _FakeSecretStore();
    final repo = NetworkProxyRepository(secretStore: secrets);
    await repo.save(_http(username: 'alice', password: 's3cret'));
    secrets.failWrites = true;

    final cleared = await repo.reset();

    expect(cleared, isFalse);
    expect(repo.current.isDirect, isTrue);
    expect(secrets.secret, isNotNull);
  });

  test('save and reset are serialized', () async {
    final secrets = _FakeSecretStore();
    final gate = secrets.writeGate = Completer<void>();
    final repo = NetworkProxyRepository(secretStore: secrets);

    final save = repo.save(_http(username: 'alice', password: 's3cret'));
    final reset = repo.reset();
    // Save ждёт keystore; Reset не должен проскочить вперёд.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(secrets.secret, isNull);
    gate.complete();

    await save;
    await reset;
    expect(repo.current.isDirect, isTrue);
    expect(secrets.secret, isNull);
  });

  test('loadAndApply waits for a running save', () async {
    final secrets = _FakeSecretStore();
    final gate = secrets.writeGate = Completer<void>();
    final repo = NetworkProxyRepository(secretStore: secrets);

    final save = repo.save(
      _http(host: 'a.example', username: 'alice', password: 's3cret'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Открытие Network во время Save не должно прочитать старую запись и
    // применить её поверх нового профиля.
    final load = repo.loadAndApply();
    gate.complete();

    await save;
    final result = await load;
    expect(result.applied.host, 'a.example');
    expect(repo.current.host, 'a.example');
  });

  test('load is serialized with save as well', () async {
    final secrets = _FakeSecretStore();
    final gate = secrets.writeGate = Completer<void>();
    final repo = NetworkProxyRepository(secretStore: secrets);

    final save = repo.save(
      _http(host: 'a.example', username: 'alice', password: 's3cret'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final load = repo.load();
    gate.complete();

    await save;
    final result = await load;
    expect(result.stored.host, 'a.example');
    expect(result.applied.password, 's3cret');
  });
}
