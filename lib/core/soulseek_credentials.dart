// lib/core/soulseek_credentials.dart
//
// Фаза 4 — безопасное хранение учётных данных Soulseek.
//
// Пароль хранится ТОЛЬКО в flutter_secure_storage (Android Keystore) и
// НИКОГДА не попадает в SharedPreferences, SQLite, логи или plain-text.
// Username дополнительно дублируется в SQLite (ключ soulseek_username,
// таблица settings), чтобы экран настроек мог показывать его без
// обращения к Keystore (которое на некоторых устройствах требует
// разблокировки и занимает время).

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'database/app_database.dart';

/// Результат загрузки учётных данных: username + password.
typedef SoulseekCredentialPair = ({String username, String password});

/// Безопасное хранение учётных данных Soulseek.
///
/// Все методы статические; класс не предполагает инстанцирования.
/// Хранилище инициализируется лениво [FlutterSecureStorage].
class SoulseekCredentials {
  SoulseekCredentials._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // ── Ключи secure storage ──
  static const String _keyUsername = 'soulseek_username';
  static const String _keyPassword = 'soulseek_password';
  static const String _keyWriteGuard = '__soulseek_write_guard__';

  // ── Общая очередь записей ──
  static Future<void> _writeTail = Future<void>.value();

  // ── Поколение намерений аккаунта ──
  static int _accountIntent = 0;

  /// Номер текущего намерения сохранить аккаунт: Connect, ручной Save,
  /// Generate account или очистка.
  ///
  /// Экран запоминает его при старте операции: поздний ответ старого
  /// Connect не должен перезаписать аккаунт, который уже сохранили или
  /// с которым выполняется более новый вход.
  static int get accountIntent => _accountIntent;

  /// Начинает новое намерение аккаунта. Все более ранние операции, ещё не
  /// сохранившие учётные данные, становятся неактуальными.
  static int beginAccountIntent() => ++_accountIntent;

  /// Ставит [action] в общую очередь. Операции выполняются строго в порядке
  /// вызова, поэтому последняя запись всегда оставляет своё состояние.
  static Future<T> _enqueue<T>(Future<T> Function() action) {
    final operation = _writeTail.then((_) => action());
    _writeTail = operation.then<void>((_) {}, onError: (_) {});
    return operation;
  }

  // ── Ключ SQLite (только username, для быстрого отображения) ──
  static const String dbKeyUsername = 'soulseek_username';

  /// Генерирует свободный аккаунт Soulseek.
  ///
  /// На сервере Soulseek нет отдельной регистрации: любой свободный логин
  /// и пароль создают аккаунт при первом подключении. Логин — `user_` и
  /// 8 hex-символов, пароль — 16 символов без визуально похожих (0/O, 1/l/I).
  static ({String username, String password}) generateAccount() {
    final random = Random.secure();
    final username =
        'user_${List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join()}';
    const alphabet =
        'abcdefghijkmnopqrstuvwxyz'
        'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final password = List.generate(
      16,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
    return (username: username, password: password);
  }

  /// Загружает учётные данные из secure storage.
  ///
  /// Возвращает `null`, если данных нет или secure storage недоступен.
  /// Чтение идёт через общую очередь: пока `save`/`clear` не завершились,
  /// нельзя увидеть новый логин со старым паролем.
  static Future<SoulseekCredentialPair?> load() {
    return _enqueue(_readCredentials);
  }

  static Future<SoulseekCredentialPair?> _readCredentials() async {
    try {
      final guard = await _storage.read(key: _keyWriteGuard);
      if (guard != null && guard.isNotEmpty) return null;
      final username = await _storage.read(key: _keyUsername);
      final password = await _storage.read(key: _keyPassword);
      if (username == null ||
          username.isEmpty ||
          password == null ||
          password.isEmpty) {
        return null;
      }
      return (username: username, password: password);
    } catch (e) {
      // secure storage может выбросить PlatformException, если Keystore
      // недоступен (например, на эмуляторе без заданного PIN). Не крашим
      // приложение — возвращаем null, UI покажет «введите данные».
      if (kDebugMode) debugPrint('[SoulseekCredentials] load failed: $e');
      return null;
    }
  }

  /// Сохраняет учётные данные в secure storage.
  ///
  /// Username дополнительно пишется в SQLite (ключ [dbKeyUsername]) для
  /// быстрого отображения в UI без разблокировки Keystore. Пароль —
  /// только в secure storage.
  ///
  /// Все записи и очистки идут через общую очередь в порядке вызова.
  /// При сбое посреди записи прежняя пара восстанавливается, чтобы в
  /// хранилище не остались логин и пароль от разных аккаунтов.
  /// Ошибка secure storage или SQLite пробрасывается вызывающему.
  static Future<bool> save({
    required String username,
    required String password,
  }) {
    return _enqueue(() => _writeCredentials(username, password));
  }

