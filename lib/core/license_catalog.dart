// lib/core/license_catalog.dart
//
// Каталог лицензий для собственного экрана Settings → About → Licenses.
//
// Источники данных:
//  - LicenseRegistry (тексты лицензий пакетов Dart/Flutter и наших
//    нативных компонентов, зарегистрированных в AppLicenses);
//  - pubspec.yaml (прямые зависимости);
//  - pubspec.lock (версии всех pub-пакетов).
//
// Экран группирует пакеты так:
//  - Player + нативные компоненты + прямые зависимости из pubspec;
//  - транзитивные pub-пакеты (свёрнутая подгруппа);
//  - платформа и движок Flutter (abseil-cpp, angle, flutter и т.п.).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:yaml/yaml.dart';

import 'app_licenses.dart';
import 'license_kind.dart';

/// Один текст лицензии пакета.
class LicenseText {
  const LicenseText({required this.text, required this.kind, this.title});

  final String text;
  final LicenseKind kind;

  /// Подпись для нескольких лицензий одного пакета
  /// (например, «GNU GPL v3.0» и «Third-party notices»).
  final String? title;
}

/// Пакет/компонент в каталоге лицензий.
class LicensePackage {
  const LicensePackage({
    required this.name,
    required this.version,
    required this.licenses,
    required this.direct,
    this.native = false,
    this.project = false,
  });

  final String name;
  final String version;
  final List<LicenseText> licenses;

  /// Прямая зависимость из pubspec.yaml (или нативный компонент).
  final bool direct;

  /// Нативный компонент вне pub (Soulseek.NET, Vibra).
  final bool native;

  /// Само приложение (GPL-3.0).
  final bool project;

  String get versionLabel => version.isEmpty ? '' : 'v$version';

  LicenseKind get primaryKind =>
      licenses.isEmpty ? LicenseKind.other : licenses.first.kind;

  /// Уникальные типы лицензий пакета для чипа.
  List<LicenseKind> get kinds {
    // У Player вторая запись — Third-party notices, а не отдельная лицензия.
    if (project) return const [LicenseKind.gpl3];
    final seen = <LicenseKind>[];
    for (final l in licenses) {
      if (!seen.contains(l.kind)) seen.add(l.kind);
    }
    // «Other» — это чаще всего NOTICE/дополнительный текст, а не лицензия;
    // показываем его, только если других типов нет.
    final known = seen.where((k) => k != LicenseKind.other).toList();
    if (known.isNotEmpty) return known;
    return const [LicenseKind.other];
  }
}

class LicenseCatalog {
  const LicenseCatalog({
    required this.project,
    required this.appLibraries,
    required this.transitive,
    required this.platform,
  });

  /// Player — всегда первый пункт списка.
  final LicensePackage project;

  /// Нативные компоненты и прямые зависимости pubspec.
  final List<LicensePackage> appLibraries;

  /// Транзитивные pub-зависимости (показываются свёрнуто).
  final List<LicensePackage> transitive;

  /// Flutter engine и SDK (показывается свёрнуто).
  final List<LicensePackage> platform;

  /// Загружает assets и читает LicenseRegistry.
  static Future<LicenseCatalog> load() async {
    AppLicenses.register();

    final pubspecText = await _tryAsset('pubspec.yaml');
    final lockText = await _tryAsset('pubspec.lock');

    final entries = <LicenseEntry>[];
    try {
      await for (final entry in LicenseRegistry.licenses) {
        entries.add(entry);
      }
    } catch (e) {
      debugPrint('[LicenseCatalog] LicenseRegistry failed: $e');
    }

    return parse(
      pubspecText: pubspecText,
      lockText: lockText,
      entries: entries,
    );
  }

