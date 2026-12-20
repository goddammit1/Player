// lib/ui/widgets/back_button.dart
//
// Круглая кнопка «Назад» (chevron_left в тёмно-сером контейнере), как в
// шапке страницы настроек: Material-подложка цвета elevated + CircleBorder,
// поверх InkWell с тем же круглым бордером, внутри квадрат 52x52 (по
// умолчанию; размер можно переопределить) с иконкой.
//
// Вызывает Navigator.maybePop() (или Navigator.pop, если maybePop недоступен).
// Используется на страницах-разделах настроек (Appearance / Backup / About)
// и на самой странице настроек — единый внешний вид без дублирования кода.

import 'package:flutter/material.dart';

import '../../core/providers.dart';
import '../effects/glass_pressable.dart';

class CircleBackButton extends StatelessWidget {
  const CircleBackButton({
    super.key,
    required this.colors,
    this.onTap,
    this.size = 52,
    this.iconSize = 26,
  });

  final AppColors colors;
  final VoidCallback? onTap;

  /// Сторона квадрата кнопки (по умолчанию как в шапке настроек).
  final double size;

  /// Размер иконки chevron_left.
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return GlassPressable(
      child: Material(
        color: colors.elevated,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap ?? () => Navigator.of(context).maybePop(),
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              Icons.chevron_left_rounded,
              color: colors.textPrimary,
              size: iconSize,
            ),
          ),
        ),
      ),
    );
  }
}
