# Plans and evidence

- `open_tasks.md` is the current backlog; detailed plans live in this directory.
- Evidence packs (`plans/evidence/<task>-<date>/`) are for runtime/UI/device bugs. Include a short
  README (device, build, scenario, result), a log excerpt and/or screenshot.
- Do not commit full logcat/screen recordings or other large dumps. New ones are covered by
  `.gitignore`; existing tracked files are historical. Commit only the README, short excerpts and
  small screenshots; keep full logs/recordings local.
- For docs/logic-only changes, test/analyze output in the final report is enough; no evidence pack
  is required.
