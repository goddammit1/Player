import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/database/app_database.dart';
import 'core/app_licenses.dart';
import 'core/artwork_helper.dart';
import 'core/lyrics/lyrics_override_repository.dart';
import 'core/network/network_proxy_repository.dart';
import 'core/platform/app_paths.dart';
import 'core/platform/app_locale_channel.dart';
import 'core/platform/haptic_helper.dart';
import 'core/repositories/history_repository.dart';
import 'core/platform/player_service_factory.dart';
import 'core/platform/windows_data_migration.dart';
import 'core/backup/playlist_backup.dart';
import 'core/repositories/playlist_repository.dart';
import 'core/repositories/track_metadata_repository.dart';
import 'core/providers.dart';
import 'core/providers/mobile_player_layout_provider.dart';
import 'core/soulseek_settings_repository.dart';
import 'core/session_log_buffer.dart';
import 'core/youtube_cache.dart';
import 'l10n/app_localizations.dart';
import 'l10n/l10n.dart';
import 'sources/muzmo_source.dart';
import 'sources/soulseek_desktop/soulseek_desktop_channel.dart';
import 'sources/soulseek_session_transfers.dart';
import 'sources/soulseek_source.dart';
import 'sources/source_registry.dart';
import 'core/notifications/playlist_cache_notifier.dart';
import 'ui/desktop/desktop_frame.dart' show DesktopFrame;
import 'ui/desktop/desktop_shell.dart';
import 'ui/pages/home_page.dart';
import 'ui/widgets/mobile_viewport.dart';
import 'ui/widgets/share_link_listener.dart';
import 'ui/widgets/song_recognition_listener.dart';
import 'ui/desktop/desktop_layout.dart' show isDesktop;
import 'ui/effects/scroll_velocity_scope.dart';
import 'ui/effects/motion.dart';

/// Палитра приложения. Pure-black темная тема, серые градации,
/// никакого «цветного» акцента — по дизайну, переданному заказчиком.