  static Future<bool> _writeCredentials(
    String username,
    String password,
  ) async {
    String? previousUsername;
    String? previousPassword;
    String? previousDbUsername;
    var captured = false;
    var hadGuard = false;
    try {
      previousUsername = await _storage.read(key: _keyUsername);
      previousPassword = await _storage.read(key: _keyPassword);
      previousDbUsername = await AppDatabase.instance.getSetting(dbKeyUsername);
      // Если маркер уже стоял, прежняя пара могла быть смешанной: даже
      // удачный откат к ней не делает её пригодной для входа.
      hadGuard =
          (await _storage.read(key: _keyWriteGuard))?.isNotEmpty ?? false;
      captured = true;

      // Маркер незавершённой записи: пока он есть, load() не отдаёт пару,
      // даже если логин и пароль уже относятся к разным аккаунтам.
      await _storage.write(
        key: _keyWriteGuard,
        value: DateTime.now().microsecondsSinceEpoch.toString(),
      );
      await _storage.write(key: _keyUsername, value: username);
      await _storage.write(key: _keyPassword, value: password);

      // Дублируем username в SQLite (безопасно: username — не секрет,
      // его видно другим пользователям Soulseek в любом случае).
      // Ошибка записи должна дойти до вызывающего: иначе save() сообщит
      // об успехе, оставив в secure storage новый аккаунт, а в SQLite —
      // прежний логин.
      await AppDatabase.instance.setSettingStrict(dbKeyUsername, username);
      await _storage.delete(key: _keyWriteGuard);
      return true;
    } catch (e) {
      var restored = false;
      if (captured) {
        restored = await _restoreCredentials(
          previousUsername,
          previousPassword,
        );
        if (restored) {
          restored = await _restoreDbUsername(previousDbUsername);
        }
      }
      // Снимать маркер можно только после того, как оба хранилища вернулись
      // к прежней согласованной паре. Если маркер стоял до записи, прежняя
      // пара уже была недостоверной и защита должна остаться.
      if (restored && !hadGuard) {
        try {
          await _storage.delete(key: _keyWriteGuard);
        } catch (_) {
          // Если маркер не удалился, load() останется закрытым — это
          // безопаснее смешанной пары.
        }
      }
      if (kDebugMode) debugPrint('[SoulseekCredentials] save failed: $e');
      rethrow;
    }
  }

  /// Best-effort откат к прежней паре после неудачной записи.
  ///
  /// Возвращает `true`, только если оба ключа удалось восстановить. При
  /// неудаче маркер незавершённой записи остаётся, и [load] не выдаёт
  /// потенциально смешанную пару.
  static Future<bool> _restoreCredentials(
    String? username,
    String? password,
  ) async {
    var restored = true;
    Future<void> step(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        // Откат не должен маскировать исходную ошибку.
        restored = false;
      }
    }

