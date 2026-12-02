// lib/ui/widgets/lyrics_editor_sheet.dart
//
// Шторка редактирования текста песни (первый дизайн): одно текстовое поле,
// Enter = новая строка, кнопки Save / Unsync / Save & sync и Reset в меню.
// Синхронизация живёт отдельно — в lyrics-панели плеера.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/lyrics/lyrics.dart' show Lyrics;
import '../../core/lyrics/lyrics_draft.dart';
import '../../core/lyrics/lyrics_providers.dart';
import '../../core/lyrics/lyrics_query.dart';
import '../../core/lyrics/lyrics_service.dart';
import '../../core/providers.dart';
import '../../models/track.dart';
import '../../l10n/l10n.dart';
import '../desktop/desktop_layout.dart';

/// Результат работы редактора.
enum LyricsEditorResult { cancelled, saved, savedAndSync, unsynced, reset }

/// Почему редактор открылся без готового текста.
enum _LoadNotice { failed, notFound }

/// Открывает шторку редактирования текста песни.
Future<LyricsEditorResult> showLyricsEditorSheet(
  BuildContext context, {
  required Track track,
  required String globalId,
  bool canSync = false,
  Lyrics? initialLyrics,
}) async {
  final result = await showDesktopModalSheet<LyricsEditorResult>(
    context: context,
    maxWidth: 640,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    showDragHandle: false,
    useRootNavigator: true,
    enableDrag: false,
    builder: (sheetCtx) => LayoutBuilder(
      builder: (context, constraints) {
        final media = MediaQuery.of(context);
        final keyboard = media.viewInsets.bottom;
        final maxHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : media.size.height;
        final availableHeight = math.max(0.0, maxHeight - keyboard);
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: SizedBox(
            height: math.min(availableHeight * 0.94, 760),
            child: _LyricsEditorSheet(
              track: track,
              globalId: globalId,
              canSync: canSync,
              initialLyrics: initialLyrics,
            ),
          ),
        );
      },
    ),
  );
  return result ?? LyricsEditorResult.cancelled;
}

class _LyricsEditorSheet extends ConsumerStatefulWidget {
  const _LyricsEditorSheet({
    required this.track,
    required this.globalId,
    required this.canSync,
    this.initialLyrics,
  });

  final Track track;
  final String globalId;
  final bool canSync;
  final Lyrics? initialLyrics;

  @override
  ConsumerState<_LyricsEditorSheet> createState() => _LyricsEditorSheetState();
}

class _LyricsEditorSheetState extends ConsumerState<_LyricsEditorSheet> {
  final TextEditingController _controller = TextEditingController();
  LyricsDraft? _oldDraft;
  String _initialText = '';
  bool _loading = true;
  bool _saving = false;
  bool _hadOverride = false;
  _LoadNotice? _loadNotice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _hasText => _controller.text.trim().isNotEmpty;

  bool get _hasTimings =>
      _oldDraft?.lines.any((line) => line.time != null) ?? false;

  Future<void> _load() async {
    final overrides = ref.read(lyricsOverridesProvider);
    LyricsDraft? draft;
    try {
      draft = await overrides.load(widget.globalId);
    } catch (error) {
      debugPrint('Lyrics editor: override load failed: $error');
    }
    _hadOverride = draft != null;

    if (draft == null) {
      final initial = widget.initialLyrics;
      if (initial != null && !initial.instrumental && !initial.isEmpty) {
        draft = LyricsDraft.fromLyrics(initial);
      } else if (initial == null) {
        final query = LyricsQuery(
          artist: widget.track.artist,
          title: widget.track.title,
          album: null,
          duration: widget.track.duration,
        );
        if (query.valid) {
          try {
            final result = await ref.read(lyricsServiceProvider).fetch(query);
            final lyrics = result.lyrics;
            if (result.status == LyricsFetchStatus.ok &&
                lyrics != null &&
                !lyrics.instrumental &&
                !lyrics.isEmpty) {
              draft = LyricsDraft.fromLyrics(lyrics);
            } else if (result.status == LyricsFetchStatus.error) {
              _loadNotice = _LoadNotice.failed;
            }
          } catch (error) {
            debugPrint('Lyrics editor: fetch failed: $error');
            _loadNotice = _LoadNotice.failed;
          }
        }
      }
      if (draft == null && _loadNotice == null) {
        _loadNotice = _LoadNotice.notFound;
      }
    }

    if (!mounted) return;
    _oldDraft = draft ?? LyricsDraft.empty();
    _controller.text = _oldDraft!.lines.map((line) => line.text).join('\n');
    _initialText = _controller.text;
    setState(() => _loading = false);
  }

