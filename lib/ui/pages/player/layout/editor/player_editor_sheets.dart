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

const _sheetRadius = 24.0;

const _gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 3,
  mainAxisSpacing: 12,
  crossAxisSpacing: 12,
  childAspectRatio: 0.85,
);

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
  }
}

/// Шит «Зоны»: добавление отсутствующих на сцене зон. Уже стоящие на
/// сцене зоны здесь не показываются — их выбирают тапом на самой сцене.
Future<void> showPlayerEditorZonesSheet(
  BuildContext context, {
  required List<PlayerZone> zones,
  required ValueChanged<PlayerZone> onAdd,
}) {
  return showDesktopModalSheet<void>(
    context: context,
    maxWidth: 560,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    showDragHandle: false,
    useRootNavigator: true,
    builder: (_) => _PlayerEditorZonesSheet(zones: zones, onAdd: onAdd),
  );
}

/// Шит «Темы»: сохранённые раскладки и базовый конфиг. Применение
/// конфига только загружает его в черновик редактора: запись происходит
/// по кнопке done, поэтому back отменяет выбор темы.
Future<void> showPlayerEditorThemesSheet(
  BuildContext context, {
  required String currentConfigId,
  required Future<bool> Function(MobilePlayerLayoutConfig config) onApply,
}) {
  return showDesktopModalSheet<void>(
    context: context,
    maxWidth: 560,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    showDragHandle: false,
    useRootNavigator: true,
    builder: (_) => _PlayerEditorThemesSheet(
      currentConfigId: currentConfigId,
      onApply: onApply,
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────
//  Каркас шита
// ─────────────────────────────────────────────────────────────────────

class _EditorSheetFrame extends StatelessWidget {
  const _EditorSheetFrame({
    required this.title,
    required this.colors,
    required this.contentBuilder,
    this.hint,
    this.footer,
  });

  final String title;
  final AppColors colors;
  final Widget Function(ScrollController controller) contentBuilder;
  final String? hint;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return DraggableScrollableSheet(
      initialChildSize: 0.51,
      minChildSize: 0.25,
      maxChildSize: 0.95,
      expand: false,
      snap: true,
      snapSizes: const [0.51, 0.95],
      builder: (context, controller) {
        return Container(
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(_sheetRadius),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 16),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textPrimary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
              ),
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    hint!,
                    style: TextStyle(color: colors.textTertiary, fontSize: 13),
                  ),
                ),
              Flexible(child: contentBuilder(controller)),
              ?footer,
              Container(height: bottomInset, color: Colors.transparent),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
//  Зоны
// ─────────────────────────────────────────────────────────────────────

class _PlayerEditorZonesSheet extends ConsumerWidget {
  const _PlayerEditorZonesSheet({required this.zones, required this.onAdd});

  final List<PlayerZone> zones;
  final ValueChanged<PlayerZone> onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(animatedPaletteProvider);
    final l = context.l10n;

    return _EditorSheetFrame(
      title: l.playerEditorZones,
      colors: colors,
      hint: zones.isEmpty ? l.playerEditorAllZonesAdded : l.playerEditorZonesHint,
      contentBuilder: (controller) {
        return GridView.builder(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          gridDelegate: _gridDelegate,
          itemCount: zones.length,
          itemBuilder: (context, index) {
            final zone = zones[index];
            return _EditorTile(
              key: ValueKey('player_editor_zone_tile_${zone.id}'),
              colors: colors,
              icon: _zoneIcon(zone),
              label: playerEditorZoneLabel(context, zone),
              selected: false,
              onTap: () {
                HapticHelper.light(ref: ref);
                onAdd(zone);
                Navigator.of(context).pop();
              },
            );
          },
        );
      },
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
  }
}

// ─────────────────────────────────────────────────────────────────────
//  Темы / конфиги
// ─────────────────────────────────────────────────────────────────────

class _PlayerEditorThemesSheet extends ConsumerStatefulWidget {
  const _PlayerEditorThemesSheet({
    required this.currentConfigId,
    required this.onApply,
  });

  /// Конфиг, который открыт в черновике редактора.
  final String currentConfigId;
  final Future<bool> Function(MobilePlayerLayoutConfig config) onApply;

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

    return _EditorSheetFrame(
      title: l.playerEditorThemes,
      colors: colors,
      hint: state.userConfigs.isEmpty ? l.playerEditorNoSavedLayouts : null,
      footer: canApply
          ? _EditorApplyBar(
              colors: colors,
              label: l.playerEditorApplyLayout,
              onPressed: () => _apply(pending),
            )
          : null,
      contentBuilder: (controller) {
        return GridView.builder(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          gridDelegate: _gridDelegate,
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
        );
      },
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
  });

  final AppColors colors;
  final String initialName;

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
        l.rename,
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
    required this.selected,
    required this.onTap,
  });

  final AppColors colors;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      color: colors.elevated,
                      child: Center(
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: colors.background,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            icon,
                            color: colors.textPrimary,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                    if (selected)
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
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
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