    await step(() async {
      if (username == null) {
        await _storage.delete(key: _keyUsername);
      } else {
        await _storage.write(key: _keyUsername, value: username);
      }
    });
    await step(() async {
      if (password == null) {
        await _storage.delete(key: _keyPassword);
      } else {
        await _storage.write(key: _keyPassword, value: password);
      }
    });
    return restored;
  }

  /// Возвращает username в SQLite к снимку, снятому до записи.
  ///
  /// Нужен, чтобы откат secure storage не оставил в SQLite логин нового
  /// аккаунта: иначе `loadUsernameQuick()` и синхронизация с нативным слоем
  /// видят другую пару, чем `load()`.
  static Future<bool> _restoreDbUsername(String? username) async {
    try {
      if (username == null) {
        await AppDatabase.instance.removeSetting(dbKeyUsername);
      } else {
        await AppDatabase.instance.setSettingStrict(dbKeyUsername, username);
      }
      return true;
    } catch (_) {
      // Запись могла быть отклонена, но прежнее значение могло и остаться
      // нетронутым (например, INSERT отклонён триггером). Сверяем факт.
      try {
        return await AppDatabase.instance.getSetting(dbKeyUsername) == username;
      } catch (_) {
        return false;
      }
    }
  }

  /// Возвращает username из SQLite (быстро, без Keystore).
  ///
  /// Используется экраном настроек для предзаполнения поля username,
  /// пока пароль ещё не загружен. Возвращает `null`, если данных нет.
  static Future<String?> loadUsernameQuick() async {
    try {
      return await AppDatabase.instance.getSetting(dbKeyUsername);
    } catch (_) {
      return null;
    }
  }

  /// Submits native settings with a username only when the write guard is clear.
  ///
  /// Unlike [loadUsernameQuick], this read is serialized with save/clear. The
  /// callback must submit its request synchronously before its first await;
  /// it must not re-enter this queue. Its response is awaited outside the queue,
  /// so a delayed native reply cannot block saving or clearing credentials.
  /// A missing/unreadable Keystore is not proof that SQLite is committed: omit
  /// identity in that case, while still submitting independent settings.
  static Future<void> syncNativeUsername(
    Future<void> Function(String? username) submit, {
    String? username,
    required int accountIntent,
  }) async {
    final pending = await _enqueue(() async {
      String? committedUsername;
      try {
        final guard = await _storage.read(key: _keyWriteGuard);
        if (guard == null || guard.isEmpty) {
          // An explicit override is valid only for the intent that requested
          // it. In particular, clear() must invalidate a pending old override.
          committedUsername = username != null
              ? (accountIntent == _accountIntent ? username : null)
              : await AppDatabase.instance.getSetting(dbKeyUsername);
        }
      } catch (_) {
        // Identity is fail-closed; port/cache/parallelism still reach native.
      }
      return (
        completion: submit(
          committedUsername == null || committedUsername.isEmpty
              ? null
              : committedUsername,
        ),
      );
    });
    await pending.completion;
  }

  /// Диагностика: проверка secure storage через тот же [FlutterSecureStorage]
  /// (те же AndroidOptions), что и у учётных данных.
  ///
  /// Пишет, читает и удаляет служебный ключ с константным значением.
  /// Учётные данные не читаются: в отчёт попадает только факт их наличия
  /// (containsKey), значения — никогда.
  static Future<String> diagnosticRoundTrip() async {
    const probeKey = '__diagnostics_probe__';
    const probeValue = 'probe';
    final out = StringBuffer();

    Future<bool> step(String name, Future<String?> Function() op) async {
      try {
        final detail = await op();
        out.writeln('[OK]   $name${detail == null ? '' : ': $detail'}');
        return true;
      } catch (e) {
        out.writeln('[FAIL] $name');
        out.writeln(_describeError(e));
        return false;
      }
    }

    await step('stored credentials', () async {
      final hasUsername = await _storage.containsKey(key: _keyUsername);
      final hasPassword = await _storage.containsKey(key: _keyPassword);
      return 'username ${hasUsername ? 'present' : 'absent'}, '
          'password ${hasPassword ? 'present' : 'absent'}';
    });
    final written = await step('write probe', () async {
      await _storage.write(key: probeKey, value: probeValue);
      return null;
    });
    if (written) {
      await step('read probe back', () async {
        final value = await _storage.read(key: probeKey);
        if (value != probeValue) {
          throw StateError(
            value == null
                ? 'read returned null'
                : 'read returned a different value',
          );
        }
        return null;
      });
    }
    await step('delete probe', () async {
      await _storage.delete(key: probeKey);
      return null;
    });
    return out.toString();
  }

  /// PlatformException плагина несёт Java-стек в `details`.
  static String _describeError(Object e) {
    final text = e is PlatformException
        ? 'PlatformException(${e.code}): ${e.message}\n${e.details ?? ''}'
        : e.toString();
    final lines = text.trimRight().split('\n');
    const maxLines = 30;
    return [
      for (final line in lines.take(maxLines)) '       $line',
      if (lines.length > maxLines)
        '       … ${lines.length - maxLines} more lines',
    ].join('\n');
  }

  /// Удаляет и username, и password из всех хранилищ.
  ///
  /// Очистка не пропускается, даже если следом уже стоит более новая запись:
  /// она обязана реально удалить данные, иначе следующая упавшая запись
  /// оставит смешанную пару. Более новая запись выполнится после очистки.
  static Future<void> clear() {
    // Отменяем ещё не завершившиеся сохранения старых входов: поздний ответ
    // Connect не должен вернуть только что удалённый аккаунт.
    _accountIntent++;
    return _enqueue(_clearAll);
  }

  static Future<void> _clearAll() async {
    Object? firstError;
    StackTrace? firstStack;
    Future<void> attempt(Future<void> Function() action) async {
      try {
        await action();
      } catch (e, st) {
        firstError ??= e;
        firstStack ??= st;
      }
    }

    // Пытаемся удалить всё, даже если одно из хранилищ недоступно.
    await attempt(() => _storage.delete(key: _keyUsername));
    await attempt(() => _storage.delete(key: _keyPassword));
    await attempt(() => AppDatabase.instance.removeSetting(dbKeyUsername));
    // Маркер снимаем последним и только при полностью успешной очистке:
    // иначе load() мог бы отдать оставшийся логин с оставшимся паролем.
    if (firstError == null) {
      await attempt(() => _storage.delete(key: _keyWriteGuard));
    }

    if (firstError != null) {
      if (kDebugMode) {
        debugPrint('[SoulseekCredentials] clear failed: $firstError');
      }
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
  }
}
