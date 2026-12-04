# Новые варианты элементов мобильного плеера — проверка на эмуляторе

Дата: 4 декабря 2026 года.

- Устройство: `emulator-5554`, AVD `Player_API30`, Android 11 (API 30), 1080 × 2340, портрет.
- Сборка: `flutter build apk --debug --dart-define-from-file=env.json`.
- Пакет: `io.github.goddammit1.player.debug`.
- Сценарий: Settings → Appearance → Player layout.

## Что проверено

1. Карточки новых вариантов видны в панели: обложка «In frame», play «Without
   backing» и «Accent square», next «Outlined square» и «Accent square», повтор
   «Icon only», дорожка «Wave» и «Ticks», маркер «Ring» и «Short capsule».
2. Выбранные варианты сразу меняют рисунок на холсте редактора; соседние
   элементы в пользовательской раскладке не сдвигаются. Отмена и повтор
   возвращают вариант.
3. Переход из «Initial» в пользовательскую раскладку после первой правки
   сохраняет вертикальный порядок элементов и разъединяет нижний ряд.
4. «Marker settings» в панели дорожки открывает карточки маркера.
5. Предпросмотр «Paused / Playing / Seeking» показывает новые формы в тех же
   состояниях; пауза масштабирует обложку вместе с рамкой.
6. «Apply» сохраняет раскладку как «My layout»; после перезапуска приложения
   редактор открывает её с прежними вариантами (см.
   `editor-restored-after-restart.png`).
7. В раскрытом плеере на реальном треке одновременно видны: обложка «In frame»,
   play «Without backing», next «Accent square», повтор «Icon only», дорожка
   «Ticks» и маркер «Short capsule» (`player-live-combination.png`).
8. Режим «With lyrics» открывается с тем же каталогом; панель текста, мини-обложка
   и новые формы дорожки/маркера отрисовываются без ошибок
   (`editor-lyrics-mode.png`).
9. Тап по дорожке перемотал 00:34 → 00:55, drag — 00:55 → 02:43; следующая
   кнопка переключила трек; повтор переключился в «Repeat: All» и значок стал
   акцентным.
10. Маркер «Ring» и «Short capsule» видны в покое на всём диапазоне, включая
    крайние положения; обод и капсула остаются внутри зоны дорожки.

## Снимки

| Файл | Что показано |
|---|---|
| `editor-cover-frame.png` | Карточки обложки и «In frame» на холсте. |
| `editor-play-accent.png` | Центральная кнопка «Accent square». |
| `editor-play-bare.png` | Центральная кнопка «Without backing». |
| `editor-next-accent.png` | «Следующий» в виде акцентного квадрата. |
| `editor-repeat-icon-only.png` | Повтор «Icon only». |
| `editor-track-wave.png` | Дорожка «Wave» с маркером-штрихом. |
| `editor-track-ticks.png` | Дорожка «Ticks» с короткой капсулой. |
| `editor-marker-ring.png` | Маркер «Ring» на шкале с рисками. |
| `editor-marker-capsule.png` | Маркер «Short capsule». |
| `editor-preview.png` | Предпросмотр в состоянии «Paused». |
| `player-live-combination.png` | Раскрытый плеер с набором новых вариантов. |
| `editor-restored-after-restart.png` | «My layout» после перезапуска, обложка «In frame». |
| `editor-lyrics-mode.png` | Режим «With lyrics» с тем же каталогом вариантов. |

## Проверки

- `flutter gen-l10n` — обе локали обновлены.
- `flutter analyze --no-pub` — без замечаний.
- `flutter test --no-pub` — 1808 тестов пройдено, 4 пропущены. Повторный полный
  прогон подтвердил результат; один промежуточный прогон дал плавающий сбой в
  `soulseek_settings_connect_test.dart`, этот файл отдельно прошёл.
- Целевые наборы: `player_layout_test.dart`, `mobile_player_layout_provider_test.dart`,
  `mobile_player_editor_test.dart`, `player_layout_canvas_test.dart`.
- `adb logcat -d`: нет `FATAL EXCEPTION`, `E/flutter` или `ANR in`.

## Ограничения проверки

- Приложение использует тёмную тему (`Brightness.dark`), отдельной светлой темы
  нет; контраст проверен на светлой и тёмной обложке, но не на светлом фоне
  страницы.
- Минимальная ширина дорожки и все сочетания «рисунок × форма бегунка»
  покрыты виджет-тестами (`player_layout_canvas_test.dart`), а не отдельными
  кадрами на устройстве.
- TalkBack и клавиатура на устройстве не прогонялись; соответствующие
  семантические проверки остаются в тестах.
