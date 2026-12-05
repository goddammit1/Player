// lib/core/audio/loudness_envelope.dart
//
// Огибающая громкости трека для Ambient-шара на странице плеера.
//
// При старте каждого трека QueueEngine отдаёт сюда тот же PlaybackSource,
// что ушёл в бэкенд воспроизведения. Для локального файла (офлайн-кэш,
// загрузки Soulseek) огибающая извлекается нативно (audio_waveforms,
// Android/iOS) один раз и кэшируется на диск по пути+размеру файла.
// Для растущего потока (RemoteStream с cachePath) анализ начинается,
// когда размер файла перестаёт расти — то есть файл докачался.
//
// Фича мобильная: на десктопе observeTrack ничего не делает, и провайдер
// огибающей всегда отдаёт null — шар работает в спокойном базовом режиме.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:rxdart/rxdart.dart';

import '../../models/track.dart';
import '../platform/app_paths.dart';
import '../../sources/playback_source.dart';

/// Консольная отладка сервиса: видно, какой источник пришёл, ждём ли
/// докачку, был ли кэш, успех/ошибка извлечения и когда огибающая
/// эммитится. Глушится в release-сборке.
void _log(String message) {
  if (kDebugMode) debugPrint('[Loudness] $message');
}

/// Нормализованная огибающая громкости (0..1) с равным шагом по времени.
class LoudnessEnvelope {
  LoudnessEnvelope({required this.pointsPerSecond, required this.points});

  /// Сколько точек огибающей на секунду аудио.
  final double pointsPerSecond;

  /// Точки 0..1, равномерно по времени.
  final List<double> points;

  /// Сила удара 0..1 для каждой точки (0 — удара нет). Считается лениво
  /// из [points], в кэш не пишется: алгоритм можно менять без миграции.
  late final List<double> onsets = computeOnsets(points, pointsPerSecond);

  /// Максимальная сила удара среди точек во временном окне
  /// `(from, to]`. Каждая точка попадает ровно в одно окно, если окна
  /// идут встык, поэтому удар срабатывает один раз, а не размазывается
  /// на несколько кадров. Пустое/обратное окно — 0.
  double onsetBetween(Duration from, Duration to) {
    if (points.isEmpty || to <= from) return 0;
    final a = from.inMicroseconds / 1e6 * pointsPerSecond;
    final b = to.inMicroseconds / 1e6 * pointsPerSecond;
    final start = math.max(a.floor() + 1, 0);
    final end = math.min(b.floor(), onsets.length - 1);
    var best = 0.0;
    for (var i = start; i <= end; i++) {
      if (onsets[i] > best) best = onsets[i];
    }
    return best;
  }

