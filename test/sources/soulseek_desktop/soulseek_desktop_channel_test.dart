// DesktopSoulseekChannel на фейковом мосте: состояние соединения,
// переподключение по образцу slskd, вход с другого устройства, ленивое
// подключение сохранёнными учётными данными, потоковые результаты поиска.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/core/soulseek_credentials.dart';
import 'package:player/sources/soulseek_desktop/soulseek_desktop_channel.dart';
import 'package:player/sources/soulseek_desktop/soulseek_desktop_store.dart';
import 'package:player/sources/soulseek_models.dart';

import 'fake_bridge.dart';

void main() {
  late Directory tmp;
  late FakeBridge bridge;
  late DesktopSoulseekChannel channel;
  late List<SoulseekConnectionEvent> connection;
  ({String username, String password})? saved;
  var connectFailures = <SoulseekException>[];

  String connected(String user) =>
      jsonEncode({'username': user, 'state': 'Connected, LoggedIn'});

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('slsk_ch_');
    saved = null;
    connectFailures = [];
    bridge = FakeBridge(
      handler: (method, payload) async {
        switch (method) {
          case 'connect':
            if (connectFailures.isNotEmpty) throw connectFailures.removeAt(0);
            return connected(
              (jsonDecode(payload) as Map)['username'] as String,
            );
          case 'search':
            return jsonEncode([
              {'resultId': 'r1', 'username': 'peer', 'filename': r'a\b.mp3'},
            ]);
        }
        return null;
      },
    );
    channel = DesktopSoulseekChannel(
      bridge: bridge,
      store: MemorySoulseekDesktopStore(),
      cacheDirectory: () async => tmp.path,
      credentials: () async => saved,
      reconnectDelay: (_) => const Duration(milliseconds: 10),
      retryDelay: (_) => Duration.zero,
    );
    connection = [];
    channel.connectionEvents.listen(connection.add);
  });

  tearDown(() async {
    await channel.dispose();
    await tmp.delete(recursive: true);
  });

  Future<void> settle([int ms = 20]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> connect() =>
      channel.connect(username: 'me', password: 'secret', listenPort: 50123);

  test('connect передаёт учётные данные и порт, состояние connected', () async {
    final info = await channel.connect(
      username: 'me',
      password: 'secret',
      listenPort: 50123,
    );
    expect(info.state, SoulseekConnectionState.connected);
    final payload = bridge.lastPayload('connect');
    expect(payload['username'], 'me');
    expect(payload['password'], 'secret');
    expect(payload['listenPort'], 50123);
    expect(
      await channel.getConnectionState(),
      SoulseekConnectionState.connected,
    );
    await settle(0);
    expect(connection.last.state, SoulseekConnectionState.connected);
  });

  test('обрыв соединения — reconnecting и переподключение', () async {
    await connect();
    bridge.emit({
      'eventType': 'disconnected',
      'state': 'Disconnected',
      'errorCode': 'ConnectionException',
      'message': 'Remote connection closed',
    });
    await settle(0);
    expect(channel.connectionState, SoulseekConnectionState.reconnecting);

    await settle(60);
    expect(bridge.methods.where((m) => m == 'connect'), hasLength(2));
    expect(channel.connectionState, SoulseekConnectionState.connected);
  });

  test(
    'переподключение повторяется с backoff, пока сеть не вернётся',
    () async {
      await connect();
      connectFailures = [
        const SoulseekException(
          'SoulseekClientException',
          'Failed to connect',
          retryable: true,
        ),
        const SoulseekException(
          'SoulseekClientException',
          'Failed to connect',
          retryable: true,
        ),
      ];
      bridge.emit({'eventType': 'disconnected', 'errorCode': 'IOException'});
      await settle(150);
      expect(bridge.methods.where((m) => m == 'connect'), hasLength(4));
      expect(channel.connectionState, SoulseekConnectionState.connected);
    },
  );

  test(
    'вход с другого устройства — без переподключения, с сообщением',
    () async {
      await connect();
      bridge.emit({
        'eventType': 'disconnected',
        'errorCode': 'KickedFromServerException',
        'message': 'Kicked from server',
      });
      await settle(60);
      expect(bridge.methods.where((m) => m == 'connect'), hasLength(1));
      expect(channel.connectionState, SoulseekConnectionState.disconnected);
      expect(connection.last.message, DesktopSoulseekChannel.kickedMessage);
    },
  );

  test(
    'неверный пароль при переподключении — failed, попытки прекращаются',
    () async {
      await connect();
      connectFailures = [
        const SoulseekException('LoginRejectedException', 'INVALIDPASS'),
      ];
      bridge.emit({'eventType': 'disconnected', 'errorCode': 'IOException'});
      await settle(80);
      expect(bridge.methods.where((m) => m == 'connect'), hasLength(2));
      expect(channel.connectionState, SoulseekConnectionState.failed);
    },
  );

  test('ручное отключение: загрузки на паузу, без переподключения', () async {
    await connect();
    await channel.startDownload(
      downloadId: 'dl_k',
      peerUsername: 'peer',
      remoteFilename: 'x.mp3',
      sizeBytes: 10,
      cacheKey: 'k',
      fileExtension: 'mp3',
    );
    await settle();

    await channel.disconnect();
    bridge.emit({
      'eventType': 'disconnected',
      'errorCode': 'ObjectDisposedException',
    });
    await settle(60);

    expect(
      bridge.methods,
      containsAllInOrder(['cancelTransfer', 'disconnect']),
    );
    expect(
      (await channel.getTransfer('dl_k'))!.state,
      SoulseekTransferState.paused,
    );
    expect(bridge.methods.where((m) => m == 'connect'), hasLength(1));
    expect(channel.connectionState, SoulseekConnectionState.disconnected);
  });

  test(
    'поиск без соединения подключается сохранёнными учётными данными',
    () async {
      saved = (username: 'saved', password: 'pw');
      await channel.updateNativeSettings(listenPort: 40000);
      final results = await channel.search(requestId: 'q1', query: ' song ');

      expect(bridge.methods.toList(), ['connect', 'search']);
      expect(bridge.lastPayload('connect')['username'], 'saved');
      expect(bridge.lastPayload('connect')['listenPort'], 40000);
      expect(bridge.lastPayload('search')['query'], 'song');
      expect(results.single.filename, r'a\b.mp3');
    },
  );

  test('без сохранённых учётных данных поиск не подключается', () async {
    await channel.search(requestId: 'q1', query: 'song');
    expect(bridge.methods.toList(), ['search']);
  });

  test('после ручного отключения автоподключения нет', () async {
    saved = (username: 'saved', password: 'pw');
    await connect();
    await channel.disconnect();
    bridge.calls.clear();
    await channel.search(requestId: 'q1', query: 'song');
    expect(bridge.methods.toList(), ['search']);
  });

  test('searchProgress моста уходит в поток searchProgress', () async {
    final progress = channel.searchProgress.first;
    await channel.startService();
    bridge.emit({
      'eventType': 'searchProgress',
      'requestId': 'q1',
      'results': [
        {'resultId': 'r1', 'username': 'peer', 'filename': r'a\b.flac'},
      ],
    });
    final e = await progress.timeout(const Duration(seconds: 2));
    expect(e.requestId, 'q1');
    expect(e.results.single.filename, r'a\b.flac');
  });

  test('новый подписчик сразу получает текущее состояние соединения', () async {
    await connect();
    final first = await channel.connectionEvents.first;
    expect(first.state, SoulseekConnectionState.connected);
  });

  test('готовый файл из кэша не требует подключения', () async {
    saved = (username: 'saved', password: 'pw');
    final store = MemorySoulseekDesktopStore();
    final file = File('${tmp.path}${Platform.pathSeparator}k.mp3')
      ..writeAsBytesSync([1, 2]);
    await store.upsertCacheEntry(
      SoulseekCacheRow(
        cacheKey: 'k',
        localPath: file.path,
        sizeBytes: 2,
        complete: true,
        lastAccessAt: DateTime(2026),
        cachedAt: DateTime(2026),
      ),
    );
    final ch = DesktopSoulseekChannel(
      bridge: bridge,
      store: store,
      cacheDirectory: () async => tmp.path,
      credentials: () async => saved,
    );
    final result = await ch.startDownload(
      downloadId: 'dl_k',
      peerUsername: 'peer',
      remoteFilename: 'x.mp3',
      sizeBytes: 2,
      cacheKey: 'k',
    );
    expect(result.cacheHit, isTrue);
    expect(bridge.methods, isEmpty);
    await ch.dispose();
  });

  test('поздний автовход не подменяет уже выполненный ручной вход', () async {
    final credentialsGate = Completer<void>();
    final ch = DesktopSoulseekChannel(
      bridge: bridge,
      store: MemorySoulseekDesktopStore(),
      cacheDirectory: () async => tmp.path,
      credentials: () async {
        await credentialsGate.future;
        return (username: 'savedA', password: 'pwA');
      },
    );

    final search = ch.search(requestId: 'q1', query: 'song');
    await settle(10);

    final manual = await ch.connect(
      username: 'manualB',
      password: 'pwB',
      listenPort: 40000,
    );
    expect(manual.username, 'manualB');

    // Сохранённая пара A возвращается уже после ручного входа B.
    credentialsGate.complete();
    await search;

    final connects = bridge.calls.where((c) => c.$1 == 'connect').toList();
    expect(connects, hasLength(1));
    expect((jsonDecode(connects.single.$2) as Map)['username'], 'manualB');
    expect(ch.connectionState, SoulseekConnectionState.connected);
    await ch.dispose();
  });

  test('ручной вход с другой парой не получает успех автовхода', () async {
    final gate = Completer<void>();
    final local = FakeBridge(
      handler: (method, payload) async {
        switch (method) {
          case 'connect':
            final account = jsonDecode(payload) as Map;
            final username = account['username'] as String;
            if (username == 'savedA') await gate.future;
            return connected(username);
          case 'search':
            return jsonEncode([
              {'resultId': 'r1', 'username': 'peer', 'filename': r'a\b.mp3'},
            ]);
        }
        return null;
      },
    );
    final ch = DesktopSoulseekChannel(
      bridge: local,
      store: MemorySoulseekDesktopStore(),
      cacheDirectory: () async => tmp.path,
      credentials: () async => (username: 'savedA', password: 'pwA'),
    );

    final search = ch.search(requestId: 'q1', query: 'song');
    await settle(10);
    expect(local.calls.where((c) => c.$1 == 'connect'), hasLength(1));

    // A ещё не вернула ответ, пользователь входит парой B.
    final manual = await ch.connect(
      username: 'manualB',
      password: 'pwB',
      listenPort: 40000,
    );
    expect(manual.username, 'manualB');

    // Поздний успех A не должен записать её сессию поверх B.
    gate.complete();
    await search;
    await settle(10);

    final connects = local.calls.where((c) => c.$1 == 'connect').toList();
    expect(connects, hasLength(2));
    expect((jsonDecode(connects.last.$2) as Map)['username'], 'manualB');
    expect(ch.connectionState, SoulseekConnectionState.connected);
    await ch.dispose();
  });

  // Each native reply and call-start is gated separately: no timing assumption
  // about which login finishes first is needed for these ownership regressions.
  Future<({List<Completer<String?>> replies, List<Completer<void>> started})>
  gateConnects(int count) async {
    final replies = List.generate(count, (_) => Completer<String?>());
    final started = List.generate(count, (_) => Completer<void>());
    var index = 0;
    final original = bridge.handler;
    bridge.handler = (method, payload) {
      if (method != 'connect') return original(method, payload);
      final current = index++;
      started[current].complete();
      return replies[current].future;
    };
    return (replies: replies, started: started);
  }

  Future<Object> outcome(Future<Object?> future) => future.then<Object>(
    (value) => value ?? true,
    onError: (Object error) => error,
  );

  for (final oldFails in [false, true]) {
    test(
      'same pair after disconnect starts again (old fails: $oldFails)',
      () async {
        final gates = await gateConnects(2);
        final old = outcome(channel.connect(username: 'A', password: 'pw'));
        await gates.started[0].future;
        await channel.disconnect();
        final latest = channel.connect(username: 'A', password: 'pw');
        await gates.started[1].future;
        gates.replies[1].complete(connected('A'));
        await latest;
        if (oldFails) {
          gates.replies[0].completeError(
            const SoulseekException('OldFailure', 'old'),
          );
        } else {
          gates.replies[0].complete(connected('A'));
        }
        await old;
        expect(channel.connectionState, SoulseekConnectionState.connected);
        expect(bridge.methods.where((m) => m == 'connect'), hasLength(2));
      },
    );
  }

  for (final oldFirst in [false, true]) {
    for (final oldFails in [false, true]) {
      for (final latestFails in [false, true]) {
        test(
          'search follows latest: oldFirst=$oldFirst oldFails=$oldFails latestFails=$latestFails',
          () async {
            saved = (username: 'A', password: 'pw');
            final gates = await gateConnects(2);
            final search = outcome(
              channel.search(requestId: 'q', query: 'song'),
            );
            await gates.started[0].future;
            final latest = outcome(
              channel.connect(username: 'B', password: 'pw'),
            );
            await gates.started[1].future;
            void finishOld() {
              if (oldFails) {
                gates.replies[0].completeError(
                  const SoulseekException('ObjectDisposedException', 'old'),
                );
              } else {
                gates.replies[0].complete(connected('A'));
              }
            }

            void finishLatest() {
              if (latestFails) {
                gates.replies[1].completeError(
                  const SoulseekException('LoginRejectedException', 'latest'),
                );
              } else {
                gates.replies[1].complete(connected('B'));
              }
            }

            if (oldFirst) {
              finishOld();
              await settle(0);
              expect(bridge.methods, isNot(contains('search')));
              finishLatest();
            } else {
              finishLatest();
            }
            final result = await search;
            await latest;
            if (!oldFirst) finishOld();
            await settle(0);
            if (latestFails) {
              expect(
                result,
                isA<SoulseekException>().having(
                  (e) => e.message,
                  'message',
                  'latest',
                ),
              );
              expect(bridge.methods, isNot(contains('search')));
            } else {
              expect(result, isA<List<SoulseekSearchResult>>());
              expect(bridge.methods.where((m) => m == 'search'), hasLength(1));
            }
          },
        );
      }
    }
  }

  test(
    'search follows a third attempt without waiting obsolete native replies',
    () async {
      saved = (username: 'A', password: 'pw');
      final gates = await gateConnects(3);
      final search = channel.search(requestId: 'q', query: 'song');
      await gates.started[0].future;
      final second = outcome(channel.connect(username: 'B', password: 'pw'));
      await gates.started[1].future;
      final third = channel.connect(username: 'C', password: 'pw');
      await gates.started[2].future;
      gates.replies[2].complete(connected('C'));
      await third;
      await search;
      gates.replies[1].completeError(
        const SoulseekException('OldFailure', 'B'),
      );
      gates.replies[0].complete(connected('A'));
      await second;
      await settle(0);
      expect(channel.connectionState, SoulseekConnectionState.connected);
    },
  );

  test('late disconnect reply cannot replace newer connected state', () async {
    await connect();
    final started = Completer<void>();
    final reply = Completer<String?>();
    final original = bridge.handler;
    bridge.handler = (method, payload) {
      if (method != 'disconnect') return original(method, payload);
      started.complete();
      return reply.future;
    };
    final disconnect = channel.disconnect();
    await started.future;
    await channel.connect(username: 'B', password: 'pw');
    reply.complete();
    await disconnect;
    expect(channel.connectionState, SoulseekConnectionState.connected);
  });

  test('disconnect delayed by pauseAll never disconnects replacement', () async {
    await connect();
    final transferStarted = Completer<void>();
    final cancelStarted = Completer<void>();
    final cancelReply = Completer<String?>();
    final original = bridge.handler;
    bridge.handler = (method, payload) {
      if (method == 'startDownload') transferStarted.complete();
      if (method == 'cancelTransfer') {
        cancelStarted.complete();
        return cancelReply.future;
      }
      return original(method, payload);
    };
    try {
      await channel.startDownload(
        downloadId: 'dl',
        peerUsername: 'peer',
        remoteFilename: 'x.mp3',
        sizeBytes: 10,
        cacheKey: 'key',
      );
      // The manager checkpoints its part file asynchronously before calling
      // startDownload. A zero-duration delay does not guarantee an active attempt.
      await transferStarted.future.timeout(const Duration(seconds: 2));
      final disconnect = channel.disconnect();
      await cancelStarted.future.timeout(const Duration(seconds: 2));
      await channel.connect(username: 'B', password: 'pw');
      cancelReply.complete();
      await disconnect.timeout(const Duration(seconds: 2));
      expect(bridge.methods, isNot(contains('disconnect')));
      expect(channel.connectionState, SoulseekConnectionState.connected);
    } finally {
      if (!cancelReply.isCompleted) cancelReply.complete();
    }
  });

  for (final oldError in [null, 'IOException', 'LoginRejectedException']) {
    test(
      'obsolete watchdog cannot clear newer timer/session ($oldError)',
      () async {
        await connect();
        final gates = await gateConnects(4);
        bridge.emit({'eventType': 'disconnected', 'errorCode': 'IOException'});
        await gates.started[0].future;
        final manual = channel.connect(username: 'B', password: 'pw');
        await gates.started[1].future;
        gates.replies[1].complete(connected('B'));
        await manual;
        bridge.emit({'eventType': 'disconnected', 'errorCode': 'IOException'});
        await gates.started[2].future;
        if (oldError == null) {
          gates.replies[0].complete(connected('me'));
        } else {
          gates.replies[0].completeError(SoulseekException(oldError, 'old'));
        }
        await settle(0);
        expect(channel.connectionState, SoulseekConnectionState.connecting);
        gates.replies[2].completeError(
          const SoulseekException('IOException', 'new'),
        );
        await gates.started[3].future;
        expect(bridge.lastPayload('connect')['username'], 'B');
        gates.replies[3].complete(connected('B'));
        await settle(0);
        expect(channel.connectionState, SoulseekConnectionState.connected);
      },
    );
  }

  for (final shutdown in [false, true]) {
    test('closing invalidates a delayed login (shutdown=$shutdown)', () async {
      final gates = await gateConnects(1);
      final pending = channel.connect(username: 'A', password: 'pw');
      await gates.started[0].future;
      if (shutdown) {
        await channel.shutdown();
      } else {
        await channel.dispose();
      }
      gates.replies[0].complete(connected('A'));
      await pending;
      expect(channel.connectionState, isNot(SoulseekConnectionState.connected));
    });
  }

  test(
    'concurrent same-pair callers share only the current native attempt',
    () async {
      final gates = await gateConnects(1);
      final first = channel.connect(username: 'A', password: 'pw');
      final second = channel.connect(username: 'A', password: 'pw');
      await gates.started[0].future;
      gates.replies[0].complete(connected('A'));
      expect((await first).username, 'A');
      expect((await second).username, 'A');
      expect(bridge.methods.where((m) => m == 'connect'), hasLength(1));
    },
  );

  test(
    'directory caller follows replacement and disconnect releases search waiter',
    () async {
      saved = (username: 'A', password: 'pw');
      final gates = await gateConnects(3);
      final directory = channel.getDirectoryContents(
        username: 'peer',
        directory: 'music',
      );
      await gates.started[0].future;
      final manual = channel.connect(username: 'B', password: 'pw');
      await gates.started[1].future;
      gates.replies[1].complete(connected('B'));
      await manual;
      await directory;
      expect(bridge.methods, contains('getDirectoryContents'));
      final third = outcome(channel.connect(username: 'C', password: 'pw'));
      await gates.started[2].future;
      final search = channel.search(requestId: 'q', query: 'song');
      await channel.disconnect();
      await search;
      gates.replies[0].complete(connected('A'));
      gates.replies[2].completeError(
        const SoulseekException('OldFailure', 'C'),
      );
      await third;
      expect(channel.connectionState, SoulseekConnectionState.disconnected);
    },
  );

  for (final lateRead in ['success', 'failure', 'null']) {
    test(
      'manual login releases search before secure storage returns $lateRead',
      () async {
        final readStarted = Completer<void>();
        final credentials = Completer<({String username, String password})?>();
        final candidate = DesktopSoulseekChannel(
          bridge: bridge,
          store: MemorySoulseekDesktopStore(),
          cacheDirectory: () async => tmp.path,
          credentials: () {
            readStarted.complete();
            return credentials.future;
          },
        );
        try {
          final search = candidate.search(requestId: 'storage', query: 'music');
          await readStarted.future.timeout(const Duration(seconds: 2));
          await candidate.connect(username: 'manual', password: 'pass');
          // Complete the whole search while storage is still blocked.
          await search.timeout(const Duration(seconds: 2));
          expect(credentials.isCompleted, isFalse);
          if (lateRead == 'failure') {
            credentials.completeError(StateError('obsolete storage failure'));
          } else {
            credentials.complete(
              lateRead == 'success'
                  ? (username: 'old', password: 'pass')
                  : null,
            );
          }
          await settle(0);
          expect(
            bridge.methods.where((method) => method == 'connect'),
            hasLength(1),
          );
          expect(candidate.connectionState, SoulseekConnectionState.connected);
        } finally {
          if (!credentials.isCompleted) credentials.complete(null);
          await candidate.dispose();
        }
      },
    );
  }

  test('current secure storage failure remains visible', () async {
    final candidate = DesktopSoulseekChannel(
      bridge: bridge,
      store: MemorySoulseekDesktopStore(),
      cacheDirectory: () async => tmp.path,
      credentials: () => throw StateError('current storage failure'),
    );
    try {
      await expectLater(
        candidate.search(requestId: 'storage', query: 'music'),
        throwsA(isA<StateError>()),
      );
      expect(bridge.methods, isEmpty);
    } finally {
      await candidate.dispose();
    }
  });

  for (final storageFails in [false, true]) {
    test(
      'new account intent invalidates pending credential snapshot (failure=$storageFails)',
      () async {
        final started = Completer<void>();
        final credentials = Completer<({String username, String password})?>();
        final candidate = DesktopSoulseekChannel(
          bridge: bridge,
          store: MemorySoulseekDesktopStore(),
          cacheDirectory: () async => tmp.path,
          credentials: () {
            started.complete();
            return credentials.future;
          },
        );
        try {
          final search = candidate.search(
            requestId: 'old-account',
            query: 'music',
          );
          await started.future.timeout(const Duration(seconds: 2));
          SoulseekCredentials.beginAccountIntent();
          if (storageFails) {
            credentials.completeError(StateError('obsolete account read'));
          } else {
            credentials.complete((username: 'old', password: 'pass'));
          }
          await search.timeout(const Duration(seconds: 2));
          expect(bridge.methods, isNot(contains('connect')));
          expect(bridge.methods, contains('search'));
        } finally {
          if (!credentials.isCompleted) credentials.complete(null);
          await candidate.dispose();
        }
      },
    );
  }

  test(
    'account changes preserve reconnect of the established in-memory session',
    () async {
      await connect();
      final gates = await gateConnects(1);
      SoulseekCredentials.beginAccountIntent();
      bridge.emit({'eventType': 'disconnected', 'errorCode': 'IOException'});
      await gates.started.single.future.timeout(const Duration(seconds: 2));
      expect(bridge.lastPayload('connect')['username'], 'me');
      gates.replies.single.complete(connected('me'));
      await settle(0);
      expect(channel.connectionState, SoulseekConnectionState.connected);
    },
  );
}
