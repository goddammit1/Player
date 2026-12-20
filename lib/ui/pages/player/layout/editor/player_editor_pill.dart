// lib/ui/pages/player/layout/editor/player_editor_pill.dart
//
// Плавающая пилюля редактора: undo/redo, «+», «Темы» и кнопка done/back.
// Пилюля перетаскивается обычным drag'ом за любую точку: кнопки забирают
// только тап, а движение после touch slop становится переносом. Позиция
// клампится целиком и сохраняется в настройке `mobile_player_editor_pill_v1`.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/database/app_database.dart';
import '../../../../../core/platform/haptic_helper.dart';
import '../../../../../core/providers/global_theme_provider.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../../../../l10n/l10n.dart';

/// Позиция верхнего левого угла пилюли в координатах сцены.
@immutable
class PlayerEditorPillPosition {
  const PlayerEditorPillPosition({required this.dx, required this.dy});

  final double dx;
  final double dy;

  Map<String, Object?> toJson() => {'dx': dx, 'dy': dy};

  static PlayerEditorPillPosition? decode(Object? raw) {
    if (raw is! Map) return null;
    final dx = raw['dx'];
    final dy = raw['dy'];
    if (dx is! num || dy is! num) return null;
    if (!dx.toDouble().isFinite || !dy.toDouble().isFinite) return null;
    return PlayerEditorPillPosition(dx: dx.toDouble(), dy: dy.toDouble());
  }
}

abstract interface class PlayerEditorPillStore {
  Future<PlayerEditorPillPosition?> load();
  Future<void> save(PlayerEditorPillPosition position);
}

class DatabasePlayerEditorPillStore implements PlayerEditorPillStore {
  const DatabasePlayerEditorPillStore();

  static const String storageKey = 'mobile_player_editor_pill_v1';

  @override
  Future<PlayerEditorPillPosition?> load() async {
    try {
      final raw = await AppDatabase.instance.getSetting(storageKey);
      if (raw == null || raw.trim().isEmpty) return null;
      return PlayerEditorPillPosition.decode(jsonDecode(raw));
    } catch (error) {
      debugPrint('PlayerEditorPill: read failed: $error');
      return null;
    }
  }

  @override
  Future<void> save(PlayerEditorPillPosition position) async {
    await AppDatabase.instance.setSetting(
      storageKey,
      jsonEncode(position.toJson()),
    );
  }
}

final playerEditorPillStoreProvider = Provider<PlayerEditorPillStore>((ref) {
  return const DatabasePlayerEditorPillStore();
});

abstract final class PlayerEditorPillMetrics {
  static const double width = 64;
  static const double button = 48;
  static const double padding = 8;
  static const double gap = 8;
  // Include the one-pixel border on both sides.
  static const double pillHeight = 6 * button + 5 * gap + 2 * (padding + 1);
  static const double actionSize = 64;
  static const double edge = 8;

  /// Невидимая зона зацепа вокруг видимой пилюли: расширяет область,
  /// с которой начинается перенос, не увеличивая сам виджет.
  static const double grabMargin = 12;

  /// Пилюля + зазор + кнопка done/back.
  static const double groupHeight = pillHeight + gap + actionSize;

  // Keep the 48 dp actions reachable in short windows. Move the Back/Done
  // button to the side before resorting to a single horizontal row.
  static Size sizeFor(Size scene) {
    if (scene.height >= groupHeight + 2 * edge) {
      return const Size(width, groupHeight);
    }
    if (scene.height >= pillHeight + 2 * edge) {
      return const Size(width + gap + actionSize, pillHeight);
    }
    final maxW = math.max(width, scene.width - 2 * edge);
    return Size(math.min(groupHeight, maxW), width);
  }
}

/// Клампит верхний левый угол группы целиком в границы сцены.
Offset clampPlayerEditorPill(Offset position, Size scene) {
  const edge = PlayerEditorPillMetrics.edge;
  final size = PlayerEditorPillMetrics.sizeFor(scene);
  final maxDx = math.max(edge, scene.width - edge - size.width);
  final maxDy = math.max(edge, scene.height - edge - size.height);
  return Offset(
    position.dx.clamp(edge, maxDx).toDouble(),
    position.dy.clamp(edge, maxDy).toDouble(),
  );
}

