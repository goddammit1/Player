import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/l10n/app_localizations_en.dart';
import 'package:player/l10n/app_localizations_ru.dart';
import 'package:player/l10n/l10n.dart';
import 'package:player/ui/l10n/known_error_l10n.dart';

Map<String, dynamic> _readArb(String locale) {
  final file = File('lib/l10n/app_$locale.arb');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  test('English and Russian ARB files expose the same messages', () {
    final en = _readArb('en');
    final ru = _readArb('ru');

    Iterable<String> messages(Map<String, dynamic> arb) =>
        arb.keys.where((key) => !key.startsWith('@'));

    final enKeys = messages(en).toSet();
    final ruKeys = messages(ru).toSet();

    expect(ruKeys.difference(enKeys), isEmpty, reason: 'extra Russian keys');
    expect(enKeys.difference(ruKeys), isEmpty, reason: 'missing Russian keys');

    for (final key in enKeys) {
      final enMeta = en['@$key'];
      final ruMeta = ru['@$key'];
      if (enMeta is! Map || ruMeta is! Map) continue;
      final enPlaceholders = (enMeta['placeholders'] as Map?)?.keys.toSet();
      final ruPlaceholders = (ruMeta['placeholders'] as Map?)?.keys.toSet();
      expect(
        ruPlaceholders,
        enPlaceholders,
        reason: 'placeholder mismatch in "$key"',
      );
    }
  });

  test('Russian plural forms cover 0/1/2/5/11/21', () {
    final ru = AppLocalizationsRu();
    expect(ru.trackCount(0), '0 треков');
    expect(ru.trackCount(1), '1 трек');
    expect(ru.trackCount(2), '2 трека');
    expect(ru.trackCount(5), '5 треков');
    expect(ru.trackCount(11), '11 треков');
    expect(ru.trackCount(21), '21 трек');
    expect(ru.fileCount(1), '1 файл');
    expect(ru.peerCount(1), '1 пользователь Soulseek');
    expect(ru.peerCount(2), '2 пользователя Soulseek');
    expect(ru.peerCount(5), '5 пользователей Soulseek');
    expect(ru.peerCount(21), '21 пользователь Soulseek');
    expect(ru.cleanedUpFiles(1), 'Очищен 1 файл');
    expect(ru.removedFiles(2), 'Удалено 2 файла');
  });

  test('English plural forms do not say "1 files"', () {
    final en = AppLocalizationsEn();
    expect(en.fileCount(1), '1 file');
    expect(en.cleanedUpFiles(1), 'Cleaned up 1 file');
    expect(en.removedFiles(2), 'Removed 2 files');
    expect(en.trackCount(1), '1 track');
  });

  test('known lower-layer errors are localized', () {
    final en = AppLocalizationsEn();
    final ru = AppLocalizationsRu();
    expect(
      localizeKnownError(en, 'Not a valid JSON file'),
      'Not a valid JSON file',
    );
    expect(
      localizeKnownError(ru, 'Not a valid JSON file'),
      'Некорректный JSON-файл',
    );
    expect(
      localizeKnownError(ru, const FormatException('Not a valid JSON file')),
      'Некорректный JSON-файл',
    );
    expect(
      localizeKnownError(
        ru,
        'Playlist not found — the link may be broken or expired',
      ),
      'Плейлист не найден — возможно, ссылка повреждена или истекла',
    );
    expect(
      localizeKnownError(ru, 'Too many shares — try again in a minute'),
      'Слишком много публикаций — попробуйте через минуту',
    );
    expect(
      localizeKnownError(
        ru,
        'Share server is temporarily unavailable — try again later',
      ),
      'Сервер публикации временно недоступен — попробуйте позже',
    );
    expect(
      localizeKnownError(ru, 'GitHub returned HTTP 503.'),
      'Сервер обновлений вернул HTTP 503',
    );
    expect(
      localizeKnownError(ru, 'YouTube: no response in 15 s'),
      'YouTube: нет ответа за 15 с',
    );
    expect(
      localizeKnownError(
        ru,
        'Disconnected: this account signed in from another device',
      ),
      'Подключение прервано: этот аккаунт вошёл с другого устройства',
    );
    expect(
      localizeKnownError(ru, 'Could not save proxy settings: disk full'),
      'Не удалось сохранить настройки прокси на этом устройстве',
    );
    expect(
      localizeKnownError(ru, "Couldn't remove the track (is it playing?)"),
      'Не удалось удалить',
    );
    expect(
      localizeKnownError(
        ru,
        'SoulseekException(NOT_CONNECTED): Service not bound '
        '(retryable: false)',
      ),
      'Не в сети',
    );
    expect(
      localizeKnownError(
        ru,
        StateError('The update package does not contain player.exe.'),
      ),
      'В пакете обновления нет player.exe',
    );
    expect(
      localizeKnownError(
        ru,
        StateError('Could not unpack the update: access denied'),
      ),
      'Не удалось распаковать пакет обновления',
    );
    // Неизвестная ошибка не считается переведённой: диалог обновления
    // заменит её своим локализованным fallback.
    expect(
      localizeKnownError(ru, StateError('unexpected failure')),
      'Bad state: unexpected failure',
    );
    expect(
      localizeKnownErrorOrNull(ru, StateError('unexpected failure')),
      isNull,
    );
    expect(
      localizeKnownErrorOrNull(
        en,
        'Disconnected: this account signed in from another device',
      ),
      'Disconnected: this account signed in from another device',
    );
  });

  testWidgets('Russian locale resolves through the app delegate', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) => Text(context.l10n.settingsTitle)),
      ),
    );

    expect(find.text('Настройки'), findsOneWidget);
  });

  testWidgets('English fallback works without localization delegates', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(builder: (context) => Text(context.l10n.settingsTitle)),
      ),
    );

    expect(find.text('Settings'), findsOneWidget);
  });
}
