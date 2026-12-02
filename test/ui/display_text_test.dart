import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/l10n/app_localizations.dart';
import 'package:player/ui/l10n/display_text.dart';

Widget _host({String? artist, bool fallback = false, MediaItem? media}) {
  return MaterialApp(
    locale: const Locale('ru'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Builder(
        builder: (context) => Text(
          media == null
              ? displayArtist(context, artist, fallback: fallback)
              : displayMediaArtist(context, media),
          key: const Key('artist'),
        ),
      ),
    ),
  );
}

String _text(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('artist'))).data!;

void main() {
  testWidgets('literal Unknown from user metadata is preserved', (
    tester,
  ) async {
    await tester.pumpWidget(_host(artist: 'Unknown'));
    expect(_text(tester), 'Unknown');
  });

  testWidgets('source fallback Unknown is localized', (tester) async {
    await tester.pumpWidget(_host(artist: 'Unknown', fallback: true));
    expect(_text(tester), 'Неизвестный исполнитель');
  });

  testWidgets('MediaItem fallback flag is honored', (tester) async {
    await tester.pumpWidget(
      _host(
        media: const MediaItem(
          id: 'x',
          title: 'Song',
          artist: 'Unknown',
          extras: {'artistIsFallback': true},
        ),
      ),
    );
    expect(_text(tester), 'Неизвестный исполнитель');
  });

  testWidgets('empty artist is localized even without the flag', (
    tester,
  ) async {
    await tester.pumpWidget(_host(artist: '  '));
    expect(_text(tester), 'Неизвестный исполнитель');
  });
}
