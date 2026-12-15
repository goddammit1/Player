import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/database/app_database.dart';
import 'package:player/core/mobile_player/player_layout.dart';
import 'package:player/core/mobile_player/player_layout_library.dart';
import 'package:player/core/mobile_player/player_zone_layout.dart';
import 'package:player/core/providers/mobile_player_layout_provider.dart';

import '../../setup/test_harness.dart';

MobilePlayerLayout _modified() {
  final base = MobilePlayerLayoutTemplates.current();
  return base.withElement(
    MobilePlayerElementId.artwork,
    base[MobilePlayerElementId.artwork].copyWith(
      variant: PlayerElementVariants.artworkCircle,
    ),
  );
}

String _libraryPayload({
  required String activeId,
  required List<MobilePlayerLayoutConfig> configs,
}) {
  return jsonEncode({
    'version': 1,
    'activeId': activeId,
    'configs': [for (final config in configs) config.toJson()],
  });
}

void main() {
  TestHarness.ensureInitialized();
  setUp(() async => await TestHarness.setUpDb());
  tearDown(() async => await TestHarness.tearDownDb());

  test('fresh install opens Initial and has no user layouts', () async {
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    expect(notifier.state.loaded, isTrue);
    expect(notifier.state.hasStoredLayout, isFalse);
    expect(notifier.state.layout, MobilePlayerLayoutTemplates.current());
    expect(notifier.state.configs, hasLength(1));
    expect(notifier.state.activeId, MobilePlayerLayoutConfig.initialId);
    expect(notifier.state.userConfigs, isEmpty);
  });

  test('a lyrics-only edit persists without changing the normal layout', () async {
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;
    final normal = MobilePlayerLayoutTemplates.current();
    final lyrics = MobilePlayerLayoutTemplates.lyrics();
    final artwork = lyrics[MobilePlayerElementId.artwork];
    final adjusted = lyrics.withElement(
      MobilePlayerElementId.artwork,
      artwork.copyWith(variant: PlayerElementVariants.artworkCircle),
    );

    await notifier.applyToConfig(
      MobilePlayerLayoutConfig.initialId,
      normal,
      lyricsLayout: adjusted,
    );
    final restarted = MobilePlayerLayoutNotifier();
    await restarted.ready;
    expect(restarted.state.activeConfig.isInitial, isFalse);
    expect(restarted.state.layout, normal);
    expect(restarted.state.activeConfig.lyricsLayout, adjusted);
    expect(restarted.state.initialConfig.lyricsLayout, isNull);
  });

  test('apply creates an active user layout and survives a restart', () async {
    final mosaic = MobilePlayerLayoutTemplates.mosaic().withElement(
      MobilePlayerElementId.artwork,
      MobilePlayerLayoutTemplates.mosaic()[MobilePlayerElementId.artwork]
          .copyWith(variant: PlayerElementVariants.artworkCircle),
    );
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;
    await notifier.apply(mosaic);

    expect(notifier.state.userConfigs, hasLength(1));
    expect(notifier.state.activeConfig.isInitial, isFalse);
    final raw = await AppDatabase.instance.getSetting(
      MobilePlayerLayoutLibrary.storageKey,
    );
    expect(raw, isNotNull);

    final restarted = MobilePlayerLayoutNotifier();
    await restarted.ready;
    expect(restarted.state.hasStoredLayout, isTrue);
    expect(restarted.state.userConfigs, hasLength(1));
    // «Мозаика» — фикстура: сохранённый профиль открывается как
    // пользовательская раскладка с прежними координатами.
    expect(restarted.state.layout.template, MobilePlayerLayoutTemplate.custom);
    for (final id in MobilePlayerElementId.values) {
      expect(restarted.state.layout[id], mosaic.sanitized()[id], reason: id.id);
    }
    expect(
      restarted.state.layout[MobilePlayerElementId.artwork].variant,
      PlayerElementVariants.artworkCircle,
    );
  });

  test(
    'applying over Initial keeps Initial untouched and adds a config',
    () async {
      final notifier = MobilePlayerLayoutNotifier();
      await notifier.ready;
      final modified = _modified();
      await notifier.apply(modified);

      expect(
        notifier.state.initialConfig.layout,
        MobilePlayerLayoutTemplates.current(),
      );
      expect(notifier.state.userConfigs, hasLength(1));
      expect(notifier.state.layout, modified.sanitized());
    },
  );

  test('v1 record migrates to one active user layout on read', () async {
    const raw = '''
    {
      "version": 1,
      "template": "mosaic",
      "elements": [
        {"id":"artwork","variant":"card","visible":true,"x":0,"y":0,"w":4,"h":20},
        {"id":"title","variant":"compact_left","visible":true,"x":4,"y":1,"w":4,"h":4}
      ]
    }
    ''';
    await AppDatabase.instance.setSetting(MobilePlayerLayout.storageKey, raw);
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    final title = notifier.state.layout[MobilePlayerElementId.title];
    expect(title.x, 0.5);
    expect(title.y, 8);
    expect(notifier.state.layout.version, MobilePlayerLayout.formatVersion);
    expect(notifier.state.userConfigs, hasLength(1));
    expect(notifier.state.activeConfig.isInitial, isFalse);
    expect(
      notifier.state.activeConfig.id,
      MobilePlayerLayoutLibrary.legacyConfigId(raw),
    );
    // Старая запись не перезаписывается, но новый набор уже сохранён.
    expect(
      await AppDatabase.instance.getSetting(MobilePlayerLayout.storageKey),
      raw,
    );
    expect(
      await AppDatabase.instance.getSetting(
        MobilePlayerLayoutLibrary.storageKey,
      ),
      isNotNull,
    );

    final restarted = MobilePlayerLayoutNotifier();
    await restarted.ready;
    expect(restarted.state.userConfigs, hasLength(1));
  });

  test('legacy v2 layout with zones gets the lyrics template on migration', () async {
    // Раскладка с зонами уже редактировалась в новом редакторе: без шаблона
    // текста lyrics-сцена после миграции открывалась бы штатной.
    final layout = MobilePlayerLayoutTemplates.current().copyWith(
      zones: PlayerZoneState.defaults(lyrics: false),
    );
    final raw = jsonEncode(layout.toJson());
    await AppDatabase.instance.setSetting(MobilePlayerLayout.storageKey, raw);

    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    expect(notifier.state.userConfigs, hasLength(1));
    expect(notifier.state.activeConfig.lyricsLayout, isNotNull);
    expect(
      notifier.state.activeConfig.lyricsLayout,
      MobilePlayerLayoutTemplates.lyrics(),
    );
    expect(
      await AppDatabase.instance.getSetting(
        MobilePlayerLayoutLibrary.storageKey,
      ),
      contains('"lyricsLayout"'),
    );
  });

  test(
    're-importing the same legacy payload does not duplicate a config',
    () async {
      const raw =
          '{"version":1,"template":"vertical","elements":[{"id":"artwork","variant":"card","visible":true,"x":0,"y":0,"w":8,"h":40}]}';
      await AppDatabase.instance.setSetting(MobilePlayerLayout.storageKey, raw);
      final first = MobilePlayerLayoutNotifier();
      await first.ready;
      expect(first.state.userConfigs, hasLength(1));

      // Импорт старого бэкапа вернул только одиночный ключ; набор уже есть.
      final second = MobilePlayerLayoutNotifier();
      await second.ready;
      expect(second.state.userConfigs, hasLength(1));
      expect(
        second.state.activeConfig.id,
        MobilePlayerLayoutLibrary.legacyConfigId(raw),
      );
    },
  );

  test('legacy user layout with zones gets an in-memory lyrics scene', () async {
    // Старые конфиги писали только обычную сцену; редактор при открытии
    // подставлял шаблон текста, а в хранилище его не было. Теперь шаблон
    // добавляется при чтении, но запись произойдёт только по done.
    final legacy = MobilePlayerLayoutConfig(
      id: 'legacy-zones',
      name: 'Old',
      layout: MobilePlayerLayoutTemplates.current().copyWith(
        zones: PlayerZoneState.defaults(lyrics: false),
      ),
    );
    final raw = _libraryPayload(
      activeId: 'legacy-zones',
      configs: [legacy],
    );
    await AppDatabase.instance.setSetting(
      MobilePlayerLayoutLibrary.storageKey,
      raw,
    );

    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    final config = notifier.state.byId('legacy-zones')!;
    expect(config.lyricsLayout, isNotNull);
    expect(config.lyricsLayout, MobilePlayerLayoutTemplates.lyrics());
    // В хранилище поле ещё не появилось: backfill живёт в памяти.
    final stored = await AppDatabase.instance.getSetting(
      MobilePlayerLayoutLibrary.storageKey,
    );
    expect(stored, isNot(contains('"lyricsLayout"')));
  });

  test('damaged legacy value falls back to Initial with a notice', () async {
    await AppDatabase.instance.setSetting(
      MobilePlayerLayout.storageKey,
      '{ definitely-not-json',
    );
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    expect(notifier.state.layout, MobilePlayerLayoutTemplates.current());
    expect(notifier.state.hasStoredLayout, isTrue);
    expect(notifier.state.notice, MobilePlayerLayoutNotice.damagedConfig);
  });

  test('unknown variant is repaired on read', () async {
    final base = MobilePlayerLayoutTemplates.mosaic();
    final json = base.toJson();
    final elements = (json['elements'] as List).cast<Map<String, Object?>>();
    elements.firstWhere((element) => element['id'] == 'next')['variant'] =
        'from-the-future';
    await AppDatabase.instance.setSetting(
      MobilePlayerLayout.storageKey,
      jsonEncode(json),
    );

    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;
    expect(
      notifier.state.layout[MobilePlayerElementId.next].variant,
      specFor(MobilePlayerElementId.next).defaultVariant,
    );
  });

  test('newer legacy format keeps the original payload untouched', () async {
    const raw = '{"version":99,"template":"mosaic","elements":[]}';
    await AppDatabase.instance.setSetting(MobilePlayerLayout.storageKey, raw);
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    expect(notifier.state.layout, MobilePlayerLayoutTemplates.current());
    expect(notifier.state.unsupportedRaw, raw);
    expect(notifier.state.notice, MobilePlayerLayoutNotice.unsupportedVersion);
    expect(
      await AppDatabase.instance.getSetting(MobilePlayerLayout.storageKey),
      raw,
      reason: 'данные новой версии не перезаписываются до явного «Применить»',
    );
    expect(
      await AppDatabase.instance.getSetting(
        MobilePlayerLayoutLibrary.storageKey,
      ),
      isNull,
    );
  });

  test('newer library format is kept until an explicit apply', () async {
    const raw = '{"version":99,"activeId":"initial","configs":[]}';
    await AppDatabase.instance.setSetting(
      MobilePlayerLayoutLibrary.storageKey,
      raw,
    );
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    expect(notifier.state.layout, MobilePlayerLayoutTemplates.current());
    expect(notifier.state.unsupportedRaw, raw);
    expect(
      await AppDatabase.instance.getSetting(
        MobilePlayerLayoutLibrary.storageKey,
      ),
      raw,
    );

    await notifier.apply(MobilePlayerLayoutTemplates.current());
    expect(notifier.state.unsupportedRaw, isNull);
    expect(
      await AppDatabase.instance.getSetting(
        MobilePlayerLayoutLibrary.storageKey,
      ),
      isNot(raw),
    );
  });

  test(
    'damaged active config opens Initial and keeps the healthy one',
    () async {
      final healthy = MobilePlayerLayoutConfig(
        id: 'healthy',
        name: 'Working',
        layout: _modified(),
      );
      final raw = jsonEncode({
        'version': 1,
        'activeId': 'broken',
        'configs': [
          healthy.toJson(),
          {'id': 'broken', 'name': 'Broken', 'layout': 'not-a-layout'},
        ],
      });
      await AppDatabase.instance.setSetting(
        MobilePlayerLayoutLibrary.storageKey,
        raw,
      );
      final notifier = MobilePlayerLayoutNotifier();
      await notifier.ready;

      expect(notifier.state.activeId, MobilePlayerLayoutConfig.initialId);
      expect(notifier.state.layout, MobilePlayerLayoutTemplates.current());
      expect(notifier.state.notice, MobilePlayerLayoutNotice.damagedConfig);
      expect(notifier.state.noticeName, 'Broken');
      expect(notifier.state.byId('healthy')?.name, 'Working');
      final healthyId = notifier.state.byId('healthy')!.id;
      await notifier.activateConfig(healthyId);
      expect(notifier.state.activeId, healthyId);
      expect(notifier.state.layout, _modified().sanitized());
    },
  );

  test('missing active id falls back to Initial with a notice', () async {
    final config = MobilePlayerLayoutConfig(
      id: 'saved',
      name: '',
      layout: _modified(),
    );
    await AppDatabase.instance.setSetting(
      MobilePlayerLayoutLibrary.storageKey,
      _libraryPayload(activeId: 'missing', configs: [config]),
    );
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    expect(notifier.state.activeId, MobilePlayerLayoutConfig.initialId);
    expect(notifier.state.notice, MobilePlayerLayoutNotice.missingActiveConfig);
    expect(notifier.state.byId('saved'), isNotNull);
  });

  test('save as new, rename and delete keep active id consistent', () async {
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;
    final first = _modified();
    final second = MobilePlayerLayoutTemplates.vertical();

    final firstId = await notifier.saveAsNew('First', first);
    expect(notifier.state.configs, hasLength(2));
    expect(notifier.state.activeId, MobilePlayerLayoutConfig.initialId);

    final secondId = await notifier.saveAsNew('Second', second, activate: true);
    expect(notifier.state.activeId, secondId);
    expect(notifier.state.userConfigs, hasLength(2));

    await notifier.renameConfig(firstId, 'Renamed');
    expect(notifier.state.byId(firstId)?.name, 'Renamed');

    await notifier.deleteConfig(secondId);
    expect(notifier.state.byId(secondId), isNull);
    expect(
      notifier.state.activeId,
      MobilePlayerLayoutConfig.initialId,
      reason: 'удаление активного конфига выбирает Исходную в той же записи',
    );
    expect(notifier.state.layout, MobilePlayerLayoutTemplates.current());

    final restarted = MobilePlayerLayoutNotifier();
    await restarted.ready;
    expect(restarted.state.byId(secondId), isNull);
    expect(restarted.state.activeId, MobilePlayerLayoutConfig.initialId);
    expect(restarted.state.byId(firstId)?.name, 'Renamed');
  });

  test('Initial cannot be renamed or deleted', () async {
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;
    await expectLater(
      notifier.renameConfig(MobilePlayerLayoutConfig.initialId, 'Nope'),
      throwsArgumentError,
    );
    await notifier.deleteConfig(MobilePlayerLayoutConfig.initialId);
    expect(notifier.state.configs, hasLength(1));
    expect(notifier.state.activeId, MobilePlayerLayoutConfig.initialId);
  });

  test('failed write keeps the previous active layout', () async {
    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;
    final before = notifier.state.layout;
    await AppDatabase.instance.close();
    AppDatabase.testDbPath = Directory.systemTemp.path;

    await expectLater(notifier.apply(_modified()), throwsA(anything));
    expect(notifier.state.layout, before);
    expect(notifier.state.userConfigs, isEmpty);
  });

  test('database read failure falls back to the standard view', () async {
    await AppDatabase.instance.close();
    // Каталог вместо файла БД: openDatabase завершается ошибкой.
    AppDatabase.testDbPath = Directory.systemTemp.path;

    final notifier = MobilePlayerLayoutNotifier();
    await notifier.ready;

    expect(notifier.state.loaded, isTrue);
    expect(notifier.state.layout, MobilePlayerLayoutTemplates.current());
    expect(notifier.state.notice, MobilePlayerLayoutNotice.readFailed);
  });
}
