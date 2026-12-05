// lib/ui/pages/animations_page.dart
//
// Страница-раздел «Animations»: все настройки анимаций и эффектов.
// Открывается через Navigator.push из AppearancePage. Сюда же добавляются
// новые эффекты (линза, блик, переходы и т.д.).
//
// Сейчас здесь:
//   - Interaction → Tap animation (Jelly / Strong);
//   - Animation speed → Fast / Normal / Smooth (глобальный множитель);
//   - Player opening → Fade / Morphing (только на мобильных).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../effects/glass_pressable.dart';
import '../effects/page_entrance.dart';
import '../desktop/desktop_layout.dart';
import '../widgets/now_playing_overlay.dart';

class AnimationsPage extends ConsumerWidget {
  const AnimationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);

    return PageEntrance(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(
              backgroundColor: colors.background,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 132,
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              title: Padding(
                padding: const EdgeInsets.fromLTRB(16, 64, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (Navigator.of(context).canPop())
                      _CircleButton(
                        icon: Icons.chevron_left_rounded,
                        onTap: () => Navigator.of(context).maybePop(),
                        colors: colors,
                      ),
                    const SizedBox(height: 16),
                    Text(
                      'Animations',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 48),
                  ],
                ),
              ),
            ),
            body: LayoutBuilder(
              builder: (context, c) => Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isDesktop ? 760 : double.infinity,
                    maxHeight: c.maxHeight,
                  ),
                  child: ListView(
                    padding: EdgeInsets.only(
                      top: 0,
                      bottom:
                          8 +
                          NowPlayingOverlay.miniHeight +
                          MediaQuery.of(context).padding.bottom,
                    ),
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _TapAnimationSection(),
                          const SizedBox(height: 8),
                          const _AnimationSpeedSection(),
                          if (!isDesktop) ...[
                            const SizedBox(height: 8),
                            const _ListEntranceSection(),
                          ],
                          const SizedBox(height: 8),
                          const _PlayerOpeningSection(),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!isDesktop) const NowPlayingOverlay(),
        ],
      ),
    );
  }
}

// =====================================================================
//  TAP ANIMATION
// =====================================================================

class _TapAnimationSection extends ConsumerWidget {
  const _TapAnimationSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final enabled = ref.watch(tapAnimationEnabledProvider);

    return _Section(
      title: 'Interaction',
      colors: colors,
      children: [
        ListTile(
          leading: Icon(Icons.touch_app_rounded, color: colors.textPrimary),
          title: Text(
            'Tap animation',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            enabled
                ? 'Jelly motion, strong strength (14%).'
                : 'Buttons and cards have no press animation.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Switch.adaptive(
            value: enabled,
            onChanged: (v) =>
                ref.read(tapAnimationEnabledProvider.notifier).setEnabled(v),
            activeThumbColor: colors.accent,
            activeTrackColor: colors.accent.withValues(alpha: 0.3),
            inactiveThumbColor: colors.textSecondary,
            inactiveTrackColor: colors.elevated,
          ),
        ),
      ],
    );
  }
}

// =====================================================================
//  ANIMATION SPEED
// =====================================================================

class _AnimationSpeedSection extends ConsumerWidget {
  const _AnimationSpeedSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final speed = ref.watch(animationSpeedProvider);