  /// Детектор ударов по огибающей. Удар — резкий подъём, выделяющийся на
  /// фоне соседних точек. Рябь басового жужжания даёт мелкие подъёмы и
  /// отбрасывается; kick и snare дают большие подъёмы и проходят.
  ///
  /// Шаги:
  ///  1. подъём = точка − минимум за последние [_riseLookback] точек;
  ///  2. подъём не меньше [_minRise] и не меньше [_relShare] от самого
  ///     сильного подъёма в окне ±1 с;
  ///  3. точка — локальный максимум огибающей в окне ±[_promHalf] точек;
  ///  4. refractory [_refractoryPts] точек, затем [_decayPts] точек
  ///     хвоста, где новый пик должен быть выше предыдущего;
  ///  5. в «плотных» секциях (> [_denseRate] ударов/с) сила × [_denseFactor];
  ///  6. нормировка по p95 принятых ударов.
  @visibleForTesting
  static List<double> computeOnsets(List<double> points, double pps) {
    final n = points.length;
    if (n < 5 || pps <= 0) return List<double>.filled(n, 0);

    // 1) Подъём относительно недавнего минимума.
    final rise = List<double>.filled(n, 0);
    for (var i = 1; i < n; i++) {
      final lo = math.max(0, i - _riseLookback);
      var low = points[i - 1];
      for (var j = lo; j < i; j++) {
        if (points[j] < low) low = points[j];
      }
      final d = points[i] - low;
      rise[i] = d > 0 ? d : 0;
    }

    final statHalf = math.max(1, (pps * _statWindowSec).round());

    // 2–4) Кандидаты: относительный порог, локальный пик, refractory и
    // затухание. Пока не прошёл хвост предыдущего удара, новый пик
    // засчитывается только если он выше него: восстановление огибающей
    // после kick не становится ложным ударом.
    final accepted = List<bool>.filled(n, false);
    final strength = List<double>.filled(n, 0);
    var last = -(1 << 30);
    var lastPeak = 0.0;
    for (var i = 0; i < n; i++) {
      final r = rise[i];
      if (r < _minRise) continue;
      if (i - last < _refractoryPts) continue;
      if (i - last < _decayPts && points[i] <= lastPeak) continue;

      final lo = math.max(0, i - statHalf);
      final hi = math.min(n - 1, i + statHalf);
      var wmax = 0.0;
      for (var j = lo; j <= hi; j++) {
        if (rise[j] > wmax) wmax = rise[j];
      }
      if (r < _relShare * wmax) continue;

      // Плато: побеждает первая точка.
      var isPeak = true;
      final pLo = math.max(0, i - _promHalf);
      final pHi = math.min(n - 1, i + _promHalf);
      for (var j = pLo; j <= pHi; j++) {
        if (j == i) continue;
        if (j < i ? points[j] >= points[i] : points[j] > points[i]) {
          isPeak = false;
          break;
        }
      }
      if (!isPeak) continue;

      accepted[i] = true;
      strength[i] = r;
      last = i;
      lastPeak = points[i];
    }

    // 5) Префиксные суммы принятых ударов для плотности.
    final prefix = List<int>.filled(n + 1, 0);
    for (var i = 0; i < n; i++) {
      prefix[i + 1] = prefix[i] + (accepted[i] ? 1 : 0);
    }

    // 6) Нормировка по p95 принятых ударов.
    final ok = <double>[];
    for (var i = 0; i < n; i++) {
      if (accepted[i]) ok.add(strength[i]);
    }
    final out = List<double>.filled(n, 0);
    if (ok.isEmpty) return out;
    ok.sort();
    final ref = ok[(ok.length * 0.95).floor().clamp(0, ok.length - 1)];
    if (ref <= 0) return out;

    for (var i = 0; i < n; i++) {
      if (!accepted[i]) continue;
      final lo = math.max(0, i - statHalf);
      final hi = math.min(n - 1, i + statHalf);
      // Делим на фактическую длину окна (в секундах), а не на 2 с: у краёв
      // трека окно обрезано и плотность иначе занижается.
      final winSec = (hi - lo + 1) / pps;
      final rate = (prefix[hi + 1] - prefix[lo]) / winSec;
      final factor = rate > _denseRate ? _denseFactor : 1.0;
      out[i] = math.min(1.0, strength[i] / ref) * factor;
    }
    return out;
  }

  /// Абсолютный минимум подъёма удара (шкала p99 = 1). Подъёмы мельче —
  /// это рябь баса, а не удар.
  static const double _minRise = 0.1;

  /// Хвост удара (точек, ≈250 мс на 32 Гц): внутри него новый пик должен
  /// быть выше предыдущего, иначе это спад/восстановление, а не удар.
  static const int _decayPts = 8;

  /// Сравнение подъёма с минимумом за N предыдущих точек (≈94 мс на 32 Гц).
  static const int _riseLookback = 3;

  /// Полуширина окна локального максимума (точек, ≈125 мс на 32 Гц).
  static const int _promHalf = 4;

  /// Минимальный интервал между ударами (точек, ≈125 мс на 32 Гц).
  static const int _refractoryPts = 4;

  /// Полуширина окна статистики (секунды) для порога и плотности.
  static const double _statWindowSec = 1.0;

