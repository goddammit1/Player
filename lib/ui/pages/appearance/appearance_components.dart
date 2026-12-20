// lib/ui/pages/appearance/appearance_components.dart
//
// Общие элементы страницы «Внешний вид» в визуальном языке SoulseekPage.
// Классы намеренно продублированы из soulseek_settings_page.dart, а не
// вынесены оттуда: рабочая страница Soulseek не должна меняться в этом
// редизайне. При следующей правке обеих страниц дубли стоит свести к
// одному общему виджету.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/haptic_helper.dart';
import '../../../core/providers.dart';
import '../../effects/motion.dart';
import '../../widgets/now_playing_overlay.dart';

/// Отступ контента под нижнюю пилюлю: 64 высота + 8 нижний маржин.
const double kAppearanceNavSpace = 72;

/// Нижний padding списка: пилюля + мини-плеер + запас.
EdgeInsets appearanceScrollPadding(
  BuildContext context, {
  bool withNav = true,
}) {
  final playerSpace = NowPlayingOverlay.bottomSpace(context);
  // On short screens the tabs slide out as the list scrolls. Reserving
  // another row for them pushes the last switch past the top of the list.
  final short =
      MediaQuery.sizeOf(context).height -
          MediaQuery.paddingOf(context).vertical <
      480;
  if (withNav && short) return EdgeInsets.only(bottom: playerSpace);
  return EdgeInsets.only(
    bottom: playerSpace + (withNav ? kAppearanceNavSpace : 0) + 24,
  );
}

/// Заголовок секции: sentence case, 16/w600 (как _SectionLabel в Soulseek).
class AppearanceSectionLabel extends StatelessWidget {
  const AppearanceSectionLabel({
    super.key,
    required this.title,
    required this.colors,
    this.trailing,
  });

  final String title;
  final AppColors colors;

  /// Необязательный элемент справа от заголовка (например, счётчик).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      title,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 10),
      child: trailing == null
          ? label
          : Row(
              children: [
                Expanded(child: label),
                trailing!,
              ],
            ),
    );
  }
}

/// Подпись под группой плиток.
class AppearanceCaption extends StatelessWidget {
  const AppearanceCaption({
    super.key,
    required this.text,
    required this.colors,
  });

  final String text;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
      child: Text(
        text,
        style: TextStyle(color: colors.textTertiary, fontSize: 12),
      ),
    );
  }
}

/// Стандартная плитка настроек высотой от 56 px (растёт при крупном тексте).
class AppearanceRow extends StatelessWidget {
  const AppearanceRow({
    super.key,
    required this.colors,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.titleColor,
    this.ink = true,
  });

  final AppColors colors;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;

  /// Рисовать ли ink-отклик на всю плитку. `false` — нажатие по строке
  /// работает, но не закрашивает её: локальный отклик рисует сам `trailing`
  /// (например, свитч). Нужно там, где заливка всей панели выглядит грубо.
  final bool ink;

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: titleColor ?? colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                        height: 1.2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );

    final Widget body;
    if (onTap == null) {
      body = content;
    } else if (ink) {
      // Подсветка нажатия — мягкая и без прямоугольной заливки на всю
      // плитку: остаётся только расходящаяся волна.
      body = InkWell(
        onTap: onTap,
        splashColor: colors.textPrimary.withValues(alpha: 0.10),
        highlightColor: Colors.transparent,
        child: content,
      );
    } else {
      body = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      );
    }

    return body;
  }
}

/// Строка с переключателем.
class AppearanceSwitchRow extends StatelessWidget {
  const AppearanceSwitchRow({
    super.key,
    required this.colors,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final AppColors colors;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppearanceRow(
      colors: colors,
      title: title,
      subtitle: subtitle,
      // Строка переключает значение, но не закрашивается целиком: отклик
      // на нажатие рисует сам свитч (его state layer) — вокруг него.
      ink: false,
      onTap: () => onChanged(!value),
      trailing: Switch.adaptive(
        value: value,
        onChanged: onChanged,
        activeThumbColor: colors.textPrimary,
        activeTrackColor: colors.accent,
        inactiveThumbColor: colors.textSecondary,
        inactiveTrackColor: colors.background,
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed)
              ? colors.textPrimary.withValues(alpha: 0.12)
              : null,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : colors.outline,
        ),
      ),
    );
  }
}

/// Навигационная строка: заголовок, текущее значение, chevron.
class AppearanceNavRow extends StatelessWidget {
  const AppearanceNavRow({
    super.key,
    required this.colors,
    required this.title,
    required this.value,
    required this.onTap,
    this.subtitle,
  });

