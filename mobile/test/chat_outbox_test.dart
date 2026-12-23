/// Outbox tests: persistence, ordering, retries, refusals, account isolation,
/// corrupt index, missing photo file, and reconnect/resume/backoff triggers.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/api/error_codes.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/domain/chat.dart';
import 'package:shiptrip/features/chat/chat_outbox.dart';
import 'package:shiptrip/features/chat/chat_source.dart';
import 'package:shiptrip/features/chat/chat_thread_controller.dart';

import 'support/chat_outbox_store.dart';
import 'support/photo_cache.dart';

ChatMessage _delivered(
  int id, {
  int matchId = 7,
  int senderId = 42,
  String body = '',
  String? clientMessageId,
}) => ChatMessage(
  id: id,
  matchId: matchId,
  senderId: senderId,
  body: body,
  clientMessageId: clientMessageId,
  createdAt: DateTime.utc(2026, 12, 22, 11, 20),
);

ApiException _offline() =>
    ApiException(kind: ApiFailureKind.offline, code: ApiErrorCode.unknown);

ApiException _serverError(int status) => ApiException(
  kind: ApiFailureKind.server,
  code: ApiErrorCode.unknown,
  statusCode: status,
);

ApiException _rateLimited() => ApiException(
  kind: ApiFailureKind.rateLimited,
  code: ApiErrorCode.unknown,
  statusCode: 429,
);

ApiException _badRequest(ApiErrorCode code) =>
    ApiException(kind: ApiFailureKind.validation, code: code, statusCode: 400);

Future<void> _eventually(bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('condition did not become true');
}

