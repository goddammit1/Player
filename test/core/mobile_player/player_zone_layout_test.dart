import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/mobile_player/player_layout.dart';
import 'package:player/core/mobile_player/player_zone_layout.dart';

const _zones = PlayerZone.values;

void _expectNoOverlap(PlayerZoneComposition composition) {
  final frames = composition.frames.values.toList();
  for (var i = 0; i < frames.length; i++) {
    final a = frames[i].rect;
    for (var j = i + 1; j < frames.length; j++) {
      final b = frames[j].rect;
      final overlap =
          a.left < b.right &&
          b.left < a.right &&
          a.top < b.bottom &&
          b.top < a.bottom;
      expect(
        overlap,
        isFalse,
        reason: '${frames[i].zone.id} overlaps ${frames[j].zone.id}',
      );
    }
  }
}

/// Рамки зон включают половины зазоров, поэтому соседние рамки соприкасаются:
/// сверху вниз без дыр и наложений.
void _expectFramesTouch(PlayerZoneComposition composition) {
  final frames = composition.frames.values.toList()
    ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
  for (var i = 1; i < frames.length; i++) {
    expect(
      frames[i].rect.top,
      closeTo(frames[i - 1].rect.bottom, 0.5),
      reason:
          '${frames[i - 1].zone.id} frame does not touch '
          '${frames[i].zone.id} frame',
    );
  }
}

void _expectInside(PlayerZoneComposition composition) {
  for (final frame in composition.frames.values) {
    expect(frame.rect.top, greaterThanOrEqualTo(-0.5));
    expect(
      frame.rect.bottom,
      lessThanOrEqualTo(composition.availableHeight + 0.5),
      reason: '${frame.zone.id} leaves the scene',
    );
    expect(frame.rect.left, greaterThanOrEqualTo(-0.5));
    expect(frame.rect.right, lessThanOrEqualTo(composition.contentWidth + 0.5));
  }
}

List<List<PlayerZone>> _permutations(List<PlayerZone> values) {
  if (values.length <= 1) return [values];
  final result = <List<PlayerZone>>[];
  for (var i = 0; i < values.length; i++) {
    final rest = [...values]..removeAt(i);
    for (final tail in _permutations(rest)) {
      result.add([values[i], ...tail]);
    }
  }
  return result;
}

PlayerZoneComposition _compose({
  PlayerZoneState? state,
  double contentWidth = 312,
  double availableHeight = 900,
  double dataHeight = 56,
  double? titleHeight,
  double? artistHeight,
  double? timeHeight,
  bool lyrics = false,
  Map<MobilePlayerElementId, bool> visibility = const {},
}) {
  return PlayerZoneComposer.compose(
    state ?? PlayerZoneState.defaults(lyrics: lyrics),
    PlayerZoneMetrics(
      contentWidth: contentWidth,
      availableHeight: availableHeight,
      dataHeight: dataHeight,
      titleHeight: titleHeight,
      artistHeight: artistHeight,
      timeHeight: timeHeight,
    ),
    lyrics: lyrics,
    visibility: visibility,
  );
}

/// Верх зоны в готовой раскладке: минимальный `y` её видимых элементов.
/// Маркер не учитывается — его место считается из позиции воспроизведения.
double _zoneTopOf(MobilePlayerLayout layout, PlayerZone zone) {
  var top = double.infinity;
  for (final id in zoneElementIds(zone)) {
    if (specFor(id).kind == MobilePlayerElementKind.marker) continue;
    final placement = layout[id];
    if (!placement.visible) continue;
    top = math.min(top, placement.y);
  }
  return top;
}

/// Сравнивает стили элемента: вариант, видимость, выравнивание, переполнение,
/// режим времени и авто-высоту. Геометрия проверяется отдельно.
void _expectStyleMatches(
  PlayerElementPlacement actual,
  PlayerElementPlacement expected,
  String label,
) {
  expect(actual.variant, expected.variant, reason: '$label variant');
  expect(actual.visible, expected.visible, reason: '$label visible');
  expect(actual.align, expected.align, reason: '$label align');
  expect(actual.overflow, expected.overflow, reason: '$label overflow');
  expect(actual.timeMode, expected.timeMode, reason: '$label timeMode');
  expect(actual.autoHeight, expected.autoHeight, reason: '$label autoHeight');
}

