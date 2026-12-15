// lib/ui/widgets/track_edit_sheet.dart
//
// Шторка ручного исправления Artist/Title трека. Открывается плиткой
// «Edit info» из TrackActionsGroup. Подсказка из имени файла Soulseek
// предлагается, но НЕ применяется автоматически.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../core/providers.dart';
import '../../core/repositories/track_metadata_repository.dart';
import '../../models/track.dart';
import '../../sources/soulseek_artwork_query.dart';
import '../../sources/soulseek_source.dart';
import '../desktop/desktop_layout.dart';
import 'artwork.dart';

Future<Track?> showTrackEditSheet(
  BuildContext context, {
  required Track track,
}) {
  return showDesktopModalSheet<Track>(
    context: context,
    maxWidth: 520,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    useRootNavigator: true,
    builder: (_) => _TrackEditSheet(track: track),
  );
}

class _TrackEditSheet extends ConsumerStatefulWidget {
  const _TrackEditSheet({required this.track});

  final Track track;

  @override
  ConsumerState<_TrackEditSheet> createState() => _TrackEditSheetState();
}

class _TrackEditSheetState extends ConsumerState<_TrackEditSheet> {
  late Track _base;
  late final TextEditingController _artistController;
  late final TextEditingController _titleController;
  TrackMetadataOverride? _original;
  ({String artist, String title})? _suggestion;
  bool _saving = false;
  String? _titleError;

  @override
  void initState() {
    super.initState();
    _base = TrackMetadataRepository.instance.apply(widget.track);
    _artistController = TextEditingController(text: _base.artist);
    _titleController = TextEditingController(text: _base.title);
    _original = TrackMetadataRepository.instance.forGlobalId(_base.globalId);
    _suggestion = _computeSuggestion();
  }

  @override
  void dispose() {
    _artistController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  /// Подсказка только для Soulseek и только если она отличается от того,
  /// что уже показано в полях. Парсер имён не ужесточаем.
  ({String artist, String title})? _computeSuggestion() {
    if (_base.sourceId != SoulseekSource.sourceId) return null;
    final remote = _base.extra['remoteFilename'] as String?;
    if (remote == null || remote.isEmpty) return null;
    final q = soulseekArtworkQuery(
      remote,
      fallbackArtist: _base.artist,
      fallbackTitle: _base.title,
    );
    if (q.artist == _base.artist && q.title == _base.title) return null;
    return q;
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = l10n.titleCannotBeEmpty);
      return;
    }
    setState(() {
      _titleError = null;
      _saving = true;
    });
    try {
      final updated = await ref
          .read(trackMetadataServiceProvider)
          .rename(track: _base, title: title, artist: _artistController.text);
      if (mounted) Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.saveFailed('$e'))));
    }
  }

  Future<void> _reset() async {
    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      final restored = await ref
          .read(trackMetadataServiceProvider)
          .reset(_base);
      if (!mounted) return;
      if (restored == null) {
        setState(() => _saving = false);
        return;
      }
      setState(() {
        _base = restored;
        _artistController.text = restored.artist;
        _titleController.text = restored.title;
        _original = null;
        _suggestion = _computeSuggestion();
        _titleError = null;
        _saving = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.originalRestored)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.resetFailed('$e'))));
    }
  }

  InputDecoration _fieldDecoration(String label, AppColors colors) =>
      InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
        filled: true,
        fillColor: colors.elevated,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final suggestion = _suggestion;

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 16),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.elevatedHi,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                context.l10n.editTrackInfo,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Artwork(
                    url: _base.artworkUrl,
                    trackId: _base.id,
                    artist: _base.artist,
                    title: _base.title,
                    size: 48,
                    borderRadius: 10,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _base.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          _base.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TextField(
                key: const Key('track_edit_artist_field'),
                controller: _artistController,
                enabled: !_saving,
                decoration: _fieldDecoration(context.l10n.artist, colors),
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('track_edit_title_field'),
                controller: _titleController,
                enabled: !_saving,
                decoration: _fieldDecoration(
                  context.l10n.titleField,
                  colors,
                ).copyWith(errorText: _titleError),
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
                onChanged: (_) {
                  if (_titleError != null) {
                    setState(() => _titleError = null);
                  }
                },
              ),
              if (suggestion != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.elevated,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    spacing: 8,
                    overflowSpacing: 4,
                    overflowAlignment: OverflowBarAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            context.l10n.fromFilename,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${suggestion.artist} — ${suggestion.title}',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      TextButton(
                        key: const Key('track_edit_suggestion_use'),
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                _artistController.text = suggestion.artist;
                                _titleController.text = suggestion.title;
                                _titleError = null;
                              }),
                        child: Text(
                          context.l10n.use,
                          style: TextStyle(color: colors.accent),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_original != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const Key('track_edit_reset'),
                    onPressed: _saving ? null : _reset,
                    child: Text(
                      context.l10n.resetToOriginal,
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: colors.outline),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: Text(
                        context.l10n.cancel,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const Key('track_edit_save'),
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.accent,
                        foregroundColor: colors.background,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(context.l10n.save),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
