# AGENTS.md

Reply to the user in Russian. Keep code, commands, identifiers and file paths in English.

## Project
- Player: multi-source music player, Flutter. Android is the primary target; Windows and iOS also build.
- Toolchain: use the Flutter version pinned in `.github/workflows/release.yml`; check `flutter --version` before builds. Local shell: Windows PowerShell 5.1.
- Entry point: `lib/main.dart`. Overview: `README.md` (when it disagrees with the code, the code wins); lyrics: `docs/lyrics-context/`; backlog: `plans/open_tasks.md`.
- Code layout: `lib/core` (DB, repositories, playback, lyrics, network, providers), `lib/sources` (`TrackSource` implementations and registry), `lib/search`, `lib/ui` (mobile pages/widgets, `lib/ui/desktop`), `lib/models`.
- Playback split: mobile `PlayerService` (audio_service + just_audio); desktop `DesktopPlayerService` (media_kit / libmpv). Factory: `lib/core/platform/player_service_factory.dart`.
- Local config: `env.json` (copy `env.json.example`; ignored). Supplies `SHARE_BASE_URL` and an optional dev-only `GENIUS_TOKEN`.
- Setup: `flutter pub get`
- Analyze: `flutter analyze --no-pub`
- Tests: `flutter test --no-pub` (full suite, can take a while); targeted: `flutter test --no-pub test/path_test.dart`. `live` tests need network and are skipped by default.
- Device id: `adb devices -l`; with one device use its serial, with several ask the user which one. The usual test device is PLC110; confirm its serial first.
- Interactive run (blocks): `tools\run.ps1 -d <device-id>`; Windows: `tools\run_windows.ps1`. Do not use it in an agent call without a timeout or background.
- Non-blocking run for agent verification:
  `flutter build apk --debug --dart-define-from-file=env.json`
  `adb -s <device-id> install -r build\app\outputs\flutter-apk\app-debug.apk`
  `adb -s <device-id> shell am start -n io.github.goddammit1.player.debug/com.player.player.MainActivity`
  Fallback: `adb -s <device-id> shell monkey -p io.github.goddammit1.player.debug -c android.intent.category.LAUNCHER 1`
- Package ids: debug `io.github.goddammit1.player.debug`; release `io.github.goddammit1.player`. They can coexist; target the right one in adb commands.
- Device logs: `adb -s <device-id> logcat -c`, reproduce, save the full `adb -s <device-id> logcat -d -v threadtime`; inspect `flutter`, `FATAL EXCEPTION`, `ANR`, `E/`. Do not paste a 20 MB log into chat.
- Screenshot: `adb -s <device-id> shell screencap -p /sdcard/screen.png`; `adb -s <device-id> pull /sdcard/screen.png <local-path>`; `adb -s <device-id> shell rm /sdcard/screen.png`. PowerShell 5.1 `>` corrupts PNGs, so always pull.
- In-app diagnostics: Settings → About → Diagnostic logs; ask for this report when adb is unavailable.
- Release builds: `tools\build_release.ps1` (signed APK), `tools\build_windows.ps1 [-Zip]`, `tools\build_store_apk.ps1 -SoulseekAar <path>` (unsigned store). Never raw `flutter build` for a release; details in `tools/AGENTS.md`.
- Share server: separate Cloudflare Worker in `share-server/`; see `share-server/AGENTS.md` for tests and contract.

## Subtree instructions
Automatic loading follows the path from the repo root to the current folder; it does not load every
subtree. Before working in these directories, read the local AGENTS.md (required, not a hint). If a
task spans several subtrees, read each. Local files add or override the rules for that subtree; if
they conflict, the local rule wins.
- `android/AGENTS.md` — applicationId vs namespace, signing, App Links.
- `soulseek-wrapper/AGENTS.md` — .NET/AAR rebuild, GPL notices.
- `third_party/AGENTS.md` — vendored packages (`audio_waveforms`).
- `share-server/AGENTS.md` — Worker tests and client contract.
- `tools/AGENTS.md` — release scripts, LF/ASCII rules, non-blocking run.
- `lib/AGENTS.md` — startup order, Riverpod, Windows data paths.
- `lib/l10n/AGENTS.md` — generated localization.
- `plans/AGENTS.md` — evidence policy and what to commit.

## Core principle
A task is finished when the user's real problem is solved and you have evidence for it,
not when the requested edit has been made. The user's description is a symptom report,
not a diagnosis. Their guess about the cause or location may be wrong.

## Definition of done
A task is done only when all of these are true:
- the root cause is named with evidence (file:line, log line, test failure, screenshot); for non-bug tasks, the acceptance condition is stated;
- the smallest fix is in place;
- the checks selected in section 5 pass;
- the original scenario or acceptance check was run again and passes;
- the final report contains that verification evidence.

