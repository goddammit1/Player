// lib/ui/pages/network_page.dart
//
// SRC-03: Settings → Network. HTTP / SOCKS5 proxy для Dio-клиентов
// источников (Muzmo, SoundCloud) и поиска обложек. Пароль хранится в
// системном keystore вместе с отпечатком профиля и не попадает в бэкап.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/network_proxy_repository.dart';
import '../../core/network/proxy_http_client.dart';
import '../../core/network/proxy_settings.dart';
import '../../core/platform/haptic_helper.dart';
import '../../core/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../desktop/desktop_layout.dart';
import '../l10n/known_error_l10n.dart';
import '../l10n/proxy_settings_l10n.dart';
import '../widgets/back_button.dart';
import '../widgets/now_playing_overlay.dart';
import '../widgets/snack.dart';

class NetworkPage extends ConsumerStatefulWidget {
  const NetworkPage({super.key});

  @override
  ConsumerState<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends ConsumerState<NetworkPage> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _hostFocus = FocusNode();
  final _portFocus = FocusNode();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();

  ProxyType _type = ProxyType.direct;
  ProxySettings _applied = const ProxySettings.direct();
  bool _loading = true;
  _PendingAction _pendingAction = _PendingAction.none;
  bool _checking = false;
  _ProxyCheckResult? _checkResult;
  bool _obscurePassword = true;
  String? _hostError;
  String? _portError;
  String? _usernameError;
  String? _passwordError;
  Object? _error;
  String? _notice;
  Locale? _lastLocale;

  bool get _busy => _pendingAction != _PendingAction.none;
  bool get _locked => _busy || _checking;

  static const String _checkHost = 'api-v2.soundcloud.com';
  static const int _checkPort = 443;
  static const String _checkUrl = 'https://api-v2.soundcloud.com/';

  bool get _isDirect => _type == ProxyType.direct;

  @override
  void initState() {
    super.initState();
    // Локаль доступна только после первого кадра: _load показывает
    // локализованную ошибку через context.l10n.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    final changed = _lastLocale != null && _lastLocale != locale;
    _lastLocale = locale;
    if (!changed || _loading) return;
    // Поля хранят готовые строки; при смене языка пересобираем их из тех же
    // значений формы, чтобы старый перевод не остался на экране.
    if (_hostError != null ||
        _portError != null ||
        _usernameError != null ||
        _passwordError != null) {
      final errors = _validateFields(_settingsFromForm(), context.l10n);
      _hostError = errors.host;
      _portError = errors.port;
      _usernameError = errors.username;
      _passwordError = errors.password;
    }
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _hostFocus.dispose();
    _portFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    ProxyLoadResult result;
    try {
      result = await ref.read(networkProxyRepositoryProvider).loadAndApply();
    } catch (e) {
      result = const ProxyLoadResult(
        stored: ProxySettings.direct(),
        applied: ProxySettings.direct(),
        error: 'NetworkProxyLoadFailed',
      );
    }
    if (!mounted) return;

    final stored = result.stored;
    setState(() {
      _type = stored.type;
      _hostController.text = stored.host;
      _portController.text = stored.isDirect ? '' : '${stored.port}';
      _usernameController.text = stored.username;
      _passwordController.text = result.applied.password.isNotEmpty
          ? result.applied.password
          : stored.password;
      _applied = result.applied;
      _notice = result.error;
      _checkResult = null;
      _loading = false;
    });
  }

  ProxySettings _settingsFromForm() {
    final rawHost = _hostController.text.trim();
    return ProxySettings(
      type: _type,
      host: ProxySettings.normalizeHost(rawHost) ?? rawHost,
      port: int.tryParse(_portController.text.trim()) ?? 0,
      username: _usernameController.text.trim(),
      password: _passwordController.text,
    );
  }

