// lib/core/network/network_proxy_repository.dart
//
// SRC-03: хранение и применение настроек прокси.
//
// В SQLite (settings) лежат только тип, хост, порт и username. Пароль —
// в системном keystore вместе с отпечатком профиля (тип+host+port+username).
// Поэтому после импорта чужого бэкапа пароль не подставляется к другому
// адресу: профиль с несовпавшим отпечатком не активируется до повторного
// ввода пароля. Пароль не попадает в экспорт полного бэкапа.
//
// Save/Reset сериализованы, а запись секрета и SQLite согласуется с
// откатом при сбое второго хранилища.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../sources/artwork_provider.dart';
import '../../sources/muzmo_source.dart';
import '../../sources/soundcloud_source.dart';
import '../../sources/source_registry.dart';
import '../database/app_database.dart';
import 'proxy_http_client.dart';
import 'proxy_settings.dart';

class ProxySecret {
  const ProxySecret({required this.binding, required this.password});

  final String binding;
  final String password;
}

abstract interface class ProxySecretStore {
  Future<ProxySecret?> readSecret();
  Future<void> writeSecret(ProxySecret? secret);
}

class SecureProxySecretStore implements ProxySecretStore {
  const SecureProxySecretStore();

  static const String _key = 'network_proxy_secret_v2';

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<ProxySecret?> readSecret() async {
    final raw = await _storage.read(key: _key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final binding = decoded['binding'];
      final password = decoded['password'];
      if (binding is! String || password is! String || binding.isEmpty) {
        return null;
      }
      return ProxySecret(binding: binding, password: password);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSecret(ProxySecret? secret) async {
    if (secret == null) {
      await _storage.delete(key: _key);
      return;
    }
    await _storage.write(
      key: _key,
      value: jsonEncode({
        'binding': secret.binding,
        'password': secret.password,
      }),
    );
  }
}

/// Результат загрузки: что лежит в настройках, что реально применено и
/// почему прокси может быть выключен.
class ProxyLoadResult {
  const ProxyLoadResult({
    required this.stored,
    required this.applied,
    this.needsPassword = false,
    this.error,
  });

  final ProxySettings stored;
  final ProxySettings applied;
  final bool needsPassword;
  final String? error;
}

class NetworkProxyException implements Exception {
  const NetworkProxyException(this.message);

  final String message;

  @override
  String toString() => message;
}

class NetworkProxyRepository {
  NetworkProxyRepository({ProxySecretStore? secretStore})
    : _secretStore = secretStore ?? const SecureProxySecretStore();

  static final NetworkProxyRepository instance = NetworkProxyRepository();

  static const String settingsKey = 'network_proxy_v1';

  final ProxySecretStore _secretStore;

  ProxySettings _current = const ProxySettings.direct();
  ProxySettings _stored = const ProxySettings.direct();
  bool _needsPassword = false;
  String? _lastError;

  ProxySettings get current => _current;
  ProxySettings get stored => _stored;
  bool get needsPassword => _needsPassword;
  String? get lastError => _lastError;

  /// Читает настройки из БД и секрет из keystore. Не бросает наружу ошибки
  /// хранилищ: результат несёт applied/stored/needsPassword/error.
  ///
  /// Идёт через общую очередь: чтение не должно менять applied-состояние,
  /// пока Save/Reset ещё пишут настройки.
  Future<ProxyLoadResult> load() => _serialized(_load);

  Future<ProxyLoadResult> _load() async {
    ProxySettings stored;
    String? error;
    try {
      final raw = await AppDatabase.instance.getSetting(settingsKey);
      stored = ProxySettings.tryParse(raw) ?? const ProxySettings.direct();
    } catch (e) {
      stored = const ProxySettings.direct();
      error = 'Could not read network settings';
      debugPrint('[NetworkProxy] settings read failed: $e');
    }

    _stored = stored;
    _needsPassword = false;
    _lastError = error;

    if (stored.isDirect || !stored.hasCredentials) {
      _current = stored;
      return ProxyLoadResult(stored: stored, applied: stored, error: error);
    }

    final binding = _bindingFor(stored);
    ProxySecret? secret;
    try {
      secret = await _secretStore.readSecret();
    } catch (e) {
      debugPrint('[NetworkProxy] secret read failed: $e');
      _needsPassword = true;
      _current = const ProxySettings.direct();
      return ProxyLoadResult(
        stored: stored,
        applied: _current,
        needsPassword: true,
        error: 'Stored proxy password is unavailable',
      );
    }

    if (secret == null ||
        secret.binding != binding ||
        (stored.type == ProxyType.socks5 && secret.password.isEmpty)) {
      final reason = secret == null
          ? 'Proxy password is missing; enter it again'
          : secret.binding != binding
          ? 'Saved password belongs to another proxy; enter it again'
          : 'SOCKS5 password cannot be empty; enter it again';
      _needsPassword = true;
      _current = const ProxySettings.direct();
      return ProxyLoadResult(
        stored: stored,
        applied: _current,
        needsPassword: true,
        error: reason,
      );
    }

    final applied = stored.copyWith(password: secret.password);
    _current = applied;
    return ProxyLoadResult(stored: stored, applied: applied, error: error);
  }

  /// Загружает настройки и применяет их к источникам на старте.
  ///
  /// Вся операция (чтение, подготовка транспорта, смена адаптеров) идёт
  /// через ту же очередь, что Save и Reset: открытие Network во время
  /// сохранения не может применить старый профиль поверх нового.
  Future<ProxyLoadResult> loadAndApply() => _serialized(_loadAndApply);

  Future<ProxyLoadResult> _loadAndApply() async {
    final result = await _load();
    try {
      await _apply(result.applied);
      return result;
    } catch (e) {
      debugPrint('[NetworkProxy] apply failed: $e');
      _current = const ProxySettings.direct();
      _lastError = 'Could not start the proxy; using Direct';
      try {
        await _apply(_current);
      } catch (_) {}
      return ProxyLoadResult(
        stored: result.stored,
        applied: _current,
        needsPassword: result.needsPassword,
        error: _lastError,
      );
    }
  }

  /// Сохраняет и применяет настройки. Бросает [ArgumentError] при
  /// невалидном вводе и [NetworkProxyException] при сбое хранилища.
  Future<void> save(ProxySettings settings) {
    return _serialized(() => _save(settings));
  }

  Future<void> _save(ProxySettings settings) async {
    final validation = settings.validate();
    if (validation != null) throw ArgumentError(validation);

    final normalized = settings.isDirect
        ? const ProxySettings.direct()
        : settings.copyWith(
            host: ProxySettings.normalizeHost(settings.host)!,
            username: settings.username.trim(),
            password: settings.password,
          );

    final previousRaw = await AppDatabase.instance.getSetting(settingsKey);
    final previousSecret = await _readSecretQuietly();
    final previousApplied = _current;

    // Транспорт проверяем до записи: если локальный SOCKS5-прокси не
    // поднимается, настройки не меняются. Адаптеры переводим на новый
    // транспорт сразу: иначе на время записи они оставались бы на уже
    // остановленном старом порту.
    try {
      await prepareProxyTransport(normalized);
      _applyAdapters(normalized);
    } catch (e) {
      await _restoreTransport(previousApplied);
      throw NetworkProxyException('Could not start proxy: $e');
    }

    try {
      if (!normalized.isDirect && normalized.hasCredentials) {
        await _secretStore.writeSecret(
          ProxySecret(
            binding: _bindingFor(normalized),
            password: normalized.password,
          ),
        );
      }
      // Для Direct и прокси без авторизации секрет не нужен: удаляем его
      // после успешной записи SQLite, чтобы недоступный keystore не
      // блокировал сохранение.
      await AppDatabase.instance.setSetting(settingsKey, normalized.toJson());
    } catch (e) {
      // Откат: вернуть прежний секрет и настройки.
      try {
        await _secretStore.writeSecret(previousSecret);
      } catch (_) {}
      try {
        if (previousRaw == null) {
          await AppDatabase.instance.removeSetting(settingsKey);
        } else {
          await AppDatabase.instance.setSetting(settingsKey, previousRaw);
        }
      } catch (_) {}
      await _restoreTransport(previousApplied);
      throw NetworkProxyException('Could not save proxy settings: $e');
    }

    if (normalized.isDirect || !normalized.hasCredentials) {
      try {
        await _secretStore.writeSecret(null);
      } catch (e) {
        debugPrint('[NetworkProxy] stale secret cleanup failed: $e');
      }
    }

    _current = normalized;
    _stored = normalized;
    _needsPassword = false;
    _lastError = null;
  }

  /// Удаляет настройки и возвращает direct-подключение. Возвращает `false`,
  /// если SQLite очищен, но секрет в keystore удалить не удалось.
  Future<bool> reset() {
    return _serialized(_reset);
  }

  Future<bool> _reset() async {
    try {
      await AppDatabase.instance.removeSetting(settingsKey);
    } catch (e) {
      throw NetworkProxyException('Could not reset proxy settings: $e');
    }

    // Сначала возвращаем клиентов на Direct, затем чистим секрет: удаление
    // из keystore может занять время, и адаптеры не должны всё это время
    // смотреть на уже остановленный SOCKS5.
    try {
      await prepareProxyTransport(const ProxySettings.direct());
    } catch (e) {
      debugPrint('[NetworkProxy] transport stop failed: $e');
    }
    _applyAdapters(const ProxySettings.direct());

    var secretCleared = true;
    try {
      await _secretStore.writeSecret(null);
    } catch (e) {
      // Direct уже записан; старый секрет не используется.
      secretCleared = false;
      debugPrint('[NetworkProxy] secret delete failed: $e');
    }

    _current = const ProxySettings.direct();
    _stored = const ProxySettings.direct();
    _needsPassword = false;
    _lastError = null;
    return secretCleared;
  }

  Future<ProxySecret?> _readSecretQuietly() async {
    try {
      return await _secretStore.readSecret();
    } catch (_) {
      return null;
    }
  }

  Future<void> _restoreTransport(ProxySettings settings) async {
    try {
      await prepareProxyTransport(settings);
    } catch (e) {
      debugPrint('[NetworkProxy] transport rollback failed: $e');
    }
    // Адаптеры пересоздаём даже при ошибке транспорта: для Direct/HTTP они
    // не зависят от локального прокси, а для SOCKS5 исправят старый порт,
    // если сервер всё-таки поднялся.
    try {
      _applyAdapters(settings);
    } catch (e) {
      debugPrint('[NetworkProxy] adapter rollback failed: $e');
    }
  }

  Future<void> _apply(ProxySettings settings) async {
    await prepareProxyTransport(settings);
    _applyAdapters(settings);
  }

  void _applyAdapters(ProxySettings settings) {
    final muzmo = SourceRegistry.instance.get('muzmo');
    if (muzmo is MuzmoSource) muzmo.setProxy(settings);

    final soundCloud = SourceRegistry.instance.get('soundcloud');
    if (soundCloud is SoundCloudSource) soundCloud.setProxy(settings);

    ArtworkProvider.instance.setProxy(settings);
  }

  static String _bindingFor(ProxySettings settings) =>
      '${settings.type.id}|${settings.host}|${settings.port}|'
      '${settings.username}';

  Future<void> _tail = Future.value();

  /// Последовательно выполняет save/reset, чтобы поздний Reset не мог
  /// перезаписать только что сохранённый Save.
  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _tail;
    final completer = Completer<T>();
    _tail = completer.future.then<void>((_) {}, onError: (_) {});
    unawaited(
      previous.whenComplete(() async {
        try {
          completer.complete(await action());
        } catch (e, st) {
          completer.completeError(e, st);
        }
      }),
    );
    return completer.future;
  }
}
