// lib/ui/pages/player/layout/player_layout_canvas.dart
//
// Холст пользовательской раскладки. Один и тот же виджет рисует живой
// плеер и черновик редактора: геометрия считается общим солвером, поэтому
// редактор не может показать одно, а плеер — другое.
//
// Во время жеста редактор показывает предложенную позицию, а остальные
// элементы остаются на месте.
//
//
// Частые обновления позиции ограничены элементами дорожки, маркера и
// отметок времени: они подписаны на потоки сами, холст не перестраивается
// на каждый тик.

import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../../core/mobile_player/player_layout.dart';
import '../../../../core/mobile_player/player_layout_metrics.dart';
import '../../../../core/mobile_player/player_layout_solver.dart';
import '../../../../core/mobile_player/player_zone_layout.dart';
import '../../../../core/player_service_interface.dart';
import '../../../../core/providers/global_theme_provider.dart';
import '../../../l10n/display_text.dart';
import '../../../widgets/queue_sheet.dart';
import '../../../../l10n/l10n.dart';
import 'player_layout_bottom_row.dart';
import 'player_layout_elements.dart';
import 'player_layout_playback.dart';
import 'player_layout_track.dart';
import '../transport_press.dart';

const playerLayoutInvalidColor = Color(0xFFFF5252);

class PlayerLayoutCanvas extends StatefulWidget {
  const PlayerLayoutCanvas({
    super.key,
    required this.layout,
    required this.item,
    required this.player,
    required this.colors,
    required this.playback,
    required this.queueCtrl,
    required this.lyricsActive,
    required this.onLyricsToggle,
    this.onSyncLyrics,
    this.onDismiss,
    this.artworkKey,
    this.titleKey,
    this.artistKey,
    this.editable = false,
    this.snapToGrid = false,
    this.animateLayout = false,
    this.hiddenElements = const {},
    this.selectedIds = const {},
    this.invalid = const {},
    this.onSelect,
    this.onGestureSelect,
    this.elementLabel,
    this.onMoveTo,
    this.onResizeTo,
    this.onDragEnd,
    this.onDragCancel,
    this.minHeight = 0,
    this.fitToBounds = false,
    this.syncMode = false,
    this.virtualContentWidth,
    this.playerViewportHeight,
    this.artworkHidden = false,
    this.titleHidden = false,
    this.artistHidden = false,
    this.lyricsChild,
    this.lyricsFraction = 0,
    this.bottomRowInteractive,
    this.onRepeatAction,
    this.reference,
    this.referenceFrames = const {},
    this.gestureLayout,
    this.rawPositions = false,
    this.padding = const EdgeInsets.symmetric(
      horizontal: MobilePlayerBounds.contentPadding,
    ),
  });

  final MobilePlayerLayout layout;
  final MediaItem item;
  final PlayerServiceInterface player;
  final AppColors colors;
  final PlayerLayoutPlayback playback;
  final QueueSheetController queueCtrl;
  final bool lyricsActive;
  final VoidCallback onLyricsToggle;
  final VoidCallback? onSyncLyrics;
  final VoidCallback? onDismiss;

  /// Ключи для замеров морфинга.
  final GlobalKey? artworkKey;
  final GlobalKey? titleKey;
  final GlobalKey? artistKey;

  /// Режим редактора: элементы не нажимаются, сверху лежат жесты
  /// перемещения и ручка размера.
  final bool editable;
  final bool snapToGrid;

  /// Анимировать перестановку элементов, даже когда холст не в режиме
  /// редактирования. Нужен редактору зон: при перетаскивании соседние зоны
  /// уступают место плавно, как иконки на домашнем экране.
  final bool animateLayout;

  /// Элементы, которые не рисуются. Редактор прячет содержимое поднятой
  /// зоны в базовом холсте, чтобы показать его отдельной копией под пальцем.
  final Set<MobilePlayerElementId> hiddenElements;

  final Set<MobilePlayerElementId> selectedIds;
  final Set<MobilePlayerElementId> invalid;
  final ValueChanged<MobilePlayerElementId>? onSelect;
  final ValueChanged<MobilePlayerElementId>? onGestureSelect;
  final String Function(MobilePlayerElementId)? elementLabel;

  /// Новые координаты элемента: `x`/`w` — доли ширины контента, `y`/`h` —
  /// dp. Значения непрерывные, без округления до сетки.
  final void Function(MobilePlayerElementId id, double x, double y)? onMoveTo;

  /// `lockTextHeight` выставляется, когда пользователь потянул ручку по
  /// вертикали: текст переходит из автоматической высоты в фиксированную.
  final void Function(
    MobilePlayerElementId id,
    double w,
    double h,
    bool lockTextHeight,
  )?
  onResizeTo;
  final VoidCallback? onDragEnd;
  final VoidCallback? onDragCancel;

  /// Минимальная высота холста. Редактор передаёт высоту экрана телефона,
  /// чтобы сетка занимала весь кадр; живой плеер — 0.
  final double minHeight;

  /// Масштабировать холст целиком, если он не помещается (редактор).
  /// Живой плеер вместо этого прокручивается.
  final bool fitToBounds;

  /// Режим синхронизации текста: если стрелки скрыты, внизу появляется
  /// временная строка ±5 с — обе команды остаются доступны.
  final bool syncMode;

  /// Ширина контентной области виртуального плеера. Редактор передаёт
  /// ширину реального экрана, чтобы квадратная обложка, высота текста и
  /// пересечения совпадали с живым плеером. `null` — взять из constraints.
  final double? virtualContentWidth;
  final double? playerViewportHeight;

  /// Обложка скрыта на время полёта морфинга (слот остаётся в раскладке).
  final bool artworkHidden;

  /// Название и исполнитель скрыты, пока летящая текстовая копия не
  /// растворилась: иначе на середине перехода виден двойной текст.
  final bool titleHidden;
  final bool artistHidden;

  /// Поле текста песни, которое занимает фактический слот обложки. Строит
  /// владелец (у редактора нет сервиса текста). `null` — режим выключен.
  final Widget? lyricsChild;

  /// Прогресс кроссфейда обложка ↔ текст внутри слота [0..1].
  final double lyricsFraction;

  /// Интерактивность общего нижнего ряда. В редакторе в режиме правки
  /// ряд перекрыт областями выбора, а в предпросмотре кнопки меняют
  /// локальное состояние.
  final bool? bottomRowInteractive;

  /// Повтор в предпросмотре: локальный цикл вместо команды живому плееру.
  final VoidCallback? onRepeatAction;

  final Widget? reference;
  final Map<MobilePlayerElementId, Rect> referenceFrames;
  final MobilePlayerLayout? gestureLayout;

  /// Не нормализовать верхний край и выравнивать контент от верха, чтобы
  /// координаты совпадали с рамками редактора даже при `pinnedStartY`.
  final bool rawPositions;

