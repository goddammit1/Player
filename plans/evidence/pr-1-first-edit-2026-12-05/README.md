# PR #1 — first edit of the mobile player layout

> Rechecked after the follow-up commits: see
> `plans/evidence/pr-1-recheck-2026-12-05/`.

- PR: https://github.com/goddammit1/Player/pull/1
- Branch: `fix/mobile-player-layout-editing` (`48f53fa`)
- Device: `emulator-5554`, Android 13 (API 30) x86_64, 1080x2340, 440 dpi
- Flutter: 3.41.6 (Dart 3.11.4)
- Builds: debug APK from `main` (`a36db20`) and from the PR head, installed as
  `io.github.goddammit1.player.debug`.

## Emulator scenarios

### A. First gesture in the lyrics scene

Steps: Settings -> Appearance -> Player layout -> lyrics mode -> drag the repeat
button up by ~36 px.

`main-lyrics-before.png` / `main-lyrics-after-first-drag.png`

- the lyrics field suddenly gets the elevated rounded background;
- the lyrics row title drops from 20 pt to 19 pt and the artist from 16 to 15;
- previous/next icons drop from 28 to 25.76 px and the button loses its stock shape;
- the bottom row stops being one group.

`pr-lyrics-before.png` / `pr-lyrics-after-first-drag.png`

- the transparent lyrics field stays transparent;
- title/artist, prev/next icon and button sizes stay the same;
- only the dragged repeat button leaves the shared pill, which is expected.

### B. First resize of the cover (normal mode)

`main-artwork-first-resize.png` / `pr-artwork-first-resize.png`

Both builds resize the cover, but `main` also drops the transport icon sizes
(28 -> 25.76, play 24 -> 23.04). The PR keeps 28/24 and the stock button frames.
This matches the measured widget-test values below.

## Widget-test evidence

`flutter analyze --no-pub`: no issues.

Targeted PR tests (editor + layout provider): 74 passed.

The PR's three new regression tests fail on `main` (the test file was copied to a
`main` worktree, with `lyrics()` replaced by the old `lyricsFrom(current())`):

- `changing title alignment keeps the original cover frame` — artwork top moved
  by 10.56 dp on main;
- `first lyrics drag retains the panel, nav icons and text styles` — title
  switched from 20 to 19 pt on main;
- `editing artwork keeps the unedited lyrics scene in place` — the lyrics field
  rect changed on main.

All three pass on the PR head. The full suite on the PR head: 1874 passed,
4 skipped, 2 failed. The two failures are a temporary diagnostic test file added
outside the PR; every test shipped in the PR passed.

## Residual first-edit differences (same class, not fixed by this PR)

Measured with a temporary diagnostic test (not part of the PR):

1. Lyrics mini artwork: stock radius is 12 dp
   (`player_lyrics_panel.dart:2045-2053`), the canvas uses the `artworkCard`
   radius 15 dp and adds a shadow (`player_layout_elements.dart:239-248`).
   After the first lyrics gesture: `stock radius=12.0 canvas radius=15.0`.
2. Time labels: stock uses `fontSize: 12` with inherited weight
   (`player_progress_bar.dart:199-217`); the canvas uses
   `playerTimeLabelStyle` with `fontWeight: w500`
   (`player_layout_elements.dart:75-79`). Measured stock weight `null`,
   canvas weight `w500`. This is also present on `main`.
3. Artist text moves down by 0.8 dp after the first title-alignment edit
   (stock top 483.4, canvas top 484.2). Sub-pixel on the emulator, but part of
   the same first-edit geometry difference.

## Not verified

- The new separate-scene switch uses `|1 - 2f|` opacity
  (`player_page.dart:672-724`), so at the exact midpoint both scenes are fully
  transparent. This needs a playing custom layout to judge on a device; it was
  not tested with real playback here.
- Real audio/lyrics content and landscape/desktop rendering were not exercised
  on the emulator; the existing widget tests cover 320/360/430 dp and 200 % text.
