// lib/ui/pages/player/layout/editor/player_editor_scene.dart
//
// Сцена редактора: холст в режиме предпросмотра, слой жестов по зонам,
// рамка выделения и поднятая зона во время переноса.
//
// Рамка считается композером (`PlayerZoneComposition`), поэтому она не
// может разойтись с рендером; во время переноса она едет вместе с поднятой
// копией. Крестик на правом верхнем углу рамки удаляет зону, грип у правого
// нижнего — декоративный: он ничего не обещает и не ловит касания.
// Индикатор пресета показывает имя в семантике и номер точкой.

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../../../../core/mobile_player/player_layout.dart';
import '../../../../../core/mobile_player/player_zone_layout.dart';
import '../../../../../core/player_service_interface.dart';
import '../../../../../core/providers/global_theme_provider.dart';
import '../../../../../l10n/l10n.dart';
import '../../../../widgets/queue_sheet.dart';
import '../player_layout_canvas.dart';
import '../player_layout_playback.dart';

class PlayerEditorScene extends StatefulWidget {
  const PlayerEditorScene({
    super.key,
    required this.composition,
    required this.sceneLeft,
    required this.sceneTop,
    required this.colors,
    required this.item,
    required this.player,
    required this.playback,
    required this.queueCtrl,
    required this.lyricsScene,
    required this.lyricsChild,
    required this.selected,
    required this.dragZone,
    required this.dragOffset,
    required this.dragStartRect,
    required this.dragLayout,
    required this.onSelect,
    required this.onClearSelection,
    required this.onLyricsTap,
    required this.onZoneLongPressStart,
    required this.onZoneLongPressMove,
    required this.onZoneLongPressEnd,
    required this.onSwipePreset,
    required this.onMoveZone,
    required this.zoneLabel,
    required this.presetLabel,
  });

  final PlayerZoneComposition composition;
  final double sceneLeft;
  final double sceneTop;
  final AppColors colors;
  final MediaItem item;
  final PlayerServiceInterface player;
  final PlayerLayoutPlayback playback;
  final QueueSheetController queueCtrl;
  final bool lyricsScene;
  final Widget? lyricsChild;
  final PlayerZone? selected;
  final PlayerZone? dragZone;
  final Offset dragOffset;
  final Rect? dragStartRect;

  /// Раскладка на момент начала переноса: поднятая копия зоны рисуется по
  /// ней, поэтому содержимое не прыгает вместе с промежуточным порядком.
  final MobilePlayerLayout? dragLayout;
  final ValueChanged<PlayerZone> onSelect;
  final VoidCallback onClearSelection;
  final VoidCallback onLyricsTap;
  final void Function(PlayerZone zone, Rect rect) onZoneLongPressStart;
  final ValueChanged<Offset> onZoneLongPressMove;
  final ValueChanged<Offset> onZoneLongPressEnd;
  final void Function(PlayerZone zone, double dx) onSwipePreset;
  final void Function(PlayerZone zone, int delta) onMoveZone;
  final String Function(PlayerZone zone) zoneLabel;
  final String Function(PlayerZone zone, int preset) presetLabel;

  @override
  State<PlayerEditorScene> createState() => _PlayerEditorSceneState();
}

class _PlayerEditorSceneState extends State<PlayerEditorScene> {
  double _swipeDx = 0;
  Offset _longPressOffset = Offset.zero;

  /// Рамка перетаскиваемой зоны на момент начала жеста: композер во время
  /// переноса уже раскладывает зону в целевую позицию, поэтому его рамка
  /// прыгает по слотам, а не едет за пальцем.
  Rect? _longPressFrame;

