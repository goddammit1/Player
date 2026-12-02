// Regression-тест бага «первое нажатие Connect не подключает — нужно
// нажать второй раз».
//
// Корневые причины (исправлены):
//   1. soulseek_settings_page.dart: при первом bind'е сервиса натив шлёт
//      snapshot DISCONNECTED (клиента ещё нет). Страница трактовала его как
//      терминальное событие — сбрасывала _connecting, кнопка снова
//      становилась «Connect», статус «Disconnected», хотя connect ещё шёл.
//   2. SoulseekPlugin.kt: команда ставилась в очередь через mainHandler.post
//      и могла попасть туда ПОСЛЕ onServiceConnected — зависала до таймаута.
//   3. SoulseekBridge.cs: SocketException первого коннекта приходит
//      обёрнутой в SoulseekClientException — не считалась retryable, и
//      retry-цикл страницы не срабатывал.
//
// Здесь проверяется пункт 1 (Dart); 2 и 3 — нативные.

import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/soulseek_credentials.dart';
import 'package:player/core/soulseek_settings_repository.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/pages/soulseek_settings_page.dart';
import 'package:player/sources/soulseek_session_transfers.dart';
import 'package:player/ui/pages/downloads_page.dart';

// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

import '../setup/test_harness.dart';

// ═══════════════════════════════════════════════════════════════════════════
//  Fakes
// ═══════════════════════════════════════════════════════════════════════════

/// Минимальный фейковый плеер (паттерн settings_subpages_test.dart).
class _FakePlayer implements PlayerServiceInterface {
  @override
  Future<void> updateTrackMetadata(
    String globalId, {
    required String title,
    required String artist,
    String? artworkUrl,
  }) async {}
  @override
  bool get isLoading => false;

  @override
  int get currentIndex => 0;

  @override
  Stream<int> get currentIndexStream => BehaviorSubject.seeded(0).stream;

  @override
  double get boostDb => 0;

  @override
  Stream<double> get boostDbStream => BehaviorSubject.seeded(0.0).stream;

  @override
  void setBoost(double db) {}

  @override
  double get volume => 1.0;

  @override
  Stream<double> get volumeStream => BehaviorSubject.seeded(1.0).stream;

  @override
  Future<void> setVolume(double volume) async {}

  @override
  LoopMode get loopMode => LoopMode.off;

  @override
  Stream<LoopMode> get loopModeStream =>
      BehaviorSubject.seeded(LoopMode.off).stream;

  @override
  Future<void> setLoopMode(LoopMode mode) async {}

  @override
  Future<void> cycleLoopMode() async {}

  @override
  SleepTimerMode get sleepTimerMode => SleepTimerMode.off;

  @override
  Stream<SleepTimerMode> get sleepTimerModeStream =>
      BehaviorSubject.seeded(SleepTimerMode.off).stream;

  @override
  DateTime? get sleepTimerEndTime => null;

  @override
  Stream<DateTime?> get sleepTimerEndTimeStream =>
      BehaviorSubject<DateTime?>.seeded(null).stream;

  @override
  void startSleepTimer(Duration duration) {}

  @override
  Future<void> setStopAtEndOfSong() async {}

  @override
  void cancelSleepTimer() {}

  @override
  Stream<MediaItem?> get mediaItem =>
      BehaviorSubject<MediaItem?>.seeded(null).stream;

  @override
  MediaItem? get mediaItemValue => null;

  @override
  Stream<PlaybackState> get playbackState =>
      BehaviorSubject.seeded(PlaybackState()).stream;

  @override
  Stream<Duration> get positionStream =>
      BehaviorSubject.seeded(Duration.zero).stream;

  @override
  Stream<Duration?> get durationStream =>
      BehaviorSubject<Duration?>.seeded(null).stream;

  @override
  Stream<bool> get playingStream => BehaviorSubject.seeded(false).stream;

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> skipToNext() async {}

  @override
  Future<void> skipToPrevious() async {}

  @override
  Future<void> skipToQueueItem(int index) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> setQueue(List<Track> tracks, {int startIndex = 0}) async {}

  @override
  Future<void> playIndex(int index) async {}

  @override
  Future<void> addToQueue(Track track) async {}

  @override
  Future<void> insertToQueue(Track track) async {}

  @override
  Future<void> removeFromQueue(int index) async {}

  @override
  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {}

  @override
  Future<void> shuffleQueue() async {}

  @override
  Future<void> updateCustomArtwork(String trackId, String newPath) async {}

  @override
  Future<void> resetCustomArtwork(String trackId) async {}

  @override
  Future<void> saveSession() async {}

  @override
  List<Track> get trackQueue => const [];

  @override
  Stream<List<Track>> get trackQueueStream =>
      Stream<List<Track>>.value(trackQueue);

  @override
  Future<void> clearQueue() async {}
}

// ═══════════════════════════════════════════════════════════════════════════
//  Helpers
// ═══════════════════════════════════════════════════════════════════════════

/// Secure storage с задержкой записи: позволяет оборвать соединение
/// ровно в окне сохранения учётных данных после успешного входа.
class _GatedSecureStorage extends FlutterSecureStoragePlatform {
  _GatedSecureStorage(this.data);

  final Map<String, String> data;
  final Completer<void> writeStarted = Completer<void>();
  Completer<void>? writeGate;
  final Completer<void> deleteStarted = Completer<void>();
  Completer<void>? deleteGate;

  /// Задерживает только запись пароля: позволяет начать чтение между
  /// записью нового логина и нового пароля.
  Completer<void>? passwordGate;

  /// Сколько ближайших записей должно упасть (эмуляция недоступного
  /// Keystore). Чтения и удаления при этом продолжают работать.
  int failWrites = 0;

  /// Если задано — падает запись именно с этим значением.
  String? failWriteValue;

  /// Точечный отказ записи по ключу и значению (например, новый пароль и
  /// восстановление старого логина).
  bool Function(String key, String value)? failWrite;

  /// Задерживает чтение конкретного ключа (например, пары из Keystore).
  String? readGateKey;
  Completer<void>? readGate;

  /// Роняет ближайшее чтение указанного ключа.
  String? failReadKey;

  /// Сколько ближайших удалений должно упасть и по какому ключу.
  int failDeletes = 0;
  String? failDeleteKey;
  bool Function(String key)? failDelete;

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => data.containsKey(key);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    if (!deleteStarted.isCompleted) deleteStarted.complete();
    final gate = deleteGate;
    if (gate != null) await gate.future;
    final mustFail =
        (failDeletes > 0 && (failDeleteKey == null || key == failDeleteKey)) ||
        (failDelete?.call(key) ?? false);
    if (mustFail) {
      if (failDeletes > 0) failDeletes--;
      throw PlatformException(
        code: 'STORAGE_FAILED',
        message: 'secure storage delete failed',
      );
    }
    data.remove(key);
  }

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    data.clear();
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    if (key == failReadKey) {
      failReadKey = null;
      throw PlatformException(
        code: 'STORAGE_FAILED',
        message: 'secure storage read failed',
      );
    }
    if (key == readGateKey) {
      final gate = readGate;
      if (gate != null) await gate.future;
    }
    return data[key];
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => Map.of(data);

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    if (!writeStarted.isCompleted) writeStarted.complete();
    final mustFail =
        failWrites > 0 ||
        (failWriteValue != null && value == failWriteValue) ||
        (failWrite?.call(key, value) ?? false);
    if (mustFail) {
      if (failWrites > 0) failWrites--;
      throw PlatformException(
        code: 'STORAGE_FAILED',
        message: 'secure storage write failed',
      );
    }
    final gate = writeGate;
    if (gate != null) await gate.future;
    if (key == 'soulseek_password') {
      final passwordBlock = passwordGate;
      if (passwordBlock != null) await passwordBlock.future;
    }
    data[key] = value;
  }
}

const methodsChannel = MethodChannel('soulseek/methods');
const eventsChannel = MethodChannel('soulseek/events');

