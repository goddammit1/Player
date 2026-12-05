import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../search/source_failure.dart';
import '../../../search/source_failure_l10n.dart';
import '../../../l10n/l10n.dart';
import '../../effects/glass_pressable.dart';

/// Вложенный виджет «поиск через реф-колбэки». UI отделён от состояния:
/// содержит только разметку и делегирует действия колбэкам, которые
/// передаёт [SearchPage].

// ═══════════════════════════════════════════════════════════════════════════
//  PINNED SEARCH BAR DELEGATE
// ═══════════════════════════════════════════════════════════════════════════

class SearchBarDelegate extends SliverPersistentHeaderDelegate {
  final AnimationController barAnim;
  final Animation<double> barExpand;
  final dynamic colors;
  final String query;
  final VoidCallback onPop;
  final VoidCallback onTapSearch;
  final VoidCallback onTapSettings;

  SearchBarDelegate({
    required this.barAnim,
    required this.barExpand,
    required this.colors,
    required this.query,
    required this.onPop,
    required this.onTapSearch,
    required this.onTapSettings,
  });

  @override
  double get minExtent => 88;

  @override
  double get maxExtent => 88;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      color: colors.background,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Row(
        children: [
          _SearchCircleButton(
            icon: Icons.arrow_back_rounded,
            onTap: onPop,
            colors: colors,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SearchPill(colors: colors, query: query, onTap: onTapSearch),
          ),
          const SizedBox(width: 10),
          _SearchCircleButton(
            icon: Icons.settings_rounded,
            onTap: onTapSettings,
            colors: colors,
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant SearchBarDelegate oldDelegate) {
    return colors != oldDelegate.colors || query != oldDelegate.query;
  }
}

class _SearchCircleButton extends StatelessWidget {
  const _SearchCircleButton({
    required this.icon,
    required this.onTap,
    required this.colors,
  });

  final IconData icon;
  final VoidCallback onTap;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return GlassPressable(
      child: Material(
        color: colors.elevated,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 60,
            height: 60,
            child: Icon(icon, color: colors.textPrimary, size: 20),
          ),
        ),
      ),
    );
  }
}

class SearchPill extends StatelessWidget {
  const SearchPill({
    super.key,
    required this.colors,
    required this.query,
    required this.onTap,
  });