Future<void> main() async {
  runZonedGuarded<Future<void>>(
    () async {
      // Кольцевой буфер логов — до инициализации биндинга, чтобы поймать
      // максимум диагностики первых секунд (DIAG-01).
      SessionLogBuffer.install();

      WidgetsFlutterBinding.ensureInitialized();

      // GPL-3.0 и сторонние компоненты — в общий реестр лицензий
      // (Settings → About → Open-source licenses).
      AppLicenses.register();

      // === ДЕСКТОП: ИНИЦИАЛИЗАЦИЯ SQLITE FFI (Windows/Linux) ===
      // На Android/iOS sqflite работает через нативные плагины.
      // На десктопе нужен sqflite_common_ffi + sqlite3_flutter_libs.
      if (!Platform.isAndroid && !Platform.isIOS) {
        // ignore: avoid_web_libraries_in_flutter
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      }
      // ==========================================================

      // === WINDOWS: ПЕРЕНОС ДАННЫХ СО СТАРЫХ ПУТЕЙ (этап 4.1) ===
      // БД и кастомные обложки — из «Документов» в %APPDATA%, аудиокэш —
      // из %TEMP% в %LOCALAPPDATA%. До первого обращения к БД и кэшу.
      await WindowsDataMigration.runOnStartup();
      // =========================================================

      await ArtworkHelper.init();

      // === ЗАГРУЗКА ЛИМИТОВ КЭША ===
      await YoutubeCache.loadLimits();
      // ===============================

      // === ИНИЦИАЛИЗАЦИЯ HAPTIC FEEDBACK ===
      await HapticHelper.initialize();
      // =====================================

      // === НАСТРОЙКА RAM-КЭША ОБЛОЖЕК ===
      // По умолчанию Flutter ImageCache держит 1000 картинок / 100 МБ.
      // При длинной очереди и больших обложках это приводит к вытеснению
      // даже недавно показанных артов. Привязываем лимит к дисковому
      // лимиту обложек: RAM = ~25% от дискового, но не более 128 МБ.
      final imageCache = PaintingBinding.instance.imageCache;
      final maxArtworkBytes = YoutubeCache.maxArtworkCacheMB * 1024 * 1024;
      final maxRamBytes = (maxArtworkBytes / 4).clamp(0, 128 * 1024 * 1024);
      imageCache.maximumSize = 1500;
      imageCache.maximumSizeBytes = maxRamBytes.toInt();
      // ==================================

      // === МИГРАЦИЯ SharedPreferences → SQLite ===
      await _migrateToSqliteIfNeeded();
      // ===========================================

      // === ИНИЦИАЛИЗАЦИЯ РЕПОЗИТОРИЕВ (SQLite) ===
      // Переименования должны быть загружены ДО плейлистов/истории:
      // их _load() применяет override к трекам из БД.
      await TrackMetadataRepository.instance.ensureLoaded();
      // Ручные правки текстов песен тоже лежат в settings.
      await LyricsOverrideRepository.instance.ensureLoaded();
      // PlaylistRepository и HistoryRepository теперь читают из БД.
      await PlaylistRepository.instance.ensureLoaded();
      await HistoryRepository.instance.ensureLoaded();
      // ===========================================

      // === АВТО-ВОССТАНОВЛЕНИЕ ИЗ ПОЛНОГО БЭКАПА ===
      // Если БД пуста (первый запуск после переустановки), ищем
      // player_full_backup_*.json в каталоге данных приложения и предлагаем
      // восстановить все данные одним нажатием.
      await _autoRestoreBackupIfNeeded();
      // =============================================

      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: Color(0xFF000000),
          systemNavigationBarIconBrightness: Brightness.light,
        ),
      );

      FlutterError.onError = (details) {
        FlutterError.dumpErrorToConsole(details);
      };

      SourceRegistry.instance.registerDefaults();
      // Загрузки этой сессии: упавшие из прошлых запусков страница
      // Downloads не показывает.
      SoulseekSessionTransfers.instance.start();

      // === SOULSEEK: ПРИМЕНЕНИЕ ФИЛЬТРОВ НА СТАРТЕ (разрыв №2) ===
      // SoulseekSource создаётся с пустыми searchFilters; раньше фильтры
      // применялись только при открытии страницы настроек. Теперь
      // применяем их сразу после registerDefaults — фильтры работают
      // после рестарта без открытия страницы настроек.
      await _applySoulseekSettingsOnStartup();
      await _applyMuzmoMirrorOnStartup();
      await _applyNetworkProxyOnStartup();
      // ==========================================================

      // === SOULSEEK: СИНК В НАТИВ (Фаза B, разрыв №3) ===
      // Проталкиваем listen port / лимит кэша / параллелизм / username
      // из Dart-БД в нативную soulseek.db (без старта сервиса), чтобы
      // foreground service при следующем запуске работал со значениями
      // из UI. На Windows — в DesktopSoulseekChannel (в памяти, мост не
      // поднимается). Не блокируем старт: fire-and-forget, ошибки глотаются
      // внутри syncToNative.
      if (Platform.isAndroid || Platform.isWindows) {
        unawaited(SoulseekSettingsRepository.instance.syncToNative());
      }
      // ==================================================

      if (Platform.isAndroid) {
        await AndroidPlaylistCacheNotifier().init();
      }

      // === ИНИЦИАЛИЗАЦИЯ ПЛЕЕРА (платформозависимость вынесена) ===
      // Выбор PlayerService (mobile: audio_service + just_audio) vs
      // DesktopPlayerService (desktop: media_kit) инкапсулирован в
      // PlayerServiceFactory.
      final playerService = await PlayerServiceFactory.create();
      // =============================================================

      // Язык читаем до первого кадра: иначе сохранённый русский/английский
      // на мгновение перекрывается системным.
      final initialLanguage = await AppLanguageNotifier.loadStored();

      // Раскладку плеера тоже читаем до первого кадра: иначе при старте
      // на мгновение показывается «Как сейчас» вместо сохранённой мозаики.
      final initialLayout = await MobilePlayerLayoutNotifier.preload();

      runApp(
        ProviderScope(
          overrides: [
            playerServiceProvider.overrideWithValue(playerService),
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(initial: initialLanguage),
            ),
            mobilePlayerLayoutProvider.overrideWith((ref) => initialLayout),
          ],
          child: const PlayerApp(),
        ),
      );
    },
    (Object error, StackTrace stack) {
      debugPrint('[UncaughtZoneError] $error\n$stack');
    },
  );
}