  ({String? host, String? port, String? username, String? password})
  _validateFields(ProxySettings settings, AppLocalizations l10n) {
    final error = settings.validateError();
    return switch (error) {
      null => (host: null, port: null, username: null, password: null),
      ProxyValidationError.invalidHost => (
        host: l10n.validationHost,
        port: null,
        username: null,
        password: null,
      ),
      ProxyValidationError.invalidPort => (
        host: null,
        port: l10n.validationPort,
        username: null,
        password: null,
      ),
      ProxyValidationError.usernameMissing => (
        host: null,
        port: null,
        username: l10n.validationUsernameOrClear,
        password: null,
      ),
      ProxyValidationError.httpUsernameColon => (
        host: null,
        port: null,
        username: l10n.validationHttpColon,
        password: null,
      ),
      ProxyValidationError.socks5PasswordMissing => (
        host: null,
        port: null,
        username: null,
        password: l10n.validationSocks5Password,
      ),
      ProxyValidationError.lineBreaks => (
        host: null,
        port: null,
        username: null,
        password: l10n.validationLineBreaks,
      ),
      ProxyValidationError.socks5TooLong => (
        host: null,
        port: null,
        username: null,
        password: l10n.validationSocks5TooLong,
      ),
    };
  }

  bool _showValidation(ProxySettings settings) {
    final errors = _validateFields(settings, context.l10n);
    setState(() {
      _hostError = errors.host;
      _portError = errors.port;
      _usernameError = errors.username;
      _passwordError = errors.password;
      _error = null;
    });
    if (errors.host != null) {
      _hostFocus.requestFocus();
    } else if (errors.port != null) {
      _portFocus.requestFocus();
    } else if (errors.username != null) {
      _usernameFocus.requestFocus();
    } else if (errors.password != null) {
      _passwordFocus.requestFocus();
    }
    return errors.host == null &&
        errors.port == null &&
        errors.username == null &&
        errors.password == null;
  }

  Future<void> _save() async {
    if (_busy) return;
    final settings = _settingsFromForm();
    if (!_showValidation(settings)) {
      HapticHelper.error(ref: ref);
      return;
    }

    setState(() {
      _pendingAction = _PendingAction.save;
      _error = null;
    });
    final l10n = context.l10n;
    try {
      final repo = ref.read(networkProxyRepositoryProvider);
      await repo.save(settings);
      if (!mounted) return;
      HapticHelper.success(ref: ref);
      setState(() {
        _type = repo.stored.type;
        _hostController.text = repo.stored.host;
        _portController.text = repo.stored.isDirect
            ? ''
            : '${repo.stored.port}';
        _passwordController.text = repo.stored.password;
        _applied = repo.current;
        _checkResult = null;
        _notice = null;
      });
      showSnack(context, l10n.networkSaved);
    } on ArgumentError catch (e) {
      if (!mounted) return;
      HapticHelper.error(ref: ref);
      setState(() => _error = localizeKnownError(l10n, e));
    } on NetworkProxyException catch (e) {
      if (!mounted) return;
      HapticHelper.error(ref: ref);
      setState(() => _error = e);
    } catch (_) {
      if (!mounted) return;
      HapticHelper.error(ref: ref);
      setState(() => _error = 'NetworkProxySaveFailed');
    } finally {
      if (mounted) setState(() => _pendingAction = _PendingAction.none);
    }
  }