  Future<void> _save({required bool sync}) async {
    FocusScope.of(context).unfocus();
    if (!_hasText || _saving) return;

    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      final draft = LyricsDraft.mergeText(
        _oldDraft ?? LyricsDraft.empty(),
        _controller.text,
      );
      if (!draft.hasAnyText) return;
      await ref.read(lyricsOverridesProvider).save(widget.globalId, draft);
      if (!mounted) return;
      _oldDraft = draft;
      _initialText = _controller.text;
      Navigator.of(
        context,
      ).pop(sync ? LyricsEditorResult.savedAndSync : LyricsEditorResult.saved);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.lyricsEditorSaveFailed('$error'))),
      );
    }
  }

  /// Очищает все тайминги, сохраняя текст: можно начать sync заново.
  Future<void> _unsync() async {
    final old = _oldDraft;
    if (old == null || !_hasTimings) return;
    final l10n = context.l10n;
    final confirmed = await _confirm(
      title: l10n.lyricsUnsyncTitle,
      body: l10n.lyricsUnsyncBody,
      action: l10n.lyricsUnsyncAction,
      cancelLabel: l10n.cancel,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    final cleared = old.copyWith(
      lines: <LyricsDraftLine>[
        for (final line in old.lines) line.copyWith(clearTime: true),
      ],
    );
    try {
      await ref.read(lyricsOverridesProvider).save(widget.globalId, cleared);
      if (!mounted) return;
      _oldDraft = cleared;
      _initialText = _controller.text;
      Navigator.of(context).pop(LyricsEditorResult.unsynced);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.lyricsUnsyncFailed('$error'))),
      );
    }
  }

  Future<void> _reset() async {
    final l10n = context.l10n;
    final confirmed = await _confirm(
      title: l10n.lyricsResetTitle,
      body: l10n.lyricsResetBody,
      action: l10n.lyricsResetAction,
      cancelLabel: l10n.cancel,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(lyricsOverridesProvider).reset(widget.globalId);
      if (!mounted) return;
      Navigator.of(context).pop(LyricsEditorResult.reset);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.lyricsResetFailed('$error'))));
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String body,
    required String action,
    required String cancelLabel,
  }) {
    final colors = ref.read(animatedPaletteProvider);
    return showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: colors.elevated,
        title: Text(
          title,
          style: TextStyle(color: colors.textPrimary, fontSize: 16),
        ),
        content: Text(
          body,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              cancelLabel,
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.background,
            ),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDiscard() async {
    if (_controller.text == _initialText) return true;
    final result = await _confirm(
      title: context.l10n.lyricsDiscardTitle,
      body: context.l10n.lyricsDiscardBody,
      action: context.l10n.lyricsDiscardAction,
      cancelLabel: context.l10n.lyricsKeepEditing,
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final canSave = !_loading && !_saving && _hasText;
    // При открытой клавиатуре высота шторки уменьшается: убираем drag handle
    // (перетаскивание отключено), сведения о треке и счётчик строк, а заголовок
    // держим в одну строку, чтобы все действия остались над клавиатурой.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final loadNotice = switch (_loadNotice) {
      _LoadNotice.failed => context.l10n.lyricsEditorLoadFailed,
      _LoadNotice.notFound => context.l10n.lyricsEditorNotFound,
      null => null,
    };
    final saveButton = TextButton(
      key: const Key('lyrics_save_button'),
      onPressed: canSave ? () => _save(sync: false) : null,
      child: Text(
        context.l10n.save,
        style: TextStyle(
          color: canSave ? colors.accent : colors.textTertiary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final unsyncButton = TextButton(
      key: const Key('lyrics_unsync_button'),
      onPressed: _hasTimings ? _unsync : null,
      child: Text(
        context.l10n.lyricsUnsyncButton,
        style: TextStyle(color: colors.textSecondary),
      ),
    );
    final saveSyncButton = widget.canSync
        ? FilledButton.icon(
            key: const Key('lyrics_save_sync_button'),
            onPressed: canSave ? () => _save(sync: true) : null,
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: Text(context.l10n.lyricsSaveSync),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.background,
            ),
          )
        : null;

    final dragHandle = Center(
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 14),
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: colors.elevatedHi,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );

    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.editLyrics,
                  maxLines: keyboardOpen ? 1 : null,
                  overflow: keyboardOpen ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                color: colors.elevated,
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: colors.textSecondary,
                ),
                onSelected: (value) {
                  if (value == 'reset') _reset();
                },
                itemBuilder: (_) => [
                  if (_hadOverride ||
                      ref
                          .read(lyricsOverridesProvider)
                          .hasOverride(widget.globalId))
                    PopupMenuItem<String>(
                      value: 'reset',
                      child: Text(context.l10n.lyricsResetMenu),
                    ),
                ],
              ),
            ],
          ),
          if (!keyboardOpen) ...[
            const SizedBox(height: 4),
            Text(
              '${widget.track.artist} — ${widget.track.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            if (loadNotice != null) ...[
              const SizedBox(height: 6),
              Text(
                loadNotice,
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
            ],
          ],
        ],
      ),
    );

    final editor = _loading
        ? Center(child: CircularProgressIndicator(color: colors.accent))
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              key: const Key('lyrics_text_field'),
              controller: _controller,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: TextStyle(color: colors.textPrimary, fontSize: 15),
              decoration: InputDecoration(
                hintText: context.l10n.lyricsPasteHint,
                filled: true,
                fillColor: colors.elevated,
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          );

    final actions = Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!keyboardOpen) ...[
            Text(
              context.l10n.lyricsLineCount(_oldDraft?.timedCount ?? 0),
              style: TextStyle(color: colors.textSecondary, fontSize: 11),
            ),
            const SizedBox(height: 6),
          ],
          // В русском три действия не помещаются в одну строку
          // уже на 600 px, поэтому переносим по фактической ширине.
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [saveButton, unsyncButton, ?saveSyncButton],
          ),
        ],
      ),
    );

    // Для низкой шторки (телефон с клавиатурой, альбомная ориентация)
    // подписи кнопок не помещаются: оставляем компактные действия-иконки,
    // чтобы поле ввода не сжималось до нуля.
    final compactActions = Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          IconButton(
            key: const Key('lyrics_save_button'),
            tooltip: context.l10n.save,
            onPressed: canSave ? () => _save(sync: false) : null,
            icon: Icon(
              Icons.save_rounded,
              color: canSave ? colors.accent : colors.textTertiary,
            ),
          ),
          IconButton(
            key: const Key('lyrics_unsync_button'),
            tooltip: context.l10n.lyricsUnsyncButton,
            onPressed: _hasTimings ? _unsync : null,
            icon: Icon(
              Icons.sync_disabled_rounded,
              color: colors.textSecondary,
            ),
          ),
          if (widget.canSync)
            IconButton(
              key: const Key('lyrics_save_sync_button'),
              tooltip: context.l10n.lyricsSaveSync,
              onPressed: canSave ? () => _save(sync: true) : null,
              style: IconButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.background,
              ),
              icon: const Icon(Icons.sync_rounded),
            ),
        ],
      ),
    );

    return PopScope(
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmDiscard();
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 380;
              // На низкой шторке с клавиатурой заголовок не нужен: место
              // важнее полю ввода и действиям.
              final showHeader = !(compact && keyboardOpen);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!keyboardOpen) dragHandle,
                  if (showHeader) header,
                  SizedBox(height: showHeader ? 12 : 8),
                  Expanded(child: editor),
                  if (compact) compactActions else actions,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
