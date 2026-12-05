# Проверка сбоя огибающей на Android

Временная диагностическая сборка запускала `LoudnessEnvelopeService.observeTrack` на повреждённом MP3 и исправном WAV. Идентификаторы кэша опущены.

До изменения

```text
[Loudness] extraction FAILED after 13758 ms: Stack Overflow
PhaseTwoProbe: Stack Overflow
#1      LoudnessEnvelopeService._markFailed (package:player/core/audio/loudness_envelope.dart:312:5)
#2      LoudnessEnvelopeService._markFailed (package:player/core/audio/loudness_envelope.dart:312:5)
```

После изменения

```text
PhaseTwoProbe: fallback=true; replay
[Loudness] envelope previously failed (...), staying in fallback
[Loudness] envelope extracted: 300 points (150.0 pts/s) in 448 ms, emitting
PhaseTwoProbe: recovery=300 points
```
