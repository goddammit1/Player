// lib/ui/pages/soulseek_settings_page.dart

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/haptic_helper.dart';
import '../../core/providers.dart';
import '../../core/secure_storage_diagnostics.dart';
import '../../core/soulseek_credentials.dart';
import '../../core/soulseek_settings_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../l10n/known_error_l10n.dart';
import '../../sources/soulseek_models.dart';
import '../../sources/soulseek_platform_channel.dart';
import '../../sources/soulseek_source.dart';
import '../../sources/source_registry.dart';
import '../effects/motion.dart';
import '../effects/page_entrance.dart';
import '../desktop/desktop_layout.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/byte_format.dart';
import '../widgets/grouped_tiles.dart';
import '../widgets/now_playing_overlay.dart';
import '../widgets/snack.dart';
import 'downloads_page.dart';

final SoulseekSettingsRepository _repo = SoulseekSettingsRepository.instance;

enum SoulseekSettingsSection { connection }

class SoulseekSettingsPage extends ConsumerStatefulWidget {
  const SoulseekSettingsPage({super.key, this.initialSection});

  final SoulseekSettingsSection? initialSection;

  @override
  ConsumerState<SoulseekSettingsPage> createState() =>
      _SoulseekSettingsPageState();
}

class _SoulseekSettingsPageState extends ConsumerState<SoulseekSettingsPage> {
  // ── Учётные данные ──
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  String _savedUsername = '';
  String _savedPassword = '';
  bool _accountDirty = false;
  bool _accountTouched = false;
  bool _applyingAccountFields = false;
  String _observedUsername = '';
  String _observedPassword = '';
  int _accountEditRevision = 0;
  late final Future<SoulseekSettings> _initialSettings;
  String _accountName = '';

  // ── Параметры ──
  int _listenPort = SoulseekSettingsRepository.defaultListenPort;
  int _maxParallelDownloads =
      SoulseekSettingsRepository.defaultMaxParallelDownloads;
  bool _preferLossless = SoulseekSettingsRepository.defaultPreferLossless;
  Set<String> _allowedFormats = const {};
  int _maxFileSizeMB = SoulseekSettingsRepository.defaultMaxFileSizeMB;
  int _searchTimeoutSec = SoulseekSettingsRepository.defaultSearchTimeoutSec;
  String _sharingDirectory = '';
  bool _streamingEnabled = SoulseekSettingsRepository.defaultStreamingEnabled;

  // ── Состояние подключения ──
  SoulseekConnectionState _connectionState =
      SoulseekConnectionState.disconnected;
  String? _connectionMessage;
  ProviderSubscription<AsyncValue<SoulseekConnectionEvent?>>? _connectionSub;
  bool _connecting = false;
  bool _showConnectionStatus = false;

  int _connectionGeneration = 0;
  bool _connectInFlight = false;
  int _connectCommand = 0;

  /// Команда, чей результат сейчас должен применяться. `null` — активной
  /// команды нет (после Cancel); отличает отмену от нового Connect.
  int? _desiredCommand;
  final Set<int> _cancelledCommands = <int>{};
  int? _eventSuppressionIntent;
  Future<void> _credentialSaveTail = Future<void>.value();

  /// Логин уже вернул успех, но команда ещё дописывает учётные данные.
  /// Разрыв в этом окне относится к текущему соединению и должен обновить
  /// карточку; защита от поздних событий действует только до успеха.
  bool _connectSucceeded = false;

  /// Номер неудачной попытки, после которой ждём следующую. Хранится
  /// отдельно от [_connectionMessage]: текст повтора — это состояние
  /// прогресса, а не причина ошибки, и его нельзя локализовать повторно.
  int? _retryAttempt;
  int _retryMaxAttempts = 3;

  final Map<String, int> _activeSpeeds = {};
  StreamSubscription<SoulseekTransferEvent>? _transferSub;

  bool _advancedOpen = false;

  static const List<String> _allFormats = [
    'flac',
    'wav',
    'alac',
    'mp3',
    'aac',
    'ogg',
  ];

  bool get _isAvailable => SoulseekPlatformChannel.instance.isAvailable;

