import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/mobile_player/player_layout.dart';
import 'package:player/core/mobile_player/player_layout_library.dart';
import 'package:player/core/mobile_player/player_layout_solver.dart';
import 'package:player/core/player_conversions.dart';
import 'package:player/models/track.dart';

void main() {
  test('generate seed backup', () {
    final layout = MobilePlayerLayoutTemplates.vertical();
    final library = MobilePlayerLayoutLibrary(
      configs: [
        initialLayoutConfig(),
        MobilePlayerLayoutConfig(
          id: 'seed_vertical',
          name: 'Seed vertical',
          layout: layout,
        ),
      ],
      activeId: 'seed_vertical',
    );

    final track = Track(
      id: 'seed-track',
      sourceId: 'local',
      title: 'Seed track',
      artist: 'Seed artist',
      duration: const Duration(minutes: 3, seconds: 20),
    );

    final backup = <String, dynamic>{
      'format': 'player_full_backup',
      'version': 2,
      'exported_at_ms': DateTime.now().millisecondsSinceEpoch,
      'playlists': const <Object>[],
      'playlist_tracks': const <Object>[],
      'playlist_covers': const <Object>[],
      'listen_history': const <Object>[],
      'search_history': const <Object>[],
      'settings': [
        {'key': MobilePlayerLayoutLibrary.storageKey, 'value': library.encode()},
      ],
      'playback_state': [
        {
          'id': 1,
          'queue_json': jsonEncode([PlayerConversions.trackToRow(track)]),
          'current_index': 0,
          'position_ms': 0,
          'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
        },
      ],
    };

    const dir = r'C:\Users\Антон\AppData\Local\Temp\opencode\player-seed';
    Directory(dir).createSync(recursive: true);
    File('$dir/player_full_backup_seed.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(backup));

    final geometry = MobilePlayerLayoutSolver.solve(
      layout: layout,
      contentWidth: 378.67,
    );
    // ignore: avoid_print
    print('contentHeight=${geometry.contentHeight}');
    for (final id in MobilePlayerElementId.values) {
      final rect = geometry.rectOf(id);
      if (rect != null) {
        // ignore: avoid_print
        print('${id.id}: ${rect.top.toStringAsFixed(1)}..'
            '${rect.bottom.toStringAsFixed(1)}');
      }
    }
  });
}
