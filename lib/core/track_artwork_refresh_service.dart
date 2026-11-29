// lib/core/track_artwork_refresh_service.dart
//
// Фоновый поиск обложки после ручного переименования трека.
//
// Пользователь не видит таймер: после Save запрос уходит через debounce,
// повторные сохранения сбрасывают его, а cooldown ограничивает частоту
// обращений к Genius/iTunes (один findArtwork — до 4 вариантов запроса).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/track.dart';
import '../sources/artwork_provider.dart';
import '../sources/source_registry.dart';
import 'artwork_helper.dart';
import 'player_service_interface.dart';
import 'repositories/history_repository.dart';
import 'repositories/playlist_repository.dart';

class TrackArtworkRefreshService {
  TrackArtworkRefreshService({
    required PlayerServiceInterface player,
    Future<String?> Function(Track track)? findArtwork,
    Future<void> Function(Track track, String url)? persistArtwork,
    Duration? debounce,
    Duration? cooldown,
  }) : _player = player {
    _findArtwork = findArtwork ?? _findArtworkDefault;
    _persistArtwork = persistArtwork ?? _persistArtworkDefault;
    _debounce = debounce ?? TrackArtworkRefreshService.debounce;
    _cooldown = cooldown ?? TrackArtworkRefreshService.cooldown;
  }

  static const Duration debounce = Duration(seconds: 5);
  static const Duration cooldown = Duration(seconds: 60);

  final PlayerServiceInterface _player;
  late final Duration _debounce;
  late final Duration _cooldown;
  late final Future<String?> Function(Track track) _findArtwork;
  late final Future<void> Function(Track track, String url) _persistArtwork;

  final StreamController<({String globalId, String artworkUrl})> _updates =
      StreamController<({String globalId, String artworkUrl})>.broadcast();

  /// Найденные обложки: шторка настроек может подхватить результат, пока
  /// она открыта (никакого обратного отсчёта пользователю не показываем).
  Stream<({String globalId, String artworkUrl})> get updates => _updates.stream;

  final Map<String, Timer> _timers = {};
  final Map<String, int> _generations = {};
  final Map<String, DateTime> _lastLookup = {};
  final Set<String> _inFlight = {};
  bool _disposed = false;

  /// Планирует поиск для [track]. Повторный вызов отменяет предыдущий таймер.
  void schedule(Track track, {Duration? delay}) {
    if (_disposed) return;
    final globalId = track.globalId;
    _timers[globalId]?.cancel();
    final generation = (_generations[globalId] ?? 0) + 1;
    _generations[globalId] = generation;
    _timers[globalId] = Timer(delay ?? _debounce, () {
      _timers.remove(globalId);
      unawaited(_run(track, generation));
    });
  }

  Future<void> _run(Track track, int generation) async {
    if (_disposed) return;
    final globalId = track.globalId;
    if (_generations[globalId] != generation) return;
    if (_inFlight.contains(globalId)) return;

    final now = DateTime.now();
    final last = _lastLookup[globalId];
    if (last != null) {
      final remaining = _cooldown - now.difference(last);
      if (remaining > Duration.zero) {
        // Не отбрасываем запрос: переносим его на остаток cooldown.
        schedule(track, delay: remaining);
        return;
      }
    }
    _lastLookup[globalId] = now;
    _inFlight.add(globalId);
    try {
      final url = await _findArtwork(track);
      // Пока запрос летел, могли переименовать ещё раз — старый результат
      // применять нельзя.
      if (_disposed || _generations[globalId] != generation) return;
      if (url == null || url.isEmpty) return;
      await _persistArtwork(track, url);
      if (_disposed || _generations[globalId] != generation) return;
      _updates.add((globalId: globalId, artworkUrl: url));
    } catch (e, st) {
      debugPrint('[TrackArtworkRefresh] $globalId: $e\n$st');
    } finally {
      _inFlight.remove(globalId);
    }
  }

  Future<String?> _findArtworkDefault(Track track) async {
    // Кастомную обложку пользователя поиском не заменяем.
    if (ArtworkHelper.getCustomArtworkSync(track.id) != null) return null;
    try {
      final url = await SourceRegistry.instance
          .get(track.sourceId)
          ?.resolveArtwork(track);
      if (url != null && url.isNotEmpty) return url;
    } catch (_) {
      // Падение источника не мешает фолбэку на Genius/iTunes.
    }
    return ArtworkProvider.instance.findArtwork(
      track.artist,
      track.title,
      preferredSize: 600,
    );
  }

  Future<void> _persistArtworkDefault(Track track, String url) async {
    await _player.updateTrackMetadata(
      track.globalId,
      title: track.title,
      artist: track.artist,
      artworkUrl: url,
    );
    await PlaylistRepository.instance.updateTrackArtwork(track.globalId, url);
    await HistoryRepository.instance.updateTrackArtwork(track.globalId, url);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _updates.close();
  }

  @visibleForTesting
  DateTime? lastLookupForTesting(String globalId) => _lastLookup[globalId];

  @visibleForTesting
  bool isInFlightForTesting(String globalId) => _inFlight.contains(globalId);
}
