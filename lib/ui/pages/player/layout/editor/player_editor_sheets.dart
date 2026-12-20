// lib/ui/pages/player/layout/editor/player_editor_sheets.dart
//
// Шиты редактора: «+» (зоны сцены) и «Темы» (сохранённые раскладки).
// Оформление повторяет add_to_playlist_sheet: ручка, заголовок, сетка
// плиток и нижняя кнопка действия.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/mobile_player/player_layout_library.dart';
import '../../../../../core/mobile_player/player_zone_layout.dart';
import '../../../../../core/platform/haptic_helper.dart';
import '../../../../../core/providers/global_theme_provider.dart';
import '../../../../../core/providers/mobile_player_layout_provider.dart';
import '../../../../../l10n/l10n.dart';
import '../../../../desktop/desktop_layout.dart';
import '../../../../effects/motion.dart';
import '../../../../widgets/draggable_grid_sheet.dart';

SliverGridDelegate _gridDelegate(BuildContext context) {
  final largeText = MediaQuery.textScalerOf(context).scale(18) > 24;
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: largeText ? 2 : 3,
    mainAxisSpacing: 12,
    crossAxisSpacing: 12,
    childAspectRatio: 0.85,
  );
}

/// Подпись зоны сцены. Общая для сцены и шита «Зоны».
String playerEditorZoneLabel(BuildContext context, PlayerZone zone) {
  final l = context.l10n;
  switch (zone) {
    case PlayerZone.artwork:
      return l.playerEditorZoneArtwork;
    case PlayerZone.data:
      return l.playerEditorZoneData;
    case PlayerZone.controls:
      return l.playerEditorZoneControls;
    case PlayerZone.slider:
      return l.playerEditorZoneSlider;
    case PlayerZone.bottom:
      return l.playerEditorZoneBottom;
    case PlayerZone.lyricsPanel:
      return l.playerEditorZoneLyrics;
  }
}

/// Шит «Зоны»: переключение сцены и добавление отсутствующих на сцене зон.
Future<void> showPlayerEditorZonesSheet(
  BuildContext context, {
  required List<PlayerZone> zones,
  required ValueChanged<PlayerZone> onAdd,
  bool? lyricsScene,
  ValueChanged<bool>? onSelectScene,
}) {
  return showDesktopModalSheet<void>(
    context: context,
    maxWidth: 560,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    useRootNavigator: true,
    builder: (_) => _PlayerEditorZonesSheet(
      zones: zones,
      onAdd: onAdd,
      lyricsScene: lyricsScene,
      onSelectScene: onSelectScene,
    ),
  );
}