  final AppColors colors;
  final String title;
  final String? value;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxTrailing = constraints.maxWidth.isFinite
            ? constraints.maxWidth * 0.48
            : 200.0;
        return AppearanceRow(
          colors: colors,
          title: title,
          subtitle: subtitle,
          onTap: onTap,
          trailing: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxTrailing),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value != null) ...[
                  Flexible(
                    child: Text(
                      value!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.textTertiary,
                  size: 22,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Компактный бейдж значения (accent).
class AppearanceBadge extends StatelessWidget {
  const AppearanceBadge({super.key, required this.label, required this.colors});

  final String label;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: colors.accent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Подписи над шаговым слайдером (растянуты по ширине трека).
class AppearanceStepLabels extends StatelessWidget {
  const AppearanceStepLabels({
    super.key,
    required this.colors,
    required this.labels,
    required this.selected,
  });

  final AppColors colors;
  final List<String> labels;
  final int selected;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    final base = DefaultTextStyle.of(context).style;
    final textScaler = MediaQuery.textScalerOf(context);
    final bold = MediaQuery.boldTextOf(context);
    final direction = Directionality.of(context);
    final duration = Motion.duration(context, MotionDurations.quick);

    final measureStyle = base.copyWith(
      fontSize: 13,
      fontWeight: bold ? FontWeight.bold : FontWeight.w600,
    );
    final naturalWidths = <double>[];
    var maxTextHeight = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: measureStyle),
        textDirection: direction,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      naturalWidths.add(painter.width.ceilToDouble() + 1);
      maxTextHeight = math.max(maxTextHeight, painter.height);
      painter.dispose();
    }

    // Высота строки подписей растёт вместе с масштабом текста, иначе при
    // 200 % подпись наезжает на заголовок плитки.
    final rowHeight = math.max(
      22 * textScaler.scale(1).clamp(1.0, 2.0),
      maxTextHeight,
    );

    Widget buildLabel(int i) => AnimatedDefaultTextStyle(
      duration: duration,
      style: base.copyWith(
        color: i == selected ? colors.textPrimary : colors.textTertiary,
        fontSize: i == selected ? 13 : 11,
        fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500,
      ),
      child: Text(labels[i], maxLines: 1, softWrap: false),
    );

    if (labels.length == 1) {
      return SizedBox(
        height: rowHeight,
        child: Align(
          alignment: AlignmentDirectional.bottomStart,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.bottomStart,
            child: buildLabel(0),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final n = labels.length;
        const minGap = 8.0;
        final sumNatural = naturalWidths.fold<double>(0, (a, b) => a + b);

        final List<double> slotWidths;
        final List<double> starts;
        if (sumNatural + minGap * (n - 1) <= maxWidth) {
          slotWidths = List<double>.of(naturalWidths);
          starts = List<double>.filled(n, 0);
          starts[0] = 0;
          starts[n - 1] = maxWidth - slotWidths[n - 1];
          for (var i = 1; i < n - 1; i++) {
            final tickCenter =
                _sliderTrackHeight / 2 +
                (maxWidth - _sliderTrackHeight) * i / (n - 1);
            starts[i] = tickCenter - slotWidths[i] / 2;
          }
          for (var i = 1; i < n - 1; i++) {
            starts[i] = math.max(
              starts[i],
              starts[i - 1] + slotWidths[i - 1] + minGap,
            );
          }
          for (var i = n - 2; i >= 1; i--) {
            starts[i] = math.min(
              starts[i],
              starts[i + 1] - minGap - slotWidths[i],
            );
          }
        } else {
          final available = math.max(0.0, maxWidth - minGap * (n - 1));
          slotWidths = [
            for (final w in naturalWidths)
              sumNatural > 0 ? available * (w / sumNatural) : available / n,
          ];
          starts = List<double>.filled(n, 0);
          for (var i = 1; i < n; i++) {
            starts[i] = starts[i - 1] + slotWidths[i - 1] + minGap;
          }
        }

        return SizedBox(
          height: rowHeight,
          child: Stack(
            children: [
              for (var i = 0; i < n; i++)
                Positioned.directional(
                  textDirection: direction,
                  start: starts[i],
                  bottom: 0,
                  width: slotWidths[i],
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: i == 0
                        ? AlignmentDirectional.bottomStart
                        : i == n - 1
                        ? AlignmentDirectional.bottomEnd
                        : AlignmentDirectional.bottomCenter,
                    child: buildLabel(i),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

const double _sliderTrackHeight = 18;
const double _sliderThumbSize = 14;

/// Шаговый слайдер Soulseek: трек 18, белая ручка, fill accent.
class AppearanceStepSlider extends ConsumerWidget {
  const AppearanceStepSlider({
    super.key,
    required this.colors,
    required this.count,
    required this.index,
    required this.onChanged,
    required this.labelOf,
    required this.semanticLabel,
    this.showTicks = false,
  });

  final AppColors colors;
  final String semanticLabel;
  final int count;
  final int index;
  final ValueChanged<int> onChanged;
  final String Function(int index) labelOf;
  final bool showTicks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const h = _sliderTrackHeight;
    const thumb = _sliderThumbSize;
    final canIncrease = index < count - 1;
    final canDecrease = index > 0;
    return Semantics(
      container: true,
      slider: true,
      label: semanticLabel,
      value: labelOf(index),
      increasedValue: canIncrease ? labelOf(index + 1) : null,
      decreasedValue: canDecrease ? labelOf(index - 1) : null,
      onIncrease: canIncrease ? () => onChanged(index + 1) : null,
      onDecrease: canDecrease ? () => onChanged(index - 1) : null,
      child: _AppearanceKeyStepper(
        colors: colors,
        onStep: (delta) {
          final i = (index + delta).clamp(0, count - 1);
          if (i != index) {
            HapticHelper.microTick(ref: ref);
            onChanged(i);
          }
        },
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            double xOf(int i) =>
                h / 2 + (w - h) * (count < 2 ? 0 : i / (count - 1));
            void select(double dx) {
              final i = ((dx - h / 2) / (w - h) * (count - 1)).round().clamp(
                0,
                count - 1,
              );
              if (i != index) {
                HapticHelper.microTick(ref: ref);
                onChanged(i);
              }
            }

            final duration = Motion.duration(context, MotionDurations.quick);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => select(d.localPosition.dx),
              onHorizontalDragStart: (d) => select(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => select(d.localPosition.dx),
              child: SizedBox(
                height: 48,
                child: Center(
                  child: SizedBox(
                    height: h,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.background,
                              borderRadius: BorderRadius.circular(h / 2),
                            ),
                          ),
                        ),
                        AnimatedPositioned(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: xOf(index) + h / 2,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.accent,
                              borderRadius: BorderRadius.circular(h / 2),
                            ),
                          ),
                        ),
                        if (showTicks)
                          for (var i = 0; i < count; i++)
                            if (i != index)
                              Positioned(
                                left: xOf(i) - 3,
                                top: h / 2 - 3,
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: i < index
                                        ? colors.background
                                        : colors.textTertiary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                        AnimatedPositioned(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          left: xOf(index) - thumb / 2,
                          top: (h - thumb) / 2,
                          child: Container(
                            width: thumb,
                            height: thumb,
                            decoration: BoxDecoration(
                              color: colors.textPrimary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _AppearanceKeyStepper extends StatefulWidget {
  const _AppearanceKeyStepper({
    required this.colors,
    required this.onStep,
    required this.child,
  });

  final AppColors colors;
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  State<_AppearanceKeyStepper> createState() => _AppearanceKeyStepperState();
}

class _AppearanceKeyStepperState extends State<_AppearanceKeyStepper> {
  bool _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      widget.onStep(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      widget.onStep(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _onKey,
      onFocusChange: (f) => setState(() => _focused = f),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _focused ? widget.colors.elevatedHi : Colors.transparent,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

/// Плитка со слайдером и подписями шагов (макет, «слайдер 1»).
class AppearanceStepSliderCard extends StatelessWidget {
  const AppearanceStepSliderCard({
    super.key,
    required this.colors,
    required this.title,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final AppColors colors;
  final String title;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          AppearanceStepLabels(
            colors: colors,
            labels: labels,
            selected: selected,
          ),
          AppearanceStepSlider(
            colors: colors,
            count: labels.length,
            index: selected,
            showTicks: true,
            semanticLabel: title,
            labelOf: (i) => labels[i],
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Плитка со слайдером, бейджем значения и краями диапазона
/// (макет, «слайдер 2»).
class AppearanceRangeSliderCard extends StatelessWidget {
  const AppearanceRangeSliderCard({
    super.key,
    required this.colors,
    required this.title,
    required this.valueLabel,
    required this.minLabel,
    required this.maxLabel,
    required this.count,
    required this.index,
    required this.semanticLabel,
    required this.labelOf,
    required this.onChanged,
  });

  final AppColors colors;
  final String title;
  final String valueLabel;
  final String minLabel;
  final String maxLabel;
  final int count;
  final int index;
  final String semanticLabel;
  final String Function(int index) labelOf;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AppearanceBadge(label: valueLabel, colors: colors),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    minLabel,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(color: colors.textTertiary, fontSize: 11),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    maxLabel,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(color: colors.textTertiary, fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
          AppearanceStepSlider(
            colors: colors,
            count: count,
            index: index.clamp(0, count - 1),
            semanticLabel: semanticLabel,
            labelOf: labelOf,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Крупная outlined-пилюля-акцент из макета (Edit Player, Check for updates).
class AppearanceEditPlayerButton extends StatelessWidget {
  const AppearanceEditPlayerButton({
    super.key,
    required this.colors,
    required this.label,
    required this.onTap,
    this.icon = Icons.edit_outlined,
    this.showChevron = true,
  });

  final AppColors colors;
  final String label;
  final VoidCallback onTap;
  final IconData icon;

  /// Chevron справа: выключен для действий без перехода на другой экран
  /// (например, «Check for updates» на About).
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.accent),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 20, color: colors.textPrimary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (showChevron)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: colors.textPrimary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
