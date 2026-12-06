# Зоны кнопок при перетаскивании

Проверено на `Player_API31` (`emulator-5554`, Android 12, 1080 × 2340 px, 440 dpi). Debug APK собран Flutter 3.41.6. Каждая кнопка сначала выделялась, затем перетаскивалась за центр на 56 px вниз. Перед следующим жестом восстанавливалась исходная раскладка.

| Сценарий | Ширина зоны до жеста | Ширина зоны после отпускания |
| --- | ---: | ---: |
| До исправления, обе кнопки в Player | 135 px | 150 px |
| После исправления, обе кнопки в Player | 135 px | 135 px |
| После исправления, обе кнопки в With lyrics | 135 px | 135 px |

Ширина зоны измерена по границам Android UI Automator. В кадрах во время движения отдельно измерен прямой участок верхней границы рамки в Player. До исправления он расширялся со 126 до 141 px у обеих кнопок, после исправления оставался 126 px.

- «Предыдущий»: [во время жеста до исправления](before-previous-moving.png), [после исправления](after-previous-moving.png), [после исправления во вкладке With lyrics](after-lyrics-previous-moving.png).
- «Следующий»: [во время жеста до исправления](before-next-moving.png), [после исправления](after-next-moving.png), [после исправления во вкладке With lyrics](after-lyrics-next-moving.png).

`flutter analyze --no-pub` прошёл без замечаний. `flutter test --no-pub test/ui/mobile_player_editor_test.dart test/ui/player_layout_canvas_test.dart` — 102 теста прошли.
