/// Every way into Wassla Support, the two dispute notices, the reserved name
/// error, and the large-text layouts in French and Arabic.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/auth/social_sign_in.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/session_core.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/chat.dart';
import 'package:shiptrip/features/auth/account_name_screen.dart';
import 'package:shiptrip/features/auth/sign_up_screen.dart';
import 'package:shiptrip/features/chat/chat_outbox.dart';
import 'package:shiptrip/features/chat/chat_thread_screen.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/delivery_screen.dart';
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/disputes/dispute_open_screen.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/problems/problem_widgets.dart';
import 'package:shiptrip/features/profile/delete_account_screen.dart';
import 'package:shiptrip/features/profile/profile_screen.dart';
import 'package:shiptrip/features/support/support_widgets.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'phase8fa_journey_screens_test.dart' show journeyFixture;
import 'support/chat_outbox_store.dart';
import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fake_social_sign_in.dart';
import 'support/harness.dart';
import 'support/ux_screenshots.dart';

const _viewerId = 42;
const _large360 = DeviceProfile(
  name: '360x760 @2.0',
  size: Size(360, 760),
  textScale: 2.0,
);
const _tall = DeviceProfile(name: 'tall', size: Size(412, 2400));

L _l(WidgetTester tester) => L.of(tester.element(find.byType(Scaffold).first));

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

