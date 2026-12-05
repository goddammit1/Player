// lib/ui/pages/appearance/appearance_other_tab.dart
//
// Таб «Other»: тема, язык, режим поиска, цвета, тексты песен, вибрация.
// Возвращает Column — обёртку со скроллом и нижним отступом делает страница.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/lyrics/lyrics_providers.dart';
import '../../../core/providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/l10n.dart';
import '../../desktop/desktop_layout.dart';
import '../../widgets/grouped_tiles.dart';
import '../../widgets/snack.dart';
import 'appearance_choice_sheet.dart';
import 'appearance_components.dart';

typedef _ThemeOptionData = ({
  AppThemeMode mode,
  String label,
  String description,
});

List<_ThemeOptionData> _themeOptions(AppLocalizations l10n) => [
  (
    mode: AppThemeMode.fixed,
    label: l10n.themeFixed,
    description: l10n.themeFixedDescription,
  ),
  (
    mode: AppThemeMode.dynamic,
    label: l10n.themeClassic,
    description: l10n.themeClassicDescription,
  ),
  (
    mode: AppThemeMode.perceptual,
    label: l10n.themePerceptual,
    description: l10n.themePerceptualDescription,
  ),
  (
    mode: AppThemeMode.blur,
    label: l10n.themeBlur,
    description: l10n.themeBlurDescription,
  ),
];

typedef _IntensityOptionData = ({
  String label,
  double value,
  String description,
});

List<_IntensityOptionData> _intensityOptions(AppLocalizations l10n) => [
  (
    label: l10n.intensityVibrant,
    value: 1.0,
    description: l10n.intensityVibrantDescription,
  ),
  (
    label: l10n.intensityNeutral,
    value: 0.8,
    description: l10n.intensityNeutralDescription,
  ),
  (
    label: l10n.intensityPastel,
    value: 0.5,
    description: l10n.intensityPastelDescription,
  ),
];

class AppearanceOtherTab extends ConsumerWidget {
  const AppearanceOtherTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final l10n = context.l10n;

    final mode = ref.watch(appThemeModeProvider);
    final language = ref.watch(appLanguageProvider);
    final viewMode = ref.watch(searchViewModeProvider);
    final intensity = ref.watch(colorIntensityProvider);
    final gradient = ref.watch(lyricsGradientEnabledProvider);
    final blur = ref.watch(lyricsBlurEnabledProvider);
    final size = ref.watch(lyricsTextSizeProvider);
    final weight = ref.watch(lyricsTextWeightProvider);
    final reaction = ref.watch(lyricsSyncReactionProvider);
    final haptics = ref.watch(vibrationEnabledProvider);

    final themes = _themeOptions(l10n);
    final currentTheme = themes.firstWhere((o) => o.mode == mode);

