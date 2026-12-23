/// The member's Wassla Support chat: every server state, exact sends,
/// evidence, disputes, live updates, persistence and the three layouts.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/chat/chat_bubbles.dart';
import 'package:shiptrip/features/chat/chat_outbox.dart';
import 'package:shiptrip/features/chat/chat_photo.dart';
import 'package:shiptrip/features/chat/chat_source.dart';
import 'package:shiptrip/features/support/support_chat_screen.dart';
import 'package:shiptrip/features/support/support_widgets.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/chat_outbox_store.dart';
import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/ux_screenshots.dart';
import 'support/photo_cache.dart';

Map<String, dynamic> _card({
  int id = 7,
  String title = 'Small box',
  String category = 'small_box',
  String pickup = 'Jijel',
  String delivery = 'Paris',
  String status = 'in_transit',
  String role = 'sender',
  String other = 'Karim',
  bool canOpenDispute = false,
  String? disputeDeadline,
  Map<String, dynamic>? dispute,
}) => {
  'id': id,
  'tracking_number': 'WSL-3NZ5FHHQ',
  'title': title,
  'category': category,
  'pickup_city': pickup,
  'delivery_city': delivery,
  'status': status,
  'role': role,
  'other_name': other,
  'delivered_at': null,
  'can_open_dispute': canOpenDispute,
  'dispute_deadline': disputeDeadline,
  'dispute': dispute,
};

Map<String, dynamic> _message(
  int id, {
  bool fromStaff = false,
  String kind = 'text',
  String body = '',
  String button = '',
  int? dealId,
  Map<String, dynamic>? photo,
  bool photoExpired = false,
  String? evidence,
  bool buttonDone = false,
  String createdAt = '2026-12-23T10:00:00Z',
  String? clientMessageId,
}) => {
  'id': id,
  'from_staff': fromStaff,
  'kind': kind,
  'body': body,
  'button': button,
  'deal_id': dealId,
  'photo': photo,
  'photo_expired': photoExpired,
  'evidence': evidence,
  'button_done': buttonDone,
  'client_message_id': clientMessageId,
  'created_at': createdAt,
  'read_at': null,
};

Map<String, dynamic> _summary({
  bool enabled = true,
  String state = 'none',
  int unread = 0,
  Map<String, dynamic>? lastMessage,
  bool waiting = false,
  String reply = 'today',
  bool isOpen = true,
  String? opensAt,
  List<Map<String, dynamic>> deals = const [],
}) => {
  'enabled': enabled,
  'state': state,
  'unread_count': unread,
  'last_message': lastMessage,
  'waiting': waiting,
  'reply': reply,
  'is_open': isOpen,
  'opens_at': opensAt,
  'deals': deals,
};

Map<String, dynamic> _page({
  required List<Map<String, dynamic>> results,
  String state = 'none',
  String reply = 'today',
  bool isOpen = true,
  String? opensAt,
  List<Map<String, dynamic>> deals = const [],
  bool hasMore = false,
}) {
  final ids = results.map((m) => m['id']).whereType<int>().toList();
  return {
    'count': results.length,
    'results': results,
    'has_more': hasMore,
    'next': null,
    'oldest_id': ids.isEmpty ? null : ids.first,
    'latest_id': ids.isEmpty ? null : ids.last,
    'state': state,
    'reply': reply,
    'is_open': isOpen,
    'opens_at': opensAt,
    'deals': {for (final card in deals) '${card['id']}': card},
  };
}

FakeBackend _supportBackend({
  bool enabled = true,
  String state = 'none',
  String reply = 'today',
  bool isOpen = true,
  String? opensAt,
  int unread = 0,
  Map<String, dynamic>? lastMessage,
  bool waiting = false,
  List<Map<String, dynamic>> deals = const [],
  List<Map<String, dynamic>> messages = const [],
  String? email = 'help@example.test',
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/support', FakeResponse(200, {'email': email}))
  ..on(
    'GET',
    '/api/support/chat',
    FakeResponse(
      200,
      _summary(
        enabled: enabled,
        state: state,
        reply: reply,
        isOpen: isOpen,
        opensAt: opensAt,
        unread: unread,
        lastMessage: lastMessage,
        waiting: waiting,
        deals: deals,
      ),
    ),
  )
  ..on(
    'GET',
    '/api/support/messages',
    FakeResponse(
      200,
      _page(
        results: messages,
        state: state,
        reply: reply,
        isOpen: isOpen,
        opensAt: opensAt,
        deals: deals,
      ),
    ),
  );

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 10));
  }
  fail('condition was not reached');
}

Future<ProviderContainer> _pumpSupport(
  WidgetTester tester,
  FakeBackend backend, {
  int? dealId,
  Locale locale = const Locale('en'),
  DeviceProfile device = DeviceProfile.android,
  ChatOutboxStore? store,
  ImagePicker? picker,
  bool settle = true,
  GlobalKey? captureBoundary,
}) async {
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(FakeTokenStore()),
      sessionCoreProvider.overrideWithValue(backend.session),
      fakeApiClient(backend),
      chatOutboxStoreProvider.overrideWithValue(
        store ?? MemoryChatOutboxStore(),
      ),
      pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
      if (picker != null) imagePickerProvider.overrideWithValue(picker),
    ],
  );
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    SupportChatScreen(dealId: dealId),
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [
      marker(Routes.deal, '/deals/:id'),
      marker(Routes.disputeOpen, '/deals/:id/dispute'),
      marker(Routes.disputeDetail, '/disputes/:id'),
      marker(Routes.supportChat, '/chat/support'),
    ],
    captureBoundary: captureBoundary,
  );
  if (settle) await tester.pumpAndSettle();
  return container;
}

void _stubMail(WidgetTester tester, List<String> opened) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/url_launcher'),
    (call) async {
      if (call.method == 'launch') {
        opened.add((call.arguments as Map)['url'] as String);
      }
      return true;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      null,
    ),
  );
}

Never _offline(RecordedRequest request) => throw DioException(
  requestOptions: RequestOptions(path: request.path),
  type: DioExceptionType.connectionError,
);

Future<void> _waitReal(bool Function() condition) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('condition was not reached');
}

ProviderContainer _outboxContainer(
  FakeBackend backend,
  ChatOutboxStore store,
) => ProviderContainer(
  overrides: [
    tokenStoreProvider.overrideWithValue(FakeTokenStore()),
    sessionCoreProvider.overrideWithValue(backend.session),
    fakeApiClient(backend),
    chatOutboxStoreProvider.overrideWithValue(store),
  ],
);