Widget wrap(Widget home, {Locale locale = const Locale('en')}) {
  return ProviderScope(
    overrides: [
      playerServiceProvider.overrideWithValue(_FakePlayer()),
      // Страница вибрирует на тапах (HapticHelper читает этот провайдер):
      // без seeded ленивая загрузка из БД пишет state после dispose.
      vibrationEnabledProvider.overrideWith(
        (ref) => VibrationNotifier.seeded(false),
      ),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

/// Эмулирует push-событие соединения из натива (EventChannel).
Future<void> pushConnectionEvent(String state, {String? message}) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'soulseek/events',
        const StandardMethodCodec().encodeSuccessEnvelope(
          jsonEncode({
            'eventType': 'connection',
            'state': state,
            'message': message,
          }),
        ),
        (_) {},
      );
}

void main() {
  TestHarness.ensureInitialized();

  late Completer<Map<String, Object?>> connectReply;

  /// Необязательные ответы на последовательные connect: если очередь не
  /// пуста, вызовы берут их вместо общего [connectReply].
  late List<Completer<Map<String, Object?>>> connectReplies;
  // Если задан — connect после ответа бросает эту ошибку (throw внутри
  // handler'а: ошибка Completer'а из другой зоны считалась бы необработанной).
  late PlatformException? connectError;
  late int connectCalls;
  late int connectFailures;
  late List<String> connectUsernames;
  late int? lastConnectListenPort;
  late int startServiceCalls;
  late Completer<void>? startServiceGate;
  late int disconnectCalls;
  late Completer<void>? disconnectGate;
  late List<Completer<void>> disconnectGates;
  late List<Map<String, Object?>> transfersReply;
  late List<String> retried;
  late int clearCalls;
  Completer<void>? nativeSettingsGate;
  Completer<void>? nativeSettingsStarted;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'soulseek_username': 'user',
      'soulseek_password': 'pass',
    });

    await TestHarness.setUpDb();

    connectReply = Completer<Map<String, Object?>>();
    connectReplies = [];
    connectError = null;
    connectCalls = 0;
    connectFailures = 0;
    connectUsernames = [];
    lastConnectListenPort = null;
    startServiceCalls = 0;
    startServiceGate = null;
    disconnectCalls = 0;
    disconnectGate = null;
    disconnectGates = [];
    transfersReply = const [];
    retried = [];
    clearCalls = 0;
    nativeSettingsGate = null;
    nativeSettingsStarted = null;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodsChannel, (call) async {
          switch (call.method) {
            case 'updateNativeSettings':
              final started = nativeSettingsStarted;
              if (started != null && !started.isCompleted) started.complete();
              final gate = nativeSettingsGate;
              if (gate != null) await gate.future;
              return true;
            case 'startService':
              startServiceCalls++;
              final serviceGate = startServiceGate;
              if (serviceGate != null) await serviceGate.future;
              return true;
            case 'connect':
              connectCalls++;
              final arguments = call.arguments as Map;
              final account = arguments['account'];
              if (account is Map) {
                connectUsernames.add(account['username'] as String);
                lastConnectListenPort = account['listenPort'] as int?;
              }
              if (connectCalls <= connectFailures) {
                throw PlatformException(
                  code: 'SERVICE_BIND_TIMEOUT',
                  message: 'bind timed out',
                  details: {'retryable': true},
                );
              }
              final reply = connectReplies.isNotEmpty
                  ? await connectReplies.removeAt(0).future
                  : await connectReply.future;
              if (connectError != null) throw connectError!;
              return reply;
            case 'getConnectionState':
              return 'UNKNOWN';
            case 'disconnect':
              disconnectCalls++;
              final gate = disconnectGates.isNotEmpty
                  ? disconnectGates.removeAt(0)
                  : disconnectGate;
              if (gate != null) await gate.future;
              return true;
            case 'getActiveTransfers':
              return transfersReply;
            case 'retryDownload':
              retried.add((call.arguments as Map)['downloadId'] as String);
              return true;
            case 'clearFinishedTransfers':
              clearCalls++;
              final removed = transfersReply.length;
              transfersReply = const [];
              return removed;
          }
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsChannel, (call) async => null);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodsChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsChannel, null);
    debugDefaultTargetPlatformOverride = null;
    await TestHarness.tearDownDb();
  });

  Future<void> openPageAndTapConnect(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    // Страница читает креды из secure storage асинхронно. Под параллельной
    // нагрузкой к моменту тапа поля могут быть ещё пустыми — заполняем их
    // явно, иначе _connect() выходит без нативного вызова.
    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    if (fields.length >= 2 && (fields[0].controller?.text.isEmpty ?? true)) {
      await tester.enterText(find.byType(TextField).at(0), 'user');
      await tester.enterText(find.byType(TextField).at(1), 'pass');
      await tester.pump();
    }

    final callsBefore = connectCalls;
    await tester.tap(find.text('Connect'));
    // До нативного connect — secure storage и startService: под нагрузкой
    // (полный прогон) фиксированных 100 мс бывает мало.
    for (var i = 0; i < 120 && connectCalls == callsBefore; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    }
    await tester.pump();
    expect(connectCalls, callsBefore + 1);
    expect(find.text('Connect'), findsNothing);
  }

  Future<void> until(WidgetTester tester, bool Function() condition) async {
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (!condition()) {
      if (DateTime.now().isAfter(deadline)) {
        fail('Timed out waiting for the operation milestone');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
    await tester.pump();
  }

  Future<void> clearAccount(WidgetTester tester) async {
    if (find.text('Clear account data').evaluate().isEmpty) {
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Clear account data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pump();
  }

  testWidgets('focus alone permits late credentials to populate', (
    tester,
  ) async {
    late _GatedSecureStorage storage;
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        storage = _GatedSecureStorage({
          'soulseek_username': 'stored',
          'soulseek_password': 'storedpw',
        })..readGateKey = 'soulseek_username';
        storage.readGate = Completer<void>();
        FlutterSecureStoragePlatform.instance = storage;

        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextField).first);
        await tester.pump();
        storage.readGate!.complete();
        await until(
          tester,
          () =>
              tester
                  .widget<TextField>(find.byType(TextField).first)
                  .controller!
                  .text ==
              'stored',
        );
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(1))
              .controller!
              .text,
          'storedpw',
        );
      });
    } finally {
      if (!storage.readGate!.isCompleted) storage.readGate!.complete();
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'manual Connect waits for SQLite port while credentials are locked',
    (tester) async {
      late Completer<void> releaseDb;
      late Completer<void> dbBlocked;
      Future<void>? transaction;
      late _GatedSecureStorage storage;
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          releaseDb = Completer<void>();
          dbBlocked = Completer<void>();
          storage = _GatedSecureStorage({
            'soulseek_username': 'stored',
            'soulseek_password': 'storedpw',
          })..readGateKey = 'soulseek_username';
          storage.readGate = Completer<void>();
          FlutterSecureStoragePlatform.instance = storage;

          await SoulseekSettingsRepository.instance
              .setListenPort(50123)
              .timeout(const Duration(seconds: 8));
          final db = await AppDatabase.instance.database;
          transaction = db.transaction((txn) async {
            dbBlocked.complete();
            await releaseDb.future.timeout(const Duration(seconds: 8));
          });
          await dbBlocked.future.timeout(const Duration(seconds: 8));
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField).at(0), 'manual');
          await tester.enterText(find.byType(TextField).at(1), 'manualpw');
          await tester.tap(find.text('Connect'));
          await tester.pump();
          expect(startServiceCalls, 0);
          expect(connectCalls, 0);
          releaseDb.complete();
          await transaction?.timeout(const Duration(seconds: 8));
          await until(tester, () => connectCalls == 1);
          expect(lastConnectListenPort, 50123);
          expect(storage.readGate!.isCompleted, isFalse);
          storage.readGate!.complete();
          connectReply.complete({'username': 'manual', 'state': 'CONNECTED'});
          await until(
            tester,
            () => find.text('Disconnect').evaluate().isNotEmpty,
          );
        });
      } finally {
        if (!releaseDb.isCompleted) releaseDb.complete();
        if (!storage.readGate!.isCompleted) storage.readGate!.complete();
        await tester.runAsync(() async {
          await transaction?.timeout(const Duration(seconds: 8));
        });
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  for (final newerConnect in [false, true]) {
    testWidgets('Generate native sync cannot supersede '
        '${newerConnect ? "new Connect" : "Clear"}', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          nativeSettingsGate = Completer<void>();
          nativeSettingsStarted = Completer<void>();

          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Generate account'));
          await until(tester, () => nativeSettingsStarted!.isCompleted);
          if (newerConnect) {
            await tester.enterText(find.byType(TextField).at(0), 'manual');
            await tester.enterText(find.byType(TextField).at(1), 'manualpw');
            await tester.tap(find.text('Connect'));
            await until(tester, () => connectCalls == 1);
          } else {
            await clearAccount(tester);
            await until(
              tester,
              () => find.text('Credentials cleared').evaluate().isNotEmpty,
            );
            expect(
              await SoulseekCredentials.load().timeout(
                const Duration(seconds: 8),
              ),
              isNull,
            );
          }
          nativeSettingsGate!.complete();
          // Native completion resumes the old generation continuation.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(connectCalls, newerConnect ? 1 : 0);
          if (newerConnect) {
            expect(connectUsernames, ['manual']);
            connectReply.complete({'username': 'manual', 'state': 'CONNECTED'});
            await until(
              tester,
              () => find.text('Disconnect').evaluate().isNotEmpty,
            );
            expect(
              (await SoulseekCredentials.load().timeout(
                const Duration(seconds: 8),
              ))?.username,
              'manual',
            );
          } else {
            expect(
              await SoulseekCredentials.load().timeout(
                const Duration(seconds: 8),
              ),
              isNull,
            );
            expect(
              tester
                  .widget<TextField>(find.byType(TextField).first)
                  .controller!
                  .text,
              isEmpty,
            );
          }
        });
      } finally {
        if (!nativeSettingsGate!.isCompleted) nativeSettingsGate!.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets(
    'obsolete startService preserves newer account connection events',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          startServiceGate = Completer<void>();
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await until(
            tester,
            () =>
                tester
                    .widget<TextField>(find.byType(TextField).first)
                    .controller!
                    .text ==
                'user',
          );
          await tester.tap(find.text('Connect'));
          await until(tester, () => startServiceCalls == 1);
          // Another page starts an account command and publishes its connection.
          SoulseekCredentials.beginAccountIntent();
          await pushConnectionEvent('CONNECTED');
          await until(
            tester,
            () => find.text('Disconnect').evaluate().isNotEmpty,
          );
          startServiceGate!.complete();
          // Method-channel replies and broadcast delivery need real event-loop
          // turns in runAsync; advancing the widget clock alone does not drain
          // them. Wait for the reply continuation before checking live state.
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(connectCalls, 0);
          expect(find.text('Disconnect'), findsOneWidget);
          await pushConnectionEvent('RECONNECTING');
          await until(tester, () => find.text('Cancel').evaluate().isNotEmpty);
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Cancel'), findsOneWidget);
        });
      } finally {
        if (!startServiceGate!.isCompleted) startServiceGate!.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('Clear preserves live connection and subsequent native events', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);
        connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
        await until(
          tester,
          () => find.text('Disconnect').evaluate().isNotEmpty,
        );
        await clearAccount(tester);
        await until(
          tester,
          () => find.text('Credentials cleared').evaluate().isNotEmpty,
        );
        expect(disconnectCalls, 0);
        expect(find.text('Disconnect'), findsOneWidget);
        await pushConnectionEvent('RECONNECTING');
        await until(tester, () => find.text('Cancel').evaluate().isNotEmpty);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Cancel'), findsOneWidget);
        await pushConnectionEvent('CONNECTED');
        await until(
          tester,
          () => find.text('Disconnect').evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Disconnect'), findsOneWidget);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final connectNewDraft in [false, true]) {
    testWidgets(
      'late Clear preserves newer ${connectNewDraft ? "Connect" : "draft"}',
      (tester) async {
        late _GatedSecureStorage storage;
        await tester.binding.setSurfaceSize(const Size(1000, 3000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        try {
          await tester.runAsync(() async {
            storage = _GatedSecureStorage({
              'soulseek_username': 'user',
              'soulseek_password': 'pass',
            });
            FlutterSecureStoragePlatform.instance = storage;

            await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
            await until(
              tester,
              () =>
                  tester
                      .widget<TextField>(find.byType(TextField).first)
                      .controller!
                      .text ==
                  'user',
            );
            storage.deleteGate = Completer<void>();
            await clearAccount(tester);
            await until(tester, () => storage.deleteStarted.isCompleted);
            await tester.enterText(find.byType(TextField).at(0), 'newdraft');
            await tester.enterText(find.byType(TextField).at(1), 'newpw');
            if (connectNewDraft) {
              await tester.tap(find.text('Connect'));
              await until(tester, () => connectCalls == 1);
              connectReply.complete({
                'username': 'newdraft',
                'state': 'CONNECTED',
              });
            }
            storage.deleteGate!.complete();
            await until(
              tester,
              () => find
                  .text(connectNewDraft ? 'Disconnect' : 'Credentials cleared')
                  .evaluate()
                  .isNotEmpty,
            );
            expect(
              tester
                  .widget<TextField>(find.byType(TextField).first)
                  .controller!
                  .text,
              'newdraft',
            );
            expect(
              tester
                  .widget<TextField>(find.byType(TextField).at(1))
                  .controller!
                  .text,
              'newpw',
            );
            if (connectNewDraft) {
              expect(find.text('Connected'), findsOneWidget);
              expect(
                (await SoulseekCredentials.load().timeout(
                  const Duration(seconds: 8),
                ))?.username,
                'newdraft',
              );
            } else {
              expect(find.text('Save'), findsOneWidget);
            }
          });
        } finally {
          if (storage.deleteGate != null && !storage.deleteGate!.isCompleted) {
            storage.deleteGate!.complete();
          }
          await tester.pumpWidget(const SizedBox.shrink());
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }

  testWidgets(
    'snapshot DISCONNECTED при первом bind не сбрасывает «Connecting…» — '
    'первое нажатие доводит подключение до конца',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);

          // onServiceConnected → snapshot состояния ещё не созданного клиента.
          await pushConnectionEvent('DISCONNECTED');
          await tester.pump();

          // Раньше здесь кнопка снова становилась «Connect», статус —
          // «Disconnected», и пользователь жал второй раз.
          expect(find.text('Connect'), findsNothing);
          expect(find.text('Disconnected'), findsNothing);

          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          // Полный прогон идёт параллельно с другими файлами: фиксированных
          // 100 мс на обработку ответа иногда не хватает.
          for (
            var i = 0;
            i < 60 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          expect(find.text('Connected'), findsOneWidget);
          // После входа единственная кнопка статуса — Disconnect.
          expect(find.text('Disconnect'), findsOneWidget);
          expect(find.text('Connect'), findsNothing);
          expect(connectCalls, 1);
          expect(find.textContaining("couldn't be saved"), findsNothing);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'статус повтора не перезаписывается поздним FAILED от первой попытки',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          connectFailures = 1;
          await openPageAndTapConnect(tester);

          for (
            var i = 0;
            i < 20 && find.text('Retrying (1/3)…').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Retrying (1/3)…'), findsOneWidget);
          expect(find.text('Cancel'), findsOneWidget);

          // Натив присылает FAILED уже после того, как Dart начал ждать
          // вторую попытку. Статус повтора и кнопка Cancel должны остаться.
          await pushConnectionEvent('FAILED', message: 'Connect failed');
          await tester.pump();
          expect(find.text('Retrying (1/3)…'), findsOneWidget);
          expect(find.text('Connect failed'), findsNothing);
          expect(find.text('Cancel'), findsOneWidget);

          for (var i = 0; i < 60 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            await tester.pump();
          }
          expect(connectCalls, 2);

          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsOneWidget);
          expect(find.text('Retrying (1/3)…'), findsNothing);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'разрыв во время сохранения учётных данных после входа обновляет карточку',
    (tester) async {
      final storage = _GatedSecureStorage({
        'soulseek_username': 'user',
        'soulseek_password': 'pass',
      });
      storage.writeGate = Completer<void>();
      FlutterSecureStoragePlatform.instance = storage;

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});

          for (var i = 0; i < 40 && !storage.writeStarted.isCompleted; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(storage.writeStarted.isCompleted, isTrue);

          await pushConnectionEvent(
            'DISCONNECTED',
            message: 'Disconnected: this account signed in from another device',
          );
          await tester.pump();

          // Запись завершается уже после разрыва: поздний успех логина
          // не должен вернуть карточку в Connected.
          storage.writeGate!.complete();
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          expect(find.text('Connected'), findsNothing);
          expect(find.text('Disconnect'), findsNothing);
          expect(find.text('Connect'), findsOneWidget);
          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'завершение первой записи не сбрасывает состояние второго Connect',
    (tester) async {
      final storage = _GatedSecureStorage({
        'soulseek_username': 'user',
        'soulseek_password': 'pass',
      });
      storage.writeGate = Completer<void>();
      FlutterSecureStoragePlatform.instance = storage;

      final first = Completer<Map<String, Object?>>();
      final second = Completer<Map<String, Object?>>();
      connectReplies.addAll([first, second]);

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);

          first.complete({'username': 'user', 'state': 'CONNECTED'});
          for (var i = 0; i < 40 && !storage.writeStarted.isCompleted; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(storage.writeStarted.isCompleted, isTrue);

          await pushConnectionEvent(
            'DISCONNECTED',
            message: 'Disconnected: this account signed in from another device',
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.text('Connect'), findsOneWidget);

          // Второй Connect ещё ждёт ответа, пока первая запись заблокирована.
          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 20 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 2);
          await tester.pump();
          expect(find.text('Cancel'), findsOneWidget);

          // Завершение первой записи не должно применить первый ответ
          // к уже запущенной второй команде.
          storage.writeGate!.complete();
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsNothing);
          expect(find.text('Disconnect'), findsNothing);
          expect(find.text('Cancel'), findsOneWidget);

          second.complete({'username': 'user', 'state': 'CONNECTED'});
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsOneWidget);
          expect(find.text('Cancel'), findsNothing);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'DISCONNECTED после CONNECTED, но до ответа connect не теряется',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);

          // Событие CONNECTED приходит раньше ответа метода connect.
          await pushConnectionEvent('CONNECTED');
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.text('Connected'), findsOneWidget);

          await pushConnectionEvent(
            'DISCONNECTED',
            message: 'Disconnected: this account signed in from another device',
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.text('Connected'), findsNothing);
          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );

          // Поздний успешный ответ не должен вернуть Connected.
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsNothing);
          expect(find.text('Disconnect'), findsNothing);
          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('задержанная запись не перезаписывает новый аккаунт', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'user',
      'soulseek_password': 'pass',
    });
    storage.writeGate = Completer<void>();
    FlutterSecureStoragePlatform.instance = storage;

    final first = Completer<Map<String, Object?>>();
    final second = Completer<Map<String, Object?>>();
    connectReplies.addAll([first, second]);

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);

        first.complete({'username': 'user', 'state': 'CONNECTED'});
        for (var i = 0; i < 40 && !storage.writeStarted.isCompleted; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(storage.writeStarted.isCompleted, isTrue);

        await pushConnectionEvent(
          'DISCONNECTED',
          message: 'Disconnected: this account signed in from another device',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();

        await tester.enterText(find.byType(TextField).at(0), 'newuser');
        await tester.enterText(find.byType(TextField).at(1), 'newpass');
        await tester.pump();
        await tester.tap(find.text('Connect'));
        for (var i = 0; i < 20 && connectCalls < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(connectCalls, 2);
        second.complete({'username': 'newuser', 'state': 'CONNECTED'});

        // Обе записи завершаются: старая не должна переиграть новую.
        storage.writeGate!.complete();
        for (var i = 0; i < 80; i++) {
          final quick = await SoulseekCredentials.loadUsernameQuick();
          if (quick == 'newuser' &&
              storage.data['soulseek_username'] == 'newuser') {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }

        final stored = await SoulseekCredentials.load();
        expect(stored?.username, 'newuser');
        expect(stored?.password, 'newpass');
        expect(await SoulseekCredentials.loadUsernameQuick(), 'newuser');
        expect(storage.data['soulseek_username'], 'newuser');
        expect(storage.data['soulseek_password'], 'newpass');
        for (
          var i = 0;
          i < 40 && find.text('Connected').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Connected'), findsOneWidget);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'завершение отменённой команды не сбрасывает разрыв нового соединения',
    (tester) async {
      final first = Completer<Map<String, Object?>>();
      final second = Completer<Map<String, Object?>>();
      connectReplies.addAll([first, second]);

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          await tester.tap(find.text('Cancel'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();

          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 20 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 2);

          await pushConnectionEvent('CONNECTED');
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.text('Connected'), findsOneWidget);

          // Отменённая команда завершается и не должна сбросить успех второй.
          first.complete({'username': 'user', 'state': 'CONNECTED'});
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();

          await pushConnectionEvent(
            'DISCONNECTED',
            message: 'Disconnected: this account signed in from another device',
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );

          second.complete({'username': 'user', 'state': 'CONNECTED'});
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsNothing);
          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('поздний ответ отменённой команды не рвёт новое соединение', (
    tester,
  ) async {
    final first = Completer<Map<String, Object?>>();
    final second = Completer<Map<String, Object?>>();
    connectReplies.addAll([first, second]);

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);
        await tester.tap(find.text('Cancel'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(disconnectCalls, 1);

        await tester.tap(find.text('Connect'));
        for (var i = 0; i < 20 && connectCalls < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(connectCalls, 2);
        second.complete({'username': 'user', 'state': 'CONNECTED'});
        for (
          var i = 0;
          i < 40 && find.text('Connected').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Connected'), findsOneWidget);

        // Первая команда всё ещё в _cancelledCommands, но её давнее
        // завершение не должно скрывать разрыв нового соединения.
        await pushConnectionEvent(
          'DISCONNECTED',
          message: 'Disconnected: this account signed in from another device',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(
          find.text('Disconnected: this account signed in from another device'),
          findsOneWidget,
        );

        first.complete({'username': 'user', 'state': 'CONNECTED'});
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(disconnectCalls, 1);
        expect(find.text('Connected'), findsNothing);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('старый успешный ответ не скрывает автопереподключение', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'user',
      'soulseek_password': 'pass',
    });
    storage.writeGate = Completer<void>();
    FlutterSecureStoragePlatform.instance = storage;

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);
        connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
        for (var i = 0; i < 40 && !storage.writeStarted.isCompleted; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(storage.writeStarted.isCompleted, isTrue);

        await pushConnectionEvent('RECONNECTING');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        await pushConnectionEvent('CONNECTING');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Connected'), findsNothing);

        storage.writeGate!.complete();
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Connected'), findsNothing);
        expect(find.text('Disconnect'), findsNothing);
        expect(find.text('Cancel'), findsOneWidget);

        await pushConnectionEvent('CONNECTED');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text('Connected'), findsOneWidget);
        expect(find.text('Cancel'), findsNothing);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('очистка аккаунта не возвращает задержанную запись', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'user',
      'soulseek_password': 'pass',
    });
    storage.writeGate = Completer<void>();
    FlutterSecureStoragePlatform.instance = storage;

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);
        connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
        for (var i = 0; i < 40 && !storage.writeStarted.isCompleted; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(storage.writeStarted.isCompleted, isTrue);

        final clearFuture = SoulseekCredentials.clear();
        storage.writeGate!.complete();
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        await clearFuture;
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }

        expect(await SoulseekCredentials.load(), isNull);
        expect(await SoulseekCredentials.loadUsernameQuick(), isNull);
        expect(storage.data, isEmpty);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('сбой следующей записи не оставляет учётные данные после clear', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'olduser',
      'soulseek_password': 'oldpass',
    });
    storage.writeGate = Completer<void>();
    storage.failWriteValue = 'newuser';
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await AppDatabase.instance.setSetting(
        SoulseekCredentials.dbKeyUsername,
        'olduser',
      );

      // Задержанная запись уже в очереди, когда приходит clear.
      final delayedSave = SoulseekCredentials.save(
        username: 'staleuser',
        password: 'stalepass',
      );
      for (var i = 0; i < 40 && !storage.writeStarted.isCompleted; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(storage.writeStarted.isCompleted, isTrue);

      // clear стоит за задержанной записью, а следующая запись падает на
      // первом обращении к secure storage. Раньше clear вытеснялся ею и
      // оставлял логин одного аккаунта с паролем другого.
      final clearFuture = SoulseekCredentials.clear();
      final failingSave = SoulseekCredentials.save(
        username: 'newuser',
        password: 'newpass',
      );
      final failure = expectLater(
        failingSave,
        throwsA(isA<PlatformException>()),
      );

      storage.writeGate!.complete();
      for (var i = 0; i < 40; i++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await clearFuture;
      await failure;
      await delayedSave;

      expect(await SoulseekCredentials.load(), isNull);
      expect(await SoulseekCredentials.loadUsernameQuick(), isNull);
      expect(storage.data, isEmpty);
    });
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('сбой посреди записи сохраняет прежнюю пару', (tester) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'olduser',
      'soulseek_password': 'oldpass',
    });
    storage.failWriteValue = 'newpass';
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await AppDatabase.instance.setSetting(
        SoulseekCredentials.dbKeyUsername,
        'olduser',
      );

      await expectLater(
        SoulseekCredentials.save(username: 'newuser', password: 'newpass'),
        throwsA(isA<PlatformException>()),
      );

      final stored = await SoulseekCredentials.load();
      expect(stored?.username, 'olduser');
      expect(stored?.password, 'oldpass');
      expect(await SoulseekCredentials.loadUsernameQuick(), 'olduser');
      expect(storage.data['soulseek_username'], 'olduser');
      expect(storage.data['soulseek_password'], 'oldpass');
    });
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('ошибка SQLite не считается успешным сохранением', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'olduser',
      'soulseek_password': 'oldpass',
    });
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await AppDatabase.instance.setSetting(
        SoulseekCredentials.dbKeyUsername,
        'olduser',
      );
      final db = await AppDatabase.instance.database;
      await db.execute('''
        CREATE TRIGGER fail_soulseek_username
        BEFORE INSERT ON settings
        WHEN NEW.key = 'soulseek_username'
        BEGIN
          SELECT RAISE(ABORT, 'sqlite write failed');
        END
      ''');
      try {
        await expectLater(
          SoulseekCredentials.save(username: 'newuser', password: 'newpass'),
          throwsA(anything),
        );

        // save() обязан сообщить о сбое и вернуть прежнюю пару в оба
        // хранилища, а не оставить новый логин со старым SQLite.
        final stored = await SoulseekCredentials.load();
        expect(stored?.username, 'olduser');
        expect(stored?.password, 'oldpass');
        expect(await SoulseekCredentials.loadUsernameQuick(), 'olduser');
        expect(storage.data['soulseek_username'], 'olduser');
        expect(storage.data['soulseek_password'], 'oldpass');
      } finally {
        await db.execute('DROP TRIGGER IF EXISTS fail_soulseek_username');
      }
    });
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('чтение во время записи не смешивает логин и пароль', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'olduser',
      'soulseek_password': 'oldpass',
    });
    storage.passwordGate = Completer<void>();
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await AppDatabase.instance.setSetting(
        SoulseekCredentials.dbKeyUsername,
        'olduser',
      );
      final saveFuture = SoulseekCredentials.save(
        username: 'newuser',
        password: 'newpass',
      );
      for (
        var i = 0;
        i < 40 && storage.data['soulseek_username'] != 'newuser';
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(storage.data['soulseek_username'], 'newuser');
      expect(storage.data['soulseek_password'], 'oldpass');

      var readCompleted = false;
      final readFuture = SoulseekCredentials.load().then((value) {
        readCompleted = true;
        return value;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(readCompleted, isFalse);

      storage.passwordGate!.complete();
      await tester.pump();
      final stored = await readFuture;
      expect(await saveFuture, isTrue);
      expect(stored?.username, 'newuser');
      expect(stored?.password, 'newpass');
      expect(storage.data['soulseek_username'], 'newuser');
      expect(storage.data['soulseek_password'], 'newpass');
    });
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('запись со старой страницы не перезаписывает новый аккаунт', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'user',
      'soulseek_password': 'pass',
    });
    storage.writeGate = Completer<void>();
    FlutterSecureStoragePlatform.instance = storage;

    final first = Completer<Map<String, Object?>>();
    final second = Completer<Map<String, Object?>>();
    connectReplies.addAll([first, second]);

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);
        first.complete({'username': 'user', 'state': 'CONNECTED'});
        for (var i = 0; i < 40 && !storage.writeStarted.isCompleted; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(storage.writeStarted.isCompleted, isTrue);

        // Старая страница ещё пишет; закрываем её и открываем новую.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
        for (
          var i = 0;
          i < 40 && find.text('Connect').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Connect'), findsOneWidget);
        await tester.enterText(find.byType(TextField).at(0), 'newuser');
        await tester.enterText(find.byType(TextField).at(1), 'newpass');
        await tester.pump();
        await tester.tap(find.text('Connect'));
        for (var i = 0; i < 20 && connectCalls < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(connectCalls, 2);
        second.complete({'username': 'newuser', 'state': 'CONNECTED'});

        storage.writeGate!.complete();
        for (var i = 0; i < 80; i++) {
          final quick = await SoulseekCredentials.loadUsernameQuick();
          if (quick == 'newuser' &&
              storage.data['soulseek_username'] == 'newuser') {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }

        final stored = await SoulseekCredentials.load();
        expect(stored?.username, 'newuser');
        expect(stored?.password, 'newpass');
        expect(await SoulseekCredentials.loadUsernameQuick(), 'newuser');
        expect(storage.data['soulseek_username'], 'newuser');
        expect(storage.data['soulseek_password'], 'newpass');
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('ответ старой страницы не блокирует сохранение нового входа', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'olduser',
      'soulseek_password': 'oldpass',
    });
    FlutterSecureStoragePlatform.instance = storage;

    final first = Completer<Map<String, Object?>>();
    final second = Completer<Map<String, Object?>>();
    connectReplies.addAll([first, second]);

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);

        // Закрываем страницу до ответа первого Connect: его продолжение
        // останется в старом State и попытается сохранить старый аккаунт.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
        for (
          var i = 0;
          i < 40 && find.text('Connect').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Connect'), findsOneWidget);
        await tester.enterText(find.byType(TextField).at(0), 'newuser');
        await tester.enterText(find.byType(TextField).at(1), 'newpass');
        await tester.pump();
        await tester.tap(find.text('Connect'));
        for (var i = 0; i < 20 && connectCalls < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(connectCalls, 2);

        // Старый ответ приходит первым и не должен сдвинуть поколение
        // записи, из-за которого новая страница пропустит сохранение.
        first.complete({'username': 'olduser', 'state': 'CONNECTED'});
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
        second.complete({'username': 'newuser', 'state': 'CONNECTED'});

        for (var i = 0; i < 80; i++) {
          final quick = await SoulseekCredentials.loadUsernameQuick();
          if (quick == 'newuser' &&
              storage.data['soulseek_username'] == 'newuser') {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }

        final stored = await SoulseekCredentials.load();
        expect(stored?.username, 'newuser');
        expect(stored?.password, 'newpass');
        expect(await SoulseekCredentials.loadUsernameQuick(), 'newuser');
        expect(storage.data['soulseek_username'], 'newuser');
        expect(storage.data['soulseek_password'], 'newpass');
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'поздний ответ старого Connect не перезаписывает сохранённый аккаунт',
    (tester) async {
      final storage = _GatedSecureStorage({
        'soulseek_username': 'olduser',
        'soulseek_password': 'oldpass',
      });
      FlutterSecureStoragePlatform.instance = storage;

      final first = Completer<Map<String, Object?>>();
      connectReplies.add(first);

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);

          // Старый Connect остаётся без ответа, страница закрывается.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();

          // Новая страница сохраняет другой аккаунт вручную через Save.
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          for (
            var i = 0;
            i < 40 && find.text('Connect').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connect'), findsOneWidget);
          await tester.enterText(find.byType(TextField).at(0), 'newuser');
          await tester.enterText(find.byType(TextField).at(1), 'newpass');
          await tester.pump();
          for (var i = 0; i < 20 && find.text('Save').evaluate().isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Save'), findsOneWidget);
          final saveButton = tester.widget<InkWell>(
            find.ancestor(
              of: find.text('Save'),
              matching: find.byType(InkWell),
            ),
          );
          saveButton.onTap!();
          await tester.pump();

          for (var i = 0; i < 80; i++) {
            final quick = await SoulseekCredentials.loadUsernameQuick();
            if (quick == 'newuser' &&
                storage.data['soulseek_username'] == 'newuser') {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(await SoulseekCredentials.loadUsernameQuick(), 'newuser');
          expect(storage.data['soulseek_username'], 'newuser');

          // Поздний ответ старого Connect не должен вернуть olduser.
          first.complete({'username': 'olduser', 'state': 'CONNECTED'});
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          final stored = await SoulseekCredentials.load();
          expect(stored?.username, 'newuser');
          expect(stored?.password, 'newpass');
          expect(await SoulseekCredentials.loadUsernameQuick(), 'newuser');
          expect(storage.data['soulseek_username'], 'newuser');
          expect(storage.data['soulseek_password'], 'newpass');
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'явный Save после ответа старого Connect оставляет новый аккаунт',
    (tester) async {
      final storage = _GatedSecureStorage({
        'soulseek_username': 'olduser',
        'soulseek_password': 'oldpass',
      });
      FlutterSecureStoragePlatform.instance = storage;

      final first = Completer<Map<String, Object?>>();
      connectReplies.add(first);

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();

          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          for (
            var i = 0;
            i < 40 && find.text('Connect').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          await tester.enterText(find.byType(TextField).at(0), 'newuser');
          await tester.enterText(find.byType(TextField).at(1), 'newpass');
          await tester.pump();

          // Сначала завершается старый Connect и сохраняет olduser.
          first.complete({'username': 'olduser', 'state': 'CONNECTED'});
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(storage.data['soulseek_username'], 'olduser');

          // Затем явный Save нового аккаунта должен остаться последним.
          for (var i = 0; i < 20 && find.text('Save').evaluate().isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Save'), findsOneWidget);
          final saveButton = tester.widget<InkWell>(
            find.ancestor(
              of: find.text('Save'),
              matching: find.byType(InkWell),
            ),
          );
          saveButton.onTap!();
          for (var i = 0; i < 80; i++) {
            final quick = await SoulseekCredentials.loadUsernameQuick();
            if (quick == 'newuser' &&
                storage.data['soulseek_username'] == 'newuser') {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          final stored = await SoulseekCredentials.load();
          expect(stored?.username, 'newuser');
          expect(stored?.password, 'newpass');
          expect(await SoulseekCredentials.loadUsernameQuick(), 'newuser');
          expect(storage.data['soulseek_username'], 'newuser');
          expect(storage.data['soulseek_password'], 'newpass');
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('поздний успех отменённого Connect не снимает защиту нового', (
    tester,
  ) async {
    final first = Completer<Map<String, Object?>>();
    final second = Completer<Map<String, Object?>>();
    connectReplies.addAll([first, second]);

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);
        await tester.tap(find.text('Cancel'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();

        await tester.tap(find.text('Connect'));
        for (var i = 0; i < 20 && connectCalls < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(connectCalls, 2);

        // Поздний успех отменённой команды не должен разрешить принять
        // устаревший FAILED за состояние новой команды.
        first.complete({'username': 'user', 'state': 'CONNECTED'});
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
        await pushConnectionEvent('FAILED', message: 'Connect failed');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Connection failed'), findsNothing);

        second.complete({'username': 'user', 'state': 'CONNECTED'});
        for (
          var i = 0;
          i < 40 && find.text('Connected').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Connected'), findsOneWidget);
        expect(find.text('Connection failed'), findsNothing);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'позднее завершение старого disconnect не скрывает разрыв нового',
    (tester) async {
      disconnectGate = Completer<void>();
      final first = Completer<Map<String, Object?>>();
      final second = Completer<Map<String, Object?>>();
      connectReplies.addAll([first, second]);

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          await tester.tap(find.text('Cancel'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(disconnectCalls, 1);

          // Успешный ответ отменённой команды запускает собственный
          // disconnect; он ещё выполняется, когда начинается новый вход.
          first.complete({'username': 'user', 'state': 'CONNECTED'});
          for (var i = 0; i < 40 && disconnectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(disconnectCalls, 2);

          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 20 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 2);
          await pushConnectionEvent('CONNECTED');
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.text('Connected'), findsOneWidget);

          // Старый disconnect завершается уже после CONNECTED новой
          // команды. Он не должен сбросить защиту и скрыть её разрыв.
          disconnectGate!.complete();
          for (var i = 0; i < 20; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          await pushConnectionEvent(
            'DISCONNECTED',
            message: 'Disconnected: this account signed in from another device',
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );

          second.complete({'username': 'user', 'state': 'CONNECTED'});
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsNothing);
          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );
          expect(disconnectCalls, 2);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'закрытая страница не отправляет старый connect после нового входа',
    (tester) async {
      final serviceGate = Completer<void>();
      startServiceGate = serviceGate;

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 20 && startServiceCalls < 1; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(startServiceCalls, 1);

          // Закрываем страницу до завершения startService. Новую страницу
          // не должна задерживать та же заглушка.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          startServiceGate = null;

          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          await tester.enterText(find.byType(TextField).at(0), 'newuser');
          await tester.enterText(find.byType(TextField).at(1), 'newpass');
          await tester.pump();
          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 20 && connectCalls < 1; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 1);
          expect(connectUsernames, ['newuser']);
          connectReply.complete({'username': 'newuser', 'state': 'CONNECTED'});
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsOneWidget);

          serviceGate.complete();
          for (var i = 0; i < 20; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 1);
          expect(connectUsernames, ['newuser']);
        });
      } finally {
        if (!serviceGate.isCompleted) serviceGate.complete();
        startServiceGate = null;
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'Save and reconnect отправляет подтверждённую пару, а не поздний черновик',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsOneWidget);

          await tester.enterText(find.byType(TextField).at(0), 'saveduser');
          await tester.enterText(find.byType(TextField).at(1), 'savedpass');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Save and reconnect'), findsOneWidget);

          final gate = Completer<void>();
          disconnectGate = gate;
          await tester.tap(find.text('Save and reconnect'));
          for (var i = 0; i < 20 && disconnectCalls < 1; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(disconnectCalls, 1);

          // Пользователь правит поля, пока идёт разрыв; подтверждена
          // прежняя пара.
          await tester.enterText(find.byType(TextField).at(0), 'draftuser');
          await tester.enterText(find.byType(TextField).at(1), 'draftpass');
          await tester.pump();
          gate.complete();
          disconnectGate = null;

          for (var i = 0; i < 40 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 2);
          expect(connectUsernames.last, 'saveduser');
        });
      } finally {
        disconnectGate?.complete();
        disconnectGate = null;
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('поздняя начальная загрузка не затирает введённые поля', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({});
    storage.writeGate = Completer<void>();
    FlutterSecureStoragePlatform.instance = storage;

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        final pendingSave = SoulseekCredentials.save(
          username: 'stored',
          password: 'storedpw',
        );
        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();

        await tester.enterText(find.byType(TextField).at(0), 'typed');
        await tester.enterText(find.byType(TextField).at(1), 'typedpw');
        await tester.pump();

        storage.writeGate!.complete();
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        await pendingSave;
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }

        final fields = tester
            .widgetList<TextField>(find.byType(TextField))
            .toList();
        expect(fields[0].controller?.text, 'typed');
        expect(fields[1].controller?.text, 'typedpw');
        expect(find.text('Save'), findsOneWidget);
      });
    } finally {
      if (!storage.writeGate!.isCompleted) storage.writeGate!.complete();
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('неудачный откат не отдаёт смешанную пару', (tester) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'olduser',
      'soulseek_password': 'oldpass',
    });
    storage.failWrite = (key, value) =>
        (key == 'soulseek_password' && value == 'newpass') ||
        (key == 'soulseek_username' && value == 'olduser');
    FlutterSecureStoragePlatform.instance = storage;

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        try {
          await expectLater(
            SoulseekCredentials.save(username: 'newuser', password: 'newpass'),
            throwsA(isA<PlatformException>()),
          );
          expect(await SoulseekCredentials.load(), isNull);
        } finally {
          storage.failWrite = null;
          await SoulseekCredentials.clear();
        }
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'английская карточка показывает причину разрыва, не Connect failed',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();

          await pushConnectionEvent('CONNECTED');
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.text('Connected'), findsOneWidget);

          await pushConnectionEvent(
            'DISCONNECTED',
            message: 'Disconnected: this account signed in from another device',
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();

          expect(
            find.text(
              'Disconnected: this account signed in from another device',
            ),
            findsOneWidget,
          );
          expect(find.text('Connect failed'), findsNothing);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('русская карточка показывает причину разрыва', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          wrap(const SoulseekSettingsPage(), locale: const Locale('ru')),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        await pushConnectionEvent('CONNECTED');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text('Подключено'), findsOneWidget);

        await pushConnectionEvent(
          'DISCONNECTED',
          message: 'Disconnected: this account signed in from another device',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();

        expect(
          find.text(
            'Подключение прервано: этот аккаунт вошёл с другого устройства',
          ),
          findsOneWidget,
        );
        expect(find.text('Connect failed'), findsNothing);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('провал команды после промежуточного CONNECTING не оставляет '
      'кнопку залипшей в «Connecting…»', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);

        await pushConnectionEvent('CONNECTING');
        await pushConnectionEvent('DISCONNECTED');
        await tester.pump();

        connectError = PlatformException(
          code: 'LoginRejectedException',
          message: 'rejected',
          details: {'retryable': false},
        );
        connectReply.complete(const {});
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();

        expect(find.text('Connection failed'), findsOneWidget);
        expect(find.text('Connect'), findsOneWidget);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  // Сбой secure storage у пользователя 3.0.0-beta (NPE в плагине) раньше
  // обрывал Connect ещё до вызова натива — Soulseek был недоступен совсем.
  testWidgets('сбой записи в secure storage не блокирует подключение — '
      'пользователь только предупреждается', (tester) async {
    // Мок плагина пишет прямо в эту Map: неизменяемая → write() бросает,
    // чтение (предзаполнение полей) работает.
    FlutterSecureStorage.setMockInitialValues(
      Map.unmodifiable({
        'soulseek_username': 'user',
        'soulseek_password': 'pass',
      }),
    );
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);

        connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();

        expect(find.text('Connected'), findsOneWidget);
        expect(find.textContaining("couldn't be saved"), findsOneWidget);
        expect(connectCalls, 1);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });
  // ═══════════════════════════════════════════════════════════════════════
  //  Редизайн: одна кнопка статуса, Advanced, лист загрузок
  // ═══════════════════════════════════════════════════════════════════════

  testWidgets(
    'Cancel во время подключения: строка статуса скрыта, поздний ответ '
    'connect не применяется и разрывается',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          expect(find.text('Cancel'), findsOneWidget);
          expect(find.text('Connecting…'), findsOneWidget);

          // Без соединения строка статуса не показывается — только Connect.
          await tester.tap(find.text('Cancel'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.text('Connecting…'), findsNothing);
          expect(find.text('Disconnected'), findsNothing);
          expect(find.text('Connect'), findsOneWidget);

          // Натив всё-таки вошёл — страница не показывает «Connected»
          // и разрывает это соединение.
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          expect(find.text('Connected'), findsNothing);
          expect(find.text('Connect'), findsOneWidget);
          expect(disconnectCalls, 2);
          expect(find.textContaining('Connection failed'), findsNothing);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'после входа логин в статусе, Save появляется только после правки',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Connect'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          // Сохранение кредов идёт перед сменой карточки на Connected:
          // под параллельной нагрузкой фиксированной задержки мало.
          for (
            var i = 0;
            i < 60 && find.text('as user').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          expect(find.text('as user'), findsOneWidget);
          // Поля остаются (смена аккаунта); без правок кнопки сохранения нет.
          expect(find.text('Save'), findsNothing);
          expect(find.text('Save and reconnect'), findsNothing);

          await tester.enterText(find.byType(TextField).at(1), 'other');
          await tester.pump(const Duration(milliseconds: 400));
          final save = tester.widget<InkWell>(
            find.ancestor(
              of: find.text('Save and reconnect'),
              matching: find.byType(InkWell),
            ),
          );
          expect(save.onTap, isNotNull);

          // Вернули прежний пароль — правок нет, кнопка снова скрыта.
          await tester.enterText(find.byType(TextField).at(1), 'pass');
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Save and reconnect'), findsNothing);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('Advanced свёрнут по умолчанию и раскрывается по тапу', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        expect(find.text('Listener port'), findsNothing);
        expect(find.text('Clear account data'), findsNothing);

        // Свои слайдер и колесо подписаны для экранного диктора.
        final semantics = tester.ensureSemantics();
        await tester.pump();
        expect(find.bySemanticsLabel('Max file size'), findsOneWidget);
        expect(find.bySemanticsLabel('Parallel downloads'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Search timeout, seconds'),
          findsOneWidget,
        );
        semantics.dispose();

        await tester.tap(find.text('Show more'));
        await tester.pumpAndSettle();
        expect(find.text('Listener port'), findsOneWidget);
        expect(find.text('Clear account data'), findsOneWidget);
        expect(find.text('Show less'), findsOneWidget);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'Downloads: группы загрузок, формат из имени файла, упавшие прошлых '
    'сессий скрыты, Retry и Clear уходят в натив',
    (tester) async {
      transfersReply = [
        {
          'downloadId': 'dl_a',
          'state': 'DOWNLOADING',
          'bytesReceived': 50,
          'totalBytes': 100,
          'bytesPerSecond': 1024,
          'title': 'Song A',
          'artist': 'Artist A',
          'remoteFilename': r'music\Artist A\01 Song A.flac',
        },
        {
          'downloadId': 'dl_b',
          'state': 'FAILED',
          'message': 'Peer offline',
          'title': 'Song B',
          'artist': 'Artist B',
          'remoteFilename': 'music/Artist B/Song B.mp3',
        },
        // Упала в прошлом запуске (натив поднял из БД) — не показывается.
        {
          'downloadId': 'dl_c',
          'state': 'FAILED',
          'title': 'Song C',
          'remoteFilename': 'music/Artist C/Song C.mp3',
        },
        // Завершённая — уже в списке готовых треков, не в группах загрузок.
        {
          'downloadId': 'dl_d',
          'state': 'COMPLETED',
          'title': 'Song D',
          'remoteFilename': 'music/Artist D/Song D.mp3',
        },
      ];
      SoulseekSessionTransfers.instance.add('dl_b');
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(wrap(const DownloadsPage()));
          // Ответы getActiveTransfers и кэша приходят асинхронно.
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();

          expect(find.text('Downloading'), findsOneWidget);
          expect(find.text('Failed'), findsOneWidget);
          expect(find.textContaining('FLAC · Artist A · 50%'), findsOneWidget);
          expect(
            find.textContaining('MP3 · Artist B · Failed'),
            findsOneWidget,
          );
          expect(find.textContaining('Peer offline'), findsOneWidget);
          expect(find.text('Song C'), findsNothing);
          expect(find.text('Song D'), findsNothing);

          await tester.tap(find.byTooltip('Retry'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(retried, ['dl_b']);

          await tester.tap(find.text('Clear'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 100));
          expect(clearCalls, 1);
          expect(find.text('No downloads yet'), findsOneWidget);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  testWidgets('автопереподключение из натива (без команды): Cancel разрывает '
      'соединение', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        await pushConnectionEvent('RECONNECTING');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text('Reconnecting…'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        expect(disconnectCalls, 1);
        // Только snack «Disconnected» от обычного disconnect: без соединения
        // строка статуса скрыта.
        expect(find.text('Disconnected'), findsOneWidget);
        expect(find.text('Reconnecting…'), findsNothing);
        expect(find.text('Connect'), findsOneWidget);
        expect(connectCalls, 0);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'Cancel и сразу Connect: отменённая команда не применяет итог и не '
    'рвёт новое подключение',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);

          await tester.tap(find.text('Cancel'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(disconnectCalls, 1);

          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 20 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          await tester.pump();
          expect(connectCalls, 2);
          expect(find.text('Cancel'), findsOneWidget);

          // Обе нативные попытки возвращаются одним ответом.
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();

          expect(find.text('Connected'), findsOneWidget);
          expect(find.text('Disconnect'), findsOneWidget);
          // Отменённая команда не разорвала новое соединение.
          expect(disconnectCalls, 1);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'отменённая команда не отправляет connect после позднего startService',
    (tester) async {
      startServiceGate = Completer<void>();

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 40 && startServiceCalls < 1; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          await tester.pump();
          expect(startServiceCalls, 1);
          expect(connectCalls, 0);

          await tester.tap(find.text('Cancel'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();

          await tester.enterText(find.byType(TextField).at(0), 'newuser');
          await tester.enterText(find.byType(TextField).at(1), 'newpass');
          await tester.pump();
          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 40 && startServiceCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(startServiceCalls, 2);

          // Старый startService завершается уже после нового Connect:
          // старый логин не должен уйти в натив.
          startServiceGate!.complete();
          for (var i = 0; i < 40 && connectCalls == 0; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          connectReply.complete({'username': 'newuser', 'state': 'CONNECTED'});
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          expect(connectCalls, 1);
          expect(connectUsernames, ['newuser']);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'Save and reconnect с неверным паролем не затирает рабочие креды; '
    'новые сохраняются только после успешного входа',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          expect(find.text('Connected'), findsOneWidget);

          // Опечатка в пароле → кнопка предлагает переподключиться.
          // Кнопка появляется в группе через AnimatedSize — даём ей раскрыться,
          // иначе тап попадает мимо. Анимация стартует в кадре, где замечен
          // новый размер, поэтому сначала обычный кадр, потом время.
          await tester.enterText(find.byType(TextField).at(1), 'typo');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Save and reconnect'), findsOneWidget);

          connectError = PlatformException(
            code: 'LoginRejectedException',
            message: 'rejected',
            details: {'retryable': false},
          );
          await tester.tap(find.text('Save and reconnect'));
          for (var i = 0; i < 20 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();

          expect(disconnectCalls, greaterThanOrEqualTo(1));
          expect(find.text('Connection failed'), findsOneWidget);
          expect((await SoulseekCredentials.load())!.password, 'pass');

          // Успешный вход с новыми данными — теперь они сохраняются.
          connectError = null;
          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 20 && connectCalls < 3; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
          expect(find.text('Connected'), findsOneWidget);
          expect((await SoulseekCredentials.load())!.password, 'typo');
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'поздний Save and reconnect не побеждает более новый подтверждённый вход',
    (tester) async {
      final firstGate = Completer<void>();
      final secondGate = Completer<void>();
      disconnectGates.addAll([firstGate, secondGate]);

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(find.text('Connected'), findsOneWidget);

          await tester.enterText(find.byType(TextField).at(0), 'usera');
          await tester.enterText(find.byType(TextField).at(1), 'passa');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text('Save and reconnect'));
          for (var i = 0; i < 20 && disconnectCalls < 1; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(disconnectCalls, 1);

          // Второе подтверждение приходит, пока первый разрыв ещё висит.
          await tester.enterText(find.byType(TextField).at(0), 'userb');
          await tester.enterText(find.byType(TextField).at(1), 'passb');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text('Save and reconnect'));
          for (var i = 0; i < 20 && disconnectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(disconnectCalls, 2);

          // Второй разрыв завершается первым, B успевает войти.
          secondGate.complete();
          for (var i = 0; i < 40 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 2);
          expect(connectUsernames, ['user', 'userb']);
          expect(find.text('Connected'), findsOneWidget);

          // Поздний первый разрыв не должен отправить A поверх B.
          firstGate.complete();
          for (var i = 0; i < 20; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 2);
          expect(connectUsernames, ['user', 'userb']);
          expect(find.text('Connected'), findsOneWidget);

          final stored = await SoulseekCredentials.load();
          expect(stored?.username, 'userb');
          expect(stored?.password, 'passb');
          expect(await SoulseekCredentials.loadUsernameQuick(), 'userb');
        });
      } finally {
        if (!firstGate.isCompleted) firstGate.complete();
        if (!secondGate.isCompleted) secondGate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'первый разрыв может завершиться раньше второго — побеждает последний Save',
    (tester) async {
      final firstGate = Completer<void>();
      final secondGate = Completer<void>();
      disconnectGates.addAll([firstGate, secondGate]);

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await openPageAndTapConnect(tester);
          connectReply.complete({'username': 'user', 'state': 'CONNECTED'});
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          await tester.enterText(find.byType(TextField).at(0), 'usera');
          await tester.enterText(find.byType(TextField).at(1), 'passa');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text('Save and reconnect'));
          for (var i = 0; i < 20 && disconnectCalls < 1; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          await tester.enterText(find.byType(TextField).at(0), 'userb');
          await tester.enterText(find.byType(TextField).at(1), 'passb');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text('Save and reconnect'));
          for (var i = 0; i < 20 && disconnectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(disconnectCalls, 2);

          // A завершается первым, но её намерение уже устарело.
          firstGate.complete();
          for (var i = 0; i < 20; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 1);

          secondGate.complete();
          for (var i = 0; i < 40 && connectCalls < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          for (
            var i = 0;
            i < 40 && find.text('Connected').evaluate().isEmpty;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectUsernames, ['user', 'userb']);
          expect(connectCalls, 2);
          expect((await SoulseekCredentials.load())?.username, 'userb');
          expect(await SoulseekCredentials.loadUsernameQuick(), 'userb');
        });
      } finally {
        if (!firstGate.isCompleted) firstGate.complete();
        if (!secondGate.isCompleted) secondGate.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('поздний успех закрытой страницы не разрывает новый вход', (
    tester,
  ) async {
    final first = Completer<Map<String, Object?>>();
    final second = Completer<Map<String, Object?>>();
    connectReplies.addAll([first, second]);

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await openPageAndTapConnect(tester);
        await tester.tap(find.text('Cancel'));
        for (var i = 0; i < 20 && disconnectCalls < 1; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(disconnectCalls, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
        await tester.enterText(find.byType(TextField).at(0), 'newuser');
        await tester.enterText(find.byType(TextField).at(1), 'newpass');
        await tester.pump();
        await tester.tap(find.text('Connect'));
        for (var i = 0; i < 40 && connectCalls < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(connectCalls, 2);

        second.complete({'username': 'newuser', 'state': 'CONNECTED'});
        for (
          var i = 0;
          i < 40 && find.text('Connected').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Connected'), findsOneWidget);

        // Закрытая страница получает свой поздний успех уже после
        // нового входа и не должна отправлять disconnect в общий мост.
        first.complete({'username': 'user', 'state': 'CONNECTED'});
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(disconnectCalls, 1);
        expect(find.text('Connected'), findsOneWidget);
        expect((await SoulseekCredentials.load())?.username, 'newuser');
      });
    } finally {
      if (!first.isCompleted) {
        first.complete({'username': 'user', 'state': 'CONNECTED'});
      }
      if (!second.isCompleted) {
        second.complete({'username': 'newuser', 'state': 'CONNECTED'});
      }
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('очистка во время startService возвращает карточку в Connect', (
    tester,
  ) async {
    startServiceGate = Completer<void>();

    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      await tester.runAsync(() async {
        await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect'));
        await tester.pump();
        for (var i = 0; i < 40 && startServiceCalls < 1; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(startServiceCalls, 1);
        expect(connectCalls, 0);
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(find.text('Show more'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Clear account data'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Clear'));
        for (
          var i = 0;
          i < 40 && find.text('Credentials cleared').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(find.text('Credentials cleared'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Cancel'), findsNothing);
        expect(find.text('Connect'), findsOneWidget);

        startServiceGate!.complete();
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
        expect(connectCalls, 0);
        expect(find.text('Connect'), findsOneWidget);
        expect(find.text('Cancel'), findsNothing);
      });
    } finally {
      if (!startServiceGate!.isCompleted) startServiceGate!.complete();
      startServiceGate = null;
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'поздняя загрузка не возвращает данные в поля, которые очистил пользователь',
    (tester) async {
      final storage = _GatedSecureStorage({
        'soulseek_username': 'stored',
        'soulseek_password': 'storedpw',
      });
      storage.readGateKey = 'soulseek_username';
      storage.readGate = Completer<void>();
      FlutterSecureStoragePlatform.instance = storage;

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();

          await tester.enterText(find.byType(TextField).at(0), 'typed');
          await tester.enterText(find.byType(TextField).at(1), 'typedpw');
          await tester.pump();
          await tester.enterText(find.byType(TextField).at(0), '');
          await tester.enterText(find.byType(TextField).at(1), '');
          await tester.pump();

          storage.readGate!.complete();
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }

          final fields = tester
              .widgetList<TextField>(find.byType(TextField))
              .toList();
          expect(fields[0].controller?.text, isEmpty);
          expect(fields[1].controller?.text, isEmpty);
        });
      } finally {
        if (!storage.readGate!.isCompleted) storage.readGate!.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'ручной Connect при медленном чтении пары использует сохранённый порт',
    (tester) async {
      final storage = _GatedSecureStorage({
        'soulseek_username': 'stored',
        'soulseek_password': 'storedpw',
      });
      storage.readGateKey = 'soulseek_username';
      storage.readGate = Completer<void>();
      FlutterSecureStoragePlatform.instance = storage;

      await tester.binding.setSurfaceSize(const Size(1000, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.runAsync(() async {
          await SoulseekSettingsRepository.instance.setListenPort(50123);
          await tester.pumpWidget(wrap(const SoulseekSettingsPage()));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();

          await tester.enterText(find.byType(TextField).at(0), 'manual');
          await tester.enterText(find.byType(TextField).at(1), 'manualpw');
          await tester.pump();
          await tester.tap(find.text('Connect'));
          for (var i = 0; i < 40 && connectCalls < 1; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
          expect(connectCalls, 1);
          expect(connectUsernames.last, 'manual');
          // Порт должен быть прочитан из SQLite до медленного Keystore,
          // а не остаться значением по умолчанию 24150.
          expect(lastConnectListenPort, 50123);

          storage.readGate!.complete();
          connectReply.complete({'username': 'manual', 'state': 'CONNECTED'});
          for (var i = 0; i < 40; i++) {
            await tester.pump();
            if (await SoulseekCredentials.loadUsernameQuick() == 'manual') {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          expect(await SoulseekCredentials.loadUsernameQuick(), 'manual');
        });
      } finally {
        if (!storage.readGate!.isCompleted) storage.readGate!.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('сбой чтения прежнего пароля сохраняет маркер записи', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'newuser',
      'soulseek_password': 'oldpass',
      '__soulseek_write_guard__': '1',
    });
    storage.failReadKey = 'soulseek_password';
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await expectLater(
        SoulseekCredentials.save(username: 'another', password: 'anotherpw'),
        throwsA(isA<PlatformException>()),
      );
      // Снимок прежней пары не снят: трогать маркер нельзя.
      expect(await SoulseekCredentials.load(), isNull);
      expect(storage.data['__soulseek_write_guard__'], isNotNull);
      expect(storage.data['soulseek_username'], 'newuser');
      expect(storage.data['soulseek_password'], 'oldpass');
    });
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('неудачный откат к уже повреждённой паре оставляет маркер', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'newuser',
      'soulseek_password': 'oldpass',
      '__soulseek_write_guard__': '1',
    });
    storage.failWrite = (key, value) =>
        key == 'soulseek_password' && value == 'anotherpw';
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await expectLater(
        SoulseekCredentials.save(username: 'another', password: 'anotherpw'),
        throwsA(isA<PlatformException>()),
      );
      // Откат записал прежний снимок, но он сам был смешанным: пара
      // по-прежнему не должна попасть в автовход.
      expect(await SoulseekCredentials.load(), isNull);
      expect(storage.data['__soulseek_write_guard__'], isNotNull);
    });
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('сбой удаления маркера не оставляет новый логин в SQLite', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'olduser',
      'soulseek_password': 'oldpass',
    });
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await AppDatabase.instance.setSetting(
        SoulseekCredentials.dbKeyUsername,
        'olduser',
      );
      storage.failDeletes = 1;
      storage.failDeleteKey = '__soulseek_write_guard__';

      await expectLater(
        SoulseekCredentials.save(username: 'newuser', password: 'newpass'),
        throwsA(isA<PlatformException>()),
      );

      final stored = await SoulseekCredentials.load();
      expect(stored?.username, 'olduser');
      expect(stored?.password, 'oldpass');
      expect(await SoulseekCredentials.loadUsernameQuick(), 'olduser');
      expect(storage.data['soulseek_username'], 'olduser');
      expect(storage.data['soulseek_password'], 'oldpass');
    });
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('неудачная очистка сохраняет защиту повреждённой пары', (
    tester,
  ) async {
    final storage = _GatedSecureStorage({
      'soulseek_username': 'newuser',
      'soulseek_password': 'oldpass',
      '__soulseek_write_guard__': '1',
    });
    storage.failDelete = (key) =>
        key == 'soulseek_username' || key == 'soulseek_password';
    FlutterSecureStoragePlatform.instance = storage;

    await tester.runAsync(() async {
      await expectLater(
        SoulseekCredentials.clear(),
        throwsA(isA<PlatformException>()),
      );
      expect(await SoulseekCredentials.load(), isNull);
      expect(storage.data['__soulseek_write_guard__'], isNotNull);
    });
    debugDefaultTargetPlatformOverride = null;
  });
}
