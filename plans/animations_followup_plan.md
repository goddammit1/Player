# План: оставшиеся замечания по анимациям

> **Срез:** 3 декабря 2026 года, рабочее дерево `D:\Player`, ветка `main`.
> **Область:** `lib/ui/**`, анимации, haptics, стоимость перестроений.
> **Основа:** code review анимаций. Первые два приоритетных пункта уже исправлены; здесь — только оставшиеся.
> **Цель:** закрыть оставшиеся замечания, не меняя поведение сверх заявленного. Новых продуктовых фич нет.

## 1. Уже сделано

| Пункт | Файлы | Что изменено |
|---|---|---|
| Прогресс мини-бара | `lib/ui/widgets/now_playing_overlay.dart` (`_ProgressFill`) | `_ProgressFill` стал `StatefulWidget`; `positionStream.throttleTime(100)` и `durationStream` создаются один раз и пересоздаются только при смене плеера. Последние позиция/длительность отдаются как `initialData`, поэтому на кадре морфа полоска не мигает нулём. |
| Кэш `Listenable.merge` | `lib/ui/pages/player/player_controls.dart`, `player_bottom_actions.dart`, `player_lyrics_panel.dart` | `merge` контроллеров нажатия, фаз кнопок и репаинта строки живёт в `State` и не пересоздаётся на каждом кадре. |
| Эквалайзер | `lib/ui/widgets/wave_bars.dart` | `WaveBars` переведён на один `CustomPaint` с `repaint: controller`; добавлен обязательный `playing`. На паузе тикер останавливается, полосы замирают. |
| Проброс `playing` | `history_page.dart`, `downloads_page.dart`, `playlist_page.dart` | Во всех трёх местах использования `WaveBars` передаётся состояние воспроизведения; в history/downloads добавлен `_isPlayingProvider`. |

**Проверка уже сделанного:** `flutter analyze --no-pub` — только 3 исходных info про deprecated `onReorder`; целевые тесты — 43/43. Полный прогон: 1462 прошли, 7 упали; падения в `cache_page_test`/`soulseek_*` воспроизводятся без этих правок и связаны с уже существующими изменениями `appearance_provider.dart` (чтение настроек из закрытой БД). Эти 7 падений не относятся к плану.

---

## 2. Сводная матрица оставшихся задач

| ID | Приоритет | Блок | Задача | Ключевые файлы |
|---|:---:|---|---|---|
| **ANIM-01** | **P0** | Motion-слой | Ввести `MotionScope`, токены длительностей и единый `reduce motion` | `lib/ui/effects/motion.dart` *(новое)*, `lib/main.dart` |
| **ANIM-02** | **P0** | Скорость | Провести скорость через плеер, оверлей и шторки | `player_page.dart`, `now_playing_overlay.dart`, `player_controls.dart`, `player_bottom_actions.dart`, `queue_sheet.dart`, `sleep_timer_sheet.dart` |
| **ANIM-03** | **P1** | Скорость | Механическая миграция остальных визуальных длительностей в `lib/ui` | `home_page.dart`, `settings_page.dart`, `about_page.dart`, `backup_page.dart`, `appearance_page.dart`, `animations_page.dart`, `soulseek_settings_page.dart`, `playlist_page.dart`, `desktop/**` |
| **ANIM-04** | **P1** | Haptics | Передать `ref` в 4 вызова `HapticHelper` и убрать гонку `_ensureChecked` | `soulseek_settings_page.dart`, `lib/core/platform/haptic_helper.dart` |
| **ANIM-05** | **P1** | Производительность | Не пересобирать `PlayerContent` каждый кадр морфа | `lib/ui/widgets/now_playing_overlay.dart`, `lib/ui/pages/player_page.dart`, `lib/ui/pages/player/player_lyrics_panel.dart` |
| **ANIM-06** | **P1** | Производительность | Не пересобирать всю страницу плеера на тике `_lyricsAnim` | `lib/ui/pages/player_page.dart` |
| **ANIM-07** | **P1** | Производительность | Не пересобирать `_QueueBody`/`_QueueList` каждый кадр драга | `lib/ui/widgets/queue_sheet.dart` |
| **ANIM-08** | **P2** | Консистентность | Заменить 8 копий page entrance одним `PageEntrance` + reduce motion | `home_page.dart`, `settings_page.dart`, `playlist_page.dart`, `about_page.dart`, `backup_page.dart`, `appearance_page.dart`, `animations_page.dart`, `soulseek_settings_page.dart` |
| **ANIM-09** | **P2** | Полировка | 50 мс thumb прогресс-бара и лишнее сравнение в `shouldRepaint` | `lib/ui/pages/player/player_progress_bar.dart` |
| **ANIM-10** | **P2** | Полировка | `elasticOut` 500 мс в sleep timer и reduce motion | `lib/ui/widgets/sleep_timer_sheet.dart` |
| **ANIM-11** | **P2** | Полировка | Marquee заголовка без reduce motion | `lib/ui/pages/player/player_title_scroller.dart` |
| **ANIM-12** | **P2** | Haptics | Вынести cadence seek-драга в тестируемый gate | `lib/ui/pages/player/player_progress_bar.dart` *(новый `seek_haptic_gate.dart`)* |
| **ANIM-13** | **P3** | Полировка | Опционально: crossfade фона 1000 мс и reduce motion для loudness gradient | `player_background.dart`, `player_loudness_gradient.dart` |

**Порядок выполнения:** ANIM-01 → ANIM-02 → ANIM-03; ANIM-04 независим; ANIM-05/06/07 можно делать параллельно после ANIM-01; ANIM-08 зависит от ANIM-01; ANIM-09–13 независимы. ANIM-13 — последним, если останется время.

---

## 3. Общие правила

