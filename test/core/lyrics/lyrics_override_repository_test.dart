import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/database/app_database.dart';
import 'package:player/core/lyrics/lyrics_draft.dart';
import 'package:player/core/lyrics/lyrics_override_repository.dart';

import '../../setup/test_harness.dart';

const _globalId = 'youtube:abc123';

LyricsDraft _draft(String text) {
  return LyricsDraft(
    lines: <LyricsDraftLine>[
      LyricsDraftLine(
        id: 'l1',
        text: text,
        time: const Duration(milliseconds: 4500),
      ),
    ],
  );
}

void main() {
  TestHarness.ensureInitialized();

  setUp(() async {
    await TestHarness.setUpDb();
    LyricsOverrideRepository.instance.resetForTesting();
  });

  tearDown(() async {
    LyricsOverrideRepository.instance.resetForTesting();
    await TestHarness.tearDownDb();
  });

  test('save пишет settings и load возвращает драфт', () async {
    final repo = LyricsOverrideRepository.instance;
    await repo.save(_globalId, _draft('Edited line'));

    expect(repo.hasOverride(_globalId), isTrue);
    final loaded = await repo.load(_globalId);
    expect(loaded, isNotNull);
    expect(loaded!.lines.single.text, 'Edited line');
    expect(loaded.lines.single.time, const Duration(milliseconds: 4500));

    final raw = await AppDatabase.instance.getSetting(
      '${LyricsOverrideRepository.keyPrefix}$_globalId',
    );
    expect(raw, isNotNull);
    expect(raw, contains('Edited line'));
  });

  test('reset удаляет override и возвращает старый драфт', () async {
    final repo = LyricsOverrideRepository.instance;
    await repo.save(_globalId, _draft('Edited line'));

    final removed = await repo.reset(_globalId);

    expect(removed, isNotNull);
    expect(removed!.lines.single.text, 'Edited line');
    expect(repo.hasOverride(_globalId), isFalse);
    expect(await repo.load(_globalId), isNull);
    expect(
      await AppDatabase.instance.getSetting(
        '${LyricsOverrideRepository.keyPrefix}$_globalId',
      ),
      isNull,
    );
  });

  test('changes эмитит save и reset', () async {
    final repo = LyricsOverrideRepository.instance;
    final events = <String>[];
    final sub = repo.changes.listen(events.add);
    addTearDown(sub.cancel);

    await repo.save(_globalId, _draft('Edited line'));
    await repo.reset(_globalId);
    await Future<void>.delayed(Duration.zero);

    expect(events, <String>[_globalId, _globalId]);
  });

  test('битая запись в settings игнорируется', () async {
    await AppDatabase.instance.setSetting(
      '${LyricsOverrideRepository.keyPrefix}$_globalId',
      '{broken json',
    );
    final repo = LyricsOverrideRepository.instance;

    await repo.ensureLoaded();

    expect(repo.hasOverride(_globalId), isFalse);
    expect(await repo.load(_globalId), isNull);
  });

  test('reload подхватывает изменения, записанные напрямую в БД', () async {
    final repo = LyricsOverrideRepository.instance;
    await repo.ensureLoaded();

    final draft = LyricsDraft(
      lines: <LyricsDraftLine>[
        const LyricsDraftLine(id: 'l1', text: 'From backup'),
      ],
    );
    await AppDatabase.instance.setSetting(
      '${LyricsOverrideRepository.keyPrefix}$_globalId',
      jsonEncode(draft.toJson()),
    );

    final events = <String>[];
    final sub = repo.changes.listen(events.add);
    addTearDown(sub.cancel);

    await repo.reload();

    expect(repo.hasOverride(_globalId), isTrue);
    expect((await repo.load(_globalId))!.lines.single.text, 'From backup');
    expect(events, contains(_globalId));
  });

  test('save с пустым драфтом бросает ArgumentError', () async {
    expect(
      LyricsOverrideRepository.instance.save(_globalId, LyricsDraft.empty()),
      throwsArgumentError,
    );
  });
}
