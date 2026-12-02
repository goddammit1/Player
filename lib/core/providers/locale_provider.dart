import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';

/// Язык интерфейса. `system` следует за локалью устройства, `en`/`ru`
/// принудительно выбирают один из поддерживаемых языков.
enum AppLanguage {
  system(null, 'System'),
  english(Locale('en'), 'English'),
  russian(Locale('ru'), 'Русский');

  const AppLanguage(this.locale, this.nativeName);

  /// Явная локаль; `null` — доверить выбор системе.
  final Locale? locale;

  /// Название языка на нём самом — для списка выбора.
  final String nativeName;
}

final appLanguageProvider =
    StateNotifierProvider<AppLanguageNotifier, AppLanguage>((ref) {
      return AppLanguageNotifier();
    });

/// Хранит выбранный язык в `settings` (ключ `app_language`).
///
/// Как и остальные настройки внешнего вида, стартует с системного значения
/// и подтягивает сохранённое асинхронно — MaterialApp перестроится после
/// загрузки.
class AppLanguageNotifier extends StateNotifier<AppLanguage> {
  AppLanguageNotifier({AppLanguage? initial})
    : _persisted = initial ?? AppLanguage.system,
      super(initial ?? AppLanguage.system) {
    _ready = initial == null ? _load() : Future<void>.value();
  }

  static const storageKey = 'app_language';

  @visibleForTesting
  Future<void> get ready => _ready;
  late final Future<void> _ready;

  /// Последнее значение, подтверждённое записью в БД (или чтением).
  /// Откат после ошибки возвращает именно его, а не состояние, которое
  /// успела сменить следующая операция.
  AppLanguage _persisted;

  /// Записи и перечитывания выполняются по очереди: две быстрые смены
  /// языка не должны завершиться в обратном порядке.
  Future<void> _queue = Future<void>.value();

  /// Номер последней запрошенной операции. Устаревшая ошибка не откатывает
  /// более новый выбор.
  int _request = 0;

  /// Читает сохранённый язык до создания `ProviderScope` в `main`, чтобы
  /// первый кадр сразу строился в нужной локали.
  static Future<AppLanguage> loadStored() async {
    try {
      final saved = await AppDatabase.instance.getSetting(storageKey);
      if (saved == null) return AppLanguage.system;
      return AppLanguage.values.firstWhere(
        (value) => value.name == saved,
        orElse: () => AppLanguage.system,
      );
    } catch (_) {
      return AppLanguage.system;
    }
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    // Ошибка одной операции не должна блокировать следующие.
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _load() async {
    final request = _request;
    final saved = await _serialized(loadStored);
    if (request != _request) return;
    _persisted = saved;
    state = saved;
  }

  /// Сохраняет выбор. Операции сериализованы, а откат применяется только
  /// к актуальному выбору: ошибка первой записи не может вернуть язык,
  /// который уже заменили и успели сохранить.
  Future<void> set(AppLanguage language) async {
    if (state == language) return;
    final request = ++_request;
    state = language;
    try {
      await _serialized(
        () => AppDatabase.instance.setSettingStrict(storageKey, language.name),
      );
      _persisted = language;
    } catch (_) {
      // Более новый выбор уже заменил этот; его ошибка не должна
      // показываться пользователю и откатывать актуальное состояние.
      if (request != _request) return;
      state = _persisted;
      rethrow;
    }
  }

  /// Перечитывает значение из БД (например, после импорта бэкапа).
  Future<void> reload() async {
    final request = ++_request;
    final saved = await _serialized(loadStored);
    if (request != _request) return;
    _persisted = saved;
    state = saved;
  }
}
