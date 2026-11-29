// Тесты нормализации метаданных для онлайн-поиска (OnlineLyrics.Query).

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/lyrics/lyrics_query.dart';

void main() {
  group('LyricsQuery', () {
    test('очищает пробелы и вычисляет длительность в секундах', () {
      final query = LyricsQuery(
        artist: '  Artist  ',
        title: '  Song  ',
        album: '  Album  ',
        duration: const Duration(minutes: 3, seconds: 5, milliseconds: 900),
      );

      expect(query.artist, 'Artist');
      expect(query.title, 'Song');
      expect(query.album, 'Album');
      expect(query.durationSeconds, 185);
      expect(query.valid, isTrue);
    });

    test('убирает аудио-расширение и подчёркивания из названия', () {
      expect(LyricsQuery(title: 'Song.mp3').title, 'Song');
      expect(LyricsQuery(title: 'Song_Name.FLAC').title, 'Song Name');
      expect(LyricsQuery(title: 'no_extension').title, 'no extension');
    });

    test('вытаскивает исполнителя из «Artist - Title»', () {
      final query = LyricsQuery(title: 'Artist - Song');

      expect(query.artist, 'Artist');
      expect(query.title, 'Song');
    });

    test('не трогает дефис в названии при известном исполнителе', () {
      final query = LyricsQuery(artist: 'Artist', title: 'Song - Live');

      expect(query.artist, 'Artist');
      expect(query.title, 'Song - Live');
    });

    test('вырезает декорации official/lyric/video', () {
      expect(LyricsQuery(title: 'Song (Official Video)').title, 'Song');
      expect(LyricsQuery(title: 'Song [Official Audio]').title, 'Song');
      expect(LyricsQuery(title: 'Song (Lyrics)').title, 'Song');
    });

    test('декорация не съедает всё название', () {
      expect(LyricsQuery(title: '(Official Video)').title, '(Official Video)');
    });

    test('пустые поля становятся null; без названия запрос невалиден', () {
      final empty = LyricsQuery(artist: '  ', title: '  ');
      expect(empty.artist, isNull);
      expect(empty.title, isNull);
      expect(empty.valid, isFalse);
    });

    test('ключ кэша нормализует регистр и включает длительность', () {
      final first = LyricsQuery(
        artist: 'Artist',
        title: 'Song',
        duration: const Duration(seconds: 100),
      );
      final same = LyricsQuery(
        artist: 'artist',
        title: 'SONG',
        duration: const Duration(seconds: 100),
      );
      final otherDuration = LyricsQuery(
        artist: 'Artist',
        title: 'Song',
        duration: const Duration(seconds: 101),
      );

      expect(first.key, same.key);
      expect(first.key, isNot(otherDuration.key));
    });
  });
}
