// Юнит-тесты генератора аккаунта Soulseek (SRC-01).
//
// Само подключение и secure storage здесь не затрагиваются: проверяется
// только формат сгенерированной пары, которую экран настроек сохраняет и
// отправляет в натив.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/soulseek_credentials.dart';

void main() {
  group('SoulseekCredentials.generateAccount', () {
    test('логин: user_ + 8 hex-символов', () {
      final account = SoulseekCredentials.generateAccount();
      expect(account.username, matches(RegExp(r'^user_[0-9a-f]{8}$')));
    });

    test('пароль: 16 символов без визуально похожих', () {
      final account = SoulseekCredentials.generateAccount();
      expect(account.password.length, 16);
      const allowed = 'abcdefghijkmnopqrstuvwxyz'
          'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      expect(
        account.password.split('').every(allowed.contains),
        isTrue,
        reason: 'unexpected character in ${account.password}',
      );
      // 0/O, 1/l/I исключены.
      expect(account.password, isNot(contains('0')));
      expect(account.password, isNot(contains('O')));
      expect(account.password, isNot(contains('1')));
      expect(account.password, isNot(contains('l')));
      expect(account.password, isNot(contains('I')));
    });

    test('две генерации не совпадают', () {
      final a = SoulseekCredentials.generateAccount();
      final b = SoulseekCredentials.generateAccount();
      expect(
        a.username != b.username || a.password != b.password,
        isTrue,
      );
    });
  });
}
