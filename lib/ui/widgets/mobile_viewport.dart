import 'package:flutter/material.dart';

/// Keep the navigator, its overlays and modal routes in the same coordinate
/// system when Android places the navigation bar along a short edge.
/// Pages still handle top/bottom insets so backgrounds can extend under them.
class MobileViewport extends StatelessWidget {
  const MobileViewport({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final sides = media.padding.copyWith(top: 0, bottom: 0);
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: sides,
        child: MediaQuery(
          data: media
              .removePadding(removeLeft: true, removeRight: true)
              .copyWith(size: sides.deflateSize(media.size)),
          child: child,
        ),
      ),
    );
  }
}
