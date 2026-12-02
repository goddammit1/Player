// lib/ui/pages/player/player_bottom_actions.dart
//
// Нижняя панель действий плеера. Редизайн по макету image.png: подложка
// делится на две части — левая пилюля с кнопками repeat / lyrics / queue
// и отдельный круг more справа. Все кнопки 48px. Расширение при
// нажатии/hover — со сдвигом соседей, механика как у кнопок
// player_controls (общие контроллеры + пересчёт ширин в одном
// AnimatedBuilder; Expanded queue амортизирует изменения ширины).

import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/player_conversions.dart';
import '../../../core/providers/global_theme_provider.dart';
import '../../../core/platform/haptic_helper.dart';
import '../../../core/player_service_interface.dart';
import '../../../core/track_actions.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/soulseek_models.dart';
import '../../widgets/queue_sheet.dart';
import '../../widgets/track_settings_sheet.dart';

// ── Размеры (макет image.png) ───────────────────────────────────────────────

/// Высота подложки (левая пилюля и внешнее кольцо more).
const double _kSubstrateHeight = 64;

/// Внутренний отступ подложки. Ровно настолько же левая пилюля выступает
/// за левый контентный паддинг player_page (repeat — по линии паддинга),
/// а круг more — за правый.
const double _kSubstratePadding = 8;

/// Высота/ширина всех кнопок.
const double _kButtonHeight = 48;

/// Радиус углов неактивных repeat/lyrics (скруглённый квадрат).
const double _kSquareRadius = 5;

/// Отступ между кнопками внутри левой пилюли.
const double _kInnerGap = 4;

/// Отступ между левой пилюлей и кругом more.
const double _kPillToMoreGap = 8;

/// Насколько кнопка расширяется при нажатии/hover (суммарно по OX).
/// Расширяется только нажатая кнопка — соседи сдвигаются, Expanded
/// queue амортизирует изменение ширины.
const double _kExpand = 16;

/// Насколько кнопка сжимает соседа при нажатии/hover: queue жмёт
/// repeat и lyrics, lyrics жмёт repeat (как нажатие play сжимает
/// боковые кнопки в player_controls).
const double _kNeighborPress = 6;

const Duration _kHoverDuration = Duration(milliseconds: 200);

// Фазы нажатия — как в player_controls: быстрый довод при нажатии,
// пружинистый откат при отпускании.
const Duration _kPressDuration = Duration(milliseconds: 100);
const Duration _kReleaseDuration = Duration(milliseconds: 450);

/// Довод фазы нажатия до конца при быстром тапе (контроллер не успел
/// дойти до expanded за [_kPressDuration]).
const Duration _kPressCompleteDuration = Duration(milliseconds: 80);

class PlayerBottomActions extends ConsumerStatefulWidget {
  const PlayerBottomActions({
    super.key,
    required this.player,
    required this.item,
    required this.queueCtrl,
    required this.colors,
    this.lyricsActive = false,
    this.onLyricsToggle,
    this.onSyncLyrics,
  });
  final PlayerServiceInterface player;
  final MediaItem item;
  final QueueSheetController queueCtrl;
  final AppColors colors;

  /// Активное состояние lyrics-кнопки (владеет им PlayerContent).
  final bool lyricsActive;

  /// Тап по lyrics: переключение lyrics-режима во владеющем стейте.
  /// `null` — lyrics-режим не поддерживается этой раскладкой (широкий
  /// десктоп пока без него), кнопка ничего не делает.
  final VoidCallback? onLyricsToggle;

  /// «Save & sync» из редактора текста.
  final VoidCallback? onSyncLyrics;

  @override
  ConsumerState<PlayerBottomActions> createState() =>
      _PlayerBottomActionsState();
}

/// Фаза расширения одной кнопки: нажатие и hover ведут одну и ту же
/// анимацию ширины. Контроллеры живут в стейте панели (а не в кнопках),
/// потому что ширины кнопок взаимозависимы — пересчитываются вместе в
/// одном AnimatedBuilder (соседи сдвигаются).
class _ExpandPhase {
  _ExpandPhase(this.anim);
  final AnimationController anim;
  bool pressed = false;
  bool hovered = false;
  bool get expanded => pressed || hovered;
}