1. **Скорость — только для визуальных анимаций.** `Motion.duration(...)` применяется к `AnimationController`, `Animated*`, `TweenAnimationBuilder`, `animateTo`, `AnimatedSwitcher`, `PageRouteBuilder`, marquee. Не применять к `Timer`, debounce, cooldown, сетевым опросам, задержкам анализа звука, срокам показа snackbar.
2. **`reduce motion` — единая точка.** Все декоративные анимации проверяют `Motion.reduced(context)` или получают `Duration.zero` из `Motion.duration`. Уже существующие проверки в `glass_pressable.dart`, `glass_scroll_item.dart`, `play_pause_icon.dart` не удалять.
3. **Тесты без `MotionScope`.** `Motion.duration` при отсутствии scope возвращает базовую длительность (или `Duration.zero` при `MediaQuery.disableAnimations`), поэтому старые widget-тесты не должны сломаться. Новые тесты оборачивают виджет в `MotionScope` явно.
4. **Не трогать чужие незакоммиченные правки.** В рабочем дереве уже есть крупные изменения (`appearance_provider.dart`, `glass_pressable.dart`, страницы). Правки плана делать поверх, не откатывать и не переформатировать соседний код.
5. **Строки могут смещаться.** В задачах указаны имена символов и якоря; при расхождении искать по имени класса/поля, а не только по номеру строки.

---

## 4. Задачи

### ANIM-01. `Motion`-слой: токены, `MotionScope`, reduce motion (P0)

**Проблема.** `animationSpeedProvider` читается только в `glass_pressable.dart:107`, а комментарий `animations_page.dart:9` называет скорость глобальной. `disableAnimations` разбросан по трём файлам. Любая новая анимация снова получает хардкод длительности и не знает ни о скорости, ни о reduce motion.

**Файлы.**
- Новый `lib/ui/effects/motion.dart`.
- `lib/main.dart` — вставка `MotionScope` в `MaterialApp.builder`.
- Новый `test/ui/motion_test.dart`.

**Что сделать.**

1. Создать `lib/ui/effects/motion.dart`:

```dart
import 'package:flutter/material.dart';

/// Именованные длительности визуальных анимаций.
/// Значения подобраны по текущим ролям, а не «на глаз».
abstract final class MotionDurations {
  static const progressThumb = Duration(milliseconds: 50);
  static const pressDelay = Duration(milliseconds: 70);
  static const micro = Duration(milliseconds: 80);
  static const press = Duration(milliseconds: 110);
  static const quick = Duration(milliseconds: 160);
  static const standard = Duration(milliseconds: 200);
  static const medium = Duration(milliseconds: 250);
  static const page = Duration(milliseconds: 300);
  static const panel = Duration(milliseconds: 320);
  static const playPause = Duration(milliseconds: 360);
  static const long = Duration(milliseconds: 400);
  static const morph = Duration(milliseconds: 420);
  static const sheet = Duration(milliseconds: 500);
  static const equalizer = Duration(milliseconds: 900);
  static const crossFade = Duration(milliseconds: 1000);
}

/// Наследуемый слой: множитель скорости и системный reduce motion.
/// Ставится один раз в MaterialApp.builder, поэтому доступен всем маршрутам.
class MotionScope extends InheritedWidget {
  const MotionScope({
    super.key,
    required this.speed,
    required this.reduceMotion,
    required super.child,
  });

  /// Множитель AnimationSpeed: 0.7 / 1.0 / 1.5.
  final double speed;
  final bool reduceMotion;

  static MotionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MotionScope>();

  Duration duration(Duration base) {
    if (reduceMotion) return Duration.zero;
    if (speed == 1.0) return base;
    return Duration(
      microseconds: (base.inMicroseconds * speed).round(),
    );
  }

  @override
  bool updateShouldNotify(MotionScope oldWidget) =>
      speed != oldWidget.speed || reduceMotion != oldWidget.reduceMotion;
}

/// Доступ к motion-настройкам без Riverpod.
abstract final class Motion {
  static bool reduced(BuildContext context) {
    final scope = MotionScope.maybeOf(context);
    if (scope != null) return scope.reduceMotion;
    return MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  }

  static double speedOf(BuildContext context) =>
      MotionScope.maybeOf(context)?.speed ?? 1.0;

  static Duration duration(BuildContext context, Duration base) {
    final scope = MotionScope.maybeOf(context);
    if (scope != null) return scope.duration(base);
    return reduced(context) ? Duration.zero : base;
  }
}
```

2. В `lib/main.dart` в `PlayerApp.build` получить множитель:

```dart
final animationSpeed = ref.watch(animationSpeedProvider);
```

В `MaterialApp.builder` обернуть child **до** `DesktopFrame`/`ScrollVelocityScope`:

```dart
builder: (context, child) {
  final reduceMotion =
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  final content = child ?? const SizedBox.shrink();
  return MotionScope(
    speed: animationSpeed.multiplier,
    reduceMotion: reduceMotion,
    child: isDesktop
        ? DesktopFrame(child: content)
        : ScrollVelocityScope(child: content),
  );
},
```

`MotionScope` должен быть внутри `MaterialApp` (там уже есть `MediaQuery`) и снаружи `DesktopFrame`, чтобы его видели и страницы, и десктопная панель.

3. Не менять `glass_pressable.dart`: он уже применяет скорость к своей пружине. После ANIM-02/03 он останется одним из потребителей `animationSpeedProvider`; это нормально.

4. Тест `test/ui/motion_test.dart`:
   - без scope `Motion.duration(context, base) == base`;
   - `MotionScope(speed: 0.5)` даёт половину;
   - `MotionScope(reduceMotion: true)` даёт `Duration.zero`;
   - `Motion.reduced(context)` уважает `MediaQueryData(disableAnimations: true)`.

**Критерии приёмки.**
- [ ] `MotionScope` доступен на всех маршрутах, включая десктопную панель.
- [ ] `Motion.duration` покрыт unit-тестами.
- [ ] `flutter analyze --no-pub` без новых замечаний.
- [ ] В `animations_page.dart` комментарий про «глобальный множитель» соответствует поведению после ANIM-02/03.

---

### ANIM-02. Глобальная скорость в плеере, оверлее и шторках (P0)

**Проблема.** При выключенном `tap animation` настройка `Animation speed` не влияет ни на что, кроме `GlassPressable`. Пользователь меняет Fast/Normal/Smooth и не видит разницы в морфе плеера, lyrics, шторке очереди, page entrance.

