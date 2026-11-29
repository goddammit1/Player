// lib/core/audio/loudness_glow_dynamics.dart
//
// Динамика ambient-свечения фона плеера: превращает огибающую громкости
// в уровень свечения 0..1, чувствительный к ударам барабанов и басу.
//
// Огибающая [LoudnessEnvelope] — это пиковая амплитуда по всей полосе,
// поэтому низа (бочка, бас) дают в неё основной вклад, а их удары — самые
// крутые фронты. Класс делит сигнал на две составляющие:
//
//  • body  — медленная плотность аранжировки. Припев/дроп держится ярко,
//            куплеты остаются приглушёнными. Атака ~100 мс, спад ~550 мс,
//            чтобы не мигало на каждом отдельном ударе.
//  • punch — onset: предрасчитанный при анализе пик фронта огибающей
//            (LoudnessEnvelope.onsetBetween), либо положительная
//            производная как фолбэк. Каждый удар даёт короткую вспышку:
//            атака ~6 мс (один кадр), спад ~160 мс. Именно он делает
//            отклик ритмичным.
//
// Смешивание: body занимает нижние 60% шкалы, punch заполняет остаток,
// поэтому вспышка не клампится и в припеве.
//
// АРУ здесь не нужна: огибающая уже нормализована по p99 трека, поэтому
// контраст «куплет/припев» сохраняется как есть. Вместо неё — мягкий
// гейт и степенная кривая, чтобы тихие фрагменты не светились вовсе.
//
// Класс без зависимостей от Flutter: его можно тестировать чистыми
// юнит-тестами.

import 'dart:math' as math;

/// Состояние динамики свечения. Вызывайте [update] раз в кадр.
class LoudnessGlowDynamics {
  LoudnessGlowDynamics({this.timingOffset = Duration.zero});

  /// Сдвиг таймингов визуального отклика. При беспроводном выводе звук доходит
  /// до ушей позже позиции плеера, поэтому огибательную надо брать «в прошлом»
  /// (см. [envelopePosition]) — иначе вспышки опережают то, что слышно.
  ///
  /// Значение совпадает со сдвигом таймингов строк (200 мс) и приходит из
  /// `LyricsTimingState.offset`, поэтому текст и фон расходятся синхронно.
  Duration timingOffset;

  /// Позиция в огибающей, соответствующая звуку, который слышит пользователь.
  /// В начале трека прижимается к нулю.
  Duration envelopePosition(Duration playbackPosition) {
    final shifted = playbackPosition - timingOffset;
    return shifted < Duration.zero ? Duration.zero : shifted;
  }

  // --- Форма отклика ---
  /// Ниже этого значения огибающей фон считается «тихим» и почти не
  /// светится. Огибающая нормализована по p99, поэтому порог абсолютный.
  static const double _gate = 0.56;

  /// Кривизна громкой зоны: >1 добавляет контраст куплет/припев.
  static const double _curve = 1.35;

  // --- Фолловеры (секунды) ---
  static const double _bodyAttack = 0.10;
  static const double _bodyRelease = 0.55;
  static const double _punchAttack = 0.006;
  static const double _punchRelease = 0.16;

  /// Максимальная скорость изменения body (единиц шкалы в секунду).
  /// Рябь баса проходит через гейт и даёт мелкое дрожание body; ограничение
  /// скорости гасит его, а общий подъём припева остаётся.
  static const double _bodySlew = 2.5;

  // --- Смешивание ---
  /// Доля шкалы, которую занимает body (поднимает «пол» в припеве).
  /// Остаток (1 - base) целиком отдан punch, поэтому вспышка не упирается
  /// в клампинг и остаётся острым пиком, а не плоской полкой.
  static const double _bodyWeight = 0.60;

  /// Показатель формы вспышки: >1 делает хвост круче, пик — острее.
  static const double _punchShape = 1.4;

  /// Усиление и кривизна фронта: типичный скачок огибающей на ударе
  /// (0.1–0.3) должен уверенно давать punch около 0.5–1.0.
  static const double _onsetGain = 2.6;
  static const double _onsetCurve = 0.7;

  /// Мёртвая зона фронта: колебания огибающей мельче этого — шум
  /// квантования waveform, а не удар. Без неё фон мелко дрожал бы
  /// на каждом кадре.
  static const double _onsetFloor = 0.04;

  double _body = 0;
  double _punch = 0;

  /// Медленная составляющая 0..1.
  double get body => _body;

  /// Транзиентная составляющая 0..1 (удары).
  double get punch => _punch;

  /// Итоговый уровень свечения 0..1.
  double get level {
    final base = _body * _bodyWeight;
    final flash = math.pow(_punch, _punchShape).toDouble();
    return (base + flash * (1 - base)).clamp(0.0, 1.0);
  }

  /// Сброс при выключении модуляции, смене трека или перемотке: иначе
  /// накопленный punch дал бы ложную вспышку.
  void reset() {
    _body = 0;
    _punch = 0;
  }

  /// Шаг динамики.
  ///
  /// [sample] — значение огибающей в текущей позиции,
  /// [previous] — она же один шаг огибающей назад (для фронта),
  /// [dtSeconds] — время с прошлого кадра,
  /// [onset] — предрасчитанная сила удара 0..1 в окне этого кадра
  /// (см. `LoudnessEnvelope.onsetBetween`). Если задана, фронт из
  /// [sample]/[previous] не считается: удар срабатывает ровно один раз.
  double update({
    required double sample,
    required double previous,
    required double dtSeconds,
    double? onset,
  }) {
    // Защита от пауз тикера: большой dt не должен давать скачок.
    final dt = dtSeconds.clamp(0.001, 0.1);
    final raw = sample.clamp(0.0, 1.0);

    final gated = ((raw - _gate) / (1 - _gate)).clamp(0.0, 1.0);
    final shaped = math.pow(gated, _curve).toDouble();
    final bodyTarget = _follow(_body, shaped, _bodyAttack, _bodyRelease, dt);
    final maxStep = _bodySlew * dt;
    _body += (bodyTarget - _body).clamp(-maxStep, maxStep).toDouble();

    final double hit;
    if (onset != null) {
      hit = onset.clamp(0.0, 1.0);
    } else {
      final flux = raw - previous.clamp(0.0, 1.0);
      hit = flux <= _onsetFloor
          ? 0.0
          : math.min(
              1.0,
              math.pow((flux - _onsetFloor) / (1 - _onsetFloor), _onsetCurve)
                      .toDouble() *
                  _onsetGain,
            );
    }
    _punch = _follow(_punch, hit, _punchAttack, _punchRelease, dt);

    return level;
  }

  /// Асимметричный экспоненциальный фолловер: к цели быстрее/медленнее
  /// в зависимости от направления.
  static double _follow(
    double current,
    double target,
    double attack,
    double release,
    double dt,
  ) {
    final tau = target > current ? attack : release;
    return current + (target - current) * (1 - math.exp(-dt / tau));
  }
}
