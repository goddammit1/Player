// lib/ui/pages/sources_page.dart
//
// Settings → Sources: переопределение зеркала Muzmo (SRC-02).
//
// Базовый адрес `rmr.muzmo.cc` может смениться или быть заблокирован.
// Пользователь задаёт запасное зеркало; значение хранится в таблице
// settings (ключ MuzmoSource.settingsKey), применяется на старте и сразу
// при сохранении — без перезапуска приложения.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/platform/haptic_helper.dart';
import '../../core/providers.dart';
import '../../l10n/l10n.dart';
import '../../sources/muzmo_source.dart';
import '../../sources/source_registry.dart';
import '../effects/glass_pressable.dart';
import '../desktop/desktop_layout.dart';
import '../widgets/back_button.dart';
import '../widgets/now_playing_overlay.dart';
import '../widgets/snack.dart';

class SourcesPage extends ConsumerStatefulWidget {
  const SourcesPage({super.key});

  @override
  ConsumerState<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends ConsumerState<SourcesPage> {
  final _mirrorController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _mirrorController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    String value;
    try {
      final stored = await AppDatabase.instance.getSetting(
        MuzmoSource.settingsKey,
      );
      value = (stored == null || stored.trim().isEmpty)
          ? _currentSourceUrl()
          : stored.trim();
    } catch (_) {
      value = _currentSourceUrl();
    }
    if (!mounted) return;
    setState(() {
      _mirrorController.text = value;
      _loading = false;
    });
  }

  String _currentSourceUrl() {
    final source = SourceRegistry.instance.get('muzmo');
    return source is MuzmoSource ? source.baseUrl : MuzmoSource.defaultBaseUrl;
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final normalized = MuzmoSource.normalizeBaseUrl(_mirrorController.text);
    if (normalized == null) {
      HapticHelper.error(ref: ref);
      setState(() {
        _error = l10n.sourcesInvalidUrl(MuzmoSource.defaultBaseUrl);
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AppDatabase.instance.setSetting(
        MuzmoSource.settingsKey,
        normalized,
      );
      final source = SourceRegistry.instance.get('muzmo');
      if (source is MuzmoSource) source.setBaseUrl(normalized);
      if (!mounted) return;
      HapticHelper.success(ref: ref);
      setState(() => _mirrorController.text = normalized);
      showSnack(context, l10n.sourcesSaved);
    } catch (_) {
      if (!mounted) return;
      HapticHelper.error(ref: ref);
      setState(() => _error = l10n.sourcesSaveFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    final l10n = context.l10n;
    HapticHelper.medium(ref: ref);
    try {
      await AppDatabase.instance.removeSetting(MuzmoSource.settingsKey);
      final source = SourceRegistry.instance.get('muzmo');
      if (source is MuzmoSource) {
        source.setBaseUrl(MuzmoSource.defaultBaseUrl);
      }
      if (!mounted) return;
      setState(() {
        _mirrorController.text = MuzmoSource.defaultBaseUrl;
        _error = null;
      });
      showSnack(context, l10n.sourcesResetDone);
    } catch (_) {
      if (!mounted) return;
      HapticHelper.error(ref: ref);
      setState(() => _error = l10n.sourcesResetFailed);
    }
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
            title: Padding(
              padding: const EdgeInsets.fromLTRB(16, 64, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (Navigator.of(context).canPop())
                    CircleBackButton(colors: colors),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.settingsSourcesTitle,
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
            'Muzmo',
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
                  Text(
                    context.l10n.sourcesMirrorUrl,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _mirrorController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: TextStyle(color: colors.textPrimary, fontSize: 15),
                    cursorColor: colors.textPrimary,
                    decoration: InputDecoration(
                      hintText: MuzmoSource.defaultBaseUrl,
                      hintStyle: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 15,
                      ),
                      filled: true,
                      fillColor: colors.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.outline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.outline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.accent),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _ActionButton(
                          label: context.l10n.reset,
                          colors: colors,
                          filled: false,
                          onTap: _saving ? null : _reset,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ActionButton(
                          label: _saving
                              ? context.l10n.saving
                              : context.l10n.save,
                          colors: colors,
                          filled: true,
                          onTap: _saving ? null : _save,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
          child: Text(
            context.l10n.sourcesDescription(MuzmoSource.defaultBaseUrl),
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
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.colors,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final AppColors colors;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GlassPressable(
      enabled: enabled,
      child: Material(
        color: filled ? colors.accent : colors.elevatedVariant,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: filled ? BorderSide.none : BorderSide(color: colors.outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: enabled ? colors.textPrimary : colors.textTertiary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
