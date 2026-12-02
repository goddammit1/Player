// Account generation and guarded identity publication through the credential
// queue. Storage is mocked; no connection or SQLite access is needed here.

import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/soulseek_credentials.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SoulseekCredentials.syncNativeUsername', () {
    late FlutterSecureStoragePlatform previousStorage;

    setUp(() {
      previousStorage = FlutterSecureStoragePlatform.instance;
      FlutterSecureStorage.setMockInitialValues({
        '__soulseek_write_guard__': 'incomplete',
      });
    });

    tearDown(() {
      FlutterSecureStoragePlatform.instance = previousStorage;
    });

    test(
      'a submission error leaves the guard and credential queue intact',
      () async {
        await expectLater(
          SoulseekCredentials.syncNativeUsername(
            (username) async {
              expect(username, isNull);
              throw StateError('submission failed');
            },
            username: 'uncommitted override',
            accountIntent: SoulseekCredentials.accountIntent,
          ),
          throwsStateError,
        );
        expect(await SoulseekCredentials.load(), isNull);
        expect(
          await const FlutterSecureStorage().read(
            key: '__soulseek_write_guard__',
          ),
          'incomplete',
        );
      },
    );

    test(
      'a delayed response releases the queue for credential reads',
      () async {
        final submitted = Completer<void>();
        final reply = Completer<void>();
        addTearDown(() {
          if (!reply.isCompleted) reply.complete();
        });
        final sync = SoulseekCredentials.syncNativeUsername((username) {
          expect(username, isNull);
          submitted.complete();
          return reply.future;
        }, accountIntent: SoulseekCredentials.accountIntent);
        await submitted.future;
        expect(
          await SoulseekCredentials.load().timeout(const Duration(seconds: 2)),
          isNull,
        );
        expect(reply.isCompleted, isFalse);
        reply.complete();
        await sync;
      },
    );
  });

  group('SoulseekCredentials.generateAccount', () {
    test('логин: user_ + 8 hex-символов', () {
      final account = SoulseekCredentials.generateAccount();
      expect(account.username, matches(RegExp(r'^user_[0-9a-f]{8}$')));
    });

    test('пароль: 16 символов без визуально похожих', () {
      final account = SoulseekCredentials.generateAccount();
      expect(account.password.length, 16);
      const allowed =
          'abcdefghijkmnopqrstuvwxyz'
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
      expect(a.username != b.username || a.password != b.password, isTrue);
    });
  });
}
