# UI Overflow Sweep & Verification at 320 dp / 2.0× (2026-12-07)

- **Emulator**: `emulator-5554` (`Player_API31`, Android 12 x86_64, `1080x2340`, `wm density 540` = `320 dp`, `font_scale = 2.0`, RU locale)
- **Flutter**: `3.41.6` (Dart `3.11.4`)
- **Build**: `flutter build apk --debug --no-pub --target-platform android-x64 --dart-define-from-file=env.json`

## Overflows found before fix (at 320 dp, 2.0×, RU)

1. `HomePage` (`lib/ui/pages/home_page.dart`): `_AddNewCard` (`58 px` bottom) and `_PlaylistCard` (`18 px` bottom) due to fixed `childAspectRatio: 0.82`.
2. `PlaylistPage` (`lib/ui/pages/playlist_page.dart`): Play/Shuffle buttons (`33 px` and `121 px` right), `_showPlaylistMenu` sheet (`66 px` bottom), `_showSortPicker` sheet (`85 px` bottom).
3. `AppDialogs` (`lib/ui/widgets/app_dialogs.dart`): `_DialogFrame` in Create Playlist dialog with keyboard (`29 px` bottom) and Disclaimer info dialog (`1630 px` bottom).
4. `NowPlayingOverlay` (`lib/ui/widgets/now_playing_overlay.dart`, `lib/ui/pages/player/player_morph.dart`): `_MiniBar` / `_MiniTextLines` (`18 px` bottom across every screen with an active track) due to fixed `64 px` height.
5. `SearchHistoryPage` (`lib/ui/pages/search_history_page.dart`): `_SearchHistoryList` header row (`101 px` right).
6. `HistoryPage` (`lib/ui/pages/history_page.dart`) & `DownloadsPage` (`lib/ui/pages/downloads_page.dart`): `_HistoryTile` / `_CachedTile` (`21 px` bottom due to fixed `64 px` row height) and squished `Row` page headers.
7. `SoulseekSettingsPage` (`lib/ui/pages/soulseek_settings_page.dart`): `Max file size` min/max slider labels (`11 px` right) and `_Row` with `subtitle` (`18 px` bottom due to fixed `56 px` height).

## Verification after fix

- `flutter analyze --no-pub` — `No issues found!`.
- `flutter test --no-pub test/ui/layout_overflow_regression_test.dart test/ui/player_morph_test.dart test/ui/playlist_reorder_test.dart test/ui/downloads_page_test.dart test/ui/settings_subpages_test.dart test/ui/appearance_sliders_test.dart test/ui/soulseek_stage3_ui_test.dart` — 94 passed, 0 failed (covers `320×700` at `2.0×` in `ru`/`en` and `MorphStart.barHeightFor` 1.0×=64 / 2.0×>64).
- Emulator sweep (`emulator-5554`, `540 dpi`, `font_scale = 2.0`, portrait & landscape):
  - Portrait: `HomePage`, `AddNewSheet`, `CreatePlaylistDialog` (with IME), `SearchHistoryPage`, `SearchPage`, `AddToPlaylistSheet`, `PlaylistPage`, `PlaylistMenuSheet`, `PlaylistSortSheet`, `HistoryPage`, `SettingsPage`, `AppearancePage` (all 3 tabs), `CachePage`, `DownloadsPage`, `SourcesPage`, `NetworkPage` (HTTP), `BackupPage`, `AboutPage`, `DiagnosticLogsDialog`, `LicensesPage`, `LicenseDetailPage`, `DisclaimerDialog`, `SoulseekSettingsPage` (all sections + Show more), `PlayerPage` (normal, lyrics, bottom row, `QueueSheet`, `TrackSettingsSheet`).
  - Landscape (`user_rotation = 1`): `HomePage`, `PlaylistPage`, `HistoryPage`, `SettingsPage`, `AboutPage`, `PlayerPage`.
  - Logcat check for `RenderFlex overflowed|overflowed by|EXCEPTION CAUGHT BY RENDERING LIBRARY`: **0 matches**.
- Screenshots inspected:
  - [home_320dp_2x.png](home_320dp_2x.png)
  - [playlist_320dp_2x.png](playlist_320dp_2x.png)
  - [history_320dp_2x.png](history_320dp_2x.png)
  - [downloads_320dp_2x.png](downloads_320dp_2x.png)
  - [search_history_320dp_2x.png](search_history_320dp_2x.png)
  - [disclaimer_dialog_320dp_2x.png](disclaimer_dialog_320dp_2x.png)
  - [soulseek_320dp_2x.png](soulseek_320dp_2x.png)
- Emulator density, font scale, rotation restored and emulator shut down.
