/// UX redesign phase 4A: messages, conversation context and notifications.
///
/// The inbox names the parcel, route and perspective of each conversation;
/// the conversation shows a collapsible delivery strip and its menu; the
/// notification inbox adds the parcel and first name when the shared lists
/// are already loaded. English and Arabic RTL at 360 x 760, 1.3x text.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/features/chat/chat_list_screen.dart';
import 'package:shiptrip/features/chat/chat_thread_screen.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _largePhone = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);

Map<String, dynamic> _thread({
  required int matchId,
  required int dealId,
  required String viewerRole,
  required String parcelTitle,
  required String category,
  required String pickupCity,
  required String deliveryCity,
  String counterparty = 'Karim',
  String? profileId = 'profile-karim',
  String lastMessage = 'I will be there at the airport.',
  String lastMessageAt = '2026-12-16T10:15:00Z',
  int unread = 0,
  bool canSend = true,
}) => {
  'match_id': matchId,
  'deal_id': dealId,
  'counterparty_id': 99,
  'counterparty_name': counterparty,
  'counterparty_photo': null,
  'counterparty_profile_id': profileId,
  'counterparty_deleted': false,
  'viewer_role': viewerRole,
  'parcel': {'title': parcelTitle, 'category': category},
  'pickup_city': pickupCity,
  'delivery_city': deliveryCity,
  'route': '$pickupCity - $deliveryCity',
  'status': 'accepted',
  'can_send': canSend,
  'blocked_by_me': false,
  'unread_count': unread,
  'last_message': lastMessage,
  'last_message_at': lastMessageAt,
  'last_message_removed': false,
};

