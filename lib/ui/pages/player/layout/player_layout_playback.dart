// lib/ui/pages/player/layout/player_layout_playback.dart
//
// Снимок состояния воспроизведения для раскладки. В живом плеере
// значения приходят потоками, в редакторе — фиксированные (предпросмотр
// не отправляет команды текущему треку). Виджеты элементов читают одно
// и то же через этот объект, поэтому живой и предпросмотровый рендер
// гарантированно совпадают.

import 'package:audio_service/audio_service.dart'
    show AudioProcessingState, PlaybackState;
import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

@immutable
class PlayerLayoutPlayback {
  const PlayerLayoutPlayback({
    required this.playback,
    required this.position,
    required this.duration,
    required this.loopMode,
    required this.interactive,
    this.playbackStream,
    this.positionStream,
    this.durationStream,
    this.loopModeStream,
    this.onSeek,
    required this.dragFraction,
  });

  /// Снимок на момент построения: первый кадр и предпросмотр.
  final PlaybackState playback;
  final Duration position;
  final Duration? duration;
  final LoopMode loopMode;

  /// false — редактор в предпросмотре: команды не отправляются.
  final bool interactive;

  final Stream<PlaybackState>? playbackStream;
  final Stream<Duration>? positionStream;
  final Stream<Duration?>? durationStream;
  final Stream<LoopMode>? loopModeStream;

  /// Локальная перемотка (предпросмотр редактора). Если задана, дорожка
  /// не отправляет команду текущему треку, а обновляет переданное
  /// состояние.
  final Future<void> Function(Duration position)? onSeek;

  /// Доля перемотки под пальцем (0..1); null — жест не активен.
  /// Общая для дорожки, маркера и обеих отметок времени.
  final ValueNotifier<double?> dragFraction;

  static PlayerLayoutPlayback preview({
    required bool playing,
    required bool loading,
    required Duration position,
    required Duration duration,
    required LoopMode loopMode,
  }) {
    return PlayerLayoutPlayback(
      playback: PlaybackState(
        playing: playing,
        processingState: loading
            ? AudioProcessingState.loading
            : AudioProcessingState.ready,
      ),
      position: position,
      duration: duration,
      loopMode: loopMode,
      interactive: false,
      dragFraction: ValueNotifier<double?>(null),
    );
  }
}

class PlaybackStateBuilder extends StatelessWidget {
  const PlaybackStateBuilder({
    super.key,
    required this.playback,
    required this.builder,
  });

  final PlayerLayoutPlayback playback;
  final Widget Function(BuildContext context, PlaybackState state) builder;

  @override
  Widget build(BuildContext context) {
    final stream = playback.playbackStream;
    if (stream == null) return builder(context, playback.playback);
    return StreamBuilder<PlaybackState>(
      stream: stream,
      initialData: playback.playback,
      builder: (context, snapshot) {
        return builder(context, snapshot.data ?? playback.playback);
      },
    );
  }
}

class PositionBuilder extends StatelessWidget {
  const PositionBuilder({
    super.key,
    required this.playback,
    required this.builder,
  });

  final PlayerLayoutPlayback playback;
  final Widget Function(BuildContext context, Duration position) builder;

  @override
  Widget build(BuildContext context) {
    final stream = playback.positionStream;
    if (stream == null) return builder(context, playback.position);
    return StreamBuilder<Duration>(
      stream: stream,
      initialData: playback.position,
      builder: (context, snapshot) {
        return builder(context, snapshot.data ?? playback.position);
      },
    );
  }
}

class DurationBuilder extends StatelessWidget {
  const DurationBuilder({
    super.key,
    required this.playback,
    required this.builder,
  });

  final PlayerLayoutPlayback playback;
  final Widget Function(BuildContext context, Duration? duration) builder;

  @override
  Widget build(BuildContext context) {
    final stream = playback.durationStream;
    if (stream == null) return builder(context, playback.duration);
    return StreamBuilder<Duration?>(
      stream: stream,
      initialData: playback.duration,
      builder: (context, snapshot) {
        return builder(context, snapshot.data ?? playback.duration);
      },
    );
  }
}

class LoopModeBuilder extends StatelessWidget {
  const LoopModeBuilder({
    super.key,
    required this.playback,
    required this.builder,
  });

  final PlayerLayoutPlayback playback;
  final Widget Function(BuildContext context, LoopMode mode) builder;

  @override
  Widget build(BuildContext context) {
    final stream = playback.loopModeStream;
    if (stream == null) return builder(context, playback.loopMode);
    return StreamBuilder<LoopMode>(
      stream: stream,
      initialData: playback.loopMode,
      builder: (context, snapshot) {
        return builder(context, snapshot.data ?? playback.loopMode);
      },
    );
  }
}
