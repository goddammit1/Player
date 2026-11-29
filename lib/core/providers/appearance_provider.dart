import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';

/// Алгоритм, которым цвета интерфейса извлекаются из обложки.
enum PaletteAlgorithm {
  /// Прежний HSL-экстрактор поверх palette_generator (dynamic_colors.dart).
  classic,

  /// Перцептивный алгоритм на HCT (material_color_utilities).
  perceptual,
}

/// Фон страницы плеера.
enum PlayerBackgroundStyle { gradient, blur }

/// Тема приложения.
///
/// Значение хранится в БД по [name], поэтому имена существующих значений
/// менять нельзя: `dynamic` — это тема Classic, под этим именем её сохранили
/// пользователи прежних версий.
enum AppThemeMode {
  /// Фиксированная чёрно-серая палитра.
  fixed(null, PlayerBackgroundStyle.gradient),

  /// Classic: цвета из обложки прежним алгоритмом.
  dynamic(PaletteAlgorithm.classic, PlayerBackgroundStyle.gradient),

  /// Цвета из обложки перцептивным алгоритмом.
  perceptual(PaletteAlgorithm.perceptual, PlayerBackgroundStyle.gradient),

  /// Perceptual + размытая обложка на странице плеера.
  blur(PaletteAlgorithm.perceptual, PlayerBackgroundStyle.blur);

  const AppThemeMode(this.paletteAlgorithm, this.playerBackground);

  /// Алгоритм извлечения цветов; `null` — цвета не зависят от обложки.
  final PaletteAlgorithm? paletteAlgorithm;

  final PlayerBackgroundStyle playerBackground;
}

/// Провайдер для хранения выбранного режима темы.
///
/// Используем StateNotifier, чтобы иметь асинхронную инициализацию
/// из SQLite и возможность сохранять выбор на диск.
final appThemeModeProvider =
    StateNotifierProvider<AppThemeModeNotifier, AppThemeMode>((ref) {
      return AppThemeModeNotifier();
    });

class AppThemeModeNotifier extends StateNotifier<AppThemeMode> {
  // Дефолт — фиксированная чёрно-серая палитра, как требует дизайн-контракт
  // (см. main.dart: «никакого цветного акцента»). Раньше по умолчанию была
  // dynamic-тема, и при жёлтой обложке трека вся панель (слайдер, бордеры,
  // разделители) заливалась производными цветами обложки. Пользователь
  // может включить dynamic в настройках — выбор сохраняется в БД.
  AppThemeModeNotifier() : super(AppThemeMode.fixed) {
    _ready = _load();
  }

  /// Завершается после окончания инициализации (нужно в тестах для
  /// детерминизма вместо `Future.delayed(Duration.zero)`).
  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'app_theme_mode';

  Future<void> _load() async {
    final saved = await AppDatabase.instance.getSetting(_key);
    if (saved != null) {
      final mode = AppThemeMode.values.firstWhere(
        (e) => e.name == saved,
        orElse: () => AppThemeMode.fixed,
      );
      state = mode;
    }
  }

  Future<void> setMode(AppThemeMode mode) async {
    if (state == mode) return;
    state = mode;
    await AppDatabase.instance.setSetting(_key, mode.name);
  }

  /// Перечитывает значение из БД (нужно после импорта полного бэкапа).
  Future<void> reload() => _load();
}

/// Стиль анимации открытия мини-плеера в полноэкранный режим.
enum PlayerOverlayAnimation {
  /// Кросс-фейд: мини-плеер растворяется, полноэкранный проявляется.
  fade,

  /// Морфинг: обложка «вылетает» из мини-плеера на своё место,
  /// интерполируя позицию, размер и радиус углов.
  morphing,
}

/// Провайдер стиля анимации оверлея плеера (ползунок/кнопки в Appearance).
/// Выбор сохраняется в БД — аналогично другим настройкам внешнего вида.
final playerOverlayAnimationProvider =
    StateNotifierProvider<
      PlayerOverlayAnimationNotifier,
      PlayerOverlayAnimation
    >((ref) {
      return PlayerOverlayAnimationNotifier();
    });

