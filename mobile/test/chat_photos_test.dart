/// Widget tests for chat photos, preview, viewer, expired links, report on
/// photo, chat list indicator, offline line, PickGuard multi-image, and Arabic
/// RTL layout at 360 px.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/core/media/avatar_cache.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/domain/chat.dart';
import 'package:shiptrip/features/chat/chat_bubbles.dart';
import 'package:shiptrip/features/chat/chat_list_screen.dart';
import 'package:shiptrip/features/chat/chat_outbox.dart';
import 'package:shiptrip/features/chat/chat_photo.dart';
import 'package:shiptrip/features/chat/chat_thread_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/chat_outbox_store.dart';
import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/photo_cache.dart';

Map<String, dynamic> _thread({
  String? lastMessage,
  bool lastMessageHasPhoto = false,
  bool lastMessageRemoved = false,
}) => {
  'match_id': 7,
  'deal_id': 3,
  'counterparty_id': 99,
  'counterparty_name': 'Karim',
  'counterparty_photo': null,
  'route': 'Paris - Algiers',
  'status': 'accepted',
  'can_send': true,
  'unread_count': 0,
  'last_message': lastMessage,
  'last_message_has_photo': lastMessageHasPhoto,
  'last_message_removed': lastMessageRemoved,
};

Map<String, dynamic> _message(
  int id, {
  int senderId = 99,
  String body = '',
  Map<String, dynamic>? photo,
  bool photoExpired = false,
}) => {
  'id': id,
  'match_id': 7,
  'sender_id': senderId,
  'body': body,
  'photo': photo,
  'photo_expired': photoExpired,
  'removed': false,
  'created_at': '2026-12-22T11:20:00Z',
  'read_at': null,
};

FakeBackend _backend({
  List<Map<String, dynamic>>? messages,
  List<Map<String, dynamic>>? threads,
}) {
  final list = messages ?? <Map<String, dynamic>>[];
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/chat/threads', FakeResponse(200, threads ?? [_thread()]))
    ..on(
      'GET',
      '/api/matches/7/chat-eligibility',
      const FakeResponse(200, {
        'eligible': true,
        'reason': 'ok',
        'match_id': 7,
        'blocked_by_me': false,
      }),
    )
    ..on(
      'GET',
      '/api/matches/7/chat/messages',
      FakeResponse(200, {
        'count': list.length,
        'results': list,
        'has_more': false,
        'next': null,
        'oldest_id': list.isEmpty ? null : list.first['id'],
        'latest_id': list.isEmpty ? null : list.last['id'],
      }),
    );
}

File _makeTempPhoto(Directory dir, String name) {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(tinyPng);
  return file;
}

