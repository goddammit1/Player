// Тесты классификации вывода и централизованного сдвига таймингов.

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/lyrics/lyrics_timing.dart';

AudioDevice _device(
  String id,
  AudioDeviceType type, {
  bool isInput = false,
  bool isOutput = true,
}) {
  return AudioDevice(
    id: id,
    name: 'Device $id',
    isInput: isInput,
    isOutput: isOutput,
    type: type,
  );
}

void main() {
  group('classifyAudioOutputs', () {
    test('нет устройств / встроенный динамик — wired', () {
      expect(classifyAudioOutputs(const {}), AudioOutputKind.wired);
      expect(
        classifyAudioOutputs({_device('spk', AudioDeviceType.builtInSpeaker)}),
        AudioOutputKind.wired,
      );
    });

    test('проводные наушники — wired', () {
      expect(
        classifyAudioOutputs({_device('w', AudioDeviceType.wiredHeadphones)}),
        AudioOutputKind.wired,
      );
    });

    test('Bluetooth/AirPlay — wireless, имеет приоритет над динамиком', () {
      for (final type in LyricsTimingState.wirelessTypes) {
        expect(
          classifyAudioOutputs({_device('b', type)}),
          AudioOutputKind.wireless,
          reason: 'тип $type',
        );
      }
      expect(
        classifyAudioOutputs({
          _device('spk', AudioDeviceType.builtInSpeaker),
          _device('bt', AudioDeviceType.bluetoothA2dp),
        }),
        AudioOutputKind.wireless,
      );
    });

    test('вход Bluetooth-микрофона не считается выводом', () {
      expect(
        classifyAudioOutputs({
          _device(
            'mic',
            AudioDeviceType.bluetoothSco,
            isInput: true,
            isOutput: false,
          ),
        }),
        AudioOutputKind.wired,
      );
    });
  });

  group('LyricsTimingState.offset', () {
    test('wired — без задержки', () {
      const state = LyricsTimingState(output: AudioOutputKind.wired);
      expect(state.offset, Duration.zero);
    });

    test('wireless — +200 мс', () {
      const state = LyricsTimingState(output: AudioOutputKind.wireless);
      expect(state.offset, const Duration(milliseconds: 200));
    });

    test('ручная правка складывается с задержкой вывода', () {
      const state = LyricsTimingState(
        output: AudioOutputKind.wireless,
        manualOffset: Duration(milliseconds: 150),
      );
      expect(state.offset, const Duration(milliseconds: 350));
    });
  });
}
