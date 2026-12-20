import 'package:flutter/material.dart';

import '../../core/providers.dart';
import '../desktop/desktop_layout.dart';
import 'back_button.dart';

/// AppBar lets its title lay out at an unbounded height, then clips it to
/// the toolbar. Give the button its full tap target and fit the title in
/// the remaining space. Short screens use one row to leave room to scroll.
AppBar settingsAppBar(
  BuildContext context, {
  required AppColors colors,
  required String title,
  VoidCallback? onBack,
  List<Widget>? actions,
}) {
  final compact =
      MediaQuery.sizeOf(context).height -
          MediaQuery.paddingOf(context).vertical <
      480;
  final height = compact ? 76.0 : 132.0;
  final canPop = Navigator.of(context).canPop();
  final back = CircleBackButton(
    colors: colors,
    size: 60,
    iconSize: 28,
    onTap: onBack,
  );
  final label = FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      title,
      maxLines: 1,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 32,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
    ),
  );
  return AppBar(
    backgroundColor: colors.background,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    toolbarHeight: height,
    automaticallyImplyLeading: false,
    actions: actions,
    titleSpacing: 0,
    title: desktopCentered(
      SizedBox(
        width: double.infinity,
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: compact
              ? Row(
                  children: [
                    if (canPop) ...[back, const SizedBox(width: 16)],
                    Expanded(child: label),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (canPop) ...[back, const SizedBox(height: 8)],
                    Flexible(child: label),
                  ],
                ),
        ),
      ),
    ),
  );
}