  @override
  Widget build(BuildContext context) {
    final composition = widget.composition;
    final sceneLeft = widget.sceneLeft;
    final sceneTop = widget.sceneTop;
    final selected = widget.selected;
    final dragZone = widget.dragZone;
    final compositionRect = selected == null
        ? null
        : composition.frameOf(selected);
    // Во время переноса рамка (с грипом и индикатором) едет вместе с
    // поднятой копией: та же ширина/высота, что у рамки на старте, и то же
    // смещение от пальца. После броска рамка снова считается композером и
    // стоит на зоне в новом порядке.
    final flyingFrame =
        dragZone != null && dragZone == selected ? _longPressFrame : null;
    final selectedRect = flyingFrame != null
        ? flyingFrame.shift(widget.dragOffset)
        : compositionRect;
    // У нижнего края сцены бейдж пресета не помещается снизу: переносим его
    // над рамкой, иначе Scene обрежет подпись.
    final indicatorAbove =
        selectedRect != null &&
        selectedRect.bottom + 24 > composition.availableHeight;
    final presetIndex = selected == null
        ? 0
        : (composition.layout.zones?.preset[selected] ?? 0);
    final presetCount = selected == null
        ? PlayerZoneComposer.presetCount
        : PlayerZoneComposer.presetCountFor(
            selected,
            lyrics: widget.lyricsScene,
          );
    final l = context.l10n;
    final lyricsRect = composition.elementRect(MobilePlayerElementId.lyrics);
    final dragStart = widget.dragStartRect;
    final hiddenElements = dragZone == null
        ? const <MobilePlayerElementId>{}
        : zoneElementIds(dragZone, lyrics: widget.lyricsScene).toSet();
    // Размер сцены совпадает с размером базового холста: поднятая копия
    // вырезает из него прямоугольник зоны, поэтому координаты должны
    // совпадать один в один.
    final sceneSize = Size(
      composition.contentWidth + sceneLeft * 2,
      composition.availableHeight +
          sceneTop +
          PlayerZoneComposer.sceneBottomInset,
    );

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: PlayerLayoutCanvas(
                layout: composition.layout,
                item: widget.item,
                player: widget.player,
                colors: widget.colors,
                playback: widget.playback,
                queueCtrl: widget.queueCtrl,
                lyricsActive: widget.lyricsScene,
                lyricsFraction: widget.lyricsScene ? 1 : 0,
                lyricsChild: widget.lyricsChild,
                onLyricsToggle: widget.onLyricsTap,
                editable: false,
                animateLayout: dragZone != null,
                hiddenElements: hiddenElements,
                virtualContentWidth: composition.contentWidth,
                padding: const EdgeInsets.fromLTRB(
                  MobilePlayerBounds.contentPadding,
                  0,
                  MobilePlayerBounds.contentPadding,
                  PlayerZoneComposer.sceneBottomInset,
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: GestureDetector(
            key: const Key('player_editor_scene_background'),
            behavior: HitTestBehavior.translucent,
            onTap: widget.onClearSelection,
          ),
        ),
        for (final frame in composition.frames.values)
          Positioned(
            key: ValueKey('player_editor_zone_slot_${frame.zone.id}'),
            left: sceneLeft + frame.rect.left,
            top: sceneTop + frame.rect.top,
            width: frame.rect.width,
            height: frame.rect.height,
            child: Semantics(
              button: true,
              label: widget.zoneLabel(frame.zone),
              customSemanticsActions: {
                CustomSemanticsAction(label: l.playerEditorNextPreset): () =>
                    widget.onSwipePreset(frame.zone, -1),
                CustomSemanticsAction(label: l.playerEditorPrevPreset): () =>
                    widget.onSwipePreset(frame.zone, 1),
                CustomSemanticsAction(label: l.playerEditorMoveUp): () =>
                    widget.onMoveZone(frame.zone, -1),
                CustomSemanticsAction(label: l.playerEditorMoveDown): () =>
                    widget.onMoveZone(frame.zone, 1),
              },
              child: GestureDetector(
                key: Key('player_editor_zone_${frame.zone.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onSelect(frame.zone),
                onLongPressStart: (_) {
                  _longPressOffset = Offset.zero;
                  _longPressFrame = frame.rect;
                  // Поднятая копия рисуется по контентному прямоугольнику:
                  // половины зазоров в рамке — это воздух вокруг зоны, а не
                  // её содержимое.
                  widget.onZoneLongPressStart(frame.zone, frame.content);
                },
                onLongPressMoveUpdate: (details) {
                  _longPressOffset = details.offsetFromOrigin;
                  widget.onZoneLongPressMove(_longPressOffset);
                },
                onLongPressEnd: (_) =>
                    widget.onZoneLongPressEnd(_longPressOffset),
                onLongPressCancel: () =>
                    widget.onZoneLongPressEnd(_longPressOffset),
                onHorizontalDragStart: (_) => _swipeDx = 0,
                onHorizontalDragUpdate: (details) =>
                    _swipeDx += details.delta.dx,
                onHorizontalDragEnd: (details) {
                  final dx = _swipeDx;
                  final velocity = details.primaryVelocity ?? 0;
                  _swipeDx = 0;
                  // Drag начинается только после touch slop, поэтому любой
                  // завершённый жест уже намеренный: прежний порог 24 dp
                  // оставлял мёртвую зону, где не срабатывало ни свайп, ни
                  // тап. Короткий быстрый флик без смещения тоже считается.
                  final delta = dx != 0 ? dx : velocity;
                  if (delta != 0) widget.onSwipePreset(frame.zone, delta);
                },
                onHorizontalDragCancel: () => _swipeDx = 0,
              ),
            ),
          ),
        Positioned(
          left: sceneLeft + lyricsRect.left,
          top: sceneTop + lyricsRect.top,
          width: lyricsRect.width,
          height: lyricsRect.height,
          child: GestureDetector(
            key: const Key('player_editor_lyrics_target'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.onLyricsTap,
          ),
        ),
        if (dragZone != null &&
            dragStart != null &&
            widget.dragLayout != null)
          Positioned(
            left: sceneLeft + dragStart.left + widget.dragOffset.dx,
            top: sceneTop + dragStart.top + widget.dragOffset.dy,
            width: dragStart.width,
            height: dragStart.height,
            child: IgnorePointer(
              child: Transform.scale(
                scale: 1.03,
                child: ClipRect(
                  key: const Key('player_editor_lifted_zone'),
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned(
                        left: -(sceneLeft + dragStart.left),
                        top: -(sceneTop + dragStart.top),
                        width: sceneSize.width,
                        height: sceneSize.height,
                        child: PlayerLayoutCanvas(
                          layout: widget.dragLayout!,
                          item: widget.item,
                          player: widget.player,
                          colors: widget.colors,
                          playback: widget.playback,
                          queueCtrl: widget.queueCtrl,
                          lyricsActive: widget.lyricsScene,
                          lyricsFraction: widget.lyricsScene ? 1 : 0,
                          lyricsChild: widget.lyricsChild,
                          onLyricsToggle: widget.onLyricsTap,
                          editable: false,
                          virtualContentWidth: composition.contentWidth,
                          padding: const EdgeInsets.fromLTRB(
                            MobilePlayerBounds.contentPadding,
                            0,
                            MobilePlayerBounds.contentPadding,
                            PlayerZoneComposer.sceneBottomInset,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        // Рамка выделения едет вместе с перетаскиваемой зоной и рисуется
        // выше поднятой копии: иначе копия закрывала бы её боковые стороны.
        if (selectedRect != null)
          Positioned(
            left: sceneLeft + selectedRect.left,
            top: sceneTop + selectedRect.top,
            width: selectedRect.width,
            height: selectedRect.height,
            child: _SelectionOverlay(
              key: const Key('player_editor_selection_frame'),
              colors: widget.colors,
              label: widget.presetLabel(selected!, presetIndex),
              presetIndex: presetIndex,
              presetCount: presetCount,
              indicatorAbove: indicatorAbove,
            ),
          ),
      ],
    );
  }
}

class _SelectionOverlay extends StatelessWidget {
  const _SelectionOverlay({
    super.key,
    required this.colors,
    required this.label,
    required this.presetIndex,
    required this.presetCount,
    required this.indicatorAbove,
  });

  final AppColors colors;
  final String label;
  final int presetIndex;
  final int presetCount;
  final bool indicatorAbove;

  @override
  Widget build(BuildContext context) {
    return Stack(
      // Без expand Positioned(right/bottom) считались бы от размера по
      // содержимому, а не от рамки зоны.
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.elevatedHi, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: indicatorAbove ? -10 : null,
          bottom: indicatorAbove ? null : -10,
          child: IgnorePointer(
            child: Center(
              child: _PresetIndicator(
                key: const Key('player_editor_preset_indicator'),
                colors: colors,
                label: label,
                index: presetIndex,
                count: presetCount,
              ),
            ),
          ),
        ),
        // Грип размера по макету: длинные закруглённые плечи вдоль правой и
        // нижней сторон рамки на её границе. Ничего не ресайзит и не
        // участвует в семантике.
        Positioned(
          right: 0,
          bottom: 0,
          width: _CornerGrip.size,
          height: _CornerGrip.size,
          child: _CornerGrip(colors: colors),
        ),
      ],
    );
  }
}

/// Крестик удаления зоны. Живёт отдельным слоем выше пилюли, чтобы
/// оставаться видимым и рабочим при любом её положении. Видимый круг
/// центрирован на правом верхнем углу рамки, как минусы на макете: половина
/// снаружи, половина внутри.
class PlayerEditorZoneDeleteBadge extends StatelessWidget {
  const PlayerEditorZoneDeleteBadge({
    super.key,
    required this.colors,
    required this.label,
    required this.onDelete,
  });

  /// Область касания — полные 48×48: крестик у самого края остаётся удобным.
  static const double hitSize = 48;

  /// Видимый круг: крупнее прежних 20 dp, чтобы читался как элемент макета.
  static const double badgeSize = 28;

  final AppColors colors;
  final String label;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        key: const Key('player_editor_zone_delete'),
        behavior: HitTestBehavior.opaque,
        onTap: onDelete,
        child: SizedBox(
          width: hitSize,
          height: hitSize,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                key: const Key('player_editor_zone_delete_badge'),
                width: badgeSize,
                height: badgeSize,
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.elevatedHi,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.textPrimary, width: 1),
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Грип изменения размера у правого нижнего угла рамки: длинные плечи идут
/// вдоль правой и нижней сторон, внешний угол закруглён с тем же радиусом,
/// что и рамка (16), концы круглые. Рисуется поверх самой границы: половина
/// толщины выходит за рамку, поэтому бокс стоит впритык к углу, а плечи уходят
/// внутрь. Пока декоративный — жест не подключён.
class _CornerGrip extends StatelessWidget {
  const _CornerGrip({required this.colors});

  /// Сторона бокса; сам рисунок выходит за неё на половину толщины плеча.
  /// Заметно крупнее прежних 44 dp: на макете `resize.png` грип занимает
  /// около трети стороны зоны.
  static const double size = 58;

  /// Радиус закругления совпадает с радиусом рамки зоны.
  static const double radius = 16;

  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomPaint(
          key: const Key('player_editor_zone_corner'),
          size: const Size.square(size),
          painter: _CornerGripPainter(
            body: colors.elevatedHi,
            core: colors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// Два плеча с закруглённым внешним углом, как грип на макете: светлое
/// тело и тонкая светлая жилка по центру.
class _CornerGripPainter extends CustomPainter {
  const _CornerGripPainter({required this.body, required this.core});

  final Color body;
  final Color core;

  /// Длина прямого плеча до закругления.
  static const double _arm = 30;
  static const double _thickness = 8;
  static const double _coreWidth = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(
      size.width - _CornerGrip.radius,
      size.height - _CornerGrip.radius,
    );
    const r = _CornerGrip.radius;
    final path = Path()
      // Правая сторона: плечо вниз до начала закругления.
      ..moveTo(center.dx + r, center.dy - _arm)
      ..lineTo(center.dx + r, center.dy)
      // Закругление ровно по границе рамки.
      ..arcToPoint(
        Offset(center.dx, center.dy + r),
        radius: const Radius.circular(r),
        clockwise: true,
      )
      // Нижняя сторона: плечо влево.
      ..lineTo(center.dx - _arm, center.dy + r);
    final bodyPaint = Paint()
      ..color = body
      ..style = PaintingStyle.stroke
      ..strokeWidth = _thickness
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final corePaint = Paint()
      ..color = core
      ..style = PaintingStyle.stroke
      ..strokeWidth = _coreWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas
      ..drawPath(path, bodyPaint)
      ..drawPath(path, corePaint);
  }

  @override
  bool shouldRepaint(_CornerGripPainter oldDelegate) =>
      oldDelegate.body != body || oldDelegate.core != core;
}

/// Точки пресетов. Активная точка всегда стоит в центре, остальные
/// сдвигаются вокруг неё анимацией, поэтому смена стиля читается как
/// перекатывание карусели, а не как мгновенная замена набора. Все точки
/// остаются внутри капсулы на всём протяжении анимации.
class _PresetIndicator extends StatelessWidget {
  const _PresetIndicator({
    super.key,
    required this.colors,
    required this.label,
    required this.index,
    required this.count,
  });

  static const double _width = 60;
  static const double _height = 20;
  static const double _dotSize = 6;
  static const double _activeDotSize = 10;

  /// Шаг больше прежних 8 dp — зазор между точками читается, — но капсула
  /// расширена вместе с ним: 30 ± (2 * 12) ± 3 = 3..57 при ширине 60, поэтому
  /// крайняя точка целиком помещается в капсулу на всём протяжении анимации.
  static const double _step = 12;

  final AppColors colors;
  final String label;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final center = _width / 2;
    return Semantics(
      label: label,
      child: SizedBox(
        width: _width,
        height: _height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.elevatedHi,
            borderRadius: BorderRadius.circular(_height / 2),
            border: Border.all(color: colors.textPrimary),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_height / 2),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < count; i++)
                  AnimatedPositioned(
                    key: ValueKey('player_editor_preset_dot_$i'),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    left:
                        center +
                        (i - index) * _step -
                        (i == index ? _activeDotSize : _dotSize) / 2,
                    top:
                        (_height - (i == index ? _activeDotSize : _dotSize)) / 2,
                    width: i == index ? _activeDotSize : _dotSize,
                    height: i == index ? _activeDotSize : _dotSize,
                    child: _dot(i == index),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dot(bool active) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? colors.textPrimary : colors.background,
      ),
    );
  }
}
