# PR #1 recheck — remaining layout details

- PR: https://github.com/goddammit1/Player/pull/1
- New head: `62677d9` (`db97059`, `62677d9` on top of `48f53fa`)
- Device: `emulator-5554`, Android 11 (API 30) x86_64, 1080x2340, 440 dpi
- Flutter: 3.41.6 (Dart 3.11.4)
- Builds: debug APK from the updated PR head, installed as
  `io.github.goddammit1.player.debug` (split x86_64 APK, because the full debug
  APK did not fit the emulator's /data).

## What the new commits fixed

Compared with `48f53fa`:

1. `usesLyricsArtworkCard` + `playerLyricsArtworkRadius = 12` make the mini
   artwork in the lyrics scene keep the stock 12 dp radius instead of 15.
   `showShadow` removes the shadow that the stock mini artwork does not have.
2. `playerTimeLabelStyle` no longer sets `fontWeight: w500`; the stock progress
   bar and the canvas time labels now share the same effective weight.
3. Large title measurement no longer merges the ambient `DefaultTextStyle` and
   measures the same single line as `PlayerTitleScroller`; this keeps the artist
   row from moving 0.88 dp on the first edit.
4. The lyrics transition now mounts both scenes in a `Stack` and crossfades
   `1 - f` / `f`, instead of showing one scene at `abs(1 - 2f)`.

## Verification

- `flutter analyze --no-pub` — no issues.
- Targeted editor + provider tests — 75 passed.
- Full suite — `1875 passed, 4 skipped`, all tests passed.
- The four new regression tests fail on the previous head `48f53fa` and pass on
  `62677d9`:
  - `first button drag keeps artwork and time labels unchanged` — old head:
    `w400` vs `w500` effective time weight;
  - `changing title alignment keeps the original cover frame` — old head: artist
    top moved by 0.88 dp;
  - `first lyrics drag retains the panel, nav icons and text styles` — old head:
    mini artwork radius 15 instead of 12;
  - `custom player and stock lyrics overlap during playback` — old head: no
    `PlayerLayoutCanvas` at the midpoint / single-scene fade.

Emulator recheck:

- `pr-lyrics-before.png` / `pr-lyrics-after-first-drag.png` — first drag in the
  lyrics scene: transparent field, 12 dp mini artwork without shadow, stable
  title/artist, nav icons and play button.
- `pr-artwork-first-resize.png` — first cover resize: transport icons stay at
  28/24; time labels look the same as before the edit.

## Edge case found in the new helper

`MobilePlayerLayoutSolver.usesLyricsArtworkCard` is true for **any** artworkCard
when the lyrics panel is visible, not only for the 64 dp mini artwork. Probe
result:

```
small lyrics art:            usesCard=true  radius=12.0
large lyrics art (w=1, h=312): usesCard=true  radius=12.0
large art, panel hidden:     usesCard=false radius=15.0
```

So if a user enlarges the artwork in the lyrics scene, it also gets the 12 dp
radius and loses its shadow. That is probably unintended (the change is
described as “mini artwork”), but it is a niche custom-layout case and has no
test. A size check (`h <= 64` / actual frame width) would keep the old 15 dp
card radius for a large artwork.

## Not verified

- The crossfade was checked by the widget test at the exact midpoint and by the
  PR's own Android run with a local WAV. I did not play real audio in this
  emulator session; the recheck used the editor only.
- Focus traversal in the inactive half of the crossfade was not checked; the
  inactive scene is `IgnorePointer` + `ExcludeSemantics`.