class PlayerOverlayAnimationNotifier
    extends StateNotifier<PlayerOverlayAnimation> {
  PlayerOverlayAnimationNotifier() : super(PlayerOverlayAnimation.fade) {
    _ready = _load();
  }

  /// Аналогично другим настройкам — для детерминизма в тестах.
  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'player_overlay_animation';

  Future<void> _load() async {
    final saved = await AppDatabase.instance.getSetting(_key);
    if (saved != null) {
      state = PlayerOverlayAnimation.values.firstWhere(
        (e) => e.name == saved,
        orElse: () => PlayerOverlayAnimation.fade,
      );
    }
  }

  Future<void> set(PlayerOverlayAnimation style) async {
    if (state == style) return;
    state = style;
    await AppDatabase.instance.setSetting(_key, style.name);
  }

  /// Перечитывает значение из БД (нужно после импорта полного бэкапа).
  Future<void> reload() => _load();
}

/// Интенсивность динамических цветов (0..1).
///
/// 0.0 — максимально спокойные цвета (почти монохром с лёгким оттенком
/// обложки), 1.0 — базовое поведение без приглушения. Влияет на темы,
/// извлекающие цвета из обложки: Classic (dynamic_colors.dart), Perceptual
/// и Blur (perceptual_colors.dart — приглушение в global_theme_provider.dart).
final colorIntensityProvider =
    StateNotifierProvider<ColorIntensityNotifier, double>((ref) {
      return ColorIntensityNotifier();
    });

class ColorIntensityNotifier extends StateNotifier<double> {
  ColorIntensityNotifier() : super(1.0) {
    _ready = _load();
  }

  /// Аналогично другим настройкам — для детерминизма в тестах.
  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'color_intensity';
  static const minValue = 0.0;
  static const maxValue = 1.0;

  Future<void> _load() async {
    final raw = await AppDatabase.instance.getSetting(_key);
    if (raw != null) {
      final value = double.tryParse(raw);
      if (value != null) {
        state = value.clamp(minValue, maxValue);
      }
    }
  }

  Future<void> setValue(double value) async {
    final clamped = value.clamp(minValue, maxValue);
    state = clamped;
    await AppDatabase.instance.setSetting(_key, clamped.toString());
  }

  /// Перечитывает значение из БД (нужно после импорта полного бэкапа).
  Future<void> reload() => _load();
}

/// Размер текста в lyrics-режиме.
enum LyricsTextSize {
  small(24),
  medium(26),
  large(28);

  const LyricsTextSize(this.fontSize);

  final double fontSize;
}

final lyricsTextSizeProvider =
    StateNotifierProvider<LyricsTextSizeNotifier, LyricsTextSize>((ref) {
      return LyricsTextSizeNotifier();
    });

class LyricsTextSizeNotifier extends StateNotifier<LyricsTextSize> {
  /// [initialState] используется только в тестах, чтобы не трогать БД.
  LyricsTextSizeNotifier({LyricsTextSize? initialState})
    : super(initialState ?? LyricsTextSize.small) {
    _ready = initialState == null ? _load() : Future<void>.value();
  }

  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'lyrics_text_size';

  Future<void> _load() async {
    final saved = await AppDatabase.instance.getSetting(_key);
    if (saved != null) {
      state = LyricsTextSize.values.firstWhere(
        (e) => e.name == saved,
        orElse: () => LyricsTextSize.small,
      );
    }
  }

  Future<void> set(LyricsTextSize value) async {
    if (state == value) return;
    state = value;
    await AppDatabase.instance.setSetting(_key, value.name);
  }

  /// Только для тестов: смена размера без обращения к БД.
  @visibleForTesting
  void setForTest(LyricsTextSize value) => state = value;

  Future<void> reload() => _load();
}

/// Насыщенность шрифта текста в lyrics-режиме.
enum LyricsTextWeight {
  lite(FontWeight.w500),
  normal(FontWeight.w600),
  highlight(FontWeight.w700);