**Файлы и текущие длительности.**
- `lib/ui/pages/player_page.dart`: `_lyricsDuration` 300, `_artworkScaleDuration` 400.
- `lib/ui/widgets/now_playing_overlay.dart`: `_fadeDuration` 320, `_morphDuration` 420.
- `lib/ui/pages/player/player_controls.dart`: 500, 200, 100, 450, 80.
- `lib/ui/pages/player/player_bottom_actions.dart`: 200, 100, 450, 80.
- `lib/ui/pages/player/player_progress_bar.dart`: 50.
- `lib/ui/pages/player/player_background.dart`: 1000, 300.
- `lib/ui/pages/player/play_pause_icon.dart`: 360 по умолчанию.
- `lib/ui/widgets/queue_sheet.dart`: 500, 280, 240, 220, 300, 200 (movement/resize).
- `lib/ui/widgets/sleep_timer_sheet.dart`: 500.
- `lib/ui/widgets/track_settings_sheet.dart`: 50.
- `lib/ui/pages/player/player_lyrics_panel.dart`: 200 (scroll follow).
- `lib/ui/effects/glass_pressable.dart`: 110/420/140 — оставить локальную пружину, но значения взять из токенов.
- `lib/ui/pages/player/player_title_scroller.dart`: 400/400.
- `lib/ui/widgets/wave_bars.dart`: 900 — это ambient-цикл; скорость к нему применять не обязательно, но длительность вынести в токен.

**Что сделать.**

1. Заменить `static const Duration ... = Duration(milliseconds: N)` на `MotionDurations.*` там, где роль совпадает. Для несовпадающих значений добавить новый токен, а не подгонять под ближайший.
2. Для `Animated*`, `TweenAnimationBuilder`, `AnimatedSwitcher`, `animateTo` в `build` использовать:

```dart
duration: Motion.duration(context, MotionDurations.page),
```

3. Для `AnimationController`, созданных в `initState`, обновлять длительность в `didChangeDependencies`:

```dart
@override
void didChangeDependencies() {
  super.didChangeDependencies();
  _controller.duration = Motion.duration(context, MotionDurations.morph);
}
```

Это нужно, чтобы смена Fast/Normal/Smooth подхватывалась без пересоздания страницы.

4. `NowPlayingOverlay._expand/_collapse`:

```dart
final base = morphing ? MotionDurations.morph : MotionDurations.panel;
_ctrl.duration = Motion.duration(context, base);
```

5. `QueueSheetController` принимает функцию масштабирования, потому что он не виджет:

```dart
class QueueSheetController extends ChangeNotifier {
  QueueSheetController({required this.vsync, this.scaleDuration = _identity});
  Duration Function(Duration) scaleDuration;
  static Duration _identity(Duration d) => d;

  void openPart() => _anim.animateTo(
    partPosition,
    duration: scaleDuration(const Duration(milliseconds: 280)),
    curve: Curves.easeOutCubic,
  );
  // аналогично openFull/close
}
```

В `_PlayerContentState.didChangeDependencies`:

```dart
_queueCtrl.scaleDuration = (d) => Motion.duration(context, d);
```

6. `PlayPauseIcon` получает `duration` снаружи; в `PlayerContent`/месте вызова передавать `Motion.duration(context, MotionDurations.playPause)`. Внутри `PlayPauseIcon` оставить существующую проверку `disableAnimations`.

7. `GlassPressable` перевести константы `70/110/420/140` на `MotionDurations` (press/release/tapPulse/micro). Локальный `speed` оставить: он применяется к пружинной физике.

**Критерии приёмки.**
- [ ] При `tap animation = false` переключение Fast/Normal/Smooth заметно меняет скорость морфа, lyrics, шторки очереди и page entrance.
- [ ] При `reduce motion` эти анимации не играют (переход сразу в конечное состояние).
- [ ] `flutter analyze --no-pub` без новых замечаний.
- [ ] Целевые тесты `glass_pressable_test.dart`, `play_pause_icon_test.dart`, `player_lyrics_test.dart`, `playlist_reorder_test.dart` проходят.

---

### ANIM-03. Миграция остальных визуальных длительностей (P1)

**Проблема.** В `lib/ui` больше 100 литералов `Duration(milliseconds: ...)` и 25 разных значений. Часть из них — логические таймеры, часть — анимации. Без миграции ANIM-02 закрывает только плеер, а «глобальная скорость» остаётся частичной.

**Файлы (кроме перечисленных в ANIM-02).**
- Страницы: `home_page.dart`, `settings_page.dart`, `about_page.dart`, `backup_page.dart`, `appearance_page.dart`, `animations_page.dart`, `soulseek_settings_page.dart`, `playlist_page.dart`, `downloads_page.dart`, `search_page.dart`, `search_history_page.dart`, `licenses_page.dart`.
- Шторки/виджеты: `add_to_playlist_sheet.dart`, `snack.dart`, `update_dialog.dart`, `artwork.dart`, `app_dialogs.dart`, `reorderable_playlist_card.dart`.
- Десктоп: `desktop_home_page.dart`, `desktop_player_bar.dart`, `desktop_queue_panel.dart`, `desktop_top_bar.dart`, `desktop_shell.dart`, `track_context_menu.dart`.

**Что сделать.**

1. Пройти по каждому файлу и разделить длительности на две группы:
   - **визуальная анимация** — заменить на `MotionDurations.*` + `Motion.duration(context, ...)`;
   - **логика** — оставить как есть и, если неочевидно, добавить комментарий `// not a motion duration`.
2. К логике относятся, в частности: debounce сохранения настроек Soulseek (`500`), `Timer` обновления источников, cooldown haptics, окна синхронизации lyrics, время показа snackbar, задержки `Future.delayed` в тестах и логике.
3. Не менять `scrollEntranceSpeedProvider` и `GlassScrollItem`: у scroll entrance своя настройка скорости.
4. После миграции проверить:

```bash
rg -n "duration:\s*(const\s+)?Duration\(milliseconds:" lib/ui
```

В выводе должны остаться только `lib/ui/effects/motion.dart` и явно помеченные логические таймеры. Если остаётся анимация — добавить токен.

