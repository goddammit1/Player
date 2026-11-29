// lib/ui/pages/appearance_page.dart
//
// Страница-раздел «Appearance»: настройки внешнего вида (тема — одна из
// AppThemeMode, интенсивность цветов Dynamic-тем, режим поиска Grid/List,
// тактильная отдача). Открывается через Navigator.push из страницы настроек;
// внизу закреплён NowPlayingOverlay (скрыт на десктопе — там свою панель
// рисует DesktopPlayerBar).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/lyrics/lyrics_providers.dart';
import '../../core/providers.dart';
import '../desktop/desktop_layout.dart';
import '../widgets/now_playing_overlay.dart';

class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final themeMode = ref.watch(appThemeModeProvider);

    return _AppearingPageAnimator(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(
              backgroundColor: colors.background,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 132, // ← было 134
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              title: Padding(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  64,
                  16,
                  8,
                ), // ← было 16,16,16,8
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
                      'Appearance',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 48), // ← добавить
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
                          _AppearanceSection(colors: colors),
                          const SizedBox(height: 8),
                          // Ползунок действует только на темы, выводящие
                          // цвета из обложки, — на Fixed его не показываем.
                          if (themeMode.paletteAlgorithm != null) ...[
                            _ColorIntensitySection(colors: colors),
                            const SizedBox(height: 8),
                          ],
                          _SearchViewSection(colors: colors),
                          const SizedBox(height: 8),
                          _LyricsSection(colors: colors),
                          const SizedBox(height: 8),
                          // Мини-плеер только на мобильных — стиль анимации
                          // оверлея десктопу без надобности. Вибрации тоже.
                          if (!isDesktop) ...[
                            _AnimationSection(colors: colors),
                            const SizedBox(height: 8),
                            _PlayerEffectsSection(colors: colors),
                            const SizedBox(height: 8),
                            _HapticsSection(colors: colors),
                            const SizedBox(height: 8),
                          ],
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
//  APPEARANCE CONTENT (тема: Fixed / Classic / Perceptual / Blur)
// =====================================================================

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection({required this.colors});
  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appThemeModeProvider);

    return _Section(
      title: 'Appearance',
      colors: colors,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Theme',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outline, width: 1),
                ),
                child: Column(
                  children: [
                    for (final (i, option) in _themeOptions.indexed) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: colors.outline,
                          indent: 52,
                        ),
                      _ThemeOption(
                        option: option,
                        isSelected: mode == option.mode,
                        onTap: () => ref
                            .read(appThemeModeProvider.notifier)
                            .setMode(option.mode),
                        colors: colors,
                      ),
                    ],
                  ],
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

typedef _ThemeOptionData = ({
  AppThemeMode mode,
  String label,
  String description,
  IconData icon,
});

const List<_ThemeOptionData> _themeOptions = [
  (
    mode: AppThemeMode.fixed,
    label: 'Fixed',
    description: 'Default dark grey palette.',
    icon: Icons.palette_outlined,
  ),
  (
    mode: AppThemeMode.dynamic,
    label: 'Classic',
    description: 'Artwork colors, original algorithm.',
    icon: Icons.auto_awesome_outlined,
  ),
  (
    mode: AppThemeMode.perceptual,
    label: 'Perceptual',
    description: 'Artwork colors with even brightness and contrast.',
    icon: Icons.contrast_rounded,
  ),
  (
    mode: AppThemeMode.blur,
    label: 'Blur',
    description: 'Blurred artwork behind the player.',
    icon: Icons.blur_on_rounded,
  ),
];

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.option,
    required this.isSelected,
    required this.onTap,
    required this.colors,
  });

  final _ThemeOptionData option;
  final bool isSelected;
  final VoidCallback onTap;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    final Color foreground = isSelected
        ? colors.textPrimary
        : colors.textSecondary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Icon(option.icon, size: 20, color: foreground),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      option.description,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                Icons.check_rounded,
                size: 20,
                color: isSelected ? colors.textPrimary : Colors.transparent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
