# Повторная проверка компактного интерфейса

`Player_API31`, Android 12 x86_64, русский интерфейс, `1080×2340` при `wm density 540` и `font_scale 2.0`. Сборка с Flutter `3.41.6` через `flutter build apk --debug --no-pub --target-platform android-arm64,android-x64 --split-per-abi --dart-define-from-file=env.json`.

## Эмулятор

- Старая сборка в альбомной ориентации показывала только начало таймера сна. В `logcat` зарегистрировано `A RenderFlex overflowed by 230 pixels on the bottom` в `sleep_timer_sheet.dart:159`. [Лог](baseline-logcat.txt) · [Скриншот](sleep-timer-landscape-before.png)
- В новой сборке после поворота шторка прокручивается до кнопки «Установить». Нажатие возвращает в настройки трека. [Скриншот](sleep-timer-landscape-after.png)
- В деталях трека в альбомной ориентации прокрутка доходит до строки «Вывод». В портретном режиме редактор метаданных проверен с открытой системной клавиатурой (`mInputShown=true`). [Детали](track-details-landscape.png) · [Редактор](track-editor-keyboard.png)
- История открыта при активном воспроизведении кэшированного трека. В `logcat` после прогона новой сборки 0 совпадений по `RenderFlex overflowed|overflowed by|EXCEPTION CAUGHT BY RENDERING LIBRARY|dependOnInheritedWidgetOfExactType<MotionScope>|FATAL EXCEPTION`.
- Плотность, размер, масштаб шрифта и поворот возвращены к исходным значениям. Эмулятор остановлен.

## Виджет-тесты

- При `320×690` и `690×320`, русском интерфейсе и масштабе `2.0×` проверены таймер сна, детали с неизвестным битрейтом, редактор с клавиатурой и подсказкой из имени файла, папка Soulseek, выбор параметра оформления и диалог бета-обновления. Отдельный тест проверяет появление `WaveBars` при активном воспроизведении.
- `flutter analyze --no-pub` — `No issues found!`.
- `flutter test --no-pub --reporter expanded` — 1931 пройдено, 4 пропущено.

## Установка на PLC110

`adb -s 192.168.1.68:33655 install -r build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk` вернул `Success`. `adb shell am start -W` для `io.github.goddammit1.player.debug/com.player.player.MainActivity` вернул `Status: ok`, `LaunchState: COLD`. `dumpsys` подтвердил `primaryCpuAbi=arm64-v8a`, `versionName=4.2.0` и активную `MainActivity` debug-пакета.