**Критерии приёмки.**
- [ ] Все визуальные длительности в `lib/ui` берутся из `MotionDurations`/`Motion.duration`.
- [ ] Логические таймеры не замедляются настройкой скорости.
- [ ] `rg` выше не находит незакомментированных анимационных литералов.
- [ ] `flutter analyze --no-pub` без новых замечаний.

---

### ANIM-04. `HapticHelper`: `ref` в Soulseek и гонка `_ensureChecked` (P1)

**Проблема.**
- В `soulseek_settings_page.dart` четыре вызова без `ref`: `HapticHelper.microTick()` в `_StepSlider` (около 1744, 1759) и `_WheelPicker` (2016, 2028). Поэтому переключатель вибрации в настройках для них не работает.
- В `lib/core/platform/haptic_helper.dart` `_ensureChecked()` вызывает `initialize()` без общего future: два одновременных вызова могут параллельно дёрнуть `Vibration.hasVibrator()`/`hasAmplitudeControl()`.

**Что сделать.**

1. Сделать инициализацию идемпотентной:

```dart
static Future<void>? _initializing;

static Future<void> initialize() {
  if (_checked) return Future<void>.value();
  return _initializing ??= _doInitialize().whenComplete(() {
    _initializing = null;
  });
}

static Future<void> _doInitialize() async {
  // текущее тело initialize(), без раннего return по _checked
}

static Future<void> _ensureChecked() => initialize();

static void reset() {
  _checked = false;
  _initializing = null;
  _hasVibrator = false;
  _hasAmplitude = false;
}
```

Проверить, что на десктопе `_doInitialize` сразу ставит `_checked = true` и не трогает плагин.

2. `_StepSlider` в `soulseek_settings_page.dart` — `StatelessWidget` → `ConsumerWidget`:

```dart
class _StepSlider extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ...
    HapticHelper.microTick(ref: ref);
  }
}
```

3. `_KeyStepper` — `StatefulWidget` → `ConsumerStatefulWidget`, `State` → `ConsumerState`; в методах использовать поле `ref`.
4. `_WheelPicker` — аналогично `ConsumerStatefulWidget`/`ConsumerState`.
5. Проверить, что других вызовов без `ref` нет:

```bash
rg -n "HapticHelper\.\w+\(\)" lib
```

**Критерии приёмки.**
- [ ] В `lib` нет вызовов `HapticHelper.*()` без `ref` (кроме случаев, где вибрация сознательно разрешена всегда; таких быть не должно).
- [ ] При выключенной вибрации изменение ключей/колеса в Soulseek не вибрирует.
- [ ] `initialize()` можно вызвать дважды параллельно без двойной инициализации.
- [ ] `flutter test test/ui/soulseek_settings_connect_test.dart test/ui/soulseek_settings_timeout_test.dart` проходит.

---

### ANIM-05. `NowPlayingOverlay`: не пересобирать `PlayerContent` каждый кадр морфа (P1)

**Проблема.** `AnimatedBuilder` в `now_playing_overlay.dart` (около 163) оборачивает весь оверлей. В морф-ветке `PlayerContent` создаётся заново на каждом кадре (около 206 и 490), хотя от `t` зависят только `active`, `artworkHidden` и `flightT`. Это пересобирает тяжёлое поддерево плеера 60 раз в секунду.

**Файлы.**
- `lib/ui/widgets/now_playing_overlay.dart`.
- `lib/ui/pages/player_page.dart` (`PlayerContent`, `flightT`).
- `lib/ui/pages/player/player_lyrics_panel.dart` (`PlayerLyricsTrackRow.textOpacity`).

**Что сделать.**

1. В `PlayerContent` заменить `double flightT` на `ValueListenable<double>? flight` (подойдёт сам `AnimationController`, он реализует `ValueListenable<double>`). Сделать параметр необязательным, чтобы `PlayerContent()` на странице плеера и существующие тесты продолжали работать; `null` означает «полёт не идёт» и эквивалентен `t = 1`. Оставить `artworkHidden` и `active` обычными `bool`: они меняются только в начале и конце полёта.
2. В `PlayerLyricsTrackRow` (`lib/ui/pages/player/player_lyrics_panel.dart`) заменить `double textOpacity` на `ValueListenable<double>? flight` и добавить `bool artworkHidden = false`; внутри обернуть только текстовый блок. Для формулы понадобится импорт `player_morph.dart` (`MorphTextFlight`):

```dart
ValueListenableBuilder<double>(
  valueListenable: flight ?? const AlwaysStoppedAnimation<double>(1),
  builder: (context, t, child) {
    final opacity = artworkHidden
        ? ((t - MorphTextFlight.fadeStart) /
                  (MorphTextFlight.fadeEnd - MorphTextFlight.fadeStart))
              .clamp(0.0, 1.0)
        : 1.0;
    return Opacity(opacity: opacity, child: child);
  },
  child: textWidget,
)
```

`artworkHidden` меняется только на границах полёта, поэтому его можно оставить обычным `bool`: `PlayerContent` пересобирается на этих двух границах, а не каждый кадр. Существующий тест `PlayerLyricsTrackRow` не передаёт `flight`/`artworkHidden` — значения по умолчанию должны сохранить прежнее поведение (`opacity == 1`).

В `player_page.dart` убрать вычисление `rowTextOpacity` из `_buildLyricsStage` и передавать в `PlayerLyricsTrackRow`:

```dart
flight: widget.flight,
artworkHidden: widget.artworkHidden,
```


3. В `_NowPlayingOverlayState` добавить слушатель контроллера, который делает `setState` только при смене границ:

```dart
bool _isOpen = false;
bool _isFlying = false;

void _onMorphTick() {
  final open = _ctrl.value > 0;
  final flying = _ctrl.value > 0 && _ctrl.value < 1;
  if (open == _isOpen && flying == _isFlying) return;
  setState(() {
    _isOpen = open;
    _isFlying = flying;
  });
}
```

Подписать/отписать в `initState`/`dispose`; начальные значения выставить из текущего `_ctrl.value` (например, `_isOpen = _ctrl.value > 0`). В `build` создавать `PlayerContent` с `active: _isOpen`, `artworkHidden: _isFlying`, `flight: _ctrl`.

