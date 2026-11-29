# Vibra provenance

- **Upstream:** <https://github.com/BayernMuller/vibra>
- **Vendored commit:** `59cfe94a6408c7d5642cc6c617044c3176bf3498`
  (2026-09-01, `v0.1.0-5-g59cfe94`)
- **License:** GPL-3.0 (see `LICENSE`, identical to the upstream file)
- **Integration:** `player_vibra.cpp` in the parent directory; Vibra itself is
  unmodified.

The sources are **vendored in-tree**, not fetched from a branch during the
build. All 19 upstream `.h`/`.cpp` files and the bundled kissfft copy match the
commit above byte-for-byte after line-ending normalization.

When updating Vibra:

1. Check out the desired upstream commit/tag.
2. Copy `include/`, `lib/` and `third-party/kissfft/` over this directory.
3. Update the commit hash above and the Vibra section in
   `THIRD_PARTY_NOTICES.md`.
4. Rebuild `libvibra.so` and run the Android build.
