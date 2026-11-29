// Проверка лицензий зависимостей на совместимость с GPL-3.0.
//
// Запуск: dart run tools/check_licenses.dart
//
// Скрипт читает .dart_tool/package_config.json, pubspec.yaml и pubspec.lock,
// находит LICENSE/COPYING-файлы пакетов в pub-кэше, определяет тип
// лицензии (lib/core/license_kind.dart) и печатает отчёт.
//
// Код возврата 1 — есть несовместимые/требующие ручной проверки лицензии.
// Нативные компоненты (Vibra, Soulseek.NET, libmpv) проверяются отдельно:
// их исходники лежат в репозитории или поставляются как GPL-совместимые.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:player/core/license_kind.dart';
import 'package:yaml/yaml.dart';

class _LicenseFile {
  _LicenseFile(this.path, this.kind, this.textLength);
  final String path;
  final LicenseKind kind;
  final int textLength;
}

class _PackageReport {
  _PackageReport(this.name, this.version, this.direct, this.licenses);
  final String name;
  final String version;
  final bool direct;
  final List<_LicenseFile> licenses;

  Set<LicenseKind> get kinds => licenses.map((l) => l.kind).toSet();

  String get status {
    if (licenses.isEmpty) return 'NO LICENSE';
    if (kinds.contains(LicenseKind.agpl)) return 'INCOMPATIBLE (AGPL)';
    if (kinds.contains(LicenseKind.gpl2)) return 'REVIEW (GPL-2.0)';
    if (kinds.contains(LicenseKind.other)) return 'REVIEW (unknown)';
    return 'OK';
  }

  bool get isProblem => status != 'OK';
}

void main(List<String> args) {
  final strict = args.contains('--strict');
  final root = Directory.current;

  final packageConfigFile = File(p.join('.dart_tool', 'package_config.json'));
  final pubspecFile = File('pubspec.yaml');
  final lockFile = File('pubspec.lock');

  if (!packageConfigFile.existsSync()) {
    stderr.writeln('Run `flutter pub get` first: ${packageConfigFile.path} not found.');
    exit(2);
  }

  final direct = _directDependencies(pubspecFile);
  final versions = _lockVersions(lockFile);
  final dirs = _packageDirs(packageConfigFile);

  final reports = <_PackageReport>[];
  for (final entry in dirs.entries) {
    final name = entry.key;
    final dir = entry.value;
    final licenses = _readLicenses(dir);
    if (licenses.isEmpty && !direct.contains(name)) continue;
    reports.add(
      _PackageReport(name, versions[name] ?? '', direct.contains(name), licenses),
    );
  }
  reports.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  stdout.writeln('GPL-3.0 compatibility report');
  stdout.writeln('Repository: ${root.path}');
  stdout.writeln('Packages: ${reports.length} '
      '(${reports.where((r) => r.direct).length} direct)');
  stdout.writeln('');

  var problems = 0;
  var reviews = 0;
  for (final report in reports) {
    final labels = report.licenses.isEmpty
        ? '—'
        : report.kinds.map((k) => k.label).join(', ');
    final marker = report.status == 'OK'
        ? 'OK  '
        : report.status.startsWith('INCOMPATIBLE')
            ? 'FAIL'
            : 'WARN';
    final suffix = report.direct ? ' [direct]' : '';
    stdout.writeln(
      '[$marker] ${report.name.padRight(36)} '
      '${(report.version.isEmpty ? '—' : report.version).padRight(10)} '
      '$labels$suffix',
    );
    if (report.status.startsWith('INCOMPATIBLE')) problems++;
    if (report.status.startsWith('REVIEW')) reviews++;
  }

  stdout.writeln('');
  stdout.writeln('Native components:');
  _checkNative(root, stdout);

  stdout.writeln('');
  stdout.writeln('Summary: $problems incompatible, $reviews need review, '
      '${reports.length - problems - reviews} OK.');

  if (problems > 0 || (strict && reviews > 0)) {
    exit(1);
  }
}

Set<String> _directDependencies(File file) {
  if (!file.existsSync()) return {};
  final doc = loadYaml(file.readAsStringSync());
  if (doc is! YamlMap) return {};
  final deps = doc['dependencies'];
  if (deps is! YamlMap) return {};
  return {
    for (final key in deps.keys)
      if (key.toString() != 'flutter') key.toString(),
  };
}

Map<String, String> _lockVersions(File file) {
  if (!file.existsSync()) return {};
  final doc = loadYaml(file.readAsStringSync());
  if (doc is! YamlMap) return {};
  final packages = doc['packages'];
  if (packages is! YamlMap) return {};
  final out = <String, String>{};
  for (final entry in packages.entries) {
    final data = entry.value;
    if (data is YamlMap) {
      out[entry.key.toString()] = data['version']?.toString() ?? '';
    }
  }
  return out;
}

Map<String, String> _packageDirs(File configFile) {
  final raw = jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  final packages = raw['packages'];
  if (packages is! List) return {};
  // Абсолютный базовый URI: у path-зависимостей rootUri относительный
  // (`../third_party/...`), и при resolve от относительного базы получается
  // путь без схемы `file`, который раньше молча отбрасывался.
  final base = configFile.absolute.parent.uri;
  final out = <String, String>{};
  for (final entry in packages) {
    if (entry is! Map) continue;
    final name = entry['name']?.toString();
    final rootUri = entry['rootUri']?.toString();
    if (name == null || rootUri == null) continue;
    final uri = base.resolve(rootUri);
    if (uri.scheme != 'file') continue;
    out[name] = uri.toFilePath();
  }
  return out;
}

List<_LicenseFile> _readLicenses(String dirPath) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return const [];
  final out = <_LicenseFile>[];
  final seen = <LicenseKind>{};
  try {
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) {
          final name = p.basename(f.path).toUpperCase();
          return name.startsWith('LICENSE') || name.startsWith('COPYING');
        })
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final text = file.readAsStringSync();
      final kind = LicenseKind.detect(text);
      // Для dual-license (MIT/Apache) в одном каталоге показываем оба типа,
      // но не дублируем один и тот же текст.
      if (seen.contains(kind)) continue;
      seen.add(kind);
      out.add(_LicenseFile(file.path, kind, text.length));
    }
  } catch (_) {}
  return out;
}

void _checkNative(Directory root, StringSink out) {
  void report(String name, String path, {String? forced}) {
    final file = File(p.join(root.path, path));
    if (!file.existsSync()) {
      out.writeln(' [WARN] $name — license file not found ($path)');
      return;
    }
    final text = file.readAsStringSync();
    final kind = LicenseKind.detect(text);
    final label = forced ?? kind.label;
    final ok = kind.isGplv3Compatible;
    out.writeln(' [${ok ? 'OK  ' : 'FAIL'}] $name — $label ($path)');
  }

  report('Vibra', 'android/app/src/main/cpp/vibra/LICENSE');
  report('Soulseek.NET', 'soulseek-wrapper/LICENSE');
  report('project LICENSE', 'LICENSE');

  final mediaKit = File(
    p.join(root.path, 'windows', 'flutter', 'ephemeral', '.plugin_symlinks', ''),
  );
  if (mediaKit.existsSync()) {
    out.writeln(
      ' [NOTE] media_kit_libs_windows_video bundles libmpv/FFmpeg DLLs; '
      'mpv is GPL-2.0-or-later (compatible with GPL-3.0), FFmpeg build '
      'options must stay LGPL/GPL-compatible. Not detected from pub cache.',
    );
  }
}
