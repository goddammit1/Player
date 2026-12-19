// Тесты для новых страниц настроек: Appearance, Backup, About.
//
// Проверяются:
//   1. Рендер каждой страницы: заголовок виден, на корневом маршруте
//      кнопки «назад» нет (тот же canPop()-паттерн, что в SettingsPage).
//   2. Навигация: тап по плитке в SettingsPage пушит ОТДЕЛЬНУЮ страницу
//      (а не шторку), тап по chevron_left_rounded возвращает в настройки.
//
// Что подменяется:
//   - playerServiceProvider → _FakePlayer (NowPlayingOverlay слушает
//     mediaItem-поток плеера, поэтому нужен фейк, чтобы оверлей схлопнулся).
//   - PackageInfo.setMockInitialValues → AboutPage читает версию приложения.

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:rxdart/rxdart.dart';

import 'package:player/core/build_flags.dart';
import 'package:player/core/license_catalog.dart';
import 'package:player/core/network/network_proxy_repository.dart';
import 'package:player/core/network/proxy_settings.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/pages/about_page.dart';
import 'package:player/ui/pages/about/about_cards.dart';
import 'package:player/ui/pages/appearance/appearance_bottom_nav.dart';
import 'package:player/ui/pages/appearance/appearance_components.dart';
import 'package:player/ui/pages/appearance_page.dart';
import 'package:player/ui/pages/backup_page.dart';
import 'package:player/ui/pages/licenses_page.dart';
import 'package:player/ui/pages/network_page.dart';
import 'package:player/ui/pages/settings_page.dart';

import '../setup/test_harness.dart';

/// Видимость кнопки «Check for updates»: то же условие, что в AboutPage
/// (`dart:io Platform`, на которое `debugDefaultTargetPlatformOverride` не
/// влияет) плюс отсутствие store-сборки. Ожидания тестов используют его,
/// чтобы прогон на macOS/Linux не падал.
final bool _updateButtonVisible =
    !isStoreBuild &&
    (Platform.isAndroid || Platform.isIOS || Platform.isWindows);

/// Минимальный фейковый плеер. Новые страницы не читают его напрямую, но
/// animatedPaletteProvider → currentPaletteProvider слушает mediaItem-поток
/// плеера, поэтому playerServiceProvider нужно подменить.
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

/// Нотифаер темы без записи в БД (см. тест выбора темы на AppearancePage).
class _InMemoryThemeMode extends AppThemeModeNotifier {
  @override
  Future<void> setMode(AppThemeMode mode) async => state = mode;
}

/// NetworkPage в тестах не должна ходить в SQLite/keystore из FakeAsync.
class _FakeNetworkProxyRepository extends NetworkProxyRepository {
  ProxySettings storedSettings = const ProxySettings.direct();
  ProxySettings appliedSettings = const ProxySettings.direct();
  @override
  bool needsPassword = false;
  String? loadError;
  ProxySettings? saved;
  int resets = 0;

  @override
  ProxySettings get current => appliedSettings;

  @override
  ProxySettings get stored => storedSettings;

  @override
  Future<ProxyLoadResult> loadAndApply() async => ProxyLoadResult(
    stored: storedSettings,
    applied: appliedSettings,
    needsPassword: needsPassword,
    error: loadError,
  );

  @override
  Future<void> save(ProxySettings settings) async {
    saved = settings;
    storedSettings = settings;
    appliedSettings = settings;
    needsPassword = false;
    loadError = null;
  }

  @override
  Future<bool> reset() async {
    resets++;
    saved = null;
    storedSettings = const ProxySettings.direct();
    appliedSettings = const ProxySettings.direct();
    needsPassword = false;
    loadError = null;
    return true;
  }
}

/// Save/Reset, которые висят до явного разрешения: нужны для проверки
/// подписи ожидания и блокировки формы.
class _DelayedActionRepository extends _FakeNetworkProxyRepository {
  final Completer<void> saveGate = Completer<void>();
  final Completer<void> resetGate = Completer<void>();

  @override
  Future<void> save(ProxySettings settings) async {
    await saveGate.future;
    await super.save(settings);
  }