File _writeTempPhoto(Directory root, String name) {
  final file = File('${root.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(tinyPng);
  return file;
}

void main() {
  late Directory baseDir;

  setUp(() {
    baseDir = Directory.systemTemp.createTempSync('wassla_outbox_test_');
  });

  tearDown(() {
    if (baseDir.existsSync()) baseDir.deleteSync(recursive: true);
  });

  FileChatOutboxStore makeStore() =>
      FileChatOutboxStore(baseDirectory: () async => baseDir);

  test(
    'restart keeps the queue and photo file, then sends oldest first',
    () async {
      final sourcePhoto = _writeTempPhoto(baseDir, 'picked.png');
      final store = makeStore();
      var offline = true;
      final sent = <({String id, String body, bool hasPhoto})>[];

      final first = ChatOutbox(
        accountId: 42,
        store: store,
        initialBackoff: const Duration(hours: 1),
        sender:
            ({
              required conversationKey,
              required body,
              photoPath,
              photoFileName,
              required clientMessageId,
              dealId,
              cancelToken,
            }) async {
              if (offline) throw _offline();
              sent.add((
                id: clientMessageId,
                body: body,
                hasPhoto: photoPath != null && File(photoPath).existsSync(),
              ));
              return _delivered(
                sent.length,
                body: body,
                clientMessageId: clientMessageId,
              );
            },
      );
      await first.ready;

      final p1 = first.enqueue(
        conversationKey: 'match:7',
        body: 'first',
        sourcePhotoPath: sourcePhoto.path,
        photoWidth: 8,
        photoHeight: 8,
      );
      final p2 = first.enqueue(conversationKey: 'match:7', body: 'second');
      await _eventually(() => first.hasOfflineWaiting('match:7'));
      first.dispose();
      expect(sourcePhoto.existsSync(), isFalse, reason: 'moved, not copied');

      // Verify index and copied photo exist on disk.
      final accountDir = Directory(
        '${baseDir.path}${Platform.pathSeparator}chat_outbox'
        '${Platform.pathSeparator}42',
      );
      final indexFile = File(
        '${accountDir.path}${Platform.pathSeparator}index.json',
      );
      expect(indexFile.existsSync(), isTrue);
      expect(indexFile.readAsStringSync(), contains(p1.localId));
      expect(indexFile.readAsStringSync(), contains(p2.localId));

      // Restart with a fresh ChatOutbox over the same directory.
      offline = false;
      final restarted = ChatOutbox(
        accountId: 42,
        store: store,
        sender:
            ({
              required conversationKey,
              required body,
              photoPath,
              photoFileName,
              required clientMessageId,
              dealId,
              cancelToken,
            }) async {
              sent.add((
                id: clientMessageId,
                body: body,
                hasPhoto: photoPath != null && File(photoPath).existsSync(),
              ));
              return _delivered(
                sent.length,
                body: body,
                clientMessageId: clientMessageId,
              );
            },
      );
      addTearDown(restarted.dispose);
      await _eventually(() => sent.length == 2);

      expect(sent[0], (id: p1.localId, body: 'first', hasPhoto: true));
      expect(sent[1], (id: p2.localId, body: 'second', hasPhoto: false));
      await _eventually(() => restarted.allEntries.isEmpty);
    },
  );

  test('a message written while the queue is read follows it', () async {
    final store = _SlowStore();
    await store.save(42, [
      PendingChatMessage(
        conversationKey: 'match:7',
        localId: 'old',
        body: 'old',
        createdAt: DateTime.utc(2026, 12, 22),
      ),
    ]);
    final sent = <String>[];
    final outbox = ChatOutbox(
      accountId: 42,
      store: store,
      sender: _recordInto(sent),
    );
    addTearDown(outbox.dispose);

    outbox.enqueue(conversationKey: 'match:7', body: 'new');
    store.gate.complete();

    await _eventually(() => outbox.allEntries.isEmpty);
    expect(sent, ['old', 'new']);
    expect(await store.load(42), isEmpty);
  });

  test('a full disk still sends the message, once', () async {
    final sent = <String>[];
    final outbox = ChatOutbox(
      accountId: 42,
      store: _FullDiskStore(),
      sender: _recordInto(sent),
    );
    addTearDown(outbox.dispose);
    final refused = <ChatOutboxOutcome>[];
    outbox.outcomes
        .where((outcome) => outcome is ChatOutboxRefused)
        .listen(refused.add);

    outbox.enqueue(conversationKey: 'match:7', body: 'hello');
    await _eventually(() => outbox.allEntries.isEmpty);

    expect(sent, ['hello']);
    expect(refused, isEmpty);
  });

  test('member can keep writing while earlier messages wait', () async {
    final gate = Completer<void>();
    final sentBodies = <String>[];
    final outbox = ChatOutbox(
      accountId: 42,
      store: MemoryChatOutboxStore(),
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async {
            sentBodies.add(body);
            if (body == 'one') await gate.future;
            return _delivered(
              sentBodies.length,
              body: body,
              clientMessageId: clientMessageId,
            );
          },
    );
    final controller = ChatThreadController(
      source: _FakeChatSource(),
      accountId: 42,
      outbox: outbox,
      registerLive: (_) => () {},
      invalidateThreads: () {},
    );
    addTearDown(() {
      controller.dispose();
      outbox.dispose();
    });
    await controller.initialLoad;

    final s1 = controller.send('one');
    expect(controller.canAcceptSend('two'), isTrue);
    final s2 = controller.send('two');
    expect(controller.pendingMessages.map((m) => m.body), ['one', 'two']);

    // Sequential per conversation: 'two' waits until 'one' finishes.
    await _eventually(() => sentBodies.length == 1);
    expect(sentBodies, ['one']);

    gate.complete();
    expect(await s1, isNull);
    expect(await s2, isNull);
    expect(sentBodies, ['one', 'two']);
    expect(controller.pendingMessages, isEmpty);
  });

  test('lost answer drops pending copy when history echoes client id', () async {
    final seenClientIds = <String>[];
    final outbox = ChatOutbox(
      accountId: 42,
      store: makeStore(),
      initialBackoff: const Duration(hours: 1),
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async {
            seenClientIds.add(clientMessageId);
            throw TimeoutException('lost answer');
          },
    );
    final source = _FakeChatSource();
    final controller = ChatThreadController(
      source: source,
      accountId: 42,
      outbox: outbox,
      registerLive: (_) => () {},
      invalidateThreads: () {},
    );
    addTearDown(() {
      controller.dispose();
      outbox.dispose();
    });
    await controller.initialLoad;

    unawaited(controller.send('hello once'));
    await _eventually(() => seenClientIds.length == 1);
    final clientId = seenClientIds.single;
    expect(controller.pendingMessages, hasLength(1));
    expect(
      controller.hasOfflineWaiting,
      isFalse,
      reason: 'timeout is not a missing connection',
    );

    // Server actually stored it; history brings it back with the same client id.
    source.history.add(
      _delivered(10, body: 'hello once', clientMessageId: clientId),
    );
    await controller.reconcile();

    expect(controller.pendingMessages, isEmpty);
    expect(controller.messages.map((m) => m.id), [10]);
  });

  test('refused 4xx does not block messages after it', () async {
    final attempts = <String>[];
    final outbox = ChatOutbox(
      accountId: 42,
      store: makeStore(),
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async {
            attempts.add(body);
            if (body == 'bad') throw _badRequest(ApiErrorCode.chatPhotoInvalid);
            return _delivered(2, body: body, clientMessageId: clientMessageId);
          },
    );
    addTearDown(outbox.dispose);
    await outbox.ready;

    outbox.enqueue(conversationKey: 'match:7', body: 'bad');
    outbox.enqueue(conversationKey: 'match:7', body: 'good');

    await _eventually(() => attempts.length == 2);
    expect(attempts, ['bad', 'good']);
    final remaining = outbox.pendingFor('match:7');
    expect(remaining, hasLength(1));
    expect(remaining.single.body, 'bad');
    expect(remaining.single.state, PendingMessageState.refused);
  });

  test('deleting the message being sent lets the next one go', () async {
    final sent = <String>[];
    final started = Completer<void>();
    final outbox = ChatOutbox(
      accountId: 42,
      store: makeStore(),
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async {
            if (body == 'oops') {
              started.complete();
              throw await cancelToken!.whenCancel;
            }
            sent.add(body);
            return _delivered(2, body: body, clientMessageId: clientMessageId);
          },
    );
    addTearDown(outbox.dispose);
    await outbox.ready;

    final oops = outbox.enqueue(conversationKey: 'match:7', body: 'oops');
    outbox.enqueue(conversationKey: 'match:7', body: 'next');
    await started.future;
    await outbox.delete(oops.localId);

    await _eventually(() => sent.isNotEmpty);
    expect(sent, ['next']);
    await _eventually(() => outbox.allEntries.isEmpty);
  });

  test(
    'sign-out stops sending immediately and deletes the account folder',
    () async {
      final sourcePhoto = _writeTempPhoto(baseDir, 'secret.png');
      final sendStarted = Completer<void>();
      final sendGate = Completer<void>();
      var cancelled = false;
      final store = makeStore();

      final outbox = ChatOutbox(
        accountId: 42,
        store: store,
        sender:
            ({
              required conversationKey,
              required body,
              photoPath,
              photoFileName,
              required clientMessageId,
              dealId,
              cancelToken,
            }) async {
              cancelToken?.whenCancel.then((_) => cancelled = true);
              sendStarted.complete();
              await sendGate.future;
              return _delivered(
                1,
                body: body,
                clientMessageId: clientMessageId,
              );
            },
      );
      addTearDown(outbox.dispose);
      await outbox.ready;

      outbox.enqueue(
        conversationKey: 'match:7',
        body: 'private message',
        sourcePhotoPath: sourcePhoto.path,
      );
      await sendStarted.future;

      final accountDir = Directory(
        '${baseDir.path}${Platform.pathSeparator}chat_outbox'
        '${Platform.pathSeparator}42',
      );
      expect(accountDir.existsSync(), isTrue);

      await outbox.clearOnSignOut();
      sendGate.complete();

      expect(cancelled, isTrue);
      expect(outbox.allEntries, isEmpty);
      expect(accountDir.existsSync(), isFalse);
    },
  );

  test('another account never sees or sends the first account queue', () async {
    final store = makeStore();
    final outboxA = ChatOutbox(
      accountId: 42,
      store: store,
      initialBackoff: const Duration(hours: 1),
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async => throw _offline(),
    );
    await outboxA.ready;
    outboxA.enqueue(conversationKey: 'match:7', body: 'A only');
    await _eventually(() => outboxA.hasOfflineWaiting('match:7'));
    outboxA.dispose();

    final sentForB = <String>[];
    final outboxB = ChatOutbox(
      accountId: 99,
      store: store,
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async {
            sentForB.add(body);
            return _delivered(1, senderId: 99, body: body);
          },
    );
    addTearDown(outboxB.dispose);
    await outboxB.ready;

    expect(outboxB.allEntries, isEmpty);
    expect(sentForB, isEmpty);
  });

  test('missing photo file refuses only that message and keeps going', () async {
    final store = makeStore();
    final indexDir = Directory(
      '${baseDir.path}${Platform.pathSeparator}chat_outbox'
      '${Platform.pathSeparator}42',
    )..createSync(recursive: true);
    File(
      '${indexDir.path}${Platform.pathSeparator}index.json',
    ).writeAsStringSync(
      '['
      '{"conversation_key":"match:7","local_id":"missing-1","body":"lost photo",'
      '"photo_file_name":"gone.jpg","photo_width":100,"photo_height":100,'
      '"created_at":"2026-12-22T10:00:00Z","state":"waiting"},'
      '{"conversation_key":"match:7","local_id":"ok-2","body":"still goes",'
      '"photo_file_name":null,"photo_width":null,"photo_height":null,'
      '"created_at":"2026-12-22T10:01:00Z","state":"waiting"}'
      ']',
    );

    final sent = <String>[];
    final outbox = ChatOutbox(
      accountId: 42,
      store: store,
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async {
            sent.add(body);
            return _delivered(2, body: body, clientMessageId: clientMessageId);
          },
    );
    addTearDown(outbox.dispose);

    await _eventually(() => sent.length == 1);
    expect(sent, ['still goes']);
    final refused = outbox.pendingFor('match:7').single;
    expect(refused.localId, 'missing-1');
    expect(refused.state, PendingMessageState.refused);
  });

  test('corrupt index is discarded without crashing', () async {
    final store = makeStore();
    final indexDir = Directory(
      '${baseDir.path}${Platform.pathSeparator}chat_outbox'
      '${Platform.pathSeparator}42',
    )..createSync(recursive: true);
    final indexFile = File(
      '${indexDir.path}${Platform.pathSeparator}index.json',
    )..writeAsStringSync('{not valid json!!!');

    final loaded = await store.load(42);
    expect(loaded, isEmpty);
    expect(indexFile.existsSync(), isFalse);
  });

  test(
    'retries on socket reconnect, app resume, and 429/5xx without offline flag',
    () async {
      final live = LiveUpdates()..bindAccount(42);
      var attempt = 0;
      final outbox = ChatOutbox(
        accountId: 42,
        store: makeStore(),
        initialBackoff: const Duration(hours: 1),
        sender:
            ({
              required conversationKey,
              required body,
              photoPath,
              photoFileName,
              required clientMessageId,
              dealId,
              cancelToken,
            }) async {
              attempt++;
              if (attempt == 1) throw _rateLimited();
              if (attempt == 2) throw _serverError(502);
              if (attempt == 3) throw _offline();
              return _delivered(
                1,
                body: body,
                clientMessageId: clientMessageId,
              );
            },
      );
      final unsubscribe = live.registerReconnect(outbox.triggerRetry);
      addTearDown(() {
        unsubscribe();
        outbox.dispose();
        live.dispose();
      });
      await outbox.ready;

      outbox.enqueue(conversationKey: 'match:7', body: 'flaky');
      await _eventually(() => attempt == 1);
      expect(outbox.hasOfflineWaiting('match:7'), isFalse);

      // Socket reconnect triggers attempt 2 (502 -> still waiting, not offline).
      live.reconcileScope(const []);
      await _eventually(() => attempt == 2);
      expect(outbox.hasOfflineWaiting('match:7'), isFalse);

      // App resume triggers attempt 3 (offline -> offline banner flag ON).
      outbox.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await _eventually(() => attempt == 3);
      expect(outbox.hasOfflineWaiting('match:7'), isTrue);

      // Reconnect succeeds -> delivered and offline flag cleared.
      live.reconcileScope(const []);
      await _eventually(() => outbox.allEntries.isEmpty);
      expect(attempt, 4);
      expect(outbox.hasOfflineWaiting('match:7'), isFalse);
    },
  );

  test('growing backoff retries automatically while the app is open', () async {
    var attempts = 0;
    final outbox = ChatOutbox(
      accountId: 42,
      store: MemoryChatOutboxStore(),
      initialBackoff: const Duration(milliseconds: 20),
      maxBackoff: const Duration(milliseconds: 80),
      sender:
          ({
            required conversationKey,
            required body,
            photoPath,
            photoFileName,
            required clientMessageId,
            dealId,
            cancelToken,
          }) async {
            attempts++;
            if (attempts < 3) throw _offline();
            return _delivered(1, body: body, clientMessageId: clientMessageId);
          },
    );
    addTearDown(outbox.dispose);
    await outbox.ready;

    outbox.enqueue(conversationKey: 'match:7', body: 'auto');
    await _eventually(() => attempts == 3 && outbox.allEntries.isEmpty);
    expect(attempts, 3);
  });
}

ChatOutboxSender _recordInto(List<String> sent) =>
    ({
      required conversationKey,
      required body,
      photoPath,
      photoFileName,
      required clientMessageId,
      dealId,
      cancelToken,
    }) async {
      sent.add(body);
      return _delivered(sent.length, body: body);
    };

class _SlowStore extends MemoryChatOutboxStore {
  final gate = Completer<void>();

  @override
  Future<List<PendingChatMessage>> load(int accountId) async {
    await gate.future;
    return super.load(accountId);
  }
}

class _FullDiskStore extends MemoryChatOutboxStore {
  @override
  Future<void> save(int accountId, List<PendingChatMessage> entries) async =>
      throw const FileSystemException('No space left on device');
}

class _FakeChatSource implements ChatSource {
  final List<ChatMessage> history = [];

  @override
  String get conversationKey => 'match:7';

  @override
  bool acceptsMessage(ChatMessage message) =>
      message.id > 0 && message.matchId == 7;

  @override
  Future<ChatEligibility> eligibility({CancelToken? cancelToken}) async =>
      const ChatEligibility(
        eligible: true,
        reason: ChatBlockReason.ok,
        matchId: 7,
      );

  @override
  Future<ChatMessagePage> messages({
    int page = 1,
    int pageSize = 50,
    bool latest = false,
    int? afterId,
    int? beforeId,
    CancelToken? cancelToken,
  }) async {
    final rows = afterId == null
        ? history
        : history.where((m) => m.id > afterId).toList();
    return ChatMessagePage(
      count: rows.length,
      messages: rows,
      hasMore: false,
      latestId: rows.isEmpty ? null : rows.last.id,
    );
  }

  @override
  Future<ChatMessage> send({
    required String body,
    String? photoPath,
    String? photoFileName,
    String? clientMessageId,
    int? dealId,
    CancelToken? cancelToken,
  }) => throw UnimplementedError('handled by ChatOutbox');

  @override
  bool isOwnMessage(ChatMessage message, int? accountId) =>
      accountId != null && message.senderId == accountId;
}