  /// Доля от сильнейшего подъёма в окне ±1 с, ниже которой удар не
  /// засчитывается. Относительный порог устойчив там, где медианный
  /// (MAD) на коротком окне даёт завышенный порог.
  static const double _relShare = 0.35;

  /// Плотность ударов (в секунду), выше которой удары считаются рябью.
  static const double _denseRate = 4.5;

  /// Множитель силы в плотных секциях (не ноль: сильнейшие остаются).
  static const double _denseFactor = 0.35;

  /// Временной шаг между соседними точками. Нужен, чтобы взять «предыдущее»
  /// значение для оценки фронта (удара).
  Duration get step => pointsPerSecond > 0
      ? Duration(microseconds: (1000000 / pointsPerSecond).round())
      : const Duration(milliseconds: 250);

  /// Значение огибающей в [position] с линейной интерполяцией соседних
  /// точек. Вне диапазона — крайняя точка.
  double sampleAt(Duration position) {
    if (points.isEmpty) return 0;
    final x = position.inMilliseconds / 1000.0 * pointsPerSecond;
    if (x <= 0) return points.first;
    final i = x.floor();
    if (i >= points.length - 1) return points.last;
    final t = x - i;
    return points[i] + (points[i + 1] - points[i]) * t;
  }

  factory LoudnessEnvelope.fromJson(Map<String, dynamic> json) {
    final sps = (json['sps'] as num?)?.toDouble() ??
        LoudnessEnvelopeService._samplesPerSecond;
    final raw = (json['points'] as List?) ?? const [];
    final points = raw.map((e) {
      final v = e is num ? e.toDouble() : double.tryParse('$e') ?? 0.0;
      return v.clamp(0.0, 1.0);
    }).toList();
    return LoudnessEnvelope(pointsPerSecond: sps, points: points);
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'sps': pointsPerSecond,
        'points': points,
      };
}

/// Синглтон: слушает факты загрузки треков и держит огибающую текущего.
class LoudnessEnvelopeService {
  LoudnessEnvelopeService._();

  static final LoudnessEnvelopeService instance = LoudnessEnvelopeService._();

  /// Разрешение огибающей: точек в секунду. 4 Гц сглаживали удары
  /// барабанов в «смену секций» (250 мс на точку), 16 Гц (62 мс) всё ещё
  /// размазывали фронт бочки на несколько кадров, поэтому 32 Гц (31 мс).
  static const double _samplesPerSecond = 32;

  /// Попыток дождаться прекращения роста файла (RemoteStream) перед сдачей.
  /// Докачка через LockCachingAudioSource может занять больше минуты
  /// (flac / медленная сеть), поэтому 24 × 5 с.
  static const int _maxGrowthChecks = 24;
  static const Duration _growthCheckInterval = Duration(seconds: 5);

  /// Таймаут извлечения: трек на 3 минуты декодируется за ~1–2 с; если
  /// за 30 с результата нет — декодер завис (или файл занят) и молчать
  /// нельзя: логируем и уходим в фолбэк.
  static const Duration _extractionTimeout = Duration(seconds: 30);

  /// Дожидание данных из стрима, когда метод-канал промолчал. К моменту
  /// таймаута данные либо уже в стриме (ждать нечего), либо их нет.
  static const Duration _streamHedgeTimeout = Duration(seconds: 10);

  /// Хост для инициализации нативных стримов плагина: конструктор
  /// [PlayerController] один раз вызывает PlatformStreams.init().
  /// Без этого подписки на стримы падают (LateInitializationError).
  /// Не диспозим: dispose закрывает контроллеры стримов навсегда.
  PlayerController? _streamsHost;

  void _ensureNativeStreams() {
    _streamsHost ??= PlayerController();
  }

  final _envelopeSubject = BehaviorSubject<LoudnessEnvelope?>.seeded(null);
  BehaviorSubject<LoudnessEnvelope?> get _subject => _envelopeSubject;

