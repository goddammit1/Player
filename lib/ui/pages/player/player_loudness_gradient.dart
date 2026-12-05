// lib/ui/pages/player/player_loudness_gradient.dart
//
// Градиент фона плеера, яркость и насыщенность которого следуют громкости
// играющего трека.
//
// • Огибающая громкости — [LoudnessEnvelope] (см. core/audio/
//   loudness_envelope.dart): извлекается один раз на трек и кэшируется;
//   в рантайме это только выборка точки по текущей позиции и её шаг назад
//   для фронта. Разрешение огибающей — 32 Гц (31 мс): 16 Гц размазывали
//   фронт бочки.
// • Низ (бочка, бас) даёт основной вклад в пиковую амплитуду, поэтому
//   огибающая и её положительная производная — фактически «энергия низа
//   и удары». Динамика ([LoudnessGlowDynamics]) делит сигнал на:
//     – body  — плотность аранжировки: припев/дроп держится ярко,
//               куплеты остаются приглушёнными;
//     – punch — каждый удар даёт короткую вспышку (атака ~12 мс, спад
//               ~220 мс) — именно она делает отклик ритмичным.
// • Цвет не меняет оттенок: растут светлота и насыщенность, верхняя полоса
//   градиента подмешивает белый на ударе, а середина градиента «расползается»
//   вниз — фон разгорается сверху.
// • Позиция экстраполируется от последнего события positionStream
//   (до 400 мс), иначе вспышка отставала бы от удара на ~200 мс.
// • Никаких отдельных слоёв — модулируются цвета обычного градиента
//   PlayerBackground, поэтому морф-анимация мини-плеера не затрагивается:
//   для оверлея это тот же DecoratedBox.
// • Без Riverpod: [enabled] приходит параметром от вызывающего (тесты
//   строят PlayerBackground без ProviderScope), огибающая — напрямую
//   из [LoudnessEnvelopeService].
// • При выключенной настройке или неактивном плеере рисуется базовый
//   градиент без опроса позиции и setState.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart'
    show AudioProcessingState, PlaybackState;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/scheduler.dart' show Ticker;

import '../../../core/audio/loudness_envelope.dart';
import '../../../core/audio/loudness_glow_dynamics.dart';
import '../../../core/player_service_interface.dart';
import '../../../core/providers/global_theme_provider.dart';

class PlayerLoudnessGradient extends StatefulWidget {
  const PlayerLoudnessGradient({
    super.key,
    required this.colors,
    required this.player,
    required this.enabled,
    this.active = true,
    this.modulate = true,
    this.timingOffset = Duration.zero,
    this.onAudioOutputProbe,
  });

  final AppColors colors;

  /// `null` — модуляция недоступна (нет плеера): базовый градиент.
  final PlayerServiceInterface? player;

  /// Настройка «Ambient loudness glow» — резолвит вызывающий.
  final bool enabled;

  /// `false` — плеер свёрнут/невидим: опрос и перерисовки выключены.
  final bool active;

  /// `false` — модуляция отключена для этого фона (blur-тема: градиент
  /// скрыт размытой обложкой, реагировать нечему).
  final bool modulate;

  /// Сдвиг таймингов (беспроводной вывод +200 мс): огибательная берётся
  /// из позиции «в прошлом», чтобы фон вспыхивал вместе со звуком в наушниках.
  final Duration timingOffset;

  /// Вызывается на старте воспроизведения: просить ОС ещё раз отдать
  /// устройства (на Android A2DP может не прийти в стартовом getDevices).
  final VoidCallback? onAudioOutputProbe;

  @override
  State<PlayerLoudnessGradient> createState() =>
      _PlayerLoudnessGradientState();
}

