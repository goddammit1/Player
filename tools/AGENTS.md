# Tools

- Release builds must go through these scripts. They pass `env.json`, reject `--dart-define*`,
  require an HTTPS non-`workers.dev` `SHARE_BASE_URL`, verify package id/signature, and strip
  `GENIUS_TOKEN`.
- `tools\run.ps1` and `run_windows.ps1` start an interactive `flutter run` that blocks. Do not use
  them in an agent call without a timeout/background; for verification use the non-blocking
  build/install/launch path from the root AGENTS.md.
- `*.sh` must stay LF (`.gitattributes`); CRLF breaks F-Droid/Linux builds with
  `set -euo pipefail`.
- `.ps1` files must stay ASCII-only: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.
- The release tag must match the `pubspec.yaml` version; CI enforces it.
- `build_store_apk.ps1` requires an external Linux AAR and must not fall back to the committed
  Android AAR. Its output is unsigned and staged outside `app-release.apk`.
