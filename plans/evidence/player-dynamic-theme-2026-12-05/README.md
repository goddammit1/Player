# Окраска вариантов мобильного плеера

5 декабря 2026 года. `emulator-5554`, `Player_API30`, Android 11, 1080 × 2340 px. Использована установленная debug-сборка на Flutter 3.41.6 с SHA-256 `57CE293FA10D3793B8BE0B20ECE20D7EB8448E6810637F7E0222C17F23E1A67C`.

## Сравнение с исходной раскладкой до исправления

Раскладки `Initial` и `Audit Wave Ring` открыты на треке Test — Legroni при позиции 01:56 и интенсивности 100%. Значения взяты из сплошных участков на кадрах раскрытого плеера.

| Тема | Заливка кнопки воспроизведения, исходная → квадрат | Пройденная шкала, исходная → волна | Бегунок, исходный → кольцо | Кадры |
| --- | --- | --- | --- | --- |
| Classic | `#39A4C6` → `#39A4C6` | `#39A4C6` → `#5EC2E5` | `#39A4C6` → `#F2F2F2` | [Исходная](classic-stock.png) · [Варианты](classic-wave.png) |
| Perceptual | `#1A7886` → `#74C5D4` | `#1A7886` → `#71C2D1` | `#1A7886` → `#EFF5F6` | [Исходная](perceptual-stock.png) · [Варианты](perceptual-wave.png) |
| Blur | `#1A7886` → `#74C5D4` | `#1A7886` → `#71C2D1` | `#1A7886` → `#EFF5F6` | [Исходная](blur-stock.png) · [Варианты](blur-wave.png) |

- Исходная шкала красит пройденную часть и бегунок в `elevatedHi`, остаток берёт полупрозрачный `elevated`. Пользовательская шкала вычисляет свои тона из оттенка `elevatedHi`, а бегунок в покое берёт `textPrimary`. Это заметно у кольца и у короткой капсулы. [Исходная шкала](../../../lib/ui/pages/player/player_progress_bar.dart#L301) · [Палитра вариантов](../../../lib/ui/pages/player/layout/player_layout_track.dart#L517) · [Бегунок](../../../lib/ui/pages/player/layout/player_layout_track.dart#L896)
- «Акцентный квадрат» использует `accent` и тёмный значок цвета `background`. Исходная кнопка использует `elevatedHi` и светлый `textPrimary`. В Classic цвета заливки совпали, в Perceptual и Blur квадрат светлее. [Исходная кнопка](../../../lib/ui/pages/player/player_controls.dart#L340) · [Квадрат](../../../lib/ui/pages/player/layout/player_layout_elements.dart#L691)
- Рамка обложки, плашка названия, обычные кнопки и заливки «Текст», «Очередь», «Ещё» используют один цвет поверхности. На Test в Classic это `#20353C`, в Perceptual и Blur — `#27373B`. В пользовательском режиме с текстом на Seekae активная кнопка «Текст» совпала по цвету с исходной (`#8E7171`), фон компактного поля совпал с подложкой соседних кнопок (`#312B2B`). Текущая строка имеет `#F2F2F2`, соседние строки приглушены. Капсулы времени используют полупрозрачную поверхность (`#2B2626` в проверенной точке). [Исходный текст](classic-stock-lyrics.png) · [Компактный текст](classic-stage2-lyrics.png)
- При смене Test на Seekae и затем на трек без изображения акцентный «Следующий» перешёл с `#39A4C6` на `#8E7171` и затем на `#898D94`. Плашки и кнопки вернулись к серой палитре. [Трек без изображения](classic-stage2-uncolored.png)

`flutter test --no-pub --concurrency=2 --reporter expanded test/core/providers/perceptual_colors_test.dart test/ui/player_layout_canvas_test.dart` прошёл, 76 тестов. В `logcat` за время сравнения нет `FATAL EXCEPTION`, `Unhandled Exception`, `RenderFlex overflow` и `ANR in`.

## Повторное сравнение после исправления

На том же эмуляторе установлена новая сборка `flutter build apk --debug --no-pub --dart-define-from-file=env.json`. SHA-256 APK `B8998BD45D772460F6DDC8DE408E4249384306CCE1BB515A4DA547F63F4C6B50`.

Заново открыты `Initial` и `Audit Wave Ring` на Test — Legroni при позиции 01:56. Скрипт проверил точное равенство RGB в исходном плеере и у заливки квадратов воспроизведения и «Следующий», значков, пройденной волны и обода бегунка.

| Тема | Заливка, пройденная шкала и бегунок | Значки | Варианты после исправления |
| --- | --- | --- | --- |
| Classic | `#39A4C6` | `#F2F2F2` | [Кадр](classic-wave-after.png) |
| Perceptual | `#1A7886` | `#EFF5F6` | [Кадр](perceptual-wave-after.png) |
| Blur | `#1A7886` | `#EFF5F6` | [Кадр](blur-wave-after.png) |

В `Stage 2 check` на том же треке цвет пройденных столбиков формы сигнала и короткой капсулы также совпал с исходным `#1A7886`. После перетаскивания `dumpsys media_session` показал позицию 175 839 мс. [Форма сигнала](perceptual-amplitude-after.png)

В карточке «Акцентный квадрат» и в режиме `Loading` предпросмотра проверены заливка `#1A7886` и светлый значок или индикатор `#EFF5F6`. [Карточка](perceptual-square-card-after.png) · [Индикатор загрузки](perceptual-loading-after.png)

После переключения на трек без обложки в Perceptual квадрат «Следующий» и бегунок-капсула вернулись к `#898D94`. В журнале эмулятора отсутствуют `FATAL EXCEPTION`, `Unhandled Exception`, `RenderFlex overflow` и `ANR in`. [Резервная палитра](perceptual-no-art-after.png)

`flutter analyze --no-pub` прошёл без замечаний. `flutter test --no-pub --concurrency=2 --reporter expanded test/core/providers/perceptual_colors_test.dart test/ui/player_layout_canvas_test.dart test/ui/mobile_player_editor_test.dart` прошёл, 131 тест. Тест тонкой шкалы сверяет заливку и полупрозрачный остаток с пикселями штатного `PlayerSplitTrackPainter` на градиенте и на размытой светлой обложке. Тесты кольца и капсулы проверяют цвет на концах и в середине, а тесты кнопок проверяют заливку, значок и индикатор загрузки.
