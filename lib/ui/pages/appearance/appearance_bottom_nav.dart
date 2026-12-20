// lib/ui/pages/appearance/appearance_bottom_nav.dart
//
// Нижняя навигация страницы «Внешний вид»: плавающая пилюля 64 px
// с отступами 16 и тенью. Скрытие/показ анимирует сама страница,
// поэтому здесь только внешний вид и выбор пункта.

import 'package:flutter/material.dart';

import '../../../core/providers.dart';
import '../../effects/glass_pressable.dart';

class AppearanceNavItem {
  const AppearanceNavItem({required this.label, required this.icon});

  final String label;
  final IconData icon;
}

class AppearanceBottomNav extends StatelessWidget {
  const AppearanceBottomNav({
    super.key,
    required this.colors,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
  });

  final AppColors colors;
  final List<AppearanceNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    // Пилюля живёт в NowPlayingOverlay (вне Scaffold), поэтому Material нужен
    // явно: без него Text наследует служебный стиль с жёлтым подчёркиванием.
    return Material(
      type: MaterialType.transparency,
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          color: colors.elevated,
          borderRadius: BorderRadius.circular(32),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _AppearanceNavItem(
                  colors: colors,
                  item: items[i],
                  selected: i == selectedIndex,
                  onTap: () => onSelect(i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AppearanceNavItem extends StatelessWidget {
  const _AppearanceNavItem({
    required this.colors,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final AppColors colors;
  final AppearanceNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? colors.textPrimary : colors.textTertiary;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GlassPressable(
        // Вся зона таба нажимается, но не закрашивается: белый ink
        // остаётся только на плашке иконки.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: 48,
                height: 28,
                decoration: BoxDecoration(
                  color: selected ? colors.elevatedHi : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onTap,
                    splashColor: colors.textPrimary.withValues(alpha: 0.14),
                    highlightColor: Colors.transparent,
                    child: Icon(item.icon, size: 20, color: foreground),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