4. Вынести создание `PlayerContent` из `_buildMorphing` и из fade-ветки: строить его один раз в `build` (после `StreamBuilder` с `MediaItem`) и передавать готовый `Widget content` в `_buildMorphing(content: content, ...)`. `AnimatedBuilder` должен получать его через `child`:

```dart
return AnimatedBuilder(
  animation: _ctrl,
  child: content,
  builder: (context, child) {
    ...
    return _buildMorphing(content: child!, ...);
  },
);
```

5. `_buildMorphing` меняет сигнатуру: `required Widget content` вместо создания `PlayerContent`. В fade-ветке использовать тот же `content`.

6. Если после замера `_MiniBar` всё ещё заметен в профиле, повторить приём: передать в `_MiniBar` `Animation<double> progress` и обновлять только `Opacity`/цвет обводки через `AnimatedBuilder`, а сам бар строить один раз. Это не блокирует закрытие ANIM-05, но желательно.

**Критерии приёмки.**
- [ ] На кадре морфа `PlayerContent.build` не вызывается; перестраиваются только `Opacity` текста и геометрия `PlayerMorphCard`.
- [ ] `active`/`artworkHidden` обновляются на границах `t = 0` и `t = 1`, промежуточные кадры их не меняют.
- [ ] Визуально морф не изменился: обложка, текст, мини-бар садятся пиксель-в-пиксель.
- [ ] `flutter test test/ui/player_lyrics_test.dart test/ui/play_pause_geometry_test.dart` проходит.

---

### ANIM-06. `player_page`: не пересобирать всю страницу на тике lyrics (P1)

**Проблема.** `AnimatedBuilder(animation: _lyricsAnim)` в `player_page.dart` (около 303) оборачивает `StreamBuilder<MediaItem?>`, `Consumer`, `PlayerBackground`, `QueueSheet` и всю раскладку. Каждый тик 300-мс кроссфейда пересобирает страницу целиком, хотя от `_lyricsF` зависят только сцена и прозрачность фона.

**Файлы.**
- `lib/ui/pages/player_page.dart`.

**Что сделать.**

1. Убрать корневой `AnimatedBuilder` вокруг `StreamBuilder`/`Consumer`. `StreamBuilder` и `Consumer` должны строиться один раз на изменение item/темы.
2. Вынести сцену, зависящую от `_lyricsF`, в отдельный виджет/метод, который сам оборачивается в `AnimatedBuilder`:

```dart
Widget _buildAnimatedScene(...) {
  return AnimatedBuilder(
    animation: _lyricsAnim,
    builder: (context, _) => _buildLyricsStage(item, player, colors, morphAnim),
  );
}
```

Внутри `_buildLyricsStage` читать `_lyricsF`/`_playerAlpha`/`_lyricsAlpha` только в этом builder, не снаружи.

3. `PlayerBackground` с `artworkOpacity: 1 - _lyricsF` обернуть отдельным `AnimatedBuilder` (или добавить в `PlayerBackground` параметр `ValueListenable<double> artworkOpacity`, чтобы перестраивался только слой `Opacity`). Важно: `QueueSheet`, `StreamBuilder` и `Consumer` не должны попадать в этот builder.
4. `_lyricsArtFlight(item, morphAnim)` также обернуть только вокруг себя: он зависит от `_lyricsF`.
5. `LayoutBuilder` с `_isWideLayout` оставить в основном build: он обновляется при изменении геометрии, а не на каждом тике.
6. Сохранить замер слотов. Сейчас `_measureArtSlot`/`_measureTitleSlot` вызываются из post-frame после каждого полного rebuild, поэтому на тиках lyrics они видят актуальный сдвиг сцены. После удаления корневого `AnimatedBuilder` добавить лёгкий слушатель `_lyricsAnim`, который в post-frame вызывает оба замера, но **не** делает `setState`:

```dart
void _onLyricsTick() {
  if (!mounted) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    _measureArtSlot();
    _measureTitleSlot();
  });
}
```

Подписать в `initState`, отписать в `dispose`. Это сохраняет геометрию морф-полётов без пересборки страницы. Альтернатива — мерить только на старте и завершении анимации; выбрать по результату ручной проверки, но не возвращать полный rebuild.
7. Проверить `didUpdateWidget`: сброс `_lyricsAnim` при старте морфа должен остаться.

**Критерии приёмки.**
- [ ] На тике `_lyricsAnim` не пересобираются `StreamBuilder<MediaItem?>`, `Consumer`, `QueueSheet` и вся страница.
- [ ] Кроссфейд lyrics визуально не изменился (обложка, заголовок, панель, фон).
- [ ] В DevTools при переключении lyrics нет полного rebuild страницы каждый кадр.
- [ ] `flutter test test/ui/player_lyrics_test.dart` проходит.

---

### ANIM-07. `QueueSheet`: не пересобирать список каждый кадр драга (P1)

**Проблема.** Внешний `AnimatedBuilder` в `queue_sheet.dart` (около 135) на каждом тике создаёт новый `_QueueBody`, который строит `_Header` и `_QueueList`. У `_QueueList` уже есть внутренний `AnimatedBuilder` с `child`, но сам widget и его `build` пересоздаются родителем. Драг шторки пересобирает заголовок и список.

**Файлы.**
- `lib/ui/widgets/queue_sheet.dart`.

**Что сделать.**

1. В `QueueSheet.build` построить статическую часть один раз:

```dart
final header = _Header(player: player, controller: controller, colors: colors);
final list = _QueueList(
  vibrationEnabled: enabled,
  controller: controller,
  player: player,
  bottomInset: bottomInset,
  maxHeight: maxHeight,
  colors: colors,
);

return AnimatedBuilder(
  animation: controller,
  child: _QueueStatic(header: header, list: list),
  builder: (context, staticChild) {
    ...
    return _QueueBody(
      staticChild: staticChild!,
      controller: controller,
      ...
    );
  },
);
```

`_QueueStatic` — простой `StatelessWidget` с полями `header` и `list`.

