// lib/core/mobile_player/player_layout_library.dart
//
// Именованные раскладки мобильного плеера. Встроенная «Исходная» всегда
// строится из текущей композиции приложения и не сериализуется: её нельзя
// перезаписать, переименовать или удалить. Пользовательские конфиги хранят
// стабильный ID, имя и раскладку; активный ID записывается в том же JSON,
// поэтому выбор конфига и его содержимое меняются одной операцией SQLite.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'player_layout.dart';

/// Одна сохранённая раскладка.
@immutable
class MobilePlayerLayoutConfig {
  const MobilePlayerLayoutConfig({
    required this.id,
    required this.name,
    required this.layout,
    this.lyricsLayout,
    this.builtin = false,
  });

  /// ID встроенной «Исходной».
  static const String initialId = 'initial';

  final String id;

  /// Имя пользовательского конфига. Пустая строка — «Моя раскладка»
  /// (локализуется в UI). Для встроенной всегда пусто.
  final String name;

  final MobilePlayerLayout layout;
  final MobilePlayerLayout? lyricsLayout;

  /// true только для встроенной «Исходной».
  final bool builtin;

  bool get isInitial => builtin;

  MobilePlayerLayoutConfig copyWith({
    String? name,
    MobilePlayerLayout? layout,
    MobilePlayerLayout? lyricsLayout,
    bool clearLyricsLayout = false,
  }) {
    return MobilePlayerLayoutConfig(
      id: id,
      name: name ?? this.name,
      layout: layout ?? this.layout,
      lyricsLayout: clearLyricsLayout
          ? null
          : (lyricsLayout ?? this.lyricsLayout),
      builtin: builtin,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'layout': layout.toJson(),
    if (lyricsLayout != null) 'lyricsLayout': lyricsLayout!.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is MobilePlayerLayoutConfig &&
      other.id == id &&
      other.name == name &&
      other.layout == layout &&
      other.lyricsLayout == lyricsLayout &&
      other.builtin == builtin;

  @override
  int get hashCode => Object.hash(id, name, layout, lyricsLayout, builtin);
}

/// Встроенная «Исходная» — всегда первая в списке.
MobilePlayerLayoutConfig initialLayoutConfig() => MobilePlayerLayoutConfig(
  id: MobilePlayerLayoutConfig.initialId,
  name: '',
  layout: MobilePlayerLayoutTemplates.current(),
  builtin: true,
);

/// Набор конфигов и активный ID.
@immutable
class MobilePlayerLayoutLibrary {
  const MobilePlayerLayoutLibrary({
    required this.configs,
    required this.activeId,
    this.version = formatVersion,
    this.damagedIds = const {},
    this.noticeName,
  });

  /// Версия формата набора. 1 — именованные конфиги.
  static const int formatVersion = 1;

  /// Ключ набора в настройках SQLite.
  static const String storageKey = 'mobile_player_layout_configs';

  /// Старый одиночный ключ — только для чтения и миграции.
  static const String legacyKey = MobilePlayerLayout.storageKey;

  /// «Исходная» всегда первая.
  final List<MobilePlayerLayoutConfig> configs;
  final String activeId;
  final int version;

  /// ID конфигов, которые не удалось разобрать. Не сериализуется.
  final Set<String> damagedIds;

  /// Имя повреждённого конфига для сообщения пользователю.
  final String? noticeName;

  MobilePlayerLayoutConfig get initial => configs.first;

  MobilePlayerLayoutConfig? byId(String id) {
    for (final config in configs) {
      if (config.id == id) return config;
    }
    return null;
  }

  MobilePlayerLayoutConfig get active {
    final found = byId(activeId);
    if (found != null) return found;
    return initial;
  }

  List<MobilePlayerLayoutConfig> get userConfigs =>
      configs.where((config) => !config.builtin).toList();

  MobilePlayerLayoutLibrary copyWith({
    List<MobilePlayerLayoutConfig>? configs,
    String? activeId,
    Set<String>? damagedIds,
    String? noticeName,
    bool clearNotice = false,
  }) {
    return MobilePlayerLayoutLibrary(
      configs: configs ?? this.configs,
      activeId: activeId ?? this.activeId,
      version: version,
      damagedIds: damagedIds ?? this.damagedIds,
      noticeName: clearNotice ? null : (noticeName ?? this.noticeName),
    );
  }

  Map<String, Object?> toJson() => {
    'version': formatVersion,
    'activeId': activeId,
    'configs': [for (final config in userConfigs) config.toJson()],
  };

  String encode() => jsonEncode(toJson());

  /// Разбирает набор. Встроенная «Исходная» добавляется всегда; битые
  /// пользовательские конфиги пропускаются, их ID остаются в
  /// [damagedIds] для сообщения и диагностики. Если активного конфига
  /// нет или он битый, активной становится «Исходная».
  static MobilePlayerLayoutLibrary decode(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (error) {
      throw MobilePlayerLayoutFormatError(
        'library is not json: ${error.message}',
      );
    }
    if (decoded is! Map<String, Object?>) {
      throw const MobilePlayerLayoutFormatError(
        'library root is not an object',
      );
    }
    final version = decoded['version'];
    if (version is! num || version < 1) {
      throw const MobilePlayerLayoutFormatError('library invalid version');
    }
    if (version.toInt() > formatVersion) {
      throw MobilePlayerLayoutVersionError(version.toInt(), raw);
    }
    final rawConfigs = decoded['configs'];
    if (rawConfigs is! List) {
      throw const MobilePlayerLayoutFormatError(
        'library configs is not a list',
      );
    }
    final parsed = <MobilePlayerLayoutConfig>[];
    final ids = <String>{MobilePlayerLayoutConfig.initialId};
    final damaged = <String>{};
    String? noticeName;
    for (final item in rawConfigs) {
      if (item is! Map<String, Object?>) continue;
      final id = '${item['id'] ?? ''}'.trim();
      if (id.isEmpty || id == MobilePlayerLayoutConfig.initialId) continue;
      final name = '${item['name'] ?? ''}'.trim();
      if (ids.contains(id)) continue;
      final rawLayout = item['layout'];
      if (rawLayout is! Map<String, Object?>) {
        damaged.add(id);
        noticeName ??= name.isEmpty ? null : name;
        continue;
      }
      try {
        final layout = MobilePlayerLayout.decode(jsonEncode(rawLayout));
        final rawLyrics = item['lyricsLayout'];
        final lyrics = rawLyrics == null
            ? null
            : MobilePlayerLayout.decode(jsonEncode(rawLyrics));
        if (lyrics != null &&
            !lyrics[MobilePlayerElementId.lyricsPanel].visible) {
          throw const MobilePlayerLayoutFormatError('lyrics panel missing');
        }
        parsed.add(
          MobilePlayerLayoutConfig(
            id: id,
            name: name,
            layout: layout.sanitized(),
            lyricsLayout: lyrics?.sanitized(),
          ),
        );
        ids.add(id);
      } on MobilePlayerLayoutVersionError {
        // Один конфиг новой версии не должен блокировать остальные.
        damaged.add(id);
        noticeName ??= name.isEmpty ? null : name;
      } on MobilePlayerLayoutFormatError {
        damaged.add(id);
        noticeName ??= name.isEmpty ? null : name;
      }
    }
    final active = '${decoded['activeId'] ?? ''}'.trim();
    return MobilePlayerLayoutLibrary(
      configs: [initialLayoutConfig(), ...parsed],
      activeId: active.isEmpty ? MobilePlayerLayoutConfig.initialId : active,
      damagedIds: Set.unmodifiable(damaged),
      noticeName: noticeName,
    );
  }

  /// Детерминированный ID для миграции одиночной записи. Повторный
  /// импорт того же бэкапа не создаёт второй конфиг.
  static String legacyConfigId(String raw) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(raw)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return 'legacy-${hash.toRadixString(16).padLeft(8, '0')}';
  }

  @override
  bool operator ==(Object other) {
    if (other is! MobilePlayerLayoutLibrary) return false;
    if (other.activeId != activeId) return false;
    if (other.configs.length != configs.length) return false;
    for (var i = 0; i < configs.length; i++) {
      if (other.configs[i] != configs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(activeId, Object.hashAll(configs));
}
