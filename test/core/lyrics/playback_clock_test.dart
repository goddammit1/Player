import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/lyrics/playback_clock.dart';

void main() {
  test('position вычитает offset и клампится к нулю', () {
    final clock = PlaybackClock();
    addTearDown(clock.dispose);

    clock.setPosition(const Duration(seconds: 10));
    clock.offset = const Duration(milliseconds: 200);

    expect(clock.rawPosition, const Duration(seconds: 10));
    expect(clock.position, const Duration(milliseconds: 9800));

    clock.offset = const Duration(seconds: 20);
    expect(clock.position, Duration.zero);
  });

  test('на паузе позиция равна последнему событию стрима', () {
    final clock = PlaybackClock();
    addTearDown(clock.dispose);

    clock.setPlaying(true);
    clock.setPosition(const Duration(seconds: 5));
    clock.setPlaying(false);

    expect(clock.playing, isFalse);
    expect(clock.rawPosition, const Duration(seconds: 5));
  });

  test('пока играет rawPosition экстраполирует вперёд', () async {
    final clock = PlaybackClock();
    addTearDown(clock.dispose);

    clock.setPosition(const Duration(seconds: 1));
    clock.setPlaying(true);
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(
      clock.rawPosition > const Duration(seconds: 1),
      isTrue,
      reason: 'Позиция должна расти между emission-ами positionStream',
    );
  });
}