/// Мигрирует данные из SharedPreferences в SQLite при первом запуске
/// после обновления. Идемпотентна.
///
/// Версия v1 ошибочно использовала ключи `playlists_json_v1` /
/// `listen_history_json_v1` вместо реальных `playlists_v1` / `listen_history_v1`,
/// из-за чего плейлисты и история не перенеслись.
/// Версия v2 исправляет ключи и разрешает повторную миграцию.
Future<void> _migrateToSqliteIfNeeded() async {
  final sp = await SharedPreferences.getInstance();

  // Читаем старые данные из SharedPreferences
  // v2: правильные ключи (`playlists_v1` / `listen_history_v1`),
  //     а не ошибочные `playlists_json_v1` / `listen_history_json_v1`.
  final playlistsJson = sp.getString('playlists_v1') ?? '';
  final listenHistoryJson = sp.getString('listen_history_v1') ?? '';
  final historyLimit = sp.getInt('history_limit_v1') ?? 100;
  final searchHistory = sp.getStringList('search_history_v1') ?? <String>[];

  // Собираем все настройки, исключая внутренние ключи flutter.*
  final allSettings = <String, String>{};
  for (final key in sp.getKeys()) {
    if (key.startsWith('flutter.')) continue;
    final value = sp.get(key);
    if (value != null) {
      allSettings[key] = value.toString();
    }
  }

  final migrated = await AppDatabase.instance.migrateFromSharedPreferences(
    playlistsJson: playlistsJson,
    listenHistoryJson: listenHistoryJson,
    historyLimit: historyLimit,
    searchHistory: searchHistory,
    allSettings: allSettings,
  );

  if (migrated) {
    debugPrint('[Migration] SharedPreferences → SQLite done.');
  }

  // Фаза v3 (soulseek): после одноразового переноса soulseek_* ключей из
  // SharedPreferences в БД удаляем legacy-ключи из SP, чтобы значения
  // не разъезжались. Пароля в SP нет; soulseek_cache_index не трогаем.
  await SoulseekSettingsRepository.purgeLegacySoulseekPrefs();
}

/// Загружает настройки Soulseek из БД и применяет фильтры/таймаут к
/// зарегистрированному SoulseekSource (вызывается из main после
/// registerDefaults). Устраняет разрыв №2: фильтры работают после
/// рестарта без открытия страницы настроек.
Future<void> _applySoulseekSettingsOnStartup() async {
  try {
    final source = SourceRegistry.instance.get('soulseek');
    if (source is! SoulseekSource) return;
    final settings = await SoulseekSettingsRepository.instance.loadAll();
    await SoulseekSettingsRepository.instance.applyToSource(
      source,
      settings: settings,
    );
  } catch (e) {
    debugPrint('[Soulseek] startup settings apply failed: $e');
  }
}

/// Применяет сохранённое зеркало Muzmo из настроек. Пустое/битое значение
/// игнорируется — источник остаётся на [MuzmoSource.defaultBaseUrl].
Future<void> _applyMuzmoMirrorOnStartup() async {
  try {
    final raw = await AppDatabase.instance.getSetting(MuzmoSource.settingsKey);
    if (raw == null || raw.trim().isEmpty) return;
    final source = SourceRegistry.instance.get('muzmo');
    if (source is MuzmoSource) {
      if (!source.setBaseUrl(raw)) {
        debugPrint('[Muzmo] ignoring invalid mirror in settings: $raw');
      }
    }
  } catch (e) {
    debugPrint('[Muzmo] startup mirror apply failed: $e');
  }
}

/// Применяет сохранённый сетевой прокси (SRC-03) сразу после регистрации
/// источников. Ошибки не блокируют старт: остаёмся на direct.
Future<void> _applyNetworkProxyOnStartup() async {
  try {
    await NetworkProxyRepository.instance.loadAndApply();
  } catch (e) {
    debugPrint('[NetworkProxy] startup apply failed: $e');
  }
}

/// При первом запуске после переустановки (или чистой установки)
/// проверяет, есть ли в каталоге данных приложения ([AppPaths.dataDir];
/// на Windows — ещё и в прежних «Документах») файлы
/// `player_full_backup_*.json`. Если БД пуста и файл найден — предлагает
/// восстановить все данные из бэкапа одним нажатием.
///
/// Это срабатывает:
/// - После ручного экспорта/импорта через share-sheet
/// - После авто-бэкапа Android (если копия попала в Documents/)
/// - Когда пользователь вручную положил файл бэкапа в папку приложения
///
/// Функция вызывается до инициализации UI, поэтому показывает диалог
/// средствами платформы (AlertDialog без контекста Flutter).
Future<void> _autoRestoreBackupIfNeeded() async {
  // Только если БД пуста
  final isEmpty = await AppDatabase.instance.isEmptyForImport();
  if (!isEmpty) return;

  try {
    final dirs = [
      await AppPaths.dataDir(),
      if (Platform.isWindows) await AppPaths.legacyWindowsDataDir(),
    ];
    final files = <File>[
      for (final dir in dirs)
        if (dir.existsSync())
          ...dir.listSync().whereType<File>().where((f) {
            final name = f.uri.pathSegments.lastOrNull ?? '';
            return name.startsWith('player_full_backup_') &&
                name.endsWith('.json');
          }),
    ];

    if (files.isEmpty) return;

    // Сортируем по дате изменения (новый сверху) и берём последний
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    final best = files.first;
    debugPrint('[AutoRestore] Found backup: ${best.path}');

    // Импортируем молча — это автоматическое восстановление
    await FullBackup.importFromFile(best.path);
    debugPrint('[AutoRestore] Restored from ${best.path}');
  } catch (e) {
    debugPrint('[AutoRestore] Failed: $e');
    // Не блокируем запуск приложения при ошибке восстановления
  }
}