class _PlayerBottomActionsState extends ConsumerState<PlayerBottomActions>
    with TickerProviderStateMixin {
  bool _queueDragged = false;
  double _startFingerY = 0;
  double _startValue = 0;

  // --- Фазы расширения кнопок ---
  late final _ExpandPhase _repeat = _ExpandPhase(_phaseController());
  late final _ExpandPhase _lyrics = _ExpandPhase(_phaseController());
  late final _ExpandPhase _more = _ExpandPhase(_phaseController());
  late final _ExpandPhase _queue = _ExpandPhase(_phaseController());

  AnimationController _phaseController() =>
      AnimationController(vsync: this, duration: _kPressDuration, value: 0);

  /// Soulseek: у текущего трека есть живая загрузка (в т.ч. на паузе) —
  /// точка на кнопке меню. Гаснет на completed / cancelled / failed.
  bool _downloading = false;
  StreamSubscription<SoulseekTransferEvent>? _transferSub;

  /// Поколение подписки: снимок старого трека не перезапишет состояние.
  int _transferGeneration = 0;

  @override
  void initState() {
    super.initState();
    _watchTransfers();
  }

  @override
  void didUpdateWidget(PlayerBottomActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) _watchTransfers();
  }

  @override
  void dispose() {
    _transferSub?.cancel();
    _repeat.anim.dispose();
    _lyrics.anim.dispose();
    _more.anim.dispose();
    _queue.anim.dispose();
    super.dispose();
  }

  // --- Фазы расширения (механика player_controls) ---

  void _press(_ExpandPhase phase, bool enabled) {
    if (!enabled) return;
    phase.pressed = true;
    _syncPhase(phase);
  }

  void _release(_ExpandPhase phase, bool enabled) {
    if (!enabled || !phase.pressed) return;
    phase.pressed = false;
    _syncPhase(phase);
  }

  void _setHovered(_ExpandPhase phase, bool enabled, bool value) {
    if (!enabled || phase.hovered == value) return;
    phase.hovered = value;
    _syncPhase(phase);
  }

  void _syncPhase(_ExpandPhase phase) {
    if (phase.expanded) {
      // Наведение мыши (без нажатия) — мягкий довод; нажатие — быстрый.
      final fromHover = phase.hovered && !phase.pressed;
      phase.anim.animateTo(
        1,
        duration: fromHover ? _kHoverDuration : _kPressDuration,
        curve: fromHover ? Curves.easeOutCubic : Curves.easeInOutQuart,
      );
    } else if (phase.anim.value >= 0.999) {
      // Откат — пружинистый.
      phase.anim.animateTo(
        0,
        duration: _kReleaseDuration,
        curve: Curves.easeOutBack,
      );
    } else {
      // Быстрый тап: фаза нажатия телефона короче [_kPressDuration],
      // контроллер не дошёл до единицы и откат с нуля не виден. Доводим
      // нажатие коротким рывком, затем откат. Повторное нажатие во время
      // довода откат не запускает.
      phase.anim
          .animateTo(
            1.0,
            duration: _kPressCompleteDuration,
            curve: Curves.easeOutCubic,
          )
          .then((_) {
            if (!phase.expanded) {
              phase.anim.animateTo(
                0,
                duration: _kReleaseDuration,
                curve: Curves.easeOutBack,
              );
            }
          });
    }
  }

  // --- Soulseek-бейдж ---

  void _watchTransfers() {
    _transferSub?.cancel();
    _transferSub = null;
    _downloading = false;
    final generation = ++_transferGeneration;
    final track = PlayerConversions.trackFromExtras(widget.item);
    final source = TrackActions.soulseekSource(track);
    final downloadId = TrackActions.soulseekDownloadId(track);
    if (source == null || downloadId == null) return;

    var sawEvent = false;
    _transferSub = TrackActions.soulseekTransfers(track).listen((event) {
      sawEvent = true;
      _setDownloading(!event.state.isTerminal);
    }, onError: (Object _) {});
    // Загрузка могла начаться до открытия плеера — событий до следующего
    // тика прогресса не будет.
    source.getTransfer(downloadId).then((info) {
      if (generation != _transferGeneration || sawEvent) return;
      _setDownloading(info != null && !info.state.isTerminal);
    }, onError: (Object _) {});
  }

  void _setDownloading(bool value) {
    if (!mounted || value == _downloading) return;
    setState(() => _downloading = value);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Левая пилюля выступает за левый контентный паддинг на ширину
        // внутреннего отступа (repeat — по линии паддинга), круг more —
        // на столько же за правый. Stack не клипает: общий Row шириной
        // maxWidth + 2*padding отцентрован и симметрично выходит за края.
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            AnimatedBuilder(
              animation: Listenable.merge([
                _repeat.anim,
                _lyrics.anim,
                _more.anim,
                _queue.anim,
              ]),
              builder: (context, _) {
                final queuePress = _queue.anim.value;
                final lyricsPress = _lyrics.anim.value;
                // lyrics при нажатии/hover жмёт repeat; queue жмёт обоих.
                final repeatWidth =
                    _kButtonHeight +
                    _kExpand * _repeat.anim.value -
                    _kNeighborPress * (queuePress + lyricsPress);
                final lyricsWidth =
                    _kButtonHeight +
                    _kExpand * _lyrics.anim.value -
                    _kNeighborPress * queuePress;
                // more: внутренний круг растёт, кольцо подложки тает.
                final moreInner = _kButtonHeight + _kExpand * _more.anim.value;

                return SizedBox(
                  width: constraints.maxWidth + _kSubstratePadding * 2,
                  height: _kSubstrateHeight,
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: _kSubstrateHeight,
                          padding: const EdgeInsets.symmetric(
                            horizontal: _kSubstratePadding,
                          ),
                          decoration: BoxDecoration(
                            color: widget.colors.background,
                            borderRadius: BorderRadius.circular(
                              _kSubstrateHeight / 2,
                            ),
                          ),
                          child: Row(
                            children: [
                              StreamBuilder<LoopMode>(
                                stream: widget.player.loopModeStream,
                                initialData: widget.player.loopMode,
                                builder: (context, snap) {
                                  final loop = snap.data ?? LoopMode.off;
                                  return _buildSquareButton(
                                    width: repeatWidth,
                                    phase: _repeat,
                                    // Активная кнопка — круг с elevatedHi.
                                    active: loop != LoopMode.off,
                                    icon: loop == LoopMode.one
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    semanticLabel: context.l10n.repeat,
                                    // Первая кнопка пилюли: левая сторона
                                    // скруглена полностью (шапка пилюли).
                                    capLeft: true,
                                    onTap: () {
                                      HapticHelper.light(ref: ref);
                                      widget.player.cycleLoopMode();
                                    },
                                  );
                                },
                              ),
                              const SizedBox(width: _kInnerGap),
                              _buildSquareButton(
                                width: lyricsWidth,
                                phase: _lyrics,
                                active: widget.lyricsActive,
                                icon: Icons.format_quote_rounded,
                                semanticLabel: context.l10n.lyricsToggle,
                                onTap: widget.onLyricsToggle == null
                                    ? null
                                    : () {
                                        HapticHelper.light(ref: ref);
                                        widget.onLyricsToggle!();
                                      },
                                enabled: widget.onLyricsToggle != null,
                              ),
                              const SizedBox(width: _kInnerGap),
                              Expanded(child: _buildQueueButton()),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: _kPillToMoreGap),
                      _buildMoreButton(moreInner),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  /// Кнопка-скруглённый квадрат (repeat / lyrics): расширяется при
  /// нажатии/hover — соседи сдвигаются (ширины пересчитываются в build).
  /// Активная становится кругом (радиус = половина высоты) с elevatedHi.
  /// [capLeft] — первая кнопка пилюли: в обычном состоянии левая сторона
  /// скруглена полностью (радиус = половина высоты), правая — [_kSquareRadius].
  Widget _buildSquareButton({
    required double width,
    required _ExpandPhase phase,
    required IconData icon,
    required VoidCallback? onTap,
    required bool active,
    required String semanticLabel,
    bool capLeft = false,
    bool enabled = true,
  }) {
    final BorderRadius borderRadius = active
        ? BorderRadius.circular(_kButtonHeight / 2)
        : capLeft
        ? BorderRadius.horizontal(
            left: Radius.circular(_kButtonHeight / 2),
            right: Radius.circular(_kSquareRadius),
          )
        : BorderRadius.circular(_kSquareRadius);
    return Semantics(
      button: true,
      enabled: enabled && onTap != null,
      label: semanticLabel,
      child: MouseRegion(
        onEnter: (_) => _setHovered(phase, enabled, true),
        onExit: (_) => _setHovered(phase, enabled, false),
        child: Listener(
          onPointerDown: (_) => _press(phase, enabled),
          onPointerUp: (_) => _release(phase, enabled),
          onPointerCancel: (_) => _release(phase, enabled),
          child: GestureDetector(
            onTap: onTap,
            child: SizedBox(
              width: width,
              height: _kButtonHeight,
              child: Material(
                color: active
                    ? widget.colors.elevatedHi
                    : widget.colors.elevated,
                borderRadius: borderRadius,
                child: Center(
                  child: Icon(icon, color: widget.colors.textPrimary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// more: отдельный круг (правая часть «разделённой» подложки) —
  /// кольцо цвета background вокруг кнопки. При нажатии/hover кнопка
  /// растёт и заполняет свою ячейку, кольцо тает; Expanded-пилюля слева
  /// амортизирует ширину.
  Widget _buildMoreButton(double innerSize) {
    return Semantics(
      button: true,
      label: context.l10n.moreActions,
      child: MouseRegion(
        onEnter: (_) => _setHovered(_more, true, true),
        onExit: (_) => _setHovered(_more, true, false),
        child: Listener(
          onPointerDown: (_) => _press(_more, true),
          onPointerUp: (_) => _release(_more, true),
          onPointerCancel: (_) => _release(_more, true),
          child: GestureDetector(
            onTap: () {
              HapticHelper.tripleTick(ref: ref);
              _showExtra(context);
            },
            child: SizedBox(
              width: _kSubstrateHeight,
              height: _kSubstrateHeight,
              child: Container(
                decoration: BoxDecoration(
                  color: widget.colors.background,
                  shape: BoxShape.circle,
                ),
                padding: EdgeInsets.all(
                  _kSubstratePadding * (1 - _more.anim.value),
                ),
                alignment: Alignment.center,
                child: SizedBox(
                  width: innerSize,
                  height: innerSize,
                  child: Material(
                    color: widget.colors.elevated,
                    shape: const CircleBorder(),
                    child: Stack(
                      children: [
                        Center(
                          child: Icon(
                            Icons.more_horiz_rounded,
                            color: widget.colors.textPrimary,
                          ),
                        ),
                        if (_downloading)
                          Positioned(
                            top: 2,
                            right: 2,
                            // Точка поверх кнопки не должна забирать тап у меню.
                            child: IgnorePointer(
                              child: Container(
                                key: const Key('player_menu_badge'),
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.redAccent,
                                  border: Border.all(
                                    color: widget.colors.background,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Очередь: тап открывает шторку, вертикальный свайп вверх тащит её
  /// непрерывно (жест переехал со старой широкой кнопки без изменений).
  /// Нажатие/hover сжимает repeat/lyrics — queue визуально забирает их
  /// место (Expanded).
  Widget _buildQueueButton() {
    return Semantics(
      button: true,
      label: context.l10n.queue,
      child: MouseRegion(
        onEnter: (_) => _setHovered(_queue, true, true),
        onExit: (_) => _setHovered(_queue, true, false),
        child: Listener(
          onPointerDown: (_) => _press(_queue, true),
          onPointerUp: (_) => _release(_queue, true),
          onPointerCancel: (_) => _release(_queue, true),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: (d) {
              _queueDragged = false;
              _startFingerY = d.globalPosition.dy;
              _startValue = widget.queueCtrl.value;
            },
            onVerticalDragUpdate: (d) {
              final currentFingerY = d.globalPosition.dy;
              final rawDy = _startFingerY - currentFingerY;

              final dy = rawDy > 10
                  ? rawDy - 10
                  : (rawDy < -10 ? rawDy + 10 : 0);

              if (!_queueDragged && rawDy > 5) {
                _queueDragged = true;
              }

              if (_queueDragged && dy != 0) {
                const dragDistanceForFullOpen = 690.0;
                final valueShift = dy / dragDistanceForFullOpen;
                final newValue = (_startValue + valueShift).clamp(0.0, 1.0);
                widget.queueCtrl.setValue(newValue);
              }
            },
            onVerticalDragEnd: (d) {
              if (_queueDragged) {
                widget.queueCtrl.settle(
                  d.primaryVelocity ?? 0,
                  fromButton: true,
                );
                _queueDragged = false;
              }
            },
            child: Material(
              color: widget.colors.elevated,
              // Крайняя кнопка пилюли: правая сторона — полная «шапка»
              // подложки (половина высоты), левая — мягче (как правый край
              // repeat), чтобы соседние скругления не спорили.
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(_kSquareRadius),
                right: Radius.circular(_kButtonHeight / 2),
              ),
              child: InkWell(
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(_kSquareRadius),
                  right: Radius.circular(_kButtonHeight / 2),
                ),
                onTap: () {
                  HapticHelper.tripleTick(ref: ref);
                  widget.queueCtrl.openPart();
                },
                child: SizedBox(
                  height: _kButtonHeight,
                  child: Center(
                    child: Icon(
                      Icons.queue_music_rounded,
                      color: widget.colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showExtra(BuildContext context) {
    // QUALITY-01: Track пересобирается через PlayerConversions.trackFromExtras
    // — с полным качеством (qualityScore/qualityLabel) и extra
    // (bitrate/sampleRate/bitDepth/extension/cacheKey/…). Ручная сборка
    // теряла эти поля → «unavailable» в деталях и слепой Download-статус.
    final m = widget.item;
    final track = PlayerConversions.trackFromExtras(m);

    showTrackSettingsSheet(
      context,
      track: track,
      currentMediaItem: m,
      onSyncLyrics: widget.onSyncLyrics,
    );
  }
}
