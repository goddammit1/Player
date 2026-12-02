import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/l10n/app_localizations.dart';
import 'package:player/ui/desktop/now_playing_panel.dart' show desktopTrackMeta;
import 'package:player/ui/widgets/byte_format.dart';

Widget _host({Locale? locale}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => Text(
        '${context.formatBytes(4404019)}|'
        '${context.formatSpeed(1258291)}|'
        '${context.localizedDecimal('44.1')}',
        key: const Key('formatted'),
      ),
    ),
  );
}

String _formatted(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('formatted'))).data!;

void main() {
  test('decimal separator follows the supported locale', () {
    expect(decimalSeparatorFor(const Locale('ru')), ',');
    expect(decimalSeparatorFor(const Locale('en')), '.');
    expect(decimalSeparatorFor(const Locale('de')), '.');
  });

  testWidgets(
    'System uses the resolved locale, not the first platform locale',
    (tester) async {
      tester.platformDispatcher.localesTestValue = const [
        Locale('de', 'DE'),
        Locale('ru', 'RU'),
      ];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);

      await tester.pumpWidget(_host());
      await tester.pumpAndSettle();

      // MaterialApp разрешает ru, хотя первый язык платформы — de.
      expect(
        Localizations.localeOf(
          tester.element(find.byKey(const Key('formatted'))),
        ).languageCode,
        'ru',
      );
      expect(_formatted(tester), '4,2 MB|1,2 MB/с|44,1');
    },
  );

  testWidgets('System updates number format without a restart', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ru', 'RU')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    expect(_formatted(tester), '4,2 MB|1,2 MB/с|44,1');

    // Смена языка платформы при System: MaterialApp переразрешает локаль,
    // формат обновляется вместе с ней.
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    await tester.pumpAndSettle();
    expect(_formatted(tester), '4.2 MB|1.2 MB/s|44.1');
  });

  testWidgets('explicit locale wins over the platform list', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ru', 'RU')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(_host(locale: const Locale('en')));
    await tester.pumpAndSettle();

    expect(_formatted(tester), '4.2 MB|1.2 MB/s|44.1');
  });

  testWidgets('desktop track meta uses the resolved decimal separator', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Text(
            desktopTrackMeta(context, 'soulseek', 'FLAC 16/44.1'),
            key: const Key('desktop-meta'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SOULSEEK • FLAC 16/44,1'), findsOneWidget);
  });
}