class _SessionAutoSave extends StatefulWidget {
  final Widget child;
  const _SessionAutoSave({required this.child});

  @override
  State<_SessionAutoSave> createState() => _SessionAutoSaveState();
}

class _SessionAutoSaveState extends State<_SessionAutoSave>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      // При сворачивании / входящем звонке / закрытии приложения
      // сохраняем сессию плеера. Это надёжнее, чем полагаться только
      // на onTaskRemoved(), который может не сработать до первого
      // взаимодействия с MediaSession.
      try {
        ProviderScope.containerOf(
          context,
        ).read(playerServiceProvider).saveSession();
      } catch (_) {
        // Провайдер может быть не готов — игнорируем.
      }
    }
  }

  /// Десктоп: закрытие окна. Lifecycle-события до выхода процесса не
  /// доходят, поэтому дожидаемся записи сессии и только потом разрешаем
  /// выход.
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    try {
      await ProviderScope.containerOf(context, listen: false)
          .read(playerServiceProvider)
          .saveSession()
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Не держим окно открытым из-за ошибки сохранения.
    }
    // Soulseek: загрузки встают на паузу (resume после перезапуска),
    // клиент закрывает соединения.
    try {
      await DesktopSoulseekChannel.instance.shutdown().timeout(
        const Duration(seconds: 2),
      );
    } catch (_) {}
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class PlayerApp extends ConsumerWidget {
  const PlayerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final language = ref.watch(appLanguageProvider);
    unawaited(AppLocaleChannel.sync(language));
    final animationSpeed = ref.watch(animationSpeedProvider);

    // Навбар Android следует за фоном динамической темы.
    // setSystemUIOverlayStyle применяет стиль максимум раз за кадр — дёшево
    // даже при пересборке во время анимации палитры.
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: colors.background,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );

    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: 'Geist',
      // Geist содержит кириллицу, включая Ё/ё. Фолбэк оставлен для системных
      // имён и метрик: часть платформ подставляет свои шрифты для редких
      // глифов и символов, которых нет в комплектных начертаниях.
      fontFamilyFallback: const ['Segoe UI', 'Roboto', 'Arial'],
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      colorScheme: ColorScheme.dark(
        surface: colors.background,
        surfaceContainerHighest: colors.elevated,
        primary: colors.textPrimary,
        onPrimary: Colors.black,
        secondary: colors.elevated,
        onSecondary: colors.textPrimary,
        outline: colors.outline,
      ),
    );

    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      debugShowCheckedModeBanner: false,
      navigatorKey: rootNavigatorKey,
      locale: language.locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: base.copyWith(
        textTheme: base.textTheme.apply(
          bodyColor: colors.textPrimary,
          displayColor: colors.textPrimary,
          fontFamily: 'Geist',
          fontFamilyFallback: const ['Segoe UI', 'Roboto', 'Arial'],
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: colors.background,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          iconTheme: IconThemeData(color: colors.textPrimary),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: colors.elevated,
          modalBackgroundColor: colors.elevated,
          surfaceTintColor: Colors.transparent,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: colors.elevatedVariant,
          contentTextStyle: TextStyle(
            color: colors.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          actionTextColor: colors.textPrimary,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
        splashFactory: InkRipple.splashFactory,
      ),
      // На десктопе панель плеера должна оставаться видимой поверх всех
      // маршрутов (включая Settings/SearchHistory, которые открываются через
      // Navigator.push из SearchPage). Поэтому она выносится на уровень
      // MaterialApp.builder, а не живёт внутри DesktopShell.
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        final reduceMotion =
            MediaQuery.maybeOf(context)?.disableAnimations ?? false;
        return MotionScope(
          speed: animationSpeed.multiplier,
          reduceMotion: reduceMotion,
          child: isDesktop
              ? DesktopFrame(child: content)
              : MobileViewport(child: ScrollVelocityScope(child: content)),
        );
      },
      home: isDesktop
          ? const _SessionAutoSave(
              child: ShareLinkListener(child: DesktopShell()),
            )
          : const _SessionAutoSave(
              child: ShareLinkListener(
                child: SongRecognitionListener(child: HomePage()),
              ),
            ),
    );
  }
}