/// Позиция по умолчанию — левый верхний угол, как на макете. Справа сверху
/// пилюля перекрывала бы крестик удаления в правом верхнем углу рамки.
Offset defaultPlayerEditorPillPosition(Size scene) {
  return clampPlayerEditorPill(
    const Offset(PlayerEditorPillMetrics.edge, PlayerEditorPillMetrics.edge),
    scene,
  );
}

class PlayerEditorPill extends ConsumerWidget {
  const PlayerEditorPill({
    super.key,
    required this.colors,
    required this.size,
    required this.canUndo,
    required this.canRedo,
    required this.dirty,
    required this.saving,
    required this.snapToGrid,
    required this.canClear,
    required this.onUndo,
    required this.onRedo,
    required this.onUndoAll,
    required this.onToggleGrid,
    required this.onClearAll,
    required this.onAdd,
    required this.onThemes,
    required this.onDone,
    required this.onBack,
  });

  final AppColors colors;
  final Size size;
  final bool canUndo;
  final bool canRedo;
  final bool dirty;
  final bool saving;
  final bool snapToGrid;
  final bool canClear;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onUndoAll;
  final VoidCallback onToggleGrid;
  final VoidCallback onClearAll;
  final VoidCallback onAdd;
  final VoidCallback onThemes;
  final VoidCallback onDone;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final horizontal = size.height == PlayerEditorPillMetrics.width;
    final content = Flex(
      direction: size.width > PlayerEditorPillMetrics.width
          ? Axis.horizontal
          : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildPill(context, ref, l10n),
        const SizedBox.square(dimension: PlayerEditorPillMetrics.gap),
        _buildAction(context, ref, l10n),
      ],
    );
    return SizedBox.fromSize(
      size: size,
      child: horizontal
          ? FittedBox(fit: BoxFit.scaleDown, child: content)
          : content,
    );
  }

  Widget _buildPill(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    final horizontal = size.height == PlayerEditorPillMetrics.width;
    return Container(
      width: horizontal ? null : PlayerEditorPillMetrics.width,
      height: horizontal ? PlayerEditorPillMetrics.width : null,
      padding: const EdgeInsets.all(PlayerEditorPillMetrics.padding),
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: colors.elevatedHi),
      ),
      child: Flex(
        direction: horizontal ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        children: [
          _PillButton(
            key: const Key('player_editor_pill_undo'),
            icon: Icons.undo_rounded,
            tooltip: l10n.playerLayoutUndo,
            colors: colors,
            enabled: canUndo && !saving,
            semanticsActions: canUndo && !saving
                ? {
                    CustomSemanticsAction(label: l10n.playerEditorCancelAll):
                        onUndoAll,
                  }
                : null,
            onTap: () {
              HapticHelper.light(ref: ref);
              onUndo();
            },
            onLongPress: canUndo && !saving
                ? () {
                    HapticHelper.medium(ref: ref);
                    onUndoAll();
                  }
                : null,
          ),
          const SizedBox.square(dimension: PlayerEditorPillMetrics.gap),
          _PillButton(
            key: const Key('player_editor_pill_redo'),
            icon: Icons.redo_rounded,
            tooltip: l10n.playerLayoutRedo,
            colors: colors,
            enabled: canRedo && !saving,
            onTap: () {
              HapticHelper.light(ref: ref);
              onRedo();
            },
          ),
          const SizedBox.square(dimension: PlayerEditorPillMetrics.gap),
          _PillButton(
            key: const Key('player_editor_pill_grid'),
            icon: snapToGrid ? Icons.grid_on_rounded : Icons.grid_off_rounded,
            tooltip: l10n.playerEditorGridSnap,
            colors: colors,
            enabled: !saving,
            selected: snapToGrid,
            onTap: () {
              HapticHelper.light(ref: ref);
              onToggleGrid();
            },
          ),
          const SizedBox.square(dimension: PlayerEditorPillMetrics.gap),
          _PillButton(
            key: const Key('player_editor_pill_clear'),
            icon: Icons.layers_clear_outlined,
            tooltip: l10n.playerEditorClearAll,
            colors: colors,
            enabled: canClear && !saving,
            onTap: () {
              HapticHelper.medium(ref: ref);
              onClearAll();
            },
          ),
          const SizedBox.square(dimension: PlayerEditorPillMetrics.gap),
          _PillButton(
            key: const Key('player_editor_pill_add'),
            icon: Icons.add,
            tooltip: l10n.playerEditorZones,
            colors: colors,
            enabled: !saving,
            onTap: () {
              HapticHelper.light(ref: ref);
              onAdd();
            },
          ),
          const SizedBox.square(dimension: PlayerEditorPillMetrics.gap),
          _PillButton(
            key: const Key('player_editor_pill_themes'),
            tooltip: l10n.playerEditorThemes,
            colors: colors,
            iconBuilder: (color) => _ThemeQuarterIcon(
              stroke: color,
              fill: colors.elevatedHi,
            ),
            enabled: !saving,
            onTap: () {
              HapticHelper.light(ref: ref);
              onThemes();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAction(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) {
    final done = dirty;
    final label = done ? l10n.done : l10n.playerEditorBack;
    return Semantics(
      button: true,
      enabled: !saving,
      label: label,
      child: GestureDetector(
        key: ValueKey(done ? 'player_editor_done' : 'player_editor_back'),
        onTap: saving
            ? null
            : () {
                HapticHelper.light(ref: ref);
                done ? onDone() : onBack();
              },
        child: Container(
          width: PlayerEditorPillMetrics.actionSize,
          height: PlayerEditorPillMetrics.actionSize,
          decoration: BoxDecoration(
            color: done ? colors.elevatedHi : colors.elevated,
            shape: done ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: done ? BorderRadius.circular(15) : null,
          ),
          child: saving
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.textPrimary,
                  ),
                )
              : Icon(
                  done ? Icons.check_rounded : Icons.arrow_back_rounded,
                  color: colors.textPrimary,
                ),
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    super.key,
    this.icon,
    this.iconBuilder,
    required this.tooltip,
    required this.colors,
    required this.enabled,
    this.selected = false,
    required this.onTap,
    this.onLongPress,
    this.semanticsActions,
  }) : assert(icon != null || iconBuilder != null);

  final IconData? icon;

  /// Иконка, которой нужна собственная отрисовка (например, круг с
  /// заполненной четвертью для «Тем»). Получает актуальный цвет.
  final Widget Function(Color color)? iconBuilder;
  final String tooltip;
  final AppColors colors;
  final bool enabled;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Map<CustomSemanticsAction, VoidCallback>? semanticsActions;

  @override
  Widget build(BuildContext context) {
    // Tooltip убран: на мобильном он открывается long-press и конфликтует с
    // long-press «отменить весь черновик». Подпись остаётся в семантике.
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: selected ? true : null,
      label: tooltip,
      customSemanticsActions: semanticsActions,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        onLongPress: enabled ? onLongPress : null,
        child: Container(
          width: PlayerEditorPillMetrics.button,
          height: PlayerEditorPillMetrics.button,
          decoration: selected
              ? BoxDecoration(
                  color: colors.elevatedHi,
                  shape: BoxShape.circle,
                )
              : null,
          child: iconBuilder != null
              ? iconBuilder!(
                  enabled ? colors.textPrimary : colors.textSecondary,
                )
              : Icon(
                  icon,
                  size: 24,
                  color: enabled ? colors.textPrimary : colors.textSecondary,
                ),
        ),
      ),
    );
  }
}

/// Круг с заполненной нижней правой четвертью — иконка «Тем» из макета.
class _ThemeQuarterIcon extends StatelessWidget {
  const _ThemeQuarterIcon({required this.stroke, required this.fill});

  static const double _size = 32;

  final Color stroke;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    // Center ослабляет tight-констрейнты слота 48×48: без него CustomPaint
    // растянулся бы до всей кнопки, а не остался 32 dp.
    return Center(
      child: SizedBox(
        width: _size,
        height: _size,
        child: CustomPaint(
          painter: _ThemeQuarterPainter(stroke: stroke, fill: fill),
        ),
      ),
    );
  }
}

class _ThemeQuarterPainter extends CustomPainter {
  const _ThemeQuarterPainter({required this.stroke, required this.fill});

  static const double _strokeWidth = 1.5;

  final Color stroke;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - _strokeWidth / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final quarter = Path()
      ..moveTo(center.dx, center.dy)
      ..lineTo(center.dx + radius, center.dy)
      ..arcTo(rect, 0, math.pi / 2, false)
      ..close();
    canvas
      ..drawPath(quarter, Paint()..color = fill)
      ..drawCircle(
        center,
        radius,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = _strokeWidth
          ..isAntiAlias = true,
      );
  }

  @override
  bool shouldRepaint(_ThemeQuarterPainter oldDelegate) =>
      oldDelegate.stroke != stroke || oldDelegate.fill != fill;
}
