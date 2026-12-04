import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:player/core/mobile_player/player_layout.dart';
import 'package:player/core/mobile_player/player_layout_solver.dart';

void _expectNoOverlaps(MobilePlayerLayout layout) {
  final ids = layout.readingOrder
      .where((id) => specFor(id).kind != MobilePlayerElementKind.marker)
      .toList();
  for (var i = 0; i < ids.length; i++) {
    final a = layout[ids[i]];
    for (var j = i + 1; j < ids.length; j++) {
      final b = layout[ids[j]];
      final overlap =
          a.x < b.x + b.w &&
          b.x < a.x + a.w &&
          a.y < b.y + b.h &&
          b.y < a.y + a.h;
      expect(overlap, isFalse, reason: '${ids[i].id} overlaps ${ids[j].id}');
    }
  }
}

void main() {
  group('Catalogs and templates', () {
    test('every element has a spec and a default variant', () {
      for (final id in MobilePlayerElementId.values) {
        final spec = specFor(id);
        expect(spec.variants, isNotEmpty);
        expect(spec.variants, contains(spec.defaultVariant));
        expect(spec.minWidth, greaterThan(0));
        expect(spec.minHeight, greaterThan(0));
        expect(spec.defaultWidth, greaterThan(0));
        expect(spec.defaultHeight, greaterThan(0));
      }
    });

    test('all three templates contain the full element catalog', () {
      for (final layout in [
        MobilePlayerLayoutTemplates.current(),
        MobilePlayerLayoutTemplates.vertical(),
        MobilePlayerLayoutTemplates.mosaic(),
      ]) {
        for (final id in MobilePlayerElementId.values) {
          expect(layout.elements.containsKey(id), isTrue, reason: id.id);
        }
        _expectNoOverlaps(layout);
      }
    });

    test('templates use only allowed variants and free-geometry bounds', () {
      for (final layout in [
        MobilePlayerLayoutTemplates.current(),
        MobilePlayerLayoutTemplates.vertical(),
        MobilePlayerLayoutTemplates.mosaic(),
      ]) {
        for (final id in MobilePlayerElementId.values) {
          final placement = layout[id];
          final spec = specFor(id);
          expect(spec.variants, contains(placement.variant));
          if (spec.kind != MobilePlayerElementKind.marker) {
            expect(placement.x, inInclusiveRange(0, 1));
            expect(placement.w, inInclusiveRange(0, 1));
            expect(placement.x + placement.w, lessThanOrEqualTo(1.0001));
            expect(
              placement.w,
              greaterThanOrEqualTo(
                spec.minWidth / MobilePlayerBounds.referenceWidth - 0.0001,
              ),
            );
            expect(placement.h, greaterThanOrEqualTo(spec.minHeight));
            expect(
              placement.y + placement.h,
              lessThanOrEqualTo(MobilePlayerBounds.maxHeight),
            );
          }
        }
      }
    });

    test('mosaic is a fixture and is not offered as a user template', () {
      expect(MobilePlayerLayoutTemplates.userTemplates, [
        MobilePlayerLayoutTemplate.current,
        MobilePlayerLayoutTemplate.vertical,
      ]);
      expect(
        MobilePlayerLayoutTemplates.userTemplates,
        isNot(contains(MobilePlayerLayoutTemplate.mosaic)),
      );
    });

    test('next variant does not change previous', () {
      final layout = MobilePlayerLayoutTemplates.mosaic();
      final before = layout[MobilePlayerElementId.previous];
      final changed = layout.withElement(
        MobilePlayerElementId.next,
        layout[MobilePlayerElementId.next].copyWith(
          variant: PlayerElementVariants.navFilledSquare,
        ),
      );
      expect(
        changed[MobilePlayerElementId.next].variant,
        PlayerElementVariants.navFilledSquare,
      );
      expect(changed[MobilePlayerElementId.previous], before);
    });

    test('new variants extend the catalog without dropping saved ones', () {
      expect(
        specFor(MobilePlayerElementId.artwork).variants,
        contains(PlayerElementVariants.artworkFrame),
      );
      for (final id in [
        MobilePlayerElementId.previous,
        MobilePlayerElementId.next,
      ]) {
        expect(
          specFor(id).variants,
          contains(PlayerElementVariants.navAccentSquare),
        );
        expect(
          specFor(id).variants,
          contains(PlayerElementVariants.navOutlineSquare),
        );
      }
      // Старый идентификатор остаётся в каталоге: записанные раскладки
      // должны читаться без подмены варианта.
      expect(
        specFor(MobilePlayerElementId.next).variants,
        contains(PlayerElementVariants.navFilledSquare),
      );
      expect(
        specFor(MobilePlayerElementId.playPause).variants,
        containsAll([
          PlayerElementVariants.playBare,
          PlayerElementVariants.playAccentSquare,
        ]),
      );
      for (final id in [
        MobilePlayerElementId.repeat,
        MobilePlayerElementId.lyrics,
        MobilePlayerElementId.queue,
        MobilePlayerElementId.more,
      ]) {
        expect(
          specFor(id).variants,
          contains(PlayerElementVariants.controlIconOnly),
        );
      }
      expect(
        specFor(MobilePlayerElementId.track).variants,
        containsAll([
          PlayerElementVariants.trackWave,
          PlayerElementVariants.trackTicks,
        ]),
      );
      expect(
        specFor(MobilePlayerElementId.marker).variants,
        containsAll([
          PlayerElementVariants.markerRing,
          PlayerElementVariants.markerCapsule,
        ]),
      );
    });

    test('time capsule keeps duration and remainder modes through JSON', () {
      final base = MobilePlayerLayoutTemplates.current();
      const id = MobilePlayerElementId.remaining;
      for (final mode in [
        PlayerElementVariants.timeDuration,
        PlayerElementVariants.timeRemaining,
      ]) {
        final layout = base.withElement(
          id,
          base[id].copyWith(
            variant: PlayerElementVariants.timePill,
            timeMode: mode,
          ),
        );
        final restored = MobilePlayerLayout.decode(layout.encode()).sanitized();
        expect(restored[id].variant, PlayerElementVariants.timePill);
        expect(restored[id].timeMode, mode);
      }
    });

    test('legacy filled_square and new variants survive a round-trip', () {
      final base = MobilePlayerLayoutTemplates.current();
      final layout = base
          .withElement(
            MobilePlayerElementId.next,
            base[MobilePlayerElementId.next].copyWith(
              variant: PlayerElementVariants.navFilledSquare,
            ),
          )
          .withElement(
            MobilePlayerElementId.artwork,
            base[MobilePlayerElementId.artwork].copyWith(
              variant: PlayerElementVariants.artworkFrame,
            ),
          )
          .withElement(
            MobilePlayerElementId.marker,
            base[MobilePlayerElementId.marker].copyWith(
              variant: PlayerElementVariants.markerCapsule,
            ),
          );
      final decoded = MobilePlayerLayout.decode(layout.encode()).sanitized();
      expect(
        decoded[MobilePlayerElementId.next].variant,
        PlayerElementVariants.navFilledSquare,
      );
      expect(
        decoded[MobilePlayerElementId.artwork].variant,
        PlayerElementVariants.artworkFrame,
      );
      expect(
        decoded[MobilePlayerElementId.marker].variant,
        PlayerElementVariants.markerCapsule,
      );
    });

    test('framed artwork keeps its outer radius', () {
      expect(
        MobilePlayerLayoutSolver.artworkRadius(
          PlayerElementVariants.artworkFrame,
          300,
        ),
        MobilePlayerLayoutSolver.artworkFrameRadius,
      );
    });

    test('default "as now" keeps the legacy player branch', () {
      expect(
        usesCustomGridLayout(MobilePlayerLayoutTemplates.current()),
        isFalse,
      );
      final modified = MobilePlayerLayoutTemplates.current().withElement(
        MobilePlayerElementId.next,
        MobilePlayerLayoutTemplates.current()[MobilePlayerElementId.next]
            .copyWith(variant: PlayerElementVariants.navOutlineSquare),
      );
      expect(usesCustomGridLayout(modified), isTrue);
    });
  });

  group('Codec', () {
    test('round-trips user templates and the mosaic fixture', () {
      for (final layout in [
        MobilePlayerLayoutTemplates.current(),
        MobilePlayerLayoutTemplates.vertical(),
      ]) {
        final decoded = MobilePlayerLayout.decode(layout.encode()).sanitized();
        expect(decoded, layout);
      }
      final mosaic = MobilePlayerLayout.decode(
        MobilePlayerLayoutTemplates.mosaic().encode(),
      ).sanitized();
      // «Мозаика» читается как пользовательская раскладка, координаты
      // остаются прежними.
      expect(mosaic.template, MobilePlayerLayoutTemplate.custom);
      for (final id in MobilePlayerElementId.values) {
        expect(mosaic[id], MobilePlayerLayoutTemplates.mosaic()[id]);
      }
    });

    test('migrates v1 cells to fractional/dp geometry', () {
      const raw = '''
      {
        "version": 1,
        "template": "mosaic",
        "elements": [
          {"id":"artwork","variant":"card","visible":true,"x":0,"y":0,"w":4,"h":20},
          {"id":"title","variant":"compact_left","visible":true,"x":4,"y":1,"w":4,"h":4},
          {"id":"marker","variant":"bar","visible":true}
        ]
      }
      ''';
      final decoded = MobilePlayerLayout.decode(raw);
      expect(decoded.version, MobilePlayerLayout.formatVersion);
      expect(decoded.template, MobilePlayerLayoutTemplate.custom);
      final art = decoded[MobilePlayerElementId.artwork];
      expect(art.x, 0);
      expect(art.w, 0.5);
      expect(art.y, 0);
      expect(art.h, 160);
      final title = decoded[MobilePlayerElementId.title];
      expect(title.x, 0.5);
      expect(title.w, 0.5);
      expect(title.y, 8);
      expect(title.h, 32);
    });

    test('v1 "as now" and vertical migrate without changing the profile', () {
      for (final template in [
        MobilePlayerLayoutTemplates.current(),
        MobilePlayerLayoutTemplates.vertical(),
      ]) {
        final json = template.toJson();
        json['version'] = 1;
        for (final element in (json['elements'] as List)) {
          final map = element as Map<String, Object?>;
          if (map.containsKey('x')) {
            map['x'] = (map['x'] as num) * 8;
            map['w'] = (map['w'] as num) * 8;
          }
          if (map.containsKey('y')) {
            map['y'] = (map['y'] as num) / 8;
            map['h'] = (map['h'] as num) / 8;
          }
        }
        final migrated = MobilePlayerLayout.decode(
          jsonEncode(json),
        ).sanitized();
        final diffs = [
          for (final id in MobilePlayerElementId.values)
            if (migrated[id] != template[id])
              '${id.id}: ${template[id]} vs ${migrated[id]}',
        ];
        expect(migrated, template, reason: diffs.join('\n'));
        expect(
          usesCustomGridLayout(migrated),
          template.template == MobilePlayerLayoutTemplate.current
              ? isFalse
              : isTrue,
          reason: template.template.id,
        );
      }
    });

    test('stores only applicable fields', () {
      final layout = MobilePlayerLayoutTemplates.vertical();
      final json = layout.toJson();
      final elements = (json['elements'] as List).cast<Map<String, Object?>>();
      final byId = {
        for (final element in elements) element['id'] as String: element,
      };
      expect(json['version'], MobilePlayerLayout.formatVersion);
      expect(byId['marker']!.containsKey('x'), isFalse);
      expect(byId['marker']!.containsKey('w'), isFalse);
      expect(byId['play_pause']!.containsKey('align'), isFalse);
      expect(byId['play_pause']!.containsKey('autoHeight'), isFalse);
      expect(byId['title']!.containsKey('align'), isTrue);
      expect(byId['title']!.containsKey('overflow'), isTrue);
      expect(byId['title']!.containsKey('autoHeight'), isTrue);
      expect(byId['remaining']!.containsKey('timeMode'), isTrue);
      expect(byId['elapsed']!.containsKey('timeMode'), isFalse);
      expect(byId['title']!['x'], isA<double>());
      expect(byId['title']!['y'], isA<double>());
    });

    test('damaged JSON is rejected', () {
      expect(
        () => MobilePlayerLayout.decode('{not-json'),
        throwsA(isA<MobilePlayerLayoutFormatError>()),
      );
      expect(
        () => MobilePlayerLayout.decode('{"version":1}'),
        throwsA(isA<MobilePlayerLayoutFormatError>()),
      );
      expect(
        () => MobilePlayerLayout.decode('{"version":1,"elements":[]}'),
        throwsA(isA<MobilePlayerLayoutFormatError>()),
      );
    });

    test('newer version keeps raw payload and can be detected', () {
      const raw = '{"version":9,"template":"mosaic","elements":[]}';
      expect(
        () => MobilePlayerLayout.decode(raw),
        throwsA(
          isA<MobilePlayerLayoutVersionError>()
              .having((e) => e.version, 'version', 9)
              .having((e) => e.raw, 'raw', raw),
        ),
      );
    });

    test('duplicate ids keep the first occurrence', () {
      const raw = '''
      {
        "version": 2,
        "template": "custom",
        "elements": [
          {"id":"title","variant":"compact_left","visible":true,"x":0.5,"y":8,"w":0.5,"h":32},
          {"id":"title","variant":"two_lines","visible":true,"x":0,"y":0,"w":1,"h":48}
        ]
      }
      ''';
      final decoded = MobilePlayerLayout.decode(raw);
      expect(
        decoded[MobilePlayerElementId.title].variant,
        PlayerElementVariants.titleCompactLeft,
      );
    });
  });

  group('Sanitize', () {
    test('repairs unknown variants, negative sizes and geometry overflow', () {
      final base = MobilePlayerLayoutTemplates.mosaic();
      final damaged = base.withElement(
        MobilePlayerElementId.next,
        base[MobilePlayerElementId.next].copyWith(
          variant: 'unknown',
          x: -0.3,
          y: -4,
          w: 9,
          h: -1,
        ),
      );
      final fixed = damaged.sanitized();
      final next = fixed[MobilePlayerElementId.next];
      final spec = specFor(MobilePlayerElementId.next);
      expect(next.variant, spec.defaultVariant);
      expect(next.x, inInclusiveRange(0, 1));
      expect(next.y, greaterThanOrEqualTo(0));
      expect(next.w, inInclusiveRange(0, 1));
      expect(next.x + next.w, lessThanOrEqualTo(1.0001));
      expect(next.h, greaterThanOrEqualTo(spec.minHeight));
    });

    test('repairs non-finite coordinates', () {
      final base = MobilePlayerLayoutTemplates.current();
      final damaged = base.withElement(
        MobilePlayerElementId.artwork,
        base[MobilePlayerElementId.artwork].copyWith(
          x: double.nan,
          y: double.infinity,
          w: double.nan,
          h: double.nan,
        ),
      );
      final fixed = damaged.sanitized();
      final art = fixed[MobilePlayerElementId.artwork];
      expect(art.x.isFinite, isTrue);
      expect(art.y.isFinite, isTrue);
      expect(art.w.isFinite, isTrue);
      expect(art.h.isFinite, isTrue);
      expect(art.w, inInclusiveRange(0, 1));
    });

    test('keeps valid fractional coordinates unchanged', () {
      var custom = MobilePlayerLayoutTemplates.current();
      for (final id in MobilePlayerElementId.values) {
        if (id == MobilePlayerElementId.artist) continue;
        custom = custom.withElement(id, custom[id].copyWith(visible: false));
      }
      custom = custom.withElement(
        MobilePlayerElementId.artist,
        custom[MobilePlayerElementId.artist].copyWith(
          x: 0.1234,
          y: 345.6,
          w: 0.4321,
          h: 27.5,
          autoHeight: false,
        ),
      );
      final fixed = custom.sanitized();
      final artist = fixed[MobilePlayerElementId.artist];
      expect(artist.x, closeTo(0.1234, 1e-9));
      expect(artist.y, closeTo(345.6, 1e-9));
      expect(artist.w, closeTo(0.4321, 1e-9));
      expect(artist.h, closeTo(27.5, 1e-9));
      expect(artist.autoHeight, isFalse);
    });

    test('adds elements missing from an older payload', () {
      final onlyTitle = MobilePlayerLayout(
        template: MobilePlayerLayoutTemplate.mosaic,
        elements: {
          MobilePlayerElementId.title:
              MobilePlayerLayoutTemplates.mosaic()[MobilePlayerElementId.title],
        },
      );
      final fixed = onlyTitle.sanitized();
      for (final id in MobilePlayerElementId.values) {
        expect(fixed.elements.containsKey(id), isTrue, reason: id.id);
      }
    });

    test('resolves overlaps by moving the later element down', () {
      final base = MobilePlayerLayoutTemplates.mosaic();
      final overlapping = base
          .withElement(
            MobilePlayerElementId.title,
            base[MobilePlayerElementId.title].copyWith(
              x: 0,
              y: 0,
              w: 0.5,
              h: 32,
            ),
          )
          .withElement(
            MobilePlayerElementId.artist,
            base[MobilePlayerElementId.artist].copyWith(
              x: 0,
              y: 0,
              w: 0.5,
              h: 24,
            ),
          );
      final fixed = overlapping.sanitized();
      expect(
        fixed[MobilePlayerElementId.artist].y,
        greaterThanOrEqualTo(fixed[MobilePlayerElementId.title].bottom),
      );
    });

    test('keeps crowded elements inside the free canvas and is idempotent', () {
      final base = MobilePlayerLayoutTemplates.current();
      final crowded = base
          .withElement(
            MobilePlayerElementId.next,
            base[MobilePlayerElementId.next].copyWith(
              x: 0,
              y: 1910,
              w: 1,
              h: 80,
            ),
          )
          .withElement(
            MobilePlayerElementId.more,
            base[MobilePlayerElementId.more].copyWith(
              x: 0,
              y: 1910,
              w: 1,
              h: 64,
            ),
          );
      final once = crowded.sanitized();
      for (final id in MobilePlayerElementId.values) {
        if (specFor(id).kind == MobilePlayerElementKind.marker) continue;
        final p = once[id];
        expect(p.y, greaterThanOrEqualTo(0), reason: id.id);
        expect(
          p.y + p.h,
          lessThanOrEqualTo(MobilePlayerBounds.maxHeight + 0.001),
          reason: id.id,
        );
      }
      expect(once.sanitized(), once);
    });
  });

  group('Solver', () {
    test('artwork is square and content keeps the template gaps', () {
      final layout = MobilePlayerLayoutTemplates.current();
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 312,
        textHeights: const {
          MobilePlayerElementId.title: 30,
          MobilePlayerElementId.artist: 22,
        },
      );
      final art = geometry.rectOf(MobilePlayerElementId.artwork)!;
      expect(art.width, 312);
      expect(art.height, 312);
      expect(art.top, 0);
      expect(geometry.contentHeight, greaterThan(art.height));
      expect(
        geometry.trackRect!.left,
        geometry.rectOf(MobilePlayerElementId.track)!.left + 16,
      );
    });

    test('hidden artwork lifts the rest of the composition', () {
      final layout = MobilePlayerLayoutTemplates.current().withElement(
        MobilePlayerElementId.artwork,
        MobilePlayerLayoutTemplates.current()[MobilePlayerElementId.artwork]
            .copyWith(visible: false),
      );
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 312,
        textHeights: const {
          MobilePlayerElementId.title: 30,
          MobilePlayerElementId.artist: 22,
        },
      );
      expect(geometry.rectOf(MobilePlayerElementId.artwork), isNull);
      expect(geometry.rectOf(MobilePlayerElementId.title)!.top, 0);
    });

    test('growing two-line title pushes the artist down', () {
      final layout = MobilePlayerLayoutTemplates.current().withElement(
        MobilePlayerElementId.title,
        MobilePlayerLayoutTemplates.current()[MobilePlayerElementId.title]
            .copyWith(variant: PlayerElementVariants.titleTwoLines, h: 56),
      );
      final oneLine = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 312,
        textHeights: const {
          MobilePlayerElementId.title: 26,
          MobilePlayerElementId.artist: 22,
        },
      );
      final twoLines = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 312,
        textHeights: const {
          MobilePlayerElementId.title: 52,
          MobilePlayerElementId.artist: 22,
        },
      );
      expect(
        twoLines.rectOf(MobilePlayerElementId.artist)!.top,
        greaterThan(oneLine.rectOf(MobilePlayerElementId.artist)!.top),
      );
    });

    test('fixed text height ignores the measured height', () {
      final base = MobilePlayerLayoutTemplates.current();
      final layout = base.withElement(
        MobilePlayerElementId.artist,
        base[MobilePlayerElementId.artist].copyWith(autoHeight: false, h: 17),
      );
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 312,
        textHeights: const {
          MobilePlayerElementId.title: 26,
          MobilePlayerElementId.artist: 48,
        },
      );
      expect(geometry.rectOf(MobilePlayerElementId.artist)!.height, 17);
    });

    test('fractional geometry scales horizontally and keeps y in dp', () {
      final base = MobilePlayerLayoutTemplates.current();
      final layout = base
          .withElement(
            MobilePlayerElementId.artwork,
            base[MobilePlayerElementId.artwork].copyWith(visible: false),
          )
          .withElement(
            MobilePlayerElementId.title,
            base[MobilePlayerElementId.title].copyWith(x: 0.25, w: 0.5, y: 123),
          );
      final narrow = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 300,
        textHeights: const {
          MobilePlayerElementId.title: 30,
          MobilePlayerElementId.artist: 22,
        },
        normalizeTop: false,
      );
      final wide = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 400,
        textHeights: const {
          MobilePlayerElementId.title: 30,
          MobilePlayerElementId.artist: 22,
        },
        normalizeTop: false,
      );
      expect(narrow.rectOf(MobilePlayerElementId.title)!.left, 75);
      expect(narrow.rectOf(MobilePlayerElementId.title)!.width, 150);
      expect(wide.rectOf(MobilePlayerElementId.title)!.left, 100);
      expect(wide.rectOf(MobilePlayerElementId.title)!.width, 200);
      expect(narrow.rectOf(MobilePlayerElementId.title)!.top, 123);
      expect(wide.rectOf(MobilePlayerElementId.title)!.top, 123);
    });

    test('minimum touch widths are enforced', () {
      final base = MobilePlayerLayoutTemplates.current();
      final layout = base.withElement(
        MobilePlayerElementId.next,
        base[MobilePlayerElementId.next].copyWith(w: 0.01, x: 0.5),
      );
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 312,
        textHeights: const {},
      );
      final next = geometry.rectOf(MobilePlayerElementId.next)!;
      expect(next.width, greaterThanOrEqualTo(48));
      expect(next.height, greaterThanOrEqualTo(48));
    });

    test('narrow mosaic keeps its own coordinates instead of reflowing', () {
      final layout = MobilePlayerLayoutTemplates.mosaic();
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 272,
        textHeights: const {
          MobilePlayerElementId.title: 26,
          MobilePlayerElementId.artist: 22,
          MobilePlayerElementId.elapsed: 15,
          MobilePlayerElementId.remaining: 15,
        },
      );
      final art = geometry.rectOf(MobilePlayerElementId.artwork)!;
      final title = geometry.rectOf(MobilePlayerElementId.title)!;
      final track = geometry.rectOf(MobilePlayerElementId.track)!;
      expect(art.width, 136);
      expect(title.left, greaterThanOrEqualTo(art.right - 0.5));
      expect(title.left, 136);
      expect(title.width, 136);
      expect(track.width, 136);
      expect(geometry.trackRect!.width, greaterThanOrEqualTo(112));
      expect(
        geometry.rectOf(MobilePlayerElementId.next)!.top,
        greaterThan(geometry.rectOf(MobilePlayerElementId.previous)!.top),
      );
    });

    test('mosaic arrows and tall capsule stay aligned under a grown cover', () {
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: MobilePlayerLayoutTemplates.mosaic(),
        contentWidth: 382,
      );
      final artwork = geometry.rectOf(MobilePlayerElementId.artwork)!;
      final previous = geometry.rectOf(MobilePlayerElementId.previous)!;
      final play = geometry.rectOf(MobilePlayerElementId.playPause)!;
      final next = geometry.rectOf(MobilePlayerElementId.next)!;

      expect(previous.top, greaterThanOrEqualTo(artwork.bottom));
      expect(next.top - previous.bottom, 8);
      expect(play.top, previous.top);
      expect(play.bottom, next.bottom);
    });

    test(
      'resolveOverlaps keeps the moved element and shifts its neighbour',
      () {
        final base = MobilePlayerLayoutTemplates.mosaic();
        final dragged = base.withElement(
          MobilePlayerElementId.title,
          base[MobilePlayerElementId.title].copyWith(
            x: 0.5,
            y: 48,
            w: 0.5,
            h: 32,
          ),
        );
        final resolved = MobilePlayerLayoutSolver.resolveOverlaps(
          layout: dragged,
          contentWidth: 312,
          textHeights: const {
            MobilePlayerElementId.title: 32,
            MobilePlayerElementId.artist: 24,
          },
          fixed: {MobilePlayerElementId.title},
        )!;
        expect(
          resolved[MobilePlayerElementId.title],
          dragged[MobilePlayerElementId.title],
        );
        expect(
          resolved[MobilePlayerElementId.artist].y,
          greaterThanOrEqualTo(80),
        );
      },
    );

    test('resolveOverlaps tolerates a fixed marker without geometry', () {
      final resolved = MobilePlayerLayoutSolver.resolveOverlaps(
        layout: MobilePlayerLayoutTemplates.current().withElement(
          MobilePlayerElementId.marker,
          MobilePlayerLayoutTemplates.current()[MobilePlayerElementId.marker]
              .copyWith(variant: PlayerElementVariants.markerRing),
        ),
        contentWidth: 400,
        fixed: {MobilePlayerElementId.marker},
      );
      expect(resolved, isNotNull);
      expect(
        resolved![MobilePlayerElementId.marker].variant,
        PlayerElementVariants.markerRing,
      );
    });

    test('compact height caps artwork and keeps transport on screen', () {
      final layout = MobilePlayerLayoutTemplates.vertical();
      const maxHeight = 276.0;
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: layout,
        contentWidth: 480,
        textHeights: const {
          MobilePlayerElementId.title: 26,
          MobilePlayerElementId.artist: 22,
          MobilePlayerElementId.elapsed: 15,
          MobilePlayerElementId.remaining: 15,
        },
        maxContentHeight: maxHeight,
      );
      expect(geometry.artworkCapped, isTrue);
      expect(
        geometry.rectOf(MobilePlayerElementId.artwork)!.height,
        lessThan(480),
      );
      expect(
        geometry.rectOf(MobilePlayerElementId.playPause)!.bottom,
        lessThanOrEqualTo(maxHeight + 0.5),
      );
      expect(
        geometry.rectOf(MobilePlayerElementId.playPause)!.top,
        greaterThanOrEqualTo(
          geometry.rectOf(MobilePlayerElementId.artwork)!.bottom,
        ),
      );
    });

    test('compact height reserves measured text before placing transport', () {
      const maxHeight = 280.0;
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: MobilePlayerLayoutTemplates.vertical(),
        contentWidth: 480,
        textHeights: const {
          MobilePlayerElementId.title: 64,
          MobilePlayerElementId.artist: 48,
          MobilePlayerElementId.elapsed: 32,
          MobilePlayerElementId.remaining: 32,
        },
        maxContentHeight: maxHeight,
      );

      expect(geometry.artworkCapped, isTrue);
      final artist = geometry.rectOf(MobilePlayerElementId.artist)!;
      for (final id in [
        MobilePlayerElementId.previous,
        MobilePlayerElementId.playPause,
        MobilePlayerElementId.next,
      ]) {
        final button = geometry.rectOf(id)!;
        expect(button.top, greaterThanOrEqualTo(artist.bottom));
        expect(button.bottom, lessThanOrEqualTo(maxHeight));
        expect(button.height, greaterThanOrEqualTo(48));
      }
    });

    test('artwork is preserved when a custom transport must scroll', () {
      const play = MobilePlayerElementId.playPause;
      final vertical = MobilePlayerLayoutTemplates.vertical();
      final custom = vertical.withElement(
        play,
        vertical[play].copyWith(y: 720),
      );
      final geometry = MobilePlayerLayoutSolver.solve(
        layout: custom,
        contentWidth: 480,
        maxContentHeight: 280,
      );

      expect(geometry.artworkCapped, isFalse);
      expect(geometry.rectOf(MobilePlayerElementId.artwork)!.height, 480);
      expect(geometry.rectOf(play)!.top, 720);
    });
  });
}
