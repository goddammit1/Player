// lib/core/lyrics/lyrics_timing.dart
//
// Единая точка коррекции таймингов строк.
//
// Сейчас: беспроводной вывод (Bluetooth/AirPlay/авто) даёт +200 мс — строки
// появляются позже, компенсируя задержку звука в наушниках.
//
// Модуль спроектирован под дальнейшую ручную правку таймингов: [manualOffset]
// — отдельное слагаемое, которое позже можно привязать к треку в БД, не
// меняя ни плеер, ни отрисовку. Тип вывода определяется через audio_session
// (на Android/iOS — реальный маршрут ОС, на десктопе данных нет → wired).

import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Тип текущего вывода звука.
enum AudioOutputKind { wireless, wired }

/// Снимок состояния вывода и коррекции таймингов.
@immutable
class LyricsTimingState {
  const LyricsTimingState({
    required this.output,
    this.deviceName,
    this.manualOffset = Duration.zero,
  });

  final AudioOutputKind output;
  final String? deviceName;

  /// Ручная правка (зарезервировано под будущий UI настройки трека).
  final Duration manualOffset;

  /// Типичная задержка беспроводного вывода.
  static const wirelessDelay = Duration(milliseconds: 200);

  /// Задержка только за счёт вывода звука. Используется ручной
  /// синхронизацией: вычитается из позиции в момент тапа.
  Duration get outputDelay =>
      output == AudioOutputKind.wireless ? wirelessDelay : Duration.zero;

  /// Полный сдвиг таймингов строк: строки появляются позже на эту величину.
  Duration get offset => manualOffset + outputDelay;

  /// Типы вывода, для которых применяется задержка.
  static const Set<AudioDeviceType> wirelessTypes = <AudioDeviceType>{
    AudioDeviceType.bluetoothA2dp,
    AudioDeviceType.bluetoothSco,
    AudioDeviceType.bluetoothLe,
    AudioDeviceType.airPlay,
    AudioDeviceType.carAudio,
  };
}

/// Чистая классификация набора устройств — без обращения к платформе.
/// Беспроводной вывод имеет приоритет: если подключены и наушники, и
/// встроенный динамик, звук идёт в наушники.
AudioOutputKind classifyAudioOutputs(Set<AudioDevice> devices) {
  for (final device in devices) {
    if (device.isOutput &&
        LyricsTimingState.wirelessTypes.contains(device.type)) {
      return AudioOutputKind.wireless;
    }
  }
  return AudioOutputKind.wired;
}

/// Слушает устройства вывода ОС и держит актуальный сдвиг таймингов.
class LyricsTimingNotifier extends StateNotifier<LyricsTimingState> {
  /// Живой экземпляр: подписывается на audio_session.
  LyricsTimingNotifier()
    : super(const LyricsTimingState(output: AudioOutputKind.wired)) {
    _listen();
  }

  /// Подмена для тестов и нуждающихся в фиксированном состоянии экранов.
  LyricsTimingNotifier.seeded(super.state);

  StreamSubscription<Set<AudioDevice>>? _subscription;

  void _listen() {
    // В audio_session 0.1.x instance — Future: инициализация платформенной
    // части асинхронна. На десктопе поток просто не даст устройств.
    AudioSession.instance.then(
      (session) {
        if (!mounted) return;
        _subscription = session.devicesStream.listen(
          _onDevices,
          onError: (Object error) {
            debugPrint('Lyrics: audio devices stream error: $error');
          },
        );
        // Стартовая emission BehaviorSubject'а делает getDevices() со всеми
        // флагами; здесь дополнительный явный запрос только выходов.
        refresh();
      },
      onError: (Object error) {
        debugPrint('Lyrics: audio session unavailable: $error');
      },
    );
  }

  /// Явно переспрашивает устройства: на Android плагин слушает только
  /// `AudioDeviceCallback.onAudioDevicesAdded/Removed`, но НЕ смену активного
  /// маршрута. Если A2DP-наушники уже подключены к моменту старта приложения,
  /// стартовый `getDevices()` может их не вернуть, и события не будет до
  /// повторного подключения. Вызываем на старте воспроизведения — тогда
  /// маршрут уже активирован и сдвиг появляется с первого же удара.
  Future<void> refresh() async {
    try {
      final session = await AudioSession.instance;
      if (!mounted) return;
      _onDevices(await session.getDevices(includeInputs: false));
    } catch (error) {
      debugPrint('Lyrics: audio devices probe failed: $error');
    }
  }

  void _onDevices(Set<AudioDevice> devices) {
    if (!mounted) return;
    final kind = classifyAudioOutputs(devices);
    String? name;
    if (kind == AudioOutputKind.wireless) {
      for (final device in devices) {
        if (device.isOutput &&
            LyricsTimingState.wirelessTypes.contains(device.type)) {
          name = device.name;
          break;
        }
      }
    }
    if (state.output == kind && state.deviceName == name) return;
    state = LyricsTimingState(
      output: kind,
      deviceName: name,
      manualOffset: state.manualOffset,
    );
  }

  /// Точка входа для будущей ручной правки таймингов; пока не вызывается UI.
  void setManualOffset(Duration offset) {
    state = LyricsTimingState(
      output: state.output,
      deviceName: state.deviceName,
      manualOffset: offset < Duration.zero ? Duration.zero : offset,
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