  /// Внешние отступы холста. В редакторе — 0 (рамка телефона задаёт
  /// собственные поля), в плеере — штатные 24 dp.
  final EdgeInsets padding;

  @override
  State<PlayerLayoutCanvas> createState() => _PlayerLayoutCanvasState();
}

class _PlayerLayoutCanvasState extends State<PlayerLayoutCanvas>
    with TickerProviderStateMixin {
  Offset _dragAccum = Offset.zero;
  PlayerElementPlacement? _dragStartPlacement;
  Rect? _dragStartFrame;
  bool _gestureActive = false;
  double _contentHeight = 0;
  double _gestureMinHeight = 0;
  double _naturalContentWidth = 1;
  double _naturalScale = 1;
  static const double _syncRowHeight = 56;
  static const double _dismissOverscroll = 56;
  static const Duration _reflowDuration = Duration(milliseconds: 180);
  static const double _hiddenLyricsGap = 12;
  double? _topDragDistance;

  /// Прокрутка холста в живом плеере: нужна, чтобы открыть временную
  /// область текста при скрытой обложке и вернуть прежнее место на выходе.
  final ScrollController _scroll = ScrollController();
  double? _lyricsScrollRestore;
  double _hiddenLyricsTop = 0;

  /// Анимация раскрытия транспортной строки — та же, что в живом
  /// `PlayerControls`. Без неё любой нестандартный стиль зоны controls
  /// (и lyrics-сцена) терял анимацию нажатия.
  late final PlayerTransportPress _transport = PlayerTransportPress(
    vsync: this,
  );

  bool get _usesHiddenLyrics =>
      widget.lyricsChild != null &&
      widget.lyricsFraction > 0 &&
      !widget.layout[MobilePlayerElementId.lyricsPanel].visible &&
      !widget.layout[MobilePlayerElementId.artwork].visible;

  double _hiddenLyricsHeight(double contentWidth) =>
      (contentWidth * 0.62).clamp(180.0, 320.0);

  // Прокрутка выигрывает вертикальный жест у оверлея. Передаём ему
  // только завершённый жест от верхней границы, без инерции и отмены.
  bool _handleScroll(ScrollNotification notification) {
    final dismiss = widget.onDismiss;
    if (dismiss == null ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    switch (notification) {
      case ScrollStartNotification():
        _topDragDistance =
            notification.dragDetails != null &&
                notification.metrics.extentBefore == 0
            ? 0
            : null;
      case ScrollUpdateNotification():
        if (notification.metrics.extentBefore > 0) _topDragDistance = null;
      case OverscrollNotification():
        final distance = _topDragDistance;
        if (distance != null &&
            notification.dragDetails != null &&
            notification.overscroll < 0) {
          _topDragDistance = distance - notification.overscroll;
        }
      case ScrollEndNotification():
        final distance = _topDragDistance;
        _topDragDistance = null;
        if (notification.dragDetails != null &&
            distance != null &&
            distance >= _dismissOverscroll) {
          dismiss();
        }
    }
    return false;
  }

  bool get _showSyncRow =>
      widget.syncMode &&
      (!widget.layout[MobilePlayerElementId.previous].visible ||
          !widget.layout[MobilePlayerElementId.next].visible);

  /// «Мозаика» живёт у верхнего края, как на референсе; остальные
  /// композиции прижаты к нижнему краю доступной высоты — так же, как
  /// штатная ветка `PlayerContent`.
  ///
  /// При центрировании высота `SafeArea` зависела от режима системной
  /// навигации: с жестами она на высоту панели навигации больше, чем с
  /// тремя кнопками, и центрирование делило эту разницу между верхом и
  /// низом — под композицией появлялась пустая полоса, и она выглядела
  /// сдвинутой вверх. Нижняя привязка держит нижний ряд на одном и том же
  /// расстоянии от края безопасной области, а лишняя высота уходит наверх.
  bool get _useRawPositions =>
      widget.rawPositions || (widget.layout.zones?.hasCustomPositions ?? false);

  Alignment get _contentAlignment =>
      widget.layout.template == MobilePlayerLayoutTemplate.mosaic ||
          _useRawPositions
      ? Alignment.topCenter
      : Alignment.bottomCenter;

  @override
  void didUpdateWidget(PlayerLayoutCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _dragAccum = Offset.zero;
      _dragStartPlacement = null;
      _dragStartFrame = null;
      _gestureActive = false;
    }
    final wasHidden =
        oldWidget.lyricsChild != null &&
        oldWidget.lyricsFraction > 0 &&
        !oldWidget.layout[MobilePlayerElementId.lyricsPanel].visible &&
        !oldWidget.layout[MobilePlayerElementId.artwork].visible;
    final nowHidden = _usesHiddenLyrics;
    if (nowHidden && !wasHidden) {
      _lyricsScrollRestore = _scroll.hasClients ? _scroll.offset : null;
      _scheduleHiddenLyricsScroll();
    } else if (!nowHidden && wasHidden) {
      final restore = _lyricsScrollRestore;
      _lyricsScrollRestore = null;
      if (restore != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scroll.hasClients) return;
          _scroll.jumpTo(restore.clamp(0.0, _scroll.position.maxScrollExtent));
        });
      }
    }
  }

  void _scheduleHiddenLyricsScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (!position.hasContentDimensions) return;
      final target = (_hiddenLyricsTop - 8).clamp(
        0.0,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() <= 1) return;
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _transport.configure(context);
  }

  @override
  void dispose() {
    _transport.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setTransportPressed(MobilePlayerElementId id, bool pressed) {
    final target = switch (id) {
      MobilePlayerElementId.previous => TransportPressTarget.previous,
      MobilePlayerElementId.playPause => TransportPressTarget.playPause,
      MobilePlayerElementId.next => TransportPressTarget.next,
      _ => null,
    };
    if (target == null) return;
    pressed ? _transport.press(target) : _transport.release(target);
  }

  Map<MobilePlayerElementId, double> _measureTexts(
    BuildContext context,
    double contentWidth,
  ) {
    return measurePlayerLayoutTextHeights(
      context: context,
      layout: widget.layout,
      item: widget.item,
      contentWidth: contentWidth,
    );
  }

  void _startDrag(
    MobilePlayerElementId id,
    DragStartDetails details,
    Rect frame,
  ) {
    final stored = (widget.gestureLayout ?? widget.layout)[id];
    // Жест начинается с того места, где элемент нарисован: солвер мог
    // сдвинуть его из сохранённой позиции (рост текста/обложки).
    final displayed = stored.copyWith(
      x: widget.gestureLayout != null
          ? stored.x
          : (frame.left / math.max(1, _naturalContentWidth)).clamp(0.0, 1.0),
      y: math.max(0, frame.top),
      w: id == MobilePlayerElementId.artwork
          ? (frame.width / math.max(1, _naturalContentWidth)).clamp(0.0, 1.0)
          : stored.w,
    );
    setState(() {
      _dragStartPlacement = displayed;
      _dragStartFrame = frame;
      _dragAccum = Offset.zero;
      _gestureMinHeight = _contentHeight;
      _gestureActive = true;
    });
    (widget.onGestureSelect ?? widget.onSelect)?.call(id);
  }

  void _updateDrag(MobilePlayerElementId id, DragUpdateDetails details) {
    final start = _dragStartPlacement;
    final move = widget.onMoveTo;
    if (start == null || move == null) return;
    final width = math.max(1, _naturalContentWidth);
    _dragAccum += details.delta / _canvasScale;
    final x = start.x + _dragAccum.dx / width;
    final y = start.y + _dragAccum.dy;
    if (widget.snapToGrid) {
      move(id, x, y);
    } else {
      move(
        id,
        x.clamp(0.0, 1.0 - start.w),
        y.clamp(0.0, MobilePlayerBounds.maxHeight - start.h),
      );
    }
  }

  void _startResize(
    MobilePlayerElementId id,
    DragStartDetails details,
    Rect frame,
  ) {
    setState(() {
      _dragStartPlacement = (widget.gestureLayout ?? widget.layout)[id];
      _dragStartFrame = frame;
      _dragAccum = Offset.zero;
      _gestureMinHeight = _contentHeight;
      _gestureActive = true;
    });
    (widget.onGestureSelect ?? widget.onSelect)?.call(id);
  }

  void _updateResize(MobilePlayerElementId id, DragUpdateDetails details) {
    final start = _dragStartPlacement;
    final frame = _dragStartFrame;
    final resize = widget.onResizeTo;
    if (start == null || frame == null || resize == null) return;
    final width = math.max(1, _naturalContentWidth);
    final spec = specFor(id);
    _dragAccum += details.delta / _canvasScale;
    final minWidthFraction = spec.minWidth / width;
    final rawWidth = (frame.width + _dragAccum.dx) / width;
    final w = widget.snapToGrid
        ? rawWidth
        : rawWidth.clamp(
            minWidthFraction,
            id == MobilePlayerElementId.more ? 1.0 : 1.0 - start.x,
          );
    if (id == MobilePlayerElementId.artwork) {
      resize(id, w, w * width, false);
      return;
    }
    final rawHeight = frame.height + _dragAccum.dy;
    final h = widget.snapToGrid
        ? rawHeight
        : rawHeight.clamp(
            spec.minHeight,
            MobilePlayerBounds.maxHeight - start.y,
          );
    final lockTextHeight = spec.supportsAutoHeight && _dragAccum.dy.abs() > 0.5;
    resize(id, w, h, lockTextHeight);
  }

  void _finishGesture({bool cancelled = false}) {
    if (!_gestureActive && _dragStartPlacement == null) return;
    setState(() {
      _dragAccum = Offset.zero;
      _dragStartPlacement = null;
      _dragStartFrame = null;
      _gestureMinHeight = 0;
      _gestureActive = false;
    });
    if (cancelled) {
      widget.onDragCancel?.call();
    } else {
      widget.onDragEnd?.call();
    }
  }

  double get _canvasScale {
    if (widget.fitToBounds) return _naturalScale;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return 1;
    final scale = box.getTransformTo(null).getMaxScaleOnAxis();
    return scale <= 0 ? 1 : scale;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = math.max(
          1.0,
          widget.virtualContentWidth ??
              (constraints.maxWidth - widget.padding.horizontal),
        );
        final naturalWidth = contentWidth + widget.padding.horizontal;
        _naturalContentWidth = contentWidth;
        final viewportHeight =
            widget.playerViewportHeight ?? constraints.maxHeight;
        final compactViewport =
            viewportHeight.isFinite &&
            (MediaQuery.orientationOf(context) == Orientation.landscape ||
                viewportHeight < naturalWidth);
        final textHeights = _measureTexts(context, contentWidth);
        final geometry = MobilePlayerLayoutSolver.solve(
          layout: widget.layout,
          contentWidth: contentWidth,
          textHeights: textHeights,
          // Во время жеста редактор рисует ровно то, что двигает палец.
          resolveCollisions: !widget.editable || !_gestureActive,
          includeHidden: widget.editable,
          normalizeTop: !widget.editable && !_useRawPositions,
          maxContentHeight:
              compactViewport && !_gestureActive && widget.reference == null
              ? viewportHeight
              : null,
        );

        final contentBottom = math.max(
          math.max(
                geometry.contentHeight,
                _independentPill(geometry)?.bottom ?? 0,
              ) +
              widget.padding.bottom,
          widget.minHeight,
        );
        final hiddenLyricsExtra = _usesHiddenLyrics
            ? _hiddenLyricsGap + _hiddenLyricsHeight(contentWidth)
            : 0.0;
        _hiddenLyricsTop = contentBottom + _hiddenLyricsGap;
        final contentHeight = math.max(
          contentBottom +
              hiddenLyricsExtra +
              (_showSyncRow ? _syncRowHeight : 0),
          math.max(1.0, _gestureMinHeight),
        );
        _contentHeight = contentHeight;
        _naturalScale = widget.fitToBounds
            ? math.min(
                1.0,
                math.min(
                  constraints.maxWidth.isFinite
                      ? constraints.maxWidth / naturalWidth
                      : 1.0,
                  constraints.maxHeight.isFinite
                      ? constraints.maxHeight / contentHeight
                      : 1.0,
                ),
              )
            : 1.0;

        final contentStack = AnimatedBuilder(
          animation: _transport.animation,
          builder: (context, _) => Stack(
            clipBehavior: Clip.none,
            children: _buildChildren(context, geometry, textHeights),
          ),
        );

        Widget stack = SizedBox(
          width: naturalWidth,
          height: contentHeight,
          child: contentStack,
        );

        if (widget.editable) {
          // В редакторе холст не прокручивается: он масштабируется
          // целиком, чтобы жест перемещения не конкурировал с вертикальным
          // скроллом. BoxFit.scaleDown не увеличивает короткую раскладку.
          if (widget.fitToBounds) {
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: _contentAlignment,
              child: stack,
            );
          }
          return stack;
        }

        if (!constraints.maxHeight.isFinite) {
          // Редактор предпросмотра живёт внутри прокручиваемого холста:
          // высота не ограничена, отдаём естественный размер.
          return Align(
            alignment: _contentAlignment,
            child: SizedBox(
              width: naturalWidth,
              height: contentHeight,
              child: contentStack,
            ),
          );
        }

        final freeHeight = constraints.maxHeight - contentHeight;
        if (freeHeight >= 0) {
          return Align(
            alignment: _contentAlignment,
            child: SizedBox(
              width: naturalWidth,
              height: contentHeight,
              child: contentStack,
            ),
          );
        }
        // Не хватает высоты — вертикальная прокрутка. Горизонтальная
        // дорожка выигрывает жест у страницы сама (onHorizontalDrag).
        return Listener(
          // После отмены указателя Flutter может прислать ScrollEnd с
          // DragEndDetails. Сбрасываем жест перед обработкой ScrollEnd.
          onPointerCancel: (_) => _topDragDistance = null,
          child: NotificationListener<ScrollNotification>(
            onNotification: _handleScroll,
            child: SingleChildScrollView(
              primary: false,
              controller: _scroll,
              physics: const ClampingScrollPhysics(),
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: naturalWidth,
                  height: contentHeight,
                  child: contentStack,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildChildren(
    BuildContext context,
    MobilePlayerLayoutGeometry geometry,
    Map<MobilePlayerElementId, double> textHeights,
  ) {
    final reference = widget.reference;
    final canonical = canonicalBottomRow(widget.layout, geometry.contentWidth);
    final rowIds = canonical == null
        ? const <MobilePlayerElementId>[]
        : playerBottomActionIds.take(3);
    // Раскрытие транспортной строки: базовые слоты штатные 56/170/56,
    // поэтому кнопки можно перераспределить так же, как `PlayerControls`.
    final animateTransport =
        !widget.editable &&
        reference == null &&
        widget.playback.interactive &&
        PlayerZoneComposer.usesStockTransportGeometry(widget.layout);
    final basePrevious = animateTransport
        ? widget.referenceFrames[MobilePlayerElementId.previous] ??
              geometry.rectOf(MobilePlayerElementId.previous)
        : null;
    final basePlay = animateTransport
        ? widget.referenceFrames[MobilePlayerElementId.playPause] ??
              geometry.rectOf(MobilePlayerElementId.playPause)
        : null;
    final baseNext = animateTransport
        ? widget.referenceFrames[MobilePlayerElementId.next] ??
              geometry.rectOf(MobilePlayerElementId.next)
        : null;

    Rect? transportRect(MobilePlayerElementId id) {
      final prev = basePrevious;
      final play = basePlay;
      final next = baseNext;
      if (prev == null || play == null || next == null) return null;
      final scale = prev.width <= 0
          ? 1.0
          : prev.width / PlayerTransportPress.sideBaseWidth;
      final playV = _transport.play.value;
      final prevV = _transport.previous.value;
      final nextV = _transport.next.value;
      final prevWidth =
          prev.width -
          PlayerTransportPress.sideCompressedWidth * scale * playV +
          PlayerTransportPress.sideExpandedWidth * scale * prevV;
      final nextWidth =
          next.width -
          PlayerTransportPress.sideCompressedWidth * scale * playV +
          PlayerTransportPress.sideExpandedWidth * scale * nextV;
      final playWidth =
          play.width +
          PlayerTransportPress.playExpandedWidth * scale * playV -
          PlayerTransportPress.playSideReduction * scale * (prevV + nextV);
      final gap = play.left - prev.right;
      final playLeft = prev.left + prevWidth + gap;
      final nextLeft = playLeft + playWidth + gap;
      return switch (id) {
        MobilePlayerElementId.previous => Rect.fromLTWH(
          prev.left,
          prev.top,
          prevWidth,
          prev.height,
        ),
        MobilePlayerElementId.playPause => Rect.fromLTWH(
          playLeft,
          prev.top,
          playWidth,
          prev.height,
        ),
        MobilePlayerElementId.next => Rect.fromLTWH(
          nextLeft,
          prev.top,
          nextWidth,
          prev.height,
        ),
        _ => null,
      };
    }

    PlayerElementFrame? frameOf(MobilePlayerElementId id) {
      var rect = widget.referenceFrames[id] ?? geometry.rectOf(id);
      if (rect == null) return null;
      rect = transportRect(id) ?? rect;
      final actual = widget.editable && rowIds.contains(id)
          ? Rect.fromCenter(
              center: rect.center,
              width: rect.width,
              height: PlayerBottomRowMetrics.buttonHeight,
            )
          : rect;
      return PlayerElementFrame(rect: actual, rows: 0);
    }

    Rect occupiedRectOf(MobilePlayerElementId id, Rect rect) {
      if (reference != null || !_usesStockTransportSurface(id)) return rect;
      // The saved slot includes spacing around the button's surface.
      final inset = math.min(playerLayoutControlPadding, rect.width / 2);
      return EdgeInsets.symmetric(horizontal: inset).deflateRect(rect);
    }

    final order = <MobilePlayerElementId>[];
    for (final id in widget.layout.readingOrder) {
      if (geometry.frameOf(id) != null) order.add(id);
    }
    if (widget.editable) {
      for (final id in MobilePlayerElementId.values) {
        if (id == MobilePlayerElementId.marker) continue;
        if (!order.contains(id)) order.add(id);
      }
    }

    final selectedId = widget.selectedIds.length == 1
        ? widget.selectedIds.first
        : null;
    final children = <Widget>[
      if (reference != null)
        Positioned.fill(
          child: ExcludeSemantics(excluding: widget.editable, child: reference),
        ),
    ];
    if (reference != null && !widget.editable) return children;
    if (widget.editable && widget.snapToGrid) {
      children.add(
        Positioned.fill(
          key: const Key('player_layout_grid'),
          left: widget.padding.left,
          right: widget.padding.right,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _LayoutGridPainter(
                color: widget.colors.textPrimary.withValues(alpha: 0.11),
                occupied: [
                  for (final id in order)
                    if (widget.layout[id].visible)
                      if (frameOf(id) case final frame?)
                        occupiedRectOf(id, frame.rect),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final guideRects = <MobilePlayerElementId, Rect>{};
    final duration = widget.animateLayout || (widget.editable && !_gestureActive)
        ? _reflowDuration
        : Duration.zero;
    final hideBottomRow = widget.hiddenElements.contains(
      MobilePlayerElementId.repeat,
    );
    if (canonical != null && reference == null && !hideBottomRow) {
      children.add(
        AnimatedPositioned(
          key: const ValueKey('player_layout_bottom_row_position'),
          duration: duration,
          curve: Curves.easeOutCubic,
          left: widget.padding.left + canonical.pill.left,
          top:
              geometry.frameOf(MobilePlayerElementId.repeat)?.top ??
              canonical.repeat.top,
          width: canonical.pill.width,
          height: PlayerBottomRowMetrics.substrateHeight,
          child: _buildBottomRow(canonical.pill.width),
        ),
      );
    }
    if (widget.layout.independentActions && reference == null) {
      final pill = _independentPill(geometry);
      if (pill != null) {
        children.add(
          AnimatedPositioned.fromRect(
            key: const ValueKey('player_layout_independent_pill'),
            duration: duration,
            curve: Curves.easeOutCubic,
            rect: pill.shift(Offset(widget.padding.left, 0)),
            child: DecoratedBox(
              key: const Key('player_bottom_row_pill'),
              decoration: BoxDecoration(
                color: widget.colors.background,
                borderRadius: BorderRadius.circular(pill.height / 2),
              ),
            ),
          ),
        );
      }
    }
    for (final id in order) {
      final hiddenByLift = widget.hiddenElements.contains(id);
      if (hiddenByLift &&
          !(id == MobilePlayerElementId.lyricsPanel &&
              widget.lyricsChild != null)) {
        continue;
      }
      final frame = frameOf(id);
      if (frame == null) continue;
      final occupied = occupiedRectOf(id, frame.rect);
      final controlInset = occupied.left - frame.left;
      guideRects[id] = occupied;
      final inRow = rowIds.contains(id);
      if (inRow && !widget.editable) continue;
      final placement = widget.layout[id];
      final hidden = !placement.visible;
      final selected = widget.selectedIds.contains(id);
      final invalid = widget.invalid.contains(id);
      final stockMore =
          id == MobilePlayerElementId.more && canonical?.more != null;
      final authoredStock = _usesStockActionStyle(id);
      final element = reference != null || inRow
          ? const SizedBox.shrink()
          : stockMore
          ? _buildBottomRow(frame.width, includePill: false, includeMore: true)
          : authoredStock
          ? _buildBottomRow(frame.width, height: frame.height, action: id)
          : _buildElement(
              context,
              id,
              placement,
              geometry,
              frame.rect,
              onPressedChanged: animateTransport
                  ? (pressed) => _setTransportPressed(id, pressed)
                  : null,
            );

      Widget content = element;
      final textHeight = textHeights[id];
      if (!placement.autoHeight &&
          textHeight != null &&
          frame.height > 0 &&
          textHeight > frame.height) {
        // A fixed slot can be shorter than a line at the current font scale.
        // Lay out at the full line height, preserving the slot's aspect ratio.
        content = FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: frame.width * textHeight / frame.height,
            height: textHeight,
            child: element,
          ),
        );
      }
      if (specFor(id).kind == MobilePlayerElementKind.control &&
          !stockMore &&
          !authoredStock) {
        // Небольшой зазор между соседними кнопками: визуальные границы
        // не слипаются, но область касания остаётся в пределах кадра.
        content = Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: playerLayoutControlPadding,
          ),
          child: content,
        );
      }
      if (hiddenByLift) {
        content = IgnorePointer(child: Opacity(opacity: 0, child: content));
      } else if (hidden) {
        content = Opacity(opacity: 0.28, child: content);
      }
      if (widget.editable) {
        content = ExcludeSemantics(child: IgnorePointer(child: content));
      }

      children.add(
        AnimatedPositioned(
          key: ValueKey('player_layout_element_${id.id}'),
          duration: duration,
          curve: Curves.easeOutCubic,
          left: widget.padding.left + frame.left,
          top: frame.top,
          width: frame.width,
          height: frame.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                key: ValueKey('player_layout_content_box_${id.id}'),
                child: content,
              ),
              if (widget.editable)
                Positioned.fill(
                  key: ValueKey('player_layout_gesture_box_${id.id}'),
                  left: controlInset,
                  right: controlInset,
                  child: _gestureTarget(id, frame.rect),
                ),
              if (selected || invalid)
                Positioned.fill(
                  key: ValueKey('player_layout_border_${id.id}'),
                  left: controlInset,
                  right: controlInset,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: invalid
                              ? playerLayoutInvalidColor
                              : widget.colors.accent,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    if (_usesHiddenLyrics) {
      final width = geometry.contentWidth;
      final lyrics = widget.lyricsChild!;
      children.add(
        Positioned(
          key: const ValueKey('player_layout_hidden_lyrics'),
          left: widget.padding.left,
          top: _hiddenLyricsTop,
          width: width,
          height: _hiddenLyricsHeight(width),
          child: Opacity(
            opacity: widget.lyricsFraction.clamp(0.0, 1.0),
            child: _buildLyricsPanel(
              context,
              lyrics,
              radius: 20,
              showClose: true,
            ),
          ),
        ),
      );
    }
    if (widget.editable && !widget.snapToGrid && selectedId != null) {
      final selectedFrame = frameOf(selectedId);
      if (selectedFrame != null) {
        children.add(
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                // Направляющие живут в дереве всегда: их добавление или
                // удаление на старте жеста пересоздавало соседнюю ручку
                // размера и обрывало уже начатый drag.
                opacity: _gestureActive ? 1 : 0,
                child: CustomPaint(
                  key: const Key('player_layout_guides'),
                  painter: _LayoutGuidesPainter(
                    selected: occupiedRectOf(selectedId, selectedFrame.rect),
                    others: [
                      for (final entry in guideRects.entries)
                        if (entry.key != selectedId) entry.value,
                    ],
                    contentWidth: geometry.contentWidth,
                    color: widget.colors.accent,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    if (widget.editable &&
        selectedId != null &&
        specFor(selectedId).resizable) {
      final frame = frameOf(selectedId);
      if (frame != null) {
        final occupied = occupiedRectOf(selectedId, frame.rect);
        const hit = 48.0;
        const visual = 28.0;
        final canvasWidth = geometry.contentWidth + widget.padding.horizontal;
        final canvasHeight = math.max(geometry.contentHeight, widget.minHeight);
        final left = (widget.padding.left + occupied.right - hit / 2)
            .clamp(0.0, math.max(0.0, canvasWidth - hit))
            .toDouble();
        final top = (frame.rect.bottom - hit / 2)
            .clamp(0.0, math.max(0.0, canvasHeight - hit))
            .toDouble();
        children.add(
          Positioned(
            key: const ValueKey('player_layout_resize_handle_position'),
            left: left,
            top: top,
            width: hit,
            height: hit,
            child: GestureDetector(
              key: const Key('player_layout_resize_handle'),
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) => _startResize(selectedId, d, frame.rect),
              onPanUpdate: (d) => _updateResize(selectedId, d),
              onPanEnd: (_) => _finishGesture(),
              onPanCancel: () => _finishGesture(cancelled: true),
              child: Center(
                child: Container(
                  width: visual,
                  height: visual,
                  decoration: BoxDecoration(
                    color: widget.colors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: widget.colors.background,
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    Icons.open_in_full_rounded,
                    size: 14,
                    color: widget.colors.background,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    if (_showSyncRow) {
      children.add(
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 48,
          child: Center(
            child: Container(
              key: const Key('player_layout_sync_row'),
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: widget.colors.elevated,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: widget.colors.outline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: PlayerLayoutNavButton(
                      forward: false,
                      variant: PlayerElementVariants.navArrowBare,
                      player: widget.player,
                      playback: widget.playback,
                      colors: widget.colors,
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: PlayerLayoutNavButton(
                      forward: true,
                      variant: PlayerElementVariants.navArrowBare,
                      player: widget.player,
                      playback: widget.playback,
                      colors: widget.colors,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return children;
  }

  Widget _tightText({
    required GlobalKey? key,
    required String? align,
    required double maxWidth,
    required Widget child,
  }) {
    return Align(
      alignment: alignmentOf(align),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: IntrinsicWidth(
          child: KeyedSubtree(key: key, child: child),
        ),
      ),
    );
  }

  Widget _buildLyricsPanel(
    BuildContext context,
    Widget child, {
    required double radius,
    required bool showClose,
    Color color = Colors.transparent,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: color,
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (showClose)
              Positioned(
                top: 0,
                right: 0,
                child: Semantics(
                  button: true,
                  label: context.l10n.lyricsToggle,
                  child: GestureDetector(
                    key: const Key('player_layout_lyrics_close'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onLyricsToggle,
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.colors.background.withValues(
                              alpha: 0.72,
                            ),
                          ),
                          child: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: widget.colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomRow(
    double width, {
    bool includePill = true,
    bool includeMore = false,
    MobilePlayerElementId? action,
    double height = PlayerBottomRowMetrics.buttonHeight,
  }) {
    return LoopModeBuilder(
      playback: widget.playback,
      builder: (context, mode) => IgnorePointer(
        ignoring: widget.editable,
        child: PlayerBottomRow(
          key: includePill && action == null
              ? const Key('player_layout_bottom_row')
              : null,
          colors: widget.colors,
          item: widget.item,
          loopMode: mode,
          lyricsActive: widget.lyricsActive,
          interactive:
              widget.bottomRowInteractive ??
              (!widget.editable && widget.playback.interactive),
          allowTrackActions: widget.playback.interactive,
          queueCtrl: widget.queueCtrl,
          width: width,
          includePill: includePill,
          includeMore: includeMore || action == MobilePlayerElementId.more,
          action: action,
          height: height,
          onRepeat:
              widget.onRepeatAction ?? () => widget.player.cycleLoopMode(),
          onLyrics: widget.onLyricsToggle,
          onSyncLyrics: widget.onSyncLyrics,
          onShowLyrics: widget.layout[MobilePlayerElementId.lyrics].visible
              ? null
              : widget.onLyricsToggle,
          onShowQueue: widget.layout[MobilePlayerElementId.queue].visible
              ? null
              : widget.queueCtrl.openPart,
        ),
      ),
    );
  }

  bool _usesStockActionStyle(MobilePlayerElementId id) =>
      widget.layout.independentActions &&
      playerBottomActionIds.contains(id) &&
      widget.layout[id].variant ==
          MobilePlayerLayoutTemplates.current()[id].variant;

  Rect? _independentPill(MobilePlayerLayoutGeometry geometry) {
    final buttons = [
      for (final id in playerBottomActionIds.take(3))
        if (widget.layout[id].visible &&
            _usesStockActionStyle(id) &&
            geometry.rectOf(id) != null)
          geometry.rectOf(id)!,
    ]..sort((a, b) => a.left.compareTo(b.left));
    Rect? pill;
    for (var index = 1; index < buttons.length; index++) {
      final left = buttons[index - 1];
      final right = buttons[index];
      if (right.left - left.right <=
              PlayerBottomRowMetrics.substratePadding * 2 &&
          right.top < left.bottom &&
          left.top < right.bottom) {
        pill = (pill ?? left).expandToInclude(right);
      }
    }
    return pill?.inflate(PlayerBottomRowMetrics.substratePadding);
  }

  Widget _gestureTarget(MobilePlayerElementId id, Rect frame) {
    return Semantics(
      label: widget.elementLabel?.call(id),
      button: true,
      child: GestureDetector(
        key: ValueKey('player_layout_gesture_${id.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelect?.call(id),
        onPanStart: (details) => _startDrag(id, details, frame),
        onPanUpdate: (details) => _updateDrag(id, details),
        onPanEnd: (_) => _finishGesture(),
        onPanCancel: () => _finishGesture(cancelled: true),
      ),
    );
  }

  bool _usesStockTransportSurface(MobilePlayerElementId id) =>
      widget.layout.usesStockNavigation(id) ||
      (id == MobilePlayerElementId.playPause &&
          widget.layout.template == MobilePlayerLayoutTemplate.current &&
          widget.layout[id].variant == PlayerElementVariants.playCapsule) ||
      ((id == MobilePlayerElementId.previous ||
              id == MobilePlayerElementId.next ||
              id == MobilePlayerElementId.playPause) &&
          PlayerZoneComposer.usesStockTransport(widget.layout));

  Widget _buildElement(
    BuildContext context,
    MobilePlayerElementId id,
    PlayerElementPlacement placement,
    MobilePlayerLayoutGeometry geometry,
    Rect frame, {
    ValueChanged<bool>? onPressedChanged,
  }) {
    final lyrics = widget.layout[MobilePlayerElementId.lyricsPanel].visible;
    switch (id) {
      case MobilePlayerElementId.artwork:
        final hasLyricsPanel =
            widget.layout[MobilePlayerElementId.lyricsPanel].visible;
        final fraction = hasLyricsPanel
            ? 0.0
            : widget.lyricsFraction.clamp(0.0, 1.0);
        final lyrics = widget.lyricsChild;
        final showLyrics = lyrics != null && fraction > 0;
        final artwork = KeyedSubtree(
          key: widget.artworkKey,
          child: Opacity(
            opacity: (widget.artworkHidden ? 0 : 1) * (1 - fraction),
            child: PlayerLayoutArtwork(
              item: widget.item,
              player: widget.player,
              playback: widget.playback,
              radius: geometry.artworkRadius,
              variant: placement.variant,
              colors: widget.colors,
              scaleOnPause: !hasLyricsPanel,
              showShadow: !MobilePlayerLayoutSolver.usesLyricsArtworkCard(
                widget.layout,
              ),
              interactive: widget.playback.interactive && !showLyrics,
            ),
          ),
        );
        if (!showLyrics) {
          return hasLyricsPanel
              ? Semantics(
                  image: true,
                  label: context.l10n.playerLayoutMiniArtwork,
                  child: artwork,
                )
              : artwork;
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            artwork,
            Positioned.fill(
              child: IgnorePointer(
                ignoring: fraction < 0.5,
                child: Opacity(
                  opacity: fraction,
                  child: _buildLyricsPanel(
                    context,
                    lyrics,
                    radius: geometry.artworkRadius,
                    showClose:
                        !widget.layout[MobilePlayerElementId.lyrics].visible,
                  ),
                ),
              ),
            ),
          ],
        );
      case MobilePlayerElementId.lyricsPanel:
        return _buildLyricsPanel(
          context,
          widget.lyricsChild ?? const SizedBox.shrink(),
          radius: 18,
          color: placement.variant == PlayerElementVariants.lyricsPanelCompact
              ? widget.colors.elevated
              : Colors.transparent,
          showClose:
              !widget.layout[MobilePlayerElementId.lyrics].visible &&
              widget.playback.interactive,
        );
      case MobilePlayerElementId.title:
        Widget title = PlayerLayoutTitle(
          text: widget.item.title,
          variant: placement.variant,
          align: placement.align,
          overflow: placement.overflow,
          colors: widget.colors,
          lyrics: lyrics,
        );
        if (widget.titleHidden) {
          title = Opacity(opacity: 0, child: title);
        }
        if (placement.variant == PlayerElementVariants.titleTwoLines ||
            placement.overflow == PlayerElementVariants.overflowScroll) {
          return KeyedSubtree(key: widget.titleKey, child: title);
        }
        return _tightText(
          key: widget.titleKey,
          align: placement.align,
          maxWidth: frame.width,
          child: title,
        );
      case MobilePlayerElementId.artist:
        Widget artist = PlayerLayoutArtist(
          item: widget.item,
          variant: placement.variant,
          align: placement.align,
          colors: widget.colors,
          lyrics: lyrics,
        );
        if (widget.artistHidden) {
          artist = Opacity(opacity: 0, child: artist);
        }
        return _tightText(
          key: widget.artistKey,
          align: placement.align,
          maxWidth: frame.width,
          child: artist,
        );
      case MobilePlayerElementId.previous:
        return PlayerLayoutNavButton(
          forward: false,
          variant: placement.variant,
          player: widget.player,
          playback: widget.playback,
          colors: widget.colors,
          stockShape: _usesStockTransportSurface(id),
          onPressedChanged: onPressedChanged,
        );
      case MobilePlayerElementId.playPause:
        return PlayerLayoutPlayPause(
          variant: placement.variant,
          player: widget.player,
          playback: widget.playback,
          colors: widget.colors,
          stockShape: _usesStockTransportSurface(id),
          onPressedChanged: onPressedChanged,
        );
      case MobilePlayerElementId.next:
        return PlayerLayoutNavButton(
          forward: true,
          variant: placement.variant,
          player: widget.player,
          playback: widget.playback,
          colors: widget.colors,
          stockShape: _usesStockTransportSurface(id),
          onPressedChanged: onPressedChanged,
        );
      case MobilePlayerElementId.repeat:
        return PlayerLayoutRepeatButton(
          variant: placement.variant,
          player: widget.player,
          playback: widget.playback,
          colors: widget.colors,
        );
      case MobilePlayerElementId.lyrics:
        return PlayerLayoutLyricsButton(
          variant: placement.variant,
          active: widget.lyricsActive,
          colors: widget.colors,
          onTap: widget.onLyricsToggle,
          enabled: widget.playback.interactive,
        );
      case MobilePlayerElementId.queue:
        return PlayerLayoutQueueButton(
          variant: placement.variant,
          colors: widget.colors,
          queueCtrl: widget.queueCtrl,
          interactive: widget.playback.interactive,
        );
      case MobilePlayerElementId.more:
        final lyricsVisible =
            widget.layout[MobilePlayerElementId.lyrics].visible;
        final queueVisible = widget.layout[MobilePlayerElementId.queue].visible;
        return PlayerLayoutMoreButton(
          variant: placement.variant,
          item: widget.item,
          colors: widget.colors,
          interactive: widget.playback.interactive,
          onSyncLyrics: widget.onSyncLyrics,
          onShowLyrics: lyricsVisible ? null : widget.onLyricsToggle,
          onShowQueue: queueVisible ? null : () => widget.queueCtrl.openPart(),
        );
      case MobilePlayerElementId.track:
        return PlayerLayoutTrack(
          item: widget.item,
          player: widget.player,
          playback: widget.playback,
          colors: widget.colors,
          trackVariant: placement.variant,
          markerVariant: widget.layout[MobilePlayerElementId.marker].variant,
          markerVisible: widget.layout[MobilePlayerElementId.marker].visible,
          fallbackDuration: widget.item.duration,
          inset: geometry.trackInset,
        );
      case MobilePlayerElementId.elapsed:
      case MobilePlayerElementId.remaining:
        return PlayerLayoutTimeLabel(
          id: id,
          variant: placement.variant,
          align: placement.align,
          timeMode: placement.timeMode,
          playback: widget.playback,
          fallbackDuration: widget.item.duration,
          colors: widget.colors,
        );
      case MobilePlayerElementId.shuffle:
      case MobilePlayerElementId.sleepTimer:
      case MobilePlayerElementId.details:
      case MobilePlayerElementId.addToPlaylist:
      case MobilePlayerElementId.editLyrics:
      case MobilePlayerElementId.download:
        return PlayerLayoutActionButton(
          id: id,
          variant: placement.variant,
          item: widget.item,
          player: widget.player,
          playback: widget.playback,
          colors: widget.colors,
          onSyncLyrics: widget.onSyncLyrics,
        );
      case MobilePlayerElementId.marker:
        return const SizedBox.shrink();
    }
  }
}

class _LayoutGridPainter extends CustomPainter {
  const _LayoutGridPainter({required this.color, required this.occupied});

  final Color color;
  final List<Rect> occupied;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final rect in occupied) {
      canvas.clipRect(rect, clipOp: ClipOp.difference);
    }
    final paint = Paint()..color = color;
    const step = MobilePlayerBounds.gridStep;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LayoutGridPainter old) =>
      old.color != color || !listEquals(old.occupied, occupied);
}

/// Направляющие выравнивания: края и центры других элементов и центральные
/// оси холста. Показываются только при приближении, поэтому не мешают
/// свободной компоновке.
class _LayoutGuidesPainter extends CustomPainter {
  _LayoutGuidesPainter({
    required this.selected,
    required this.others,
    required this.contentWidth,
    required this.color,
  });

  final Rect selected;
  final List<Rect> others;
  final double contentWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const threshold = 6.0;
    final xTargets = <double>[0, contentWidth / 2, contentWidth];
    final yTargets = <double>[0];
    for (final rect in others) {
      xTargets
        ..add(rect.left)
        ..add(rect.center.dx)
        ..add(rect.right);
      yTargets
        ..add(rect.top)
        ..add(rect.center.dy)
        ..add(rect.bottom);
    }
    final paint = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    void vertical(double x) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }

    void horizontal(double y) {
      canvas.drawLine(Offset(0, y), Offset(contentWidth, y), paint);
    }

    for (final edge in [selected.left, selected.center.dx, selected.right]) {
      final hit = xTargets
          .where((target) => (target - edge).abs() <= threshold)
          .toList();
      for (final target in hit) {
        vertical(target);
      }
    }
    for (final edge in [selected.top, selected.center.dy, selected.bottom]) {
      final hit = yTargets
          .where((target) => (target - edge).abs() <= threshold)
          .toList();
      for (final target in hit) {
        horizontal(target);
      }
    }

    // Равные промежутки: выбранный элемент стоит между двумя соседями на
    // одной линии, и отступы слева/справа совпадают.
    final leftNeighbours = others
        .where(
          (rect) =>
              rect.right <= selected.left + threshold &&
              rect.top < selected.bottom &&
              selected.top < rect.bottom,
        )
        .toList();
    final rightNeighbours = others
        .where(
          (rect) =>
              rect.left >= selected.right - threshold &&
              rect.top < selected.bottom &&
              selected.top < rect.bottom,
        )
        .toList();
    if (leftNeighbours.isNotEmpty && rightNeighbours.isNotEmpty) {
      final left = leftNeighbours.map((rect) => rect.right).reduce(math.max);
      final right = rightNeighbours.map((rect) => rect.left).reduce(math.min);
      final gapLeft = selected.left - left;
      final gapRight = right - selected.right;
      if (gapLeft >= 0 &&
          gapRight >= 0 &&
          (gapLeft - gapRight).abs() <= threshold) {
        final y = selected.center.dy;
        canvas.drawLine(Offset(left, y), Offset(right, y), paint);
        canvas.drawLine(Offset(left, y - 5), Offset(left, y + 5), paint);
        canvas.drawLine(Offset(right, y - 5), Offset(right, y + 5), paint);
      }
    }

    final topNeighbours = others
        .where(
          (rect) =>
              rect.bottom <= selected.top + threshold &&
              rect.left < selected.right &&
              selected.left < rect.right,
        )
        .toList();
    final bottomNeighbours = others
        .where(
          (rect) =>
              rect.top >= selected.bottom - threshold &&
              rect.left < selected.right &&
              selected.left < rect.right,
        )
        .toList();
    if (topNeighbours.isNotEmpty && bottomNeighbours.isNotEmpty) {
      final top = topNeighbours.map((rect) => rect.bottom).reduce(math.max);
      final bottom = bottomNeighbours.map((rect) => rect.top).reduce(math.min);
      final gapTop = selected.top - top;
      final gapBottom = bottom - selected.bottom;
      if (gapTop >= 0 &&
          gapBottom >= 0 &&
          (gapTop - gapBottom).abs() <= threshold) {
        final x = selected.center.dx;
        canvas.drawLine(Offset(x, top), Offset(x, bottom), paint);
        canvas.drawLine(Offset(x - 5, top), Offset(x + 5, top), paint);
        canvas.drawLine(Offset(x - 5, bottom), Offset(x + 5, bottom), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_LayoutGuidesPainter old) =>
      old.selected != selected ||
      old.contentWidth != contentWidth ||
      old.color != color ||
      old.others.length != others.length ||
      !_sameRects(old.others, others);

  bool _sameRects(List<Rect> a, List<Rect> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Текст исполнителя в том же виде, что покажет плеер: измерение и
/// рендер не расходятся на пустом/множественном артисте.
String artistTextForMeasure(
  BuildContext context,
  MediaItem item, {
  bool lyrics = false,
}) => lyrics ? item.artist ?? '' : displayMediaArtist(context, item);

/// Высоты текстовых элементов на конкретной ширине контента. Один и тот
/// же расчёт используют живой холст и редактор, поэтому редактор больше
/// не измеряет текст на ширине уменьшенной рамки телефона.
Map<MobilePlayerElementId, double> measurePlayerLayoutTextHeights({
  required BuildContext context,
  required MobilePlayerLayout layout,
  required MediaItem item,
  required double contentWidth,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  final result = <MobilePlayerElementId, double>{};
  final lyrics = layout[MobilePlayerElementId.lyricsPanel].visible;
  final titlePlacement = layout[MobilePlayerElementId.title];
  final titleStyle = playerTitleStyle(titlePlacement.variant, lyrics: lyrics);
  final largeTitle =
      titlePlacement.variant == PlayerElementVariants.titleLargeCenter;
  final titleHeight = measurePlayerTextHeight(
    text: item.title,
    // The stock title scroller measures its single line before applying the
    // ambient text style. Use the same height when materializing its slot.
    style: largeTitle && titlePlacement.autoHeight
        ? titleStyle
        : resolvePlayerLayoutTextStyle(context, titleStyle),
    maxWidth: largeTitle ? double.infinity : titlePlacement.w * contentWidth,
    textScaler: scaler,
    maxLines: titlePlacement.variant == PlayerElementVariants.titleTwoLines
        ? 2
        : 1,
  );
  result[MobilePlayerElementId.title] = largeTitle
      ? math.max(playerTitleMinimumHeight, titleHeight)
      : titleHeight;
  final artistPlacement = layout[MobilePlayerElementId.artist];
  result[MobilePlayerElementId.artist] = measurePlayerTextHeight(
    text: artistTextForMeasure(context, item, lyrics: lyrics),
    style: resolvePlayerLayoutTextStyle(
      context,
      playerArtistStyle(artistPlacement.variant, lyrics: lyrics),
    ),
    maxWidth: artistPlacement.w * contentWidth,
    textScaler: scaler,
    maxLines: 1,
  );
  final timeStyle = resolvePlayerLayoutTextStyle(context, playerTimeLabelStyle);
  final elapsed = layout[MobilePlayerElementId.elapsed];
  result[MobilePlayerElementId.elapsed] = measurePlayerTextHeight(
    text: '00:49',
    style: timeStyle,
    maxWidth: elapsed.w * contentWidth,
    textScaler: scaler,
    maxLines: 1,
  );
  final remaining = layout[MobilePlayerElementId.remaining];
  result[MobilePlayerElementId.remaining] = measurePlayerTextHeight(
    text: '-01:26',
    style: timeStyle,
    maxWidth: remaining.w * contentWidth,
    textScaler: scaler,
    maxLines: 1,
  );
  return result;
}

/// Пары элементов, чьи фактические рамки пересекаются на заданной ширине.
/// Оставлено для визуальных проверок и будущих тестов геометрии.
Set<MobilePlayerElementId> playerLayoutFrameCollisions({
  required BuildContext context,
  required MobilePlayerLayout layout,
  required MediaItem item,
  required double contentWidth,
  MobilePlayerElementId? focus,
}) {
  final heights = measurePlayerLayoutTextHeights(
    context: context,
    layout: layout,
    item: item,
    contentWidth: contentWidth,
  );
  final geometry = MobilePlayerLayoutSolver.solve(
    layout: layout,
    contentWidth: contentWidth,
    textHeights: heights,
    resolveCollisions: false,
    includeHidden: false,
    normalizeTop: false,
  );
  final result = <MobilePlayerElementId>{};
  final ids = geometry.frames.keys
      .where((id) => specFor(id).kind != MobilePlayerElementKind.marker)
      .toList();
  for (var i = 0; i < ids.length; i++) {
    final a = ids[i];
    if (focus != null && a != focus) continue;
    final ra = geometry.rectOf(a);
    if (ra == null) continue;
    for (var j = 0; j < ids.length; j++) {
      if (i == j) continue;
      final b = ids[j];
      final rb = geometry.rectOf(b);
      if (rb == null) continue;
      if (ra.overlaps(rb)) {
        result
          ..add(a)
          ..add(b);
      }
    }
  }
  return result;
}
