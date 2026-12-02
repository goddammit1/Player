// lib/core/repositories/track_metadata_repository.dart
//
// Пользовательские переименования треков (artist/title).
//
// Хранятся в таблице `settings` под ключами `track_meta_v1_<globalId>`:
// - не нужна миграция схемы БД;
// - нативная Soulseek-БД не трогается (там нет метода правки метаданных);
// - ключи попадают в полный бэкап (уже экспортируется таблица settings).
//
// У Soulseek `Track.id` — детерминированный cacheKey, поэтому globalId
// стабилен и переживает переименование.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/track.dart';
import '../database/app_database.dart';

/// Одна запись ручного переименования.
class TrackMetadataOverride {
  const TrackMetadataOverride({
    required this.title,
    required this.artist,
    required this.originalTitle,
    required this.originalArtist,
    required this.updatedAt,
  });

  final String title;
  final String artist;

  /// Значения, которые были у трека до первого переименования.
  /// Не меняются при последующих правках — нужны для «Reset to original».
  final String originalTitle;
  final String originalArtist;

  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'title': title,
    'artist': artist,
    'originalTitle': originalTitle,
    'originalArtist': originalArtist,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
  };

  /// Возвращает null для битых записей (в т.ч. с пустым title).
  static TrackMetadataOverride? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final m = decoded.cast<String, dynamic>();
      final title = _text(m['title']);
      if (title.isEmpty) return null;
      final updatedAtMs = m['updatedAtMs'];
      final ms = updatedAtMs is num
          ? updatedAtMs.toInt()
          : DateTime.now().millisecondsSinceEpoch;
      return TrackMetadataOverride(
        title: title,
        artist: _text(m['artist']),
        originalTitle: _text(m['originalTitle']),
        originalArtist: _text(m['originalArtist']),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(ms),
      );
    } catch (e) {
      debugPrint('[TrackMetadataRepository] Bad override record: $e');
      return null;
    }
  }

  static String _text(Object? value) => value is String ? value.trim() : '';
}

/// In-memory слой поверх `settings` с синхронным [apply] для MATERIALIZATION
/// треков (плейлисты, история, очередь, поисковая выдача).
class TrackMetadataRepository {
  TrackMetadataRepository._();
  static final TrackMetadataRepository instance = TrackMetadataRepository._();

  static const String keyPrefix = 'track_meta_v1_';

  final Map<String, TrackMetadataOverride> _byGlobalId = {};
  Future<void>? _initFuture;
  StreamController<String> _changes = StreamController<String>.broadcast();

  /// Поток globalId треков, чьи метаданные изменились. Используется поисковой
  /// выдачей для мгновенного обновления плиток без нового запроса.
  Stream<String> get changes => _changes.stream;

  Future<void> ensureLoaded() {
    _initFuture ??= _load();
    return _initFuture!;
  }

  /// Перечитывает записи из БД (после импорта полного бэкапа).
  Future<void> reload() async {
    _byGlobalId.clear();
    _initFuture = null;
    await ensureLoaded();
  }

  Future<void> _load() async {
    try {
      final rows = await AppDatabase.instance.getSettingsByPrefix(keyPrefix);
      for (final entry in rows.entries) {
        final globalId = entry.key.substring(keyPrefix.length);
        final record = TrackMetadataOverride.tryParse(entry.value);
        if (record == null) continue;
        _byGlobalId[globalId] = record;
      }
    } catch (e, st) {
      debugPrint('[TrackMetadataRepository] Failed to load overrides: $e\n$st');
    }
  }

  /// Применяет override к треку. Без записи возвращает тот же объект.
  Track apply(Track track) {
    final record = _byGlobalId[track.globalId];
    if (record == null) return track;
    if (track.title == record.title &&
        track.artist == record.artist &&
        !track.artistIsFallback) {
      return track;
    }
    final extra = Map<String, dynamic>.of(track.extra)
      ..remove('artistUnknown')
      ..remove('artistIsFallback');
    return track.copyWith(
      title: record.title,
      artist: record.artist,
      extra: extra,
    );
  }

  TrackMetadataOverride? forGlobalId(String globalId) => _byGlobalId[globalId];

  bool hasOverride(String globalId) => _byGlobalId.containsKey(globalId);

  /// Сохраняет переименование. Оригиналы фиксируются при первом сохранении.
  Future<TrackMetadataOverride> save(
    Track track, {
    required String title,
    required String artist,
  }) async {
    await ensureLoaded();
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'must not be empty');
    }
    final globalId = track.globalId;
    final existing = _byGlobalId[globalId];
    final record = TrackMetadataOverride(
      title: normalizedTitle,
      artist: artist.trim(),
      originalTitle: existing?.originalTitle ?? track.title,
      originalArtist: existing?.originalArtist ?? track.artist,
      updatedAt: DateTime.now(),
    );
    await AppDatabase.instance.setSetting(
      '$keyPrefix$globalId',
      jsonEncode(record.toJson()),
    );
    _byGlobalId[globalId] = record;
    _changes.add(globalId);
    return record;
  }

  /// Удаляет override, возвращая удалённую запись (для «Reset to original»).
  Future<TrackMetadataOverride?> reset(String globalId) async {
    await ensureLoaded();
    final existing = _byGlobalId[globalId];
    if (existing == null) return null;
    await AppDatabase.instance.removeSetting('$keyPrefix$globalId');
    _byGlobalId.remove(globalId);
    _changes.add(globalId);
    return existing;
  }

  /// Тестовый хук: положить запись только в память (без обращения к БД).
  @visibleForTesting
  void putForTesting(String globalId, TrackMetadataOverride record) {
    _byGlobalId[globalId] = record;
  }

  /// Тестовый хук: сбросить in-memory состояние, не трогая БД.
  @visibleForTesting
  void resetForTesting() {
    _byGlobalId.clear();
    _initFuture = null;
    _changes.close();
    _changes = StreamController<String>.broadcast();
  }
}
