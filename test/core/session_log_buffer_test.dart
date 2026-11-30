// Юнит-тесты кольцевого буфера диагностических логов (DIAG-01).
//
// Проверяются: ограничение размера, маскирование секретов и путей,
// многострочные сообщения и наличие шапки в итоговом отчёте.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/session_log_buffer.dart';

void main() {
  setUp(SessionLogBuffer.clear);
  tearDown(SessionLogBuffer.clear);

  group('SessionLogBuffer.sanitize', () {
    test('маскирует имя пользователя в путях Windows', () {
      final out = SessionLogBuffer.sanitize(
        r'C:\Users\goddammit\AppData\Local\Temp\player.log',
      );
      expect(out, r'C:\Users\<user>\AppData\Local\Temp\player.log');
      expect(out, isNot(contains('goddammit')));
    });

    test('маскирует имя пользователя в путях Unix/macOS', () {
      expect(
        SessionLogBuffer.sanitize('/home/alice/Music/track.flac'),
        '/home/<user>/Music/track.flac',
      );
      expect(
        SessionLogBuffer.sanitize('/Users/bob/Library/Caches/x'),
        '/Users/<user>/Library/Caches/x',
      );
    });

    test('маскирует password/token/api_key в key=value', () {
      expect(
        SessionLogBuffer.sanitize('password=hunter2'),
        'password=<redacted>',
      );
      expect(
        SessionLogBuffer.sanitize('access_token: abc.def.ghi'),
        'access_token: <redacted>',
      );
      expect(
        SessionLogBuffer.sanitize('api_key=live_123&user=1'),
        'api_key=<redacted>&user=1',
      );
    });

    test('маскирует Bearer-заголовки и GitHub-токены', () {
      expect(
        SessionLogBuffer.sanitize('Authorization: Bearer abc.def-123'),
        isNot(contains('abc.def-123')),
      );
      expect(
        SessionLogBuffer.sanitize('ghp_${'a' * 36}'),
        '<redacted>',
      );
    });

    test('маскирует частичные токены вида abcd...wxyz', () {
      expect(
        SessionLogBuffer.sanitize('GENIUS_TOKEN готов (len=64, abcd...wxyz).'),
        'GENIUS_TOKEN готов (len=64, <redacted>).',
      );
    });

    test('скрывает Cookie целиком, включая вторую пару', () {
      final out = SessionLogBuffer.sanitize(
        'Cookie: session=abc123; theme=dark; remember=yes',
      );
      expect(out, 'Cookie: <redacted>');
      expect(out, isNot(contains('abc123')));
      expect(out, isNot(contains('theme=dark')));
      expect(out, isNot(contains('remember=yes')));
    });

    test('скрывает Authorization Basic вместе с base64', () {
      final out = SessionLogBuffer.sanitize(
        'Authorization: Basic dXNlcjpwYXNzd29yZA==',
      );
      expect(out, 'Authorization: <redacted>');
      expect(out, isNot(contains('dXNlcjpwYXNzd29yZA==')));
      expect(out, isNot(contains('Basic')));
    });

    test('скрывает пароль в кавычках целиком, вместе с пробелами', () {
      final out = SessionLogBuffer.sanitize(
        'password="correct horse battery staple"',
      );
      expect(out, 'password=<redacted>');
      expect(out, isNot(contains('correct')));
      expect(out, isNot(contains('horse')));
      expect(out, isNot(contains('staple')));
    });

    test('не трогает обычные строки', () {
      const line = 'Search muzmo: "deftones" -> 20 results in 340 ms';
      expect(SessionLogBuffer.sanitize(line), line);
    });
  });

  group('SessionLogBuffer.add', () {
    test('хранит последние maxLines строк и вытесняет старые', () {
      for (var i = 0; i < SessionLogBuffer.maxLines + 5; i++) {
        SessionLogBuffer.add('line $i');
      }
      final lines = SessionLogBuffer.snapshot();
      expect(lines.length, SessionLogBuffer.maxLines);
      expect(lines.first, endsWith('line 5'));
      expect(lines.last, endsWith('line ${SessionLogBuffer.maxLines + 4}'));
    });

    test('многострочное сообщение раскладывается на строки с таймстампом',
        () {
      SessionLogBuffer.add('first\nsecond');
      final lines = SessionLogBuffer.snapshot();
      expect(lines.length, 2);
      expect(lines[0], endsWith('first'));
      expect(lines[1], endsWith('second'));
      // Таймстамп ISO-8601 в начале каждой строки.
      expect(lines[0], matches(RegExp(r'^\d{4}-\d{2}-\d{2}T')));
    });

    test('пустые строки не попадают в буфер', () {
      SessionLogBuffer.add('ok\n\n   \n');
      expect(SessionLogBuffer.snapshot(), hasLength(1));
    });
  });

  group('SessionLogBuffer.buildReport', () {
    test('содержит шапку, источники и секцию логов', () async {
      SessionLogBuffer.add('hello from test');
      final report = await SessionLogBuffer.buildReport();
      expect(report, contains('== Sources =='));
      expect(report, contains('== Session log (1/'));
      expect(report, contains('hello from test'));
      expect(report, contains('Cache limits:'));
    });

    test('отчёт для Copy/Share не содержит подставленных секретов', () async {
      SessionLogBuffer.add(
        'Cookie: session=abc123; theme=dark\n'
        'Authorization: Basic dXNlcjpwYXNzd29yZA==\n'
        'password="correct horse battery staple"\n'
        'normal diagnostic text',
      );
      final report = await SessionLogBuffer.buildReport();
      expect(report, contains('normal diagnostic text'));
      expect(report, contains('Cookie: <redacted>'));
      for (final secret in [
        'abc123',
        'theme=dark',
        'dXNlcjpwYXNzd29yZA==',
        'correct',
        'horse',
        'staple',
      ]) {
        expect(report, isNot(contains(secret)));
      }
    });

    test('отчёт скрывает вложенные заголовки, переносы и разделители',
        () async {
      SessionLogBuffer.add(
        'password="fixture visible_marker cookie=value"\n'
        'password="fixture2\n'
        'multiline_marker"\n'
        'password=;punc_marker\n'
        'normal diagnostic text',
      );
      final report = await SessionLogBuffer.buildReport();
      expect(report, contains('normal diagnostic text'));
      for (final secret in [
        'fixture',
        'visible_marker',
        'cookie=value',
        'multiline_marker',
        'punc_marker',
      ]) {
        expect(report, isNot(contains(secret)), reason: secret);
      }
    });
  });
}