void main() {
  loadUxScreenshotFonts();
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => imageCache.clear());

  test('the hours line names Algeria only when the phone differs', () {
    final l = lookupL(const Locale('en'));
    expect(
      supportHoursLine(l, utcOffset: const Duration(hours: 1)),
      'Answers every day, 9:00 to 22:00',
    );
    expect(
      supportHoursLine(l, utcOffset: const Duration(hours: 2)),
      'Every day, 9:00 to 22:00 (Algeria)',
    );
    expect(
      supportHoursLine(l, utcOffset: Duration.zero),
      'Every day, 9:00 to 22:00 (Algeria)',
    );
  });

  testWidgets('before the first message the greeting, deliveries and '
      'attachment lead to a send carrying deal_id', (tester) async {
    final sent = <Map<String, dynamic>>[];
    final backend = _supportBackend(
      deals: [
        _card(id: 7, title: 'Small box', other: 'Karim'),
        _card(
          id: 8,
          title: 'Documents',
          category: 'documents',
          pickup: 'Lyon',
          delivery: 'Algiers',
          role: 'traveler',
          other: 'Sarah',
        ),
      ],
    );
    backend.handle('POST', '/api/support/messages', (request) {
      sent.add(request.body);
      return FakeResponse(
        201,
        _message(
          sent.length,
          body: request.body['body'] as String? ?? '',
          dealId: request.body['deal_id'] as int?,
          clientMessageId: request.body['client_message_id'] as String?,
        ),
      );
    });
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(
      find.text('Hello Amina! Tell us what’s wrong. A photo helps too.'),
      findsOneWidget,
    );
    expect(find.text(l.supportAboutDeliveryPrompt), findsOneWidget);
    expect(find.text('Small box'), findsOneWidget);
    expect(find.text('On its way with Karim'), findsOneWidget);
    expect(find.text('Documents'), findsOneWidget);
    expect(find.text('You carry it for Sarah'), findsOneWidget);
    expect(find.text(l.supportSomethingElse), findsOneWidget);

    await tester.tap(find.text('Small box'));
    await tester.pumpAndSettle();
    expect(find.text(l.supportAttached), findsOneWidget);
    expect(find.text(l.supportAboutDeliveryPrompt), findsNothing);

    await tester.enterText(find.byType(TextField), 'Where is my box?');
    await tester.tap(find.byTooltip(l.chatSend));
    await _pumpUntil(tester, () => sent.isNotEmpty);
    expect(sent, hasLength(1));
    expect(sent.single['body'], 'Where is my box?');
    expect(sent.single['deal_id'], 7);
    expect(sent.single['client_message_id'], isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text(l.supportAttached), findsNothing);
    expect(find.text('Small box, Jijel → Paris'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Any news?');
    await tester.tap(find.byTooltip(l.chatSend));
    await _pumpUntil(tester, () => sent.length == 2);
    expect(sent.last['deal_id'], 7);
    expect(find.text('Small box, Jijel → Paris'), findsOneWidget);
  });

  testWidgets('no deliveries shows only the greeting', (tester) async {
    await _pumpSupport(tester, _supportBackend());
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(
      find.text('Hello Amina! Tell us what’s wrong. A photo helps too.'),
      findsOneWidget,
    );
    expect(find.text(l.supportAboutDeliveryPrompt), findsNothing);
    expect(find.text(l.supportSomethingElse), findsNothing);
  });

  testWidgets('See more reveals the deliveries past the first three', (
    tester,
  ) async {
    final backend = _supportBackend(
      deals: [for (var i = 1; i <= 5; i++) _card(id: i, title: 'Parcel $i')],
    );
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text('Parcel 1'), findsOneWidget);
    expect(find.text('Parcel 3'), findsOneWidget);
    expect(find.text('Parcel 4'), findsNothing);
    expect(find.text('Parcel 5'), findsNothing);
    expect(find.text(l.supportSeeMore), findsOneWidget);

    await tester.tap(find.text(l.supportSeeMore));
    await tester.pumpAndSettle();
    expect(find.text('Parcel 4'), findsOneWidget);
    expect(find.text('Parcel 5'), findsOneWidget);
    expect(find.text(l.supportSeeMore), findsNothing);
    expect(find.text(l.supportSomethingElse), findsOneWidget);
  });

  testWidgets('Something else dismisses the flow and sends without a deal', (
    tester,
  ) async {
    final sent = <Map<String, dynamic>>[];
    final backend = _supportBackend(deals: [_card(id: 7)]);
    backend.handle('POST', '/api/support/messages', (request) {
      sent.add(request.body);
      return FakeResponse(
        201,
        _message(1, body: request.body['body'] as String? ?? ''),
      );
    });
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    await tester.tap(find.text(l.supportSomethingElse));
    await tester.pumpAndSettle();
    expect(find.text(l.supportAboutDeliveryPrompt), findsNothing);

    await tester.enterText(find.byType(TextField), 'Something else');
    await tester.tap(find.byTooltip(l.chatSend));
    await _pumpUntil(tester, () => sent.isNotEmpty);
    expect(sent.single.containsKey('deal_id'), isFalse);
  });

  testWidgets('dealId presets the attached delivery and its dispute card', (
    tester,
  ) async {
    final card = _card(
      id: 7,
      canOpenDispute: true,
      disputeDeadline: '2099-12-24T11:00:00Z',
    );
    await _pumpSupport(tester, _supportBackend(deals: [card]), dealId: 7);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text(l.supportAttached), findsOneWidget);
    expect(find.text(l.supportAboutDeliveryPrompt), findsNothing);
    expect(find.text(l.supportDisputeTitle), findsOneWidget);
    expect(find.textContaining('Possible until'), findsOneWidget);

    await tester.tap(find.text(l.dealActionDispute));
    await tester.pumpAndSettle();
    expect(find.textContaining('at ${Routes.disputeOpen}'), findsOneWidget);
    expect(find.textContaining('{id: 7}'), findsOneWidget);
  });

  testWidgets('the dispute card is absent when refused or past the deadline', (
    tester,
  ) async {
    final refused = _card(id: 7, canOpenDispute: false);
    await _pumpSupport(
      tester,
      _supportBackend(
        deals: [refused],
        messages: [_message(1, body: 'Where?', dealId: 7)],
        state: 'waiting_member',
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportDisputeTitle), findsNothing);
    expect(find.text(l.supportPrivateBanner('Karim')), findsNothing);

    final expired = _card(
      id: 7,
      canOpenDispute: true,
      disputeDeadline: '2020-01-01T00:00:00Z',
    );
    await _pumpSupport(
      tester,
      _supportBackend(
        deals: [expired],
        messages: [_message(1, body: 'Where?', dealId: 7)],
        state: 'waiting_member',
      ),
    );
    expect(find.text(l.supportDisputeTitle), findsNothing);
  });

  testWidgets('a traveler dispute uses the traveler wording', (tester) async {
    final card = _card(
      id: 7,
      role: 'traveler',
      other: 'Sarah',
      canOpenDispute: true,
      disputeDeadline: '2099-12-24T11:00:00Z',
    );
    await _pumpSupport(
      tester,
      _supportBackend(
        deals: [card],
        messages: [_message(1, body: 'It broke.', dealId: 7)],
        state: 'waiting_member',
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.textContaining(l.disputePausesYours), findsOneWidget);
    expect(find.textContaining('Sarah’s payment'), findsNothing);
  });

  testWidgets('an active dispute shows the header line and privacy banner', (
    tester,
  ) async {
    final card = _card(
      id: 7,
      canOpenDispute: false,
      dispute: {'id': 50, 'status': 'open', 'active': true},
    );
    await _pumpSupport(
      tester,
      _supportBackend(
        deals: [card],
        messages: [_message(1, body: 'It broke.', dealId: 7)],
        state: 'waiting_member',
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text(l.supportDisputeSubtitle('Small box')), findsOneWidget);
    expect(find.text(l.supportPrivateBanner('Karim')), findsOneWidget);
    expect(find.text(l.supportHoursAlgeria), findsNothing);
    expect(find.text(l.supportHours), findsNothing);
    expect(find.text(l.supportDisputeTitle), findsNothing);
  });

  testWidgets('state line today', (tester) async {
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_us',
        reply: 'today',
        isOpen: true,
        messages: [_message(1, body: 'Help me')],
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportStateReceivedTitle), findsOneWidget);
    expect(find.text(l.supportStateTodayBody), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l.supportStateReceivedTitle)).dy,
      greaterThan(tester.getTopLeft(find.text('Help me')).dy),
    );
  });

  testWidgets('state line tomorrow', (tester) async {
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_us',
        reply: 'tomorrow',
        isOpen: true,
        messages: [_message(1, body: 'Help me')],
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportStateReceivedTitle), findsOneWidget);
    expect(find.text(l.supportStateTomorrowBody), findsOneWidget);
  });

  testWidgets('state line closed hours', (tester) async {
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_us',
        reply: 'today',
        isOpen: false,
        messages: [_message(1, body: 'Help me')],
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportStateClosedTitle), findsOneWidget);
    expect(find.text(l.supportStateClosedBody), findsOneWidget);
  });

  testWidgets('state line late', (tester) async {
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_us',
        reply: 'late',
        isOpen: true,
        messages: [_message(1, body: 'Help me')],
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportStateLateTitle), findsOneWidget);
    expect(find.text(l.supportStateLateBody), findsOneWidget);
  });

  testWidgets('no state line while waiting for the member', (tester) async {
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_member',
        messages: [
          _message(1, body: 'Help me'),
          _message(2, fromStaff: true, body: 'On it'),
        ],
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportStateReceivedTitle), findsNothing);
    expect(find.text(l.supportStateTodayBody), findsNothing);
    expect(find.text(l.supportStateClosedTitle), findsNothing);
    expect(find.text(l.supportStateLateTitle), findsNothing);
  });

  testWidgets('delivery labels change with the message and bubbles keep '
      'sides; long-press never reports', (tester) async {
    final backend = _supportBackend(
      state: 'waiting_member',
      deals: [
        _card(id: 7, title: 'Small box'),
        _card(
          id: 8,
          title: 'Documents',
          category: 'documents',
          pickup: 'Lyon',
          delivery: 'Algiers',
        ),
      ],
      messages: [
        _message(1, body: 'First', dealId: 7),
        _message(2, fromStaff: true, body: 'Reply', dealId: 7),
        _message(3, body: 'Second', dealId: 8),
        _message(4, body: 'Again', dealId: 7),
        _message(5, body: 'No deal'),
      ],
    );
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text('Small box, Jijel → Paris'), findsNWidgets(2));
    expect(find.text('Documents, Lyon → Algiers'), findsOneWidget);
    final sides = {
      for (final b in tester.widgetList<ChatBubble>(find.byType(ChatBubble)))
        b.message.id: b.isMine,
    };
    expect(sides, {1: true, 2: false, 3: true, 4: true, 5: true});

    await tester.longPress(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.text(l.chatReportTitle), findsNothing);
  });

  testWidgets('solved lines put the hint under the last one and offer the '
      'delivery only through the small button', (tester) async {
    final backend = _supportBackend(
      state: 'solved',
      deals: [
        _card(id: 7),
        _card(id: 8, title: 'Documents'),
      ],
      messages: [
        _message(1, body: 'Hi'),
        _message(2, kind: 'solved'),
        _message(3, body: 'Still broken'),
        _message(4, kind: 'solved'),
      ],
    );
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text(l.supportSolved), findsNWidgets(2));
    expect(find.text(l.supportSolvedHint), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l.supportSolvedHint)).dy,
      greaterThan(tester.getTopLeft(find.text(l.supportSolved).at(0)).dy),
    );
    expect(
      tester.getTopLeft(find.text(l.supportSolvedHint)).dy,
      greaterThan(tester.getTopLeft(find.text(l.supportSolved).at(1)).dy),
    );
    expect(find.text(l.supportAboutDeliveryPrompt), findsNothing);
    expect(find.text(l.supportAboutDelivery), findsOneWidget);

    await tester.tap(find.text(l.supportAboutDelivery));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(find.text(l.supportAttached), findsOneWidget);
    expect(find.text('Documents'), findsOneWidget);
  });

  testWidgets(
    'staff open_dispute button opens the form or the opened dispute',
    (tester) async {
      final backend = _supportBackend(
        state: 'waiting_member',
        deals: [
          _card(id: 7, dispute: {'id': 50, 'status': 'open', 'active': true}),
        ],
        messages: [
          _message(
            1,
            fromStaff: true,
            kind: 'button',
            button: 'open_dispute',
            dealId: 7,
          ),
        ],
      );
      await _pumpSupport(tester, backend);
      final l = L.of(tester.element(find.byType(SupportChatScreen)));
      expect(find.text(l.dealActionDispute), findsOneWidget);
      await tester.tap(find.text(l.dealActionDispute));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.disputeOpen}'), findsOneWidget);

      await _pumpSupport(
        tester,
        _supportBackend(
          state: 'waiting_member',
          deals: [
            _card(id: 7, dispute: {'id': 50, 'status': 'open', 'active': true}),
          ],
          messages: [
            _message(
              1,
              fromStaff: true,
              kind: 'button',
              button: 'open_dispute',
              buttonDone: true,
              dealId: 7,
            ),
          ],
        ),
      );
      expect(find.text(l.disputeOpened), findsOneWidget);
      await tester.tap(find.text(l.disputeOpened));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.disputeDetail}'), findsOneWidget);
      expect(find.textContaining('{id: 50}'), findsOneWidget);
    },
  );

  testWidgets('staff open_delivery opens the delivery', (tester) async {
    final backend = _supportBackend(
      state: 'waiting_member',
      deals: [_card(id: 7)],
      messages: [
        _message(
          1,
          fromStaff: true,
          kind: 'button',
          button: 'open_delivery',
          dealId: 7,
        ),
      ],
    );
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportBtnOpenDelivery), findsOneWidget);
    await tester.tap(find.text(l.supportBtnOpenDelivery));
    await tester.pumpAndSettle();
    expect(find.textContaining('at ${Routes.deal}'), findsOneWidget);
    expect(find.textContaining('{id: 7}'), findsOneWidget);
  });

  testWidgets('staff add_evidence opens the photo sheet with that delivery', (
    tester,
  ) async {
    final backend = _supportBackend(
      state: 'waiting_member',
      deals: [_card(id: 7)],
      messages: [
        _message(
          1,
          fromStaff: true,
          kind: 'button',
          button: 'add_evidence',
          dealId: 7,
        ),
      ],
    );
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text(l.supportBtnAddEvidence), findsOneWidget);
    await tester.tap(find.text(l.supportBtnAddEvidence));
    await tester.pumpAndSettle();
    expect(find.text(l.chatPhotoTake), findsOneWidget);
    expect(find.text(l.chatPhotoChoose), findsOneWidget);
    expect(find.text(l.supportAttached), findsOneWidget);

    await tester.tap(find.text(l.actionCancel));
    await tester.pumpAndSettle();
    expect(find.text(l.supportAttached), findsOneWidget);
  });

  testWidgets('evidence add sends once, shows busy and then the quiet line', (
    tester,
  ) async {
    installPhotoCache(PhotoCacheBehavior.serve);
    final decisions = <Map<String, dynamic>>[];
    final pending = Completer<FakeResponse>();
    final backend = _supportBackend(
      state: 'waiting_member',
      deals: [_card(id: 7)],
      messages: [
        _message(
          10,
          body: 'Here is the corner from closer.',
          dealId: 7,
          evidence: 'offer',
          photo: {
            'url': 'https://media.test/evidence.jpg?sig=1',
            'width': 800,
            'height': 600,
          },
        ),
      ],
    );
    backend.handle('POST', '/api/support/messages/10/evidence', (request) {
      decisions.add(request.body);
      return pending.future;
    });
    await _pumpSupport(tester, backend);
    await settlePhotos(tester);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text(l.supportEvidenceTitle), findsOneWidget);
    expect(find.text(l.supportEvidenceBody('Karim')), findsOneWidget);
    await tester.tap(find.text(l.supportEvidenceAdd));
    await _pumpUntil(tester, () => decisions.isNotEmpty);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.tap(find.byType(AppButton).first, warnIfMissed: false);
    await tester.pump();
    expect(decisions, hasLength(1));
    expect(decisions.single, {'add': true});

    pending.complete(
      FakeResponse(
        200,
        _message(
          10,
          body: 'Here is the corner from closer.',
          dealId: 7,
          evidence: 'added',
          photo: {
            'url': 'https://media.test/evidence.jpg?sig=1',
            'width': 800,
            'height': 600,
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(decisions, hasLength(1));
    expect(find.text(l.supportEvidenceAdded), findsOneWidget);
    expect(find.text(l.supportEvidenceAdd), findsNothing);
  });

  testWidgets('evidence keep it private sends false and shows the quiet line', (
    tester,
  ) async {
    installPhotoCache(PhotoCacheBehavior.serve);
    final decisions = <Map<String, dynamic>>[];
    final backend = _supportBackend(
      state: 'waiting_member',
      deals: [_card(id: 7)],
      messages: [
        _message(
          10,
          body: 'Private photo',
          dealId: 7,
          evidence: 'offer',
          photo: {
            'url': 'https://media.test/evidence.jpg?sig=1',
            'width': 800,
            'height': 600,
          },
        ),
      ],
    );
    backend.handle('POST', '/api/support/messages/10/evidence', (request) {
      decisions.add(request.body);
      return FakeResponse(
        200,
        _message(
          10,
          body: 'Private photo',
          dealId: 7,
          evidence: 'declined',
          photo: {
            'url': 'https://media.test/evidence.jpg?sig=1',
            'width': 800,
            'height': 600,
          },
        ),
      );
    });
    await _pumpSupport(tester, backend);
    await settlePhotos(tester);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    await tester.tap(find.text(l.supportEvidenceKeep));
    await tester.pumpAndSettle();
    expect(decisions, [
      {'add': false},
    ]);
    expect(find.text(l.supportEvidenceDeclined), findsOneWidget);
    expect(find.text(l.supportEvidenceKeep), findsNothing);
  });

  testWidgets('a refused evidence decision shows the server refusal once', (
    tester,
  ) async {
    installPhotoCache(PhotoCacheBehavior.serve);
    final backend = _supportBackend(
      state: 'waiting_member',
      deals: [_card(id: 7)],
      messages: [
        _message(
          10,
          body: 'Photo',
          dealId: 7,
          evidence: 'offer',
          photo: {
            'url': 'https://media.test/evidence.jpg?sig=1',
            'width': 800,
            'height': 600,
          },
        ),
      ],
    );
    backend.on(
      'POST',
      '/api/support/messages/10/evidence',
      const FakeResponse(409, {
        'code': 'support_evidence_decided',
        'detail': 'already decided',
      }),
    );
    await _pumpSupport(tester, backend);
    await settlePhotos(tester);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    await tester.tap(find.text(l.supportEvidenceAdd));
    await tester.pumpAndSettle();
    expect(find.text(l.supportEvidenceDecided), findsOneWidget);
    expect(find.text(l.supportEvidenceAdded), findsNothing);
  });

  testWidgets('an already decided photo shows only its quiet line', (
    tester,
  ) async {
    installPhotoCache(PhotoCacheBehavior.serve);
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_member',
        deals: [_card(id: 7)],
        messages: [
          _message(
            10,
            body: 'Photo',
            dealId: 7,
            evidence: 'added',
            photo: {
              'url': 'https://media.test/evidence.jpg?sig=1',
              'width': 800,
              'height': 600,
            },
          ),
        ],
      ),
    );
    await settlePhotos(tester);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportEvidenceAdded), findsOneWidget);
    expect(find.text(l.supportEvidenceAdd), findsNothing);
    expect(find.text(l.supportEvidenceKeep), findsNothing);
  });

  testWidgets('a composer photo is sent as multipart with its deal_id', (
    tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync('wassla_support_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final photo = File('${tempDir.path}${Platform.pathSeparator}p.png')
      ..writeAsBytesSync(tinyPng);
    final picker = FakeImagePicker(
      onPickMulti: (_) async => [XFile(photo.path)],
    );
    final sent = <Map<String, dynamic>>[];
    final backend = _supportBackend(deals: [_card(id: 7)]);
    backend.handle('POST', '/api/support/messages', (request) {
      sent.add(request.body);
      return FakeResponse(
        201,
        _message(
          sent.length,
          body: request.body['body'] as String? ?? '',
          dealId: int.tryParse('${request.body['deal_id']}'),
          clientMessageId: request.body['client_message_id'] as String?,
        ),
      );
    });
    await _pumpSupport(tester, backend, dealId: 7, picker: picker);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    await tester.tap(find.byTooltip(l.chatAddPhoto));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.chatPhotoChoose));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPhotoPreviewScreen), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(ChatPhotoPreviewScreen),
        matching: find.byType(TextField),
      ),
      'Look',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(ChatPhotoPreviewScreen),
        matching: find.byTooltip(l.chatSend),
      ),
    );
    for (var i = 0; i < 120 && sent.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(sent.single['photo__filename'], isNotEmpty);
    expect('${sent.single['photo__content_type']}', startsWith('image/'));
    expect(sent.single['body'], 'Look');
    expect(sent.single['deal_id'], '7');
    expect(sent.single['client_message_id'], isNotEmpty);
  });

  testWidgets('switch off keeps history and replaces the composer by email', (
    tester,
  ) async {
    final opened = <String>[];
    _stubMail(tester, opened);
    final backend = _supportBackend(
      enabled: false,
      state: 'waiting_member',
      messages: [
        _message(1, body: 'Before the switch'),
        _message(2, fromStaff: true, body: 'Staff answer'),
      ],
    );
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    expect(find.text('Before the switch'), findsOneWidget);
    expect(find.text('Staff answer'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text(l.supportOffTitle), findsOneWidget);

    await tester.tap(find.text(l.supportEmailAction));
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
    expect(opened.single, startsWith('mailto:help@example.test?subject='));
  });

  testWidgets('a support_chat_off refusal switches the composer to email', (
    tester,
  ) async {
    var enabled = true;
    final backend = _supportBackend(
      state: 'waiting_member',
      messages: [_message(1, fromStaff: true, body: 'History')],
    );
    backend.handle(
      'GET',
      '/api/support/chat',
      (_) => FakeResponse(
        200,
        _summary(enabled: enabled, state: 'waiting_member'),
      ),
    );
    backend.handle('POST', '/api/support/messages', (_) {
      enabled = false;
      return const FakeResponse(409, {
        'code': 'support_chat_off',
        'detail': 'Support chat is off.',
      });
    });
    await _pumpSupport(tester, backend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    await tester.enterText(find.byType(TextField), 'Hello?');
    await tester.tap(find.byTooltip(l.chatSend));
    await _pumpUntil(
      tester,
      () => find.text(l.supportOffTitle).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('History'), findsOneWidget);
    expect(find.text(l.supportOffTitle), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('loading, error with retry and offline sending states', (
    tester,
  ) async {
    final gate = Completer<FakeResponse>();
    final backend = _supportBackend();
    backend.handle('GET', '/api/support/chat', (_) => gate.future);
    await _pumpSupport(tester, backend, settle: false);
    await tester.pump();
    expect(find.byType(SkeletonLines), findsOneWidget);
    gate.complete(FakeResponse(200, _summary()));
    await tester.pumpAndSettle();
    expect(
      find.text('Hello Amina! Tell us what’s wrong. A photo helps too.'),
      findsOneWidget,
    );

    var fail = true;
    final retryBackend = _supportBackend();
    retryBackend.handle(
      'GET',
      '/api/support/chat',
      (_) => fail
          ? const FakeResponse(500, {'detail': 'down'})
          : FakeResponse(200, _summary()),
    );
    await _pumpSupport(tester, retryBackend);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.byType(AppErrorState), findsOneWidget);
    fail = false;
    await tester.tap(find.text(l.actionRetry));
    await tester.pumpAndSettle();
    expect(
      find.text('Hello Amina! Tell us what’s wrong. A photo helps too.'),
      findsOneWidget,
    );

    final offlineBackend = _supportBackend(deals: [_card(id: 7)]);
    offlineBackend.handle('POST', '/api/support/messages', _offline);
    final container = await _pumpSupport(tester, offlineBackend, dealId: 7);
    await tester.enterText(find.byType(TextField), 'Queued offline');
    await tester.tap(find.byTooltip(l.chatSend));
    await _pumpUntil(
      tester,
      () => find.text(l.chatOfflineBanner).evaluate().isNotEmpty,
    );
    expect(find.text(l.chatOfflineBanner), findsOneWidget);
    expect(find.text('Queued offline'), findsOneWidget);
    final pending = container
        .read(chatOutboxProvider)
        .pendingFor(SupportChatSource.key)
        .single;
    expect(pending.dealId, 7);
    container.read(chatOutboxProvider).dispose();
  });

  test(
    'one client_message_id over retries and the support route dispatch',
    () async {
      final backend = _supportBackend();
      var attempts = 0;
      backend.handle('POST', '/api/support/messages', (request) {
        attempts++;
        if (attempts == 1) {
          return const FakeResponse(503, {'detail': 'temporary'});
        }
        return FakeResponse(
          201,
          _message(
            1,
            body: request.body['body'] as String? ?? '',
            dealId: request.body['deal_id'] as int?,
            clientMessageId: request.body['client_message_id'] as String?,
          ),
        );
      });
      final container = _outboxContainer(backend, MemoryChatOutboxStore());
      addTearDown(container.dispose);
      await launch(container);
      final outbox = container.read(chatOutboxProvider);
      await outbox.ready;
      final pending = outbox.enqueue(
        conversationKey: SupportChatSource.key,
        body: 'Hello support',
        dealId: 9,
      );
      await _waitReal(
        () => backend.to('POST', '/api/support/messages').length == 1,
      );
      outbox.triggerRetry();
      await _waitReal(
        () => backend.to('POST', '/api/support/messages').length == 2,
      );
      final sent = backend.to('POST', '/api/support/messages');
      expect(sent.every((r) => r.path == '/api/support/messages'), isTrue);
      expect(sent[0].body['client_message_id'], pending.localId);
      expect(sent[1].body['client_message_id'], pending.localId);
      expect(sent[0].body['deal_id'], 9);
      expect(sent[1].body['deal_id'], 9);
      await _waitReal(() => outbox.allEntries.isEmpty);
    },
  );

  test('deal_id is kept in the outbox across an app restart', () async {
    final baseDir = Directory.systemTemp.createTempSync('wassla_support_');
    addTearDown(() {
      if (baseDir.existsSync()) baseDir.deleteSync(recursive: true);
    });
    var online = false;
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on('GET', '/api/support', const FakeResponse(200, {'email': null}));
    backend.handle('POST', '/api/support/messages', (request) {
      if (!online) return const FakeResponse(503, {'detail': 'offline'});
      return FakeResponse(
        201,
        _message(
          1,
          body: request.body['body'] as String? ?? '',
          dealId: request.body['deal_id'] as int?,
          clientMessageId: request.body['client_message_id'] as String?,
        ),
      );
    });
    final first = _outboxContainer(
      backend,
      FileChatOutboxStore(baseDirectory: () async => baseDir),
    );
    await launch(first);
    final outbox1 = first.read(chatOutboxProvider);
    await outbox1.ready;
    final pending = outbox1.enqueue(
      conversationKey: SupportChatSource.key,
      body: 'Survives restart',
      dealId: 77,
    );
    await _waitReal(
      () => backend.to('POST', '/api/support/messages').length == 1,
    );
    final index = File(
      '${baseDir.path}${Platform.pathSeparator}chat_outbox'
      '${Platform.pathSeparator}42${Platform.pathSeparator}index.json',
    );
    await _waitReal(
      () =>
          index.existsSync() &&
          index.readAsStringSync().contains('"deal_id":77'),
    );
    expect(index.readAsStringSync(), contains(pending.localId));
    first.dispose();

    online = true;
    final second = _outboxContainer(
      backend,
      FileChatOutboxStore(baseDirectory: () async => baseDir),
    );
    addTearDown(second.dispose);
    await launch(second);
    final outbox2 = second.read(chatOutboxProvider);
    await outbox2.ready;
    await _waitReal(
      () => backend.to('POST', '/api/support/messages').length == 2,
    );
    final sent = backend.to('POST', '/api/support/messages').last;
    expect(sent.body['body'], 'Survives restart');
    expect(sent.body['deal_id'], 77);
    expect(sent.body['client_message_id'], pending.localId);
    await _waitReal(() => outbox2.allEntries.isEmpty);
    await _waitReal(
      () => !index.existsSync() || index.readAsStringSync().trim() == '[]',
    );
  });

  testWidgets('a live support.message.new event refreshes the open chat', (
    tester,
  ) async {
    final messages = <Map<String, dynamic>>[
      _message(1, fromStaff: true, body: 'First answer'),
    ];
    final backend = _supportBackend(state: 'waiting_member', deals: [_card()]);
    backend.handle(
      'GET',
      '/api/support/messages',
      (_) => FakeResponse(
        200,
        _page(results: messages, state: 'waiting_member', deals: [_card()]),
      ),
    );
    backend.handle(
      'GET',
      '/api/support/chat',
      (_) => FakeResponse(
        200,
        _summary(state: 'waiting_member', deals: [_card()]),
      ),
    );
    final container = await _pumpSupport(tester, backend);
    expect(find.text('First answer'), findsOneWidget);
    final before = backend.to('GET', '/api/support/chat').length;
    messages.add(_message(2, fromStaff: true, body: 'Second answer'));
    final live = container.read(liveUpdatesProvider)..bindAccount(42);
    live.ingest({
      'type': 'support.message.new',
      'event_id': 'support-message-2',
      'message_id': 2,
    }, source: LiveEventSource.websocket);
    await _pumpUntil(
      tester,
      () => find.text('Second answer').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('Second answer'), findsOneWidget);
    expect(backend.to('GET', '/api/support/chat').length, greaterThan(before));
  });

  test('a live event refreshes the summary and the bell count', () async {
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on('GET', '/api/support', const FakeResponse(200, {'email': null}));
    var unread = 0;
    var body = 'Old';
    var bell = 0;
    backend.handle(
      'GET',
      '/api/support/chat',
      (_) => FakeResponse(
        200,
        _summary(
          state: unread > 0 ? 'waiting_member' : 'none',
          unread: unread,
          lastMessage: unread > 0
              ? {
                  'body': body,
                  'from_staff': true,
                  'kind': 'text',
                  'has_photo': false,
                  'created_at': '2026-12-23T10:00:00Z',
                }
              : null,
        ),
      ),
    );
    backend.handle(
      'GET',
      '/api/notifications/unread-count',
      (_) => FakeResponse(200, {'unread': bell, 'unread_active': bell}),
    );
    final container = _outboxContainer(backend, MemoryChatOutboxStore());
    addTearDown(container.dispose);
    await launch(container);
    final supportSub = container.listen(
      supportChatProvider,
      (_, _) {},
      fireImmediately: true,
    );
    final bellSub = container.listen(
      unreadNotificationsProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(supportSub.close);
    addTearDown(bellSub.close);
    await _waitReal(
      () =>
          container.read(supportChatProvider).value?.lastMessage != null ||
          backend.to('GET', '/api/support/chat').isNotEmpty,
    );
    await _waitReal(
      () => backend.to('GET', '/api/notifications/unread-count').isNotEmpty,
    );
    final live = container.read(liveUpdatesProvider)..bindAccount(42);
    unread = 2;
    body = 'Fresh answer';
    bell = 1;
    live.ingest({
      'type': 'support.message.new',
      'event_id': 'support-message-9',
      'message_id': 9,
    }, source: LiveEventSource.websocket);
    await _waitReal(
      () =>
          container.read(supportChatProvider).value?.unreadCount == 2 &&
          container.read(unreadNotificationsProvider).value == 1,
    );
    expect(
      container.read(supportChatProvider).value?.lastMessage?.body,
      'Fresh answer',
    );
  });

  testWidgets('a refused support send shows its copy and retrying keeps the '
      'same client_message_id', (tester) async {
    final requests = <Map<String, dynamic>>[];
    final backend = _supportBackend(deals: [_card(id: 7)]);
    backend.handle('POST', '/api/support/messages', (request) {
      requests.add(request.body);
      if (requests.length == 1) {
        return const FakeResponse(400, {
          'code': 'support_delivery_unknown',
          'detail': 'gone',
        });
      }
      return FakeResponse(
        201,
        _message(
          1,
          body: 'Still here',
          dealId: 7,
          clientMessageId: request.body['client_message_id'] as String?,
        ),
      );
    });
    await _pumpSupport(tester, backend, dealId: 7);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));

    await tester.enterText(find.byType(TextField), 'Still here');
    await tester.tap(find.byTooltip(l.chatSend));
    await _pumpUntil(
      tester,
      () =>
          requests.isNotEmpty &&
          find.text(l.supportDeliveryUnknown).evaluate().isNotEmpty,
    );
    expect(requests.single['deal_id'], 7);
    expect(find.text(l.supportDeliveryUnknown), findsOneWidget);
    expect(find.text(l.chatTryAgain), findsOneWidget);

    await tester.tap(find.text(l.chatTryAgain));
    await _pumpUntil(tester, () => requests.length == 2);
    await tester.pumpAndSettle();
    expect(requests[1]['client_message_id'], requests[0]['client_message_id']);
    expect(requests[1]['client_message_id'], isNotEmpty);
    expect(requests[1]['deal_id'], 7);
    expect(find.text(l.supportDeliveryUnknown), findsNothing);
  });

  testWidgets('opening support with a dealId carries it in the route', (
    tester,
  ) async {
    final backend = discoveryBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()));
    final container = discoveryContainer(backend);
    addTearDown(container.dispose);
    await launchPumped(tester, container);
    await pumpApp(
      tester,
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => context.openSupport(dealId: 9),
            child: const Text('open'),
          ),
        ),
      ),
      container: container,
      routed: true,
      extraRoutes: [marker(Routes.supportChat, '/chat/support')],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
    expect(find.textContaining('{dealId: 9}'), findsOneWidget);
  });

  testWidgets('a staff dispute button and the dispute card are one button', (
    tester,
  ) async {
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_member',
        deals: [
          _card(
            id: 7,
            canOpenDispute: true,
            disputeDeadline: '2099-12-24T11:00:00Z',
          ),
        ],
        messages: [
          _message(1, body: 'Broken', dealId: 7),
          _message(
            2,
            fromStaff: true,
            kind: 'button',
            button: 'open_dispute',
            dealId: 7,
          ),
        ],
      ),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportDisputeTitle), findsOneWidget);
    expect(find.text(l.dealActionDispute), findsOneWidget);
  });

  testWidgets('a long conversation opens on its newest message', (
    tester,
  ) async {
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_member',
        messages: [
          for (var id = 1; id <= 40; id++) _message(id, body: 'Message $id'),
        ],
      ),
    );
    expect(find.text('Message 40').hitTestable(), findsOneWidget);
    expect(find.text('Message 1'), findsNothing);
  });

  for (final (name, messages, choose, expected) in [
    (
      'the last message keeps its delivery',
      [
        _message(1, body: 'Broken', dealId: 7),
        _message(2, fromStaff: true, body: 'Sorry'),
      ],
      false,
      7,
    ),
    (
      'an own message about something else does not go back to a delivery',
      [
        _message(1, body: 'Broken', dealId: 7),
        _message(2, body: 'Another question'),
      ],
      false,
      null,
    ),
    (
      'a solved conversation starts from nothing',
      [
        _message(1, body: 'Broken', dealId: 7),
        _message(2, kind: 'solved', fromStaff: true),
      ],
      false,
      null,
    ),
    (
      'removing the card sends without a delivery',
      [_message(1, body: 'Broken', dealId: 7)],
      true,
      null,
    ),
  ]) {
    testWidgets('next message: $name', (tester) async {
      final backend = _supportBackend(
        state: 'waiting_member',
        deals: [_card(id: 7)],
        messages: messages,
      );
      Map<String, dynamic>? sent;
      backend.handle('POST', '/api/support/messages', (request) {
        sent = request.body;
        return FakeResponse(201, _message(9, body: 'Next'));
      });
      await _pumpSupport(tester, backend, dealId: choose ? 7 : null);
      final l = L.of(tester.element(find.byType(SupportChatScreen)));
      if (choose) await tester.tap(find.byTooltip(l.supportRemoveDelivery));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Next');
      await tester.pump();
      await tester.tap(find.byTooltip(l.chatSend));
      await _pumpUntil(tester, () => sent != null);
      expect(sent!['deal_id'], expected);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('French layout at 360 px', (tester) async {
    final deadline = DateTime.parse('2099-12-24T11:00:00Z').toLocal();
    final card = _card(
      id: 7,
      title: 'Petite boîte',
      canOpenDispute: true,
      disputeDeadline: '2099-12-24T11:00:00Z',
    );
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_us',
        deals: [card],
        messages: [_message(1, body: 'Où est mon colis ?', dealId: 7)],
      ),
      locale: const Locale('fr'),
      device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text('Support Wassla'), findsOneWidget);
    expect(find.text(supportHoursLine(l)), findsOneWidget);
    expect(find.text('Colis abîmé ou perdu ?'), findsOneWidget);
    expect(
      find.text(
        l.supportDisputeBody(
          'Karim',
          LocaleFormats.dateTime(const Locale('fr'), deadline),
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Ouvrir un litige'), findsOneWidget);
    expect(find.text('Message bien reçu'), findsOneWidget);
    expect(find.text(l.supportStateTodayBody), findsOneWidget);
    expect(
      find.text('Wassla ne demande jamais votre code secret.'),
      findsOneWidget,
    );
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.text('Petite boîte, Jijel → Paris'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Arabic layout at 360 px is right to left', (tester) async {
    installPhotoCache(PhotoCacheBehavior.serve);
    final card = _card(
      id: 7,
      title: 'علبة صغيرة',
      pickup: 'جيجيل',
      delivery: 'باريس',
      other: 'كريم',
      dispute: {'id': 50, 'status': 'open', 'active': true},
    );
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_member',
        deals: [card],
        messages: [
          _message(
            1,
            body: 'إليك الزاوية عن قرب.',
            dealId: 7,
            evidence: 'offer',
            photo: {
              'url': 'https://media.test/ar-evidence.jpg?sig=1',
              'width': 800,
              'height': 600,
            },
          ),
        ],
      ),
      locale: const Locale('ar'),
      device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
    );
    await settlePhotos(tester);
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(
      Directionality.of(tester.element(find.byType(SupportChatScreen))),
      TextDirection.rtl,
    );
    expect(find.text('دعم Wassla'), findsOneWidget);
    expect(find.text('بخصوص نزاعك، علبة صغيرة'), findsOneWidget);
    expect(find.text('محادثة خاصة. لا يراها كريم.'), findsOneWidget);
    expect(find.text('إضافة هذه الصورة إلى الأدلة؟'), findsOneWidget);
    expect(find.text(l.supportEvidenceBody('كريم')), findsOneWidget);
    expect(find.text('أضفها إلى الأدلة'), findsOneWidget);
    expect(find.text('أبقها خاصة'), findsOneWidget);
    expect(find.text('لا تطلب منك Wassla رمزك السري أبدًا.'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.text('علبة صغيرة، من جيجيل إلى باريس'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('text scale 2.0 does not break the start or the conversation', (
    tester,
  ) async {
    const large = DeviceProfile(
      name: '360x760 @2.0',
      size: Size(360, 760),
      textScale: 2.0,
    );
    final card = _card(
      id: 7,
      canOpenDispute: true,
      disputeDeadline: '2099-12-24T11:00:00Z',
    );
    await _pumpSupport(
      tester,
      _supportBackend(
        state: 'waiting_us',
        deals: [
          card,
          _card(id: 8, title: 'Documents', category: 'documents'),
        ],
        messages: [_message(1, body: 'A message', dealId: 7)],
      ),
      device: large,
    );
    final l = L.of(tester.element(find.byType(SupportChatScreen)));
    expect(find.text(l.supportSafetyNote), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text(l.dealActionDispute), findsOneWidget);
    expect(find.text(l.supportDisputeTitle), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 800));
    await tester.pumpAndSettle();
    expect(find.text('A message'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pumpSupport(
      tester,
      _supportBackend(deals: [_card(id: 7)]),
      device: large,
    );
    expect(
      find.text('Hello Amina! Tell us what’s wrong. A photo helps too.'),
      findsOneWidget,
    );
    expect(find.text(l.supportSafetyNote), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('screenshots: support chat, ${locale.languageCode}', (
      tester,
    ) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final ar = locale.languageCode == 'ar';
      Map<String, dynamic> parcel({
        bool canOpenDispute = false,
        Map<String, dynamic>? dispute,
      }) => _card(
        id: 7,
        title: ar ? 'علبة صغيرة' : 'Small box',
        pickup: ar ? 'جيجيل' : 'Jijel',
        delivery: ar ? 'باريس' : 'Paris',
        other: ar ? 'كريم' : 'Karim',
        canOpenDispute: canOpenDispute,
        disputeDeadline: canOpenDispute ? '2099-12-24T11:00:00Z' : null,
        dispute: dispute,
      );
      final broken = _message(
        1,
        body: ar ? 'وصلت العلبة مكسورة.' : 'The box arrived broken.',
        dealId: 7,
      );
      final answer = _message(
        2,
        fromStaff: true,
        body: ar
            ? 'نأسف لذلك. افتح نزاعًا وسنتابع الأمر.'
            : 'Sorry about that. Open a dispute and we will look into it.',
        dealId: 7,
      );
      final photo = _message(
        3,
        dealId: 7,
        evidence: 'offer',
        photo: {
          'url': 'https://media.test/box.jpg?sig=1',
          'width': 800,
          'height': 600,
        },
      );
      for (final (name, backend, dealId) in [
        (
          'start',
          _supportBackend(
            deals: [
              parcel(canOpenDispute: true),
              _card(
                id: 8,
                title: ar ? 'وثائق' : 'Documents',
                category: 'documents',
                other: ar ? 'سارة' : 'Sarah',
                role: 'traveler',
                status: 'in_transit',
              ),
            ],
          ),
          null,
        ),
        ('attached', _supportBackend(deals: [parcel(canOpenDispute: true)]), 7),
        (
          'waiting',
          _supportBackend(
            state: 'waiting_us',
            deals: [parcel(canOpenDispute: true)],
            messages: [broken],
          ),
          null,
        ),
        (
          'button',
          _supportBackend(
            state: 'waiting_member',
            deals: [parcel(canOpenDispute: true)],
            messages: [
              broken,
              answer,
              _message(
                3,
                fromStaff: true,
                kind: 'button',
                button: 'open_dispute',
                dealId: 7,
              ),
            ],
          ),
          null,
        ),
        (
          'evidence',
          _supportBackend(
            state: 'waiting_us',
            isOpen: false,
            deals: [
              parcel(dispute: {'id': 50, 'status': 'open', 'active': true}),
            ],
            messages: [broken, photo],
          ),
          null,
        ),
        (
          'solved',
          _supportBackend(
            state: 'solved',
            deals: [parcel()],
            messages: [
              broken,
              answer,
              _message(3, fromStaff: true, kind: 'solved'),
            ],
          ),
          null,
        ),
        (
          'off',
          _supportBackend(
            enabled: false,
            state: 'solved',
            deals: [parcel()],
            messages: [broken, answer],
          ),
          null,
        ),
      ]) {
        final boundary = GlobalKey();
        await _pumpSupport(
          tester,
          backend,
          dealId: dealId,
          locale: locale,
          device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
          captureBoundary: boundary,
        );
        await settlePhotos(tester);
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(
          tester,
          boundary,
          'support_${name}_${locale.languageCode}',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
