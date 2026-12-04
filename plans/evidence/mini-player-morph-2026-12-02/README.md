# Мини-плеер → полный плеер, анимация «Морфинг» — логи и фикс (2 декабря 2026)

## Стенд

- Устройство: PLC110, Android 16 (SDK 36), 1080×2378, плотность 560 (override 480), Wi-Fi adb `192.168.1.68:36293`.
- Приложение: `io.github.goddammit1.player.debug`, версия 4.2.0 (2039), debug-сборка.
- Трек в мини-плеере: «исчезаю» — Psychosis.
- Настройка: «Внешний вид» → «Открытие плеера» → «Морфинг».
- Открытие: тап по мини-бару, bounds `[0,2003][1080,2246]`; анимация 420 мс.

## Что снято

Первый проход — до фикса (23:22 и 23:25), второй — после фикса (23:28).

| Файл | Что внутри |
|---|---|
| `before-01-full-logcat.txt` | полный logcat первого открытия (23:22) |
| `before-02-app-logcat.txt` | только строки процесса приложения за второй проход (23:25): 6 строк, события ввода |
| `before-02-full-logcat.txt` | полный logcat второго прохода (23:25) |
| `before-03-yellow-underline.png` | кадр в полёте: жёлтые двойные линии под заголовком и исполнителем |
| `before-04-double-text.png` | кадр ближе к посадке: видны и летящая копия, и заголовок страницы |
| `before-05-underline-crop.png` | увеличенный фрагмент: моноширинный шрифт + жёлтое двойное подчёркивание |
| `after-01-full-logcat.txt` | полный logcat после фикса (23:28) |
| `after-02-flight.png` | кадр морфинга после фикса |
| `after-03-flight-text-crop.png` | увеличенный текст в полёте: Geist, без подчёркивания |

## Логи

- `E/flutter`, `F/flutter`, `I/flutter` — нет ни в одном проходе.
- Исключений, ANR, FATAL, падений нет. В app-only логе только `DynamicFramerate`, `AutofillManager`, `ViewRootImplExtImpl` (обработка тапа).
- В первом полном логе есть системное предупреждение `OplusHecate: ... SurfaceView[...] didn't commit buffer within 3000ms, ownerPid 12280` (23:22:11.600). Оно совпадает с захватом экрана, к исключению приложения не относится; во втором проходе его нет.
- `dumpsys gfxinfo` для Flutter-поверхности кадры не считает (Total frames: 0) — для оценки jank нужен SurfaceFlinger/`flutter run --profile`, здесь не использовался.

## Причина подчёркивания

Летящая копия текста (`textFlight` в `lib/ui/widgets/now_playing_overlay.dart`) не находится под `Material`. В баре `DefaultTextStyle` даёт `Material` внутри `_MiniBar`, а у летящей копии его нет, поэтому `Text` сливается с fallback-стилем `MaterialApp._errorTextStyle`:

```
monospace, decoration: underline, decorationColor: yellow,
decorationStyle: double
```

`_MiniTextLines` задаёт color/size/weight, поэтому красный цвет и 48 px перекрываются, но `fontFamily` и `decoration` наследуются — отсюда моноширинный шрифт и две жёлтые линии.

## Фикс

В `lib/ui/widgets/now_playing_overlay.dart` летящая копия обёрнута в тот же стиль, что даёт `Material` в баре:

```dart
DefaultTextStyle(
  style: Theme.of(context).textTheme.bodyMedium!,
  child: Transform.scale(...),
)
```

Проверка: `flutter build apk --debug`, установка поверх, повторный морфинг. На кадре полёта — Geist, подчёркивания нет; жёлтых пикселей в серии из пяти кадров 0. Сборка: `build/app/outputs/flutter-apk/app-debug.apk`.

## Release-сборка и установка

- Сборка: `.\tools\build_release.ps1 --build-number 4040` (проверки package id, App Links, Mono runtime и подписи прошли).
- APK: `build/app/outputs/flutter-apk/app-release.apk`, 151,6 МБ, `versionName 4.2.0`, `versionCode 4040`.
- SHA-256: `785912735b10f4f71dcf181f5e31a27a3f4687501afe69199d78369542417be6`.
- Сертификат: `42:C1:33:E7:8E:8E:AF:F3:93:11:8B:63:9F:AA:9A:D9:90:0C:FD:E1:0C:72:AE:31:2D:14:09:C6:44:78:EE:08`.
- На телефоне стояла release-сборка `4.2.0+4039`; для обновления поверх без удаления данных взят `4040`.
- Установка: `.\tools\install_release.ps1` — `Success`, `lastUpdateTime 2026-12-02 23:35:25`. Плейлисты и очередь сохранились, приложение запускается, морфинг открывается.