Map<String, dynamic> _deal({
  required int id,
  int senderId = 42,
  int travelerId = 99,
  String status = 'funded',
  String title = 'Winter clothes',
  String category = 'clothing',
  String pickup = 'Paris',
  String delivery = 'Algiers',
  String counterparty = 'Karim',
  Map<String, dynamic> attention = const {'can_reveal_pickup_code': true},
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'status': status,
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'activity_state': 'active',
  'pickup_city': pickup,
  'delivery_city': delivery,
  'counterparty': {
    'id': senderId == 42 ? travelerId : senderId,
    'name': counterparty,
  },
  'parcel': {'title': title, 'category': category, 'weight_kg': '2.0'},
  'attention': {
    'can_reveal_pickup_code': false,
    'can_submit_pickup_code': false,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'can_rate': false,
    ...attention,
  },
  'funded_at': '2026-12-01T09:00:00Z',
  'pickup_confirmed_at': null,
  'delivery_confirmed_at': null,
};

Map<String, dynamic> _message(
  int id, {
  int senderId = 99,
  String body = 'Hello',
}) => {
  'id': id,
  'match_id': 7,
  'sender_id': senderId,
  'body': body,
  'removed': false,
  'client_message_id': null,
  'created_at': '2026-12-16T10:00:00Z',
  'read_at': null,
};

Map<String, dynamic> _offerMatch({int awaitingUserId = 42}) => {
  'id': 77,
  'parcel_id': 31,
  'journey_id': 11,
  'sender_id': 99,
  'traveler_id': 42,
  'sender_name': 'Sarah',
  'traveler_name': 'Amina',
  'status': 'pending',
  'deal_id': null,
  'parcel': {
    'id': 31,
    'kind': 'delivery',
    'title': 'Documents',
    'category': 'documents',
    'origin': {
      'id': 1,
      'name': 'Paris',
      'display_label': 'Paris',
      'place_type': 'locality',
      'country_code': 'FR',
    },
    'destination': {
      'id': 2,
      'name': 'Algiers',
      'display_label': 'Algiers',
      'place_type': 'locality',
      'country_code': 'DZ',
    },
  },
  'latest_offer': {
    'id': 501,
    'match': 77,
    'status': 'pending',
    'awaiting_party': 'traveler',
    'awaiting_user_id': awaitingUserId,
    'allowed_actions': const ['accept', 'decline'],
    'expires_at': '2026-12-20T10:00:00Z',
    'currency': 'EUR',
    if (awaitingUserId == 42) ...{
      'traveler_reward_minor': 3000,
      'traveler_total_minor': 3000,
    } else ...{
      'sender_total_minor': 3500,
      'sender_total_with_boost_minor': 3500,
    },
  },
  'created_at': '2026-12-16T08:00:00Z',
};

Map<String, dynamic> _notification(
  int id,
  String channel,
  Map<String, dynamic> payload, {
  String? title,
  String about = '',
  String nextStep = '',
  bool unread = true,
}) => {
  'id': id,
  'channel': channel,
  'title': title ?? _defaultNoticeTitle(channel),
  'about': about,
  'next_step': nextStep,
  'payload': payload,
  'read_at': unread ? null : '2026-12-16T11:00:00Z',
  'created_at': '2026-12-16T10:00:00Z',
};

String _defaultNoticeTitle(String channel) => switch (channel) {
  'deal.problem_reported' => 'Karim reported a problem',
  'payment.captured' => 'Payment confirmed',
  'parcel.cancelled' => 'Your request was cancelled',
  'offer.created' => 'Sarah asks you to carry a parcel',
  'chat.message.new' => 'Sarah sent you a message',
  _ => 'Wassla update',
};

Map<String, dynamic> _problems() => {
  'deal_id': 7,
  'tracking_number': 'WSL-3NZ5FHHQ',
  'viewer_role': 'sender',
  'no_show_kind': 'traveler_no_show',
  'can_report_no_show': false,
  'no_show_reason': 'pickup_time_not_reached',
  'no_show_available_at': '2026-12-02T10:00:00Z',
  'reportable_kinds': const ['parcel_damaged', 'other'],
  'results': <Object>[],
};

FakeBackend _inboxBackend({List<Map<String, dynamic>>? threads}) {
  final rows = threads ?? _twoThreads();
  return discoveryBackend()
    ..on('GET', '/api/chat/threads', FakeResponse(200, rows));
}

List<Map<String, dynamic>> _twoThreads({bool arabic = false}) => [
  _thread(
    matchId: 11,
    dealId: 7,
    viewerRole: 'sender',
    parcelTitle: arabic ? 'ملابس شتوية' : 'Winter clothes',
    category: 'clothing',
    pickupCity: arabic ? 'باريس' : 'Paris',
    deliveryCity: arabic ? 'الجزائر' : 'Algiers',
    counterparty: arabic ? 'كريم' : 'Karim',
    unread: 2,
    lastMessage: arabic
        ? 'سأكون هناك في الساعة 18:00.'
        : 'I will be there at 18:00.',
  ),
  _thread(
    matchId: 12,
    dealId: 8,
    viewerRole: 'traveler',
    parcelTitle: arabic ? 'وثائق' : 'Documents',
    category: 'documents',
    pickupCity: arabic ? 'ليون' : 'Lyon',
    deliveryCity: arabic ? 'وهران' : 'Oran',
    counterparty: arabic ? 'كريم' : 'Karim',
    canSend: false,
    lastMessage: arabic ? 'أخبرني عندما تصل.' : 'Let me know when you arrive.',
    lastMessageAt: '2026-12-15T09:00:00Z',
  ),
];

FakeBackend _conversationBackend({
  Map<String, dynamic>? thread,
  List<Map<String, dynamic>>? deals,
  List<Map<String, dynamic>>? messages,
}) {
  final row =
      thread ??
      _thread(
        matchId: 7,
        dealId: 7,
        viewerRole: 'sender',
        parcelTitle: 'Winter clothes',
        category: 'clothing',
        pickupCity: 'Paris',
        deliveryCity: 'Algiers',
      );
  return discoveryBackend()
    ..on('GET', '/api/chat/threads', FakeResponse(200, [row]))
    ..on('GET', '/api/deals', FakeResponse(200, deals ?? [_deal(id: 7)]))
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
        'count': (messages ?? [_message(1)]).length,
        'results':
            messages ??
            [
              _message(1, body: 'Hello, I will be there at 18:00.'),
              _message(2, senderId: 42, body: 'Perfect, see you then.'),
            ],
        'has_more': false,
        'next': null,
        'oldest_id': 1,
        'latest_id': 2,
      }),
    )
    ..on('GET', '/api/deals/7/problems', FakeResponse(200, _problems()));
}

FakeBackend _notificationsBackend({
  List<Map<String, dynamic>>? rows,
  List<Map<String, dynamic>>? deals,
  List<Map<String, dynamic>>? matches,
}) => discoveryBackend()
  ..on(
    'GET',
    '/api/notifications',
    FakeResponse(200, {
      'count': (rows ?? const []).length,
      'next': null,
      'results': rows ?? const <Object>[],
    }),
  )
  ..on('GET', '/api/deals', FakeResponse(200, deals ?? const <Object>[]))
  ..on('GET', '/api/matches', FakeResponse(200, matches ?? const <Object>[]));