void main() {
  group('Zone presets', () {
    test('preset 0 keeps the stock transport row and equal zone gaps', () {
      final composition = _compose(
        dataHeight: 0,
        titleHeight: 30,
        artistHeight: 20,
        timeHeight: 17,
      );
      final artwork = composition.contentOf(PlayerZone.artwork)!;
      final data = composition.contentOf(PlayerZone.data)!;
      final controls = composition.contentOf(PlayerZone.controls)!;
      final slider = composition.contentOf(PlayerZone.slider)!;
      final bottom = composition.contentOf(PlayerZone.bottom)!;

      // Обложка — квадрат ширины колонки, сцена прижата к низу.
      expect(artwork.height, closeTo(312, 0.5));
      expect(
        artwork.top,
        closeTo(900 - (312 + 24 + 50 + 24 + 64 + 24 + 81 + 24 + 64), 0.5),
      );
      // Между содержимым всех соседних зон один зазор 24.
      expect(data.top, closeTo(artwork.bottom + 24, 0.5));
      expect(data.height, closeTo(50, 0.5));
      expect(controls.top, closeTo(data.bottom + 24, 0.5));
      expect(controls.height, closeTo(64, 0.5));
      expect(slider.top, closeTo(controls.bottom + 24, 0.5));
      expect(slider.height, closeTo(81, 0.5));
      expect(bottom.top, closeTo(slider.bottom + 24, 0.5));
      expect(bottom.height, closeTo(64, 0.5));

      // Рамки зон шире содержимого на половины зазоров и соприкасаются.
      _expectFramesTouch(composition);
      expect(
        composition.frameOf(PlayerZone.artwork)!.top,
        closeTo(artwork.top, 0.5),
      );
      expect(
        composition.frameOf(PlayerZone.artwork)!.bottom,
        closeTo(artwork.bottom + 12, 0.5),
      );
      expect(
        composition.frameOf(PlayerZone.data)!.top,
        closeTo(data.top - 12, 0.5),
      );
      expect(
        composition.frameOf(PlayerZone.bottom)!.bottom,
        closeTo(bottom.bottom, 0.5),
      );

      // Транспортный ряд 5 + 56 + 10 + 170 + 10 + 56 + 5 = 312.
      final previous = composition.layout[MobilePlayerElementId.previous];
      final play = composition.layout[MobilePlayerElementId.playPause];
      final next = composition.layout[MobilePlayerElementId.next];
      expect(previous.x * 312, closeTo(5, 0.01));
      expect(previous.w * 312, closeTo(56, 0.01));
      expect(play.x * 312, closeTo(71, 0.01));
      expect(play.w * 312, closeTo(170, 0.01));
      expect(next.x * 312, closeTo(251, 0.01));
      expect(next.w * 312, closeTo(56, 0.01));
      expect(PlayerZoneComposer.usesStockTransport(composition.layout), isTrue);
      // Доли ширины меняются с колонкой, пропорции ряда — нет: после
      // поворота тот же конфиг остаётся штатным рядом.
      final wide = _compose(contentWidth: 480, availableHeight: 900);
      expect(PlayerZoneComposer.usesStockTransport(wide.layout), isTrue);

      // Прогресс: padding 30, дорожка 14 (слот 48 по центру), зазор 20,
      // строка времени с отступом 12.
      final track = composition.layout[MobilePlayerElementId.track];
      final elapsed = composition.layout[MobilePlayerElementId.elapsed];
      final remaining = composition.layout[MobilePlayerElementId.remaining];
      expect(track.y - slider.top, closeTo(13, 0.01));
      expect(track.h, closeTo(48, 0.01));
      expect(elapsed.y - slider.top, closeTo(64, 0.01));
      expect(elapsed.x * 312, closeTo(12, 0.01));
      expect((1 - remaining.x - remaining.w) * 312, closeTo(12, 0.01));

      expect(composition.layout.independentActions, isFalse);
      expect(composition.layout.zones, isNotNull);
    });

    test('preset 0 keeps the current template variants and styles', () {
      final composition = _compose();
      final current = MobilePlayerLayoutTemplates.current();
      final zoneOf = <MobilePlayerElementId, PlayerZone>{
        for (final zone in PlayerZone.values)
          for (final id in zoneElementIds(zone)) id: zone,
      };
      final actualTops = {
        for (final zone in PlayerZone.values)
          zone: _zoneTopOf(composition.layout, zone),
      };
      final expectedTops = {
        for (final zone in PlayerZone.values) zone: _zoneTopOf(current, zone),
      };

      // Варианты и стили пресета 0 совпадают с шаблоном у всех элементов.
      for (final id in MobilePlayerElementId.values) {
        _expectStyleMatches(composition.layout[id], current[id], id.id);
      }

      // Геометрия совпадает у обложки, данных, нижнего ряда, дорожки и панели.
      // Транспорт и строка времени повторяют живой плеер, а не шаблон: их
      // точные отличия зафиксированы отдельным тестом ниже. Маркер не входит
      // в сравнение — его место считается из позиции воспроизведения.
      const templateGeometry = [
        MobilePlayerElementId.artwork,
        MobilePlayerElementId.title,
        MobilePlayerElementId.artist,
        MobilePlayerElementId.track,
        MobilePlayerElementId.repeat,
        MobilePlayerElementId.lyrics,
        MobilePlayerElementId.queue,
        MobilePlayerElementId.more,
        MobilePlayerElementId.lyricsPanel,
      ];
      for (final id in templateGeometry) {
        final actual = composition.layout[id];
        final expected = current[id];
        expect(actual.x, closeTo(expected.x, 0.0001), reason: '${id.id} x');
        expect(actual.w, closeTo(expected.w, 0.0001), reason: '${id.id} w');
        expect(actual.h, closeTo(expected.h, 0.5), reason: '${id.id} h');
        final zone = zoneOf[id];
        if (zone == null) {
          expect(actual.y, closeTo(expected.y, 0.5), reason: '${id.id} y');
          continue;
        }
        // Осознанное исключение: единый зазор 24 вместо штатных 28/16/24
        // сдвигает зоны после `data`, поэтому `y` сравнивается внутри своей
        // зоны, а не абсолютно.
        expect(
          actual.y - actualTops[zone]!,
          closeTo(expected.y - expectedTops[zone]!, 0.5),
          reason: '${id.id} y inside ${zone.id}',
        );
      }
    });

    test('preset 0 keeps the live transport and time row, not the '
        'template quarter row', () {
      final composition = _compose();
      final current = MobilePlayerLayoutTemplates.current();

      // Транспорт: 5 + 56 + 10 + 170 + 10 + 56 + 5 (живой плеер) против
      // четвертей ширины в шаблоне. Расхождение не связано с зазорами.
      final previous = composition.layout[MobilePlayerElementId.previous];
      expect(previous.x, closeTo(5 / 312, 0.0001));
      expect(previous.w, closeTo(56 / 312, 0.0001));
      expect(current[MobilePlayerElementId.previous].x, 0);
      expect(current[MobilePlayerElementId.previous].w, closeTo(0.25, 0.0001));

      // Строка времени: 17 dp с отступом 12 в живом плеере, 24 dp без
      // отступа в шаблоне.
      final elapsed = composition.layout[MobilePlayerElementId.elapsed];
      expect(elapsed.h, closeTo(17, 0.5));
      expect(elapsed.x, closeTo(12 / 312, 0.0001));
      expect(current[MobilePlayerElementId.elapsed].h, closeTo(24, 0.5));
      expect(current[MobilePlayerElementId.elapsed].x, 0);

      // Слот дорожки поднят на 13 dp от верха зоны, чтобы центр совпал с
      // живым плеером; в шаблоне слот стоит по своим координатам.
      final sliderTop = composition.contentOf(PlayerZone.slider)!.top;
      expect(
        composition.layout[MobilePlayerElementId.track].y - sliderTop,
        closeTo(13, 0.01),
      );
    });

    test('every preset only uses variants accepted by the element spec', () {
      for (final lyrics in [false, true]) {
        final order = lyrics
            ? PlayerZoneState.lyricsOrder
            : PlayerZoneState.normalOrder;
        for (final zone in order) {
          final spec = PlayerZoneComposer.specForZone(zone, lyrics: lyrics);
          expect(spec.presets, isNotEmpty);
          for (var i = 0; i < spec.presets.length; i++) {
            final preset = spec.presets[i];
            for (final id in spec.elements) {
              expect(
                preset.styles.keys,
                contains(id),
                reason: '${zone.id} preset $i is missing ${id.id}',
              );
            }
            for (final entry in preset.styles.entries) {
              final elementSpec = specFor(entry.key);
              expect(
                elementSpec.variants,
                contains(entry.value.variant),
                reason: '${zone.id} preset $i / ${entry.key.id}',
              );
              final align = entry.value.align;
              if (align != null) {
                expect(elementSpec.supportsAlign, isTrue);
              }
              final overflow = entry.value.overflow;
              if (overflow != null) {
                expect(elementSpec.kind, MobilePlayerElementKind.title);
              }
              final timeMode = entry.value.timeMode;
              if (timeMode != null) {
                expect(elementSpec.supportsTimeMode, isTrue);
              }
            }
          }
        }
      }
    });

    test('preset count is three for every zone', () {
      for (final zone in _zones) {
        for (final lyrics in [false, true]) {
          if (zone == PlayerZone.artwork && lyrics) continue;
          expect(
            PlayerZoneComposer.specForZone(zone, lyrics: lyrics).presetCount,
            PlayerZoneComposer.presetCount,
            reason: '${zone.id} lyrics=$lyrics',
          );
          expect(
            PlayerZoneComposer.presetCountFor(zone, lyrics: lyrics),
            PlayerZoneComposer.specForZone(zone, lyrics: lyrics).presetCount,
          );
        }
      }
    });

    test('normalize clamps presets to the count the zone actually has', () {
      final state = PlayerZoneState(
        order: PlayerZoneState.normalOrder,
        preset: const {PlayerZone.artwork: 7, PlayerZone.data: -3},
      ).normalized(lyrics: false);
      expect(
        state.preset[PlayerZone.artwork],
        PlayerZoneComposer.presetCountFor(PlayerZone.artwork, lyrics: false) -
            1,
      );
      expect(state.preset[PlayerZone.data], 0);
    });
  });

  group('Composer geometry', () {
    test('all 120 orders stay inside the scene and do not overlap', () {
      final orders = _permutations(PlayerZone.values);
      expect(orders, hasLength(120));
      for (final order in orders) {
        final state = PlayerZoneState(
          order: order,
          preset: const {},
        ).normalized(lyrics: false);
        final composition = _compose(state: state);
        _expectNoOverlap(composition);
        _expectInside(composition);
        final bottom = composition.frames.values
            .map((frame) => frame.rect.bottom)
            .reduce((a, b) => a > b ? a : b);
        expect(bottom, closeTo(composition.availableHeight, 0.5));
        // Рамки расширены на половины зазоров, поэтому идут встык.
        _expectFramesTouch(composition);
      }
    });

    test('zone frames touch while the content keeps its 24 dp gaps', () {
      final orders = _permutations(PlayerZone.values);
      expect(orders, hasLength(120));
      final expected =
          PlayerZoneComposer.gapZone * (PlayerZone.values.length - 1);
      for (final order in orders) {
        final composition = _compose(
          state: PlayerZoneState(order: order, preset: const {}),
        );
        var sum = 0.0;
        for (var i = 0; i < order.length - 1; i++) {
          final upper = composition.frames[order[i]]!;
          final lower = composition.frames[order[i + 1]]!;
          // Рамки соприкасаются: каждая забирает половину зазора.
          expect(lower.rect.top, closeTo(upper.rect.bottom, 0.5));
          sum += lower.content.top - upper.content.bottom;
        }
        expect(
          sum,
          closeTo(expected, 0.5),
          reason: order.map((zone) => zone.id).join(' > '),
        );
      }
    });

    test('swapping neighbouring zones keeps the other zones in place', () {
      // `_updateZoneDrag` вставляет зону в целевой индекс (`remove` +
      // `insert`), поэтому перенос на одну позицию — это ровно обмен
      // соседей. Полный набор порядков проверяет тест выше; здесь — само
      // положение несмещённых зон при таком переносе.
      const stock = PlayerZoneState.normalOrder;
      final base = _compose();
      for (var i = 0; i < stock.length - 1; i++) {
        final order = [...stock];
        order[i] = stock[i + 1];
        order[i + 1] = stock[i];
        final swapped = _compose(
          state: PlayerZoneState(order: order, preset: const {}),
        );
        for (final zone in PlayerZone.values) {
          if (zone == stock[i] || zone == stock[i + 1]) continue;
          final before = base.frameOf(zone)!;
          final after = swapped.frameOf(zone)!;
          final reason =
              '${zone.id} moved after swapping ${stock[i].id} '
              'and ${stock[i + 1].id}';
          expect(after.top, closeTo(before.top, 0.5), reason: reason);
          expect(after.bottom, closeTo(before.bottom, 0.5), reason: reason);
        }
      }
    });

    test('artwork takes the remainder when it is not first', () {
      final order = [
        PlayerZone.data,
        PlayerZone.controls,
        PlayerZone.slider,
        PlayerZone.bottom,
        PlayerZone.artwork,
      ];
      final composition = _compose(
        state: PlayerZoneState(order: order, preset: const {}),
      );
      final artwork = composition.contentOf(PlayerZone.artwork)!;
      final bottom = composition.contentOf(PlayerZone.bottom)!;
      expect(artwork.height, closeTo(312, 0.5));
      expect(artwork.bottom, closeTo(composition.availableHeight, 0.5));
      expect(
        bottom.bottom,
        closeTo(artwork.top - PlayerZoneComposer.gapZone, 0.5),
      );
      // Рамка нижней зоны соприкасается с рамкой обложки.
      expect(
        composition.frameOf(PlayerZone.bottom)!.bottom,
        closeTo(composition.frameOf(PlayerZone.artwork)!.top, 0.5),
      );
    });

    test('widths 320/360/430 and data heights 56/96/160 stay valid', () {
      for (final width in [320.0, 360.0, 430.0]) {
        final contentWidth = width - 48;
        for (final dataHeight in [56.0, 96.0, 160.0]) {
          final composition = _compose(
            contentWidth: contentWidth,
            dataHeight: dataHeight,
          );
          _expectNoOverlap(composition);
          _expectInside(composition);
          final data = composition.contentOf(PlayerZone.data)!;
          expect(
            data.height,
            closeTo(dataHeight, 0.5),
            reason: 'width $width, data $dataHeight',
          );
          final artwork = composition.contentOf(PlayerZone.artwork)!;
          expect(artwork.width, closeTo(contentWidth, 0.5));
        }
      }
    });

    test('two-line data keeps a 64 dp minimum', () {
      final state = PlayerZoneState(
        order: PlayerZoneState.normalOrder,
        preset: const {PlayerZone.data: 2},
      );
      final composition = _compose(state: state, dataHeight: 40);
      final data = composition.contentOf(PlayerZone.data)!;
      expect(data.height, closeTo(64, 0.5));
    });

    test('lyrics scene gives the panel at least 112 dp', () {
      for (final width in [320.0, 360.0, 430.0]) {
        final composition = _compose(
          contentWidth: width - 48,
          availableHeight: 560,
          lyrics: true,
        );
        final panel = composition.lyricsPanelRect;
        expect(panel, isNotNull);
        expect(panel!.height, greaterThanOrEqualTo(112 - 0.5));
        expect(panel.top, closeTo(0, 0.5));
        _expectNoOverlap(composition);
        expect(
          composition.layout[MobilePlayerElementId.lyricsPanel].visible,
          isTrue,
        );

        // Lyrics-сцена использует ту же сетку, что и обычная: рамка первой
        // зоны забирает половину зазора от панели, поэтому они соприкасаются,
        // а между содержимым по-прежнему 24 dp.
        final order = PlayerZoneState.lyricsOrder;
        expect(
          composition.frameOf(order.first)!.top,
          closeTo(panel.bottom + PlayerZoneComposer.gapZone / 2, 0.5),
          reason: 'panel to ${order.first.id} at width $width',
        );
        expect(
          composition.contentOf(order.first)!.top,
          closeTo(panel.bottom + PlayerZoneComposer.gapZone, 0.5),
        );
        for (var i = 0; i < order.length - 1; i++) {
          expect(
            composition.frameOf(order[i + 1])!.top,
            closeTo(composition.frameOf(order[i])!.bottom, 0.5),
            reason: '${order[i].id} to ${order[i + 1].id} at width $width',
          );
          expect(
            composition.contentOf(order[i + 1])!.top,
            closeTo(
              composition.contentOf(order[i])!.bottom +
                  PlayerZoneComposer.gapZone,
              0.5,
            ),
            reason: '${order[i].id} to ${order[i + 1].id} at width $width',
          );
        }
      }
    });

    test('tight screens compress the artwork, not the data', () {
      final composition = _compose(availableHeight: 560, dataHeight: 160);
      _expectNoOverlap(composition);
      _expectInside(composition);
      final artwork = composition.contentOf(PlayerZone.artwork)!;
      expect(artwork.height, lessThan(312 - 0.5));
      expect(artwork.height, greaterThanOrEqualTo(64 - 0.5));
      final data = composition.contentOf(PlayerZone.data)!;
      expect(data.height, closeTo(160, 0.5));
    });

    test('content taller than the scene starts at the top, not above it', () {
      // 320 dp высоты на все зоны не хватает: рамки не должны уезжать
      // в отрицательные координаты, даже если низ выходит за сцену.
      final composition = _compose(availableHeight: 320, dataHeight: 160);
      for (final frame in composition.frames.values) {
        expect(frame.rect.top, greaterThanOrEqualTo(-0.5));
      }
      final top = composition.frames.values
          .map((frame) => frame.rect.top)
          .reduce((a, b) => a < b ? a : b);
      expect(top, closeTo(0, 0.5));
    });

    test('visibility keeps hidden elements hidden in the composed layout', () {
      final composition = _compose(
        visibility: const {MobilePlayerElementId.artwork: false},
      );
      expect(
        composition.layout[MobilePlayerElementId.artwork].visible,
        isFalse,
      );
      // Зона всё равно получает рамку: редактор продолжает её показывать.
      expect(composition.frameOf(PlayerZone.artwork), isNotNull);
      expect(composition.layout[MobilePlayerElementId.title].visible, isTrue);
    });
  });

  group('Serialization', () {
    test('zones survive a JSON round-trip', () {
      final state = PlayerZoneState(
        order: const [
          PlayerZone.bottom,
          PlayerZone.slider,
          PlayerZone.controls,
          PlayerZone.data,
          PlayerZone.artwork,
        ],
        preset: const {
          PlayerZone.artwork: 2,
          PlayerZone.data: 1,
          PlayerZone.controls: 2,
          PlayerZone.slider: 1,
          PlayerZone.bottom: 2,
        },
      );
      final layout = _compose(state: state).layout;
      final decoded = MobilePlayerLayout.decode(jsonEncode(layout.toJson()));
      expect(decoded.zones, state);
      expect(decoded.zones!.order, state.order);
      expect(decoded.zones!.preset, state.preset);
    });

    test('legacy layout without zones derives the order from geometry', () {
      final current = MobilePlayerLayoutTemplates.current();
      final decoded = MobilePlayerLayout.decode(jsonEncode(current.toJson()));
      expect(decoded.zones, isNull);
      final state = PlayerZoneState.fromLayout(decoded, lyrics: false);
      expect(state.order, PlayerZoneState.normalOrder);
      expect(state.preset.values.every((value) => value == 0), isTrue);
    });

    test('garbage in zones is ignored', () {
      expect(PlayerZoneState.decode(null), isNull);
      expect(PlayerZoneState.decode('nope'), isNull);
      expect(PlayerZoneState.decode(const {'order': 5}), isNull);
      expect(
        PlayerZoneState.decode(const {
          'order': ['bogus'],
          'preset': {'bogus': 3},
        }),
        isNull,
      );

      final state = PlayerZoneState.decode(const {
        'order': ['bottom', 'bottom', 'unknown', 'artwork'],
        'preset': {'bottom': 7, 'unknown': 1, 'artwork': -4},
      });
      expect(state, isNotNull);
      final normalized = state!.normalized(lyrics: false);
      expect(normalized.order.first, PlayerZone.bottom);
      expect(normalized.order[1], PlayerZone.artwork);
      expect(normalized.order, containsAll(PlayerZone.values));
      expect(normalized.preset[PlayerZone.bottom], 2);
      expect(normalized.preset[PlayerZone.artwork], 0);
    });

    test('sanitized keeps zones normalized to the scene', () {
      final lyricsState = PlayerZoneState(
        order: const [
          PlayerZone.artwork,
          PlayerZone.data,
          PlayerZone.controls,
          PlayerZone.slider,
          PlayerZone.bottom,
        ],
        preset: const {PlayerZone.data: 9},
      );
      final layout = MobilePlayerLayoutTemplates.lyrics().copyWith(
        zones: lyricsState,
      );
      final sanitized = layout.sanitized();
      expect(sanitized.zones, isNotNull);
      expect(sanitized.zones!.order, isNot(contains(PlayerZone.artwork)));
      expect(sanitized.zones!.preset[PlayerZone.data], 2);
    });
  });

  group('Removed zones', () {
    test('normalized keeps a smaller set when asked to', () {
      final state = PlayerZoneState(
        order: const [
          PlayerZone.bottom,
          PlayerZone.controls,
          PlayerZone.bottom,
        ],
        preset: const {PlayerZone.bottom: 9},
      ).normalized(lyrics: false, fillMissing: false);
      expect(state.order, [PlayerZone.bottom, PlayerZone.controls]);
      expect(state.preset[PlayerZone.bottom], 2);
    });

    test('a removed zone is hidden and survives a JSON round-trip', () {
      final state = PlayerZoneState.defaults(
        lyrics: false,
      ).without(PlayerZone.artwork);
      final composition = _compose(state: state);

      expect(state.order, isNot(contains(PlayerZone.artwork)));
      expect(composition.frames.containsKey(PlayerZone.artwork), isFalse);
      expect(
        composition.layout[MobilePlayerElementId.artwork].visible,
        isFalse,
      );
      // Пустой слот обложки не оставляет пустоты: сцена по-прежнему
      // прижата к нижней границе.
      final bottom = composition.frameOf(PlayerZone.bottom)!;
      expect(bottom.bottom, closeTo(composition.availableHeight, 0.5));
      _expectNoOverlap(composition);
      _expectInside(composition);

      final decoded = MobilePlayerLayout.decode(
        jsonEncode(composition.layout.toJson()),
      );
      expect(decoded.zones!.order, isNot(contains(PlayerZone.artwork)));
      expect(decoded[MobilePlayerElementId.artwork].visible, isFalse);
    });

    test('withZone puts a zone back at the end with preset 0', () {
      final state = PlayerZoneState.defaults(
        lyrics: false,
      ).without(PlayerZone.slider);
      final restored = state
          .withPreset(PlayerZone.slider, 2)
          .withZone(PlayerZone.slider);
      expect(restored.order.last, PlayerZone.slider);
      expect(restored.order.length, PlayerZoneState.normalOrder.length);
      expect(restored.preset[PlayerZone.slider], 2);
    });
  });
}