/// Шит «Темы»: сохранённые раскладки, базовый конфиг и сохранение как новой.
Future<void> showPlayerEditorThemesSheet(
  BuildContext context, {
  required String currentConfigId,
  required Future<bool> Function(MobilePlayerLayoutConfig config) onApply,
  Future<bool> Function(String name)? onSaveAsNew,
}) {
  return showDesktopModalSheet<void>(
    context: context,
    maxWidth: 560,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    useRootNavigator: true,
    builder: (_) => _PlayerEditorThemesSheet(
      currentConfigId: currentConfigId,
      onApply: onApply,
      onSaveAsNew: onSaveAsNew,
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────
//  Зоны
// ─────────────────────────────────────────────────────────────────────

class _PlayerEditorZonesSheet extends ConsumerWidget {
  const _PlayerEditorZonesSheet({
    required this.zones,
    required this.onAdd,
    this.lyricsScene,
    this.onSelectScene,
  });

  final List<PlayerZone> zones;
  final ValueChanged<PlayerZone> onAdd;
  final bool? lyricsScene;
  final ValueChanged<bool>? onSelectScene;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final l = context.l10n;
    final hasSceneSwitch = lyricsScene != null && onSelectScene != null;

    return DraggableGridSheet(
      title: l.playerEditorZones,
      colors: colors,
      hint: zones.isEmpty
          ? l.playerEditorAllZonesAdded
          : l.playerEditorZonesHint,
      footer: hasSceneSwitch
          ? _SceneSwitchBar(
              colors: colors,
              lyricsScene: lyricsScene!,
              onSelect: (lyrics) {
                HapticHelper.light(ref: ref);
                onSelectScene!(lyrics);
                Navigator.of(context).pop();
              },
            )
          : null,
      sliver: SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        sliver: SliverGrid.builder(
          gridDelegate: _gridDelegate(context),
          itemCount: zones.length,
          itemBuilder: (context, index) {
            final zone = zones[index];
            final label = playerEditorZoneLabel(context, zone);
            return _EditorTile(
              key: ValueKey('player_editor_zone_tile_${zone.id}'),
              colors: colors,
              icon: _zoneIcon(zone),
              label: label,
              fitSingleLine: !label.contains(' '),
              onTap: () {
                HapticHelper.light(ref: ref);
                onAdd(zone);
                Navigator.of(context).pop();
              },
            );
          },
        ),
      ),
    );
  }
}

IconData _zoneIcon(PlayerZone zone) {
  switch (zone) {
    case PlayerZone.artwork:
      return Icons.image_outlined;
    case PlayerZone.data:
      return Icons.text_fields_rounded;
    case PlayerZone.controls:
      return Icons.play_circle_outline_rounded;
    case PlayerZone.slider:
      return Icons.linear_scale_rounded;
    case PlayerZone.bottom:
      return Icons.tune_rounded;
    case PlayerZone.lyricsPanel:
      return Icons.lyrics_outlined;
  }
}

class _SceneSwitchBar extends StatelessWidget {
  const _SceneSwitchBar({
    required this.colors,
    required this.lyricsScene,
    required this.onSelect,
  });

  final AppColors colors;
  final bool lyricsScene;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: _SceneChip(
              key: const Key('player_editor_scene_player'),
              colors: colors,
              icon: Icons.music_note_rounded,
              label: l.playerEditorScenePlayer,
              selected: !lyricsScene,
              onTap: () => onSelect(false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _SceneChip(
              key: const Key('player_editor_scene_lyrics'),
              colors: colors,
              icon: Icons.lyrics_outlined,
              label: l.playerEditorSceneLyrics,
              selected: lyricsScene,
              onTap: () => onSelect(true),
            ),
          ),
        ],
      ),
    );
  }
}

