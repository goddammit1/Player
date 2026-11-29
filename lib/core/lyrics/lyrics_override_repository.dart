// lib/core/lyrics/lyrics_override_repository.dart
//
// Пользовательские тексты песен и ручная синхронизация.
//
// Хранятся в таблице `settings` под ключами `lyrics_override_v1_<globalId>`:
// - не нужна миграция схемы БД;
// - записи попадают в полный бэкап (уже экспортируется таблица settings);
// - ключ привязан к globalId и переживает переименование трека.
//
// In-memory карта + stream изменений, как у других per-track override.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../database/app_database.dart';
import 'lyrics_draft.dart';

/// Интерфейс для UI и подмен в тестах.
abstract class LyricsOverrides {
  Future<LyricsDraft?> load(String globalId);

  Future<void> save(String globalId, LyricsDraft draft);

  Future<LyricsDraft?> reset(String globalId);

  bool hasOverride(String globalId);

  Stream<String> get changes;
}

/// In-memory слой поверх `settings`.
class LyricsOverrideRepository implements LyricsOverrides {
  LyricsOverrideRepository._();

  static final LyricsOverrideRepository instance = LyricsOverrideRepository._();

  static const String keyPrefix = 'lyrics_override_v1_';

  final Map<String, LyricsDraft> _byGlobalId = <String, LyricsDraft>{};
  Future<void>? _initFuture;
  int _loadGeneration = 0;
  StreamController<String> _changes = StreamController<String>.broadcast();

  /// Поток globalId треков, чьи тексты изменились.
  @override
  Stream<String> get changes => _changes.stream;

  Future<void> ensureLoaded() {
    _initFuture ??= _load();
    return _initFuture!;
  }

  /// Перечитывает записи из БД (после импорта полного бэкапа).
  ///
  /// Эмитит изменения для объединения старых и новых ключей, чтобы открытые
  /// панели обновились без перезапуска.
  Future<void> reload() async {
    final old = _byGlobalId.keys.toSet();
    _byGlobalId.clear();
    _initFuture = null;
    await ensureLoaded();
    final ids = <String>{...old, ..._byGlobalId.keys};
    for (final id in ids) {
      _changes.add(id);
    }
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    try {
      final rows = await AppDatabase.instance.getSettingsByPrefix(keyPrefix);
      if (generation != _loadGeneration) return;
      for (final entry in rows.entries) {
        final globalId = entry.key.substring(keyPrefix.length);
        final draft = LyricsDraft.tryParse(entry.value);
        if (draft == null) continue;
        _byGlobalId[globalId] = draft;
      }
    } catch (error, stack) {
      debugPrint(
        '[LyricsOverrideRepository] Failed to load overrides: $error\n$stack',
      );
    }
  }

  /// Синхронный доступ к загруженному драфту.
  LyricsDraft? forGlobalId(String globalId) => _byGlobalId[globalId];

  @override
  bool hasOverride(String globalId) => _byGlobalId.containsKey(globalId);

  @override
  Future<LyricsDraft?> load(String globalId) async {
    await ensureLoaded();
    return _byGlobalId[globalId];
  }

  /// Сохраняет правки текста/таймингов для трека.
  @override
  Future<void> save(String globalId, LyricsDraft draft) async {
    await ensureLoaded();
    if (!draft.hasAnyText) {
      throw ArgumentError.value(
        draft,
        'draft',
        'must contain at least one line',
      );
    }
    final stored = draft.copyWith(updatedAt: DateTime.now());
    await AppDatabase.instance.setSetting(
      '$keyPrefix$globalId',
      jsonEncode(stored.toJson()),
    );
    _byGlobalId[globalId] = stored;
    _changes.add(globalId);
  }

  /// Удаляет override, возвращая удалённый драфт (для «Reset lyrics»).
  @override
  Future<LyricsDraft?> reset(String globalId) async {
    await ensureLoaded();
    final existing = _byGlobalId.remove(globalId);
    if (existing == null) return null;
    await AppDatabase.instance.removeSetting('$keyPrefix$globalId');
    _changes.add(globalId);
    return existing;
  }

  /// Тестовый хук: положить запись только в память (без обращения к БД).
  @visibleForTesting
  void putForTesting(String globalId, LyricsDraft draft) {
    _byGlobalId[globalId] = draft;
  }

  /// Тестовый хук: сбросить in-memory состояние, не трогая БД.
  @visibleForTesting
  void resetForTesting() {
    _byGlobalId.clear();
    _initFuture = null;
    _loadGeneration++;
    _changes.close();
    _changes = StreamController<String>.broadcast();
  }
}