  final _connectionSectionKey = GlobalKey();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _usernameController.addListener(_onAccountEdited);
    _passwordController.addListener(_onAccountEdited);
    _initialSettings = _repo.loadAll();
    _loadSettings();
    _subscribeConnection();
    _subscribeTransfers();
    if (widget.initialSection == SoulseekSettingsSection.connection) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToConnection(),
      );
    }
  }

  void _scrollToConnection([int attempt = 0]) {
    if (!mounted) return;
    final ctx = _connectionSectionKey.currentContext;
    if (ctx == null) {
      if (attempt >= 5 || !_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.pixels >= pos.maxScrollExtent) return;
      _scrollController.jumpTo(
        (pos.pixels + pos.viewportDimension).clamp(0.0, pos.maxScrollExtent),
      );
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToConnection(attempt + 1),
      );
      return;
    }
    Scrollable.ensureVisible(
      ctx,
      duration: Motion.duration(context, MotionDurations.routeLong),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _usernameController.removeListener(_onAccountEdited);
    _passwordController.removeListener(_onAccountEdited);
    _usernameController.dispose();
    _passwordController.dispose();
    _connectionSub?.close();
    _transferSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  static bool _isActiveTransfer(SoulseekTransferState s) =>
      s.isActive || s == SoulseekTransferState.prebuffered;

  void _onAccountEdited() {
    final textChanged =
        _observedUsername != _usernameController.text ||
        _observedPassword != _passwordController.text;
    _observedUsername = _usernameController.text;
    _observedPassword = _passwordController.text;
    if (!_applyingAccountFields && textChanged) {
      _accountTouched = true;
      _accountEditRevision++;
    }
    final dirty =
        _usernameController.text.trim() != _savedUsername ||
        _passwordController.text != _savedPassword;
    if (dirty == _accountDirty || !mounted) return;
    setState(() => _accountDirty = dirty);
  }

  /// Заполняет поля аккаунта программно, не отмечая это как правку
  /// пользователя. Нужно для начальной загрузки и очистки: поздний ответ
  /// чтения не должен вернуть данные в уже очищенные пользователем поля.
  void _setAccountFields(String username, String password) {
    _applyingAccountFields = true;
    try {
      _usernameController.text = username;
      _passwordController.text = password;
    } finally {
      _applyingAccountFields = false;
    }
  }

  Future<void> _subscribeTransfers() async {
    if (!_isAvailable) return;
    final platform = SoulseekPlatformChannel.instance;
    Set<String>? seenBeforeSnapshot = {};
    _transferSub = platform.transferEvents.listen((e) {
      final info = e.transfer;
      seenBeforeSnapshot?.add(info.downloadId);
      if (_isActiveTransfer(info.state)) {
        if (_activeSpeeds[info.downloadId] == info.bytesPerSecond) return;
        _activeSpeeds[info.downloadId] = info.bytesPerSecond;
      } else if (_activeSpeeds.remove(info.downloadId) == null) {
        return;
      }
      if (mounted) setState(() {});
    }, onError: (_) {});
    try {
      final active = await platform.getActiveTransfers();
      final seen = seenBeforeSnapshot;
      if (!mounted) return;
      setState(() {
        for (final t in active) {
          if (_isActiveTransfer(t.state) && !seen.contains(t.downloadId)) {
            _activeSpeeds[t.downloadId] = t.bytesPerSecond;
          }
        }
      });
    } catch (_) {
      // Сервис не поднят
    } finally {
      seenBeforeSnapshot = null;
    }
  }

  Future<void> _loadSettings() async {
    // Независимые настройки (включая порт) читаем первыми: медленное
    // открытие Keystore не должно заставлять ручной Connect использовать
    // порт по умолчанию.
    final settings = await _initialSettings;
    if (mounted) {
      setState(() {
        _listenPort = settings.listenPort;
        _maxParallelDownloads = settings.maxParallelDownloads;
        _preferLossless = settings.preferLossless;
        _allowedFormats = settings.allowedFormats;
        _maxFileSizeMB = settings.maxFileSizeMB;
        _searchTimeoutSec = settings.searchTimeoutSec;
        _sharingDirectory = settings.sharingDirectory;
        _streamingEnabled = settings.streamingEnabled;
      });
    }

    _applyFiltersToSource(settings: settings);

    final creds = await SoulseekCredentials.load();
    final usernameQuick = await SoulseekCredentials.loadUsernameQuick();

    if (mounted) {
      setState(() {
        // Пока шла загрузка, пользователь мог начать вводить другой аккаунт
        // или очистить уже введённые поля. Не затираем черновик; настройки
        // уже применены выше.
        final canApplyAccount =
            !_accountTouched &&
            !_accountDirty &&
            _usernameController.text.trim().isEmpty &&
            _passwordController.text.isEmpty;
        if (canApplyAccount) {
          _setAccountFields(
            creds?.username ?? usernameQuick ?? '',
            creds?.password ?? '',
          );
          _savedUsername = _usernameController.text.trim();
          _savedPassword = _passwordController.text;
          _accountName = _savedUsername;
          _accountDirty = false;
          _accountTouched = false;
        }
      });
    }
  }

  Future<void> _applyFiltersToSource({SoulseekSettings? settings}) async {
    final source = SourceRegistry.instance.get('soulseek');
    if (source is! SoulseekSource) return;

    final s =
        settings ??
        SoulseekSettings(
          allowedFormats: _allowedFormats,
          maxFileSizeMB: _maxFileSizeMB,
          preferLossless: _preferLossless,
          searchTimeoutSec: _searchTimeoutSec,
          streamingEnabled: _streamingEnabled,
        );
    await _repo.applyToSource(source, settings: s);
  }

  void _subscribeConnection() {
    if (!_isAvailable) return;
    _connectionSub?.close();
    _connectionSub = ref.listenManual<AsyncValue<SoulseekConnectionEvent?>>(
      soulseekConnectionProvider,
      (_, next) => _onConnectionUpdate(next),
      fireImmediately: true,
    );
  }

  void _onConnectionUpdate(AsyncValue<SoulseekConnectionEvent?> next) {
    if (!mounted) return;
    if (next.hasError) {
      if (_connectInFlight && _retryAttempt != null) return;
      _connectionGeneration++;
      setState(() {
        _retryAttempt = null;
        _connectionState = SoulseekConnectionState.failed;
        _connectionMessage = next.error.toString();
        _connecting = false;
        _showConnectionStatus = true;
      });
      return;
    }
    final event = next.valueOrNull;
    if (event == null) return;
    if (!_connectInFlight &&
        _desiredCommand == null &&
        _cancelledCommands.isNotEmpty &&
        _eventSuppressionIntent == SoulseekCredentials.accountIntent) {
      return;
    }
    if (_connectInFlight &&
        !_connectSucceeded &&
        (event.state == SoulseekConnectionState.disconnected ||
            event.state == SoulseekConnectionState.failed)) {
      // Пока команда ещё не подтвердила вход или идёт retry, поздний
      // DISCONNECTED/FAILED от предыдущей попытки не должен сбрасывать
      // «Retrying…» и Cancel. После успешного входа разрыв уже относится
      // к текущему соединению и должен обновить карточку.
      return;
    }
    // Событие CONNECTED может прийти раньше ответа метода connect.
    // После него разрыв уже относится к текущему соединению и не должен
    // теряться в защите от поздних событий первой попытки.
    if (_connectInFlight && event.state == SoulseekConnectionState.connected) {
      _connectSucceeded = true;
    }
    _connectionGeneration++;
    setState(() {
      if (event.state == SoulseekConnectionState.connected ||
          event.state == SoulseekConnectionState.failed) {
        _retryAttempt = null;
      }
      _connectionState = event.state;
      // A late FAILED message from the previous attempt must not sit under the
      // new CONNECTING label ("Подключение… / Не удалось подключиться").
      _connectionMessage = event.state == SoulseekConnectionState.connecting
          ? null
          : event.message;
      if (event.state != SoulseekConnectionState.disconnected) {
        _showConnectionStatus = true;
      }
      switch (event.state) {
        case SoulseekConnectionState.connected:
        case SoulseekConnectionState.disconnected:
        case SoulseekConnectionState.failed:
        case SoulseekConnectionState.reconnecting:
          _connecting = false;
        case SoulseekConnectionState.connecting:
          break;
      }
    });
  }

  // ── Действия ──

  /// Известные причины подключения переводим; неизвестный английский текст
  /// заменяем понятным «Не удалось подключиться», а не показываем как есть.
  String _localizedSoulseekMessage(AppLocalizations l10n, String message) {
    final localized = localizeKnownErrorOrNull(l10n, message);
    if (localized != null) return localized;
    return message.isNotEmpty ? l10n.soulseekConnectFailedDefault : message;
  }

  Future<void> _connect({
    String? username,
    String? password,
    int? accountIntent,
  }) async {
    if (!_isAvailable) return;
    final l10n = context.l10n;

    final effectiveUsername = username ?? _usernameController.text.trim();
    final effectivePassword = password ?? _passwordController.text;

    if (effectiveUsername.isEmpty || effectivePassword.isEmpty) {
      HapticHelper.error(ref: ref);
      if (mounted) showSnack(context, l10n.soulseekEnterCredentials);
      return;
    }

    // Намерение могло быть выдано до ожидания (Save and reconnect). Если за
    // это время уже начали новый вход или очистку, старая команда не должна
    // перехватывать управление и отправлять свой аккаунт последним.
    if (accountIntent != null &&
        accountIntent != SoulseekCredentials.accountIntent) {
      return;
    }
    final intent = accountIntent ?? SoulseekCredentials.beginAccountIntent();

    final generation = ++_connectionGeneration;
    final command = ++_connectCommand;
    _desiredCommand = command;
    bool cancelled() => command != _connectCommand;

    _connectInFlight = true;
    _connectSucceeded = false;
    setState(() {
      _showConnectionStatus = true;
      _accountName = effectiveUsername;
      _connecting = true;
      _retryAttempt = null;
      _connectionState = SoulseekConnectionState.connecting;
      _connectionMessage = null;
    });

    const maxAttempts = 3;
    const retryDelay = Duration(seconds: 2);

    SoulseekConnectionInfo? info;
    SoulseekException? lastError;
    var successGeneration = 0;

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (cancelled() || intent != SoulseekCredentials.accountIntent) break;
      try {
        final result = await _connectOnce(
          effectiveUsername,
          effectivePassword,
          cancelled: cancelled,
          accountIntent: intent,
        );
        if (result == null) break;
        info = result;
        successGeneration = _connectionGeneration;
        break;
      } on SoulseekException catch (e) {
        lastError = e;
        final effectiveRetryable = e.retryable || e.isServiceBindRace;
        final canRetry = effectiveRetryable && attempt < maxAttempts;
        if (!canRetry ||
            cancelled() ||
            intent != SoulseekCredentials.accountIntent) {
          break;
        }
        if (mounted) {
          setState(() {
            _retryAttempt = attempt;
            _retryMaxAttempts = maxAttempts;
            _connectionState = SoulseekConnectionState.connecting;
            _connectionMessage = null;
            _connecting = true;
            _showConnectionStatus = true;
          });
        }
        await Future<void>.delayed(retryDelay);
      } catch (e) {
        lastError = SoulseekException(
          'CONNECT_FAILED',
          l10n.soulseekConnectFailedDefault,
        );
        break;
      }
    }

    if (cancelled()) {
      if (_desiredCommand == null &&
          intent == SoulseekCredentials.accountIntent) {
        if (info != null) {
          await _disconnectQuietly();
          // Пока шёл нативный disconnect, пользователь мог начать новый
          // Connect и получить CONNECTED. Старая команда не должна сбросить
          // защиту нового соединения уже после ожидания. Новый вход на
          // другой странице — такая же причина не трогать общий мост.
          if (_desiredCommand != null ||
              intent != SoulseekCredentials.accountIntent) {
            _cancelledCommands.remove(command);
            return;
          }
        }
        _connectSucceeded = false;
      }
      _cancelledCommands.remove(command);
      return;
    }

    // Успех зафиксирован до записи в secure storage: если соединение
    // оборвётся, пока идёт запись, событие разрыва должно победить.
    // Общий флаг поднимает только актуальная команда; отменённая не должна
    // снимать защиту нового Connect.
    if (command != _connectCommand ||
        intent != SoulseekCredentials.accountIntent) {
      _releaseStaleCommand(command);
      return;
    }
    if (info != null) _connectSucceeded = true;
    final saved =
        info == null ||
        await _trySaveCredentials(
          effectiveUsername,
          effectivePassword,
          command: command,
          accountIntent: intent,
        );

    // Пока шла запись, пользователь мог отменить команду или начать новый
    // Connect. Старая команда не должна завершать чужую загрузку и менять
    // состояние карточки.
    if (command != _connectCommand ||
        intent != SoulseekCredentials.accountIntent) {
      _releaseStaleCommand(command);
      return;
    }

    _connectInFlight = false;
    _connectSucceeded = false;
    _desiredCommand = null;
    if (!mounted) return;

    final stale = generation != _connectionGeneration;
    final eventsAfterSuccess = successGeneration != _connectionGeneration;

    if (info != null) {
      HapticHelper.success(ref: ref);
      final connected = info;
      setState(() {
        // Старый успешный ответ не должен перебивать более свежее
        // автопереподключение (RECONNECTING/CONNECTING после ответа).
        if (!stale ||
            (!eventsAfterSuccess &&
                _connectionState == SoulseekConnectionState.connecting)) {
          _connectionState = connected.state;
          _connectionMessage = null;
        }
        _retryAttempt = null;
        _connecting = false;
      });
      if (!saved) {
        showErrorSnack(context, l10n.soulseekConnectedCredsNotSaved);
      }
    } else {
      HapticHelper.error(ref: ref);
      final e =
          lastError ??
          SoulseekException(
            'CONNECT_FAILED',
            l10n.soulseekConnectFailedDefault,
          );
      final localized = _localizedSoulseekMessage(l10n, e.message);
      setState(() {
        if (_connectionState != SoulseekConnectionState.connected) {
          _connectionState = SoulseekConnectionState.failed;
          _connectionMessage = e.message;
        }
        _retryAttempt = null;
        _connecting = false;
      });
      showSnack(context, l10n.soulseekConnectionFailed(localized));
    }
  }

  /// Освобождает локальные флаги команды, которая устарела из-за смены
  /// общего поколения аккаунта (очистка или вход на другой странице).
  void _releaseStaleCommand(int command) {
    _cancelledCommands.remove(command);
    if (command != _connectCommand || _desiredCommand != command) return;
    _connectInFlight = false;
    _connectSucceeded = false;
    _desiredCommand = null;
    _connecting = false;
    _connectionGeneration++;
    if (!mounted) return;
    setState(() {
      // A newer account may already have published its live state while this
      // page's obsolete command was awaiting storage or a native reply.
      if (_connectionState == SoulseekConnectionState.connecting) {
        _connectionState = SoulseekConnectionState.disconnected;
        _connectionMessage = null;
        _showConnectionStatus = false;
      }
      _retryAttempt = null;
    });
  }

  Future<bool> _trySaveCredentials(
    String username,
    String password, {
    int? command,
    int? accountIntent,
  }) {
    // Ручной Save или Generate account тоже начинает новое намерение
    // аккаунта: поздний ответ старого Connect не должен перезаписать его.
    // Для Connect номер уже выдан в начале команды.
    final intent = accountIntent ?? SoulseekCredentials.beginAccountIntent();
    // Записи идут строго по очереди: поздняя команда не должна проиграть
    // гонку более ранней и оставить в хранилище старый аккаунт.
    final operation = _credentialSaveTail.then((_) async {
      if (command != null && command != _connectCommand) return false;
      // Новый Connect/Save (в том числе на другой странице) или очистка уже
      // сделали этот вход устаревшим. Проверяем непосредственно перед
      // вызовом save, без await между проверкой и постановкой в очередь.
      if (intent != SoulseekCredentials.accountIntent) return false;
      try {
        final written = await SoulseekCredentials.save(
          username: username,
          password: password,
        );
        if (!written) return false;
        if (command != null && command != _connectCommand) return false;
        if (intent != SoulseekCredentials.accountIntent) return false;
        try {
          await _repo.syncToNative();
        } catch (_) {
          // Синхронизация с нативным слоем — best-effort.
        }
        if (command != null && command != _connectCommand) return false;
        if (intent != SoulseekCredentials.accountIntent) return false;
        _savedUsername = username;
        _savedPassword = password;
        _onAccountEdited();
        return true;
      } catch (e) {
        if (kDebugMode) debugPrint('[Soulseek] credentials not saved: $e');
        return false;
      }
    });
    _credentialSaveTail = operation.then<void>((_) {}, onError: (_) {});
    return operation;
  }

  Future<void> _saveAccount() async {
    final l10n = context.l10n;
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    if (username.isEmpty || password.isEmpty) {
      HapticHelper.error(ref: ref);
      showSnack(context, l10n.soulseekEnterCredentials);
      return;
    }
    FocusScope.of(context).unfocus();
    if (_connectionState == SoulseekConnectionState.connected) {
      // Save подтверждает новое намерение аккаунта до переподключения:
      // поздний ответ старого Connect уже не должен его перезаписать.
      // Номер сохраняем и передаём в _connect: если за время разрыва
      // пользователь подтвердил другую пару, этот вход станет устаревшим
      // и не получит новый номер в обход более позднего.
      final intent = SoulseekCredentials.beginAccountIntent();
      await _disconnectQuietly();
      if (!mounted) return;
      if (intent != SoulseekCredentials.accountIntent) return;
      await _connect(
        username: username,
        password: password,
        accountIntent: intent,
      );
      return;
    }
    final intent = SoulseekCredentials.beginAccountIntent();
    final saved = await _trySaveCredentials(
      username,
      password,
      accountIntent: intent,
    );
    if (!mounted || intent != SoulseekCredentials.accountIntent) return;
    if (saved) {
      HapticHelper.success(ref: ref);
      showSnack(context, l10n.soulseekSaved);
    } else {
      HapticHelper.error(ref: ref);
      showErrorSnack(context, l10n.soulseekCredsNotSaved);
    }
  }

  /// Генерирует случайный свободный аккаунт Soulseek, сохраняет его и
  /// сразу подключается. В Soulseek нет регистрации на сайте: любой
  /// свободный логин и пароль регистрируются при первом подключении.
  Future<void> _generateAccount() async {
    final l10n = context.l10n;
    final typedUsername = _usernameController.text.trim();
    final hasRealCredential =
        _passwordController.text.isNotEmpty ||
        (typedUsername.isNotEmpty && typedUsername != _savedUsername);
    if (hasRealCredential) {
      final confirmed = await showAppConfirmDialog(
        context: context,
        title: l10n.soulseekGenerateTitle,
        subtitle: l10n.soulseekGenerateBody,
        confirmLabel: l10n.soulseekGenerate,
      );
      if (confirmed != true || !mounted) return;
    }

    HapticHelper.medium(ref: ref);
    final account = SoulseekCredentials.generateAccount();
    final username = account.username;
    final password = account.password;

    _usernameController.text = username;
    _passwordController.text = password;
    setState(() => _obscurePassword = true);

    final intent = SoulseekCredentials.beginAccountIntent();
    final saved = await _trySaveCredentials(
      username,
      password,
      accountIntent: intent,
    );
    if (!mounted || intent != SoulseekCredentials.accountIntent) return;
    if (!saved) {
      HapticHelper.error(ref: ref);
      showErrorSnack(context, l10n.soulseekAccountGeneratedNotSaved);
      return;
    }
    showSnack(context, l10n.soulseekAccountCreated(username));
    await _connect(
      username: username,
      password: password,
      accountIntent: intent,
    );
  }

  Future<void> _cancelConnect() async {
    HapticHelper.weak(ref: ref);
    if (!_connectInFlight) {
      await _disconnect();
      return;
    }
    _connectCommand++;
    _cancelledCommands.add(_connectCommand - 1);
    _eventSuppressionIntent = SoulseekCredentials.accountIntent;
    _desiredCommand = null;
    _connectInFlight = false;
    _connectSucceeded = false;
    _connectionGeneration++;
    setState(() {
      _connectionState = SoulseekConnectionState.disconnected;
      _connectionMessage = null;
      _retryAttempt = null;
      _connecting = false;
      _showConnectionStatus = false;
    });
    await _disconnectQuietly();
  }

  Future<void> _disconnectQuietly() async {
    try {
      await SoulseekPlatformChannel.instance.disconnect();
    } catch (_) {}
  }

  Future<SoulseekConnectionInfo?> _connectOnce(
    String username,
    String password, {
    bool Function()? cancelled,
    int? accountIntent,
  }) async {
    bool obsolete() =>
        (cancelled?.call() ?? false) ||
        (accountIntent != null &&
            accountIntent != SoulseekCredentials.accountIntent);
    if (obsolete()) return null;
    // Only wait for SQLite settings; secure storage may still be locked.
    await _initialSettings;
    if (obsolete()) return null;
    await SoulseekPlatformChannel.instance.startService();
    // startService может завершиться уже после Cancel или нового Connect
    // (в том числе на другой странице). В этом случае старую команду нельзя
    // отправлять в натив: иначе она войдёт старым логином поверх нового.
    if (cancelled?.call() ?? false) return null;
    if (accountIntent != null &&
        accountIntent != SoulseekCredentials.accountIntent) {
      return null;
    }
    return SoulseekPlatformChannel.instance.connect(
      username: username,
      password: password,
      listenPort: _listenPort,
    );
  }

  Future<void> _disconnect() async {
    if (!_isAvailable) return;
    final l10n = context.l10n;
    HapticHelper.weak(ref: ref);
    final generation = ++_connectionGeneration;
    try {
      await SoulseekPlatformChannel.instance.disconnect();
      if (mounted) {
        if (generation == _connectionGeneration) {
          setState(() {
            _connectionState = SoulseekConnectionState.disconnected;
            _connectionMessage = null;
            _showConnectionStatus = false;
          });
        }
        showSnack(context, l10n.soulseekDisconnected);
      }
    } catch (e) {
      if (mounted) showSnack(context, l10n.soulseekDisconnectFailed);
    }
  }

  Future<void> _clearCredentials() async {
    final l10n = context.l10n;
    HapticHelper.medium(ref: ref);
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: l10n.soulseekClearTitle,
      subtitle: l10n.soulseekClearBody,
      confirmLabel: l10n.clear,
      isDestructive: true,
    );
    if (confirmed != true) {
      HapticHelper.weak(ref: ref);
      return;
    }

    if (!mounted) return;
    // Forgetting saved credentials must leave an established connection live.
    // Invalidate pending work immediately, before storage can block or fail.
    final wasConnecting =
        _connectInFlight &&
        _connectionState != SoulseekConnectionState.connected;
    if (_connectInFlight) {
      if (wasConnecting) _cancelledCommands.add(_connectCommand);
      _connectCommand++;
    }
    _desiredCommand = null;
    _connectInFlight = false;
    _connectSucceeded = false;
    if (wasConnecting) {
      _connectionGeneration++;
      setState(() {
        _connectionState = SoulseekConnectionState.disconnected;
        _connectionMessage = null;
        _retryAttempt = null;
        _connecting = false;
        _showConnectionStatus = false;
      });
      unawaited(_disconnectQuietly());
    }

    final revision = _accountEditRevision;
    _accountTouched = true;
    final clearing = SoulseekCredentials.clear();
    final intent = SoulseekCredentials.accountIntent;
    if (wasConnecting) _eventSuppressionIntent = intent;
    try {
      await clearing;
      if (!mounted || intent != SoulseekCredentials.accountIntent) return;
      HapticHelper.confirmDelete(ref: ref);
      setState(() {
        _savedUsername = '';
        _savedPassword = '';
        if (_accountEditRevision == revision) _setAccountFields('', '');
        _accountDirty =
            _usernameController.text.trim().isNotEmpty ||
            _passwordController.text.isNotEmpty;
      });
      showSnack(context, l10n.soulseekCredsCleared);
    } catch (_) {
      if (!mounted || intent != SoulseekCredentials.accountIntent) return;
      HapticHelper.error(ref: ref);
      showSnack(context, l10n.soulseekClearFailed);
    }
  }

  // ── Персист (SQLite) ──

  Future<void> _editListenPort() async {
    final l10n = context.l10n;
    HapticHelper.light(ref: ref);
    final text = await showAppInputDialog(
      context: context,
      title: l10n.listenerPort,
      subtitle: l10n.listenerPortSubtitle,
      initialValue: '$_listenPort',
      hintText: '${SoulseekSettingsRepository.defaultListenPort}',
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    );
    if (text == null || !mounted) return;
    final port = int.tryParse(text);
    if (port == null || port < 1 || port > 65535) {
      HapticHelper.error(ref: ref);
      showErrorSnack(context, l10n.validationPort);
      return;
    }
    if (port == _listenPort) return;
    HapticHelper.success(ref: ref);
    setState(() => _listenPort = port);
    await _repo.setListenPort(port);
  }

  Future<void> _updateMaxParallel(int value) async {
    setState(() => _maxParallelDownloads = value);
    await _repo.setMaxParallelDownloads(value);
  }

  Future<void> _toggleStreaming(bool value) async {
    HapticHelper.light(ref: ref);
    setState(() => _streamingEnabled = value);
    await _repo.setStreamingEnabled(value);
    await _applyFiltersToSource();
  }

  Future<void> _togglePreferLossless(bool value) async {
    HapticHelper.light(ref: ref);
    setState(() => _preferLossless = value);
    await _repo.setPreferLossless(value);
    await _applyFiltersToSource();
  }

  Future<void> _toggleFormat(String fmt, bool selected) async {
    HapticHelper.light(ref: ref);
    setState(() {
      if (selected) {
        _allowedFormats = {..._allowedFormats, fmt};
      } else {
        _allowedFormats = _allowedFormats.where((f) => f != fmt).toSet();
      }
    });
    await _repo.setAllowedFormats(_allowedFormats);
    await _applyFiltersToSource();
  }

  Future<void> _updateMaxFileSize(int mb) async {
    if (mb < 0 || mb == _maxFileSizeMB) return;
    setState(() => _maxFileSizeMB = mb);
    await _repo.setMaxFileSizeMB(mb);
    await _applyFiltersToSource();
  }

  Future<void> _updateSearchTimeout(int sec) async {
    if (sec < 1) return;
    _searchTimeoutSec = sec;
    await _repo.setSearchTimeoutSec(sec);
    await _applyFiltersToSource();
  }

  // ── UI ──

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);

    return PageEntrance(
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(
              backgroundColor: colors.background,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 132,
              automaticallyImplyLeading: false,
              titleSpacing: 0,
              title: Padding(
                padding: const EdgeInsets.fromLTRB(16, 56, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (Navigator.of(context).canPop())
                      _CircleButton(
                        icon: Icons.chevron_left_rounded,
                        onTap: () {
                          HapticHelper.light(ref: ref);
                          Navigator.of(context).maybePop();
                        },
                        colors: colors,
                      ),
                    const SizedBox(height: 16),
                    Text(
                      'Soulseek',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 48),
                  ],
                ),
              ),
            ),
            body: LayoutBuilder(
              builder: (context, c) => Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isDesktop ? 760 : double.infinity,
                    maxHeight: c.maxHeight,
                  ),
                  child: !_isAvailable
                      ? _buildUnavailable(colors)
                      : _buildContent(colors),
                ),
              ),
            ),
          ),
          if (!isDesktop) const NowPlayingOverlay(),
        ],
      ),
    );
  }

  Widget _buildUnavailable(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.devices_other_rounded,
              size: 48,
              color: colors.textTertiary,
            ),
            const SizedBox(height: 16),
            Text(
              defaultTargetPlatform == TargetPlatform.windows
                  ? context.l10n.soulseekUnavailableWindowsTitle
                  : context.l10n.soulseekUnavailableAndroidTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              defaultTargetPlatform == TargetPlatform.windows
                  ? context.l10n.soulseekUnavailableWindowsBody
                  : context.l10n.soulseekUnavailableAndroidBody,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textTertiary, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(AppColors colors) {
    return ListView(
      controller: _scrollController,
      padding: EdgeInsets.only(
        top: 12,
        bottom:
            24 +
            NowPlayingOverlay.miniHeight +
            MediaQuery.of(context).padding.bottom,
      ),
      children: [
        KeyedSubtree(
          key: _connectionSectionKey,
          child: _buildStatusCard(colors),
        ),
        _buildInfoCard(colors),

        _SectionLabel(title: context.l10n.accountSection, colors: colors),
        _buildAccountGroup(colors),
        if (_usernameController.text.trim().isEmpty ||
            _passwordController.text.isEmpty)
          _Caption(text: context.l10n.soulseekNoSignup, colors: colors),

        _SectionLabel(title: context.l10n.appearanceSearch, colors: colors),
        _buildSearchGroup(colors),
        _Caption(text: context.l10n.soulseekLargerHidden, colors: colors),

        _SectionLabel(title: context.l10n.downloadsTitle, colors: colors),
        _buildDownloadsGroup(colors),

        _SectionLabel(title: context.l10n.advancedSection, colors: colors),
        _buildAdvanced(colors),
      ],
    );
  }

  // ── STATUS ──

  Widget _buildStatusCard(AppColors colors) {
    final connected = _connectionState == SoulseekConnectionState.connected;
    final busy =
        !connected &&
        (_connecting ||
            _connectionState == SoulseekConnectionState.connecting ||
            _connectionState == SoulseekConnectionState.reconnecting);

    final String subtitle;
    if (connected) {
      final speed = _activeSpeeds.values.fold<int>(0, (a, b) => a + b);
      final who = _accountName.isEmpty
          ? context.l10n.soulseekOnline
          : context.l10n.soulseekAsAccount(_accountName);
      subtitle = speed > 0 ? '$who · ${context.formatSpeed(speed)}' : who;
    } else if (_retryAttempt != null) {
      subtitle = context.l10n.soulseekRetrying(
        _retryAttempt!,
        _retryMaxAttempts,
      );
    } else if (busy) {
      // While the command is still in flight, a stale failure message from a
      // previous attempt must not be shown under the CONNECTING label.
      subtitle = context.l10n.soulseekSigningIn;
    } else if (_connectionMessage != null && _connectionMessage!.isNotEmpty) {
      subtitle = _localizedSoulseekMessage(context.l10n, _connectionMessage!);
    } else {
      subtitle = context.l10n.soulseekOffline;
    }

    final (label, onTap) = connected
        ? (context.l10n.soulseekDisconnect, _disconnect)
        : busy
        ? (context.l10n.cancel, _cancelConnect)
        : (
            context.l10n.soulseekConnect,
            () {
              HapticHelper.medium(ref: ref);
              _connect();
            },
          );

    final showStatus =
        _showConnectionStatus &&
        (busy ||
            connected ||
            _connectionState == SoulseekConnectionState.failed ||
            (_connectionMessage != null && _connectionMessage!.isNotEmpty));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BigButton(
              label: label,
              colors: colors,
              filled: !connected && !busy,
              outlined: true,
              onTap: onTap,
            ),
            AnimatedSize(
              duration: Motion.duration(context, MotionDurations.page),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: showStatus
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Row(
                        children: [
                          _ConnectionStatusDot(
                            state: _connectionState,
                            colors: colors,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _connectionStateLabel,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textTertiary,
                                    fontSize: 12,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );
  }

  String get _connectionStateLabel {
    switch (_connectionState) {
      case SoulseekConnectionState.disconnected:
        return context.l10n.soulseekStateDisconnected;
      case SoulseekConnectionState.connecting:
        return context.l10n.soulseekStateConnecting;
      case SoulseekConnectionState.connected:
        return context.l10n.soulseekStateConnected;
      case SoulseekConnectionState.reconnecting:
        return context.l10n.soulseekStateReconnecting;
      case SoulseekConnectionState.failed:
        return context.l10n.soulseekStateFailed;
    }
  }

  Widget _buildInfoCard(AppColors colors) {
    final textStyle = TextStyle(
      color: colors.textSecondary,
      fontSize: 12.5,
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.elevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.outline),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: 16,
              color: colors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.soulseekP2PBody, style: textStyle),
                  const SizedBox(height: 8),
                  Text(context.l10n.soulseekNoticeBody, style: textStyle),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── ACCOUNT ──

  Widget _buildAccountGroup(AppColors colors) {
    final connected = _connectionState == SoulseekConnectionState.connected;
    final busy =
        _connecting ||
        _connectionState == SoulseekConnectionState.connecting ||
        _connectionState == SoulseekConnectionState.reconnecting;

    return AnimatedSize(
      duration: Motion.duration(context, MotionDurations.medium),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: GroupedTiles(
        colors: colors,
        children: [
          _InlineTextField(
            controller: _usernameController,
            colors: colors,
            hint: context.l10n.username,
          ),
          _InlineTextField(
            controller: _passwordController,
            colors: colors,
            hint: context.l10n.password,
            obscure: _obscurePassword,
            trailing: IconButton(
              tooltip: _obscurePassword
                  ? context.l10n.showPassword
                  : context.l10n.hidePassword,
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: colors.textTertiary,
                size: 20,
              ),
              onPressed: () {
                HapticHelper.light(ref: ref);
                setState(() => _obscurePassword = !_obscurePassword);
              },
            ),
          ),
          if (!connected)
            Material(
              color: colors.elevatedVariant,
              child: InkWell(
                onTap: busy ? null : _generateAccount,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          color: colors.textPrimary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            context.l10n.generateAccount,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: busy
                                  ? colors.textTertiary
                                  : colors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_accountDirty)
            Material(
              color: colors.accent,
              child: InkWell(
                onTap: busy
                    ? null
                    : () {
                        HapticHelper.medium(ref: ref);
                        _saveAccount();
                      },
                child: SizedBox(
                  height: 56,
                  child: Center(
                    child: Text(
                      connected
                          ? context.l10n.saveAndReconnect
                          : context.l10n.save,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── SEARCH ──

  Widget _buildSearchGroup(AppColors colors) {
    final sizeIndex = _nearestFileSizeIndex(_maxFileSizeMB);
    return GroupedTiles(
      colors: colors,
      children: [
        _SwitchRow(
          colors: colors,
          title: context.l10n.losslessOnly,
          subtitle: context.l10n.losslessFormats,
          value: _preferLossless,
          onChanged: _togglePreferLossless,
        ),
        // Форматы — минимальная высота 56px, центрирование и горизонтальный скролл чипов
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Text(
                  context.l10n.formats,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: _allFormats.map((fmt) {
                          final selected = _allowedFormats.contains(fmt);
                          return Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: _FormatChip(
                              label: fmt.toUpperCase(),
                              selected: selected,
                              colors: colors,
                              onTap: () => _toggleFormat(fmt, !selected),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _Row(
          colors: colors,
          title: context.l10n.searchTimeout,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _WheelPicker(
                key: const Key('soulseek_search_timeout_wheel'),
                semanticLabel: context.l10n.searchTimeoutSemantics,
                min: _minSearchTimeoutSec,
                max: _maxSearchTimeoutSec,
                value: _searchTimeoutSec,
                colors: colors,
                onChanged: _updateSearchTimeout,
              ),
              const SizedBox(width: 2),
              Text(
                context.l10n.secondsShort,
                style: TextStyle(color: colors.textPrimary, fontSize: 16),
              ),
            ],
          ),
        ),
        // Исключение: Max file size со слайдером
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // The localized title is long ("Максимальный размер
                  // файла"); at 360 dp the row was 49 px wider than the
                  // 296 px content width. Let the title ellipsize instead.
                  Expanded(
                    child: Text(
                      context.l10n.maxFileSize,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Badge(
                    label: _fileSizeLabel(context.l10n, _maxFileSizeMB),
                    colors: colors,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      _fileSizeLabel(context.l10n, _fileSizeSteps.first),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _fileSizeLabel(context.l10n, _fileSizeSteps.last),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
              _StepSlider(
                key: const Key('soulseek_max_file_size_slider'),
                semanticLabel: context.l10n.maxFileSize,
                colors: colors,
                count: _fileSizeSteps.length,
                index: sizeIndex,
                labelOf: (i) => _fileSizeLabel(context.l10n, _fileSizeSteps[i]),
                onChanged: (i) => _updateMaxFileSize(_fileSizeSteps[i]),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _fileSizeLabel(AppLocalizations l10n, int mb) =>
      mb <= 0 ? l10n.unlimited : '$mb MB';

  static int _nearestFileSizeIndex(int mb) {
    if (mb <= 0) return _fileSizeSteps.length - 1;
    var best = 0;
    for (var i = 0; i < _fileSizeSteps.length - 1; i++) {
      if ((_fileSizeSteps[i] - mb).abs() < (_fileSizeSteps[best] - mb).abs()) {
        best = i;
      }
    }
    return best;
  }

  // ── DOWNLOADS ──

  Widget _buildDownloadsGroup(AppColors colors) {
    final active = _activeSpeeds.length;
    final parallelIndex = _parallelSteps.indexOf(_maxParallelDownloads);
    return GroupedTiles(
      colors: colors,
      children: [
        _SwitchRow(
          colors: colors,
          title: context.l10n.playWhileDownloading,
          subtitle: context.l10n.playWhileDownloadingSubtitle,
          value: _streamingEnabled,
          onChanged: _toggleStreaming,
        ),
        // Исключение: Parallel downloads со слайдером
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.l10n.parallelDownloads,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 10),
              _StepLabels(
                colors: colors,
                labels: [for (final v in _parallelSteps) '$v'],
                selected: parallelIndex,
              ),
              _StepSlider(
                key: const Key('soulseek_parallel_slider'),
                semanticLabel: context.l10n.parallelDownloads,
                colors: colors,
                count: _parallelSteps.length,
                index: parallelIndex >= 0
                    ? parallelIndex
                    : (_maxParallelDownloads < _parallelSteps.first
                          ? 0
                          : _parallelSteps.length - 1),
                showTicks: true,
                labelOf: (i) => '${_parallelSteps[i]}',
                onChanged: (i) => _updateMaxParallel(_parallelSteps[i]),
              ),
            ],
          ),
        ),
        _Row(
          colors: colors,
          title: context.l10n.downloadsTitle,
          trailing: _NavTrailing(
            colors: colors,
            value: active > 0 ? context.l10n.activeCount(active) : null,
          ),
          onTap: () {
            HapticHelper.light(ref: ref);
            Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const DownloadsPage()));
          },
        ),
      ],
    );
  }

  // ── ADVANCED ──

  Widget _buildAdvanced(AppColors colors) {
    final sharedPath = _sharingDirectory.isNotEmpty
        ? _sharingDirectory
        : context.l10n.internalStorageDefault;

    return AnimatedSize(
      duration: Motion.duration(context, MotionDurations.medium),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: GroupedTiles(
        colors: colors,
        children: [
          _Row(
            colors: colors,
            title: _advancedOpen
                ? context.l10n.showLess
                : context.l10n.showMore,
            trailing: AnimatedRotation(
              turns: _advancedOpen ? 0.5 : 0,
              duration: Motion.duration(context, MotionDurations.standard),
              child: Icon(
                Icons.expand_more_rounded,
                color: colors.textTertiary,
              ),
            ),
            onTap: () {
              HapticHelper.light(ref: ref);
              setState(() => _advancedOpen = !_advancedOpen);
            },
          ),
          if (_advancedOpen) ...[
            _Row(
              colors: colors,
              title: context.l10n.listenerPort,
              subtitle: '$_listenPort',
              trailing: _NavTrailing(colors: colors),
              onTap: _editListenPort,
            ),
            _Row(
              colors: colors,
              title: context.l10n.sharedFolder,
              subtitle: sharedPath,
              trailing: Icon(
                Icons.info_outline_rounded,
                color: colors.textTertiary,
                size: 20,
              ),
              onTap: () {
                HapticHelper.light(ref: ref);
                showAppInfoDialog(
                  context: context,
                  title: context.l10n.sharedFolder,
                  subtitle: context.l10n.sharedFolderBody,
                );
              },
            ),
            _Row(
              colors: colors,
              title: context.l10n.storageDiagnostics,
              subtitle: context.l10n.storageDiagnosticsSubtitle,
              trailing: _NavTrailing(colors: colors),
              onTap: () {
                HapticHelper.light(ref: ref);
                showAppReportDialog(
                  context: context,
                  title: context.l10n.diagnosticsTitle,
                  subtitle: context.l10n.diagnosticsSubtitle,
                  report: SecureStorageDiagnostics.buildReport(),
                  shareSubject: context.l10n.diagnosticsShareSubject,
                );
              },
            ),
            _Row(
              colors: colors,
              title: context.l10n.clearAccountData,
              titleColor: Colors.redAccent,
              onTap: _clearCredentials,
            ),
          ],
        ],
      ),
    );
  }
}

const List<int> _fileSizeSteps = [
  10,
  20,
  30,
  50,
  75,
  100,
  150,
  200,
  300,
  500,
  0,
];
const List<int> _parallelSteps = [1, 2, 3, 4, 5];
const int _minSearchTimeoutSec = 3;
const int _maxSearchTimeoutSec = 120;

// ═══════════════════════════════════════════════════════════════════════
//  SHARED WIDGETS
// ═══════════════════════════════════════════════════════════════════════

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, required this.colors});

  final String title;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 10),
      child: Text(
        title,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.text, required this.colors});

  final String text;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
      child: Text(
        text,
        style: TextStyle(color: colors.textTertiary, fontSize: 12),
      ),
    );
  }
}

/// Стандартная плитка настроек высотой ровно 56px
class _Row extends StatelessWidget {
  const _Row({
    required this.colors,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.titleColor,
  });

  final AppColors colors;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final body = InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor ?? colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 12,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            ],
          ),
        ),
      ),
    );

    return body;
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.colors,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final AppColors colors;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return _Row(
      colors: colors,
      title: title,
      subtitle: subtitle,
      onTap: () => onChanged(!value),
      trailing: Switch.adaptive(
        value: value,
        onChanged: onChanged,
        activeThumbColor: colors.textPrimary,
        activeTrackColor: colors.accent,
        inactiveThumbColor: colors.textSecondary,
        inactiveTrackColor: colors.background,
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : colors.outline,
        ),
      ),
    );
  }
}

/// Поле ввода высотой ровно 56px
class _InlineTextField extends StatelessWidget {
  const _InlineTextField({
    required this.controller,
    required this.colors,
    required this.hint,
    this.obscure = false,
    this.trailing,
  });

  final TextEditingController controller;
  final AppColors colors;
  final String hint;
  final bool obscure;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: EdgeInsets.only(left: 16, right: trailing == null ? 16 : 4),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                obscureText: obscure,
                autocorrect: false,
                enableSuggestions: !obscure,
                style: TextStyle(color: colors.textPrimary, fontSize: 15),
                cursorColor: colors.textPrimary,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 15,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class _NavTrailing extends StatelessWidget {
  const _NavTrailing({required this.colors, this.value});

  final AppColors colors;
  final String? value;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 140),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null) ...[
            Flexible(
              child: Text(
                value!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 14,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
          Icon(
            Icons.chevron_right_rounded,
            color: colors.textTertiary,
            size: 22,
          ),
        ],
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.label,
    required this.colors,
    required this.onTap,
    this.filled = false,
    this.outlined = false,
  });

  final String label;
  final AppColors colors;
  final VoidCallback? onTap;
  final bool filled;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final background = filled ? colors.accent : colors.elevatedVariant;
    return Material(
      color: enabled ? background : background.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: outlined && !filled
            ? BorderSide(color: colors.outline)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: enabled ? colors.textPrimary : colors.textTertiary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.colors});

  final String label;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: colors.accent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

