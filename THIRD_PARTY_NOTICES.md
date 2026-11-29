# Third Party Notices

The application as a whole is licensed under the GNU General Public License
v3.0 (see [`LICENSE`](LICENSE)). This file lists the third-party components
whose licenses require attribution or whose source is linked into the shipped
binaries.

---

## Vibra

- **Project:** Vibra — music recognition / fingerprinting library
- **Upstream:** <https://github.com/BayernMuller/vibra>
- **Vendored commit:** `59cfe94a6408c7d5642cc6c617044c3176bf3498`
  (`v0.1.0-5-g59cfe94`, 2026-09-01)
- **License:** GPL-3.0
- **Bundled source:** [`android/app/src/main/cpp/vibra/`](android/app/src/main/cpp/vibra/)
- **Provenance:** [`android/app/src/main/cpp/vibra/PROVENANCE.md`](android/app/src/main/cpp/vibra/PROVENANCE.md)
- **Full license text:** [`android/app/src/main/cpp/vibra/LICENSE`](android/app/src/main/cpp/vibra/LICENSE)
- **Used by:** `android/app/src/main/cpp/player_vibra.cpp` → `libvibra.so`,
  song recognition (`SongRecognitionService.kt`).

Vibra is compiled into the Android APK as a native library. The in-tree copy is
the exact source used for the build (vendored at the commit above, not fetched
from a branch); the GPL-3.0 text is shipped next to it.

---

## Soulseek.NET

- **Project:** Soulseek.NET
- **Author:** JP Dillingham
- **License:** GPL-3.0-only (Android build: GPL-3.0-only + Additional Terms
  pursuant to Section 7, via SeekerAndroid)
- **Source:** <https://github.com/jpdillingham/Soulseek.NET>
- **Bundled source / modifications:** [`soulseek-wrapper/`](soulseek-wrapper/)
- **Full license + Additional Terms:** [`soulseek-wrapper/LICENSE`](soulseek-wrapper/LICENSE)
- **Modified-version notice:** [`soulseek-wrapper/NOTICE`](soulseek-wrapper/NOTICE)
- **Full notices:** [`soulseek-wrapper/THIRD_PARTY_NOTICES.md`](soulseek-wrapper/THIRD_PARTY_NOTICES.md)

Used by the native Soulseek wrapper on Android and Windows.

The Android build bundles a modified Soulseek.NET (SeekerAndroid changes),
therefore the Additional Terms require a prominent modified-version notice in
the UI and documentation. The app shows it on the Soulseek settings screen and
under **Settings → About → Licenses → Soulseek.NET**; the same text is in
`soulseek-wrapper/NOTICE`. The Windows distribution must ship
`soulseek-wrapper/LICENSE` next to `player.exe` (the packaging step copies it),
because the Additional Terms require the full text with the object code.

---

## audio_waveforms

- **Project:** audio_waveforms — audio waveform rendering/recording plugin
- **Upstream:** <https://github.com/SimformSolutionsPvtLtd/audio_waveforms>
- **Version:** 2.0.2
- **License:** MIT
- **Vendored copy:** [`third_party/audio_waveforms/`](third_party/audio_waveforms/)
- **Full license text:** [`third_party/audio_waveforms/LICENSE`](third_party/audio_waveforms/LICENSE)

The package is vendored instead of fetched from pub.dev because the lyrics
editor needs a native fix that upstream does not have yet: the Android
waveform extractor is hardened against a crash on short/malformed files
(see the comment above `dependency_overrides` in `pubspec.yaml`). The copy is
2.0.2 plus that patch; MIT permits modification provided the copyright and
permission notice are kept, and `LICENSE` is shipped next to the source.

---

## Other third-party packages

Dart/Flutter dependencies keep their own licenses; their texts are registered
in the app and shown under **Settings → About → Licenses**.

A machine-readable audit is available via:

```bash
dart run tools/check_licenses.dart
```

It resolves every package from `.dart_tool/package_config.json` (including
path-based `dependency_overrides`), reads its `LICENSE`/`COPYING` files, and
flags incompatible or unknown licenses. Current result: **181 packages,
0 incompatible, 0 needing review**.

The dependency set is MIT, BSD-2/3-Clause, Apache-2.0, ISC, Zlib, BSL-1.0 and
MPL-2.0. All are compatible with GPL-3.0:

- MIT / BSD / ISC / Zlib / BSL / CC0 / Unlicense — permissive;
- Apache-2.0 — compatible with GPL-3.0 (patent clause, GPLv3 §7);
- MPL-2.0 (`dbus`, `gtk` Linux plugins) — compatible via MPL-2.0 §3.3
  (secondary license GPL-2.0-or-later);
- no GPL-2.0-only, AGPL, SSPL or proprietary packages are pulled in.

### libmpv / FFmpeg (Windows)

`media_kit_libs_windows_video` itself is MIT, but the Windows build downloads
prebuilt **libmpv** and **FFmpeg** binaries at CMake configure time
(<https://github.com/media-kit/libmpv-win32-video-build>). mpv is
GPL-2.0-or-later and the media-kit FFmpeg build is LGPL-2.1-or-later; both are
compatible with GPL-3.0. Their license texts are shipped by the media-kit build
and should be kept next to `player.exe` in the Windows distribution (the
`player-windows-x64.zip` packaging step copies the runtime DLLs).

---

## In-app catalog

**Settings → About → Licenses** lists:

- the project itself with the full GPL-3.0 text first;
- native components (Soulseek.NET, Vibra, `soulseek-wrapper`);
- direct dependencies from `pubspec.yaml`;
- transitive pub packages (collapsed);
- Flutter engine / platform components from the engine NOTICES (collapsed).

The screen detects license types from the registered texts, shows SPDX-like
chips, supports search and opens each license in a monospaced, line-preserving
reader.

