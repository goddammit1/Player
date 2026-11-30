// lib/core/session_log_buffer.dart
//
// Кольцевой буфер логов сессии (DIAG-01).
//
// Пользователь с MIUI/OneUI не имеет adb logcat, поэтому последние строки
// debugPrint хранятся в памяти и попадают в отчёт «Diagnostic logs» из
// AboutPage. Буфер ограничен 1 000 строк и никогда не пишет на диск.
//
// Перед сохранением каждая строка маскируется: пароли, токены, заголовки
// Authorization/Cookie и имена пользователей в путях Windows/macOS/Linux.

import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../sources/source_registry.dart';
import '../sources/soulseek_platform_channel.dart';
import 'youtube_cache.dart';

class SessionLogBuffer {
  SessionLogBuffer._();

  /// Сколько последних строк хранится в памяти.
  static const int maxLines = 1000;

  /// Страховка от одной гигантской строки (например, JSON-дампа).
  static const int maxLineLength = 4000;

  static final Queue<String> _lines = Queue<String>();
  static bool _installed = false;
  static DebugPrintCallback? _originalDebugPrint;

  /// Перехватывает глобальный [debugPrint]: сообщение по-прежнему уходит
  /// в консоль и дополнительно попадает в буфер. Идемпотентна.
  static void install() {
    if (_installed) return;
    _installed = true;
    _originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      try {
        _originalDebugPrint?.call(message, wrapWidth: wrapWidth);
      } catch (_) {
        // Консоль может быть уже закрыта — буфер важнее.
      }
      if (message != null && message.isNotEmpty) add(message);
    };
  }

  /// Добавляет сообщение (возможно многострочное) с таймстампом.
  static void add(String message, {DateTime? at}) {
    final stamp = (at ?? DateTime.now()).toIso8601String();
    // Маскируем до разбиения на строки: значение в кавычках может содержать
    // перенос, и по отдельной строке его уже не связать с ключом.
    final sanitized = sanitize(message);
    for (final raw in sanitized.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      final entry = '$stamp $line';
      _lines.addLast(
        entry.length > maxLineLength
            ? '${entry.substring(0, maxLineLength)}…'
            : entry,
      );
      while (_lines.length > maxLines) {
        _lines.removeFirst();
      }
    }
  }

  static List<String> snapshot() => List<String>.unmodifiable(_lines);

  static int get length => _lines.length;

  static void clear() => _lines.clear();

  // ── Маскирование ──

  static final RegExp _windowsUserPath =
      RegExp(r'([A-Za-z]:\\Users\\)([^\\/:*?"<>|]+)');
  static final RegExp _unixUserPath = RegExp(r'(/(?:home|Users)/)([^/\s]+)');
  static final RegExp _bearer = RegExp(
    r'(bearer\s+)[A-Za-z0-9._~+/\-=]+',
    caseSensitive: false,
  );

  /// Заголовки, значение которых скрывается целиком до конца строки.
  /// Cookie состоит из нескольких пар (`a=1; b=2`), Authorization — из
  /// схемы и учётных данных (`Basic <base64>`); маскирование одного
  /// «слова» после `:` оставляет хвост секрета.
  static final RegExp _sensitiveHeader = RegExp(
    r'\b(cookie|set-cookie|authorization|proxy-authorization)'
    r'(\s*\W?\s*[:=]\s*)[^\r\n]*',
    caseSensitive: false,
  );

  static final RegExp _keyValue = RegExp(
    r'\b(password|passwd|pass|token|access_token|refresh_token|'
    r'client_secret|client_id|api_key|apikey|authorization|cookie|secret)'
    r'(\s*\W?\s*[:=]\s*)'
    r'("(?:\\.|[^"\\])*"|'
    r"'(?:\\.|[^'\\])*'"
    r'|[;,&]\S*'
    r'|[^\s,;&]+)',
    caseSensitive: false,
  );
  static final RegExp _githubToken =
      RegExp(r'\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})');
  static final RegExp _longHexToken =
      RegExp(r'\b[a-f0-9]{40,}\b', caseSensitive: false);
  /// Частичный токен в логах вида `abcd...wxyz` (ArtworkProvider).
  static final RegExp _partialToken =
      RegExp(r'[A-Za-z0-9_\-]{4}\.\.\.[A-Za-z0-9_\-]{4}');

  /// Убирает из строки секреты и имена пользователя в путях.
  static String sanitize(String line) {
    var out = line;
    out = out.replaceAllMapped(
      _windowsUserPath,
      (m) => '${m[1]}<user>',
    );
    out = out.replaceAllMapped(
      _unixUserPath,
      (m) => '${m[1]}<user>',
    );
    out = out.replaceAllMapped(_bearer, (m) => '${m[1]}<redacted>');
    // Сначала значения с ключом: внутри кавычек может встретиться слово
    // вида `cookie=`, и правило заголовков съело бы закрывающую кавычку.
    out = out.replaceAllMapped(_keyValue, (m) => '${m[1]}${m[2]}<redacted>');
    out = out.replaceAllMapped(
      _sensitiveHeader,
      (m) => '${m[1]}${m[2]}<redacted>',
    );
    out = out.replaceAll(_githubToken, '<redacted>');
    out = out.replaceAll(_longHexToken, '<redacted>');
    out = out.replaceAll(_partialToken, '<redacted>');
    return out.trimRight();
  }

  // ── Отчёт ──

  /// Шапка (версия, платформа, источники, Soulseek, лимиты кэша) + лог.
  static Future<String> buildReport() async {
    final out = StringBuffer()
      ..writeln('Player diagnostic logs')
      ..writeln('Generated: ${DateTime.now().toUtc().toIso8601String()}');

    try {
      final info = await PackageInfo.fromPlatform();
      out.writeln(
        'App: ${info.appName} ${info.version}+${info.buildNumber} '
        '(${info.packageName})',
      );
    } catch (_) {
      out.writeln('App: version unknown');
    }

    out.writeln(
      'Platform: ${Platform.operatingSystem} '
      '${Platform.operatingSystemVersion}',
    );
    out.writeln(
      'Cache limits: audio ${YoutubeCache.maxAudioCacheMB} MB, '
      'artwork ${YoutubeCache.maxArtworkCacheMB} MB',
    );

    out.writeln();
    out.writeln('== Sources ==');
    final sources = SourceRegistry.instance.all;
    if (sources.isEmpty) {
      out.writeln('registry is empty (not initialized yet)');
    } else {
      for (final source in sources) {
        final disabled = SourceRegistry.instance.isDisabled(source.id);
        out.writeln(
          '- ${source.id} "${source.displayName}": '
          '${disabled ? 'disabled for search' : 'searchable'}',
        );
      }
    }

    out.writeln();
    out.writeln('== Soulseek ==');
    final channel = SoulseekPlatformChannel.instance;
    out.writeln('available: ${channel.isAvailable}');
    if (channel.isAvailable) {
      try {
        final state = await channel.getConnectionState();
        out.writeln('connection: ${state?.name ?? 'unknown'}');
      } catch (e) {
        out.writeln('connection: query failed (${e.runtimeType})');
      }
    }

    final lines = snapshot();
    out.writeln();
    out.writeln('== Session log (${lines.length}/$maxLines) ==');
    if (lines.isEmpty) {
      out.writeln('(no debugPrint output yet)');
    } else {
      out.writeAll(lines, '\n');
      out.writeln();
    }
    return out.toString().trimRight();
  }
}
