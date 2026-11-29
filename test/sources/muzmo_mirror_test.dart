// Юнит-тесты настраиваемого зеркала Muzmo (SRC-02).
//
// Проверяются нормализация URL (схема, слэши, query/fragment) и
// переключение источника без перезапуска.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/sources/muzmo_source.dart';

void main() {
  group('MuzmoSource.normalizeBaseUrl', () {
    test('добавляет https:// и убирает завершающие слэши', () {
      expect(
        MuzmoSource.normalizeBaseUrl('rmr.muzmo.cc'),
        'https://rmr.muzmo.cc',
      );
      expect(
        MuzmoSource.normalizeBaseUrl('https://mirror.example/'),
        'https://mirror.example',
      );
      expect(
        MuzmoSource.normalizeBaseUrl('  https://mirror.example///  '),
        'https://mirror.example',
      );
    });

    test('сохраняет http и путь', () {
      expect(
        MuzmoSource.normalizeBaseUrl('http://localhost:8080'),
        'http://localhost:8080',
      );
      expect(
        MuzmoSource.normalizeBaseUrl('https://example.com/muzmo'),
        'https://example.com/muzmo',
      );
    });

    test('отклоняет пустое, невалидное, query и fragment', () {
      expect(MuzmoSource.normalizeBaseUrl(''), isNull);
      expect(MuzmoSource.normalizeBaseUrl('   '), isNull);
      expect(MuzmoSource.normalizeBaseUrl('ftp://example.com'), isNull);
      expect(MuzmoSource.normalizeBaseUrl('https://'), isNull);
      expect(MuzmoSource.normalizeBaseUrl('https://x/?q=1'), isNull);
      expect(MuzmoSource.normalizeBaseUrl('https://x/#frag'), isNull);
    });
  });

  group('MuzmoSource.setBaseUrl', () {
    test('переключает адрес и отклоняет невалидный', () {
      final source = MuzmoSource();
      expect(source.baseUrl, MuzmoSource.defaultBaseUrl);

      expect(source.setBaseUrl('mirror.example'), isTrue);
      expect(source.baseUrl, 'https://mirror.example');

      expect(source.setBaseUrl('not a url'), isFalse);
      expect(source.baseUrl, 'https://mirror.example');

      expect(source.setBaseUrl(MuzmoSource.defaultBaseUrl), isTrue);
      expect(source.baseUrl, MuzmoSource.defaultBaseUrl);
    });
  });
}
