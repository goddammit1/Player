// lib/ui/pages/appearance/appearance_animations_tab.dart
//
// Таб «Animations»: настройки, переехавшие со страницы AnimationsPage.
// Визуальный язык — SoulseekPage (шаговые слайдеры и переключатели).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/l10n.dart';
import '../../desktop/desktop_layout.dart';
import '../../widgets/grouped_tiles.dart';
import 'appearance_choice_sheet.dart';
import 'appearance_components.dart';

class AppearanceAnimationsTab extends ConsumerWidget {
  const AppearanceAnimationsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final l10n = context.l10n;

    final tapAnimation = ref.watch(tapAnimationEnabledProvider);
    final animationSpeed = ref.watch(animationSpeedProvider);
    final listEntrance = ref.watch(scrollEntranceEnabledProvider);
    final motion = ref.watch(scrollEntranceMotionProvider);
    final velocityBoost = ref.watch(scrollVelocityBoostProvider);
    final scrollSpeed = ref.watch(scrollEntranceSpeedProvider);
    final strength = ref.watch(scrollSpringStrengthProvider);
    final opening = ref.watch(playerOverlayAnimationProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppearanceSectionLabel(
          title: l10n.appearanceInteractionSection,
          colors: colors,
        ),
        GroupedTiles(
          colors: colors,
          children: [
            AppearanceSwitchRow(
              colors: colors,
              title: l10n.appearanceTapAnimation,
              subtitle: tapAnimation
                  ? l10n.appearanceTapAnimationOn
                  : l10n.appearanceTapAnimationOff,
              value: tapAnimation,
              onChanged: (v) =>
                  ref.read(tapAnimationEnabledProvider.notifier).setEnabled(v),
            ),
          ],
        ),
        AppearanceSectionLabel(
          title: l10n.appearanceAnimationSpeed,
          colors: colors,
        ),
        GroupedTiles(
          colors: colors,
          children: [
            AppearanceStepSliderCard(
              colors: colors,
              title: l10n.appearanceAnimationSpeed,
              labels: [
                l10n.appearanceSpeedFast,
                l10n.appearanceSpeedNormal,
                l10n.appearanceSpeedSmooth,
              ],
              selected: animationSpeed.index,
              onChanged: (i) => ref
                  .read(animationSpeedProvider.notifier)
                  .set(AnimationSpeed.values[i]),
            ),
          ],
        ),
        if (!isDesktop) ...[
          AppearanceSectionLabel(
            title: l10n.appearanceListsSection,
            colors: colors,
          ),
          GroupedTiles(
            colors: colors,
            children: [
              AppearanceSwitchRow(
                colors: colors,
                title: l10n.appearanceListEntrance,
                subtitle: listEntrance
                    ? l10n.appearanceListEntranceOn
                    : l10n.appearanceListEntranceOff,
                value: listEntrance,
                onChanged: (v) => ref
                    .read(scrollEntranceEnabledProvider.notifier)
                    .setEnabled(v),
              ),
              AppearanceStepSliderCard(
                colors: colors,
                title: l10n.appearanceMotion,
                labels: [
                  l10n.appearanceMotionSpring,
                  l10n.appearanceMotionGrow,
                ],
                selected: motion.index,
                onChanged: (i) => ref
                    .read(scrollEntranceMotionProvider.notifier)
                    .set(ScrollEntranceMotion.values[i]),
              ),
              AppearanceSwitchRow(
                colors: colors,
                title: l10n.appearanceVelocityBoost,
                subtitle: velocityBoost
                    ? l10n.appearanceVelocityBoostOn
                    : l10n.appearanceVelocityBoostOff,
                value: velocityBoost,
                onChanged: (v) => ref
                    .read(scrollVelocityBoostProvider.notifier)
                    .setEnabled(v),
              ),
              AppearanceStepSliderCard(
                colors: colors,
                title: l10n.appearanceSpeed,
                labels: [
                  l10n.appearanceSpeedSlow,
                  l10n.appearanceSpeedNormal,
                  l10n.appearanceSpeedFast,
                ],
                selected: scrollSpeed.index,
                onChanged: (i) => ref
                    .read(scrollEntranceSpeedProvider.notifier)
                    .set(ScrollEntranceSpeed.values[i]),
              ),
              AppearanceStepSliderCard(
                colors: colors,
                title: l10n.appearanceSpringStrength,
                labels: [
                  l10n.appearanceStrengthLight,
                  l10n.appearanceStrengthMedium,
                  l10n.appearanceStrengthStrong,
                ],
                selected: strength.index,
                onChanged: (i) => ref
                    .read(scrollSpringStrengthProvider.notifier)
                    .set(ScrollSpringStrength.values[i]),
              ),
            ],
          ),
        ],
        AppearanceSectionLabel(
          title: l10n.appearancePlayer,
          colors: colors,
        ),
        GroupedTiles(
          colors: colors,
          children: [
            AppearanceNavRow(
              colors: colors,
              title: l10n.appearancePlayerOpening,
              value: _openingLabel(l10n, opening),
              onTap: () async {
                final picked =
                    await showAppearanceChoiceSheet<PlayerOverlayAnimation>(
                      context: context,
                      colors: colors,
                      title: l10n.appearancePlayerOpening,
                      selected: opening,
                      options: [
                        (
                          value: PlayerOverlayAnimation.fade,
                          label: l10n.animationFade,
                          description: l10n.animationFadeDescription,
                        ),
                        (
                          value: PlayerOverlayAnimation.morphing,
                          label: l10n.animationMorphing,
                          description: l10n.animationMorphingDescription,
                        ),
                      ],
                    );
                if (picked != null) {
                  await ref
                      .read(playerOverlayAnimationProvider.notifier)
                      .set(picked);
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  String _openingLabel(AppLocalizations l10n, PlayerOverlayAnimation style) {
    return switch (style) {
      PlayerOverlayAnimation.fade => l10n.animationFade,
      PlayerOverlayAnimation.morphing => l10n.animationMorphing,
    };
  }
}
