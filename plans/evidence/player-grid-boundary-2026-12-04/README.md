# Перетаскивание элементов во всю ширину

4 декабря 2026 года. Android Emulator Player_API31, serial emulator-5554, 1080 × 2340 px, 440 dpi. Debug 4.2.0+2039 собран на Flutter 3.41.6. SHA-256 APK — D51889A2DEEF3005D42B118F48691FB0BF71E7A0E1E8A87803C6FFC1F93AC527.

На раскладке Initial рамки обложки и дорожки занимали диапазон x=58–890 px. После начала жеста подавал вертикальное смещение на 19 px и одновременно боковое смещение на 18 px.

| Жест | До правки | После правки |
| --- | --- | --- |
| Дорожка вверх | Outside the layout, верх рамки остался на y=1802 px. [Кадр](before-track.png) | Верх рамки переместился на y=1785 px, затем на соседнюю линию y=1766 px при повторе жеста. [Первый жест](after-track.png), [одна клетка](track-one-cell.png) |
| Обложка вниз | Outside the layout, верх рамки остался на y=482 px. [Кадр](before-cover.png) | Верх рамки переместился на y=492 px, затем на соседнюю линию y=511 px при повторе жеста. [Первый жест](after-cover.png), [одна клетка](cover-one-cell.png) |
| Обложка выше верхней границы | | Правильное сообщение Outside the layout и возврат на y=492 px после отпускания. [Кадр](outside-top.png) |

Дорожка и обложка сохранили диапазон x=58–890 px. Координаты после отпускания проверены Android UI Automator.

## Проверки

- `flutter test --no-pub test/ui/mobile_player_editor_test.dart test/ui/player_layout_canvas_test.dart --reporter expanded` — оба новых сценария воспроизводили отказ до правки, после неё прошли все 86 тестов.
- `flutter analyze --no-pub` — без замечаний.
- `flutter build apk --debug --no-pub --dart-define-from-file=env.json` — APK собран и установлен через `adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk`.
