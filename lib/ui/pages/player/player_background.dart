import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../core/player_service_interface.dart';
import '../../../core/providers/appearance_provider.dart';
import '../../../core/providers/global_theme_provider.dart';
import '../../effects/motion.dart';
import 'player_loudness_gradient.dart';

/// Фон страницы плеера: градиент из палитры или размытая обложка.
///
/// Градиент рисуется всегда и служит подложкой: он виден, пока обложка
/// грузится, если она не загрузилась или её нет. На градиентной теме
/// ([PlayerBackgroundStyle.gradient]) яркость/насыщенность градиента
/// могут следовать громкости трека ([PlayerLoudnessGradient]).
class PlayerBackground extends StatelessWidget {
  const PlayerBackground({
    super.key,
    required this.style,
    required this.colors,
    required this.artwork,
    this.animate = true,
    this.backgroundOpacity = 1.0,
    this.artworkOpacity = 1.0,
    this.player,
    this.loudnessGlow = false,
    this.timingOffset = Duration.zero,
    this.onAudioOutputProbe,
    required this.child,
  });

  final PlayerBackgroundStyle style;
  final AppColors colors;

  /// Обложка текущего трека; `null` — обложки нет.
  final ImageProvider? artwork;

  /// `false` — фон не анимируется (плеер свёрнут и не виден). На [child]
  /// не влияет.
  final bool animate;

  /// Прозрачность фоновой подложки (градиент + размытая обложка).
  /// 1.0 — обычное поведение; меньшие значения «дозревают» фон отдельно от
  /// [child] — используется морфингом мини-плеера в полноэкранный.
  final double backgroundOpacity;

  /// Прозрачность ТОЛЬКО слоя размытой обложки — отдельно от
  /// [backgroundOpacity]. lyrics-режим гасит её синхронно с кроссфейдом
  /// сцены: панель и фон доезжают вместе, без длинного хвоста
  /// [AnimatedSwitcher] (1000 мс), который отставал от панели до секунды
  /// и «вспышкой» показывал предыдущее состояние на старте полёта морфа
  /// после недавнего тоггла. Смена режима НЕ должна перезапускать
  /// переключатель — он только для смены самой обложки (трек/докачка).
  final double artworkOpacity;

  /// Плеер-сервис для модуляции градиента громкостью; `null` — без модуляции
  /// (десктопная панель NowPlaying).
  final PlayerServiceInterface? player;

  /// Настройка «Ambient loudness glow»: яркость/насыщенность градиента
  /// следует громкости трека. Резолвит вызывающий (Riverpod-провайдер),
  /// поэтому [PlayerBackground] сам по себе Riverpod не требует.
  final bool loudnessGlow;

  /// Сдвиг таймингов (беспроводной вывод): передаётся в модуляцию градиента,
  /// чтобы фон не опережал звук в наушниках.
  final Duration timingOffset;

  /// Проба устройств на старте воспроизведения (см. PlayerLoudnessGradient).
  final VoidCallback? onAudioOutputProbe;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final artwork = this.artwork;
    final reduceMotion = Motion.reduced(context);

    // Структура дерева не зависит от стиля и обложки: иначе при их смене
    // пересоздавался бы весь контент плеера вместе с состоянием. Поэтому
    // градиент всегда [PlayerLoudnessGradient]: при выключенной модуляции
    // или blur-фоне (градиент там скрыт обложкой) он рисует базовые цвета.
    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: backgroundOpacity.clamp(0.0, 1.0),
          child: Stack(
            fit: StackFit.expand,
            children: [
              PlayerLoudnessGradient(
                colors: colors,
                player: player,
                enabled: loudnessGlow && !reduceMotion,
                active: animate && !reduceMotion,
                modulate: style == PlayerBackgroundStyle.gradient,
                timingOffset: timingOffset,
                onAudioOutputProbe: onAudioOutputProbe,
              ),
              // Прозрачность слоя обложки — ВНЕ AnimatedSwitcher'а: смена
              // режима не перезапускает его кроссфейд (тот отвечает только
              // за смену самой обложки), гашение lyrics живёт своей
              // прозрачностью и синхронно с панелью.
              Opacity(
                opacity: artworkOpacity.clamp(0.0, 1.0),
                child: TickerMode(
                  enabled: animate,
                  // Свёрнутый плеер меняет обложку сразу: иначе замороженные
                  // переходы копили бы слои, и при разворачивании гасли бы
                  // все разом.
                  child: AnimatedSwitcher(
                    duration: animate
                        ? Motion.duration(context, _crossFade)
                        : Duration.zero,
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: switch (style) {
                      PlayerBackgroundStyle.blur when artwork != null =>
                        _BlurredArtwork(
                          key: ValueKey(artwork),
                          artwork: artwork,
                        ),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }

  /// Как у перехода палитры (AnimatedPaletteNotifier).
  static const _crossFade = MotionDurations.crossFade;
}

/// Обложка, уменьшенная до [_decodeWidth] и растянутая на весь экран.
/// Мелкий декод сам размывает картинку, лёгкий блюр убирает ступеньки.
/// Пока обложка не загрузилась или если она битая, не рисуется ничего,
/// и виден градиент-подложка.
class _BlurredArtwork extends StatelessWidget {
  const _BlurredArtwork({super.key, required this.artwork});

  final ImageProvider artwork;

  static const _decodeWidth = 48;
  static const _sigma = 16.0;
  static const _fadeIn = MotionDurations.page;

  /// Затемнение поверх обложки: белый текст на белой обложке ≈ 5.7:1.
  /// Подбирается на устройстве (фаза 6 плана).
  static const _scrim = Color(0x99000000);

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Image(
        image: ResizeImage(artwork, width: _decodeWidth),
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
        frameBuilder: (_, image, frame, synchronous) {
          final loaded = synchronous || frame != null;
          return AnimatedOpacity(
            opacity: loaded ? 1 : 0,
            duration: Motion.duration(context, _fadeIn),
            child: loaded
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: _sigma,
                          sigmaY: _sigma,
                        ),
                        child: image,
                      ),
                      const ColoredBox(color: _scrim),
                    ],
                  )
                : image,
          );
        },
      ),
    );
  }
}
