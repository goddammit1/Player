// lib/ui/effects/glass_list_tile.dart
//
// ListTile с глобальной анимацией нажатий GlassPressable.
// Используется там, где в UI уже standalone ListTile (About, Backup).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'glass_pressable.dart';

/// Обёртка над [ListTile], добавляющая Jelly-сжатие при нажатии.
/// Если [onTap] == null, плитка считается неактивной и не анимируется.
class GlassListTile extends ConsumerWidget {
  const GlassListTile({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.selected = false,
    this.minVerticalPadding,
    this.contentPadding,
  });

  final Widget? leading;
  final Widget? title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool selected;
  final double? minVerticalPadding;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GlassPressable(
      enabled: enabled && onTap != null,
      child: ListTile(
        leading: leading,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        onTap: onTap,
        onLongPress: onLongPress,
        enabled: enabled,
        selected: selected,
        minVerticalPadding: minVerticalPadding,
        contentPadding: contentPadding,
      ),
    );
  }
}
