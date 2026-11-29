// lib/core/lyrics/lyrics_providers.dart
//
// Провайдеры слоя текстов песен. Один экземпляр на ProviderScope: память,
// in-flight dedupe и дисковый кэш живут всё время работы приложения.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import 'lyrics_override_repository.dart';
import 'lyrics_service.dart';
import 'lyrics_timing.dart';

final lyricsServiceProvider = Provider<LyricsService>((ref) {
  final service = LyricsService();
  ref.onDispose(service.dispose);
  return service;
});

/// Тип вывода и итоговый сдвиг таймингов; один экземпляр на ProviderScope.
final lyricsTimingProvider =
    StateNotifierProvider<LyricsTimingNotifier, LyricsTimingState>((ref) {
      return LyricsTimingNotifier();
    });

/// Хранилище пользовательских правок текста по globalId.
final lyricsOverridesProvider = Provider<LyricsOverrides>((ref) {
  return LyricsOverrideRepository.instance;
});

/// Компенсация времени реакции при ручной синхронизации, миллисекунды.
const int kLyricsSyncReactionMinMs = 0;
const int kLyricsSyncReactionMaxMs = 500;
const int kLyricsSyncReactionStepMs = 50;
const int kLyricsSyncReactionDefaultMs = 250;

final lyricsSyncReactionProvider =
    StateNotifierProvider<LyricsSyncReactionNotifier, int>((ref) {
      return LyricsSyncReactionNotifier();
    });

/// Активен ли режим ручной синхронизации. Панель lyrics выставляет флаг,
/// а [PlayerControls] подменяет prev/next на −5/+5 секунды.
final lyricsSyncModeProvider = StateProvider<bool>((ref) => false);

class LyricsSyncReactionNotifier extends StateNotifier<int> {
  /// [initialState] используется только в тестах, чтобы не трогать БД.
  LyricsSyncReactionNotifier({int? initialState})
    : super(initialState ?? kLyricsSyncReactionDefaultMs) {
    _ready = initialState == null ? _load() : Future<void>.value();
  }

  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  static const String _key = 'lyrics_sync_reaction_ms';

  Future<void> _load() async {
    try {
      final raw = await AppDatabase.instance.getSetting(_key);
      if (raw == null) return;
      final value = int.tryParse(raw);
      if (value != null) {
        state = value < kLyricsSyncReactionMinMs
            ? kLyricsSyncReactionMinMs
            : value > kLyricsSyncReactionMaxMs
            ? kLyricsSyncReactionMaxMs
            : value;
      }
    } catch (error) {
      debugPrint('[LyricsSyncReaction] Failed to load: $error');
    }
  }

  Future<void> setMilliseconds(int value) async {
    final clamped = value < kLyricsSyncReactionMinMs
        ? kLyricsSyncReactionMinMs
        : value > kLyricsSyncReactionMaxMs
        ? kLyricsSyncReactionMaxMs
        : value;
    state = clamped;
    await AppDatabase.instance.setSetting(_key, '$clamped');
  }

  /// Перечитывает значение из БД (после импорта полного бэкапа).
  Future<void> reload() => _load();
}
