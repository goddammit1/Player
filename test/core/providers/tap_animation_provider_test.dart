// Тесты TapAnimationEnabledNotifier — переключателя анимации нажатий.
//
// Проверяем дефолт (выключено), персист в таблицу settings, восстановление
// после пересоздания нотифаера и seeded-конструктор для виджет-тестов.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/providers.dart';

import '../../setup/test_harness.dart';

const _key = 'tap_animation_enabled';

Future<T> _readyNotifier<T extends StateNotifier>(T notifier) async {
  // ignore: invalid_use_of_visible_for_testing_member
  await (notifier as dynamic).ready;
  return notifier;
}

void main() {
  TestHarness.ensureInitialized();

  setUp(() async => await TestHarness.setUpDb());
  tearDown(() async => await TestHarness.tearDownDb());

  group('TapAnimationEnabledNotifier', () {
    test('по умолчанию выключено', () async {
      final notifier = await _readyNotifier(TapAnimationEnabledNotifier());
      expect(notifier.state, isFalse);
      expect(await AppDatabase.instance.getSetting(_key), isNull);
    });

    test('setEnabled сохраняет значение в БД', () async {
      final notifier = await _readyNotifier(TapAnimationEnabledNotifier());

      await notifier.setEnabled(true);

      expect(notifier.state, isTrue);
      expect(await AppDatabase.instance.getSetting(_key), 'true');

      await notifier.setEnabled(false);
      expect(notifier.state, isFalse);
      expect(await AppDatabase.instance.getSetting(_key), 'false');
    });

    test('свежий нотифаер читает сохранённое значение', () async {
      await AppDatabase.instance.setSetting(_key, 'true');

      final fresh = await _readyNotifier(TapAnimationEnabledNotifier());

      expect(fresh.state, isTrue);
    });

    test('reload перечитывает значение после бэкапа', () async {
      final notifier = await _readyNotifier(TapAnimationEnabledNotifier());
      expect(notifier.state, isFalse);

      await AppDatabase.instance.setSetting(_key, '1');
      await notifier.reload();

      expect(notifier.state, isTrue);
    });

    test('seeded не обращается к БД', () async {
      final notifier = TapAnimationEnabledNotifier.seeded(true);
      // ignore: invalid_use_of_visible_for_testing_member
      await notifier.ready;

      expect(notifier.state, isTrue);
      expect(await AppDatabase.instance.getSetting(_key), isNull);
    });
  });

  group('AnimationSpeedNotifier', () {
    test('по умолчанию Fast с множителем 0.7', () async {
      final notifier = await _readyNotifier(AnimationSpeedNotifier());
      expect(notifier.state, AnimationSpeed.fast);
      expect(notifier.state.multiplier, 0.7);
    });

    test('set сохраняет скорость в БД', () async {
      final notifier = await _readyNotifier(AnimationSpeedNotifier());

      await notifier.set(AnimationSpeed.smooth);

      expect(notifier.state, AnimationSpeed.smooth);
      expect(
        await AppDatabase.instance.getSetting('animation_speed'),
        'smooth',
      );
      expect(notifier.state.multiplier, 1.5);
    });

    test('reload читает сохранённую скорость', () async {
      final notifier = await _readyNotifier(AnimationSpeedNotifier());
      await AppDatabase.instance.setSetting('animation_speed', 'normal');

      await notifier.reload();

      expect(notifier.state, AnimationSpeed.normal);
      expect(notifier.state.multiplier, 1.0);
    });

    test('seeded не обращается к БД', () async {
      final notifier = AnimationSpeedNotifier.seeded(AnimationSpeed.smooth);
      // ignore: invalid_use_of_visible_for_testing_member
      await notifier.ready;

      expect(notifier.state, AnimationSpeed.smooth);
      expect(await AppDatabase.instance.getSetting('animation_speed'), isNull);
    });
  });

  group('ScrollEntranceEnabledNotifier', () {
    test('по умолчанию включено на мобильных', () async {
      final notifier = await _readyNotifier(ScrollEntranceEnabledNotifier());
      expect(notifier.state, isTrue);
    });

    test('setEnabled сохраняет значение в БД', () async {
      final notifier = await _readyNotifier(ScrollEntranceEnabledNotifier());
      await notifier.setEnabled(false);

      expect(notifier.state, isFalse);
      expect(
        await AppDatabase.instance.getSetting('scroll_entrance_enabled'),
        'false',
      );
    });

    test('reload читает сохранённое значение', () async {
      final notifier = await _readyNotifier(ScrollEntranceEnabledNotifier());
      await AppDatabase.instance.setSetting('scroll_entrance_enabled', '0');

      await notifier.reload();

      expect(notifier.state, isFalse);
    });

    test('seeded не обращается к БД', () async {
      final notifier = ScrollEntranceEnabledNotifier.seeded(false);
      // ignore: invalid_use_of_visible_for_testing_member
      await notifier.ready;

      expect(notifier.state, isFalse);
      expect(
        await AppDatabase.instance.getSetting('scroll_entrance_enabled'),
        isNull,
      );
    });
  });

  group('ScrollEntranceSpeedNotifier', () {
    test('по умолчанию Плавно', () async {
      final notifier = await _readyNotifier(ScrollEntranceSpeedNotifier());
      expect(notifier.state, ScrollEntranceSpeed.slow);
      expect(notifier.state.multiplier, 1.5);
    });

    test('set сохраняет скорость скролла в БД', () async {
      final notifier = await _readyNotifier(ScrollEntranceSpeedNotifier());
      await notifier.set(ScrollEntranceSpeed.fast);

      expect(notifier.state, ScrollEntranceSpeed.fast);
      expect(
        await AppDatabase.instance.getSetting('scroll_entrance_speed'),
        'fast',
      );
    });

    test('reload читает сохранённую скорость скролла', () async {
      final notifier = await _readyNotifier(ScrollEntranceSpeedNotifier());
      await AppDatabase.instance.setSetting('scroll_entrance_speed', 'normal');

      await notifier.reload();

      expect(notifier.state, ScrollEntranceSpeed.normal);
    });

    test('seeded не обращается к БД', () async {
      final notifier = ScrollEntranceSpeedNotifier.seeded(
        ScrollEntranceSpeed.slow,
      );
      // ignore: invalid_use_of_visible_for_testing_member
      await notifier.ready;

      expect(notifier.state, ScrollEntranceSpeed.slow);
      expect(
        await AppDatabase.instance.getSetting('scroll_entrance_speed'),
        isNull,
      );
    });
  });

  group('ScrollSpringStrengthNotifier', () {
    test('по умолчанию Medium', () async {
      final notifier = await _readyNotifier(ScrollSpringStrengthNotifier());
      expect(notifier.state, ScrollSpringStrength.medium);
      expect(notifier.state.tension, 3.0);
      expect(notifier.state.offset, 24);
    });

    test('set сохраняет силу в БД', () async {
      final notifier = await _readyNotifier(ScrollSpringStrengthNotifier());
      await notifier.set(ScrollSpringStrength.strong);

      expect(notifier.state, ScrollSpringStrength.strong);
      expect(notifier.state.tension, 4.5);
      expect(
        await AppDatabase.instance.getSetting('scroll_spring_strength'),
        'strong',
      );
    });

    test('reload читает сохранённую силу', () async {
      final notifier = await _readyNotifier(ScrollSpringStrengthNotifier());
      await AppDatabase.instance.setSetting('scroll_spring_strength', 'light');

      await notifier.reload();

      expect(notifier.state, ScrollSpringStrength.light);
      expect(notifier.state.offset, 16);
    });

    test('seeded не обращается к БД', () async {
      final notifier = ScrollSpringStrengthNotifier.seeded(
        ScrollSpringStrength.strong,
      );
      // ignore: invalid_use_of_visible_for_testing_member
      await notifier.ready;

      expect(notifier.state, ScrollSpringStrength.strong);
      expect(
        await AppDatabase.instance.getSetting('scroll_spring_strength'),
        isNull,
      );
    });
  });

  group('ScrollEntranceMotionNotifier', () {
    test('по умолчанию Spring', () async {
      final notifier = await _readyNotifier(ScrollEntranceMotionNotifier());
      expect(notifier.state, ScrollEntranceMotion.spring);
    });

    test('set сохраняет тип движения в БД', () async {
      final notifier = await _readyNotifier(ScrollEntranceMotionNotifier());
      await notifier.set(ScrollEntranceMotion.grow);

      expect(notifier.state, ScrollEntranceMotion.grow);
      expect(
        await AppDatabase.instance.getSetting('scroll_entrance_motion'),
        'grow',
      );
    });

    test('reload читает сохранённый тип', () async {
      final notifier = await _readyNotifier(ScrollEntranceMotionNotifier());
      await AppDatabase.instance.setSetting('scroll_entrance_motion', 'grow');

      await notifier.reload();

      expect(notifier.state, ScrollEntranceMotion.grow);
    });

    test('seeded не обращается к БД', () async {
      final notifier = ScrollEntranceMotionNotifier.seeded(
        ScrollEntranceMotion.grow,
      );
      // ignore: invalid_use_of_visible_for_testing_member
      await notifier.ready;

      expect(notifier.state, ScrollEntranceMotion.grow);
      expect(
        await AppDatabase.instance.getSetting('scroll_entrance_motion'),
        isNull,
      );
    });
  });

  group('ScrollVelocityBoostNotifier', () {
    test('по умолчанию включено', () async {
      final notifier = await _readyNotifier(ScrollVelocityBoostNotifier());
      expect(notifier.state, isTrue);
    });

    test('setEnabled сохраняет значение в БД', () async {
      final notifier = await _readyNotifier(ScrollVelocityBoostNotifier());
      await notifier.setEnabled(false);

      expect(notifier.state, isFalse);
      expect(
        await AppDatabase.instance.getSetting('scroll_velocity_boost'),
        'false',
      );
    });

    test('reload читает сохранённое значение', () async {
      final notifier = await _readyNotifier(ScrollVelocityBoostNotifier());
      await AppDatabase.instance.setSetting('scroll_velocity_boost', '0');

      await notifier.reload();

      expect(notifier.state, isFalse);
    });

    test('seeded не обращается к БД', () async {
      final notifier = ScrollVelocityBoostNotifier.seeded(false);
      // ignore: invalid_use_of_visible_for_testing_member
      await notifier.ready;

      expect(notifier.state, isFalse);
      expect(
        await AppDatabase.instance.getSetting('scroll_velocity_boost'),
        isNull,
      );
    });
  });
}
