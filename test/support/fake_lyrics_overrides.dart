import 'dart:async';

import 'package:player/core/lyrics/lyrics_draft.dart';
import 'package:player/core/lyrics/lyrics_override_repository.dart';

/// In-memory подмена [LyricsOverrides] для widget-тестов.
class FakeLyricsOverrides implements LyricsOverrides {
  final Map<String, LyricsDraft> _byId = <String, LyricsDraft>{};
  final StreamController<String> _changes =
      StreamController<String>.broadcast();
  final List<String> saved = <String>[];
  final List<String> resets = <String>[];

  void seed(String globalId, LyricsDraft draft) {
    _byId[globalId] = draft;
  }

  @override
  Future<LyricsDraft?> load(String globalId) async => _byId[globalId];

  @override
  Future<void> save(String globalId, LyricsDraft draft) async {
    _byId[globalId] = draft;
    saved.add(globalId);
    _changes.add(globalId);
  }

  @override
  Future<LyricsDraft?> reset(String globalId) async {
    final old = _byId.remove(globalId);
    if (old != null) {
      resets.add(globalId);
      _changes.add(globalId);
    }
    return old;
  }

  @override
  bool hasOverride(String globalId) => _byId.containsKey(globalId);

  @override
  Stream<String> get changes => _changes.stream;

  void dispose() => _changes.close();
}

/// Пустая подмена для тестов, которым правки не нужны.
class NoopLyricsOverrides implements LyricsOverrides {
  const NoopLyricsOverrides();

  @override
  Future<LyricsDraft?> load(String globalId) async => null;

  @override
  Future<void> save(String globalId, LyricsDraft draft) async {}

  @override
  Future<LyricsDraft?> reset(String globalId) async => null;

  @override
  bool hasOverride(String globalId) => false;

  @override
  Stream<String> get changes => const Stream<String>.empty();
}
