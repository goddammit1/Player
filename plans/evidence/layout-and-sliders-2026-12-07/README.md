# Layout editor zones & Appearance slider labels verification (2026-12-07)

- **Emulator**: `emulator-5554` (`Player_API31`, Android 12 x86_64, `1080x2340`, `440 dpi` default ~392 dp, plus `540 dpi` = 320 dp with `font_scale = 1.5`)
- **Flutter**: `3.41.6` (Dart `3.11.4`)
- **Build**: `flutter build apk --debug --target-platform android-x64 --dart-define-from-file=env.json`

## Automated checks

- `flutter analyze --no-pub` — 0 issues (`8.7s`).
- `flutter test --no-pub test/ui/mobile_player_editor_test.dart test/ui/appearance_sliders_test.dart test/ui/settings_subpages_test.dart` — 101 passed, 0 failed (`320/360/430 dp` × `1.0/1.5/2.0x` × `ru/en` + layout editor first-drag zone invariance).

## Emulator visual & UI-dump checks

- **Appearance -> Animations & Other tabs**:
  - `anim_en_1x.png`: English at ~392 dp, `1.0x` (`Fast` / `Normal` / `Smooth`, `Spring` / `Grow`).
  - `anim_ru_top_1x.png`, `anim_ru_bot_1x.png`: Russian at ~392 dp, `1.0x` (`Быстро` / `Обычно` / `Плавно`, `Пружина` / `Рост`, `Медленно` / `Обычно` / `Быстро`, `Лёгкая` / `Средняя` / `Сильная`).
  - `other_ru_mid_1x.png`, `other_ru_bot_1x.png`: Russian Other tab at ~392 dp, `1.0x` (`Яркие` / `Нейтральные` / `Пастельные`, `Малый` / `Средний` / `Крупный`, `Лёгкая` / `Обычная` / `Выразительная`, `0 мс` / `500 мс`).
  - `anim_ru_320dp_15x_top.png`, `anim_ru_320dp_15x_bot.png`, `other_ru_320dp_15x.png`: Russian at `320 dp` (`540 dpi`) and `font_scale = 1.5` — all slider labels stay inside the 16 dp card padding without clipping or overflow.
- **Player Layout Editor (Initial config, Normal & Lyrics modes)**:
  - `initial_normal_elapsed_before.png` / `initial_normal_elapsed_after.png`: Before and after dragging `Previous` on Initial Normal layout (`Elapsed` `[87,1925][295,1966]`, `Remaining` `[653,1925][861,1966]`, `Title` `[58,1382][890,1454]` unchanged).
  - `initial_lyrics_title_before.png` / `initial_lyrics_title_after.png`: Before and after dragging `Previous` on Initial Lyrics layout (`Title` `[251,1370][890,1440]`, `Elapsed` `[87,1925][295,1966]`, `Remaining` `[653,1925][861,1966]` unchanged).
- **Logcat**: Zero `FATAL EXCEPTION`, `ANR in`, `RenderFlex overflowed`, or `EXCEPTION CAUGHT BY`.

## Follow-up with the universal debug APK

- Flutter `3.41.6` matched the version pinned in `.github/workflows/release.yml`. `flutter analyze --no-pub` reported no issues. The three targeted suites passed all 101 tests on rerun. `flutter test --no-pub --reporter expanded` passed 1903 tests and skipped the 4 `live` tests per `dart_test.yaml`.
- `flutter build apk --debug --no-pub --dart-define-from-file=env.json` built `app-debug.apk` for `arm64-v8a`, `armeabi-v7a` and `x86_64`. The package was `io.github.goddammit1.player.debug`, version `4.2.0` (2039), with SHA-256 `62e8e1147d62888084eaf1897108e28e71d708d171da62d6c03d4f28000da11b`.
- The fresh APK was installed on `Player_API31`. Screenshots and UI hierarchy dumps showed all slider labels intact at 320 dp in Russian with `font_scale=2.0`. With 540 dpi, the 16 dp horizontal inset measured 54 px per side. [Animations top](anim_ru_320dp_2x_top.png), [middle](anim_ru_320dp_2x_middle.png), [bottom](anim_ru_320dp_2x_bottom.png), [Other top](other_ru_320dp_2x_top.png), [middle](other_ru_320dp_2x_middle.png), [bottom](other_ru_320dp_2x_bottom.png).
- Both tabs were also checked at 430 dp and `font_scale=2.0` (1075 px width at 400 dpi). The 16 dp inset measured 40 px per side. [Animations](anim_ru_430dp_2x.png), [Other](other_ru_430dp_2x.png).
- The editor UI hierarchy confirmed the title, artist and both time zones kept the bounds below after the first drag of Previous in the Initial layout. The Previous zone moved from `[110,1577][245,1732]` to `[110,1554][245,1708]` in each mode.

| Zone | Normal, before and after | Lyrics, before and after |
| --- | --- | --- |
| Title | `[58,1382][890,1454]` | `[251,1370][890,1440]` |
| Artist | `[319,1454][629,1510]` | `[251,1440][562,1495]` |
| Elapsed | `[87,1925][295,1966]` | `[87,1925][295,1966]` |
| Remaining | `[653,1925][861,1966]` | `[653,1925][861,1966]` |

- The emulator run with `-gpu off -feature -Vulkan` completed. Logcat showed no app crash, ANR or layout error from Appearance or the editor. The home screen's Add tile separately logged `A RenderFlex overflowed by 58 pixels on the bottom` at 320 dp and 2.0× in [home_page.dart](../../../lib/ui/pages/home_page.dart#L485). The emulator size, density and font scale were restored before shutdown.

## PLC110 installation

- `adb devices -l` identified PLC110 at `192.168.1.68:33655`. `adb -s 192.168.1.68:33655 install -r build/app/outputs/flutter-apk/app-debug.apk` returned `Success`. The SHA-256 of the installed `base.apk` matched the fresh build.
- `adb -s 192.168.1.68:33655 shell am start -W -n io.github.goddammit1.player.debug/com.player.player.MainActivity` returned `Status: ok` for a cold launch. Android reported `MainActivity` as the foreground activity. Startup logcat showed no crash, ANR or layout overflow. UI scenario checks were performed on the emulator.
