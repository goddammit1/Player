import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/lyrics/lyrics_providers.dart';
import 'package:player/core/player_service_interface.dart';
import 'package:player/core/providers.dart';
import 'package:player/ui/pages/player/player_controls.dart';

const _colors = AppColors.fixed;

class _FakePlayer implements PlayerServiceInterface {
  final _position = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _state = StreamController<PlaybackState>.broadcast();

  final List<Duration> seeks = <Duration>[];
  int previous = 0;
  int next = 0;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<PlaybackState> get playbackState => _state.stream;

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }

  @override
  Future<void> skipToPrevious() async {
    previous++;
  }

  @override
  Future<void> skipToNext() async {
    next++;
  }

  Future<void> dispose() async {
    await _position.close();
    await _playing.close();
    await _state.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _host(_FakePlayer player, {required bool syncMode}) {
  return ProviderScope(
    overrides: <Override>[
      lyricsSyncModeProvider.overrideWith((ref) => syncMode),
      vibrationEnabledProvider.overrideWith(
        (ref) => VibrationNotifier.seeded(true),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: PlayerControls(player: player, colors: _colors),
      ),
    ),
  );
}

void main() {
  testWidgets('обычный режим: prev/next переключают трек', (tester) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);

    await tester.pumpWidget(_host(player, syncMode: false));
    await tester.pump();

    expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.skip_previous_rounded));
    await tester.pump();
    expect(player.previous, 1);
    expect(player.seeks, isEmpty);
  });

  testWidgets('sync-режим: prev/next become −5/+5 секунд', (tester) async {
    final player = _FakePlayer();
    addTearDown(player.dispose);

    await tester.pumpWidget(_host(player, syncMode: true));
    await tester.pump();

    player._position.add(const Duration(seconds: 10));
    await tester.pump();

    expect(find.byIcon(Icons.replay_5_rounded), findsOneWidget);
    expect(find.byIcon(Icons.forward_5_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.replay_5_rounded));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.forward_5_rounded));
    await tester.pump();

    expect(player.previous, 0);
    expect(player.seeks, <Duration>[
      Duration(seconds: 5),
      Duration(seconds: 15),
    ]);
  });
}