/// Pumps one screen over [backend], signed in as the test member.
Future<L> _pumpScreen(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
}) async {
  final container = discoveryContainer(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    screen,
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [
      ...discoveryMarkers(),
      marker(Routes.deal, '/deals/:id'),
      marker(Routes.negotiation, '/matches/:id'),
    ],
    captureBoundary: captureBoundary,
  );
  await tester.pumpAndSettle();
  return lookupL(locale);
}

void main() {
  loadUxScreenshotFonts();

  group('Messages inbox', () {
    testWidgets(
      'one card per parcel: perspective, parcel, preview, unread and closed',
      (tester) async {
        final l = await _pumpScreen(
          tester,
          const ChatListScreen(),
          _inboxBackend(),
        );

        expect(find.text('Karim'), findsNWidgets(2));
        expect(find.text(l.perspectiveSending), findsOneWidget);
        expect(find.text(l.perspectiveCarrying), findsOneWidget);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text('Documents'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.text(l.chatClosedTitle), findsOneWidget);
        expect(find.text('I will be there at 18:00.'), findsOneWidget);
        expect(find.text('Let me know when you arrive.'), findsOneWidget);
        // The unread conversation is listed before the read one.
        expect(
          tester.getTopLeft(find.text('Winter clothes')).dy,
          lessThan(tester.getTopLeft(find.text('Documents')).dy),
        );
        // One tap opens the conversation, and says so to a screen reader.
        expect(
          find.bySemanticsLabel(
            'Karim, 2, Winter clothes, I will be there at 18:00.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('both rows stay distinct in Arabic', (tester) async {
      final l = await _pumpScreen(
        tester,
        const ChatListScreen(),
        _inboxBackend(),
        locale: const Locale('ar'),
        device: _largePhone,
      );

      expect(
        Directionality.of(tester.element(find.byType(ChatListScreen))),
        TextDirection.rtl,
      );
      expect(find.text(l.perspectiveSending), findsOneWidget);
      expect(find.text(l.perspectiveCarrying), findsOneWidget);
      expect(find.text('Winter clothes'), findsOneWidget);
      expect(find.text('Documents'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Conversation', () {
    testWidgets(
      'the card shows the parcel, its route and what is next, and opens the '
      'delivery; a keyboard takes its room',
      (tester) async {
        final l = await _pumpScreen(
          tester,
          const ChatThreadScreen(matchId: 7),
          _conversationBackend(),
        );

        expect(find.text('Winter clothes'), findsOneWidget);
        // English reads left to right: origin then destination.
        expect(
          tester.getCenter(find.text('Paris')).dx,
          lessThan(tester.getCenter(find.text('Algiers')).dx),
        );
        expect(find.text(l.situationMeetTraveler('Karim')), findsOneWidget);
        expect(find.text(l.chatNeverShareCodes), findsOneWidget);

        await tester.tap(find.text(l.situationMeetTraveler('Karim')));
        await tester.pumpAndSettle();
        expect(find.textContaining('at deal'), findsOneWidget);
        expect(find.textContaining('{id: 7}'), findsOneWidget);

        await pumpDiscovery(
          tester,
          const ChatThreadScreen(matchId: 7),
          _conversationBackend(),
          device: const DeviceProfile(name: 'small', size: Size(320, 568)),
          keyboardInset: 260,
        );
        expect(find.text('Winter clothes'), findsNothing);
        expect(find.text('Perfect, see you then.'), findsOneWidget);
        expect(find.byTooltip(l.chatSend), findsOneWidget);
        expect(find.text(l.chatNeverShareCodes), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Arabic mirrors the route of the card', (tester) async {
      await _pumpScreen(
        tester,
        const ChatThreadScreen(matchId: 7),
        _conversationBackend(),
        locale: const Locale('ar'),
      );
      // In Arabic the origin is on the right and the destination on the left.
      expect(
        tester.getCenter(find.text('Paris')).dx,
        greaterThan(tester.getCenter(find.text('Algiers')).dx),
      );
      // The route's arrow icon mirrors with the text direction.
      final arrow = tester.widget<Icon>(
        find.byIcon(Icons.arrow_forward_rounded).first,
      );
      expect(arrow.icon?.matchTextDirection, isTrue);
      final arrowX = tester
          .getCenter(find.byIcon(Icons.arrow_forward_rounded).first)
          .dx;
      expect(arrowX, lessThan(tester.getCenter(find.text('Paris')).dx));
      expect(arrowX, greaterThan(tester.getCenter(find.text('Algiers')).dx));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the header opens the public profile and the menu carries every action',
      (tester) async {
        final l = await _pumpScreen(
          tester,
          const ChatThreadScreen(matchId: 7),
          _conversationBackend(),
        );

        await tester.tap(find.text('Karim'));
        await tester.pumpAndSettle();
        expect(find.textContaining('at person'), findsOneWidget);
        expect(find.textContaining('{id: profile-karim}'), findsOneWidget);

        await _pumpScreen(
          tester,
          const ChatThreadScreen(matchId: 7),
          _conversationBackend(),
        );
        await tester.tap(find.byTooltip(l.chatMenuTitle));
        await tester.pumpAndSettle();
        expect(find.text(l.chatViewDelivery), findsWidgets);
        expect(find.text(l.chatViewProfile), findsOneWidget);
        expect(find.text(l.chatReportPersonTitle), findsOneWidget);
        expect(find.text(l.chatBlockAction), findsOneWidget);
        expect(find.text(l.chatGetHelp), findsOneWidget);
        expect(find.text(l.chatSafetySubtitle), findsOneWidget);

        await tester.tap(find.text(l.chatReportPersonTitle));
        await tester.pumpAndSettle();
        expect(find.text(l.chatReportPersonTitle), findsOneWidget);
        expect(find.text(l.listingReportReasonProhibited), findsOneWidget);
        expect(find.text(l.chatReportSend), findsOneWidget);
      },
    );

    testWidgets('the menu opens the offer when the thread has no deal', (
      tester,
    ) async {
      final row = _thread(
        matchId: 7,
        dealId: 0,
        viewerRole: 'sender',
        parcelTitle: 'Winter clothes',
        category: 'clothing',
        pickupCity: 'Paris',
        deliveryCity: 'Algiers',
      )..remove('deal_id');
      final backend = discoveryBackend()
        ..on('GET', '/api/chat/threads', FakeResponse(200, [row]))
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
          const FakeResponse(200, {
            'count': 0,
            'results': <Object>[],
            'has_more': false,
            'next': null,
          }),
        );
      final l = await _pumpScreen(
        tester,
        const ChatThreadScreen(matchId: 7),
        backend,
      );
      await tester.tap(find.byTooltip(l.chatMenuTitle));
      await tester.pumpAndSettle();
      expect(find.text(l.chatViewOffer), findsWidgets);
      await tester.tap(find.text(l.chatViewOffer).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('at negotiation'), findsOneWidget);
      expect(find.textContaining('{id: 7}'), findsOneWidget);
    });

    testWidgets(
      'the menu reports a person with a public profile through the listing report',
      (tester) async {
        final backend = _conversationBackend()
          ..on(
            'POST',
            '/api/discovery/reports',
            const FakeResponse(201, {'reported': true}),
          );
        final l = await _pumpScreen(
          tester,
          const ChatThreadScreen(matchId: 7),
          backend,
        );
        await tester.tap(find.byTooltip(l.chatMenuTitle));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.chatReportPersonTitle));
        await tester.pumpAndSettle();
        expect(find.text(l.chatReportPersonTitle), findsOneWidget);
        await tester.tap(find.text(l.chatReportReasonSpam));
        await tester.tap(find.text(l.chatReportSend));
        await tester.pumpAndSettle();
        final sent = backend.lastTo('POST', '/api/discovery/reports');
        expect(sent, isNotNull);
        expect(sent!.body, {
          'kind': 'profile',
          'public_id': 'profile-karim',
          'reason': 'spam',
          'note': '',
        });
        expect(find.text(l.chatReportSent), findsOneWidget);
      },
    );

    testWidgets(
      'without a public profile the person is reported through the latest '
      'message they sent',
      (tester) async {
        final backend =
            _conversationBackend(
              thread: _thread(
                matchId: 7,
                dealId: 7,
                viewerRole: 'sender',
                parcelTitle: 'Winter clothes',
                category: 'clothing',
                pickupCity: 'Paris',
                deliveryCity: 'Algiers',
                profileId: null,
              ),
            )..on(
              'POST',
              '/api/chat/messages/1/report',
              const FakeResponse(201, {'id': 1, 'status': 'open'}),
            );
        final l = await _pumpScreen(
          tester,
          const ChatThreadScreen(matchId: 7),
          backend,
        );
        await tester.tap(find.byTooltip(l.chatMenuTitle));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.chatReportPersonTitle));
        await tester.pumpAndSettle();
        expect(find.text(l.chatReportPersonTitle), findsOneWidget);
        expect(find.text(l.listingReportReasonProhibited), findsNothing);
        await tester.tap(find.text(l.chatReportReasonHarassment));
        await tester.tap(find.text(l.chatReportSend));
        await tester.pumpAndSettle();
        final sent = backend.lastTo('POST', '/api/chat/messages/1/report');
        expect(sent, isNotNull);
        expect(sent!.body, {
          'reason': 'harassment',
          'note': '',
          'block': false,
        });
        expect(find.text(l.chatReportSent), findsOneWidget);
      },
    );

    testWidgets('Get help opens the delivery help sheet', (tester) async {
      final l = await _pumpScreen(
        tester,
        const ChatThreadScreen(matchId: 7),
        _conversationBackend(),
      );
      await tester.tap(find.byTooltip(l.chatMenuTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.chatGetHelp));
      await tester.pumpAndSettle();
      // The same "Having a problem?" sheet as the delivery screens.
      expect(find.text(l.deliveryHelpWhatHappened), findsOneWidget);
      expect(find.text(l.problemKindParcelDamaged), findsOneWidget);
    });
  });

  group('Notifications', () {
    testWidgets(
      'the notice that waits for the person opens the page, with its parcel, '
      'route and one button; the tag marks the others that wait',
      (tester) async {
        final l = await _pumpScreen(
          tester,
          const NotificationsScreen(),
          _notificationsBackend(
            rows: [
              _notification(1, 'deal.problem_reported', const {'deal_id': 7}),
              _notification(2, 'payment.captured', const {'deal_id': 7}),
              _notification(3, 'parcel.cancelled', const {'parcel_id': 90}),
            ],
            deals: [_deal(id: 7)],
          ),
        );

        expect(find.text('Karim reported a problem'), findsOneWidget);
        expect(find.text(l.notificationsTitle), findsNothing);
        expect(find.text('Winter clothes'), findsOneWidget);
        expect(find.text('Paris'), findsOneWidget);
        expect(find.text('Algiers'), findsOneWidget);
        expect(find.text(l.notificationsEarlier), findsOneWidget);
        expect(find.text(l.notificationActionNeeded), findsOneWidget);
        expect(find.text('Your request was cancelled'), findsOneWidget);

        await tester.tap(find.text(l.notificationSeeIt));
        await tester.pumpAndSettle();
        expect(find.textContaining('at deal {id: 7}'), findsOneWidget);
      },
    );

    testWidgets('the same row shows the server text without the loaded lists', (
      tester,
    ) async {
      final l = await _pumpScreen(
        tester,
        const NotificationsScreen(),
        _notificationsBackend(
          rows: [
            _notification(
              1,
              'deal.problem_reported',
              const {'deal_id': 7},
              title: 'A problem was reported',
              about: 'Winter clothes · Paris → Algiers',
            ),
          ],
        ),
      );

      expect(find.text('A problem was reported'), findsOneWidget);
      expect(find.text('Winter clothes · Paris → Algiers'), findsOneWidget);
      expect(find.text('Winter clothes'), findsNothing);
      expect(find.text(l.notificationActionNeeded), findsNothing);
    });

    testWidgets(
      'an offer says who asks to carry the parcel, with its parcel and route',
      (tester) async {
        final l = await _pumpScreen(
          tester,
          const NotificationsScreen(),
          _notificationsBackend(
            rows: [
              _notification(
                1,
                'offer.created',
                const {'match_id': 77, 'offer_id': 501},
                title: 'Sarah asks you to carry a parcel',
                nextStep: 'Accept or decline.',
              ),
            ],
            matches: [_offerMatch()],
          ),
        );

        expect(find.text('Sarah asks you to carry a parcel'), findsOneWidget);
        expect(find.text('Accept or decline.'), findsOneWidget);
        expect(find.text('Documents'), findsOneWidget);
        expect(find.text('Paris'), findsOneWidget);
        expect(find.text('Algiers'), findsOneWidget);
        expect(find.text(l.notificationYouEarn('€30')), findsOneWidget);
        expect(find.text(l.notificationSeeAndReply), findsOneWidget);
        expect(find.textContaining('new price'), findsNothing);
      },
    );

    testWidgets('a payment received by the traveler shows the server title', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        const NotificationsScreen(),
        _notificationsBackend(
          rows: [
            _notification(1, 'payment.captured', const {
              'deal_id': 7,
              'match_id': 7,
            }, title: 'The parcel is paid: you can collect it'),
          ],
          deals: [
            _deal(
              id: 7,
              senderId: 99,
              travelerId: 42,
              counterparty: 'Sarah',
              attention: const {'can_submit_pickup_code': true},
            ),
          ],
        ),
      );

      expect(
        find.text('The parcel is paid: you can collect it'),
        findsOneWidget,
      );
    });
  });

  group('360 x 760, 1.3x text', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      testWidgets('inbox fits in $language', (tester) async {
        final l = await _pumpScreen(
          tester,
          const ChatListScreen(),
          _inboxBackend(),
          locale: locale,
          device: _largePhone,
        );
        expect(
          Directionality.of(tester.element(find.byType(ChatListScreen))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(l.perspectiveSending), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('conversation fits in $language', (tester) async {
        final l = await _pumpScreen(
          tester,
          const ChatThreadScreen(matchId: 7),
          _conversationBackend(),
          locale: locale,
          device: _largePhone,
        );
        expect(
          Directionality.of(tester.element(find.byType(ChatThreadScreen))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(l.situationMeetTraveler('Karim')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('notifications fit in $language', (tester) async {
        final problemTitle = language == 'ar'
            ? 'أبلغ كريم عن مشكلة'
            : 'Karim reported a problem';
        final l = await _pumpScreen(
          tester,
          const NotificationsScreen(),
          _notificationsBackend(
            rows: [
              _notification(1, 'deal.problem_reported', const {
                'deal_id': 7,
              }, title: problemTitle),
              _notification(2, 'offer.created', const {
                'match_id': 77,
                'offer_id': 501,
              }),
            ],
            deals: [_deal(id: 7)],
            matches: [_offerMatch()],
          ),
          locale: locale,
          device: _largePhone,
        );
        expect(
          Directionality.of(tester.element(find.byType(NotificationsScreen))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(problemTitle), findsOneWidget);
        expect(find.text(l.notificationActionNeeded), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('screenshots', () {
    testWidgets('messages-en', (tester) async {
      final boundary = GlobalKey();
      await _pumpScreen(
        tester,
        const ChatListScreen(),
        _inboxBackend(),
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'messages-en');
    });

    testWidgets('messages-ar', (tester) async {
      final boundary = GlobalKey();
      await _pumpScreen(
        tester,
        const ChatListScreen(),
        _inboxBackend(threads: _twoThreads(arabic: true)),
        locale: const Locale('ar'),
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'messages-ar');
    });

    testWidgets('conversation-en', (tester) async {
      final boundary = GlobalKey();
      await _pumpScreen(
        tester,
        const ChatThreadScreen(matchId: 7),
        _conversationBackend(),
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'conversation-en');
    });

    testWidgets('notifications-en', (tester) async {
      final boundary = GlobalKey();
      await _pumpScreen(
        tester,
        const NotificationsScreen(),
        _notificationsBackend(
          rows: [
            _notification(1, 'offer.created', const {
              'match_id': 77,
              'offer_id': 501,
            }),
            _notification(2, 'deal.problem_reported', const {'deal_id': 7}),
            _notification(3, 'payment.captured', const {'deal_id': 7}),
            _notification(4, 'chat.message.new', const {
              'match_id': 77,
              'sender_id': 99,
            }, unread: false),
          ],
          deals: [_deal(id: 7)],
          matches: [_offerMatch()],
        ),
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'notifications-en');
    });
  });
}

/// Messages inbox, conversation and notifications.
List<UxMatrixScreen> uxMessagesMatrixScreens() => [
  UxMatrixScreen(
    name: 'Messages inbox',
    pump: (tester, device, locale) async {
      await _pumpScreen(
        tester,
        const MatrixShell(currentIndex: 3, child: ChatListScreen()),
        _inboxBackend(),
        locale: locale,
        device: device,
      );
    },
    primary: (_, _, _) => find.text('Winter clothes'),
  ),
  UxMatrixScreen(
    name: 'Conversation',
    pump: (tester, device, locale) async {
      await _pumpScreen(
        tester,
        const ChatThreadScreen(matchId: 7),
        _conversationBackend(),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.byTooltip(l.chatSend),
  ),
  UxMatrixScreen(
    name: 'Notifications',
    pump: (tester, device, locale) async {
      await _pumpScreen(
        tester,
        const NotificationsScreen(),
        _notificationsBackend(
          rows: [
            _notification(1, 'deal.problem_reported', const {'deal_id': 7}),
          ],
          deals: [_deal(id: 7)],
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, _, _) => find.text('Karim reported a problem'),
  ),
];
