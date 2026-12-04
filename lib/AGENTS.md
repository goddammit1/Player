# lib

- Startup order in `lib/main.dart` matters: DB migration, backup auto-restore, proxy/Soulseek
  settings, player factory and layout preload happen before `runApp`. Read it before changing
  startup; failures there affect the first frame.
- Riverpod: call `ref.listen` from `build`, not `initState`; do not use `ref` in `dispose`
  (keep the controller beforehand). More: `docs/lyrics-context/05-tests-and-pitfalls.md`.
- Windows data: `%APPDATA%\com.player\player` and the legacy Documents paths are migrated at
  startup; do not change paths or migration without a backward-compatibility check.
- Playback backends: mobile `just_audio` (`lib/core/playback/just_audio_backend.dart`), desktop
  `media_kit` (`media_kit_backend.dart`); shared queue logic is in `queue_engine.dart`.