  const LyricsTextWeight(this.fontWeight);

  final FontWeight fontWeight;
}

final lyricsTextWeightProvider =
    StateNotifierProvider<LyricsTextWeightNotifier, LyricsTextWeight>((ref) {
      return LyricsTextWeightNotifier();
    });

class LyricsTextWeightNotifier extends StateNotifier<LyricsTextWeight> {
  /// [initialState] используется только в тестах, чтобы не трогать БД.
  LyricsTextWeightNotifier({LyricsTextWeight? initialState})
    : super(initialState ?? LyricsTextWeight.normal) {
    _ready = initialState == null ? _load() : Future<void>.value();
  }

  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'lyrics_text_weight';

  Future<void> _load() async {
    final saved = await AppDatabase.instance.getSetting(_key);
    if (saved != null) {
      state = LyricsTextWeight.values.firstWhere(
        (e) => e.name == saved,
        orElse: () => LyricsTextWeight.normal,
      );
    }
  }

  Future<void> set(LyricsTextWeight value) async {
    if (state == value) return;
    state = value;
    await AppDatabase.instance.setSetting(_key, value.name);
  }

  Future<void> reload() => _load();
}

/// Анимация градиентной заливки активной строки текста (сверху вниз).
final lyricsGradientEnabledProvider =
    StateNotifierProvider<LyricsGradientEnabledNotifier, bool>((ref) {
      return LyricsGradientEnabledNotifier();
    });

class LyricsGradientEnabledNotifier extends StateNotifier<bool> {
  /// [initialState] используется только в тестах, чтобы не трогать БД.
  LyricsGradientEnabledNotifier({bool? initialState})
    : super(initialState ?? true) {
    _ready = initialState == null ? _load() : Future<void>.value();
  }

  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'lyrics_gradient_enabled';

  Future<void> _load() async {
    final saved = await AppDatabase.instance.getSetting(_key);
    if (saved != null) state = saved == 'true' || saved == '1';
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await AppDatabase.instance.setSetting(_key, enabled.toString());
  }

  Future<void> reload() => _load();
}

/// Размытие неактивных строк по расстоянию до активной.
final lyricsBlurEnabledProvider =
    StateNotifierProvider<LyricsBlurEnabledNotifier, bool>((ref) {
      return LyricsBlurEnabledNotifier();
    });

class LyricsBlurEnabledNotifier extends StateNotifier<bool> {
  /// [initialState] используется только в тестах, чтобы не трогать БД.
  LyricsBlurEnabledNotifier({bool? initialState})
    : super(initialState ?? true) {
    _ready = initialState == null ? _load() : Future<void>.value();
  }

  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'lyrics_blur_enabled';

  Future<void> _load() async {
    final saved = await AppDatabase.instance.getSetting(_key);
    if (saved != null) state = saved == 'true' || saved == '1';
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await AppDatabase.instance.setSetting(_key, enabled.toString());
  }

  Future<void> reload() => _load();
}

/// Реакция фона плеера на громкость: яркость и насыщенность градиента
/// следуют громкости играющего трека (припев — ярче, куплеты — тише).
/// Мобильно-only (извлечение огибающей — audio_waveforms), виден только
/// на градиентном фоне.
final ambientGlowEnabledProvider =
    StateNotifierProvider<AmbientGlowEnabledNotifier, bool>((ref) {
      return AmbientGlowEnabledNotifier();
    });

class AmbientGlowEnabledNotifier extends StateNotifier<bool> {
  AmbientGlowEnabledNotifier() : super(false) {
    _ready = _load();
  }

  /// Аналогично другим настройкам — для детерминизма в тестах.
  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const _key = 'ambient_glow_enabled';

  Future<void> _load() async {
    final saved = await AppDatabase.instance.getSetting(_key);
    if (saved != null) {
      state = saved == 'true' || saved == '1';
    }
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await AppDatabase.instance.setSetting(_key, enabled.toString());
  }

  /// Перечитывает значение из БД (нужно после импорта полного бэкапа).
  Future<void> reload() => _load();
}