2. `_QueueBody` принимает `_QueueStatic staticChild` (или `Widget header`, `Widget list`) и использует готовые виджеты в `Column`. Геометрию (`contentHeight`, `topPad`, `Transform.translate`, `Opacity`, `OverflowBox`) по-прежнему считает на каждом тике — это дёшево.
3. `_QueueList` больше не пересобирается на тике. Его внутренний `AnimatedBuilder` можно оставить: он слушает `controller` для прокрутки при открытии, но возвращает закэшированный `child`.
4. Если `_Header` где-то читает `controller.value`, вынести только это место в локальный `AnimatedBuilder`; в текущем коде заголовок от `value` не зависит.
5. Проверить, что при смене темы/вибрации/очереди `header`/`list` пересоздаются: они строятся в `QueueSheet.build`, который зависит от `ref.watch`.

**Критерии приёмки.**
- [ ] На кадре драга `_Header.build` и `_QueueList.build` не вызываются.
- [ ] Драг, открытие/закрытие, прокрутка к текущему треку работают как раньше.
- [ ] `flutter test test/ui/desktop_queue_panel_test.dart` и тесты очереди проходят.

---

### ANIM-08. Один `PageEntrance` вместо 8 копий (P2)

**Проблема.** В восьми страницах лежит почти одинаковый `StatefulWidget` с `AnimationController(300 мс)`, `Tween(begin: 10)`, `Curves.easeOutCubic`, `Tween(begin: 0.7)`, `Curves.easeOut`. Копии расходятся, не учитывают reduce motion и глобальную скорость.

**Файлы и классы.**
- `home_page.dart` — `_HomePageAnimator`.
- `settings_page.dart` — `_PageAnimator`.
- `playlist_page.dart` — `_PageAnimator` (два использования).
- `about_page.dart` — `_AboutPageAnim`.
- `backup_page.dart` — `_BackupPageAnim`.
- `appearance_page.dart` — `_AppearingPageAnimator`.
- `animations_page.dart` — `_AnimationsPageAnimator`.
- `soulseek_settings_page.dart` — `_AppearingPageAnimator`.

**Что сделать.**

1. Создать `lib/ui/effects/page_entrance.dart`:

```dart
class PageEntrance extends StatefulWidget {
  const PageEntrance({
    super.key,
    required this.child,
    this.duration = MotionDurations.page,
    this.offset = 10,
    this.beginOpacity = 0.7,
  });

  final Widget child;
  final Duration duration;
  final double offset;
  final double beginOpacity;

  @override
  State<PageEntrance> createState() => _PageEntranceState();
}

class _PageEntranceState extends State<PageEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: widget.duration);
    _slide = Tween<double>(
      begin: widget.offset,
      end: 0,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _fade = Tween<double>(
      begin: widget.beginOpacity,
      end: 1,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _anim.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _anim.duration = Motion.duration(context, widget.duration);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return widget.child;
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) => Transform.translate(
        offset: Offset(0, _slide.value),
        child: Opacity(opacity: _fade.value, child: widget.child),
      ),
    );
  }
}
```

2. Заменить все восемь классов и их использования на `PageEntrance(child: ...)`. Импортировать `../effects/page_entrance.dart` (или `../../effects/...` в зависимости от глубины).
3. Удалить старые приватные классы, чтобы не осталось мёртвого кода.
4. Проверить `home_page.dart`: там аниматор используется в трёх ветках (`loading`, `error`, `data`) — все три заменить.
5. Добавить `test/ui/page_entrance_test.dart`:
   - при `MotionScope(reduceMotion: true)` дочерний виджет виден сразу, без `Transform`/`Opacity` от `PageEntrance`;
   - при обычном режиме после `pumpAndSettle` виджет на месте;
   - при `MotionScope(speed: 0.5)` длительность вдвое меньше (проверить по промежуточной прозрачности).

**Критерии приёмки.**
- [ ] В `lib/ui/pages` не осталось `_PageAnimator`/`_AppearingPageAnimator`/`_HomePageAnimator`/`_AboutPageAnim`/`_BackupPageAnim`.
- [ ] Все восемь страниц используют `PageEntrance`.
- [ ] При `disableAnimations` страницы открываются без сдвига и фейда.
- [ ] `flutter analyze --no-pub` без новых замечаний.

---

### ANIM-09. Прогресс-бар: thumb 50 мс и `shouldRepaint` (P2)

**Проблема.** `_thumbAnim` в `player_progress_bar.dart` имеет длительность 50 мс (около 34) и не участвует в общей скорости/reduce motion. В `_ProgressPainter.shouldRepaint` (около 320) сравнивается `thumbAnim.value`, хотя painter уже подписан на `thumbAnim` через `repaint: thumbAnim`; это лишняя работа и ложное ощущение, что сравнение управляет перерисовкой.

**Файлы.**
- `lib/ui/pages/player/player_progress_bar.dart`.

**Что сделать.**

1. Заменить `Duration(milliseconds: 50)` на `MotionDurations.progressThumb`.
2. В `didChangeDependencies` обновлять `_thumbAnim.duration = Motion.duration(context, MotionDurations.progressThumb);`.
3. В `shouldRepaint` оставить только:

```dart
return old.fraction != fraction || old.colors != colors;
```

Если хочется страховаться от смены animation-объекта, добавить `old.thumbAnim != thumbAnim`, но не сравнивать `.value`.
4. Проверить, что при reduce motion thumb меняет размер мгновенно (duration = 0).

**Критерии приёмки.**
- [ ] Длительность thumb берётся из `MotionDurations`.
- [ ] `shouldRepaint` не читает `thumbAnim.value`.
- [ ] Перетаскивание и тап по прогресс-бару работают как раньше.
- [ ] `flutter analyze --no-pub` без новых замечаний.

---

### ANIM-10. Sleep timer: `elasticOut` 500 мс и reduce motion (P2)

**Проблема.** В `sleep_timer_sheet.dart` (около 107–112) после окончания скролла колесо делает `animateTo(..., 500 мс, Curves.elasticOut)`. Это заметный «пружинный» доезд, который не учитывает reduce motion и глобальную скорость.

**Файлы.**
- `lib/ui/widgets/sleep_timer_sheet.dart`.

**Что сделать.**

