import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/widgets/track_settings_sheet.dart';

import '../support/fake_lyrics_overrides.dart';

const _track = Track(
  id: 't1',
  sourceId: 'unknown',
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

class _StubPlayer implements PlayerServiceInterface {
  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Stream<bool> get playingStream => const Stream<bool>.empty();

  @override
  Stream<MediaItem?> get mediaItem => const Stream<MediaItem?>.empty();

  @override
  MediaItem? get mediaItemValue => null;

  @override
  Stream<SleepTimerMode> get sleepTimerModeStream =>
      const Stream<SleepTimerMode>.empty();

  @override
  Stream<DateTime?> get sleepTimerEndTimeStream =>
      const Stream<DateTime?>.empty();

  @override
  Stream<double> get boostDbStream => const Stream<double>.empty();

  @override
  double get boostDb => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _host(FakeLyricsOverrides overrides, Locale locale, double textScale) {
  return ProviderScope(
    overrides: <Override>[
      playerServiceProvider.overrideWithValue(_StubPlayer()),
      lyricsOverridesProvider.overrideWithValue(overrides),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const Scaffold(body: SizedBox.expand()),
    ),
  );
}

Future<void> _openSheet(WidgetTester tester) async {
  final ctx = tester.element(find.byType(Scaffold));
  unawaited(showTrackSettingsSheet(ctx, track: _track, currentMediaItem: null));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _buttonFinder(WidgetTester tester, String label) {
  final finder = find.ancestor(
    of: find.text(label),
    matching: find.byType(Material),
  );
  for (var i = 0; i < finder.evaluate().length; i++) {
    if (tester.widget<Material>(finder.at(i)).borderRadius != null) {
      return finder.at(i);
    }
  }
  fail('Material с borderRadius не найден для "$label"');
}

BorderRadiusGeometry _buttonRadius(WidgetTester tester, String label) {
  return tester.widget<Material>(_buttonFinder(tester, label)).borderRadius!;
}

void main() {
  const cases = <(double, Locale, double, String, String)>[
    (360, Locale('ru'), 1, 'Добавить в плейлист', 'Играть следующим'),
    (393, Locale('ru'), 1, 'Добавить в плейлист', 'Играть следующим'),
    (412, Locale('ru'), 1, 'Добавить в плейлист', 'Играть следующим'),
    (430, Locale('en'), 1, 'Add to playlist', 'Play Next'),
    (360, Locale('ru'), 1.5, 'Добавить в плейлист', 'Играть следующим'),
    (393, Locale('ru'), 2, 'Добавить в плейлист', 'Играть следующим'),
  ];

  for (final (width, locale, textScale, addLabel, nextLabel) in cases) {
    testWidgets(
      'Add to playlist и Play Next в одном ряду, внешние углы полные / внутренние 5 '
      '($width dp, ${locale.languageCode}, text x$textScale)',
      (tester) async {
        tester.view.physicalSize = Size(width, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final overrides = FakeLyricsOverrides();
        addTearDown(overrides.dispose);

        await tester.pumpWidget(_host(overrides, locale, textScale));
        await _openSheet(tester);

        final add = tester.getRect(_buttonFinder(tester, addLabel));
        final next = tester.getRect(_buttonFinder(tester, nextLabel));
        expect(add.center.dy, closeTo(next.center.dy, 0.5));
        expect(add.top, closeTo(next.top, 0.5));
        expect(add.bottom, closeTo(next.bottom, 0.5));

        const inner = Radius.circular(5);
        final addRadius = _buttonRadius(tester, addLabel) as BorderRadius;
        final nextRadius = _buttonRadius(tester, nextLabel) as BorderRadius;

        // Внутренние углы у разделителя — 5 px.
        expect(addRadius.topRight, inner);
        expect(addRadius.bottomRight, inner);
        expect(nextRadius.topLeft, inner);
        expect(nextRadius.bottomLeft, inner);

        // Внешние углы — полное скругление: радиус не меньше половины высоты.
        expect(addRadius.topLeft, addRadius.bottomLeft);
        expect(nextRadius.topRight, nextRadius.bottomRight);
        expect(addRadius.topLeft.x, greaterThanOrEqualTo(add.height / 2));
        expect(nextRadius.topRight.x, greaterThanOrEqualTo(next.height / 2));
      },
    );
  }
}
