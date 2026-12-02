// test/core/soulseek_settings_repository_test.dart
//
// Фаза A (SQLite-миграция настроек Soulseek) — тесты репозитория.
//
// Покрывает:
// - Дефолты при пустой БД (как в бывшем SoulseekPrefs)
// - Roundtrip save/load всех настроек через AppDatabase
// - loadAll после точечных set-методов
// - buildFilters / applyToSource: фильтры и таймаут применяются к
//   SoulseekSource (разрыв №2 устранён на уровне репозитория)
// - (бывший флаг «Show in search» удалён — Soulseek в поиске всегда)

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

import 'package:player/core/database/app_database.dart';
import 'package:player/core/soulseek_credentials.dart';
import 'package:player/core/soulseek_settings_repository.dart';
import 'package:player/sources/soulseek_models.dart';
import 'package:player/sources/soulseek_source.dart';
import 'package:player/sources/source_registry.dart';

import '../setup/test_harness.dart';

class _SecureStorage extends FlutterSecureStoragePlatform {
  final data = <String, String>{};
  bool failGuardRead = false;
  bool failGuardDelete = false;
  bool gateGuardRead = false;
  String? gatedWriteKey;
  String? gatedDeleteKey;
  final writeStarted = Completer<void>();
  final deleteStarted = Completer<void>();
  final writeGate = Completer<void>();
  final deleteGate = Completer<void>();
  final readStarted = Completer<void>();
  final readGate = Completer<void>();

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => data.containsKey(key);

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    data.clear();
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => Map.of(data);

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    if (gateGuardRead && key == '__soulseek_write_guard__') {
      if (!readStarted.isCompleted) readStarted.complete();
      await readGate.future;
    }
    if (failGuardRead && key == '__soulseek_write_guard__') {
      throw PlatformException(code: 'KEYSTORE_UNAVAILABLE');
    }
    return data[key];
  }

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    if (key == gatedWriteKey) {
      if (!writeStarted.isCompleted) writeStarted.complete();
      await writeGate.future;
    }
    data[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    if (key == gatedDeleteKey) {
      if (!deleteStarted.isCompleted) deleteStarted.complete();
      await deleteGate.future;
    }
    if (failGuardDelete && key == '__soulseek_write_guard__') {
      throw PlatformException(code: 'GUARD_DELETE_FAILED');
    }
    data.remove(key);
  }
}

/// Минимальный фейковый канал: реальные вызовы не нужны, важно только,
/// чтобы конструктор SoulseekSource не тянул платформенный канал.
class _FakeChannel implements SoulseekChannel {
  @override
  bool get isAvailable => false;

  @override
  Future<List<SoulseekSearchResult>> search({
    required String requestId,
    required String query,
    required int timeoutMs,
    required int idleTimeoutMs,
    required int responseLimit,
    required int fileLimit,
    required SoulseekSearchFilters filters,
  }) async => const [];

  @override
  Future<SoulseekCacheEntry?> getCacheEntry(String cacheKey) async => null;

  @override
  Future<List<SoulseekCacheEntry>> getCacheEntries() async => const [];

  @override
  Future<SoulseekDownloadResult> startDownload({
    required String downloadId,
    required String peerUsername,
    required String remoteFilename,
    required int sizeBytes,
    required String cacheKey,
    required String fileExtension,
    String? title,
    String? artist,
    int? durationSeconds,
  }) => throw UnimplementedError();

  @override
  Future<SoulseekTransferInfo?> getTransfer(String downloadId) async => null;

  @override
  Stream<SoulseekSearchProgressEvent> get searchProgress =>
      const Stream.empty();

  @override
  Future<void> cancelSearch(String requestId) async {}

  @override
  Future<List<SoulseekSearchResult>> getDirectoryContents({
    required String username,
    required String directory,
    int timeoutMs = 20000,
  }) async => const [];

  @override
  Stream<SoulseekTransferEvent> get transferEvents =>
      const Stream<SoulseekTransferEvent>.empty();

  @override
  Future<bool> cancelDownload(String downloadId) async => true;

