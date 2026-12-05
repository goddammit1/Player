// lib/ui/pages/appearance/appearance_choice_sheet.dart
//
// Шторка выбора для навигационных строк (тема, язык, режим поиска,
// открытие плеера). Строки — те же AppearanceRow, что и в списке.

import 'package:flutter/material.dart';

import '../../../core/providers.dart';
import '../../desktop/desktop_layout.dart';
import '../../widgets/grouped_tiles.dart';
import 'appearance_components.dart';

typedef AppearanceChoice<T> = ({
  T value,
  String label,
  String? description,
});

Future<T?> showAppearanceChoiceSheet<T>({
  required BuildContext context,
  required AppColors colors,
  required String title,
  required List<AppearanceChoice<T>> options,
  required T selected,
}) {
  return showDesktopModalSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.outline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
                    child: Text(
                      title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  GroupedTiles(
                    colors: colors,
                    children: [
                      for (final option in options)
                        AppearanceRow(
                          colors: colors,
                          title: option.label,
                          subtitle: option.description,
                          onTap: () =>
                              Navigator.of(sheetContext).pop(option.value),
                          trailing: Icon(
                            Icons.check_rounded,
                            size: 20,
                            color: option.value == selected
                                ? colors.textPrimary
                                : Colors.transparent,
                          ),
                        ),
                    ],
                  ),
                  SizedBox(
                    height:
                        16 + MediaQuery.paddingOf(sheetContext).bottom,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
