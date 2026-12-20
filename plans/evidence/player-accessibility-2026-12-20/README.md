# Player accessibility smoke check, 2026-12-20

- Isolated Android 12 x86_64 AVD, 1080×2340, 440 dpi, English, standard font scale.
- Debug 4.3.0/4041; Android installed-APK SHA-256 verified as
  2f13808da1aada167bae3bcb550dee737a586cfe727a0f8e6cac948d94fd7133.
- Only a two-track synthetic local playlist was used. No personal data in this AVD.
- Android UIAutomator showed Search and Playlists outside the collapsed player, neither under the full player, and both restored by swipe. Partial and full queue exposed shuffle and queue tracks, not underlying playback/home controls. Queue swipe/scrim and unchanged system Back were observed; resuming the app after Back returned to the open queue.
- Default and a saved test theme had separately tappable and selected semantics. Selecting via touch changed the selected tile, while More opened the separate rename menu without changing selection. Visually the chosen tile had the thicker accent outline and checkmark.
- Repeated the full player, partial queue and its scrim, and More actions with the saved theme and Morphing. The extra actions sheet dismissed with Back and playback controls returned.
- On the final checkout Flutter analysis was clean, 223 targeted and 2,091 full-suite tests passed (4 skipped). Widget-test semantic tap and touch each trigger one theme-selection response.

No monitored fatal, uncaught, overflow or ANR markers in the smoke process.