  @override
  Future<bool> retryDownload(String downloadId) async => true;

  @override
  Future<int> clearFinishedTransfers() async => 0;
}

void main() {
  TestHarness.ensureInitialized();
  // Фаза B: set-методы натив-ключей зовут syncToNative → обращаются к
  // SoulseekPlatformChannel.instance (EventChannel требует binding).
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async => await TestHarness.setUpDb());
  tearDown(() async => await TestHarness.tearDownDb());

  group('SoulseekSettingsRepository - defaults', () {
    test('loadAll returns defaults when DB is empty', () async {
      final s = await SoulseekSettingsRepository.instance.loadAll();

      expect(s.listenPort, 24150);
      expect(s.cacheLimitMB, 1024);
      expect(s.maxParallelDownloads, 3);
      expect(s.preferLossless, isFalse);
      expect(s.allowedFormats, {'flac', 'wav', 'alac', 'mp3', 'aac', 'ogg'});
      expect(s.maxFileSizeMB, 0);
      expect(s.searchTimeoutSec, 10);
      expect(s.sharingDirectory, '');
      expect(s.streamingEnabled, isTrue);
    });
  });

  group('SoulseekSettingsRepository - roundtrip', () {
    test('save all → loadAll returns saved values', () async {
      final repo = SoulseekSettingsRepository.instance;

      await repo.setListenPort(12345);
      await repo.setCacheLimitMB(2048);
      await repo.setMaxParallelDownloads(5);
      await repo.setPreferLossless(true);
      await repo.setAllowedFormats({'flac', 'wav'});
      await repo.setMaxFileSizeMB(300);
      await repo.setSearchTimeoutSec(42);
      await repo.setSharingDirectory('/storage/emulated/0/Music');
      await repo.setStreamingEnabled(false);

      final s = await repo.loadAll();

      expect(s.listenPort, 12345);
      expect(s.cacheLimitMB, 2048);
      expect(s.maxParallelDownloads, 5);
      expect(s.preferLossless, isTrue);
      expect(s.allowedFormats, {'flac', 'wav'});
      expect(s.maxFileSizeMB, 300);
      expect(s.searchTimeoutSec, 42);
      expect(s.sharingDirectory, '/storage/emulated/0/Music');
      expect(s.streamingEnabled, isFalse);
    });

    test('overwrite works (last write wins)', () async {
      final repo = SoulseekSettingsRepository.instance;
      await repo.setSearchTimeoutSec(10);
      await repo.setSearchTimeoutSec(20);
      expect((await repo.loadAll()).searchTimeoutSec, 20);
    });

    test('empty allowed formats set → empty set on load', () async {
      final repo = SoulseekSettingsRepository.instance;
      await repo.setAllowedFormats({});
      // Пустая строка в БД → loadAll даёт пустой set (без ограничений).
      expect((await repo.loadAll()).allowedFormats, isEmpty);
    });

    test('values persist across DB reopen', () async {
      final repo = SoulseekSettingsRepository.instance;
      await repo.setListenPort(9999);
      await AppDatabase.instance.close();
      await TestHarness.setUpDb(); // переоткрытие того же файла
      expect((await repo.loadAll()).listenPort, 9999);
    });
  });

  group('SoulseekSettingsRepository - filters', () {
    test('buildFilters maps settings to SoulseekSearchFilters', () {
      final repo = SoulseekSettingsRepository.instance;
      final filters = repo.buildFilters(
        const SoulseekSettings(
          allowedFormats: {'flac', 'mp3'},
          maxFileSizeMB: 100,
          preferLossless: true,
        ),
      );

      expect(filters.extensions, containsAll(['flac', 'mp3']));
      expect(filters.maxSizeBytes, 100 * 1024 * 1024);
      expect(filters.losslessOnly, isTrue);
    });

    test('buildFilters: no formats and unlimited size → no restrictions', () {
      final repo = SoulseekSettingsRepository.instance;
      final filters = repo.buildFilters(
        const SoulseekSettings(allowedFormats: {}, maxFileSizeMB: 0),
      );

      expect(filters.extensions, isNull);
      expect(filters.maxSizeBytes, isNull);
      expect(filters.losslessOnly, isFalse);
    });

    test('applyToSource sets searchFilters and timeout on source', () async {
      final repo = SoulseekSettingsRepository.instance;
      await repo.setAllowedFormats({'flac'});
      await repo.setMaxFileSizeMB(50);
      await repo.setPreferLossless(true);
      await repo.setSearchTimeoutSec(25);

      final source = SoulseekSource(channel: _FakeChannel());
      expect(source.searchFilters, same(SoulseekSearchFilters.empty));

      await repo.applyToSource(source);

      expect(source.searchFilters.extensions, ['flac']);
      expect(source.searchFilters.maxSizeBytes, 50 * 1024 * 1024);
      expect(source.searchFilters.losslessOnly, isTrue);
      expect(source.searchTimeoutMs, 25000);
    });

    test('applyToSource with explicit settings does not read DB', () async {
      final repo = SoulseekSettingsRepository.instance;
      // БД пуста — если бы applyToSource читал её, таймаут был бы 15 c.
      final source = SoulseekSource(channel: _FakeChannel());
      await repo.applyToSource(
        source,
        settings: const SoulseekSettings(searchTimeoutSec: 7),
      );
      expect(source.searchTimeoutMs, 7000);
    });

    test('applyToSource applies the streaming flag', () async {
      final repo = SoulseekSettingsRepository.instance;
      await repo.setStreamingEnabled(false);
      final source = SoulseekSource(channel: _FakeChannel());
      expect(source.streamingEnabled, isTrue);

      await repo.applyToSource(source);

      expect(source.streamingEnabled, isFalse);
    });
  });

  group('SoulseekSettingsRepository - native sync (Фаза B, разрыв №3)', () {
    // Мок MethodChannel по образцу soulseek_stage3_ui_test.dart: без него
    // реальный канал в тестах кидает MissingPluginException. isAvailable
    // у SoulseekPlatformChannel требует Android — переопределяем платформу.
    const methodsChannel = MethodChannel('soulseek/methods');

    test(
      'set-методы натив-ключей шлют updateNativeSettings с актуальными значениями',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodsChannel, (call) async {
              calls.add(call);
              return true;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(methodsChannel, null);
        });

        final repo = SoulseekSettingsRepository.instance;
        await repo.setListenPort(24150);
        await repo.setCacheLimitMB(2048);
        await repo.setMaxParallelDownloads(5);

        // Каждый set-метод синкает независимо, но payload всегда полный
        // снапшот натив-релевантных настроек из БД.
        expect(calls, hasLength(3));
        expect(calls.every((c) => c.method == 'updateNativeSettings'), isTrue);
        // arguments приходит как Map<Object?, Object?> — не кастуем напрямую.
        final args = calls.last.arguments as Map;
        expect(args['listenPort'], 24150);
        expect(args['cacheLimitMb'], 2048);
        expect(args['maxParallelDownloads'], 5);
      },
    );

    test('syncToNative не бросает, когда натив отвечает ошибкой', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodsChannel, (call) async {
            throw PlatformException(code: 'SERVICE_BIND_TIMEOUT');
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodsChannel, null);
      });

      final repo = SoulseekSettingsRepository.instance;
      await repo.setListenPort(12345);
      // Значение сохранено в Dart-БД, ошибка синка проглочена.
      expect((await repo.loadAll()).listenPort, 12345);
    });

    test('на не-Android синк — no-op без вызова канала', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      // Детерминированно: не-Android платформа независимо от хоста.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      var invoked = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodsChannel, (call) async {
            invoked = true;
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodsChannel, null);
      });

      // isAvailable == false → ранний return, канал не трогаем.
      await SoulseekSettingsRepository.instance.syncToNative();
      expect(invoked, isFalse);
    });
  });

  group('SoulseekSettingsRepository - committed native identity', () {
    const methods = MethodChannel('soulseek/methods');
    const guardKey = '__soulseek_write_guard__';
    final repo = SoulseekSettingsRepository.instance;
    late FlutterSecureStoragePlatform previousStorage;
    late _SecureStorage storage;
    late List<Map<Object?, Object?>> payloads;
    Completer<void>? nativeReply;
    Completer<void>? nativeStarted;

    setUp(() async {
      previousStorage = FlutterSecureStoragePlatform.instance;
      storage = _SecureStorage();
      FlutterSecureStoragePlatform.instance = storage;
      payloads = [];
      nativeReply = null;
      nativeStarted = null;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methods, (call) async {
            if (call.method != 'updateNativeSettings') return null;
            payloads.add(Map<Object?, Object?>.from(call.arguments as Map));
            if (nativeStarted != null && !nativeStarted!.isCompleted) {
              nativeStarted!.complete();
            }
            await nativeReply?.future;
            return true;
          });
      await AppDatabase.instance.setSettingStrict(
        SoulseekSettingsRepository.keyListenPort,
        '50123',
      );
      await AppDatabase.instance.setSettingStrict(
        SoulseekSettingsRepository.keyCacheLimitMB,
        '2048',
      );
      await AppDatabase.instance.setSettingStrict(
        SoulseekSettingsRepository.keyMaxParallelDownloads,
        '5',
      );
    });

    tearDown(() async {
      if (!storage.readGate.isCompleted) storage.readGate.complete();
      if (!storage.writeGate.isCompleted) storage.writeGate.complete();
      if (!storage.deleteGate.isCompleted) storage.deleteGate.complete();
      if (nativeReply != null && !nativeReply!.isCompleted) {
        nativeReply!.complete();
      }
      await SoulseekCredentials.load(); // Drain queued credential work.
      FlutterSecureStoragePlatform.instance = previousStorage;
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methods, null);
    });

    void expectIndependentSettings() {
      expect(payloads.last['listenPort'], 50123);
      expect(payloads.last['cacheLimitMb'], 2048);
      expect(payloads.last['maxParallelDownloads'], 5);
    }

    test(
      'failed guard deletion and SQLite rollback never publish new identity',
      () async {
        await SoulseekCredentials.save(username: 'old', password: 'oldpw');
        final db = await AppDatabase.instance.database;
        await db.execute('''
        CREATE TRIGGER reject_old_username BEFORE INSERT ON settings
        WHEN NEW.key = 'soulseek_username' AND NEW.value = 'old'
        BEGIN SELECT RAISE(FAIL, 'rollback rejected'); END
      ''');
        storage.failGuardDelete = true;

        await expectLater(
          SoulseekCredentials.save(username: 'new', password: 'newpw'),
          throwsA(isA<PlatformException>()),
        );
        expect(await SoulseekCredentials.loadUsernameQuick(), 'new');
        expect(storage.data[guardKey], isNotEmpty);
        expect(await SoulseekCredentials.load(), isNull);

        await repo.syncToNative();
        expect(payloads.last.containsKey('username'), isFalse);
        expectIndependentSettings();
        await repo.syncToNative(username: 'new');
        expect(payloads.last.containsKey('username'), isFalse);

        // A fresh successful save repairs both stores and removes the guard.
        storage.failGuardDelete = false;
        await db.execute('DROP TRIGGER reject_old_username');
        await SoulseekCredentials.save(username: 'recovered', password: 'pw');
        await repo.syncToNative();
        expect(payloads.last['username'], 'recovered');
        expect(storage.data.containsKey(guardKey), isFalse);

        await SoulseekCredentials.clear();
        await repo.syncToNative();
        expect(payloads.last.containsKey('username'), isFalse);
        expectIndependentSettings();
      },
    );

    test(
      'clean legacy SQLite username and explicit overrides remain supported',
      () async {
        await AppDatabase.instance.setSettingStrict(
          SoulseekCredentials.dbKeyUsername,
          'legacy',
        );
        // No secure username/password is required for a legacy display identity.
        await repo.syncToNative();
        expect(payloads.last['username'], 'legacy');
        await repo.syncToNative(username: 'explicit');
        expect(payloads.last['username'], 'explicit');
        await repo.syncToNative(username: '');
        expect(payloads.last.containsKey('username'), isFalse);
      },
    );

    test(
      'unreadable guard omits identity but still sends independent settings',
      () async {
        await AppDatabase.instance.setSettingStrict(
          SoulseekCredentials.dbKeyUsername,
          'unverified',
        );
        storage.failGuardRead = true;
        await repo.syncToNative(username: 'explicit');
        expect(payloads.last.containsKey('username'), isFalse);
        expectIndependentSettings();
        storage.failGuardRead = false;
        await repo.syncToNative();
        expect(payloads.last['username'], 'unverified');
      },
    );

    test('sync waits for a pending save to commit', () async {
      storage.gatedWriteKey = 'soulseek_password';
      final save = SoulseekCredentials.save(username: 'saved', password: 'pw');
      await storage.writeStarted.future;
      expect(storage.data[guardKey], isNotEmpty);
      final sync = repo.syncToNative();
      storage.writeGate.complete();
      await save;
      await sync;
      expect(payloads.last['username'], 'saved');
      expectIndependentSettings();
    });

    test(
      'sync behind a pending clear cannot publish the removed username',
      () async {
        await SoulseekCredentials.save(username: 'old', password: 'pw');
        storage.gatedDeleteKey = 'soulseek_username';
        final clear = SoulseekCredentials.clear();
        await storage.deleteStarted.future;
        final sync = repo.syncToNative();
        storage.deleteGate.complete();
        await clear;
        await sync;
        expect(payloads.last.containsKey('username'), isFalse);
        expectIndependentSettings();
      },
    );

    test('clear finishes while a native sync reply remains delayed', () async {
      await SoulseekCredentials.save(username: 'saved', password: 'pw');
      nativeReply = Completer<void>();
      nativeStarted = Completer<void>();
      final sync = repo.syncToNative();
      await nativeStarted!.future;
      expect(payloads.last['username'], 'saved');
      await SoulseekCredentials.clear().timeout(const Duration(seconds: 2));
      expect(await SoulseekCredentials.load(), isNull);
      expect(nativeReply!.isCompleted, isFalse);
      nativeReply!.complete();
      await sync;
      await repo.syncToNative();
      expect(payloads.last.containsKey('username'), isFalse);
    });

    test(
      'clear invalidates an explicit override during guard inspection',
      () async {
        await SoulseekCredentials.save(username: 'old', password: 'pw');
        storage.gateGuardRead = true;
        final sync = repo.syncToNative(username: 'late override');
        await storage.readStarted.future;
        final clear = SoulseekCredentials.clear();
        storage.readGate.complete();
        await sync;
        await clear;
        expect(payloads.last.containsKey('username'), isFalse);
        expectIndependentSettings();
      },
    );
  });

  group('Полный бэкап: настройки Soulseek', () {
    tearDown(() async => await SourceRegistry.instance.disposeAll());

    test(
      'экспорт → импорт восстанавливает значения и рантайм-состояние',
      () async {
        final repo = SoulseekSettingsRepository.instance;
        final source = SoulseekSource(channel: _FakeChannel());
        SourceRegistry.instance.register(source);

        await repo.setAllowedFormats({'flac'});
        await repo.setMaxFileSizeMB(200);
        await repo.setSearchTimeoutSec(30);
        final backup = await AppDatabase.instance.exportFullBackup();

        // Состояние «до импорта» отличается от бэкапа во всём.
        await repo.setAllowedFormats({'mp3'});
        await repo.setMaxFileSizeMB(0);
        await repo.setSearchTimeoutSec(5);
        await repo.applyToSource(source);

        await AppDatabase.instance.importFullBackup(backup);
        await SourceRegistry.reloadSoulseekSettings();

        final s = await repo.loadAll();
        expect(s.allowedFormats, {'flac'});
        expect(s.maxFileSizeMB, 200);
        expect(s.searchTimeoutSec, 30);

        expect(source.searchFilters.extensions, ['flac']);
        expect(source.searchFilters.maxSizeBytes, 200 * 1024 * 1024);
        expect(source.searchTimeoutMs, 30000);
      },
    );
  });
}
