import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/models/track.dart';
import 'package:player/ui/pages/appearance/appearance_animations_tab.dart';
import 'package:player/ui/pages/appearance/appearance_components.dart';
import 'package:player/ui/pages/appearance/appearance_other_tab.dart';

import '../setup/test_harness.dart';

class _DynamicThemeModeNotifier extends AppThemeModeNotifier {
  @override
  Future<void> setMode(AppThemeMode mode) async => state = mode;
}

class _FakePlayer implements PlayerServiceInterface {
  @override
  Future<void> updateTrackMetadata(
    String globalId, {
    required String title,
    required String artist,
    String? artworkUrl,
  }) async {}
  @override
  bool get isLoading => false;
  @override
  int get currentIndex => 0;
  @override
  Stream<int> get currentIndexStream => BehaviorSubject.seeded(0).stream;
  @override
  double get boostDb => 0;
  @override
  Stream<double> get boostDbStream => BehaviorSubject.seeded(0.0).stream;
  @override
  void setBoost(double db) {}
  @override
  double get volume => 1.0;
  @override
  Stream<double> get volumeStream => BehaviorSubject.seeded(1.0).stream;
  @override
  Future<void> setVolume(double volume) async {}
  @override
  LoopMode get loopMode => LoopMode.off;
  @override
  Stream<LoopMode> get loopModeStream =>
      BehaviorSubject.seeded(LoopMode.off).stream;
  @override
  Future<void> setLoopMode(LoopMode mode) async {}
  @override
  Future<void> cycleLoopMode() async {}
  @override
  SleepTimerMode get sleepTimerMode => SleepTimerMode.off;
  @override
  Stream<SleepTimerMode> get sleepTimerModeStream =>
      BehaviorSubject.seeded(SleepTimerMode.off).stream;
  @override
  DateTime? get sleepTimerEndTime => null;
  @override
  Stream<DateTime?> get sleepTimerEndTimeStream =>
      BehaviorSubject<DateTime?>.seeded(null).stream;
  @override
  void startSleepTimer(Duration duration) {}
  @override
  Future<void> setStopAtEndOfSong() async {}
  @override
  void cancelSleepTimer() {}
  @override
  Stream<MediaItem?> get mediaItem =>
      BehaviorSubject<MediaItem?>.seeded(null).stream;
  @override
  MediaItem? get mediaItemValue => null;
  @override
  Stream<PlaybackState> get playbackState =>
      BehaviorSubject.seeded(PlaybackState()).stream;
  @override
  Stream<Duration> get positionStream =>
      BehaviorSubject.seeded(Duration.zero).stream;
  @override
  Stream<Duration?> get durationStream =>
      BehaviorSubject<Duration?>.seeded(null).stream;
  @override
  Stream<bool> get playingStream => BehaviorSubject.seeded(false).stream;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> skipToNext() async {}
  @override
  Future<void> skipToPrevious() async {}
  @override
  Future<void> skipToQueueItem(int index) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setQueue(List<Track> tracks, {int startIndex = 0}) async {}
  @override
  Future<void> playIndex(int index) async {}
  @override
  Future<void> addToQueue(Track track) async {}
  @override
  Future<void> insertToQueue(Track track) async {}
  @override
  Future<void> removeFromQueue(int index) async {}
  @override
  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {}
  @override
  Future<void> shuffleQueue() async {}
  @override
  Future<void> updateCustomArtwork(String trackId, String newPath) async {}
  @override
  Future<void> resetCustomArtwork(String trackId) async {}
  @override
  Future<void> saveSession() async {}
  @override
  List<Track> get trackQueue => const [];
  @override
  Stream<List<Track>> get trackQueueStream =>
      Stream<List<Track>>.value(trackQueue);
  @override
  Future<void> clearQueue() async {}
}