1. Заменить `Curves.elasticOut` на `Curves.easeOutCubic` (или `Curves.easeOut`) — без overshoot.
2. Длительность — `Motion.duration(context, MotionDurations.sheet)`.
3. При `Motion.reduced(context)` использовать `jumpTo(targetIndex * tickSpacing)` вместо `animateTo`.
4. Убедиться, что `Future.microtask` и проверка `mounted` остаются: после закрытия шторки контроллер может быть уже уничтожен.

**Критерии приёмки.**
- [ ] Колесо доезжает без `elasticOut`.
- [ ] При reduce motion доезд мгновенный.
- [ ] Выбор минут и haptic не изменились.
- [ ] `flutter analyze --no-pub` без новых замечаний.

---

### ANIM-11. Marquee заголовка и reduce motion (P2)

**Проблема.** `player_title_scroller.dart` всегда запускает `Marquee` для длинного текста. При `disableAnimations` бегущая строка продолжает двигаться.

**Файлы.**
- `lib/ui/pages/player/player_title_scroller.dart`.

**Что сделать.**

1. В `build` получить `final reduce = Motion.reduced(context);`.
2. Если `reduce == true`, вернуть статичный `Text` с `maxLines: 1`, `overflow: TextOverflow.ellipsis` (или `Center(child: Text(...))`, как для короткого текста).
3. Для `Marquee` заменить `accelerationDuration`/`decelerationDuration` на `Motion.duration(context, MotionDurations.long)`.
4. Опционально: `velocity` масштабировать на `Motion.speedOf(context)`, чтобы Fast/Smooth влияли и на marquee. Если это меняет ощущение слишком сильно — оставить `velocity: 30` и зафиксировать в комментарии.
5. Добавить `test/ui/player_title_scroller_test.dart`:
   - длинный текст + `disableAnimations: true` → `find.byType(Marquee)` пусто;
   - длинный текст + обычный режим → `Marquee` найден;
   - короткий текст → `Marquee` не найден.

**Критерии приёмки.**
- [ ] При reduce motion заголовок не бежит.
- [ ] Длинный заголовок по-прежнему прокручивается в обычном режиме.
- [ ] `flutter analyze --no-pub` без новых замечаний.

---

### ANIM-12. Haptics на seek-драге: вынести cadence в gate (P2)

**Проблема.** В `player_progress_bar.dart` (около 36–66) `_maybeHaptic` срабатывает при шаге 1.5% и cooldown 40 мс. На быстром драге это даёт слишком частую вибрацию; логика зашита в `State` и не тестируется.

**Файлы.**
- `lib/ui/pages/player/player_progress_bar.dart`.
- Новый `lib/ui/pages/player/seek_haptic_gate.dart`.
- Новый `test/ui/seek_haptic_gate_test.dart`.

**Что сделать.**

1. Создать чистый класс:

```dart
class SeekHapticGate {
  SeekHapticGate({
    this.step = 0.02,
    this.cooldown = const Duration(milliseconds: 60),
  });

  final double step;
  final Duration cooldown;

  double _lastFraction = -1;
  DateTime? _lastTime;

  bool shouldFire(double fraction, DateTime now) {
    if (_lastTime != null && now.difference(_lastTime!) < cooldown) {
      return false;
    }
    if (_lastFraction >= 0 &&
        (fraction - _lastFraction).abs() < step) {
      return false;
    }
    _lastFraction = fraction;
    _lastTime = now;
    return true;
  }

  void reset() {
    _lastFraction = -1;
    _lastTime = null;
  }
}
```

2. В `_PlayerProgressBarState` заменить `_lastHapticFraction`/`_lastHapticTime`/`_hapticStep`/`_hapticCooldownMs` на `final _hapticGate = SeekHapticGate();`.
3. `_maybeHaptic`:

```dart
void _maybeHaptic(double fraction) {
  if (!ref.read(vibrationEnabledProvider)) return;
  if (!_hapticGate.shouldFire(fraction, DateTime.now())) return;
  HapticHelper.microTick(ref: ref);
}
```

4. На `onHorizontalDragEnd`/`onTapUp`/`onTapCancel` вызывать `_hapticGate.reset()`.
5. Тест gate: порог 2%, cooldown 60 мс, сброс, обратное движение.

**Критерии приёмки.**
- [ ] На быстром драге вибрация не чаще ~16 раз в секунду.
- [ ] Порог и cooldown покрыты unit-тестами.
- [ ] При выключенной вибрации gate не вызывает `HapticHelper`.
- [ ] `flutter analyze --no-pub` без новых замечаний.

---

### ANIM-13. Опционально: фон плеера и loudness gradient (P3)

**Проблема.**
- `PlayerBackground` делает crossfade обложки 1000 мс (`_crossFade`) и fade-in 300 мс (`_BlurredArtwork._fadeIn`) без учёта reduce motion.
- `PlayerLoudnessGradient` продолжает «дышать» и модулировать градиент при `disableAnimations`.

**Файлы.**
- `lib/ui/pages/player/player_background.dart`.
- `lib/ui/pages/player/player_loudness_gradient.dart`.

**Что сделать.**

1. В `PlayerBackground.build`:

```dart
final reduce = Motion.reduced(context);
...
duration: animate
    ? Motion.duration(context, MotionDurations.crossFade)
    : Duration.zero,
```

2. В `_BlurredArtwork` заменить `_fadeIn` на `Motion.duration(context, MotionDurations.page)`.
3. В `PlayerBackground` при `reduce == true` передавать в `PlayerLoudnessGradient`:
   - `active: false`,
   - `enabled: false`.
   Либо внутри градиента проверять `Motion.reduced(context)` и останавливать ticker.
4. Не менять `_maxPositionExtrapolation`/`_maxOnsetWindow` (400/250) — это окна анализа, не анимации.

**Критерии приёмки.**
- [ ] При reduce motion фон не кроссфейдится и не «дышит».
- [ ] В обычном режиме поведение фона не изменилось.
- [ ] `flutter test test/ui/pages/player/player_background_test.dart` проходит.

---

## 5. Проверка

### 5.1. Автоматическая

```bash
flutter analyze --no-pub
```

