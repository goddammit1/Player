// lib/ui/pages/appearance/appearance_tabs.dart
//
// Data-driven конфигурация табов страницы «Внешний вид». Новый раздел
// добавляется одним элементом списка — навигация и IndexedStack не меняются.

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import 'appearance_animations_tab.dart';
import 'appearance_other_tab.dart';
import 'appearance_player_tab.dart';

class AppearanceTabSpec {
  const AppearanceTabSpec({
    required this.id,
    required this.label,
    required this.icon,
    required this.builder,
  });

  final String id;
  final String Function(AppLocalizations l10n) label;
  final IconData icon;
  final WidgetBuilder builder;
}

String _playerLabel(AppLocalizations l10n) => l10n.appearancePlayer;
String _animationsLabel(AppLocalizations l10n) => l10n.appearanceTabAnimations;
String _otherLabel(AppLocalizations l10n) => l10n.appearanceTabOther;

Widget _playerTab(BuildContext context) => const AppearancePlayerTab();
Widget _animationsTab(BuildContext context) => const AppearanceAnimationsTab();
Widget _otherTab(BuildContext context) => const AppearanceOtherTab();

const List<AppearanceTabSpec> appearanceTabs = [
  AppearanceTabSpec(
    id: 'player',
    label: _playerLabel,
    icon: Icons.album_rounded,
    builder: _playerTab,
  ),
  AppearanceTabSpec(
    id: 'animations',
    label: _animationsLabel,
    icon: Icons.animation_rounded,
    builder: _animationsTab,
  ),
  AppearanceTabSpec(
    id: 'other',
    label: _otherLabel,
    icon: Icons.settings_outlined,
    builder: _otherTab,
  ),
];