const double _sliderTrackHeight = 18;
const double _sliderThumbSize = 14;

class _StepSlider extends ConsumerWidget {
  const _StepSlider({
    super.key,
    required this.colors,
    required this.count,
    required this.index,
    required this.onChanged,
    required this.labelOf,
    required this.semanticLabel,
    this.showTicks = false,
  });

  final AppColors colors;
  final String semanticLabel;
  final int count;
  final int index;
  final ValueChanged<int> onChanged;
  final String Function(int index) labelOf;
  final bool showTicks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const h = _sliderTrackHeight;
    const thumb = _sliderThumbSize;
    final canIncrease = index < count - 1;
    final canDecrease = index > 0;
    return Semantics(
      container: true,
      slider: true,
      label: semanticLabel,
      value: labelOf(index),
      increasedValue: canIncrease ? labelOf(index + 1) : null,
      decreasedValue: canDecrease ? labelOf(index - 1) : null,
      onIncrease: canIncrease ? () => onChanged(index + 1) : null,
      onDecrease: canDecrease ? () => onChanged(index - 1) : null,
      child: _KeyStepper(
        colors: colors,
        onStep: (delta) {
          final i = (index + delta).clamp(0, count - 1);
          if (i != index) {
            HapticHelper.microTick(ref: ref);
            onChanged(i);
          }
        },
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            double xOf(int i) =>
                h / 2 + (w - h) * (count < 2 ? 0 : i / (count - 1));
            void select(double dx) {
              final i = ((dx - h / 2) / (w - h) * (count - 1)).round().clamp(
                0,
                count - 1,
              );
              if (i != index) {
                HapticHelper.microTick(ref: ref);
                onChanged(i);
              }
            }

            final duration = Motion.duration(context, MotionDurations.quick);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => select(d.localPosition.dx),
              onHorizontalDragStart: (d) => select(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => select(d.localPosition.dx),
              child: SizedBox(
                height: 48,
                child: Center(
                  child: SizedBox(
                    height: h,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.background,
                              borderRadius: BorderRadius.circular(h / 2),
                            ),
                          ),
                        ),
                        AnimatedPositioned(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: xOf(index) + h / 2,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.accent,
                              borderRadius: BorderRadius.circular(h / 2),
                            ),
                          ),
                        ),
                        if (showTicks)
                          for (var i = 0; i < count; i++)
                            if (i != index)
                              Positioned(
                                left: xOf(i) - 3,
                                top: h / 2 - 3,
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: i < index
                                        ? colors.background
                                        : colors.textTertiary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                        AnimatedPositioned(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          left: xOf(index) - thumb / 2,
                          top: (h - thumb) / 2,
                          child: Container(
                            width: thumb,
                            height: thumb,
                            decoration: BoxDecoration(
                              color: colors.textPrimary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _KeyStepper extends StatefulWidget {
  const _KeyStepper({
    required this.colors,
    required this.onStep,
    required this.child,
  });

  final AppColors colors;
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  State<_KeyStepper> createState() => _KeyStepperState();
}

class _KeyStepperState extends State<_KeyStepper> {
  bool _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      widget.onStep(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      widget.onStep(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _onKey,
      onFocusChange: (f) => setState(() => _focused = f),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _focused ? widget.colors.elevatedHi : Colors.transparent,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

class _StepLabels extends StatelessWidget {
  const _StepLabels({
    required this.colors,
    required this.labels,
    required this.selected,
  });

  final AppColors colors;
  final List<String> labels;
  final int selected;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style;
    return SizedBox(
      height: 22,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, label) in labels.indexed)
            SizedBox(
              width: _sliderTrackHeight,
              child: OverflowBox(
                maxWidth: 40,
                alignment: Alignment.bottomCenter,
                child: AnimatedDefaultTextStyle(
                  duration: Motion.duration(context, MotionDurations.quick),
                  style: base.copyWith(
                    color: i == selected
                        ? colors.textPrimary
                        : colors.textTertiary,
                    fontSize: i == selected ? 17 : 12,
                    fontWeight: i == selected
                        ? FontWeight.w600
                        : FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  child: Text(label, textAlign: TextAlign.center),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WheelPicker extends ConsumerStatefulWidget {
  const _WheelPicker({
    super.key,
    required this.min,
    required this.max,
    required this.value,
    required this.colors,
    required this.onChanged,
    required this.semanticLabel,
  });

  final int min;
  final int max;
  final int value;
  final AppColors colors;
  final ValueChanged<int> onChanged;
  final String semanticLabel;

  @override
  ConsumerState<_WheelPicker> createState() => _WheelPickerState();
}

class _WheelPickerState extends ConsumerState<_WheelPicker> {
  static const double _itemExtent = 30;
  // Не motion-длительность: debounce сохранения настройки.
  static const _debounceDelay = Duration(milliseconds: 500);

  late final FixedExtentScrollController _controller;
  late int _current;
  Timer? _debounce;

  int _clamp(int v) => v.clamp(widget.min, widget.max);

  @override
  void initState() {
    super.initState();
    _current = _clamp(widget.value);
    _controller = FixedExtentScrollController(
      initialItem: _current - widget.min,
    );
  }

  @override
  void didUpdateWidget(covariant _WheelPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == oldWidget.value) return;
    if (_debounce != null) return;
    final v = _clamp(widget.value);
    if (v == _current) return;
    _current = v;
    if (_controller.hasClients) _controller.jumpToItem(v - widget.min);
  }

  @override
  void dispose() {
    if (_debounce != null) {
      _debounce!.cancel();
      _debounce = null;
      widget.onChanged(_current);
    }
    _controller.dispose();
    super.dispose();
  }

  void _onSelected(int index) {
    final value = widget.min + index;
    if (value == _current) return;
    HapticHelper.microTick(ref: ref);
    setState(() => _current = value);
    _debounce?.cancel();
    _debounce = Timer(_debounceDelay, () {
      _debounce = null;
      widget.onChanged(_current);
    });
  }

  void _step(int delta) {
    final target = _clamp(_current + delta);
    if (target == _current) return;
    HapticHelper.microTick(ref: ref);
    _controller.animateToItem(
      target - widget.min,
      duration: Motion.duration(context, MotionDurations.standard),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return Semantics(
      container: true,
      slider: true,
      label: widget.semanticLabel,
      value: '$_current',
      increasedValue: _current < widget.max ? '${_current + 1}' : null,
      decreasedValue: _current > widget.min ? '${_current - 1}' : null,
      onIncrease: _current < widget.max ? () => _step(1) : null,
      onDecrease: _current > widget.min ? () => _step(-1) : null,
      child: _KeyStepper(
        colors: colors,
        onStep: _step,
        child: ExcludeSemantics(
          child: GestureDetector(
            onTapUp: (d) {
              if (d.localPosition.dx < _itemExtent) {
                _step(-1);
              } else if (d.localPosition.dx > _itemExtent * 2) {
                _step(1);
              }
            },
            child: SizedBox(
              width: _itemExtent * 3,
              height: 48,
              child: RotatedBox(
                quarterTurns: 3,
                child: ListWheelScrollView.useDelegate(
                  controller: _controller,
                  itemExtent: _itemExtent,
                  diameterRatio: 100,
                  physics: const FixedExtentScrollPhysics(),
                  onSelectedItemChanged: _onSelected,
                  childDelegate: ListWheelChildBuilderDelegate(
                    childCount: widget.max - widget.min + 1,
                    builder: (context, i) {
                      final selected = widget.min + i == _current;
                      return RotatedBox(
                        quarterTurns: 1,
                        child: Center(
                          child: Text(
                            '${widget.min + i}',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.visible,
                            style: TextStyle(
                              color: selected
                                  ? colors.textPrimary
                                  : colors.textTertiary,
                              fontSize: selected ? 17 : 12,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    required this.colors,
  });

  final IconData icon;
  final VoidCallback onTap;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.elevated,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 60,
          height: 60,
          child: Icon(icon, color: colors.textPrimary, size: 28),
        ),
      ),
    );
  }
}

class _FormatChip extends StatelessWidget {
  const _FormatChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.elevatedVariant : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? colors.elevatedHi : colors.outline,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? colors.textPrimary : colors.textTertiary,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionStatusDot extends StatelessWidget {
  const _ConnectionStatusDot({required this.state, required this.colors});

  final SoulseekConnectionState state;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final (color, pulsing) = switch (state) {
      SoulseekConnectionState.connected => (colors.textPrimary, false),
      SoulseekConnectionState.connecting => (colors.textSecondary, true),
      SoulseekConnectionState.reconnecting => (colors.textSecondary, true),
      SoulseekConnectionState.failed => (Colors.redAccent, false),
      SoulseekConnectionState.disconnected => (colors.textTertiary, false),
    };

    if (pulsing) {
      return _PulsingDot(color: color);
    }
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot({required this.color});
  final Color color;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: MotionDurations.equalizer,
    )..repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = Motion.duration(context, MotionDurations.equalizer);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Opacity(
          opacity: 0.4 + (_controller.value * 0.6),
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: widget.color,
              shape: BoxShape.circle,
            ),
          ),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
//  SHARED ANIMATOR
// ═══════════════════════════════════════════════════════════════════════