Ожидание: только 3 исходных info про deprecated `onReorder` (`queue_panel.dart`, `playlist_page.dart`, `queue_sheet.dart`). Новых warning/error быть не должно.

```bash
flutter test --no-pub test/ui/motion_test.dart \
  test/ui/page_entrance_test.dart \
  test/ui/player_title_scroller_test.dart \
  test/ui/seek_haptic_gate_test.dart \
  test/ui/glass_pressable_test.dart \
  test/ui/play_pause_icon_test.dart \
  test/ui/player_lyrics_test.dart \
  test/ui/playlist_reorder_test.dart \
  test/ui/desktop_queue_panel_test.dart
```

Затем полный прогон:

```bash
flutter test --no-pub
```

**Базовая линия до плана:** 1462 прошли, 7 упали. Падения — `cache_page_test` и `soulseek_*`, причина в уже существующих изменениях `appearance_provider.dart` (notifier читает настройки из закрытой БД). Они не должны измениться от задач плана. Если после правок падает другой набор тестов — это регрессия, её нужно разбирать.

### 5.2. Ручная проверка на Android

- Settings → Animations: Fast / Normal / Smooth. При выключенном Tap animation открыть/закрыть плеер, включить lyrics, открыть очередь, перейти на другую страницу — скорость должна меняться.
- Developer options → Remove animations (или `disableAnimations`): морф, lyrics, page entrance, marquee, sleep timer, фон — без анимации; интерфейс остаётся рабочим.
- Морф: открыть/закрыть плеер, проверить посадку обложки и текста, отсутствие мигания прогресса мини-бара.
- Lyrics: переключить туда-обратно, проверить кроссфейд и фон; в профиле не должно быть полного rebuild страницы каждый кадр.
- Очередь: тянуть шторку, проверить плавность и отсутствие пересборки списка; прокрутка к текущему треку при открытии.
- Sleep timer: покрутить колесо, проверить доезд без `elasticOut`.
- Заголовок: длинное название в плеере; при reduce motion не бежит.
- Haptics: выключить вибрацию в настройках, изменить ключи/колесо Soulseek — не вибрирует; включить — вибрирует. Seek-драг — не чаще ~16 тиков/с.

### 5.3. Ручная проверка на Windows

- Page entrance на Home/Settings/About/Backup/Appearance/Animations/Soulseek.
- Очередь и десктопная панель плеера: открытие/закрытие, hover-анимации.
- Заголовок в панели/плеере: marquee и reduce motion (если ОС отдаёт `disableAnimations`).
- Профиль: морф/lyrics/очередь не должны давать полный rebuild на кадр.

### 5.4. Профилирование

`flutter run --profile` на Android, DevTools → Performance:

- открыть/закрыть плеер (морф 420 мс) — в Timeline не должно быть `PlayerContent` rebuild на каждом кадре;
- переключить lyrics — не должно быть rebuild всей страницы;
- тянуть очередь — не должно быть rebuild `_QueueList`.

Допустимо, что перерисовываются `Opacity`, `Transform`, `CustomPaint`; недопустимо — пересборка тяжёлых поддеревьев с `StreamBuilder`/`Consumer`.

---

## 6. Что не входит в план

- Исправление 7 pre-existing падений `cache_page_test`/`soulseek_*` и `appearance_provider.dart` — отдельная задача.
- Замена deprecated `onReorder` на `onReorderItem` — отдельная задача (3 info анализатора).
- Новые продуктовые настройки анимаций, переработка `scrollEntranceSpeedProvider`, изменение кривых/дизайна.
- Оптимизация `_MiniBar` сверх ANIM-05: делать только если профиль покажет необходимость.
- Любые правки в чужих незакоммиченных файлах вне перечисленных.

---

## 7. Определение готовности

План считается закрытым, когда:

- [x] ANIM-01…ANIM-12 выполнены, ANIM-13 также выполнен.
- [x] `flutter analyze --no-pub` не даёт новых замечаний (осталось 3 исходных info про `onReorder`).
- [x] Новые тесты (`motion`, `page_entrance`, `player_title_scroller`, `seek_haptic_gate`) проходят.
- [x] Полный `flutter test --no-pub` не даёт новых падений относительно базовой линии: 1483 прошли, 7 упали — тот же набор pre-existing падений.
- [ ] Ручная проверка на Android и Windows пройдена (требует устройства).
- [ ] Профилирование DevTools на устройстве (код-уровневая изоляция сделана).

## 8. Журнал выполнения

| Дата | Пункт | Что сделано |
|---|---|---|
| 2026-12-04 | **ANIM-01** ✅ | Добавлены `lib/ui/effects/motion.dart` (`MotionDurations`, `MotionScope`, `Motion`) и подключение scope в `MaterialApp.builder` (`lib/main.dart`). |
| 2026-12-04 | **ANIM-02/03** ✅ | Все визуальные длительности в `lib/ui` переведены на токены и `Motion.duration`; логические таймеры/throttle/debounce помечены комментариями и не масштабируются. Контроллеры обновляют длительность в `didChangeDependencies`. |
| 2026-12-04 | **ANIM-04** ✅ | `HapticHelper.initialize()` стал идемпотентным (`_initializing`); 4 вызова в Soulseek получили `ref`. |
| 2026-12-04 | **ANIM-05/06/07** ✅ | `PlayerContent` вынесен из кадров морфа через `AnimatedBuilder.child` + `ValueListenable` полёта; lyrics-пересборка сужена до сцены/фона/полёта с сохранением замера слотов; `_QueueHeader`/`_QueueList` кэшируются через `_QueueStatic`. |
| 2026-12-04 | **ANIM-08** ✅ | Введен `PageEntrance`, все 8 приватных аниматоров удалены. |
| 2026-12-04 | **ANIM-09…13** ✅ | Thumb/ `shouldRepaint`, sleep timer, marquee, seek-haptic gate, crossfade фона и reduce motion для loudness gradient. |
| 2026-12-04 | Проверка | `flutter analyze --no-pub` — 3 исходных info; 67 целевых тестов прошли; полный прогон — 1483 passed / 7 failed (тот же pre-existing набор). |
