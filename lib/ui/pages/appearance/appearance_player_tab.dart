// lib/ui/pages/appearance/appearance_player_tab.dart
//
// Таб «Player»: вход в редактор раскладки плеера и свечение громкости.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/providers/mobile_player_layout_provider.dart';
import '../../../l10n/l10n.dart';
import '../../widgets/grouped_tiles.dart';
import '../player/layout/mobile_player_editor_page.dart';
import 'appearance_components.dart';

class AppearancePlayerTab extends ConsumerWidget {
  const AppearancePlayerTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final l10n = context.l10n;
    final glow = ref.watch(ambientGlowEnabledProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppearanceEditPlayerButton(
            colors: colors,
            label: l10n.appearanceEditPlayer,
            onTap: () {
              final state = ref.read(mobilePlayerLayoutProvider);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MobilePlayerEditorPage(
                    initialLayout: state.layout,
                    initialConfigId: state.activeConfig.id,
                  ),
                ),
              );
            },
          ),
        ),
        AppearanceSectionLabel(
          title: l10n.appearancePlayer,
          colors: colors,
        ),
        GroupedTiles(
          colors: colors,
          children: [
            AppearanceSwitchRow(
              colors: colors,
              title: l10n.ambientGlow,
              subtitle: glow ? l10n.ambientGlowOn : l10n.ambientGlowOff,
              value: glow,
              onChanged: (v) =>
                  ref.read(ambientGlowEnabledProvider.notifier).setEnabled(v),
            ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