  /// Огибающая текущего трека: `null` — ещё не готова (анализ идёт) или
  /// платформа не поддерживает извлечение.
  Stream<LoudnessEnvelope?> get envelopeStream => _subject.stream;
  LoudnessEnvelope? get envelope => _subject.value;
  String? _observedTrackId;

  /// Готовая огибающая принадлежит только треку с этим глобальным ID.
  Stream<LoudnessEnvelope?> envelopeForTrack(String trackId) => envelopeStream
      .map((_) => _observedTrackId == trackId ? envelope : null)
      .distinct();

  /// Кэш по «путь|размер» → огибающая (сессия + персистентный JSON на диске).
  final Map<String, LoudnessEnvelope> _cache = {};
  final Set<String> _failedKeys = {};

  /// Лимит сессионного кэша: ~36 КБ на трек (4500 точек), за долгую
  /// сессию без лимита — единицы МБ. Выбрасываются самые старые записи.
  static const int _maxSessionCacheEntries = 48;

  /// Лимит набора «неудачных» ключей (защита от перезапуска бесполезного
  /// анализа в сессии): ключей обычно мало, но ограничим на всякий случай.
  static const int _maxFailedKeys = 256;

  void _trimSessionCaches() {
    while (_cache.length > _maxSessionCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    while (_failedKeys.length > _maxFailedKeys) {
      _failedKeys.remove(_failedKeys.first);
    }
  }

  /// Помечает ключ как неудачный (не перезапускать анализ в сессии).
  void _markFailed(String key) {
    _failedKeys.add(key);
    _trimSessionCaches();
  }

  /// Ключ текущего трека (кэша); эмиссии огибающей валидны только для него.
  String? _currentKey;

  /// Поколение обработки: новые треки отменяют ожидающие таймеры прежних.
  int _generation = 0;

  /// Только Android/iOS: audio_waveforms — мобильный плагин.
  bool get _isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Вызывается из QueueEngine._playIndex для КАЖДОГО загружаемого трека
  /// с тем же источником, что уходит в бэкенд воспроизведения.
  void observeTrack({required Track track, required PlaybackSource source}) {
    if (!_isSupported) return;

    if (_observedTrackId != track.globalId) {
      _observedTrackId = track.globalId;
      _setCurrent(null);
    }
    final gen = ++_generation;

    switch (source) {
      case LocalFile(:final path):
        _log('track "${track.title}" → LocalFile, analyzing $path');
        _beginForFile(gen, path, duration: track.duration, requireStable: false);
      case GrowingFile(:final completion):
        // Ждём финальный путь после переименования .part.
        _log('track "${track.title}" → GrowingFile, waiting for completion');
        unawaited(() async {
          String path;
          try {
            path = await completion;
          } catch (_) {
            _log('growing file completion failed');
            return;
          }
          if (gen != _generation) return;
          _log('growing file finished → $path');
          _beginForFile(gen, path, duration: track.duration, requireStable: false);
        }());
      case RemoteStream(:final cachePath):
        // Файл пишется по мере стриминга: ждём, пока размер перестанет
        // расти (докачался), и только тогда анализируем.
        if (cachePath != null) {
          _log('track "${track.title}" → RemoteStream, waiting for stable '
              'size of $cachePath');
          _beginForFile(gen, cachePath,
              duration: track.duration, requireStable: true);
        } else {
          _log('track "${track.title}" → RemoteStream without cache, '
              'no envelope');
          _setCurrent(null);
        }
      case Hls():
        _log('track "${track.title}" → Hls, no envelope');
        _setCurrent(null);
    }
  }

  /// Устанавливает текущую огибающую: из кэша мгновенно, иначе null
  /// (анализ пойдёт в фоне; по готовности эмиссия — если трек всё ещё текущий).
  void _beginForFile(
    int gen,
    String path, {
    required Duration? duration,
    required bool requireStable,
  }) {
    Future<int?> fileSize() async {
      try {
        return await File(path).length();
      } catch (_) {
        return null;
      }
    }

    unawaited(() async {
      if (requireStable) {
        if (!await _waitUntilStable(gen, fileSize)) {
          _log('file never stabilized, giving up (path: $path)');
          return;
        }
      }
      final size = await fileSize();
      if (gen != _generation) return;
      if (size == null) {
        _log('file missing, no envelope (path: $path)');
        _setCurrent(null);
        return;
      }

      final key = cacheKeyFor(path, size);
      _currentKey = key;

      // 1) Кэш в памяти или на диске — мгновенная эмиссия.
      final cached = _cache[key] ?? await _readDiskCache(key);
      if (gen != _generation) return;
      if (cached != null) {
        _cache[key] = cached;
        _trimSessionCaches();
        _log('envelope from cache ($key), '
            '${cached.points.length} points');
        _setCurrent(cached);
        return;
      }

      // 2) Раньше уже не вышло — не перезапускаем бесполезный анализ.
      if (_failedKeys.contains(key)) {
        _log('envelope previously failed ($key), staying in fallback');
        _setCurrent(null);
        return;
      }

      // Без длительности фиксированное число точек не посчитать:
      // noOfSamplesPerSecond в плагине зовёт нативный getDuration, который
      // для ключей экстрактора никогда не отвечает (вечное зависание).
      if (duration == null) {
        _log('track duration unknown, no envelope');
        _setCurrent(null);
        return;
      }

      _setCurrent(null);
      _log('extracting envelope ($key)...');
      await _analyze(gen, key, path, duration);
    }());
  }

  /// Дождаться, пока размер файла перестанет расти (файл докачался).
  /// `false` — поколение сменилось или файл так и не стабилизировался.
  Future<bool> _waitUntilStable(
    int gen,
    Future<int?> Function() fileSize,
  ) async {
    var previous = await fileSize();
    if (gen != _generation) return false;
    for (var i = 0; i < _maxGrowthChecks; i++) {
      await Future<void>.delayed(_growthCheckInterval);
      if (gen != _generation) return false;
      final current = await fileSize();
      if (current != null && previous != null && current == previous) {
        _log('file size stable at $current bytes '
            '(${i + 1} checks)');
        return true;
      }
      previous = current;
    }
    return false;
  }

  void _setCurrent(LoudnessEnvelope? value) {
    if (!_subject.isClosed) _subject.add(value);
  }

  /// Извлечение + нормализация + запись на диск. Ошибки и зависания
  /// глотаются: фича чисто визуальная и не должна влиять на воспроизведение.
  Future<void> _analyze(
    int gen,
    String key,
    String path,
    Duration duration,
  ) async {
    // Фиксированное число точек: durationSec * pointsPerSecond.
    // НИКОГДА не передавать noOfSamplesPerSecond: внутри плагина оно
    // выливается в нативный getDuration с ключом экстрактора, а нативный
    // хендлер отвечает только за ключи плееров → future висит вечно.
    final noOfSamples =
        (duration.inMilliseconds / 1000.0 * _samplesPerSecond)
            .round()
            .clamp(300, 16000);

    List<double> data;
    final sw = Stopwatch()..start();

    // Извлекаем из КОПИИ файла: оригинал открыт и пишется ExoPlayer'ом
    // (LockCachingAudioSource), и нативный декодер на нём зависает.
    final workPath = await _copyForExtraction(path);
    if (workPath == null) {
      _log('copy for extraction failed, falling back to breath');
      _markFailed(key);
      if (gen == _generation && _currentKey == key) _setCurrent(null);
      return;
    }

    try {
      _ensureNativeStreams();

      // Свежий контроллер на каждый запуск: после таймаута/остановки
      // переиспользованный мог остаться в неконсистентном состоянии.
      final extraction = WaveformExtractionController();

      // Хедж: нативная сторона шлёт накопленный waveform через стрим, но
      // финальный результат метод-канала отправляет только при progress
      // РОВНО 1.0 (value == 1.0F) — при несовпадении расчётного числа
      // точек с реальным он проскакивает 1.0 и результат не приходит
      // никогда. Собираем из стрима полный waveform и используем его,
      // если метод не ответил.
      final streamed = Completer<List<double>>();
      var progress = 0.0;
      final dataSub = extraction.onCurrentExtractedWaveformData.listen((d) {
        if (!streamed.isCompleted &&
            d.isNotEmpty &&
            (d.length >= noOfSamples || progress >= 0.99)) {
          streamed.complete(d);
        }
      });
      final progressSub =
          extraction.onExtractionProgress.listen((value) => progress = value);

      try {
        // Ошибки метода глотаем (→ null/empty): если метод завис, данные
        // возьмём из стрима; если он упал позже — уже не важно.
        final methodResult = await extraction
            .extractWaveformData(path: workPath, noOfSamples: noOfSamples)
            .then<List<double>>((d) => d)
            .timeout(_extractionTimeout)
            .catchError((Object e) => const <double>[]);
        if (methodResult.isNotEmpty) {
          data = methodResult;
        } else {
          final viaStream =
              await streamed.future.timeout(_streamHedgeTimeout).catchError(
                    (Object e) => const <double>[],
                  );
          if (viaStream.isNotEmpty) {
            _log('method call silent, but stream delivered full waveform '
                '(${viaStream.length} points, progress $progress) — using it');
            data = viaStream;
          } else {
            _log('extraction TIMEOUT after ${_extractionTimeout.inSeconds}s '
                '(streamed: 0 points, progress $progress) — falling back '
                'to breath');
            _markFailed(key);
            if (gen == _generation && _currentKey == key) _setCurrent(null);
            return;
          }
        }
      } finally {
        unawaited(dataSub.cancel());
        unawaited(progressSub.cancel());
        unawaited(extraction.stopWaveformExtraction());
        unawaited(_deleteFile(workPath));
      }
    } catch (e) {
      _log('extraction FAILED after ${sw.elapsedMilliseconds} ms: $e');
      _markFailed(key);
      if (gen == _generation && _currentKey == key) _setCurrent(null);
      return;
    }
    if (gen != _generation) return;
    if (data.isEmpty) {
      _log('extraction returned empty waveform');
      _markFailed(key);
      if (gen == _generation && _currentKey == key) _setCurrent(null);
      return;
    }

    // Шаг по времени считаем из факта: точек вышло столько-то на столько
    // секунд (число сэмплов может слегка отличаться от заказанного).
    final pointsPerSecond = data.length / (duration.inMilliseconds / 1000.0);
    final envelope = _normalize(data, pointsPerSecond: pointsPerSecond);
    _cache[key] = envelope;
    _trimSessionCaches();
    if (_currentKey == key) {
      _log('envelope extracted: ${envelope.points.length} points '
          '(${pointsPerSecond.toStringAsFixed(1)} pts/s) '
          'in ${sw.elapsedMilliseconds} ms, emitting');
      _setCurrent(envelope);
    }

    unawaited(_writeDiskCache(key, envelope));
  }

  /// Копия файла для извлечения (работаем только с ней). `null` — копировать
  /// не удалось. Одно извлечение за раз (generation-guard), поэтому имя
  /// фиксированное.
  Future<String?> _copyForExtraction(String sourcePath) async {
    try {
      final dir = await _cacheDir();
      if (dir == null) return null;
      final work = File(
        p.join(dir.path, 'work${p.extension(sourcePath)}'),
      );
      await File(sourcePath).copy(work.path);
      return work.path;
    } catch (e) {
      _log('copy failed: $e');
      return null;
    }
  }

  Future<void> _deleteFile(String path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Перцентиль огибающей, прижимаемый к 1.0 при нормализации. p99 вместо
  /// p95: у «сжатых» по громкости треков почти вся песня сидит у p95, и
  /// разница куплет/припев съедается ещё до гаммы. Высокий перцентиль
  /// растягивает огибающую вниз — тихое становится реально тихим.
  static const double _normalizationPercentile = 0.99;

  /// abs → перцентиль-нормализация ([_normalizationPercentile] → 1.0,
  /// чтобы припев уверенно давал максимум, а тихие фрагменты оставались
  /// в нижней трети шкалы).
  ///
  /// Сглаживание окном 3 применяется только на грубом разрешении: там
  /// точки — «секции», и дрожание между ними не нужно. На 16 Гц окно
  /// съедало бы фронты ударов, из которых считается punch, поэтому пики
  /// остаются как есть.
  static LoudnessEnvelope _normalize(
    List<double> raw, {
    required double pointsPerSecond,
  }) {
    final abs = raw.map((e) => e.abs()).toList();
    final sorted = List<double>.of(abs)..sort();
    final peak =
        sorted[(sorted.length * _normalizationPercentile).floor().clamp(
              0,
              sorted.length - 1,
            )];
    final scale = peak > 0 ? 1.0 / peak : 0.0;

    final normalized = abs
        .map((e) => (e * scale).clamp(0.0, 1.0))
        .toList(growable: false);

    if (pointsPerSecond > 8) {
      return LoudnessEnvelope(
        pointsPerSecond: pointsPerSecond,
        points: normalized,
      );
    }

    final points = <double>[];
    for (var i = 0; i < normalized.length; i++) {
      final prev = i > 0 ? normalized[i - 1] : normalized[i];
      final next = i < normalized.length - 1 ? normalized[i + 1] : normalized[i];
      points.add((prev + 2 * normalized[i] + next) / 4);
    }
    return LoudnessEnvelope(
      pointsPerSecond: pointsPerSecond,
      points: points,
    );
  }

  /// Ключ кэша: путь + размер + версия нормализации. Смена файла
  /// (перезакачка), разрешения (4 → 16 Гц) или алгоритма нормализации
  /// меняет ключ, и старая огибающая пересоздаётся.
  static String cacheKeyFor(String path, int size) {
    final digest = md5.convert(utf8.encode('env_v4|$path|$size'));
    return digest.toString();
  }

  Future<Directory?> _cacheDir() async {
    try {
      final dir = Directory(p.join((await AppPaths.cacheDir()).path, 'loudness'));
      await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<LoudnessEnvelope?> _readDiskCache(String key) async {
    try {
      final dir = await _cacheDir();
      if (dir == null) return null;
      final file = File(p.join(dir.path, '$key.json'));
      if (!await file.exists()) return null;
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return LoudnessEnvelope.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskCache(String key, LoudnessEnvelope envelope) async {
    try {
      final dir = await _cacheDir();
      if (dir == null) return;
      final file = File(p.join(dir.path, '$key.json'));
      await file.writeAsString(jsonEncode(envelope.toJson()), flush: true);
      await _evictDiskCache(dir);
    } catch (_) {
      // Диск может быть недоступен — огибающая просто не переживёт сессию.
    }
  }

  /// Лимит дискового кэша огибающих. Без него каталог растёт навсегда:
  /// ~40–90 КБ JSON на трек, тысячи треков — сотни МБ.
  static const int _maxDiskCacheBytes = 30 * 1024 * 1024;

  /// При превышении лимита удаляются самые старые файлы кэша. Ошибка
  /// эвикции не критична: в худшем случае кэш просто больше лимита.
  Future<void> _evictDiskCache(Directory dir) async {
    try {
      final files = await dir.list().toList();
      var total = 0;
      final stats = <(File, int, DateTime)>[];
      for (final entity in files) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        final stat = await entity.stat();
        total += stat.size;
        stats.add((entity, stat.size, stat.modified));
      }
      if (total <= _maxDiskCacheBytes) return;
      stats.sort((a, b) => a.$3.compareTo(b.$3));
      for (final (file, size, _) in stats) {
        if (total <= _maxDiskCacheBytes) break;
        await file.delete();
        total -= size;
      }
    } catch (_) {}
  }
}
