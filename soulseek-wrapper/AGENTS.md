# Soulseek wrapper

- `android/app/libs/soulseek-wrapper.aar` is committed and consumed by the app. Rebuild it only
  after changing this wrapper; a Dart-only change must not touch it.
- Build requires the .NET SDK pinned in `global.json` and the `android` workload:
  `soulseek-wrapper\build_aar.ps1` (see `PROVENANCE.md` and the root `README.md`).
- Shipped under GPL-3.0 with Additional Terms §7. Keep `NOTICE`, `LICENSE`,
  `THIRD_PARTY_NOTICES.md` and `lib/core/app_licenses.dart` consistent when changing shipped
  components.
- Kotlin layer: `android/app/src/main/kotlin/com/player/player/Soulseek*.kt`; Dart API:
  `lib/sources/soulseek_*.dart`.