    return _Section(
      title: 'Animation speed',
      colors: colors,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Container(
            height: 44,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.elevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.outline, width: 1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _ChoiceOption(
                    label: 'Fast',
                    icon: Icons.bolt_rounded,
                    isSelected: speed == AnimationSpeed.fast,
                    onTap: () => ref
                        .read(animationSpeedProvider.notifier)
                        .set(AnimationSpeed.fast),
                    colors: colors,
                  ),
                ),
                _divider(colors),
                Expanded(
                  child: _ChoiceOption(
                    label: 'Normal',
                    icon: Icons.speed,
                    isSelected: speed == AnimationSpeed.normal,
                    onTap: () => ref
                        .read(animationSpeedProvider.notifier)
                        .set(AnimationSpeed.normal),
                    colors: colors,
                  ),
                ),
                _divider(colors),
                Expanded(
                  child: _ChoiceOption(
                    label: 'Smooth',
                    icon: Icons.slow_motion_video,
                    isSelected: speed == AnimationSpeed.smooth,
                    onTap: () => ref
                        .read(animationSpeedProvider.notifier)
                        .set(AnimationSpeed.smooth),
                    colors: colors,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// =====================================================================
//  LIST ENTRANCE (Material Expressive list_enter) — мобильные
// =====================================================================

class _ListEntranceSection extends ConsumerWidget {
  const _ListEntranceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final enabled = ref.watch(scrollEntranceEnabledProvider);
    final speed = ref.watch(scrollEntranceSpeedProvider);
    final strength = ref.watch(scrollSpringStrengthProvider);
    final motion = ref.watch(scrollEntranceMotionProvider);
    final velocityBoost = ref.watch(scrollVelocityBoostProvider);

    return _Section(
      title: 'Lists',
      colors: colors,
      children: [
        ListTile(
          leading: Icon(Icons.view_stream_rounded, color: colors.textPrimary),
          title: Text(
            'List entrance',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            enabled
                ? 'New rows slide in while scrolling.'
                : 'Rows appear without animation.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Switch.adaptive(
            value: enabled,
            onChanged: (v) =>
                ref.read(scrollEntranceEnabledProvider.notifier).setEnabled(v),
            activeThumbColor: colors.accent,
            activeTrackColor: colors.accent.withValues(alpha: 0.3),
            inactiveThumbColor: colors.textSecondary,
            inactiveTrackColor: colors.elevated,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Motion',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 44,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outline, width: 1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Spring',
                        icon: Icons.waves_rounded,
                        isSelected: motion == ScrollEntranceMotion.spring,
                        onTap: () => ref
                            .read(scrollEntranceMotionProvider.notifier)
                            .set(ScrollEntranceMotion.spring),
                        colors: colors,
                      ),
                    ),
                    _divider(colors),
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Grow',
                        icon: Icons.zoom_in_rounded,
                        isSelected: motion == ScrollEntranceMotion.grow,
                        onTap: () => ref
                            .read(scrollEntranceMotionProvider.notifier)
                            .set(ScrollEntranceMotion.grow),
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ListTile(
          leading: Icon(Icons.speed_rounded, color: colors.textPrimary),
          title: Text(
            'Velocity boost',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            velocityBoost
                ? 'Spring gets stronger when you scroll fast.'
                : 'Spring strength stays constant.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Switch.adaptive(
            value: velocityBoost,
            onChanged: (v) =>
                ref.read(scrollVelocityBoostProvider.notifier).setEnabled(v),
            activeThumbColor: colors.accent,
            activeTrackColor: colors.accent.withValues(alpha: 0.3),
            inactiveThumbColor: colors.textSecondary,
            inactiveTrackColor: colors.elevated,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Spring motion · Speed',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 44,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outline, width: 1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Slow',
                        icon: Icons.slow_motion_video,
                        isSelected: speed == ScrollEntranceSpeed.slow,
                        onTap: () => ref
                            .read(scrollEntranceSpeedProvider.notifier)
                            .set(ScrollEntranceSpeed.slow),
                        colors: colors,
                      ),
                    ),
                    _divider(colors),
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Normal',
                        icon: Icons.speed,
                        isSelected: speed == ScrollEntranceSpeed.normal,
                        onTap: () => ref
                            .read(scrollEntranceSpeedProvider.notifier)
                            .set(ScrollEntranceSpeed.normal),
                        colors: colors,
                      ),
                    ),
                    _divider(colors),
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Fast',
                        icon: Icons.bolt_rounded,
                        isSelected: speed == ScrollEntranceSpeed.fast,
                        onTap: () => ref
                            .read(scrollEntranceSpeedProvider.notifier)
                            .set(ScrollEntranceSpeed.fast),
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Spring strength',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 44,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outline, width: 1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Light',
                        icon: Icons.low_priority_rounded,
                        isSelected: strength == ScrollSpringStrength.light,
                        onTap: () => ref
                            .read(scrollSpringStrengthProvider.notifier)
                            .set(ScrollSpringStrength.light),
                        colors: colors,
                      ),
                    ),
                    _divider(colors),
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Medium',
                        icon: Icons.linear_scale_rounded,
                        isSelected: strength == ScrollSpringStrength.medium,
                        onTap: () => ref
                            .read(scrollSpringStrengthProvider.notifier)
                            .set(ScrollSpringStrength.medium),
                        colors: colors,
                      ),
                    ),
                    _divider(colors),
                    Expanded(
                      child: _ChoiceOption(
                        label: 'Strong',
                        icon: Icons.graphic_eq_rounded,
                        isSelected: strength == ScrollSpringStrength.strong,
                        onTap: () => ref
                            .read(scrollSpringStrengthProvider.notifier)
                            .set(ScrollSpringStrength.strong),
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =====================================================================
//  PLAYER OPENING (Fade / Morphing) — мобильные
// =====================================================================

typedef _PlayerOpeningOption = ({
  PlayerOverlayAnimation style,
  String label,
  String description,
  IconData icon,
});

const List<_PlayerOpeningOption> _playerOpeningOptions = [
  (
    style: PlayerOverlayAnimation.fade,
    label: 'Fade',
    description: 'Cross-fade between mini player and full screen.',
    icon: Icons.opacity_outlined,
  ),
  (
    style: PlayerOverlayAnimation.morphing,
    label: 'Morphing',
    description: 'Artwork flies from the mini player to its place.',
    icon: Icons.open_in_full_rounded,
  ),
];

class _PlayerOpeningSection extends ConsumerWidget {
  const _PlayerOpeningSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final style = ref.watch(playerOverlayAnimationProvider);
    final selected = _playerOpeningOptions.firstWhere((o) => o.style == style);

    return _Section(
      title: 'Player',
      colors: colors,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Player opening',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 44,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outline, width: 1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ChoiceOption(
                        label: _playerOpeningOptions[0].label,
                        icon: _playerOpeningOptions[0].icon,
                        isSelected: style == _playerOpeningOptions[0].style,
                        onTap: () => ref
                            .read(playerOverlayAnimationProvider.notifier)
                            .set(_playerOpeningOptions[0].style),
                        colors: colors,
                      ),
                    ),
                    _divider(colors),
                    Expanded(
                      child: _ChoiceOption(
                        label: _playerOpeningOptions[1].label,
                        icon: _playerOpeningOptions[1].icon,
                        isSelected: style == _playerOpeningOptions[1].style,
                        onTap: () => ref
                            .read(playerOverlayAnimationProvider.notifier)
                            .set(_playerOpeningOptions[1].style),
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                selected.description,
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

Widget _divider(dynamic colors) => VerticalDivider(
  width: 1,
  thickness: 1,
  color: colors.outline,
  indent: 8,
  endIndent: 8,
);

// =====================================================================
//  SHARED WIDGETS
// =====================================================================

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.children,
    required this.colors,
  });

  final String title;
  final List<Widget> children;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              color: colors.textTertiary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
        ),
        ...children,
      ],
    );
  }
}

class _ChoiceOption extends StatelessWidget {
  const _ChoiceOption({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
    required this.colors,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return GlassPressable(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            alignment: Alignment.center,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: isSelected ? colors.textPrimary : colors.textTertiary,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: isSelected
                        ? colors.textPrimary
                        : colors.textTertiary,
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    required this.colors,
  });

  final IconData icon;
  final VoidCallback onTap;
  final AppColors colors;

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
            child: Icon(icon, color: colors.textPrimary, size: 28),
          ),
        ),
      ),
    );
  }
}