If a required check cannot be performed from here (no device, no signing key, no network, or a manual tap sequence), do not mark the task done. Tell the user exactly what is blocked, what you already tried, and the concrete command or action they must run or check. A blocked task stays open. Do not ask the user to do something you can do yourself; hand off only what truly needs a human.

## 1. Understand before changing anything
- Restate the actual goal: what should be true afterwards that is not true now?
- Confirm the problem exists as described. Reproduce it, or find it in logs, tests, or the code itself. If you cannot confirm it, say so and do not change code "just in case".
- Check the working tree first: `git status --short` and `git diff`. Uncommitted files may be the user's work; do not revert, overwrite or commit them.
- Gather evidence first: logs, `flutter analyze` output, failing tests, `git log`/`git diff`, the running app. Check the log/evidence locations above before asking the user.
- Name the root cause explicitly (file:line, mechanism) and quote the evidence
  (error line, stack frame, measured value) before you edit.
- If several causes are plausible, say which one the evidence supports and what would rule out the others.

## 2. Look around the change
- Find every place that uses or duplicates the code you are about to change
  (`grep`/search for callers, similar widgets, shared helpers).
- Consider only the neighboring scenarios the change can touch: other screens using the same
  component, the affected screen sizes/text scales, themes, empty/loading/error states, other
  media sources, lifecycle events.
- If the same defect exists elsewhere, fix it when it is the same root cause and a small change;
  otherwise report it without fixing.

## 3. Keep the change proportionate
- Make the smallest change that fixes the root cause. Do not alter visual design, behavior,
  public interfaces, or dependencies unless the task asks for it.
- Do not refactor, rename or reformat unrelated code. Mention unrelated problems you notice
  in the final report instead.
- Do not add new abstractions, layers, or test infrastructure for a small fix.
- Remove code you made obsolete. Do not leave debug prints, commented-out code,
  or half-disabled old paths.
- Do not commit, push, tag, or bump the version unless the task asks for it.

## 4. Ask or proceed
- If the request is ambiguous in a way that changes what you would build, or the change is
  destructive or irreversible, ask one specific question before acting.
- Otherwise proceed, and state the assumptions you made in the report.
- When the user says "analyze", "look at", or "plan" and does not ask to fix or implement,
  do not edit code; report findings first. "Look at and fix" is a fix request.

## 5. Verify proportionally
Before saying a task is done, perform the checks the change actually needs:
- Docs/text: proofread and check paths/links; no app run.
- Dart logic: `flutter analyze --no-pub` + targeted test. Run the full suite only for shared code,
  broad refactors or release work.
- UI/layout: the affected widget/golden test; add a device screenshot only for device-specific
  rendering. Check the sizes/text scales/orientations the change can affect. The full
  320/360/430 dp + 200 % text + landscape matrix is for layout rewrites, not one-line fixes.
- Runtime/device bug: reproduce before/after with logcat + screenshot.
- Shared/platform code: check mobile and desktop only when the change is platform-dependent.
- ARB: `flutter gen-l10n` + both locales. `share-server` API: run its tests and typecheck.
- For a UI scenario that needs a screen without a deep link/script, do not guess tap coordinates:
  ask the user to open the screen and wait. Playlist entry points are `playerapp://p/<id>` and
  `https://<host>/p/<id>`.
- If a check fails, separate your regression from pre-existing failures. If a check cannot be
  performed, follow Definition of done.
- Save logs/screenshots in `plans/evidence/...` only for runtime/UI/device work; otherwise the
  test/analyze result in the report is enough.

## 6. When a fix does not work
- If verification fails, revert only your own changes (the files/hunks you touched); do not discard
  other uncommitted work in the tree. Return to section 1 with the new evidence.
- Never weaken, delete, or rewrite a test just to get a green run. If the test itself is wrong,
  explain why and change it deliberately.
- After two failed attempts, stop and report: what you tried, what the evidence showed,
  what you think the cause is now, and what you need from the user.

## 7. Final report
Use this order, short and factual:
1. Root cause (with the evidence: file:line, log line, test failure).
2. What changed (files, one line each).
3. How it was verified (exact commands, results, logs/screenshots checked).
4. Not verified, assumptions, and related issues noticed but not fixed.

Never write "fixed" or "done" without item 3. Never claim a check passed that you did not run.
If the task is blocked, see Definition of done.

## Repo invariants
- Do not add `build/`, `coverage/`, `env.json`, `android/key.properties`, keystores or new full
  device logs to git.
- `analysis_options.yaml` intentionally ignores `experimental_member_use` for just_audio's
  `LockCachingAudioSource`; do not remove the feature to silence it.
