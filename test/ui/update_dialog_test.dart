// Widget-тесты диалога обновлений (update_dialog.dart):
//   1. Бета-релиз: показывается бейдж «BETA», баннер-предупреждение и
//      кнопка «Скачать и установить (бета)».
//   2. Stable-релиз: бета-маркировка отсутствует, кнопка обычная —
//      поведение для stable не изменилось.
//
// GitHub API подменяется через checkOverride (без сети). Палитра —
// AppColors.fixed, как в остальных UI-тестах проекта.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/providers/global_theme_provider.dart';
import 'package:player/core/update_service.dart';
import 'package:player/l10n/app_localizations.dart';
import 'package:player/ui/widgets/update_dialog.dart';

UpdateCheckResult _result(AppRelease release) => UpdateCheckResult(
  currentVersion: '2.5.2',
  release: release,
  updateAvailable: true,
);

AppRelease _release(String version) => AppRelease(
  version: version,
  name: 'Player $version',
  notes: '- Soulseek integration\n- Cache improvements',
  assetUrl: 'https://example.com/app-release.apk',
  pageUrl: 'https://example.com/release',
);

Future<void> _pumpFlow(
  WidgetTester tester,
  Future<UpdateCheckResult> Function() check, {
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showUpdateFlow(
                context,
                AppColors.fixed,
                checkOverride: check,
              ),
              child: const Text('check'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('check'));
  // Прогоняем: открытие спиннера → await check → переход к диалогу.
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  for (final size in const [Size(320, 690), Size(690, 320)]) {
    testWidgets(
      'beta dialog actions at ${size.width}×${size.height}, 2.0× RU',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _pumpFlow(
          tester,
          () async => _result(_release('3.0.0-beta')),
          locale: const Locale('ru'),
          textScale: 2,
        );

        final dialog = find.byType(AlertDialog);
        final l10n = AppLocalizations.of(tester.element(dialog))!;
        final later = find.text(l10n.updateLater);
        expect(later.hitTestable(), findsOneWidget);
        await tester.tap(later);
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
      },
    );
  }

  testWidgets('бета-релиз: бейдж, баннер и кнопка с пометкой (бета)', (
    tester,
  ) async {
    await _pumpFlow(tester, () async => _result(_release('3.0.0-beta')));

    expect(find.text('Update 3.0.0-beta'), findsOneWidget);
    // Бейдж «BETA» рядом с версией.
    expect(find.text('BETA'), findsOneWidget);
    // Баннер-предупреждение о бета-статусе.
    expect(
      find.text('This is a beta release: bugs and instability are possible'),
      findsOneWidget,
    );
    // Контекстная кнопка переименована для беты.
    expect(find.text('Download and install (beta)'), findsOneWidget);
    expect(find.text('Download and install'), findsNothing);
    // Строка установленной версии сохраняется.
    expect(find.text('Installed: 2.5.2'), findsOneWidget);
  });

  testWidgets('stable-релиз: без бета-маркировки, обычная кнопка', (
    tester,
  ) async {
    await _pumpFlow(tester, () async => _result(_release('2.6.0')));

    expect(find.text('Update 2.6.0'), findsOneWidget);
    expect(find.text('BETA'), findsNothing);
    expect(
      find.text('This is a beta release: bugs and instability are possible'),
      findsNothing,
    );
    expect(find.text('Download and install'), findsOneWidget);
    expect(find.text('Download and install (beta)'), findsNothing);
  });

  testWidgets(
    'нет обновления: диалог «You are up to date» без бета-элементов',
    (tester) async {
      await _pumpFlow(
        tester,
        () async => UpdateCheckResult(
          currentVersion: '2.5.2',
          release: _release('2.5.2'),
          updateAvailable: false,
        ),
      );

      expect(find.text('You are up to date'), findsOneWidget);
      expect(find.text('BETA'), findsNothing);
    },
  );
}
