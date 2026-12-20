// lib/core/providers/mobile_player_layout_provider.dart
//
// Применённая раскладка мобильного плеера и именованные конфиги.
//
// Встроенная «Исходная» всегда доступна и не хранится: она строится из
// текущей композиции приложения. Пользовательские конфиги лежат одним
// JSON-значением вместе с активным ID, поэтому переключение и содержимое
// набора записываются атомарно.
//
// Старая одиночная запись `mobile_player_layout` мигрирует при первом
// чтении в один пользовательский конфиг с детерминированным ID. Сам
// старый ключ не трогаем: он остаётся страховкой и не перезаписывается
// до явного решения пользователя.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../mobile_player/player_layout.dart';
import '../mobile_player/player_layout_library.dart';

/// Причина, по которой открыта «Исходная», вместо сохранённого конфига.
enum MobilePlayerLayoutNotice {
  damagedConfig,
  missingActiveConfig,
  unsupportedVersion,
  readFailed,
}

@immutable
class MobilePlayerLayoutState {
  const MobilePlayerLayoutState({
    required this.configs,
    required this.activeId,
    this.loaded = false,
    this.unsupportedRaw,
    this.hasStoredLayout = false,
    this.notice,
    this.noticeName,
  });

  /// «Исходная» всегда первая.
  final List<MobilePlayerLayoutConfig> configs;
  final String activeId;

  /// Инициализация из БД завершена (или не требуется в тестах).
  final bool loaded;

  /// Сырое значение версии выше поддерживаемой. Хранится, чтобы не
  /// потерять данные до явного применения новой раскладки.
  final String? unsupportedRaw;

  /// В настройках была запись (даже повреждённая).
  final bool hasStoredLayout;

  final MobilePlayerLayoutNotice? notice;
  final String? noticeName;

  MobilePlayerLayoutConfig get activeConfig {
    for (final config in configs) {
      if (config.id == activeId) return config;
    }
    return configs.first;
  }

  MobilePlayerLayoutConfig? byId(String id) {
    for (final config in configs) {
      if (config.id == id) return config;
    }
    return null;
  }

  MobilePlayerLayoutConfig get initialConfig => configs.first;

  List<MobilePlayerLayoutConfig> get userConfigs =>
      configs.where((config) => !config.builtin).toList();

  /// Действующая раскладка. До загрузки — «Исходная».
  MobilePlayerLayout get layout => activeConfig.layout;

  MobilePlayerLayoutState copyWith({
    List<MobilePlayerLayoutConfig>? configs,
    String? activeId,
    MobilePlayerLayout? layout,
    bool? loaded,
    String? unsupportedRaw,
    bool clearUnsupportedRaw = false,
    bool? hasStoredLayout,
    MobilePlayerLayoutNotice? notice,
    String? noticeName,
    bool clearNotice = false,
  }) {
    var nextConfigs = configs ?? this.configs;
    final nextActive = activeId ?? this.activeId;
    if (layout != null) {
      nextConfigs = [
        for (final config in nextConfigs)
          config.id == nextActive ? config.copyWith(layout: layout) : config,
      ];
    }
    return MobilePlayerLayoutState(
      configs: nextConfigs,
      activeId: nextActive,
      loaded: loaded ?? this.loaded,
      unsupportedRaw: clearUnsupportedRaw
          ? null
          : (unsupportedRaw ?? this.unsupportedRaw),
      hasStoredLayout: hasStoredLayout ?? this.hasStoredLayout,
      notice: clearNotice ? null : (notice ?? this.notice),
      noticeName: clearNotice ? null : (noticeName ?? this.noticeName),
    );
  }
}

final mobilePlayerLayoutProvider =
    StateNotifierProvider<MobilePlayerLayoutNotifier, MobilePlayerLayoutState>((
      ref,
    ) {
      return MobilePlayerLayoutNotifier();
    });