class _PlayerLoudnessGradientState extends State<PlayerLoudnessGradient>
    with SingleTickerProviderStateMixin {
  /// «Дыхание» без огибающей (анализ идёт или трек стримится без кэша):
  /// период и амплитуда медленной пульсации.
  static const double _breathPeriodSec = 6;
  static const double _breathAmplitude = 0.07;
  static const double _breathBase = 0.3;

  // --- Модуляция цвета ---
  /// Насколько уровень 1.0 вытягивает светлоту/насыщенность к 1.0.
  static const double _lightnessBoost = 0.15;
  static const double _saturationBoost = 0.10;

  /// Тёмный низ градиента поднимается слабее верха — глубина сохраняется.
  static const double _bottomLevelScale = 0.05;

  /// Доля белого, подмешиваемая к верхней полосе на ударе: короткая
  /// вспышка поверх обычного повышения светлоты.
  static const double _punchWhite = 0.15;

  /// Сколько позиции можно экстраполировать сверх последнего события.
  // Не motion-длительности: окна анализа громкости, не анимации.
  static const Duration _maxPositionExtrapolation = Duration(milliseconds: 400);

  /// Окно onset длиннее этого — скачок позиции (перемотка, затык
  /// экстраполяции), а не обычный кадр: удары в нём не считаем.
  static const Duration _maxOnsetWindow = Duration(milliseconds: 250);

  /// Позиция предыдущего кадра для окна onset; `null` — окна нет.
  Duration? _lastOnsetPos;

  /// После смены сдвига до прихода свежего события позиции экстраполяция
  /// живёт от старой базы — берём сырую позицию, чтобы первый удар не ушёл
  /// вперёд. Событие позиции сбрасывает флаг.
  bool _pendingReanchor = false;

  late final LoudnessGlowDynamics _dynamics;

  Ticker? _ticker;
  Duration _lastElapsed = Duration.zero;
  Duration _elapsed = Duration.zero;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlaybackState>? _playbackSub;
  StreamSubscription<LoudnessEnvelope?>? _envelopeSub;

  Duration _position = Duration.zero;

  /// Значение тикера, на котором пришло последнее событие позиции:
  /// от него экстраполируем «текущую» позицию между событиями.
  Duration _positionAt = Duration.zero;

  bool _playing = false;
  double _lastBody = 0;
  double _lastPunch = 0;
  LoudnessEnvelope? _envelope;

  /// Есть ли в текущей огибающей хоть один детектированный удар. Без
  /// этого флага фолбэк punch'а на положительную производную (эмбиент/
  /// дрон без ударов) был бы недостижим: envelope-режим всегда передаёт
  /// onset-значение, пусть и ноль.
  bool _envelopeHasOnsets = false;

  /// Текущий режим для консольной отладки: 'paused' | 'envelope' | 'breath'.
  String? _lastMode;

  void _logMode(String mode) {
    if (_lastMode == mode) return;
    _lastMode = mode;
    if (kDebugMode) debugPrint('[AmbientGlow] mode: $mode');
  }

  @override
  void initState() {
    super.initState();
    _dynamics = LoudnessGlowDynamics(timingOffset: widget.timingOffset);
    _subscribePlayer();
    _envelopeSub =
        LoudnessEnvelopeService.instance.envelopeStream.listen((envelope) {
      // Пересчёт происходит в ближайшем кадре; rebuild не нужен.
      _envelope = envelope;
      _envelopeHasOnsets = envelope?.onsets.any((e) => e > 0) ?? false;
      _lastOnsetPos = null;
      if (envelope == null) _dynamics.reset();
    });
    _ticker = createTicker(_onTick);
    _syncTicker();
  }

  /// Подписки на плеер. Вызывается из initState и при смене [player]:
  /// плеер может появиться позже (тогда раньше подписок не было).
  void _subscribePlayer() {
    _positionSub?.cancel();
    _playbackSub?.cancel();
    _positionSub = null;
    _playbackSub = null;
    // Состояние прежнего плеера не переносим: до первых событий нового
    // — дефолты (как при initState). Дефолт «не играем» честнее: BehaviorSubject
    // отдаёт последнее реальное состояние сразу, так что тёмное окно до
    // первого события минимально, а экстраполяции «в никуда» не будет.
    _position = Duration.zero;
    _positionAt = Duration.zero;
    _playing = false;
    final player = widget.player;
    if (player == null) return;
    _positionSub = player.positionStream.listen((p) {
      final jump = (p - _position).abs();
      _position = p;
      _positionAt = _elapsed;
      _pendingReanchor = false;
      // Перемотка/смена трека: старый уровень и punch к новой позиции
      // отношения не имеют — иначе был бы ложный «удар».
      if (jump > const Duration(seconds: 2)) {
        _dynamics.reset();
        _lastOnsetPos = null;
      }
    });
    _playbackSub = player.playbackState.listen((state) {
      // idle (нет трека) игнорируем: стрим засеивается пустым PlaybackState
      // и сбивал бы уровень в «паузу» до прихода реального состояния.
      if (state.processingState == AudioProcessingState.idle) return;
      if (_playing != state.playing && state.playing) {
        // Маршрут A2DP к этому моменту уже активирован — самый надёжный
        // момент переспросить устройства и получить сдвиг до первого удара.
        widget.onAudioOutputProbe?.call();
      }
      if (_playing == state.playing) return;
      setState(() => _playing = state.playing);
    });
  }

  @override
  void didUpdateWidget(covariant PlayerLoudnessGradient oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) _subscribePlayer();
    if (oldWidget.timingOffset != widget.timingOffset) {
      // Окно onset считалось в старой позиции — после смены сдвига оно
      // невалидно, иначе даст ложную вспышку на стыке.
      _dynamics.timingOffset = widget.timingOffset;
      _lastOnsetPos = null;
      _pendingReanchor = true;
    }
    _syncTicker();
  }

  /// Тикер работает только когда модуляция вообще имеет смысл:
  /// есть плеер, вкладка активна и включена настройка. Иначе — мьют
  /// (кадры не тикают, батарея не тратится).
  void _syncTicker() {
    final ticker = _ticker;
    if (ticker == null) return;
    final run =
        widget.enabled && widget.player != null && widget.active &&
            widget.modulate;
    ticker.muted = !run;
    if (!run) {
      // Пока модуляция выключена, build рисует уровень 0 — сбрасываем и
      // динамику, иначе при повторном включении фон прыгнул бы к
      // замороженному уровню вместо плавной атаки с нуля.
      _lastBody = 0;
      _lastPunch = 0;
      _dynamics.reset();
    }
    if (run && !ticker.isActive) ticker.start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _positionSub?.cancel();
    _playbackSub?.cancel();
    _envelopeSub?.cancel();
    super.dispose();
  }

  /// Позиция «сейчас»: события позиции приходят ~5 раз в секунду, а удар
  /// должен вспыхивать в кадре. Экстраполируем от последнего события,
  /// но не дальше [_maxPositionExtrapolation] (буферизация, зависший стрим).
  Duration get _livePosition {
    if (!_playing) return _position;
    final extra = _elapsed - _positionAt;
    if (extra <= Duration.zero) return _position;
    return _position +
        (extra > _maxPositionExtrapolation ? _maxPositionExtrapolation : extra);
  }

  /// Кадр анимации: выборка огибающей по текущей позиции и её шаг назад,
  /// затем [LoudnessGlowDynamics] (body + punch). setState — только при
  /// заметном изменении, чтобы затухающий «хвост» не держал перерисовку.
  void _onTick(Duration elapsed) {
    final dtMs = (elapsed - _lastElapsed).inMilliseconds.clamp(1, 500);
    _lastElapsed = elapsed;
    _elapsed = elapsed;

    final player = widget.player;
    if (player == null || !widget.active || !widget.modulate) return;

    final envelope = _envelope;
    double sample;
    double previous;
    double? onset;
    if (!_playing) {
      _logMode('paused');
      sample = 0;
      previous = 0;
      _lastOnsetPos = null;
    } else if (envelope != null && envelope.points.length > 1) {
      _logMode('envelope');
      // Сдвиг вывода: визуальный отклик берётся из огибающей в тот момент,
      // когда звук реально доходит до ушей (беспроводная задержка).
      // Пока после смены сдвига не пришла новая позиция, не экстраполируем
      // от старой базы — иначе первый удар уходит вперёд.
      final rawPos = _pendingReanchor ? _position : _livePosition;
      final pos = _dynamics.envelopePosition(rawPos);
      sample = envelope.sampleAt(pos);
      previous = envelope.sampleAt(pos - envelope.step);
      final last = _lastOnsetPos;
      final window = last == null ? null : pos - last;
      final windowValid =
          window != null && window > Duration.zero && window < _maxOnsetWindow;
      if (windowValid) {
        // Окна (прошлая позиция, текущая] идут встык: удар попадает ровно
        // в один кадр. Для трека с детектированными ударами берём
        // предрасчитанный onset; для трека без них (эмбиент/дрон) — null:
        // динамика считает фронт из производной. Фолбэк глушим только на
        // невалидном окне (старт/скачок) — фронт с несвязанных позиций
        // дал бы ложную вспышку.
        onset = _envelopeHasOnsets ? envelope.onsetBetween(last!, pos) : null;
      } else {
        onset = 0.0;
      }
      _lastOnsetPos = pos;
    } else {
      _lastOnsetPos = null;
      _logMode('breath (no envelope)');
      final t = elapsed.inMilliseconds / 1000.0;
      sample = _breathBase +
          _breathAmplitude * math.sin(2 * math.pi * t / _breathPeriodSec);
      // Без фронта: дыхание модулирует только body.
      previous = sample;
    }

    _dynamics.update(
      sample: sample,
      previous: previous,
      dtSeconds: dtMs / 1000.0,
      onset: onset,
    );
    // Гейт перерисовки по каждому рисуемому каналу: гейт по суммарному
    // level позволял body и punch дрейфовать в пределах порога без
    // перерисовки.
    final body = _dynamics.body.clamp(0.0, 1.0);
    final punch = _dynamics.punch.clamp(0.0, 1.0);
    final delta = math.max(
      (body - _lastBody).abs(),
      (punch - _lastPunch).abs(),
    );
    _lastBody = body;
    _lastPunch = punch;
    if (delta >= 0.0015) setState(() {});
  }

  /// Уровень 0..1 → вытягивание светлоты и насыщенности цвета.
  /// Оттенок не трогаем — фон остаётся «тем же цветом», только ярче.
  static Color _boost(Color color, double level) {
    final hsl = HSLColor.fromColor(color);
    final saturation =
        hsl.saturation + (1 - hsl.saturation) * _saturationBoost * level;
    final lightness =
        hsl.lightness + (1 - hsl.lightness) * _lightnessBoost * level;
    return hsl.withSaturation(saturation).withLightness(lightness).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final useLevel = widget.enabled &&
        player != null &&
        widget.active &&
        widget.modulate;
    // Тон и границы градиента — от медленного body: вспышки не двигают
    // геометрию фона и не мигают вместе с рябью баса.
    final body = useLevel ? _dynamics.body.clamp(0.0, 1.0) : 0.0;
    final punch = useLevel ? _dynamics.punch.clamp(0.0, 1.0) : 0.0;

    final top = _boost(widget.colors.gradientTop, body);
    // Удар подмешивает немного белого — короткая вспышка поверх обычного
    // повышения светлоты.
    final flash =
        Color.lerp(top, const Color(0xFFFFFFFF), _punchWhite * punch)!;
    final bottom =
        _boost(widget.colors.gradientBottom, body * _bottomLevelScale);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [flash, top, bottom],
          // Яркая зона «расползается» вниз по мере роста body.
          stops: [0.0, 0.30 + 0.22 * body, 1.0],
        ),
      ),
    );
  }
}
