// lib/core/lyrics/lyrics_query.dart
//
// Приведение метаданных трека к единому виду для поиска текста и ключа кэша.

import 'dart:convert';

/// Параметры поиска: очищенные исполнитель/название/альбом и длительность.
class LyricsQuery {
  factory LyricsQuery({
    String? artist,
    String? title,
    String? album,
    Duration? duration,
  }) {
    var cleanedArtist = _trim(artist);
    var cleanedTitle = _trim(title);

    if (cleanedTitle != null) {
      cleanedTitle = cleanedTitle
          .replaceFirst(_audioExtension, '')
          .replaceAll('_', ' ')
          .trim();
    }

    if (cleanedArtist == null && cleanedTitle != null) {
      final separator = cleanedTitle.indexOf(' - ');
      if (separator > 0) {
        cleanedArtist = _trim(cleanedTitle.substring(0, separator));
        cleanedTitle = _trim(cleanedTitle.substring(separator + 3));
      }
    }

    final finalTitle = _stripDecorations(cleanedTitle);
    final finalArtist = cleanedArtist;
    final finalAlbum = _trim(album);
    final seconds = duration?.inSeconds ?? 0;

    return LyricsQuery._(
      artist: finalArtist,
      title: finalTitle,
      album: finalAlbum,
      durationSeconds: seconds,
      key:
          '${(finalArtist ?? '').toLowerCase()}\u0001'
          '${(finalTitle ?? '').toLowerCase()}\u0001'
          '$seconds',
    );
  }

  const LyricsQuery._({
    required this.artist,
    required this.title,
    required this.album,
    required this.durationSeconds,
    required this.key,
  });

  final String? artist;
  final String? title;
  final String? album;
  final int durationSeconds;

  /// Ключ памяти/диска и дедупликации запросов. Длительность входит в ключ,
  /// чтобы разные версии одноимённых треков не смешивались.
  final String key;

  bool get valid => title != null && title!.isNotEmpty;

  static final RegExp _audioExtension = RegExp(
    r'\.(mp3|m4a|flac|ogg|oga|opus|wav|aac|alac|wma)$',
    caseSensitive: false,
  );

  static final RegExp _decorations = RegExp(
    r'\s*[(\[][^)\]]*(official|lyric|video|audio|visualizer|remaster|hq|hd)[^)\]]*[)\]]',
    caseSensitive: false,
  );

  static String? _trim(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _stripDecorations(String? value) {
    if (value == null) return null;
    final stripped = value.replaceAll(_decorations, '').trim();
    return stripped.isEmpty ? value : stripped;
  }

  @override
  String toString() => jsonEncode({
    'artist': artist,
    'title': title,
    'album': album,
    'duration': durationSeconds,
  });
}