void main() {
  late Directory tempDir;

  setUp(() {
    imageCache.clear();
    tempDir = Directory.systemTemp.createTempSync('wassla_chat_photos_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test(
    'PickGuard.pickImages enforces ownership and deletes tainted files',
    () async {
      final picks = FakePendingPickStore();
      final stale = _makeTempPhoto(tempDir, 'stale.png');
      final chosen = _makeTempPhoto(tempDir, 'chosen.png');
      final picker = FakeImagePicker(
        lost: XFile(stale.path),
        onPickMulti: (_) async => [XFile(chosen.path)],
      );
      final guard = PickGuard(pendingPicks: picks, picker: picker);

      await expectLater(
        () => guard.pickImages(
          PickPurpose.chatPhoto,
          maxWidth: 2048,
          maxHeight: 2048,
          imageQuality: 85,
          limit: 5,
        ),
        throwsA(
          isA<PickBlockedException>().having(
            (e) => e.uncertain,
            'uncertain',
            true,
          ),
        ),
      );
      expect(stale.existsSync(), isFalse);
      expect(chosen.existsSync(), isFalse);
      expect(picks.marker, isNull);
    },
  );

  testWidgets(
    '5 photos send 5 separate messages with caption on the first only',
    (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final files = [
        for (var i = 0; i < 5; i++)
          XFile(_makeTempPhoto(tempDir, 'p$i.png').path),
      ];
      final picker = FakeImagePicker(onPickMulti: (_) async => files);
      final picks = FakePendingPickStore();
      final sent = <Map<String, dynamic>>[];
      final backend = _backend();
      backend.handle('POST', '/api/matches/7/chat/messages', (request) {
        sent.add(request.body);
        final id = sent.length;
        return FakeResponse(
          201,
          _message(
            id,
            senderId: 42,
            body: (request.body['body'] as String?) ?? '',
            photo: {
              'url': 'https://media.test/p$id.jpg?sig=abc',
              'width': 8,
              'height': 8,
            },
          ),
        );
      });

      final container = ProviderContainer(
        overrides: [
          tokenStoreProvider.overrideWithValue(FakeTokenStore()),
          sessionCoreProvider.overrideWithValue(backend.session),
          fakeApiClient(backend),
          pendingPickStoreProvider.overrideWithValue(picks),
          imagePickerProvider.overrideWithValue(picker),
          chatOutboxStoreProvider.overrideWithValue(MemoryChatOutboxStore()),
        ],
      );
      await pumpApp(
        tester,
        const ChatThreadScreen(matchId: 7),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(ChatThreadScreen)));

      // Open photo sheet from composer camera button.
      await tester.tap(find.byTooltip(l.chatAddPhoto));
      await tester.pumpAndSettle();
      expect(find.text(l.chatPhotoTake), findsOneWidget);
      expect(find.text(l.chatPhotoChoose), findsOneWidget);

      await tester.tap(find.text(l.chatPhotoChoose));
      await tester.pumpAndSettle();

      // Verify PickGuard asked image_picker with 2048 px, quality 85, limit 5.
      expect(picker.imageBounds.single, (2048.0, 2048.0));
      expect(picker.imageQualities.single, 85);
      expect(picker.multiLimits.single, 5);

      // Preview screen shows recipient and caption input.
      expect(find.byType(ChatPhotoPreviewScreen), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(ChatPhotoPreviewScreen),
          matching: find.byType(TextField),
        ),
        'Well taped box',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(ChatPhotoPreviewScreen),
          matching: find.byTooltip(l.chatSend),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 60 && sent.length < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();

      expect(sent, hasLength(5));
      expect(sent[0]['body'], 'Well taped box');
      for (var i = 1; i < 5; i++) {
        expect(sent[i].containsKey('body'), isFalse);
      }
      for (final req in sent) {
        expect(req['photo__filename'], isNotEmpty);
        expect(req['client_message_id'], isNotEmpty);
      }
    },
  );

  testWidgets(
    'expired link refreshes once, then shows Tap to load again; cache key omits URL',
    (tester) async {
      final cache = installPhotoCache(PhotoCacheBehavior.fail);
      var reads = 0;
      final backend = _backend();
      backend.handle('GET', '/api/matches/7/chat/messages', (request) {
        reads++;
        return FakeResponse(200, {
          'count': 1,
          'results': [
            _message(
              5,
              photo: {
                'url': 'https://media.test/signed.jpg?token=SECRET_$reads',
                'width': 800,
                'height': 600,
              },
            ),
          ],
          'has_more': false,
          'oldest_id': 5,
          'latest_id': 5,
        });
      });

      final container = containerFor(backend);
      await pumpApp(
        tester,
        const ChatThreadScreen(matchId: 7),
        container: container,
      );
      await tester.pumpAndSettle();
      await settlePhotos(tester);
      final l = L.of(tester.element(find.byType(ChatThreadScreen)));

      // Initial load (1) + exactly one refresh on failure (2).
      expect(reads, 2);
      expect(find.text(l.chatPhotoTapToReload), findsOneWidget);

      // Every stored cache key names the message id, never the full signed URL.
      expect(cache.keys, isNotEmpty);
      for (final key in cache.keys) {
        expect(key, contains('chat:match:7:5'));
        expect(key, isNot(contains('SECRET_')));
        expect(versionOf(key), 'chat:match:7:5');
      }

      // Sign-out clears the shared photo cache.
      await clearPhotoCache();
      expect(cache.emptyCacheCalls, 1);
    },
  );

  testWidgets(
    'photo_expired shows quiet placeholder; received photo can be reported and viewed',
    (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final backend = _backend(
        messages: [
          _message(1, photoExpired: true),
          _message(
            2,
            body: 'Box photo',
            photo: {
              'url': 'https://media.test/box.jpg?sig=ok',
              'width': 800,
              'height': 600,
            },
          ),
        ],
      );
      backend.on(
        'POST',
        '/api/chat/messages/2/report',
        const FakeResponse(201, {'id': 2, 'status': 'open'}),
      );

      final container = containerFor(backend);
      await pumpApp(
        tester,
        const ChatThreadScreen(matchId: 7),
        container: container,
      );
      await tester.pumpAndSettle();
      await settlePhotos(tester);
      final l = L.of(tester.element(find.byType(ChatThreadScreen)));

      expect(find.text(l.chatPhotoExpired), findsOneWidget);
      expect(find.text('Box photo'), findsOneWidget);

      // Tap opens full-screen viewer with caption and close button.
      await tester.tap(find.bySemanticsLabel(RegExp('Photo from Karim')));
      await tester.pumpAndSettle();
      expect(find.byType(ChatPhotoViewer), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip(l.chatPhotoCloseViewer));
      await tester.pumpAndSettle();

      // Long-press received photo opens report sheet.
      await tester.longPress(find.text('Box photo'));
      await tester.pumpAndSettle();
      expect(find.text(l.chatReportTitle), findsOneWidget);
      await tester.tap(find.text(l.chatReportReasonInappropriate));
      await tester.tap(find.text(l.chatReportSend));
      await tester.pumpAndSettle();
      expect(backend.to('POST', '/api/chat/messages/2/report'), hasLength(1));
    },
  );

  testWidgets('chat list shows Photo with camera icon when no text', (
    tester,
  ) async {
    final backend = _backend(
      threads: [_thread(lastMessage: '', lastMessageHasPhoto: true)],
    );
    await pumpApp(
      tester,
      const ChatListScreen(),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(ChatListScreen)));

    expect(find.text(l.chatPhotoLastMessage), findsOneWidget);
    expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);
  });

  testWidgets(
    'Arabic RTL layout at 360 px has no overflow and exposes photo screen reader label',
    (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final handle = tester.ensureSemantics();
      final backend = _backend(
        messages: [
          _message(
            1,
            body: 'صورة الصندوق',
            photo: {
              'url': 'https://media.test/ar.jpg?sig=1',
              'width': 800,
              'height': 600,
            },
          ),
        ],
      );
      await pumpApp(
        tester,
        const ChatThreadScreen(matchId: 7),
        container: containerFor(backend),
        locale: const Locale('ar'),
        device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
      );
      await tester.pumpAndSettle();
      await settlePhotos(tester);

      expect(
        Directionality.of(tester.element(find.byType(ChatThreadScreen))),
        TextDirection.rtl,
      );
      expect(find.bySemanticsLabel(RegExp('صورة من Karim')), findsOneWidget);
      expect(tester.takeException(), isNull);
      handle.dispose();
    },
  );

  testWidgets('offline banner shows while waiting after offline failure', (
    tester,
  ) async {
    final backend = _backend();
    final outbox = ChatOutbox(
      accountId: 42,
      store: MemoryChatOutboxStore(),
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
          }) async => throw const SocketException('no internet'),
    );
    final container = ProviderContainer(
      overrides: [
        tokenStoreProvider.overrideWithValue(FakeTokenStore()),
        sessionCoreProvider.overrideWithValue(backend.session),
        fakeApiClient(backend),
        pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
        chatOutboxProvider.overrideWith((_) => outbox),
      ],
    );
    await pumpApp(
      tester,
      const ChatThreadScreen(matchId: 7),
      container: container,
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(ChatThreadScreen)));

    await tester.enterText(find.byType(TextField), 'queued offline');
    await tester.tap(find.byTooltip(l.chatSend));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text(l.chatOfflineBanner), findsOneWidget);
    expect(find.text('queued offline'), findsOneWidget);
    expect(find.text(l.chatSending), findsOneWidget);
    outbox.dispose();
  });

  testWidgets(
    'waiting photo shows Sending from file; refused photo offers Try again and Delete at 48 dp',
    (tester) async {
      final photo = _makeTempPhoto(tempDir, 'pending.png');
      final waiting = PendingChatMessage(
        conversationKey: 'match:7',
        localId: 'w-1',
        body: '',
        photoFileName: 'pending.png',
        photoPath: photo.path,
        photoWidth: 8,
        photoHeight: 8,
        createdAt: DateTime.utc(2026, 12, 22, 11, 20),
      );
      final refused = PendingChatMessage(
        conversationKey: 'match:7',
        localId: 'r-1',
        body: 'Failed photo',
        photoFileName: 'pending.png',
        photoPath: photo.path,
        photoWidth: 8,
        photoHeight: 8,
        createdAt: DateTime.utc(2026, 12, 22, 11, 21),
        state: PendingMessageState.refused,
      );
      var retried = false;
      var deleted = false;
      await pumpApp(
        tester,
        Scaffold(
          body: ListView(
            children: [
              ChatPendingBubble(message: waiting, onRetry: null),
              ChatPendingBubble(
                message: refused,
                onRetry: () => retried = true,
                onDelete: () => deleted = true,
              ),
            ],
          ),
        ),
        device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(Scaffold)));

      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text(l.chatSending), findsOneWidget);
      expect(find.text(l.chatMessageNotSent), findsOneWidget);
      final retryBtn = find.widgetWithText(TextButton, l.chatTryAgain);
      final deleteBtn = find.widgetWithText(TextButton, l.chatDeletePending);
      expect(tester.getSize(retryBtn).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(deleteBtn).height, greaterThanOrEqualTo(48));

      await tester.tap(retryBtn);
      await tester.tap(deleteBtn);
      expect(retried, isTrue);
      expect(deleted, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
