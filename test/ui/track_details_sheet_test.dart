// Шторка деталей трека: строка Output и фон colors.background.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/lyrics/lyrics_timing.dart';
import 'package:player/core/providers.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/widgets/track_details_sheet.dart';

const _track = Track(
  id: 't1',
  sourceId: 'test',
  title: 'Song',
  artist: 'Artist',
);

Widget _host(LyricsTimingState timing) {
  return ProviderScope(
    overrides: [
      lyricsTimingProvider.overrideWith(
        (ref) => LyricsTimingNotifier.seeded(timing),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () => showTrackDetailsSheet(ctx, _track),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester, LyricsTimingState timing) async {
  await tester.pumpWidget(_host(timing));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('wireless: Output показывает тип и +200 мс', (tester) async {
    await _open(
      tester,
      const LyricsTimingState(output: AudioOutputKind.wireless),
    );

    expect(find.text('Output'), findsOneWidget);
    expect(find.text('Wireless · +200 ms'), findsOneWidget);
  });

  testWidgets('wired: Output без задержки', (tester) async {
    await _open(tester, const LyricsTimingState(output: AudioOutputKind.wired));

    expect(find.text('Wired'), findsOneWidget);
    expect(find.textContaining('ms'), findsNothing);
  });

  testWidgets('фон всей шторки — colors.background', (tester) async {
    await _open(tester, const LyricsTimingState(output: AudioOutputKind.wired));

    // containerOf ищет scope среди ПРЕДКОВ, поэтому нужен контекст потомка.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    final expected = container.read(animatedPaletteProvider).background;

    final sheet = tester.widgetList<Container>(find.byType(Container)).firstWhere(
      (widget) =>
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).borderRadius ==
              const BorderRadius.vertical(top: Radius.circular(24)),
    );
    expect((sheet.decoration! as BoxDecoration).color, expected);
  });
}