  final dynamic colors;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassPressable(
      child: Material(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(32),
        child: InkWell(
          borderRadius: BorderRadius.circular(32),
          onTap: onTap,
          child: SizedBox(
            height: 60,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      query.isEmpty ? context.l10n.searchPlaceholder : query,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: query.isEmpty
                            ? colors.textSecondary
                            : colors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  EMPTY STATE
// ═══════════════════════════════════════════════════════════════════════════

class SearchEmptyState extends StatelessWidget {
  const SearchEmptyState({
    super.key,
    required this.colors,
    this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondaryAction,
  });

  final dynamic colors;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_rounded, color: colors.textTertiary, size: 48),
            const SizedBox(height: 12),
            Text(
              message ?? context.l10n.searchStartTyping,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: onAction,
                child: Text(
                  actionLabel!,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ],
            if (secondaryLabel != null && onSecondaryAction != null)
              TextButton(
                onPressed: onSecondaryAction,
                child: Text(
                  secondaryLabel!,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  ISOLATED SECTION (Soulseek в режиме «Все»)
// ═══════════════════════════════════════════════════════════════════════════

/// Шапка секции медленного источника под основной выдачей.
class SearchSectionHeader extends StatelessWidget {
  const SearchSectionHeader({
    super.key,
    required this.title,
    required this.loading,
    required this.colors,
  });

  final String title;
  final bool loading;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (loading) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Плейсхолдер секции, пока источник ищет. Фиксированная высота — чтобы
/// приход результатов менял только содержимое ниже шапки.
class SearchSectionPlaceholder extends StatelessWidget {
  const SearchSectionPlaceholder({super.key, required this.colors});

  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            context.l10n.searchSearchingPeers,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
//  FILTER CHIPS (no animation)
// ═══════════════════════════════════════════════════════════════════════════

class SearchFilterChips extends StatelessWidget {
  const SearchFilterChips({
    super.key,
    required this.sources,
    required this.currentSourceId,
    required this.onSelected,
    required this.colors,
    this.unavailableIds = const {},
    this.sourceFailures = const {},
    this.onUnavailableTap,
  });

  final List<dynamic> sources;
  final String currentSourceId;
  final ValueChanged<String> onSelected;
  final dynamic colors;

  /// Источники, которые сейчас не могут искать (Soulseek без соединения):
  /// пунктирная обводка, тап — [onUnavailableTap] вместо выбора.
  final Set<String> unavailableIds;

  /// Источники, отвалившиеся в текущем поиске (SRC-03): маленькая
  /// точка-предупреждение и причина в подсказке. Выбор и повторный поиск
  /// работают.
  final Map<String, SourceFailure> sourceFailures;
  final ValueChanged<String>? onUnavailableTap;

  @override
  Widget build(BuildContext context) {
    final entries = sources;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          _buildChip(context, entries[i].id as String),
        ],
      ],
    );
  }

  Widget _buildChip(BuildContext context, String id) {
    final selected = id == currentSourceId;
    final unavailable = unavailableIds.contains(id);
    final failure = sourceFailures[id];
    final warning = failure != null;
    return _SearchFilterIconButton(
      key: ValueKey<String>('search-filter-$id'),
      icon: _iconFor(id),
      selected: selected,
      dashed: unavailable,
      warning: warning,
      warningKey: ValueKey<String>('search-filter-warning-$id'),
      semanticLabel: _labelFor(
        context,
        id,
        failure: failure,
        unavailable: unavailable,
      ),
      tooltip: failure?.tooltip(context.l10n),
      // Выбранный чип снимается тапом и без соединения — иначе к «все
      // источники» не вернуться.
      onTap: unavailable && !selected && onUnavailableTap != null
          ? () => onUnavailableTap!(id)
          : () => onSelected(id),
      colors: colors,
    );
  }

  String _labelFor(
    BuildContext context,
    String id, {
    required SourceFailure? failure,
    required bool unavailable,
  }) {
    String name = id;
    for (final source in sources) {
      if (source.id == id) {
        name = source.displayName as String;
        break;
      }
    }
    if (unavailable) {
      return context.l10n.searchSourceUnavailable(name);
    }
    if (failure != null) {
      return context.l10n.searchSourceFailedSemantics(
        name,
        failure.shortLabel(context.l10n),
      );
    }
    return name;
  }

  static IconData _iconFor(String id) {
    switch (id) {
      case 'muzmo':
        return Icons.music_note_rounded;
      case 'soundcloud':
        return Icons.cloud_rounded;
      default:
        return Icons.library_music_rounded;
    }
  }
}

class _SearchFilterIconButton extends StatelessWidget {
  const _SearchFilterIconButton({
    super.key,
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.colors,
    required this.semanticLabel,
    this.tooltip,
    this.dashed = false,
    this.warning = false,
    this.warningKey,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final dynamic colors;
  final String semanticLabel;
  final String? tooltip;

  /// Пунктирная обводка: источник сейчас недоступен.
  final bool dashed;

  /// Точка в углу: источник отвалился по сети в текущем поиске.
  final bool warning;
  final Key? warningKey;

  @override
  Widget build(BuildContext context) {
    final bgColor = selected ? colors.textPrimary : Colors.transparent;
    final iconColor = selected
        ? colors.background
        : (dashed ? colors.textSecondary : colors.textPrimary);
    final Color borderColor = colors.textPrimary;
    final dotColor = selected
        ? const Color(0xFFC62828)
        : const Color(0xFFFF8A80);

    final button = Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: GlassPressable(
        child: Material(
        color: bgColor,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: CustomPaint(
            painter: dashed ? DashedCirclePainter(color: borderColor) : null,
            child: Container(
              width: 48,
              height: 48,
              decoration: dashed
                  ? null
                  : BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: borderColor, width: 1),
                    ),
              alignment: Alignment.center,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(child: Icon(icon, size: 20, color: iconColor)),
                  if (warning)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        key: warningKey,
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected ? bgColor : colors.background,
                            width: 2,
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
    );

    if (!warning) return button;
    return Tooltip(
      message: tooltip ?? context.l10n.searchSourceFailedTooltip,
      child: button,
    );
  }
}

/// Пунктирная окружность по границе виджета (обводка недоступного фильтра).
@visibleForTesting
class DashedCirclePainter extends CustomPainter {
  const DashedCirclePainter({required this.color});

  final Color color;

  static const _strokeWidth = 1.0;
  static const _dashCount = 16;

  /// Доля окружности под штрихом (остальное — зазор).
  static const _dashFraction = 0.55;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = (math.min(size.width, size.height) - _strokeWidth) / 2;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius,
    );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..strokeCap = StrokeCap.round;
    const step = 2 * math.pi / _dashCount;
    for (var i = 0; i < _dashCount; i++) {
      canvas.drawArc(
        rect,
        -math.pi / 2 + i * step,
        step * _dashFraction,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}