  Future<void> _reset() async {
    if (_busy) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ref.read(animatedPaletteProvider).elevated,
        title: Text(l10n.resetProxyTitle),
        content: Text(l10n.resetProxyBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.reset),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _pendingAction = _PendingAction.reset;
      _error = null;
    });
    try {
      final repo = ref.read(networkProxyRepositoryProvider);
      final secretCleared = await repo.reset();
      if (!mounted) return;
      HapticHelper.medium(ref: ref);
      setState(() {
        _type = ProxyType.direct;
        _hostController.clear();
        _portController.clear();
        _usernameController.clear();
        _passwordController.clear();
        _hostError = null;
        _portError = null;
        _usernameError = null;
        _passwordError = null;
        _applied = repo.current;
        _checkResult = null;
        _notice = secretCleared ? null : 'DirectPasswordKept';
      });
      showSnack(
        context,
        secretCleared ? l10n.directRestored : l10n.directRestoredPasswordKept,
      );
    } on NetworkProxyException catch (e) {
      if (!mounted) return;
      HapticHelper.error(ref: ref);
      setState(() => _error = e);
    } catch (_) {
      if (!mounted) return;
      HapticHelper.error(ref: ref);
      setState(() => _error = 'NetworkProxyResetFailed');
    } finally {
      if (mounted) setState(() => _pendingAction = _PendingAction.none);
    }
  }

  Future<void> _checkApplied() async {
    if (_checking || _busy) return;
    final applied = ref.read(networkProxyRepositoryProvider).current;
    if (applied.isDirect) {
      showSnack(context, context.l10n.directSaveFirst);
      return;
    }

    final profile = applied;
    setState(() {
      _checking = true;
      _checkResult = null;
    });
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        validateStatus: (_) => true,
      ),
    );
    _ProxyCheckResult result;
    try {
      // Для HTTP-прокси сначала проверяем CONNECT и credentials отдельным
      // сокетом: dart:io при неверном пароле повторяет CONNECT до
      // connectTimeout и теряет исходный 407.
      final probe = await probeHttpProxyConnect(
        profile,
        host: _checkHost,
        port: _checkPort,
      );
      if (probe != null && (probe < 200 || probe >= 300)) {
        result = _ProxyCheckResult(
          profile: profile,
          code: probe,
          outcome: _CheckOutcome.httpResponse,
          fromProxy: true,
        );
      } else {
        dio.httpClientAdapter = createProxyHttpClientAdapter(profile);
        final response = await dio.get<dynamic>(_checkUrl);
        final code = response.statusCode ?? 0;
        result = _ProxyCheckResult(
          profile: profile,
          code: code,
          outcome: code >= 200 && code < 400
              ? _CheckOutcome.reachable
              : _CheckOutcome.targetHttp,
        );
      }
    } on DioException catch (e) {
      // HTTP-прокси, отклонивший CONNECT, приходит без `response`:
      // dart:io бросает HttpException с кодом 407 в тексте.
      final responseCode = e.response?.statusCode;
      final code = responseCode ?? proxyTunnelStatus(e);
      result = _ProxyCheckResult(
        profile: profile,
        code: code,
        outcome: code == null
            ? _CheckOutcome.failed
            : _CheckOutcome.httpResponse,
        fromProxy: responseCode == null && code != null,
      );
    } catch (_) {
      result = _ProxyCheckResult(
        profile: profile,
        code: null,
        outcome: _CheckOutcome.failed,
      );
    } finally {
      dio.close(force: true);
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    // Результат относится только к тому профилю, который проверяли: после
    // смены настроек старая проверка не должна выглядеть актуальной.
    if (ref.read(networkProxyRepositoryProvider).current != profile) return;
    setState(() => _checkResult = result);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);

    return Stack(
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
            title: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isDesktop ? 760 : double.infinity,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 64, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (Navigator.of(context).canPop())
                          CircleBackButton(colors: colors),
                        const SizedBox(height: 16),
                        Text(
                          context.l10n.networkTitle,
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
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(
                          color: colors.accent,
                          strokeWidth: 2.5,
                        ),
                      )
                    : _buildBody(colors),
              ),
            ),
          ),
        ),
        if (!isDesktop) const NowPlayingOverlay(),
      ],
    );
  }

  Widget _buildBody(AppColors colors) {
    return ListView(
      padding: EdgeInsets.only(
        top: 12,
        bottom:
            24 +
            NowPlayingOverlay.miniHeight +
            MediaQuery.of(context).padding.bottom,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
          child: Text(
            context.l10n.proxySection,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: colors.elevated,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildAppliedStatus(colors),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.connectionLabel,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final type in ProxyType.values)
                        _TypeButton(
                          label: type.localizedLabel(context.l10n),
                          selected: _type == type,
                          colors: colors,
                          onTap: _locked
                              ? null
                              : () => setState(() {
                                  _type = type;
                                  _error = null;
                                  _usernameError = null;
                                  _passwordError = null;
                                }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _isDirect
                        ? context.l10n.proxyDirectDescription
                        : context.l10n.proxyRemoteDescription,
                    style: TextStyle(
                      color: colors.textTertiary,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                  if (!_isDirect) ...[
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (context, c) {
                        final scale = MediaQuery.textScalerOf(context).scale(1);
                        final stack = c.maxWidth < 420 || scale > 1.3;
                        final host = _Field(
                          controller: _hostController,
                          focusNode: _hostFocus,
                          label: context.l10n.hostField,
                          hint: '127.0.0.1',
                          colors: colors,
                          enabled: !_locked,
                          errorText: _hostError,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) {
                            if (_hostError != null) {
                              setState(() => _hostError = null);
                            }
                          },
                        );
                        final port = _Field(
                          controller: _portController,
                          focusNode: _portFocus,
                          label: context.l10n.portField,
                          hint: '1080',
                          colors: colors,
                          enabled: !_locked,
                          errorText: _portError,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(5),
                          ],
                          onChanged: (_) {
                            if (_portError != null) {
                              setState(() => _portError = null);
                            }
                          },
                        );
                        if (stack) {
                          return Column(
                            children: [host, const SizedBox(height: 12), port],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 4, child: host),
                            const SizedBox(width: 10),
                            SizedBox(width: 120, child: port),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    _Field(
                      controller: _usernameController,
                      focusNode: _usernameFocus,
                      label: context.l10n.usernameOptional,
                      hint: '',
                      colors: colors,
                      enabled: !_locked,
                      errorText: _usernameError,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) {
                        if (_usernameError != null) {
                          setState(() => _usernameError = null);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    _Field(
                      controller: _passwordController,
                      focusNode: _passwordFocus,
                      label: context.l10n.passwordOptional,
                      hint: '',
                      colors: colors,
                      enabled: !_locked,
                      obscureText: _obscurePassword,
                      errorText: _passwordError,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) {
                        if (_passwordError != null) {
                          setState(() => _passwordError = null);
                        }
                      },
                      suffix: IconButton(
                        onPressed: _locked
                            ? null
                            : () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                        tooltip: _obscurePassword
                            ? context.l10n.showPassword
                            : context.l10n.hidePassword,
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded,
                          size: 20,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        localizeKnownError(context.l10n, _error),
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _PrimaryButton(
                    label: _pendingAction == _PendingAction.save
                        ? context.l10n.saving
                        : context.l10n.save,
                    colors: colors,
                    onTap: _locked ? null : _save,
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: _locked ? null : _reset,
                    icon: Icon(
                      Icons.restart_alt_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    label: Text(
                      _pendingAction == _PendingAction.reset
                          ? context.l10n.resetting
                          : context.l10n.resetToDirect,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
          child: Text(
            context.l10n.proxyKeystoreNote,
            style: TextStyle(
              color: colors.textTertiary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAppliedStatus(AppColors colors) {
    final applied = _applied;
    // Показываем только результат для действующего профиля: после Save,
    // Reset или импорта бэкапа старая проверка к новым настройкам не относится.
    final result = _checkResult?.profile == applied ? _checkResult : null;
    final hasProxy = !applied.isDirect;
    final dotColor = !hasProxy
        ? colors.textTertiary
        : result == null
        ? colors.accent
        : result.outcome == _CheckOutcome.reachable
        ? const Color(0xFF66BB6A)
        : result.outcome == _CheckOutcome.targetHttp
        ? const Color(0xFFFFB300)
        : const Color(0xFFEF5350);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final checkButton = hasProxy
        ? TextButton(
            onPressed: _locked ? null : _checkApplied,
            child: Text(_checking ? context.l10n.checking : context.l10n.check),
          )
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.elevatedVariant,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          // При крупном тексте Check уходит под адрес и не сужает строку
          // статуса; адрес получает всю ширину карточки.
          final stackCheck = c.maxWidth < 420 || scale > 1.3;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      key: const ValueKey<String>('network-applied-dot'),
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      applied.isDirect
                          ? context.l10n.appliedDirect
                          : context.l10n.appliedProxy(
                              applied.type.localizedLabel(context.l10n),
                            ),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (!stackCheck && checkButton != null) checkButton,
                ],
              ),
              if (hasProxy) ...[
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.only(left: 17),
                  child: Tooltip(
                    message: applied.authority,
                    child: Text(
                      applied.authority,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                  ),
                ),
                if (stackCheck && checkButton != null)
                  Align(alignment: Alignment.centerLeft, child: checkButton),
              ],
              if (result != null) ...[
                const SizedBox(height: 4),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    result.message(context.l10n),
                    style: TextStyle(
                      color: colors.isDynamic
                          ? colors.textSecondary
                          : result.outcome == _CheckOutcome.reachable
                          ? const Color(0xFF66BB6A)
                          : result.outcome == _CheckOutcome.targetHttp
                          ? const Color(0xFFFFB300)
                          : const Color(0xFFEF5350),
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
              if (_notice != null) ...[
                const SizedBox(height: 4),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    localizeKnownError(context.l10n, _notice),
                    style: const TextStyle(
                      color: Color(0xFFFFB300),
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

enum _PendingAction { none, save, reset }

enum _CheckOutcome { reachable, targetHttp, httpResponse, failed }

/// Результат проверки маршрута. Привязан к конкретному профилю: сообщение
/// «прокси доступен» не должно пережить смену настроек.
class _ProxyCheckResult {
  const _ProxyCheckResult({
    required this.profile,
    required this.code,
    required this.outcome,
    this.fromProxy = false,
  });

  final ProxySettings profile;
  final int? code;
  final _CheckOutcome outcome;

  /// Код пришёл от прокси (CONNECT/407/502), а не от целевого сервера.
  final bool fromProxy;

  String message(AppLocalizations l10n) => switch (outcome) {
    _CheckOutcome.reachable => l10n.checkReachable('$code'),
    _CheckOutcome.targetHttp => l10n.checkTargetHttp('${code ?? 'error'}'),
    _CheckOutcome.httpResponse when code == 407 => l10n.check407,
    _CheckOutcome.httpResponse
        when fromProxy && profile.type == ProxyType.socks5 && code == 502 =>
      l10n.checkSocks502,
    _CheckOutcome.httpResponse when fromProxy => l10n.checkProxyHttp(
      '${code ?? 'error'}',
    ),
    _CheckOutcome.httpResponse => l10n.checkTunnelHttp('${code ?? 'error'}'),
    _CheckOutcome.failed => l10n.checkNoResponse,
  };
}

Color _onAccent(AppColors colors) {
  final accent = colors.accent.computeLuminance();
  final background = colors.background.computeLuminance();
  final text = colors.textPrimary.computeLuminance();
  final darkContrast = (accent + 0.05) / (background + 0.05);
  final lightContrast = (text + 0.05) / (accent + 0.05);
  return darkContrast >= lightContrast ? colors.background : colors.textPrimary;
}

class _TypeButton extends StatelessWidget {
  const _TypeButton({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label == context.l10n.proxyTypeDirect
          ? context.l10n.proxyDirectSemantics
          : context.l10n.proxySemantics(label),
      child: Material(
        color: selected ? colors.accent : colors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? colors.accent : colors.elevatedHi),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? _onAccent(colors) : colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.hint,
    required this.colors,
    required this.enabled,
    this.keyboardType,
    this.inputFormatters,
    this.obscureText = false,
    this.autocorrect,
    this.enableSuggestions,
    this.suffix,
    this.errorText,
    this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final String hint;
  final AppColors colors;
  final bool enabled;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool obscureText;
  final bool? autocorrect;
  final bool? enableSuggestions;
  final Widget? suffix;
  final String? errorText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: colors.elevatedHi),
    );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      obscureText: obscureText,
      autocorrect: autocorrect ?? true,
      enableSuggestions: enableSuggestions ?? true,
      onChanged: onChanged,
      style: TextStyle(color: colors.textPrimary, fontSize: 15),
      cursorColor: colors.textPrimary,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: hint,
        hintStyle: TextStyle(color: colors.textTertiary, fontSize: 15),
        errorText: errorText,
        errorMaxLines: 3,
        suffixIcon: suffix,
        filled: true,
        fillColor: colors.background,
        border: border,
        enabledBorder: border,
        disabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final AppColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: enabled ? colors.accent : colors.elevatedVariant,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: enabled ? _onAccent(colors) : colors.textTertiary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