  /// Чистая сборка каталога — используется в тестах без rootBundle.
  static LicenseCatalog parse({
    required String pubspecText,
    required String lockText,
    required List<LicenseEntry> entries,
  }) {
    final direct = _directDependencies(pubspecText);
    final versions = _lockVersions(lockText);
    final native = {'Soulseek.NET', 'soulseek-wrapper', 'Vibra'};
    const nativeVersions = {'Soulseek.NET': '10.0.2'};

    final builders = <String, _PackageBuilder>{};
    void addLicense(String name, String text, {String? title}) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) return;
      final b = builders.putIfAbsent(name, () => _PackageBuilder(name));
      if (b.licenses.any((l) => l.text == trimmed)) return;
      b.licenses.add(
        LicenseText(
          text: trimmed,
          kind: LicenseKind.detect(trimmed),
          title: title,
        ),
      );
    }

    for (final entry in entries) {
      final text = _entryText(entry);
      final isSoulseekNotice = text.trimLeft().startsWith(
            'This is a modified version of Soulseek.NET',
          );
      for (final name in entry.packages) {
        if (name == 'Player') {
          addLicense('Player', text, title: 'GNU GPL v3.0');
        } else if (name == 'Third-party notices') {
          addLicense('Player', text, title: 'Third-party notices');
        } else if (isSoulseekNotice) {
          addLicense(name, text, title: 'Modified-version notice');
        } else {
          addLicense(name, text);
        }
      }
    }

    final projectBuilder = builders.remove('Player');
    final resolvedProject = projectBuilder ??
        (_PackageBuilder('Player')
          ..licenses.add(
            const LicenseText(
              text: 'License text is not registered on this build.',
              kind: LicenseKind.gpl3,
              title: 'GNU GPL v3.0',
            ),
          ));

    final appLibraries = <LicensePackage>[];
    final transitive = <LicensePackage>[];
    final platform = <LicensePackage>[];

    // Прямые зависимости из pubspec, даже если их нет в LicenseRegistry.
    for (final name in direct) {
      builders.putIfAbsent(name, () => _PackageBuilder(name));
    }

    for (final builder in builders.values) {
      final isNative = native.contains(builder.name);
      final isDirect = direct.contains(builder.name);
      final isPub = versions.containsKey(builder.name);
      if (isNative || isDirect) {
        appLibraries.add(
          builder.build(
            versions[builder.name] ?? nativeVersions[builder.name] ?? '',
            direct: true,
          ),
        );
      } else if (isPub) {
        transitive.add(
          builder.build(versions[builder.name] ?? '', direct: false),
        );
      } else {
        platform.add(builder.build('', direct: false));
      }
    }

    int byName(LicensePackage a, LicensePackage b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    appLibraries.sort(byName);
    transitive.sort(byName);
    platform.sort(byName);

    return LicenseCatalog(
      project: resolvedProject.build(
        '',
        direct: true,
        project: true,
      ),
      appLibraries: List.unmodifiable(appLibraries),
      transitive: List.unmodifiable(transitive),
      platform: List.unmodifiable(platform),
    );
  }

  static Future<String> _tryAsset(String asset) async {
    try {
      return await rootBundle.loadString(asset);
    } catch (e) {
      debugPrint('[LicenseCatalog] asset $asset unavailable: $e');
      return '';
    }
  }

  static Set<String> _directDependencies(String pubspecText) {
    if (pubspecText.trim().isEmpty) return const {};
    try {
      final doc = loadYaml(pubspecText);
      if (doc is! YamlMap) return const {};
      final deps = doc['dependencies'];
      if (deps is! YamlMap) return const {};
      return {
        for (final key in deps.keys)
          if (key.toString() != 'flutter') key.toString(),
      };
    } catch (e) {
      debugPrint('[LicenseCatalog] pubspec parse failed: $e');
      return const {};
    }
  }

  static Map<String, String> _lockVersions(String lockText) {
    if (lockText.trim().isEmpty) return const {};
    try {
      final doc = loadYaml(lockText);
      if (doc is! YamlMap) return const {};
      final packages = doc['packages'];
      if (packages is! YamlMap) return const {};
      final out = <String, String>{};
      for (final entry in packages.entries) {
        final name = entry.key.toString();
        final data = entry.value;
        if (data is YamlMap) {
          out[name] = data['version']?.toString() ?? '';
        }
      }
      return out;
    } catch (e) {
      debugPrint('[LicenseCatalog] pubspec.lock parse failed: $e');
      return const {};
    }
  }

  /// Склеивает параграфы LicenseEntry, сохраняя отступы и переносы.
  static String _entryText(LicenseEntry entry) {
    final paragraphs = <String>[];
    for (final p in entry.paragraphs) {
      final text = p.text.replaceAll('\r', '').trim();
      if (text.isEmpty) continue;
      final pad = p.indent < 0 ? '' : '  ' * p.indent.clamp(0, 8);
      paragraphs.add(
        text.split('\n').map((line) => '$pad${line.trimRight()}').join('\n'),
      );
    }
    return paragraphs.join('\n\n').trim();
  }
}

class _PackageBuilder {
  _PackageBuilder(this.name);

  final String name;
  final List<LicenseText> licenses = [];

  LicensePackage build(
    String version, {
    required bool direct,
    bool project = false,
  }) {
    final sorted = List<LicenseText>.from(licenses);
    if (project) {
      // GPL-3.0 всегда первым, даже если notices зарегистрированы раньше.
      sorted.sort((a, b) {
        final ra = a.kind == LicenseKind.gpl3 ? 0 : 1;
        final rb = b.kind == LicenseKind.gpl3 ? 0 : 1;
        return ra.compareTo(rb);
      });
    }
    return LicensePackage(
      name: name,
      version: version,
      licenses: List.unmodifiable(sorted),
      direct: direct,
      native: _nativeNames.contains(name),
      project: project,
    );
  }

  static const _nativeNames = {'Soulseek.NET', 'soulseek-wrapper', 'Vibra'};
}
