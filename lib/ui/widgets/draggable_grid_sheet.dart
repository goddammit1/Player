import 'package:flutter/material.dart';

import '../../core/providers/global_theme_provider.dart';

/// Shared by playlist selection and the layout editor. Scroll the title
/// and instructions with the grid so even a short sheet can reach every
/// tile. Keep the action pinned unless the keyboard leaves too little room.
class DraggableGridSheet extends StatelessWidget {
  const DraggableGridSheet({
    super.key,
    required this.colors,
    required this.title,
    required this.sliver,
    this.controller,
    this.search,
    this.hint,
    this.footer,
  });

  final AppColors colors;
  final String title;
  final Widget sliver;
  final DraggableScrollableController? controller;
  final Widget? search;
  final String? hint;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(18) > 24;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: LayoutBuilder(
          builder: (context, bounds) => DraggableScrollableSheet(
            controller: controller,
            initialChildSize: bounds.maxHeight < 420 || largeText ? 0.95 : 0.51,
            minChildSize: 0.25,
            maxChildSize: 0.95,
            expand: false,
            snap: true,
            snapSizes: const [0.51, 0.95],
            builder: (context, scroll) => Container(
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final pinAction = constraints.maxHeight >= 140;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: CustomScrollView(
                          controller: scroll,
                          slivers: [
                            SliverToBoxAdapter(child: _header()),
                            sliver,
                            if (!pinAction && footer != null)
                              SliverToBoxAdapter(child: footer),
                          ],
                        ),
                      ),
                      if (pinAction && footer != null) footer!,
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            margin: const EdgeInsets.only(top: 12, bottom: 16),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: colors.textPrimary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        if (search != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: search,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text(
            title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              hint!,
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
          ),
      ],
    );
  }
}