void main() {
  TestHarness.ensureInitialized(noIsolate: true);

  setUp(() async {
    await TestHarness.setUpDb();
  });

  tearDown(() async => await TestHarness.tearDownDb());

  Future<void> pumpTab(
    WidgetTester tester, {
    required Widget tab,
    required double width,
    required double textScale,
    required Locale locale,
  }) async {
    tester.view.physicalSize = Size(width, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerServiceProvider.overrideWithValue(_FakePlayer()),
          appThemeModeProvider.overrideWith((_) => _DynamicThemeModeNotifier()),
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
          home: Scaffold(body: SingleChildScrollView(child: tab)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enable dynamic theme so the Color Intensity slider on OtherTab renders.
    final container = ProviderScope.containerOf(
      tester.element(find.byWidget(tab)),
    );
    await container
        .read(appThemeModeProvider.notifier)
        .setMode(AppThemeMode.dynamic);
    await tester.pumpAndSettle();
  }

  void expectSliderLabelsInsideCards(
    WidgetTester tester, {
    required double screenWidth,
    required String contextLabel,
  }) {
    final stepLabels = find.byType(AppearanceStepLabels);
    expect(
      stepLabels,
      findsWidgets,
      reason: 'Expected AppearanceStepLabels in $contextLabel',
    );
    for (var i = 0; i < stepLabels.evaluate().length; i++) {
      final group = stepLabels.at(i);
      final card = find
          .ancestor(of: group, matching: find.byType(Material))
          .first;
      final cardRect = tester.getRect(card);
      final texts = find.descendant(of: group, matching: find.byType(Text));
      final rects = [
        for (var j = 0; j < texts.evaluate().length; j++)
          tester.getRect(texts.at(j)),
      ]..sort((a, b) => a.left.compareTo(b.left));

      expect(
        rects.length,
        greaterThanOrEqualTo(2),
        reason: 'Slider $i labels in $contextLabel',
      );
      for (var j = 0; j < rects.length; j++) {
        final rect = rects[j];
        expect(
          rect.left,
          greaterThanOrEqualTo(cardRect.left + 15.5),
          reason: '$contextLabel slider $i label $j left',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(cardRect.right - 15.5),
          reason: '$contextLabel slider $i label $j right',
        );
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(screenWidth));
        if (j + 1 < rects.length) {
          expect(
            rect.right,
            lessThanOrEqualTo(rects[j + 1].left + 0.1),
            reason: '$contextLabel slider $i labels $j and ${j + 1} overlap',
          );
        }
      }
    }

    final rangeCards = find.byType(AppearanceRangeSliderCard);
    for (var i = 0; i < rangeCards.evaluate().length; i++) {
      final cardFinder = rangeCards.at(i);
      final card = find
          .ancestor(of: cardFinder, matching: find.byType(Material))
          .first;
      final cardRect = tester.getRect(card);
      final widget = tester.widget<AppearanceRangeSliderCard>(cardFinder);
      for (final labelText in [widget.minLabel, widget.maxLabel]) {
        final rect = tester.getRect(
          find.descendant(of: cardFinder, matching: find.text(labelText)),
        );
        expect(
          rect.left,
          greaterThanOrEqualTo(cardRect.left + 15.5),
          reason: '$contextLabel range $i "$labelText" left',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(cardRect.right - 15.5),
          reason: '$contextLabel range $i "$labelText" right',
        );
      }
    }
  }

  group('Appearance slider labels stay inside card margins', () {
    for (final locale in const [Locale('ru'), Locale('en')]) {
      for (final width in const [320.0, 360.0, 430.0]) {
        for (final textScale in const [1.0, 1.5, 2.0]) {
          testWidgets(
            'AnimationsTab & OtherTab at ${width.toInt()}dp, ${textScale}x, ${locale.languageCode}',
            (tester) async {
              await pumpTab(
                tester,
                tab: const AppearanceAnimationsTab(),
                width: width,
                textScale: textScale,
                locale: locale,
              );
              expect(find.byType(AppearanceStepLabels), findsNWidgets(4));
              expectSliderLabelsInsideCards(
                tester,
                screenWidth: width,
                contextLabel:
                    'AnimationsTab ${width.toInt()}dp ${textScale}x ${locale.languageCode}',
              );

              await pumpTab(
                tester,
                tab: const AppearanceOtherTab(),
                width: width,
                textScale: textScale,
                locale: locale,
              );
              expect(find.byType(AppearanceStepLabels), findsNWidgets(3));
              expect(find.byType(AppearanceRangeSliderCard), findsOneWidget);
              expectSliderLabelsInsideCards(
                tester,
                screenWidth: width,
                contextLabel:
                    'OtherTab ${width.toInt()}dp ${textScale}x ${locale.languageCode}',
              );
            },
          );
        }
      }
    }
  });
}
