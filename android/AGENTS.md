# Android

Read this before changing `android/` or app identity/signing.

- The **applicationId** is `io.github.goddammit1.player` (the debug variant adds `.debug`). The old
  applicationId `com.player.player` belongs to the Pllayer app; never use it as applicationId.
- The Android **namespace**, `MainActivity`, Kotlin package and JNI symbols are still
  `com.player.player`:
  - `android/app/build.gradle.kts`: `namespace = "com.player.player"`
  - `android/app/src/main/kotlin/com/player/player/MainActivity.kt`
  - `android/app/src/main/cpp/player_vibra.cpp`: `Java_com_player_player_*`
  Do not rename them to match the applicationId. If this ever changes, update the manifest,
  Kotlin, CMake/JNI and `tools/release_id_guard.ps1` together.
- Release signing uses `android/key.properties` plus a local keystore; both are ignored. A missing
  key fails release builds by design. Never commit them.
- App Links: the manifest filters, `env.json` `SHARE_BASE_URL`, `share-server/wrangler.jsonc` and
  Worker assets must agree. `tools/release_id_guard.ps1` checks the package, certificate, `/p/`
  filters and the absence of the self-updater in store builds.
- Release APKs: use `tools\build_release.ps1` (signed) or `tools\build_store_apk.ps1` (unsigned
  store); never raw `flutter build apk` for a release.
- Debug and release packages can coexist; target the right package in adb commands.
