// lib/core/track_metadata_service.dart
//
// Оркестрация ручного переименования: override → плейлисты → история →
// очередь/MediaItem → инвалидация старого кэша обложки → фоновый поиск.

import 'package:flutter/foundation.dart';

import '../models/track.dart';
import '../sources/artwork_provider.dart';
import 'player_service_interface.dart';
import 'repositories/history_repository.dart';
import 'repositories/playlist_repository.dart';
import 'repositories/track_metadata_repository.dart';
import 'track_artwork_refresh_service.dart';

class TrackMetadataService {
  TrackMetadataService({required this.player, required this.artworkRefresh});

  final PlayerServiceInterface player;
  final TrackArtworkRefreshService artworkRefresh;

  /// Переименовывает трек (или сбрасывает override, если вернулись исходные
  /// значения). Возвращает актуальный [Track], который можно показать в UI.
  Future<Track> rename({
    required Track track,
    required String title,
    required String artist,
  }) async {
    final current = TrackMetadataRepository.instance.apply(track);
    final normalizedTitle = title.trim();
    final normalizedArtist = artist.trim();
    if (normalizedTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'must not be empty');
    }
    if (normalizedTitle == current.title &&
        normalizedArtist == current.artist) {
      return current;
    }

    final existing = TrackMetadataRepository.instance.forGlobalId(
      current.globalId,
    );
    if (existing != null &&
        normalizedTitle == existing.originalTitle &&
        normalizedArtist == existing.originalArtist) {
      // Пользователь вернул исходные имена вручную — это то же, что Reset.
      return (await reset(current)) ?? current;
    }

    final record = await TrackMetadataRepository.instance.save(
      current,
      title: normalizedTitle,
      artist: normalizedArtist,
    );
    final updated = current.copyWith(
      title: record.title,
      artist: record.artist,
    );
    await _propagate(current, updated);
    return updated;
  }

  /// Возвращает трек к исходным artist/title и удаляет override.
  /// null — override не было.
  Future<Track?> reset(Track track) async {
    final current = TrackMetadataRepository.instance.apply(track);
    final record = await TrackMetadataRepository.instance.reset(
      current.globalId,
    );
    if (record == null) return null;
    final restored = current.copyWith(
      title: record.originalTitle,
      artist: record.originalArtist,
    );
    await _propagate(current, restored);
    return restored;
  }

  /// Распространяет уже сохранённые имена по живым сторам. Ошибки отдельных
  /// шагов не отменяют переименование: override в settings — источник истины.
  Future<void> _propagate(Track old, Track next) async {
    final globalId = next.globalId;
    final title = next.title;
    final artist = next.artist;

    await _guarded('playlists', () async {
      await PlaylistRepository.instance.updateTrackMetadata(
        globalId,
        title: title,
        artist: artist,
      );
    });
    await _guarded('history', () async {
      await HistoryRepository.instance.updateTrackMetadata(
        globalId,
        title: title,
        artist: artist,
      );
    });
    await _guarded('player', () async {
      await player.updateTrackMetadata(globalId, title: title, artist: artist);
    });
    await _guarded('artwork cache', () async {
      await ArtworkProvider.instance.forgetCachedArtwork(old.artist, old.title);
    });

    artworkRefresh.schedule(next);
  }

  Future<void> _guarded(String what, Future<void> Function() action) async {
    try {
      await action();
    } catch (e, st) {
      debugPrint('[TrackMetadataService] $what: $e\n$st');
    }
  }
}