class _SceneChip extends StatelessWidget {
  const _SceneChip({
    super.key,
    required this.colors,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final AppColors colors;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.elevatedHi : colors.elevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: selected
              ? colors.textPrimary
              : colors.outline.withValues(alpha: 0.4),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: colors.textPrimary),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
//  Темы / конфиги
// ─────────────────────────────────────────────────────────────────────

class _PlayerEditorThemesSheet extends ConsumerStatefulWidget {
  const _PlayerEditorThemesSheet({
    required this.currentConfigId,
    required this.onApply,
    this.onSaveAsNew,
  });

  /// Конфиг, который открыт в черновике редактора.
  final String currentConfigId;
  final Future<bool> Function(MobilePlayerLayoutConfig config) onApply;
  final Future<bool> Function(String name)? onSaveAsNew;

  @override
  ConsumerState<_PlayerEditorThemesSheet> createState() =>
      _PlayerEditorThemesSheetState();
}

class _PlayerEditorThemesSheetState
    extends ConsumerState<_PlayerEditorThemesSheet> {
  String? _pendingId;
  bool _applying = false;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(animatedPaletteProvider);
    final l = context.l10n;
    final state = ref.watch(mobilePlayerLayoutProvider);
    final pendingId = _pendingId ?? widget.currentConfigId;
    final pending = state.byId(pendingId);
    final canApply =
        pending != null && pending.id != widget.currentConfigId && !_applying;
    final canSaveAsNew = widget.onSaveAsNew != null && !_applying;

    Widget? footer;
    if (canApply) {
      footer = _EditorApplyBar(
        colors: colors,
        label: l.playerEditorApplyLayout,
        onPressed: () => _apply(pending),
      );
    } else if (canSaveAsNew) {
      footer = Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            key: const Key('player_editor_save_as_new'),
            onPressed: _saveAsNew,
            icon: Icon(
              Icons.add_rounded,
              color: colors.textPrimary,
              size: 20,
            ),
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                l.playerEditorSaveAsNew,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: colors.elevatedHi, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
          ),
        ),
      );
    }

    return DraggableGridSheet(
      title: l.playerEditorThemes,
      colors: colors,
      hint: state.userConfigs.isEmpty ? l.playerEditorNoSavedLayouts : null,
      footer: footer,
      sliver: SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        sliver: SliverGrid.builder(
          gridDelegate: _gridDelegate(context),
          itemCount: state.configs.length,
          itemBuilder: (context, index) {
            final config = state.configs[index];
            final name = config.isInitial
                ? l.playerEditorDefaultLayout
                : (config.name.isEmpty ? l.playerEditorMyLayout : config.name);
            final tile = _EditorTile(
              key: ValueKey('player_editor_config_${config.id}'),
              colors: colors,
              icon: config.isInitial
                  ? Icons.restart_alt_rounded
                  : Icons.dashboard_customize_rounded,
              label: name,
              selected: config.id == pendingId,
              onTap: _applying
                  ? null
                  : () {
                      HapticHelper.light(ref: ref);
                      setState(() => _pendingId = config.id);
                    },
            );
            if (config.isInitial) return tile;
            return Stack(
              children: [
                Positioned.fill(child: tile),
                Positioned(
                  top: 0,
                  right: 0,
                  child: _ConfigMenu(
                    colors: colors,
                    canDelete: config.id != widget.currentConfigId,
                    onRename: _applying ? null : () => _rename(config),
                    onDelete: _applying ? null : () => _delete(config),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _apply(MobilePlayerLayoutConfig config) async {
    if (_applying) return;
    HapticHelper.light(ref: ref);
    setState(() => _applying = true);
    final applied = await widget.onApply(config);
    if (!mounted) return;
    setState(() => _applying = false);
    if (applied) Navigator.of(context).pop();
  }

  Future<void> _saveAsNew() async {
    final save = widget.onSaveAsNew;
    if (_applying || save == null) return;
    final colors = ref.read(animatedPaletteProvider);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameLayoutDialog(
        colors: colors,
        initialName: context.l10n.playerEditorMyLayout,
        title: context.l10n.playerEditorSaveAsNew,
      ),
    );
    final trimmed = name?.trim() ?? '';
    if (!mounted || trimmed.isEmpty) return;
    setState(() => _applying = true);
    final saved = await save(trimmed);
    if (!mounted) return;
    setState(() => _applying = false);
    if (saved) Navigator.of(context).pop();
  }

  Future<void> _rename(MobilePlayerLayoutConfig config) async {
    final colors = ref.read(animatedPaletteProvider);
    final name = await showDialog<String>(
      context: context,
      builder: (_) =>
          _RenameLayoutDialog(colors: colors, initialName: config.name),
    );
    final trimmed = name?.trim() ?? '';
    if (!mounted || trimmed.isEmpty) return;
    await ref
        .read(mobilePlayerLayoutProvider.notifier)
        .renameConfig(config.id, trimmed);
  }

  Future<void> _delete(MobilePlayerLayoutConfig config) async {
    final colors = ref.read(animatedPaletteProvider);
    final l = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: colors.elevated,
        title: Text(
          l.delete,
          style: TextStyle(color: colors.textPrimary, fontSize: 16),
        ),
        content: Text(
          config.name.isEmpty ? l.playerEditorMyLayout : config.name,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l.cancel, style: TextStyle(color: colors.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: colors.accent),
            child: Text(l.delete, style: TextStyle(color: colors.textPrimary)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(mobilePlayerLayoutProvider.notifier)
        .deleteConfig(config.id);
    if (!mounted) return;
    setState(() {
      if (_pendingId == config.id) _pendingId = null;
    });
  }
}

// ─────────────────────────────────────────────────────────────────────
//  Плитка и нижняя кнопка
// ─────────────────────────────────────────────────────────────────────

/// Меню пользовательского конфига: переименовать или удалить. «Исходную»
/// изменить нельзя, поэтому у неё меню нет. Конфиг, открытый в черновике,
/// удалять нельзя: редактор остался бы с ссылкой на несуществующую запись.
class _ConfigMenu extends StatelessWidget {
  const _ConfigMenu({
    required this.colors,
    required this.canDelete,
    required this.onRename,
    required this.onDelete,
  });

  final AppColors colors;
  final bool canDelete;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return SizedBox(
      width: 40,
      height: 40,
      child: PopupMenuButton<String>(
        key: const Key('player_editor_config_menu'),
        padding: EdgeInsets.zero,
        iconSize: 18,
        icon: Icon(Icons.more_vert_rounded, color: colors.textPrimary),
        color: colors.elevated,
        tooltip: l.playerLayoutMoreLabel,
        onSelected: (value) {
          if (value == 'rename') onRename?.call();
          if (value == 'delete') onDelete?.call();
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'rename',
            child: Text(
              l.rename,
              style: TextStyle(color: colors.textPrimary),
            ),
          ),
          if (canDelete)
            PopupMenuItem(
              value: 'delete',
              child: Text(
                l.delete,
                style: TextStyle(color: colors.textPrimary),
              ),
            ),
        ],
      ),
    );
  }
}

/// Диалог имени раскладки. Контроллер живёт в State, чтобы не уничтожаться,
/// пока идёт анимация закрытия диалога.
class _RenameLayoutDialog extends StatefulWidget {
  const _RenameLayoutDialog({
    required this.colors,
    required this.initialName,
    this.title,
  });

  final AppColors colors;
  final String initialName;
  final String? title;

  @override
  State<_RenameLayoutDialog> createState() => _RenameLayoutDialogState();
}

class _RenameLayoutDialogState extends State<_RenameLayoutDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final colors = widget.colors;
    return AlertDialog(
      backgroundColor: colors.elevated,
      title: Text(
        widget.title ?? l.rename,
        style: TextStyle(color: colors.textPrimary, fontSize: 16),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        style: TextStyle(color: colors.textPrimary),
        decoration: InputDecoration(hintText: l.playerEditorLayoutName),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel, style: TextStyle(color: colors.textSecondary)),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(backgroundColor: colors.accent),
          child: Text(l.save, style: TextStyle(color: colors.textPrimary)),
        ),
      ],
    );
  }
}

class _EditorTile extends StatelessWidget {
  const _EditorTile({
    super.key,
    required this.colors,
    required this.icon,
    required this.label,
    this.fitSingleLine = false,
    this.selected,
    required this.onTap,
  });

  final AppColors colors;
  final IconData icon;
  final String label;
  final bool fitSingleLine;
  final bool? selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final caption = Text(
      label,
      maxLines: MediaQuery.textScalerOf(context).scale(18) > 24 ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    );
    const radius = BorderRadius.all(Radius.circular(12));
    final isTheme = selected != null;
    final isSelected = selected == true;
    final iconBadge = Center(
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: colors.background,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: colors.textPrimary, size: 22),
      ),
    );
    final tile = Column(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: radius,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: isTheme
                    ? Border.all(
                        color: isSelected
                            ? colors.accent
                            : colors.textSecondary.withValues(alpha: 0.35),
                        width: isSelected ? 2 : 1,
                      )
                    : null,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isTheme)
                    Ink(
                      decoration: BoxDecoration(
                        color: colors.elevated,
                        borderRadius: radius,
                      ),
                      child: iconBadge,
                    )
                  else
                    ColoredBox(color: colors.elevated, child: iconBadge),
                  if (isSelected)
                    Container(
                      color: Colors.black.withValues(alpha: 0.35),
                      child: Center(
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            color: Colors.black87,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (fitSingleLine)
          FittedBox(fit: BoxFit.scaleDown, child: caption)
        else
          caption,
      ],
    );
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: isTheme
          ? Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                excludeFromSemantics: true,
                splashColor: colors.accent.withValues(alpha: 0.22),
                highlightColor: colors.accent.withValues(alpha: 0.12),
                child: tile,
              ),
            )
          : GestureDetector(onTap: onTap, child: tile),
    );
  }
}

class _EditorApplyBar extends StatelessWidget {
  const _EditorApplyBar({
    required this.colors,
    required this.label,
    required this.onPressed,
  });

  final AppColors colors;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.transparent,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1.0, end: 0.0),
        duration: Motion.duration(context, MotionDurations.page),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) {
          return Transform.translate(
            offset: Offset(0, value * 80),
            child: child,
          );
        },
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            onPressed: onPressed,
            icon: Icon(
              Icons.check_rounded,
              color: colors.textPrimary,
              size: 20,
            ),
            label: Text(
              label,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.elevatedHi,
              foregroundColor: Colors.black,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
              padding: EdgeInsets.zero,
              minimumSize: const Size(double.infinity, 52),
            ),
          ),
        ),
      ),
    );
  }
}
