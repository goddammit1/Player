import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import '../../models/playlist.dart';
import '../../models/track.dart';
import 'playlist_share_limits.dart';

/// Тело запроса и размер JSON до сжатия (для проверки серверных лимитов).
class ShareEncoded {
  const ShareEncoded({required this.body, required this.jsonBytes});

  final Uint8List body;
  final int jsonBytes;
}

/// Формат плейлиста для ссылок «Share link» (сервер `share-server/`).
///
/// Отдельный от [PlaylistBackup]: бэкап хранит плейлист как есть, а здесь
/// уходит только то, что имеет смысл у получателя. Чего нет в JSON,
/// [Playlist.fromJson] заполняет сам (`null` / `{}`), так что ни БД, ни
/// формат бэкапа не меняются.
///
/// ```json
/// {
///   "format": "player_playlist_share",
///   "version": 1,
///   "playlist": { "name": "...", "tracks": [ { "id", "source_id", "title", "artist", ... } ] }
/// }
/// ```
///
/// По сети идёт gzip этого JSON. Валидация на сервере —
/// `share-server/src/validate.ts`, держать форматы в синхроне.
class PlaylistShareCodec {
  PlaylistShareCodec._();

  static const String formatTag = 'player_playlist_share';
  static const int formatVersion = 1;

  /// Поля `Track.extra`, которые переносим в публичный снимок.
  ///
  /// Это не «всё, кроме локального»: в `extra` встречаются временные токены
  /// (SoundCloud `trackAuthorization`) и служебные данные пира. Получателю
  /// нужен только минимум для повторного резолва и загрузки.
  static const Map<String, Set<String>> allowedExtraKeys = {
    'soulseek': {
      'peerUsername',
      'remoteFilename',
      'sizeBytes',
      'alternates',
      'extension',
      'bitrate',
    },
    'soundcloud': {'transcodings'},
    'muzmo': {'streamUrl'},
  };

  /// Размер JSON до сжатия: сервер ограничивает распакованное тело 4 МиБ.
  ///
  /// Проверка идёт до gzip: для снимка сверх лимита не тратим CPU на сжатие.
  /// Бросает [FormatException] с текстом, который можно показать пользователю.
  static ShareEncoded encodeForUpload(
    Playlist playlist, {
    int maxJsonBytes = PlaylistShareLimits.maxJsonBytes,
  }) {
    final share = toShareJson(playlist);
    _validateShare(share);
    final json = utf8.encode(jsonEncode(share));
    if (json.length > maxJsonBytes) {
      throw const FormatException('Playlist is too large to share');
    }
    return ShareEncoded(
      body: Uint8List.fromList(gzip.encode(json)),
      jsonBytes: json.length,
    );
  }

  /// JSON-представление для отправки. Ручной порядок сразу применяется к
  /// трекам; локальная обложка плейлиста, id и дата создания не уходят.
  static Map<String, dynamic> toShareJson(Playlist playlist) => {
    'format': formatTag,
    'version': formatVersion,
    'playlist': {
      'name': playlist.name.trim(),
      'tracks': playlist.applyManualOrder().map(_trackToJson).toList(),
    },
  };

  /// gzip(JSON) — тело `POST /api/p`.
  static Uint8List encode(Playlist playlist) => encodeForUpload(playlist).body;

  /// Разбирает ответ `GET /api/p/:id` (gzip JSON) в плейлист.
  ///
  /// `id` и `createdAt` у результата временные — [PlaylistRepository]
  /// при импорте всё равно назначает новые. Бросает [FormatException],
  /// если данные битые или это не наш формат.
  static Playlist decode(List<int> bytes) {
    final dynamic parsed;
    try {
      parsed = jsonDecode(utf8.decode(gzip.decode(bytes)));
    } catch (_) {
      throw const FormatException('Shared playlist data is corrupted');
    }
    if (parsed is! Map || parsed['format'] != formatTag) {
      throw const FormatException('This link does not point to a playlist');
    }
    final version = parsed['version'];
    if (version is! int || version < 1 || version > formatVersion) {
      throw const FormatException(
        'This playlist was shared from a newer version of the app — update to open it',
      );
    }
    final playlist = parsed['playlist'];
    if (playlist is! Map ||
        playlist['name'] is! String ||
        playlist['tracks'] is! List) {
      throw const FormatException('Shared playlist data is corrupted');
    }

    try {
      return Playlist.fromJson({
        'id': 'shared',
        'name': playlist['name'],
        'created_at_ms': DateTime.now().millisecondsSinceEpoch,
        'tracks': playlist['tracks'],
      });
    } catch (_) {
      throw const FormatException('Shared playlist data is corrupted');
    }
  }