  @override
  Future<bool> reset() async {
    await resetGate.future;
    return super.reset();
  }
}

void main() {
  TestHarness.ensureInitialized(noIsolate: true);

  setUpAll(() async {
    // Каталог лицензий грузится настоящим async (rootBundle + compute):
    // в FakeAsync-зоне testWidgets он не завершится, поэтому — в setUpAll.
    TestWidgetsFlutterBinding.ensureInitialized();
    // В тестовом LicenseRegistry нет Flutter NOTICES, поэтому без этой
    // записи транзитивных пакетов не было бы вовсе и секция Transitive
    // dependencies не отрисовалась бы. `characters` — реальный
    // transitive-пакет из pubspec.lock.
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(const [
        'characters',
      ], 'Copyright (c) 2016 The Dart project authors. MIT License.');
    });
    await LicenseCatalog.load();
  });

  setUp(() async {
    PackageInfo.setMockInitialValues(
      appName: 'Player',
      packageName: 'io.github.goddammit1.player',
      version: 'test',
      buildNumber: '0',
      buildSignature: '',
    );
    await TestHarness.setUpDb();
  });

  tearDown(() async => await TestHarness.tearDownDb());

  Widget wrap(Widget home) {
    return ProviderScope(
      overrides: [
        playerServiceProvider.overrideWithValue(_FakePlayer()),
        networkProxyRepositoryProvider.overrideWithValue(
          _FakeNetworkProxyRepository(),
        ),
      ],
      child: MaterialApp(home: home),
    );
  }

  group('Subpages render as pages, not bottom sheets', () {
    testWidgets('AppearancePage renders its title', (tester) async {
      await tester.pumpWidget(wrap(const AppearancePage()));
      await tester.pumpAndSettle();

      expect(find.byType(AppearancePage), findsOneWidget);
      // Заголовок страницы в AppBar.
      expect(find.text('Appearance'), findsOneWidget);
      // Нижняя навигация: три таба.
      expect(find.text('Player'), findsWidgets);
      expect(find.text('Animations'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
    });

    testWidgets('BackupPage renders its title and actions', (tester) async {
      await tester.pumpWidget(wrap(const BackupPage()));
      await tester.pumpAndSettle();

      expect(find.byType(BackupPage), findsOneWidget);
      expect(find.text('Backup'), findsOneWidget);
      expect(find.text('Export everything'), findsOneWidget);
      expect(find.text('Import everything'), findsOneWidget);
    });

    testWidgets('AboutPage renders hero, update button and sections', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(const AboutPage()));
      await tester.pumpAndSettle();

      expect(find.byType(AboutPage), findsOneWidget);
      // Заголовок страницы — только в AppBar: нижней пилюли навигации нет.
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('About')),
        findsOneWidget,
      );
      expect(find.byType(AppearanceBottomNav), findsNothing);

      // Hero: название из PackageInfo.appName (мок) и версия.
      expect(find.text('Player'), findsOneWidget);

      // Кнопка-акцент проверки обновлений: показ зависит от хоста, как в
      // AboutPage (dart:io Platform, а не debugDefaultTargetPlatformOverride).
      expect(
        find.byType(AppearanceEditPlayerButton),
        _updateButtonVisible ? findsOneWidget : findsNothing,
      );

      // У кнопки обновлений chevron'а нет (действие без перехода),
      // у строки лицензий — есть (открывает LicensesPage).
      if (_updateButtonVisible) {
        expect(
          find.descendant(
            of: find.byType(AppearanceEditPlayerButton),
            matching: find.byIcon(Icons.chevron_right_rounded),
          ),
          findsNothing,
        );
      }
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Open-source licenses'),
            matching: find.byType(AboutRow),
          ),
          matching: find.byIcon(Icons.chevron_right_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Source code'),
            matching: find.byType(AboutRow),
          ),
          matching: find.byIcon(Icons.chevron_right_rounded),
        ),
        findsNothing,
      );

      // Все прежние пункты на месте (в порядке секций Links → Details).
      expect(find.text('Links'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Source code'), findsOneWidget);
      expect(find.text('Open-source licenses'), findsOneWidget);
      expect(find.text('Report Issue'), findsOneWidget);
      // Плитка версии на месте (точный текст зависит от mock buildNumber,
      // поэтому проверяем только саму плитку).
      expect(find.text('Version'), findsOneWidget);
      expect(find.text('Diagnostic logs'), findsOneWidget);
      expect(find.text('Disclaimer'), findsOneWidget);

      // Порядок на экране: кнопка обновлений → Links → Details.
      final links = tester.getTopLeft(find.text('Links')).dy;
      final details = tester.getTopLeft(find.text('Details')).dy;
      if (_updateButtonVisible) {
        expect(
          tester.getTopLeft(find.text('Check for updates')).dy,
          lessThan(links),
        );
      }
      expect(links, lessThan(details));
      expect(tester.getTopLeft(find.text('Source code')).dy, lessThan(details));
      expect(tester.getTopLeft(find.text('Version')).dy, greaterThan(details));
    });

    testWidgets('AboutPage License row opens LicensesPage', (tester) async {
      await tester.pumpWidget(wrap(const AboutPage()));
      await tester.pumpAndSettle();

      final license = find.text('Open-source licenses');
      await tester.ensureVisible(license);
      await tester.pumpAndSettle();
      await tester.tap(license);
      // Экран лицензий грузит каталог лицензий асинхронно (до этого виден
      // спиннер), поэтому ограниченные pump'ы, а не pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LicensesPage), findsOneWidget);
    });

    testWidgets('LicensesPage has no header actions and filters packages', (
      tester,
    ) async {
      // Высокий вьюпорт: все 47+ строк и переключатель построены без скролла.
      tester.view.physicalSize = const Size(800, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrap(const LicensesPage()));
      await tester.pumpAndSettle();

      // Поиск перенесён в AppBar (как в Downloads); крупного заголовка нет.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(TextField),
        ),
        findsOneWidget,
      );
      expect(find.text('Licenses'), findsNothing);

      // Шапки с действиями больше нет: остались только поиск и секции.
      expect(find.text('Source code'), findsNothing);
      expect(find.text('Report issue'), findsNothing);
      expect(find.byIcon(Icons.code_rounded), findsNothing);

      // GPL-3.0 — обычная секция (kind-чипы строк дают такой же текст).
      expect(
        find.widgetWithText(AppearanceSectionLabel, 'GPL-3.0'),
        findsOneWidget,
      );
      expect(find.text('Application libraries'), findsOneWidget);

      // Скрытая секция: строка-переключатель, ленивый список под ней.
      // В тестовом каталоге транзитивный пакет один — `characters`.
      expect(find.text('Transitive dependencies'), findsOneWidget);
      expect(find.text('Show more'), findsOneWidget);
      expect(find.text('characters'), findsNothing);

      await tester.tap(find.text('Transitive dependencies'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
      expect(find.text('characters'), findsOneWidget);

      await tester.tap(find.text('Transitive dependencies'));
      await tester.pumpAndSettle();
      expect(find.text('Show more'), findsOneWidget);
      expect(find.text('characters'), findsNothing);

      // Поиск фильтрует строки: остаётся только совпадение, секция
      // приложения (Player) скрывается.
      final firstLibrary = LicenseCatalog.cached!.appLibraries.first.name;
      await tester.enterText(find.byType(TextField), firstLibrary);
      await tester.pumpAndSettle();
      // find.text() захватил бы и текст в поле поиска — берём только Text.
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == firstLibrary,
        ),
        findsOneWidget,
      );
      expect(find.text('Player'), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzz-not-a-package');
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing matches'), findsOneWidget);
    });

    testWidgets('AboutPage stays readable at 320x800 and 200% text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(wrap(const AboutPage()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Длинный контент остаётся доступным скроллом, без переполнений.
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('AboutPage on desktop stacks both sections in one scroll', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      try {
        await tester.pumpWidget(wrap(const AboutPage()));
        await tester.pumpAndSettle();

        // Десктоп: без нижней пилюли, обе секции одним скроллом.
        expect(find.byType(AppearanceBottomNav), findsNothing);
        expect(find.byType(SingleChildScrollView), findsOneWidget);
        expect(find.text('Links'), findsOneWidget);
        expect(find.text('Details'), findsOneWidget);
        expect(
          find.text('Check for updates'),
          _updateButtonVisible ? findsOneWidget : findsNothing,
        );
        expect(find.text('Version'), findsOneWidget);
        expect(find.text('Source code'), findsOneWidget);
        // Порядок секций тот же, что на мобильном.
        expect(
          tester.getTopLeft(find.text('Links')).dy,
          lessThan(tester.getTopLeft(find.text('Details')).dy),
        );
      } finally {
        // Инварианты Flutter проверяют debug-переменные до tearDown.
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('NetworkPage renders proxy options', (tester) async {
      await tester.pumpWidget(wrap(const NetworkPage()));
      await tester.pumpAndSettle();

      expect(find.byType(NetworkPage), findsOneWidget);
      expect(find.text('Network'), findsOneWidget);
      expect(find.text('Direct'), findsOneWidget);
      expect(find.text('HTTP'), findsOneWidget);
      expect(find.text('SOCKS5'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('AppearancePage lists all four themes and selects one', (
      tester,
    ) async {
      // Запись настройки в sqflite из fake-async зоны testWidgets не
      // завершается и держит блокировку БД, поэтому выбор проверяем на
      // нотифаере без записи. Сохранение покрыто в test/state/providers_test.dart.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            appThemeModeProvider.overrideWith((_) => _InMemoryThemeMode()),
          ],
          child: const MaterialApp(home: AppearancePage()),
        ),
      );
      await tester.pumpAndSettle();

      // Тема живёт на табе «Other» и открывается шторкой.
      await tester.tap(find.text('Other'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();

      for (final label in ['Fixed', 'Classic', 'Perceptual', 'Blur']) {
        expect(find.text(label), findsWidgets, reason: label);
      }

      await tester.tap(find.text('Blur'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppearancePage)),
      );
      expect(container.read(appThemeModeProvider), AppThemeMode.blur);
    });

    testWidgets(
      'subpages on root route have no back button (desktop section case)',
      (tester) async {
        await tester.pumpWidget(wrap(const AppearancePage()));
        await tester.pumpAndSettle();

        // Корневой маршрут: canPop() == false → кнопку «назад» прячем,
        // иначе тап по ней сломал бы Navigator (десктопный баг настроек).
        expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
      },
    );
  });

  group('SettingsPage pushes subpages via Navigator', () {
    Future<void> openTile(WidgetTester tester, String tileTitle) async {
      await tester.pumpWidget(
        wrap(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsPage()),
                  ),
                  child: const Text('Open settings'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);

      // Плитка раздела — кликабельный ListTile с заголовком tileTitle.
      await tester.tap(find.text(tileTitle));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Appearance tile opens AppearancePage; back returns to settings',
      (tester) async {
        await openTile(tester, 'Appearance');

        // Заголовок «Appearance» — в AppBar страницы и в заголовке секции.
        // (Предыдущий маршрут может остаться в дереве для перехода, поэтому
        // строго по типу не проверяем.)
        expect(find.byType(AppearancePage), findsOneWidget);
        expect(find.text('Appearance'), findsWidgets);

        await tester.tap(find.byIcon(Icons.chevron_left_rounded));
        await tester.pumpAndSettle();

        expect(find.byType(SettingsPage), findsOneWidget);
      },
    );

    testWidgets('Animations tab shows the ported settings', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(wrap(const AppearancePage()));
      await tester.pumpAndSettle();

      expect(find.text('Animations'), findsOneWidget);
      await tester.tap(find.text('Animations'));
      await tester.pumpAndSettle();

      expect(find.text('Tap animation'), findsOneWidget);
      for (final label in ['Fast', 'Normal', 'Smooth']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
    });

    testWidgets('bottom nav switches tabs and hides on scroll', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(wrap(const AppearancePage()));
      await tester.pumpAndSettle();

      // Пилюля живёт вне Scaffold (в NowPlayingOverlay), поэтому ей нужен
      // собственный Material: иначе Text наследует служебный стиль с жёлтым
      // двойным подчёркиванием.
      final label = find.descendant(
        of: find.byType(AppearanceBottomNav),
        matching: find.text('Player'),
      );
      expect(
        DefaultTextStyle.of(tester.element(label)).style.decoration,
        isNot(TextDecoration.underline),
      );

      // «Other» скрыт, пока выбран Player.
      expect(find.text('Theme'), findsNothing);
      await tester.tap(find.text('Other'));
      await tester.pumpAndSettle();
      expect(find.text('Theme'), findsOneWidget);

      final nav = find.byType(AppearanceBottomNav);
      final scroll = find.byType(SingleChildScrollView);

      // Скролл вниз прячет пилюлю (уезжает за нижнюю кромку).
      await tester.drag(scroll, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(nav).dy, greaterThan(800));

      // Скролл вверх возвращает.
      await tester.drag(scroll, const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(nav).dy, lessThan(800));
    });

    testWidgets('tabs stay readable at 320x800 and 200% text', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(wrap(const AppearancePage()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final tab in ['Animations', 'Other']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
      }
    });

    testWidgets('Backup tile opens BackupPage; back returns to settings', (
      tester,
    ) async {
      await openTile(tester, 'Backup');

      expect(find.byType(BackupPage), findsOneWidget);
      expect(find.text('Export everything'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsPage), findsOneWidget);
    });

    testWidgets('Network tile opens NetworkPage; back returns to settings', (
      tester,
    ) async {
      await openTile(tester, 'Network');

      expect(find.byType(NetworkPage), findsOneWidget);
      expect(find.text('SOCKS5'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsPage), findsOneWidget);
    });

    testWidgets('About tile opens AboutPage; back returns to settings', (
      tester,
    ) async {
      await openTile(tester, 'About');

      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsPage), findsOneWidget);
    });
  });

  group('NetworkPage proxy form', () {
    Future<_FakeNetworkProxyRepository> pumpNetwork(
      WidgetTester tester, {
      ProxySettings initial = const ProxySettings.direct(),
    }) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _FakeNetworkProxyRepository()
        ..storedSettings = initial
        ..appliedSettings = initial;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            networkProxyRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: NetworkPage()),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('HTTP form saves normalized host and credentials', (
      tester,
    ) async {
      final repo = await pumpNetwork(tester);

      await tester.tap(find.text('HTTP'));
      await tester.pump();
      expect(find.text('Host'), findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Proxy.Example.COM');
      await tester.enterText(fields.at(1), '8080');
      await tester.enterText(fields.at(2), 'alice');
      await tester.enterText(fields.at(3), 's3cret');

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(repo.saved?.type, ProxyType.http);
      expect(repo.saved?.host, 'proxy.example.com');
      expect(repo.saved?.port, 8080);
      expect(repo.saved?.username, 'alice');
      expect(repo.saved?.password, 's3cret');
    });

    testWidgets('invalid host shows a validation error and is not saved', (
      tester,
    ) async {
      final repo = await pumpNetwork(tester);

      await tester.tap(find.text('SOCKS5'));
      await tester.pump();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'http://not-a-host');
      await tester.enterText(fields.at(1), '1080');

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pump();

      expect(
        find.text('Enter a proxy host, for example 127.0.0.1'),
        findsOneWidget,
      );
      expect(repo.saved, isNull);
    });

    testWidgets('Reset returns to direct and clears the form', (tester) async {
      final repo = await pumpNetwork(
        tester,
        initial: const ProxySettings(
          type: ProxyType.socks5,
          host: '127.0.0.1',
          port: 1080,
        ),
      );
      expect(find.text('Host'), findsOneWidget);

      await tester.ensureVisible(find.text('Reset to direct connection'));
      await tester.tap(find.text('Reset to direct connection'));
      await tester.pumpAndSettle();
      expect(find.text('Reset proxy?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Reset'));
      await tester.pumpAndSettle();

      expect(repo.resets, 1);
      expect(find.text('Host'), findsNothing);
      expect(find.text('Proxy disabled'), findsOneWidget);
    });

    testWidgets('layout stays readable at 360x800 and 200% text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final repo = _FakeNetworkProxyRepository()
        ..storedSettings = const ProxySettings(
          type: ProxyType.socks5,
          host: 'proxy.example.test',
          port: 1080,
        )
        ..appliedSettings = const ProxySettings(
          type: ProxyType.socks5,
          host: 'proxy.example.test',
          port: 1080,
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            networkProxyRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: NetworkPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('SOCKS5'), findsOneWidget);
      expect(find.text('Host'), findsOneWidget);

      final host = find.byType(TextField).at(0);
      final port = find.byType(TextField).at(1);
      expect(
        tester.getTopLeft(port).dy,
        greaterThan(tester.getTopLeft(host).dy),
      );

      // Check уходит под адрес и не сужает строку статуса.
      expect(
        tester.getTopLeft(find.text('Check')).dy,
        greaterThan(tester.getTopLeft(find.text('proxy.example.test:1080')).dy),
      );
      // Зелёная точка означает проверенный маршрут, а не просто применённый
      // профиль: до Check её быть не должно.
      final dot = tester.widget<Container>(
        find.byKey(const ValueKey<String>('network-applied-dot')),
      );
      expect(
        (dot.decoration! as BoxDecoration).color,
        isNot(const Color(0xFF66BB6A)),
      );
    });

    testWidgets('desktop header and form share the same left edge', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      try {
        final repo = _FakeNetworkProxyRepository();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playerServiceProvider.overrideWithValue(_FakePlayer()),
              networkProxyRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(home: NetworkPage()),
          ),
        );
        await tester.pumpAndSettle();

        final header = tester.getTopLeft(find.text('Network'));
        final section = tester.getTopLeft(find.text('Proxy'));
        expect((header.dx - section.dx).abs(), lessThan(10));
        expect(header.dy, lessThan(section.dy));
      } finally {
        // Инварианты Flutter проверяют debug-переменные до tearDown.
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('pending Save shows an intact label and locks the form', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _DelayedActionRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            networkProxyRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: NetworkPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('HTTP'));
      await tester.pump();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'proxy.example.test');
      await tester.enterText(fields.at(1), '8080');

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pump();

      expect(find.text('Saving…'), findsOneWidget);
      expect(tester.widget<TextField>(fields.at(0)).enabled, isFalse);

      repo.saveGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Saving…'), findsNothing);
    });

    testWidgets('pending Reset shows its own label', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _DelayedActionRepository()
        ..storedSettings = const ProxySettings(
          type: ProxyType.socks5,
          host: 'proxy.example.test',
          port: 1080,
        )
        ..appliedSettings = const ProxySettings(
          type: ProxyType.socks5,
          host: 'proxy.example.test',
          port: 1080,
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            networkProxyRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: NetworkPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Reset to direct connection'));
      await tester.tap(find.text('Reset to direct connection'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Reset'));
      await tester.pump();

      expect(find.text('Resetting…'), findsOneWidget);
      repo.resetGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Reset to direct connection'), findsOneWidget);
      expect(find.text('Proxy disabled'), findsOneWidget);
    });

    testWidgets('invalid field error is attached to the field', (tester) async {
      final repo = await pumpNetwork(tester);

      await tester.tap(find.text('SOCKS5'));
      await tester.pump();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'http://not-a-host');
      await tester.enterText(fields.at(1), '1080');

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pump();

      expect(
        find.text('Enter a proxy host, for example 127.0.0.1'),
        findsOneWidget,
      );
      expect(repo.saved, isNull);
    });

    testWidgets('restored profile without a password stays Direct', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _FakeNetworkProxyRepository()
        ..storedSettings = const ProxySettings(
          type: ProxyType.socks5,
          host: 'proxy.example.test',
          port: 1080,
          username: 'alice',
        )
        ..appliedSettings = const ProxySettings.direct()
        ..needsPassword = true
        ..loadError = 'Proxy password is missing; enter it again';

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(_FakePlayer()),
            networkProxyRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: NetworkPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Applied: no proxy'), findsOneWidget);
      expect(
        find.text('Proxy password is missing; enter it again'),
        findsOneWidget,
      );
      expect(find.text('SOCKS5'), findsOneWidget);
    });
  });
}