class MobilePlayerLayoutNotifier
    extends StateNotifier<MobilePlayerLayoutState> {
  /// [initialState] используется в тестах и предпросмотрах, чтобы не
  /// трогать SQLite.
  MobilePlayerLayoutNotifier({MobilePlayerLayout? initialState})
    : super(_seedState(initialState)) {
    if (initialState == null) {
      _ready = _load();
    } else {
      _ready = Future<void>.value();
    }
  }

  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static MobilePlayerLayoutState _seedState(MobilePlayerLayout? initial) {
    final builtin = initialLayoutConfig();
    if (initial == null) {
      return MobilePlayerLayoutState(configs: [builtin], activeId: builtin.id);
    }
    final testConfig = MobilePlayerLayoutConfig(
      id: 'test',
      name: '',
      layout: initial.sanitized(),
    );
    return MobilePlayerLayoutState(
      configs: [builtin, testConfig],
      activeId: testConfig.id,
      loaded: true,
      hasStoredLayout: true,
    );
  }

  /// Читает сохранённый набор до первого кадра (main.dart), чтобы при
  /// старте не мелькала стандартная композиция.
  static Future<MobilePlayerLayoutNotifier> preload() async {
    final notifier = MobilePlayerLayoutNotifier();
    await notifier._ready;
    return notifier;
  }

  MobilePlayerLayoutState _initial({
    MobilePlayerLayoutNotice? notice,
    String? noticeName,
    bool hasStoredLayout = false,
    String? unsupportedRaw,
  }) {
    final builtin = initialLayoutConfig();
    return MobilePlayerLayoutState(
      configs: [builtin],
      activeId: builtin.id,
      loaded: true,
      hasStoredLayout: hasStoredLayout,
      notice: notice,
      noticeName: noticeName,
      unsupportedRaw: unsupportedRaw,
    );
  }

  Future<void> _load() async {
    try {
      final raw = await AppDatabase.instance.getSetting(
        MobilePlayerLayoutLibrary.storageKey,
      );
      if (raw != null && raw.trim().isNotEmpty) {
        await _loadLibrary(raw);
        return;
      }
      final legacy = await AppDatabase.instance.getSetting(
        MobilePlayerLayoutLibrary.legacyKey,
      );
      if (legacy != null && legacy.trim().isNotEmpty) {
        await _migrateLegacy(legacy);
        return;
      }
      if (!mounted) return;
      state = _initial();
    } on MobilePlayerLayoutVersionError catch (error) {
      if (!mounted) return;
      state = _initial(
        notice: MobilePlayerLayoutNotice.unsupportedVersion,
        hasStoredLayout: true,
        unsupportedRaw: error.raw,
      );
    } on MobilePlayerLayoutFormatError catch (error) {
      debugPrint('MobilePlayerLayout: damaged record: ${error.message}');
      if (!mounted) return;
      state = _initial(
        notice: MobilePlayerLayoutNotice.damagedConfig,
        hasStoredLayout: true,
      );
    } catch (error, stack) {
      debugPrint('MobilePlayerLayout: read failed: $error\n$stack');
      if (!mounted) return;
      state = _initial(notice: MobilePlayerLayoutNotice.readFailed);
    }
  }

  Future<void> _loadLibrary(String raw) async {
    final library = MobilePlayerLayoutLibrary.decode(raw);
    final activeId = library.activeId;
    final requested = library.byId(activeId);
    final damagedActive = library.damagedIds.contains(activeId);
    final missingActive =
        activeId != MobilePlayerLayoutConfig.initialId && requested == null;
    var notice = library.damagedIds.isEmpty
        ? null
        : MobilePlayerLayoutNotice.damagedConfig;
    var noticeName = library.noticeName;
    if (damagedActive) {
      notice = MobilePlayerLayoutNotice.damagedConfig;
    } else if (missingActive) {
      notice = MobilePlayerLayoutNotice.missingActiveConfig;
      noticeName = null;
    }
    if (!mounted) return;
    state = MobilePlayerLayoutState(
      configs: _withLyricsBackfill(library.configs),
      activeId: damagedActive || missingActive
          ? MobilePlayerLayoutConfig.initialId
          : library.activeId,
      loaded: true,
      hasStoredLayout: true,
      notice: notice,
      noticeName: noticeName,
    );
  }

  /// Старые пользовательские конфиги хранили только обычную сцену, поэтому
  /// lyrics открывался штатной раскладкой и «терял» правки. Дописываем
  /// шаблон текста в памяти; в хранилище он попадёт при следующем done.
  static List<MobilePlayerLayoutConfig> _withLyricsBackfill(
    List<MobilePlayerLayoutConfig> configs,
  ) {
    return [
      for (final config in configs)
        if (!config.builtin &&
            config.layout.zones != null &&
            config.lyricsLayout == null)
          config.copyWith(lyricsLayout: MobilePlayerLayoutTemplates.lyrics())
        else
          config,
    ];
  }

  Future<void> _migrateLegacy(String raw) async {
    MobilePlayerLayout decoded;
    try {
      decoded = MobilePlayerLayout.decode(raw).sanitized();
    } on MobilePlayerLayoutVersionError {
      if (!mounted) return;
      state = _initial(
        notice: MobilePlayerLayoutNotice.unsupportedVersion,
        hasStoredLayout: true,
        unsupportedRaw: raw,
      );
      return;
    } on MobilePlayerLayoutFormatError {
      if (!mounted) return;
      state = _initial(
        notice: MobilePlayerLayoutNotice.damagedConfig,
        hasStoredLayout: true,
      );
      return;
    }
    final builtin = initialLayoutConfig();
    final migrated = MobilePlayerLayoutConfig(
      id: MobilePlayerLayoutLibrary.legacyConfigId(raw),
      name: '',
      layout: decoded,
      // Раскладка с зонами уже редактировалась в новом редакторе; без
      // шаблона текста lyrics-сцена открывалась бы штатной.
      lyricsLayout: decoded.zones == null
          ? null
          : MobilePlayerLayoutTemplates.lyrics(),
    );
    final library = MobilePlayerLayoutLibrary(
      configs: [builtin, migrated],
      activeId: migrated.id,
    );
    // Пишем мигрированный набор сразу: повторный запуск не должен
    // мигрировать ту же запись второй раз. Старый ключ остаётся как есть.
    try {
      await AppDatabase.instance.setSettingStrict(
        MobilePlayerLayoutLibrary.storageKey,
        library.encode(),
      );
    } catch (error, stack) {
      // Чтение удалось — работаем с раскладкой в памяти; запись повторим
      // при следующем применении.
      debugPrint('MobilePlayerLayout: migration write failed: $error\n$stack');
    }
    if (!mounted) return;
    state = MobilePlayerLayoutState(
      configs: library.configs,
      activeId: library.activeId,
      loaded: true,
      hasStoredLayout: true,
    );
  }

  Future<void> _persist(MobilePlayerLayoutLibrary library) async {
    final normalized = MobilePlayerLayoutLibrary(
      configs: [
        library.initial,
        for (final config in library.userConfigs)
          config.copyWith(
            layout: config.layout.sanitized(),
            lyricsLayout: config.lyricsLayout?.sanitized(),
          ),
      ],
      activeId: library.activeId,
    );
    await AppDatabase.instance.setSettingStrict(
      MobilePlayerLayoutLibrary.storageKey,
      normalized.encode(),
    );
    if (!mounted) return;
    state = MobilePlayerLayoutState(
      configs: normalized.configs,
      activeId: normalized.activeId,
      loaded: true,
      hasStoredLayout: true,
    );
  }

  /// Применяет раскладку к активному конфигу. Если активна «Исходная» и
  /// раскладка изменена, создаётся новый пользовательский конфиг — так
  /// встроенная композиция остаётся неприкосновенной.
  Future<void> apply(MobilePlayerLayout layout) => applyToConfig(
    state.activeId,
    layout,
    lyricsLayout: state.activeConfig.lyricsLayout,
  );

  /// «Применить» в редакторе: выбранный конфиг получает раскладку и
  /// становится активным. Для «Исходной» с изменённой геометрией
  /// создаётся новый конфиг.
  Future<void> applyToConfig(
    String configId,
    MobilePlayerLayout layout, {
    MobilePlayerLayout? lyricsLayout,
  }) async {
    final normalized = layout.sanitized();
    final current = state.configs;
    final target = state.byId(configId);
    if (target == null || target.isInitial) {
      if (target != null &&
          lyricsLayout == null &&
          sameLayoutGeometry(normalized, target.layout)) {
        await _persist(
          MobilePlayerLayoutLibrary(configs: current, activeId: target.id),
        );
        return;
      }
      final id = _newId();
      final created = MobilePlayerLayoutConfig(
        id: id,
        name: '',
        layout: normalized,
        lyricsLayout: lyricsLayout,
      );
      await _persist(
        MobilePlayerLayoutLibrary(configs: [...current, created], activeId: id),
      );
      return;
    }
    final updated = current
        .map(
          (config) => config.id == configId
              ? config.copyWith(
                  layout: normalized,
                  lyricsLayout: lyricsLayout,
                  clearLyricsLayout: lyricsLayout == null,
                )
              : config,
        )
        .toList();
    await _persist(
      MobilePlayerLayoutLibrary(configs: updated, activeId: configId),
    );
  }

  /// Сохраняет черновик как новый конфиг. Активным он становится только
  /// при [activate] (редактор активирует его через «Применить»).
  Future<String> saveAsNew(
    String name,
    MobilePlayerLayout layout, {
    bool activate = false,
    MobilePlayerLayout? lyricsLayout,
  }) async {
    final id = _newId();
    final config = MobilePlayerLayoutConfig(
      id: id,
      name: name.trim(),
      layout: layout.sanitized(),
      lyricsLayout: lyricsLayout,
    );
    await _persist(
      MobilePlayerLayoutLibrary(
        configs: [...state.configs, config],
        activeId: activate ? id : state.activeId,
      ),
    );
    return id;
  }

  /// Обновляет имя и/или раскладку пользовательского конфига. «Исходную»
  /// изменить нельзя.
  Future<void> updateConfig(
    String id, {
    String? name,
    MobilePlayerLayout? layout,
    bool? activate,
  }) async {
    final target = state.byId(id);
    if (target == null || target.isInitial) {
      throw ArgumentError.value(id, 'id', 'built-in layout is read-only');
    }
    final updated = state.configs
        .map(
          (config) => config.id == id
              ? config.copyWith(name: name?.trim(), layout: layout?.sanitized())
              : config,
        )
        .toList();
    await _persist(
      MobilePlayerLayoutLibrary(
        configs: updated,
        activeId: (activate ?? false) ? id : state.activeId,
      ),
    );
  }

  Future<void> renameConfig(String id, String name) =>
      updateConfig(id, name: name);

  /// Удаляет пользовательский конфиг. Если он был активным, активной в
  /// той же записи становится «Исходная».
  Future<void> deleteConfig(String id) async {
    final target = state.byId(id);
    if (target == null || target.isInitial) return;
    final remaining = state.configs.where((config) => config.id != id).toList();
    await _persist(
      MobilePlayerLayoutLibrary(
        configs: remaining,
        activeId: state.activeId == id
            ? MobilePlayerLayoutConfig.initialId
            : state.activeId,
      ),
    );
  }

  Future<void> activateConfig(String id) async {
    final target = state.byId(id);
    if (target == null || state.activeId == id) return;
    await _persist(
      MobilePlayerLayoutLibrary(configs: state.configs, activeId: id),
    );
  }

  Future<void> resetToInitial() =>
      activateConfig(MobilePlayerLayoutConfig.initialId);

  String _newId() {
    final base = DateTime.now().microsecondsSinceEpoch;
    var id = 'cfg-$base';
    var suffix = 0;
    while (state.byId(id) != null) {
      suffix++;
      id = 'cfg-$base-$suffix';
    }
    return id;
  }

  /// Перечитывает значение из БД после импорта резервной копии.
  Future<void> reload() => _load();
}
