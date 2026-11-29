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
import '../desktop/desktop_layout.dart';

/// Результат работы редактора.
enum LyricsEditorResult { cancelled, saved, savedAndSync, unsynced, reset }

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
        final maxHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return SizedBox(
          height: math.min(maxHeight * 0.94, 760),
          child: _LyricsEditorSheet(
            track: track,
            globalId: globalId,
            canSync: canSync,
            initialLyrics: initialLyrics,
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
  String? _loadNotice;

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
              _loadNotice = "Couldn't load lyrics. You can add text manually.";
            }
          } catch (error) {
            debugPrint('Lyrics editor: fetch failed: $error');
            _loadNotice = "Couldn't load lyrics. You can add text manually.";
          }
        }
      }
      if (draft == null && _loadNotice == null) {
        _loadNotice = 'No lyrics found. You can add text manually.';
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to save lyrics: $error')));
    }
  }

  /// Очищает все тайминги, сохраняя текст: можно начать sync заново.
  Future<void> _unsync() async {
    final old = _oldDraft;
    if (old == null || !_hasTimings) return;
    final confirmed = await _confirm(
      title: 'Unsync lyrics?',
      body: 'All line timings will be cleared. The text will be kept.',
      action: 'Unsync',
      cancelLabel: 'Cancel',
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to unsync: $error')));
    }
  }

  Future<void> _reset() async {
    final confirmed = await _confirm(
      title: 'Reset lyrics?',
      body: 'Your edits will be deleted. Lyrics will be downloaded again.',
      action: 'Reset',
      cancelLabel: 'Cancel',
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
      ).showSnackBar(SnackBar(content: Text('Failed to reset: $error')));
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
      title: 'Discard changes?',
      body: 'Your lyrics edits will be lost.',
      action: 'Discard',
      cancelLabel: 'Keep editing',
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final canSave = !_loading && !_saving && _hasText;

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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 14),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.elevatedHi,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Edit lyrics',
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
                              const PopupMenuItem<String>(
                                value: 'reset',
                                child: Text('Reset lyrics'),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${widget.track.artist} — ${widget.track.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    if (_loadNotice != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _loadNotice!,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(color: colors.accent),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: TextField(
                          key: const Key('lyrics_text_field'),
                          controller: _controller,
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 15,
                          ),
                          decoration: InputDecoration(
                            hintText:
                                'Paste lyrics here. One line per lyric line.',
                            filled: true,
                            fillColor: colors.elevated,
                            contentPadding: const EdgeInsets.all(12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
              ),
              Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.outline)),
                ),
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'One line per lyric line · ${_oldDraft?.timedCount ?? 0} timed',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        TextButton(
                          key: const Key('lyrics_save_button'),
                          onPressed: canSave ? () => _save(sync: false) : null,
                          child: Text(
                            'Save',
                            style: TextStyle(
                              color: canSave
                                  ? colors.accent
                                  : colors.textTertiary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('lyrics_unsync_button'),
                          onPressed: _hasTimings ? _unsync : null,
                          child: Text(
                            'Unsync lyrics',
                            style: TextStyle(color: colors.textSecondary),
                          ),
                        ),
                        const Spacer(),
                        if (widget.canSync)
                          FilledButton.icon(
                            key: const Key('lyrics_save_sync_button'),
                            onPressed: canSave ? () => _save(sync: true) : null,
                            icon: const Icon(Icons.sync_rounded, size: 18),
                            label: const Text('Save & sync'),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.accent,
                              foregroundColor: colors.background,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
