import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/providers/locale_provider.dart';

import '../../setup/test_harness.dart';

void main() {
  TestHarness.ensureInitialized();

  setUp(TestHarness.setUpDb);
  tearDown(TestHarness.tearDownDb);

  test(
    'language defaults to system and persists the explicit choice',
    () async {
      final first = AppLanguageNotifier();
      await first.ready;
      expect(first.state, AppLanguage.system);

      await first.set(AppLanguage.russian);
      expect(first.state, AppLanguage.russian);
      expect(
        await AppDatabase.instance.getSetting(AppLanguageNotifier.storageKey),
        'russian',
      );

      final second = AppLanguageNotifier();
      await second.ready;
      expect(second.state, AppLanguage.russian);

      await second.set(AppLanguage.english);
      expect(second.state, AppLanguage.english);
      expect(second.state.locale, const Locale('en'));
    },
  );

  test('unknown stored language falls back to system', () async {
    await AppDatabase.instance.setSetting(
      AppLanguageNotifier.storageKey,
      'klingon',
    );
    final notifier = AppLanguageNotifier();
    await notifier.ready;
    expect(notifier.state, AppLanguage.system);
  });

  test(
    'reload after an old backup without the key returns to system',
    () async {
      final notifier = AppLanguageNotifier();
      await notifier.ready;
      await notifier.set(AppLanguage.russian);

      // Импорт копии 4.1.0 удаляет настройки, включая app_language.
      await AppDatabase.instance.removeSetting(AppLanguageNotifier.storageKey);
      await notifier.reload();

      expect(notifier.state, AppLanguage.system);
    },
  );

  test('seeded notifier skips the database read', () async {
    final notifier = AppLanguageNotifier(initial: AppLanguage.english);
    await notifier.ready;
    expect(notifier.state, AppLanguage.english);
  });

  test(
    'failed first write does not roll back the later saved choice',
    () async {
      final db = await AppDatabase.instance.database;
      await db.execute('''
      CREATE TRIGGER reject_russian
      BEFORE INSERT ON settings
      WHEN NEW.key = '${AppLanguageNotifier.storageKey}' AND NEW.value = 'russian'
      BEGIN
        SELECT RAISE(ABORT, 'rejected');
      END
    ''');
      addTearDown(() async {
        await db.execute('DROP TRIGGER IF EXISTS reject_russian');
      });

      final notifier = AppLanguageNotifier();
      await notifier.ready;
      expect(notifier.state, AppLanguage.system);

      // Две быстрые смены: первая запись отклоняется триггером, вторая
      // сохраняется. Ошибка первой операции не должна вернуть System.
      final first = notifier.set(AppLanguage.russian);
      final second = notifier.set(AppLanguage.english);

      await first;
      await second;

      expect(notifier.state, AppLanguage.english);
      expect(
        await AppDatabase.instance.getSetting(AppLanguageNotifier.storageKey),
        'english',
      );
    },
  );

  test('latest failed write rolls back to the last saved language', () async {
    final db = await AppDatabase.instance.database;
    await db.execute('''
      CREATE TRIGGER reject_russian
      BEFORE INSERT ON settings
      WHEN NEW.key = '${AppLanguageNotifier.storageKey}' AND NEW.value = 'russian'
      BEGIN
        SELECT RAISE(ABORT, 'rejected');
      END
    ''');
    addTearDown(() async {
      await db.execute('DROP TRIGGER IF EXISTS reject_russian');
    });

    final notifier = AppLanguageNotifier();
    await notifier.ready;
    await notifier.set(AppLanguage.english);

    await expectLater(
      notifier.set(AppLanguage.russian),
      throwsA(isA<Exception>()),
    );

    expect(notifier.state, AppLanguage.english);
    expect(
      await AppDatabase.instance.getSetting(AppLanguageNotifier.storageKey),
      'english',
    );
  });
}