ProviderContainer _container(FakeBackend backend, {SessionCore? session}) {
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(FakeTokenStore()),
      sessionCoreProvider.overrideWithValue(session ?? backend.session),
      fakeApiClient(backend),
      pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
      chatOutboxStoreProvider.overrideWithValue(MemoryChatOutboxStore()),
      socialSignInProvider.overrideWithValue(
        FakeSocialSignIn(offersGoogle: false, offersApple: false),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Map<String, dynamic> _deal({
  bool sender = true,
  String status = 'picked_up',
  List<String> availableActions = const ['open_dispute'],
  String pickupConfirmedAt = '2026-12-20T10:00:00Z',
  String? protectionEndsAt = '2099-12-24T11:00:00Z',
}) {
  final senderId = sender ? _viewerId : 99;
  final travelerId = sender ? 99 : _viewerId;
  return {
    'id': 7,
    'match_id': 7,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'status': status,
    'is_legacy': false,
    'leg_allocations': <Object>[],
    'activity_state': 'active',
    'pickup_city': 'Jijel',
    'delivery_city': 'Paris',
    'pickup_confirmed_at': pickupConfirmedAt,
    'funded_at': '2026-12-17T09:00:00Z',
    'tracking_number': 'WSL-7K3M9QXD',
    'available_actions': availableActions,
    'protection_ends_at': protectionEndsAt,
    'counterparty': {
      'id': sender ? travelerId : senderId,
      'name': sender ? 'Karim' : 'Sarah',
      'photo': null,
      'public_profile_id': 'prof-karim',
    },
    'parcel': {'title': 'Small box', 'category': 'small_box', 'weight_kg': 2.5},
  };
}

Map<String, dynamic> _problems() => {
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'viewer_role': 'sender',
  'no_show_kind': 'traveler_no_show',
  'can_report_no_show': false,
  'no_show_reason': 'pickup_time_not_reached',
  'no_show_available_at': null,
  'reportable_kinds': ['parcel_mismatch', 'other'],
  'claimable_kinds': <Object>[],
  'photo_kinds': <Object>[],
  'results': <Object>[],
};

FakeBackend _dealBackend(Map<String, dynamic> deal) => discoveryBackend()
  ..on('GET', '/api/deals/7', FakeResponse(200, deal))
  ..on('GET', '/api/deals/7/problems', FakeResponse(200, _problems()))
  ..on(
    'GET',
    '/api/deals/7/schedule-change',
    const FakeResponse(200, {
      'deal_id': 7,
      'tracking_number': null,
      'change': null,
    }),
  );

const _fullNameError = "This name can't be used. Please use your own name.";

Map<String, dynamic> _thread() => {
  'match_id': 7,
  'deal_id': 7,
  'counterparty_id': 99,
  'counterparty_name': 'Karim',
  'counterparty_photo': null,
  'counterparty_profile_id': 'prof-karim',
  'counterparty_deleted': false,
  'viewer_role': 'sender',
  'parcel': {'title': 'Small box', 'category': 'small_box'},
  'pickup_city': 'Jijel',
  'delivery_city': 'Paris',
  'route': 'Jijel - Paris',
  'status': 'accepted',
  'can_send': true,
  'blocked_by_me': false,
  'unread_count': 0,
  'last_message': 'I am at the door.',
  'last_message_at': '2026-12-23T10:58:00Z',
  'last_message_removed': false,
};

FakeBackend _chatBackend({bool? staffCanRead}) => discoveryBackend()
  ..on('GET', '/api/chat/threads', FakeResponse(200, [_thread()]))
  ..on(
    'GET',
    '/api/matches/7/chat-eligibility',
    FakeResponse(200, {
      'eligible': true,
      'reason': 'ok',
      'match_id': 7,
      'blocked_by_me': false,
      'staff_can_read': ?staffCanRead,
    }),
  )
  ..on(
    'GET',
    '/api/matches/7/chat/messages',
    const FakeResponse(200, {
      'count': 1,
      'results': [
        {
          'id': 1,
          'match_id': 7,
          'sender_id': 99,
          'body': 'I am at the door.',
          'removed': false,
          'photo': null,
          'photo_expired': false,
          'created_at': '2026-12-23T10:58:00Z',
          'read_at': null,
        },
      ],
      'has_more': false,
      'next': null,
      'oldest_id': 1,
      'latest_id': 1,
    }),
  );

Map<String, dynamic> _dispute() => {
  'id': 9,
  'public_reference': 'DS-108',
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'deal_status': 'completed',
  'status': 'open',
  'category': 'damaged',
  'reason_text': 'The box arrived crushed.',
  'opened_by_id': _viewerId,
  'opened_by_role': 'sender',
  'opened_at': '2026-12-21T12:00:00Z',
  'protection_ends_at': '2026-12-23T10:00:00Z',
  'resolution': null,
  'sender_refund_eur_cents': 0,
  'traveler_payout_eur_cents': 0,
  'platform_fee_eur_cents': 0,
  'collected_total_eur_cents': 3500,
  'resolution_note': null,
  'resolved_at': null,
  'closed_at': null,
  'payout_frozen': true,
  'payout_already_settled': false,
  'evidence': <Object>[],
  'events': <Object>[],
};

FakeBackend _disputeBackend({String status = 'completed'}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/deals/7', FakeResponse(200, _deal(status: status)))
  ..on('GET', '/api/disputes/9', FakeResponse(200, _dispute()));

void main() {
  loadUxScreenshotFonts();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('every entry point opens the support chat', () {
    testWidgets('delivery screen: the recipient conflict button', (
      tester,
    ) async {
      final deal = _deal(status: 'delivery_ready', availableActions: const [])
        ..['recipient'] = {
          'full_name': 'Amina Recipient',
          'email': 'recipient@example.invalid',
          'phone': '+213555000111',
          'delivery_note': '',
          'revision': 1,
          'updated_at': '2026-12-17T09:10:00Z',
          'communication_language': 'en',
        }
        ..['handover'] = {
          'deal_status': 'delivery_ready',
          'pickup_confirmed_at': '2026-12-20T10:00:00Z',
          'delivery_code_available_at': '2026-12-20T10:30:00Z',
          'delivery_code_released_at': '2026-12-20T10:30:00Z',
          'delivery_confirmed_at': null,
          'in_delivery_code_buffer': false,
          'pickup': {'exists': true, 'status': 'used'},
          'delivery': {'exists': true, 'status': 'active'},
          'can_reveal_pickup_code': false,
          'can_reveal_delivery_code': true,
          'traveler_can_view_delivery_code': false,
          'can_submit_pickup_code': false,
          'can_submit_delivery_code': false,
        };
      final backend = discoveryBackend()
        ..on('GET', '/api/deals/7', FakeResponse(200, deal))
        ..on(
          'GET',
          '/api/deals/7/handover/delivery-code',
          const FakeResponse(409, {'code': 'recipient_email_unavailable'}),
        );
      await pumpDiscovery(
        tester,
        const DeliveryScreen(dealId: 7),
        backend,
        device: _tall,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      await tester.ensureVisible(find.text(l.deliveryCodeReveal));
      await tester.tap(find.text(l.deliveryCodeReveal));
      await tester.pumpAndSettle();
      expect(find.text(l.actionContactSupport), findsOneWidget);
      await tester.tap(find.text(l.actionContactSupport));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
      expect(find.textContaining('{dealId: 7}'), findsOneWidget);
    });

    testWidgets('profile: the help row opens the chat with no delivery', (
      tester,
    ) async {
      await pumpDiscovery(
        tester,
        const ProfileScreen(),
        discoveryBackend(),
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      await tester.scrollUntilVisible(find.text(l.actionContactSupport), 200);
      await tester.tap(find.text(l.actionContactSupport));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
      expect(find.textContaining('dealId'), findsNothing);
    });

    testWidgets('journey detail: the staff-paused banner', (tester) async {
      final journey = journeyFixture(status: 'active')
        ..['pause'] = {
          'paused': true,
          'paused_at': '2026-10-02T09:00:00Z',
          'paused_by_staff': true,
        };
      final backend = discoveryBackend()
        ..on('GET', '/api/journeys/7', FakeResponse(200, journey))
        ..on(
          'GET',
          '/api/journeys/7/progress',
          const FakeResponse(200, {
            'journey_id': 7,
            'status': 'active',
            'legs': <Object>[],
          }),
        )
        ..on(
          'GET',
          '/api/journeys/7/schedule-changes',
          const FakeResponse(200, {'results': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          const FakeResponse(200, {'candidates': <Object>[]}),
        );
      await pumpDiscovery(
        tester,
        const JourneyDetailScreen(journeyId: 7),
        backend,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      expect(find.text(l.actionContactSupport), findsOneWidget);
      await tester.tap(find.text(l.actionContactSupport));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
      expect(find.textContaining('dealId'), findsNothing);
    });

    testWidgets('delivery help sheet: the support row attaches the delivery', (
      tester,
    ) async {
      final backend = _dealBackend(_deal(status: 'funded'));
      await pumpDiscovery(
        tester,
        const DealScreen(dealId: 7),
        backend,
        device: _tall,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      await tester.tap(find.byType(DeliveryHelpLink));
      await tester.pumpAndSettle();
      expect(find.text(l.supportWriteTitle), findsOneWidget);
      expect(find.text(l.supportDeliveryAttached), findsOneWidget);
      await tester.ensureVisible(find.text(l.supportWriteTitle));
      await tester.tap(find.text(l.supportWriteTitle));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
      expect(find.textContaining('{dealId: 7}'), findsOneWidget);
    });

    testWidgets('chat menu: Get help reaches support with the delivery', (
      tester,
    ) async {
      final deal = _deal(status: 'funded');
      final backend = _chatBackend()
        ..on('GET', '/api/deals', FakeResponse(200, [deal]))
        ..on('GET', '/api/deals/7/problems', FakeResponse(200, _problems()));
      await pumpDiscovery(
        tester,
        const ChatThreadScreen(matchId: 7, dealId: 7),
        backend,
        device: _tall,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      await tester.tap(find.byTooltip(l.chatMenuTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.chatGetHelp));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(l.supportWriteTitle));
      await tester.tap(find.text(l.supportWriteTitle));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
      expect(find.textContaining('{dealId: 7}'), findsOneWidget);
    });

    testWidgets('dispute open: the not-allowed support button', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _deal(
              status: 'funded',
              availableActions: const [],
              pickupConfirmedAt: '',
            ),
          ),
        );
      await pumpDiscovery(
        tester,
        const DisputeOpenScreen(dealId: 7),
        backend,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      await tester.ensureVisible(find.text(l.actionContactSupport));
      await tester.tap(find.text(l.actionContactSupport));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
      expect(find.textContaining('{dealId: 7}'), findsOneWidget);
    });

    testWidgets('dispute page: the support row attaches the delivery', (
      tester,
    ) async {
      await pumpDiscovery(
        tester,
        const DisputeDetailScreen(disputeId: 9),
        _disputeBackend(),
        device: _tall,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      expect(find.text(l.supportWriteTitle), findsOneWidget);
      expect(find.text(l.supportOnlyWeRead('Karim')), findsOneWidget);
      await tester.ensureVisible(find.text(l.supportWriteTitle));
      await tester.tap(find.text(l.supportWriteTitle));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.supportChat}'), findsOneWidget);
      expect(find.textContaining('{dealId: 7}'), findsOneWidget);
    });
  });

  group('email stays for people outside the chat', () {
    testWidgets('a signed-out visitor on Profile writes by email', (
      tester,
    ) async {
      final opened = <String>[];
      _stubMail(tester, opened);
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/support',
          const FakeResponse(200, {'email': 'help@example.test'}),
        );
      await pumpDiscovery(
        tester,
        const ProfileScreen(),
        backend,
        guest: true,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      await tester.scrollUntilVisible(find.text(l.actionContactSupport), 200);
      await tester.tap(find.text(l.actionContactSupport));
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      expect(opened.single, startsWith('mailto:help@example.test?subject='));
      expect(find.textContaining('at ${Routes.supportChat}'), findsNothing);
    });

    testWidgets('the delete-account screen keeps writing by email', (
      tester,
    ) async {
      final opened = <String>[];
      _stubMail(tester, opened);
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/me/deletion',
          const FakeResponse(200, {
            'blockers': <Object>[],
            'password_required': false,
            'apple_authorization_required': true,
            'google_authorization_required': false,
            'request': null,
          }),
        )
        ..on(
          'GET',
          '/api/support',
          const FakeResponse(200, {'email': 'help@example.test'}),
        );
      final container = _container(backend);
      await launchPumped(tester, container);
      await pumpApp(
        tester,
        const DeleteAccountScreen(),
        container: container,
        routed: true,
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      await tester.pumpAndSettle();
      final l = _l(tester);
      expect(find.text(l.deleteAccountAppleElsewhereTitle), findsOneWidget);
      await tester.ensureVisible(find.text(l.actionContactSupport));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionContactSupport));
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      expect(opened.single, startsWith('mailto:help@example.test?subject='));
      expect(find.textContaining('at ${Routes.supportChat}'), findsNothing);
    });
  });

  group('the dispute lines appear only when they should', () {
    test('staff_can_read is parsed, missing means false', () {
      expect(
        ChatEligibility.fromJson(const {
          'eligible': true,
          'reason': 'ok',
          'match_id': 7,
        }).staffCanRead,
        isFalse,
      );
      expect(
        ChatEligibility.fromJson(const {
          'eligible': true,
          'reason': 'ok',
          'match_id': 7,
          'staff_can_read': false,
        }).staffCanRead,
        isFalse,
      );
      expect(
        ChatEligibility.fromJson(const {
          'eligible': true,
          'reason': 'ok',
          'match_id': 7,
          'staff_can_read': true,
        }).staffCanRead,
        isTrue,
      );
    });

    testWidgets('the chat notice shows when staff can read', (tester) async {
      await pumpDiscovery(
        tester,
        const ChatThreadScreen(matchId: 7, dealId: 7),
        _chatBackend(staffCanRead: true),
        extraRoutes: [marker(Routes.supportChat, '/chat/support')],
      );
      final l = _l(tester);
      expect(find.text(l.chatStaffCanReadTitle), findsOneWidget);
    });

    testWidgets('the chat notice is hidden without staff_can_read', (
      tester,
    ) async {
      await pumpDiscovery(
        tester,
        const ChatThreadScreen(matchId: 7, dealId: 7),
        _chatBackend(),
      );
      final l = _l(tester);
      expect(find.text(l.chatStaffCanReadTitle), findsNothing);
    });

    testWidgets('the dispute form warns and the closed form does not', (
      tester,
    ) async {
      await pumpDiscovery(
        tester,
        const DisputeOpenScreen(dealId: 7),
        discoveryBackend()
          ..on('GET', '/api/deals/7', FakeResponse(200, _deal())),
      );
      var l = _l(tester);
      expect(find.text(l.disputeChatReadNotice('Karim')), findsOneWidget);

      await pumpDiscovery(
        tester,
        const DisputeOpenScreen(dealId: 7),
        discoveryBackend()..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _deal(
              status: 'funded',
              availableActions: const [],
              pickupConfirmedAt: '',
            ),
          ),
        ),
      );
      l = _l(tester);
      expect(find.text(l.disputeChatReadNotice('Karim')), findsNothing);
    });
  });

  group('name_reserved in the three languages', () {
    const expected = {
      'en': _fullNameError,
      'fr': 'Ce nom ne peut pas être utilisé. Utilisez votre propre nom.',
      'ar': 'لا يمكن استخدام هذا الاسم. استخدم اسمك الخاص.',
    };

    for (final entry in expected.entries) {
      final locale = Locale(entry.key);

      testWidgets('sign-up shows it in ${entry.key}', (tester) async {
        final backend = discoveryBackend()
          ..on(
            'POST',
            '/api/auth/sign-up',
            const FakeResponse(400, {
              'full_name': [_fullNameError],
            }),
          );
        final container = _container(
          backend,
          session: coreFor(backend, signedIn: false),
        );
        await launchPumped(tester, container);
        await pumpApp(
          tester,
          const SignUpScreen(),
          container: container,
          locale: locale,
        );
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Wassla Support');
        await tester.enterText(fields.at(1), 'someone@example.com');
        await tester.enterText(fields.at(2), 'correct horse battery');
        await tester.enterText(fields.at(3), '+213555000111');
        final box = find.byType(Checkbox);
        await tester.ensureVisible(box);
        await tester.tap(box);
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(SignUpScreen)));
        await tester.tap(find.widgetWithText(AppButton, l.authSignUp));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget);
      });

      testWidgets('the name edit screen shows it in ${entry.key}', (
        tester,
      ) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/me',
            FakeResponse(200, {...meFixture(), 'full_name': ''}),
          )
          ..on(
            'PATCH',
            '/api/me',
            const FakeResponse(400, {
              'full_name': [_fullNameError],
            }),
          );
        final container = _container(backend);
        await launchPumped(tester, container);
        await pumpApp(
          tester,
          const AccountNameScreen(),
          container: container,
          locale: locale,
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(AccountNameScreen)));
        await tester.enterText(find.byType(TextFormField), 'Wassla Support');
        await tester.tap(find.widgetWithText(AppButton, l.actionContinue));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget);
      });
    }
  });

  group('French and Arabic at 360 px, text scale 2.0', () {
    for (final locale in const [Locale('fr'), Locale('ar')]) {
      testWidgets('help sheet in ${locale.languageCode}', (tester) async {
        await pumpDiscovery(
          tester,
          const DealScreen(dealId: 7),
          _dealBackend(_deal(status: 'funded')),
          locale: locale,
          device: _large360,
        );
        await tester.tap(find.byType(DeliveryHelpLink));
        await tester.pumpAndSettle();
        final l = _l(tester);
        await tester.ensureVisible(find.text(l.supportWriteTitle));
        await tester.pumpAndSettle();
        expect(find.text(l.supportWriteTitle), findsOneWidget);
        expect(find.text(l.supportDeliveryAttached), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('dispute page in ${locale.languageCode}', (tester) async {
        await pumpDiscovery(
          tester,
          const DisputeDetailScreen(disputeId: 9),
          _disputeBackend(),
          locale: locale,
          device: _large360,
        );
        final l = _l(tester);
        await tester.ensureVisible(find.text(l.supportWriteTitle));
        await tester.pumpAndSettle();
        expect(find.text(l.supportOnlyWeRead('Karim')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('dispute form in ${locale.languageCode}', (tester) async {
        await pumpDiscovery(
          tester,
          const DisputeOpenScreen(dealId: 7),
          discoveryBackend()
            ..on('GET', '/api/deals/7', FakeResponse(200, _deal())),
          locale: locale,
          device: _large360,
        );
        final l = _l(tester);
        expect(find.text(l.disputeChatReadNotice('Karim')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('chat dispute notice in ${locale.languageCode}', (
        tester,
      ) async {
        await pumpDiscovery(
          tester,
          const ChatThreadScreen(matchId: 7, dealId: 7),
          _chatBackend(staffCanRead: true),
          locale: locale,
          device: _large360,
        );
        final l = _l(tester);
        expect(find.text(l.chatStaffCanReadTitle), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('screenshots: ways to support, ${locale.languageCode}', (
      tester,
    ) async {
      for (final (name, screen, backend) in [
        (
          'help',
          const DealScreen(dealId: 7),
          _dealBackend(_deal(status: 'funded')),
        ),
        ('dispute', const DisputeDetailScreen(disputeId: 9), _disputeBackend()),
        (
          'dispute_form',
          const DisputeOpenScreen(dealId: 7),
          discoveryBackend()
            ..on('GET', '/api/deals/7', FakeResponse(200, _deal())),
        ),
        (
          'dispute_chat',
          const ChatThreadScreen(matchId: 7, dealId: 7),
          _chatBackend(staffCanRead: true),
        ),
      ]) {
        final boundary = GlobalKey();
        await pumpDiscovery(
          tester,
          screen,
          backend,
          locale: locale,
          device: const DeviceProfile(name: '360x760', size: Size(360, 760)),
          captureBoundary: boundary,
        );
        final target = switch (name) {
          'help' => find.byType(DeliveryHelpLink),
          'dispute' => find.byType(SupportEntryRow),
          _ => null,
        };
        if (target != null) await tester.ensureVisible(target);
        if (name == 'help') await tester.tap(target!);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(
          tester,
          boundary,
          'support_entry_${name}_${locale.languageCode}',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