//  ANIMATION SECTION (Fade / Morphing)
// =====================================================================

typedef _AnimationOptionData = ({
  PlayerOverlayAnimation style,
  String label,
  String description,
  IconData icon,
});

const List<_AnimationOptionData> _animationOptions = [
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

class _AnimationSection extends ConsumerWidget {
  const _AnimationSection({required this.colors});
  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(playerOverlayAnimationProvider);
    final selected = _animationOptions.firstWhere((o) => o.style == style);

    return _Section(
      title: 'Animation',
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
                      child: _ViewModeOption(
                        label: _animationOptions[0].label,
                        icon: _animationOptions[0].icon,
                        isSelected: style == _animationOptions[0].style,
                        onTap: () => ref
                            .read(playerOverlayAnimationProvider.notifier)
                            .set(_animationOptions[0].style),
                        colors: colors,
                      ),
                    ),
                    VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: colors.outline,
                      indent: 8,
                      endIndent: 8,
                    ),
                    Expanded(
                      child: _ViewModeOption(
                        label: _animationOptions[1].label,
                        icon: _animationOptions[1].icon,
                        isSelected: style == _animationOptions[1].style,
                        onTap: () => ref
                            .read(playerOverlayAnimationProvider.notifier)
                            .set(_animationOptions[1].style),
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

// =====================================================================
//  COLOR INTENSITY SECTION (Classic / Perceptual / Blur)
// =====================================================================

typedef _IntensityOptionData = ({
  String label,
  double value,
  String description,
  IconData icon,
});

/// Пресеты ползунка «Color intensity»: 1.0 — без приглушения,
/// 0.8/0.5 — ступени спокойных цветов (шкала провайдера 0..1).
const List<_IntensityOptionData> _intensityOptions = [
  (
    label: 'Vibrant',
    value: 1.0,
    description: 'Strong artwork colors (100%).',
    icon: Icons.bolt_rounded,
  ),
  (
    label: 'Neutral',
    value: 0.8,
    description: 'Slightly muted artwork colors (80%).',
    icon: Icons.tonality_rounded,
  ),
  (
    label: 'Pastel',
    value: 0.5,
    description: 'Calm, washed-out artwork colors (50%).',
    icon: Icons.opacity_rounded,
  ),
];

class _ColorIntensitySection extends ConsumerWidget {
  const _ColorIntensitySection({required this.colors});
  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final intensity = ref.watch(colorIntensityProvider);
    // Значение из настроек (раньше был непрерывный ползунок) подсвечиваем
    // ближайшим пресетом, чтобы интерфейс всегда показывал состояние.
    final selected = _intensityOptions.reduce(
      (a, b) =>
          (a.value - intensity).abs() <= (b.value - intensity).abs() ? a : b,
    );

    return _Section(
      title: 'Colors',
      colors: colors,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Color intensity',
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
                    for (final (i, option) in _intensityOptions.indexed) ...[
                      if (i > 0)
                        VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: colors.outline,
                          indent: 8,
                          endIndent: 8,
                        ),
                      Expanded(
                        child: _ViewModeOption(
                          label: option.label,
                          icon: option.icon,
                          isSelected: selected.value == option.value,
                          onTap: () => ref
                              .read(colorIntensityProvider.notifier)
                              .setValue(option.value),
                          colors: colors,
                        ),
                      ),
                    ],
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

// =====================================================================
//  SEARCH VIEW SECTION (Grid / List)
// =====================================================================

class _SearchViewSection extends ConsumerWidget {
  const _SearchViewSection({required this.colors});
  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewMode = ref.watch(searchViewModeProvider);

    return _Section(
      title: 'Search',
      colors: colors,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'View mode',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 44,
                decoration: BoxDecoration(
                  color: colors.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outline, width: 1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ViewModeOption(
                        label: 'Grid',
                        icon: Icons.grid_view_rounded,
                        isSelected: viewMode == SearchViewMode.grid,
                        onTap: () => ref
                            .read(searchViewModeProvider.notifier)
                            .setMode(SearchViewMode.grid),
                        colors: colors,
                      ),
                    ),
                    VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: colors.outline,
                      indent: 8,
                      endIndent: 8,
                    ),
                    Expanded(
                      child: _ViewModeOption(
                        label: 'List',
                        icon: Icons.view_list_rounded,
                        isSelected: viewMode == SearchViewMode.list,
                        onTap: () => ref
                            .read(searchViewModeProvider.notifier)
                            .setMode(SearchViewMode.list),
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                viewMode == SearchViewMode.grid
                    ? 'Large artwork tiles with color frames.'
                    : 'Compact list with small artwork.',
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

class _ViewModeOption extends StatelessWidget {
  const _ViewModeOption({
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
    return Material(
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
                  color: isSelected ? colors.textPrimary : colors.textTertiary,
                  fontSize: 14,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
//  PLAYER EFFECTS SECTION (Ambient glow)
// =====================================================================

class _PlayerEffectsSection extends ConsumerWidget {
  const _PlayerEffectsSection({required this.colors});
  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(ambientGlowEnabledProvider);

    return _Section(
      title: 'Player',
      colors: colors,
      children: [
        ListTile(
          leading: Icon(
            Icons.brightness_medium_rounded,
            color: colors.textPrimary,
          ),
          title: Text(
            'Ambient loudness glow',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            enabled
                ? 'Background gradient brightens with the track loudness.'
                : 'Background stays static regardless of loudness.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Switch.adaptive(
            value: enabled,
            onChanged: (v) =>
                ref.read(ambientGlowEnabledProvider.notifier).setEnabled(v),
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
//  LYRICS SECTION
// =====================================================================

class _LyricsSection extends ConsumerWidget {
  const _LyricsSection({required this.colors});
  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gradient = ref.watch(lyricsGradientEnabledProvider);
    final blur = ref.watch(lyricsBlurEnabledProvider);
    final size = ref.watch(lyricsTextSizeProvider);
    final weight = ref.watch(lyricsTextWeightProvider);
    final reaction = ref.watch(lyricsSyncReactionProvider);

    return _Section(
      title: 'Lyrics',
      colors: colors,
      children: [
        ListTile(
          leading: Icon(Icons.gradient_rounded, color: colors.textPrimary),
          title: Text(
            'Gradient karaoke fill',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            gradient
                ? 'The active line fills top to bottom as the track plays.'
                : 'The active line is highlighted without animation.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Switch.adaptive(
            value: gradient,
            onChanged: (v) =>
                ref.read(lyricsGradientEnabledProvider.notifier).setEnabled(v),
            activeThumbColor: colors.accent,
            activeTrackColor: colors.accent.withValues(alpha: 0.3),
            inactiveThumbColor: colors.textSecondary,
            inactiveTrackColor: colors.elevated,
          ),
        ),
        ListTile(
          leading: Icon(Icons.blur_on_rounded, color: colors.textPrimary),
          title: Text(
            'Blur distant lines',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            blur
                ? 'Inactive lines fade into blur away from the current line.'
                : 'All lines stay sharp.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Switch.adaptive(
            value: blur,
            onChanged: (v) =>
                ref.read(lyricsBlurEnabledProvider.notifier).setEnabled(v),
            activeThumbColor: colors.accent,
            activeTrackColor: colors.accent.withValues(alpha: 0.3),
            inactiveThumbColor: colors.textSecondary,
            inactiveTrackColor: colors.elevated,
          ),
        ),
        _LyricsChoiceRow(
          title: 'Text size',
          labels: const ['Small', 'Medium', 'Large'],
          selected: size.index,
          onSelected: (index) => ref
              .read(lyricsTextSizeProvider.notifier)
              .set(LyricsTextSize.values[index]),
          colors: colors,
        ),
        _LyricsChoiceRow(
          title: 'Font weight',
          labels: const ['Lite', 'Default', 'Highlight'],
          selected: weight.index,
          onSelected: (index) => ref
              .read(lyricsTextWeightProvider.notifier)
              .set(LyricsTextWeight.values[index]),
          colors: colors,
        ),
        ListTile(
          leading: Icon(Icons.timer_outlined, color: colors.textPrimary),
          title: Text(
            'Tap compensation',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            '$reaction ms · subtracted from every stamp. '
            'Wireless output delay is also subtracted.',
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          child: Slider(
            value: reaction.toDouble(),
            min: kLyricsSyncReactionMinMs.toDouble(),
            max: kLyricsSyncReactionMaxMs.toDouble(),
            divisions:
                (kLyricsSyncReactionMaxMs - kLyricsSyncReactionMinMs) ~/
                kLyricsSyncReactionStepMs,
            label: '$reaction ms',
            activeColor: colors.accent,
            thumbColor: colors.accent,
            inactiveColor: colors.elevated,
            onChanged: (value) => ref
                .read(lyricsSyncReactionProvider.notifier)
                .setMilliseconds(value.round()),
          ),
        ),
      ],
    );
  }
}

class _LyricsChoiceRow extends StatelessWidget {
  const _LyricsChoiceRow({
    required this.title,
    required this.labels,
    required this.selected,
    required this.onSelected,
    required this.colors,
  });

  final String title;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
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
                for (var i = 0; i < labels.length; i++) ...[
                  if (i > 0)
                    VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: colors.outline,
                      indent: 8,
                      endIndent: 8,
                    ),
                  Expanded(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => onSelected(i),
                        child: Container(
                          alignment: Alignment.center,
                          child: Text(
                            labels[i],
                            style: TextStyle(
                              color: i == selected
                                  ? colors.textPrimary
                                  : colors.textTertiary,
                              fontSize: 14,
                              fontWeight: i == selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
//  HAPTICS SECTION
// =====================================================================

class _HapticsSection extends ConsumerWidget {
  const _HapticsSection({required this.colors});
  final dynamic colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(vibrationEnabledProvider);

    return _Section(
      title: 'Haptics',
      colors: colors,
      children: [
        ListTile(
          leading: Icon(Icons.vibration_rounded, color: colors.textPrimary),
          title: Text(
            'Vibration feedback',
            style: TextStyle(color: colors.textPrimary),
          ),
          subtitle: Text(
            enabled
                ? 'Haptic feedback on playback controls, progress bar and queue interactions.'
                : 'Haptic feedback is disabled.',
            style: TextStyle(color: colors.textSecondary),
          ),
          trailing: Switch.adaptive(
            value: enabled,
            onChanged: (v) =>
                ref.read(vibrationEnabledProvider.notifier).setEnabled(v),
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

// =====================================================================
//  КРУГЛАЯ КНОПКА 60×60
// =====================================================================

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
    return Material(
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
    );
  }
}

// =====================================================================
//  SHARED ANIMATOR (по образцу остальных страниц)
// =====================================================================

class _AppearingPageAnimator extends StatefulWidget {
  const _AppearingPageAnimator({required this.child});
  final Widget child;

  @override
  State<_AppearingPageAnimator> createState() => _AppearingPageAnimatorState();
}

class _AppearingPageAnimatorState extends State<_AppearingPageAnimator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _slide = Tween<double>(
      begin: 10,
      end: 0,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _fade = Tween<double>(
      begin: 0.7,
      end: 1,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _anim.forward();
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) => Transform.translate(
        offset: Offset(0, _slide.value),
        child: Opacity(opacity: _fade.value, child: widget.child),
      ),
    );
  }
}