  static Map<String, dynamic> _trackToJson(Track t) {
    final artwork = t.artworkUrl;
    final allowed = allowedExtraKeys[t.sourceId];
    final extra = <String, dynamic>{
      if (allowed != null)
        for (final e in t.extra.entries)
          if (allowed.contains(e.key) && _isJsonValue(e.value)) e.key: e.value,
    };
    return {
      'id': t.id,
      'source_id': t.sourceId,
      'title': t.title,
      'artist': t.artist,
      'duration_ms': ?t.duration?.inMilliseconds,
      // Локальные пути (кастомные обложки) у получателя не существуют.
      if (artwork != null && _isHttpUrl(artwork)) 'artwork_url': artwork,
      'quality_score': ?t.qualityScore,
      'quality_label': ?t.qualityLabel,
      if (extra.isNotEmpty) 'extra': extra,
    };
  }

  static void _validateShare(Map<String, dynamic> share) {
    final playlist = share['playlist'];
    if (playlist is! Map) {
      throw const FormatException('Shared playlist data is corrupted');
    }
    final name = playlist['name'];
    if (name is! String || name.isEmpty) {
      throw const FormatException('Playlist name is required');
    }
    if (name.length > PlaylistShareLimits.maxNameLength) {
      throw const FormatException('Playlist name is too long');
    }
    final tracks = playlist['tracks'];
    if (tracks is! List || tracks.isEmpty) {
      throw const FormatException('Playlist is empty');
    }
    if (tracks.length > PlaylistShareLimits.maxTracks) {
      throw FormatException(
        'Playlist has too many tracks to share '
        '(max ${PlaylistShareLimits.maxTracks})',
      );
    }
    for (var i = 0; i < tracks.length; i++) {
      _validateTrack(tracks[i], i);
    }
  }

  static void _validateTrack(Object? value, int index) {
    final where = 'track #$index';
    if (value is! Map) throw FormatException('$where: expected an object');

    _requiredString(value['id'], '$where.id');
    _requiredString(value['source_id'], '$where.source_id');
    _string(value['title'], '$where.title');
    _string(value['artist'], '$where.artist');

    final duration = value['duration_ms'];
    if (duration != null && (duration is! int || duration < 0)) {
      throw FormatException('$where.duration_ms: invalid');
    }

    final artwork = value['artwork_url'];
    if (artwork != null) {
      if (artwork is! String ||
          artwork.length > PlaylistShareLimits.maxUrlLength) {
        throw FormatException('$where.artwork_url: invalid');
      }
    }

    final score = value['quality_score'];
    if (score != null && score is! int) {
      throw FormatException('$where.quality_score: invalid');
    }
    final label = value['quality_label'];
    if (label != null) _string(label, '$where.quality_label');

    final extra = value['extra'];
    if (extra != null) _validateExtra(extra, '$where.extra');
  }

  static void _validateExtra(Object? value, String where) {
    if (value is! Map) throw FormatException('$where: expected an object');
    _validateExtraValue(value, where, 1, _ExtraBudget());
  }

  static void _validateExtraValue(
    Object? value,
    String where,
    int depth,
    _ExtraBudget budget,
  ) {
    if (++budget.nodes > PlaylistShareLimits.maxExtraNodes) {
      throw FormatException('$where: too many values');
    }
    if (value == null || value is bool) return;
    if (value is num) {
      if (!value.isFinite) throw FormatException('$where: invalid number');
      return;
    }
    if (value is String) {
      if (value.length > PlaylistShareLimits.maxUrlLength) {
        throw FormatException('$where: too long');
      }
      return;
    }
    if (depth > PlaylistShareLimits.maxExtraDepth) {
      throw FormatException('$where: nested too deeply');
    }
    if (value is List) {
      if (value.length > PlaylistShareLimits.maxExtraKeys) {
        throw FormatException('$where: too many items');
      }
      for (var i = 0; i < value.length; i++) {
        _validateExtraValue(value[i], '$where[$i]', depth + 1, budget);
      }
      return;
    }
    if (value is Map) {
      if (value.length > PlaylistShareLimits.maxExtraKeys) {
        throw FormatException('$where: too many keys');
      }
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String ||
            key.isEmpty ||
            key.length > PlaylistShareLimits.maxExtraKeyLength) {
          throw FormatException('$where: invalid key');
        }
        _validateExtraValue(entry.value, '$where.$key', depth + 1, budget);
      }
      return;
    }
    throw FormatException('$where: unsupported value');
  }

  static void _requiredString(Object? value, String where) {
    _string(value, where);
    if ((value as String).isEmpty) throw FormatException('$where: required');
  }

  static void _string(Object? value, String where) {
    if (value is! String) throw FormatException('$where: expected a string');
    if (value.length > PlaylistShareLimits.maxStringLength) {
      throw FormatException('$where: too long');
    }
  }

  static bool _isHttpUrl(String s) {
    final lower = s.toLowerCase();
    return lower.startsWith('https://') || lower.startsWith('http://');
  }

  /// Только то, что переживёт jsonEncode и пройдёт валидацию сервера.
  static bool _isJsonValue(Object? v) {
    if (v == null || v is bool || v is String) return true;
    if (v is num) return v.isFinite;
    if (v is List) return v.every(_isJsonValue);
    if (v is Map) {
      return v.keys.every((k) => k is String) && v.values.every(_isJsonValue);
    }
    return false;
  }
}

class _ExtraBudget {
  int nodes = 0;
}
