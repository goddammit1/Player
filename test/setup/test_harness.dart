import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:player/core/database/app_database.dart';

class TestHarness {
  TestHarness._();

  static bool _initialized = false;

  /// Сколько ждём закрытия БД, прежде чем бросить handle.
  ///
  /// В `testWidgets` тело теста живёт в FakeAsync-зоне: реальный sqflite-I/O,
  /// начатый при построении виджета, там не завершается. `close()` ждёт
  /// свой внутренний lock и висит — причём вечно, потому что таймаут
  /// пакета `test` у FakeAsync не тикает. Поэтому закрытие ограничено
  /// по времени, а незакрытое соединение просто отпускается.
  static const Duration _closeTimeout = Duration(seconds: 2);

  /// Текущий temp-каталог. Создаётся один раз в [setUpDb] и удаляется
  /// в [tearDownDb]. Между [setUpDb] и [tearDownDb] можно закрывать и
  /// переоткрывать БД сколько угодно — путь не меняется.
  static String? _currentTempDir;

  static void ensureInitialized({bool noIsolate = false}) {
    if (_initialized) return;
    sqfliteFfiInit();
    // Widget tests using FakeAsync may remove their database directory
    // before an isolate has finished opening it.
    databaseFactory =
        noIsolate ? databaseFactoryFfiNoIsolate : databaseFactoryFfi;
    _initialized = true;
  }

  /// Закрывает БД, но не даёт зависнуть на незавершённой операции.
  static Future<void> _closeCurrentDb() async {
    try {
      await AppDatabase.instance.close().timeout(_closeTimeout);
    } on TimeoutException {
      debugPrint(
        '[TestHarness] AppDatabase.close() не уложился в '
        '${_closeTimeout.inSeconds}s — отпускаем handle '
        '(в тесте осталась незавершённая sqflite-операция)',
      );
      AppDatabase.instance.resetForTesting();
    }
  }

  /// Подключает AppDatabase к временной БД.
  ///
  /// При первом вызове (или после [tearDownDb]) создаёт новый temp-каталог.
  /// Повторные вызовы **без** [tearDownDb] переиспользуют тот же файл,
  /// что позволяет тестировать «переоткрытие БД с сохранением данных».
  static Future<void> setUpDb() async {
    await _closeCurrentDb();
    AppDatabase.testDbPath = null;

    if (_currentTempDir != null) {
      // Повторный вызов: переиспользуем существующий каталог.
      AppDatabase.testDbPath = p.join(_currentTempDir!, 'player_data.db');
      return;
    }

    // Первый вызов: создаём свежий temp-каталог.
    _currentTempDir =
        Directory.systemTemp.createTempSync('player_test_').path;
    AppDatabase.testDbPath = p.join(_currentTempDir!, 'player_data.db');
  }

  static Future<void> tearDownDb() async {
    await _closeCurrentDb();
    AppDatabase.testDbPath = null;
    if (_currentTempDir != null) {
      try {
        await Directory(_currentTempDir!).delete(recursive: true);
      } catch (_) {}
      _currentTempDir = null;
    }
  }
}