    final intensities = _intensityOptions(l10n);
    final selectedIntensity = intensities.reduce(
      (a, b) =>
          (a.value - intensity).abs() <= (b.value - intensity).abs() ? a : b,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppearanceSectionLabel(
          title: l10n.appearanceGeneralSection,
          colors: colors,
        ),
        GroupedTiles(
          colors: colors,
          children: [
            AppearanceNavRow(
              colors: colors,
              title: l10n.appearanceTheme,
              value: currentTheme.label,
              onTap: () async {
                final picked = await showAppearanceChoiceSheet<AppThemeMode>(
                  context: context,
                  colors: colors,
                  title: l10n.appearanceTheme,
                  selected: mode,
                  options: [
                    for (final option in themes)
                      (
                        value: option.mode,
                        label: option.label,
                        description: option.description,
                      ),
                  ],
                );
                if (picked != null) {
                  await ref.read(appThemeModeProvider.notifier).setMode(picked);
                }
              },
            ),
            AppearanceNavRow(
              colors: colors,
              title: l10n.languageSection,
              value: _languageLabel(l10n, language),
              onTap: () async {
                final picked = await showAppearanceChoiceSheet<AppLanguage>(
                  context: context,
                  colors: colors,
                  title: l10n.languageSection,
                  selected: language,
                  options: [
                    for (final value in AppLanguage.values)
                      (
                        value: value,
                        label: _languageLabel(l10n, value),
                        description: null,
                      ),
                  ],
                );
                if (picked == null || picked == language) return;
                try {
                  await ref.read(appLanguageProvider.notifier).set(picked);
                } catch (_) {
                  if (context.mounted) {
                    showSnack(context, l10n.languageSaveFailed);
                  }
                }
              },
            ),
            AppearanceNavRow(
              colors: colors,
              title: l10n.appearanceViewMode,
              value: viewMode == SearchViewMode.grid
                  ? l10n.viewGrid
                  : l10n.viewList,
              onTap: () async {
                final picked = await showAppearanceChoiceSheet<SearchViewMode>(
                  context: context,
                  colors: colors,
                  title: l10n.appearanceViewMode,
                  selected: viewMode,
                  options: [
                    (
                      value: SearchViewMode.grid,
                      label: l10n.viewGrid,
                      description: l10n.viewGridDescription,
                    ),
                    (
                      value: SearchViewMode.list,
                      label: l10n.viewList,
                      description: l10n.viewListDescription,
                    ),
                  ],
                );
                if (picked != null) {
                  await ref
                      .read(searchViewModeProvider.notifier)
                      .setMode(picked);
                }
              },
            ),
          ],
        ),
        if (mode.paletteAlgorithm != null) ...[
          AppearanceSectionLabel(
            title: l10n.appearanceColors,
            colors: colors,
          ),
          GroupedTiles(
            colors: colors,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.appearanceColorIntensity,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    AppearanceStepLabels(
                      colors: colors,
                      labels: [for (final option in intensities) option.label],
                      selected: intensities.indexOf(selectedIntensity),
                    ),
                    AppearanceStepSlider(
                      colors: colors,
                      count: intensities.length,
                      index: intensities.indexOf(selectedIntensity),
                      showTicks: true,
                      semanticLabel: l10n.appearanceColorIntensity,
                      labelOf: (i) => intensities[i].label,
                      onChanged: (i) => ref
                          .read(colorIntensityProvider.notifier)
                          .setValue(intensities[i].value),
                    ),
                  ],
                ),
              ),
            ],
          ),
          AppearanceCaption(
            text: selectedIntensity.description,
            colors: colors,
          ),
        ],
        AppearanceSectionLabel(
          title: l10n.appearanceLyrics,
          colors: colors,
        ),
        GroupedTiles(
          colors: colors,
          children: [
            AppearanceSwitchRow(
              colors: colors,
              title: l10n.lyricsGradient,
              subtitle: gradient
                  ? l10n.lyricsGradientOn
                  : l10n.lyricsGradientOff,
              value: gradient,
              onChanged: (v) => ref
                  .read(lyricsGradientEnabledProvider.notifier)
                  .setEnabled(v),
            ),
            AppearanceSwitchRow(
              colors: colors,
              title: l10n.lyricsBlur,
              subtitle: blur ? l10n.lyricsBlurOn : l10n.lyricsBlurOff,
              value: blur,
              onChanged: (v) =>
                  ref.read(lyricsBlurEnabledProvider.notifier).setEnabled(v),
            ),
            AppearanceStepSliderCard(
              colors: colors,
              title: l10n.lyricsTextSize,
              labels: [
                l10n.lyricsSizeSmall,
                l10n.lyricsSizeMedium,
                l10n.lyricsSizeLarge,
              ],
              selected: size.index,
              onChanged: (i) => ref
                  .read(lyricsTextSizeProvider.notifier)
                  .set(LyricsTextSize.values[i]),
            ),
            AppearanceStepSliderCard(
              colors: colors,
              title: l10n.lyricsFontWeight,
              labels: [
                l10n.lyricsWeightLite,
                l10n.lyricsWeightDefault,
                l10n.lyricsWeightHighlight,
              ],
              selected: weight.index,
              onChanged: (i) => ref
                  .read(lyricsTextWeightProvider.notifier)
                  .set(LyricsTextWeight.values[i]),
            ),
            AppearanceRangeSliderCard(
              colors: colors,
              title: l10n.lyricsTapCompensation,
              valueLabel: '$reaction ${l10n.millisecondsShort}',
              minLabel:
                  '$kLyricsSyncReactionMinMs ${l10n.millisecondsShort}',
              maxLabel:
                  '$kLyricsSyncReactionMaxMs ${l10n.millisecondsShort}',
              count:
                  (kLyricsSyncReactionMaxMs - kLyricsSyncReactionMinMs) ~/
                      kLyricsSyncReactionStepMs +
                  1,
              index:
                  (reaction - kLyricsSyncReactionMinMs) ~/
                  kLyricsSyncReactionStepMs,
              semanticLabel: l10n.lyricsTapCompensation,
              labelOf: (i) =>
                  '${kLyricsSyncReactionMinMs + i * kLyricsSyncReactionStepMs} ${l10n.millisecondsShort}',
              onChanged: (i) => ref
                  .read(lyricsSyncReactionProvider.notifier)
                  .setMilliseconds(
                    kLyricsSyncReactionMinMs + i * kLyricsSyncReactionStepMs,
                  ),
            ),
          ],
        ),
        if (!isDesktop) ...[
          AppearanceSectionLabel(
            title: l10n.appearanceHaptics,
            colors: colors,
          ),
          GroupedTiles(
            colors: colors,
            children: [
              AppearanceSwitchRow(
                colors: colors,
                title: l10n.vibrationFeedback,
                subtitle: haptics ? l10n.vibrationOn : l10n.vibrationOff,
                value: haptics,
                onChanged: (v) =>
                    ref.read(vibrationEnabledProvider.notifier).setEnabled(v),
              ),
            ],
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  String _languageLabel(AppLocalizations l10n, AppLanguage language) {
    return switch (language) {
      AppLanguage.system => l10n.languageSystem,
      AppLanguage.english => l10n.languageEnglish,
      AppLanguage.russian => l10n.languageRussian,
    };
  }
}
