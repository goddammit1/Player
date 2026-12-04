# Vendored packages

- `third_party/audio_waveforms` is a vendored copy with a fix for a native EOF crash
  (`WaveformExtractor.kt`: idempotent and guarded `MediaCodec.stop()`). Do not replace it with the
  pub version or update it blindly; reproduce and keep the fix.
- `pubspec.yaml` overrides `audio_waveforms` to this path. The package affects Android native
  waveform extraction and playback.
- Do not commit Gradle/build caches under `third_party/*/android/`.
