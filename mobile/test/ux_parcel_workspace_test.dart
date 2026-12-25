/// UX redesign phase 2, part B: the parcel workspace and the delivery screen.
///
/// The delivery screen reads as one layout for both perspectives: parcel
/// context, a status card with one next action, the counterparty and the
/// tracking the sender reads; the request workspace before a traveler is
/// booked says what the server allows and never pretends a booked parcel is
/// still looking for a traveler.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _large = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);
const _tall = DeviceProfile(name: 'tall', size: Size(360, 2000));

String _future() =>
    DateTime.now().toUtc().add(const Duration(days: 10)).toIso8601String();

Map<String, dynamic> _place(int id, String name, String country) => {
  'id': id,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'iata_code': null,
  'country_code': country,
  'parent_name': '',
  'matching_locality_id': id,
  'matching_locality_name': name,
};

Map<String, dynamic> _endpoint(String name, String zone) => {
  'kind': 'locality',
  'id': 1,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'time_zone': zone,
};

Map<String, dynamic> _route() => {
  'basis': 'funded_snapshot',
  'journey_id': 9,
  'legs': [
    {
      'leg_id': 101,
      'position': 0,
      'mode': 'FLIGHT',
      'depart_at': '2026-12-22T10:00:00Z',
      'arrive_at': '2026-12-22T13:00:00Z',
      'carries_parcel': true,
      'origin': _endpoint('Paris', 'Europe/Paris'),
      'destination': _endpoint('Algiers', 'Africa/Algiers'),
    },
  ],
  'handover_stops': <Object>[],
};

Map<String, dynamic> _deal({
  required bool sender,
  required String status,
  bool funded = true,
  bool recipient = true,
  bool canRevealPickup = false,
  bool canSubmitPickup = false,
  bool canRevealDelivery = false,
  bool canSubmitDelivery = false,
  bool inBuffer = false,
  String? pickupConfirmedAt,
  String? deliveryConfirmedAt,
  bool canRate = false,
  bool openIssue = false,
  String? deliveryCodeAvailableAt,
  Map<String, dynamic>? dispute,
  Map<String, dynamic>? terms,
  List<Map<String, dynamic>>? tracking,
  String? serverTime,
}) {
  final senderId = sender ? 42 : 99;
  final travelerId = sender ? 99 : 42;
  return {
    'id': 7,
    'match_id': 77,
    'delivery_request_id': 55,
    'journey_id': 9,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'status': status,
    'activity_state': status == 'completed' ? 'completed' : 'active',
    'is_legacy': false,
    'leg_allocations': <Object>[],
    'pickup_city': 'Paris',
    'delivery_city': 'Algiers',
    'counterparty': {
      'id': sender ? travelerId : senderId,
      'name': sender ? 'Karim' : 'Sarah',
      'photo': null,
      'public_profile_id': null,
    },
    'parcel': {
      'title': 'Winter clothes',
      'category': 'clothing',
      'weight_kg': '2.5',
    },
    'tracking_number': 'WSL-7K3M9QXD',
    'open_issue': openIssue,
    'funded_at': funded ? '2026-12-17T09:00:00Z' : null,
    'pickup_confirmed_at': pickupConfirmedAt,
    'delivery_code_available_at': deliveryCodeAvailableAt,
    'delivery_confirmed_at': deliveryConfirmedAt,
    'route': funded ? _route() : null,
    'terms': ?terms,
    'recipient': recipient
        ? (sender
              ? {
                  'full_name': 'Amina Recipient',
                  'email': 'recipient@example.invalid',
                  'phone': '+213555000111',
                  'revision': 1,
                  'updated_at': '2026-12-17T09:10:00Z',
                }
              : {'recorded': true})
        : null,
    'handover': {
      'deal_status': status,
      'in_delivery_code_buffer': inBuffer,
      'pickup': {'exists': false, 'status': 'unknown'},
      'delivery': {'exists': false, 'status': 'unknown'},
      'can_reveal_pickup_code': canRevealPickup,
      'can_submit_pickup_code': canSubmitPickup,
      'can_reveal_delivery_code': canRevealDelivery,
      'can_submit_delivery_code': canSubmitDelivery,
      'traveler_can_view_delivery_code': false,
      'delivery_code_available_at': deliveryCodeAvailableAt,
      'pickup_confirmed_at': pickupConfirmedAt,
      'delivery_confirmed_at': deliveryConfirmedAt,
    },
    'ratings': {
      'deal_id': 7,
      'state': canRate ? 'available' : 'expired',
      'viewer_role': sender ? 'sender' : 'traveler',
      'window_open': canRate,
      'can_rate': canRate,
      'submitted': false,
      'counterparty_submitted': false,
      'both_sides_submitted': false,
      'allowed_tags': <String>[],
      'ratings': <Object>[],
    },
    'dispute': ?dispute,
    'tracking': ?tracking,
    'server_time': ?serverTime,
  };
}

Map<String, dynamic> _problems({
  String role = 'sender',
  List<Map<String, dynamic>> results = const [],
}) => {
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'viewer_role': role,
  'no_show_kind': role == 'sender' ? 'traveler_no_show' : 'sender_unavailable',
  'can_report_no_show': false,
  'no_show_reason': 'pickup_time_not_reached',
  'no_show_available_at': null,
  'reportable_kinds': <String>[],
  'claimable_kinds': <String>[],
  'photo_kinds': <String>[],
  'results': results,
};

FakeBackend _dealBackend(
  Map<String, dynamic> deal, {
  bool sender = true,
  List<Map<String, dynamic>> problems = const [],
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/deals/7', FakeResponse(200, deal))
  ..on(
    'GET',
    '/api/deals/7/problems',
    FakeResponse(
      200,
      _problems(role: sender ? 'sender' : 'traveler', results: problems),
    ),
  )
  ..on(
    'GET',
    '/api/deals/7/schedule-change',
    const FakeResponse(200, {
      'deal_id': 7,
      'tracking_number': null,
      'change': null,
    }),
  );

Map<String, dynamic> _requestJson({
  String status = 'open',
  String title = 'Winter clothes',
}) => {
  'id': 42,
  'sender_id': 42,
  'target_traveler_id': null,
  'kind': 'delivery',
  'status': status,
  'schema_version': 3,
  'title': title,
  'description': '',
  'category': 'clothing',
  'fragile': false,
  'handling_notes': '',
  'actual_weight_kg': '2.5',
  'deadline_at': _future(),
  'traveler_reward_eur_cents': 3000,
  'pickup_place': _place(1, 'Paris', 'FR'),
  'delivery_place': _place(2, 'Algiers', 'DZ'),
  'pickup_location': null,
  'delivery_location': null,
  'media': <Object>[],
  'item_photo_media_id': null,
  'tracking_number': 'WSL-7K3M9QXD',
  'created_at': '2026-12-01T08:00:00Z',
  'updated_at': '2026-12-01T08:00:00Z',
};

Map<String, dynamic> _pricing({
  String status = 'open',
  bool deadlinePassed = false,
  bool canPay = false,
  bool canExtend = false,
  String? autoRefundAt,
}) => {
  'delivery_request_id': 42,
  'request_status': status,
  'currency': 'EUR',
  'price': {
    'currency': 'EUR',
    'economics': {'sender_total_minor': 3750},
    'pricing_version': 'v1',
    'actual_weight_kg': '2.50',
    'volumetric_weight_kg': '1.50',
    'chargeable_weight_kg': '2.5',
  },
  'boost': {'currency': 'EUR', 'boost_sender_cost_eur_cents': 0},
  'chosen_terms': {'terms_status': 'unavailable', 'currency': 'EUR'},
  'payment': {
    'reference': 'pay-42',
    'amount_eur_cents': 3750,
    'paid_eur_cents': canPay ? 0 : 3750,
    'outstanding_eur_cents': canPay ? 3750 : 0,
    'order_status': canPay ? 'pending' : 'paid',
  },
  'deadline_passed': deadlinePassed,
  'auto_refund_at': autoRefundAt,
  'actions': {
    'can_pay': canPay,
    'can_edit_boost': !deadlinePassed,
    'can_extend_deadline': canExtend,
    'can_cancel': true,
  },
};

Map<String, dynamic> _askMatch({int? dealId, String status = 'pending'}) => {
  'id': 701,
  'parcel_id': 42,
  'journey_id': 9,
  'deal_id': dealId,
  'sender_id': 42,
  'traveler_id': 99,
  'sender_name': 'Amina',
  'traveler_name': 'Karim',
  'status': status,
  'latest_offer': dealId != null
      ? null
      : {
          'id': 901,
          'match': 701,
          'status': 'pending',
          'currency': 'EUR',
          'sender_total_minor': 3500,
          'sender_total_with_boost_minor': 3500,
          'awaiting_party': 'traveler',
          'awaiting_user_id': 99,
          'allowed_actions': const ['withdraw'],
          'expires_at': _future(),
        },
};

FakeBackend _requestBackend({
  required Map<String, dynamic> request,
  required Map<String, dynamic> pricing,
  List<Map<String, dynamic>> matches = const [],
  bool postingPayment = false,
}) {
  final backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/parcels/42', FakeResponse(200, request))
    ..on('GET', '/api/parcels/42/pricing', FakeResponse(200, pricing))
    ..on('GET', '/api/matches', FakeResponse(200, matches));
  if (postingPayment) {
    backend.on(
      'GET',
      '/api/parcels/42/posting-deposit',
      const FakeResponse(200, {
        'request_status': 'awaiting_deposit',
        'order': null,
        'price': {
          'currency': 'EUR',
          'economics': {'sender_total_minor': 3750},
        },
      }),
    );
  }
  return backend;
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
  List<RouteBase> extraRoutes = const [],
}) => pumpDiscovery(
  tester,
  screen,
  backend,
  locale: locale,
  device: device,
  captureBoundary: captureBoundary,
  extraRoutes: extraRoutes,
);

Finder get _verticalScroll => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

void main() {
  loadUxScreenshotFonts();

  group('delivery screen status card', () {
    testWidgets('speaks to the sender in four stages', (tester) async {
      final l = lookupL(const Locale('en'));
      final cases =
          <({Map<String, dynamic> deal, String title, String? button})>[
            (
              deal: _deal(
                sender: true,
                status: 'payment_required',
                funded: false,
              ),
              title: l.situationBalancePaymentNeeded,
              button: l.nextActionPay,
            ),
            (
              deal: _deal(
                sender: true,
                status: 'pickup_ready',
                canRevealPickup: true,
              ),
              title: l.readyGive('Karim'),
              button: l.readyWithSender('Karim'),
            ),
            (
              deal: _deal(
                sender: true,
                status: 'in_transit',
                pickupConfirmedAt: '2026-12-20T10:00:00Z',
              ),
              title: 'Karim has your parcel',
              button: null,
            ),
            (
              deal: _deal(
                sender: true,
                status: 'completed',
                pickupConfirmedAt: '2026-12-20T10:00:00Z',
                deliveryConfirmedAt: '2026-12-21T10:00:00Z',
                canRate: true,
              ),
              title: l.arrivedTitle,
              button: l.actionDone,
            ),
          ];

      for (final entry in cases) {
        await _pump(
          tester,
          const DealScreen(dealId: 7),
          _dealBackend(entry.deal),
        );
        await tester.pumpAndSettle();
        expect(find.text(entry.title), findsWidgets, reason: entry.title);
        if (entry.button == null) {
          expect(find.widgetWithText(AppButton, l.nextActionPay), findsNothing);
        } else {
          expect(
            find.widgetWithText(AppButton, entry.button!),
            findsOneWidget,
            reason: entry.button,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('speaks to the traveler in four stages', (tester) async {
      final l = lookupL(const Locale('en'));
      final cases =
          <({Map<String, dynamic> deal, String title, String? button})>[
            (
              deal: _deal(
                sender: false,
                status: 'payment_required',
                funded: false,
              ),
              title: l.situationWaitingSenderPayment,
              button: null,
            ),
            (
              deal: _deal(
                sender: false,
                status: 'pickup_ready',
                canSubmitPickup: true,
              ),
              title: l.situationCollectFrom('Sarah'),
              button: l.readyWithTraveler('Sarah'),
            ),
            (
              deal: _deal(
                sender: false,
                status: 'picked_up',
                pickupConfirmedAt: '2026-12-20T10:00:00Z',
                canSubmitDelivery: true,
              ),
              title: l.situationHandToRecipient,
              button: l.nextActionConfirmDelivery,
            ),
            (
              deal: _deal(
                sender: false,
                status: 'completed',
                pickupConfirmedAt: '2026-12-20T10:00:00Z',
                deliveryConfirmedAt: '2026-12-21T10:00:00Z',
                canRate: true,
              ),
              title: l.arrivedWellDone('Amina'),
              button: l.handoverBackToTripAction,
            ),
          ];

      for (final entry in cases) {
        await _pump(
          tester,
          const DealScreen(dealId: 7),
          _dealBackend(entry.deal, sender: false),
        );
        await tester.pumpAndSettle();
        expect(find.text(entry.title), findsWidgets, reason: entry.title);
        if (entry.button == null) {
          expect(
            find.widgetWithText(AppButton, l.readyWithTraveler('Sarah')),
            findsNothing,
          );
        } else {
          expect(
            find.widgetWithText(AppButton, entry.button!),
            findsOneWidget,
            reason: entry.button,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('the 30 minute lock names the server instant', (tester) async {
      final available = DateTime.now().add(const Duration(minutes: 24)).toUtc();
      final deal = _deal(
        sender: false,
        status: 'picked_up',
        pickupConfirmedAt: DateTime.now()
            .subtract(const Duration(minutes: 6))
            .toUtc()
            .toIso8601String(),
        inBuffer: true,
        deliveryCodeAvailableAt: available.toIso8601String(),
      );
      await _pump(
        tester,
        const DealScreen(dealId: 7),
        _dealBackend(deal, sender: false),
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      final time = LocaleFormats.time(const Locale('en'), available.toLocal());
      expect(find.text(l.wayCodeOpens(time)), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.nextActionConfirmDelivery),
        findsNothing,
      );
    });

    testWidgets(
      'sender tracking says it is reported, not GPS, and flags a due step',
      (tester) async {
        final deal = _deal(
          sender: true,
          status: 'in_transit',
          pickupConfirmedAt: '2026-12-20T10:00:00Z',
          serverTime: '2026-12-22T10:06:00Z',
          tracking: [
            {
              'leg_id': 101,
              'position': 0,
              'mode': 'FLIGHT',
              'events': [
                {
                  'kind': 'departed',
                  'state': 'pending',
                  'scheduled_at': '2026-12-22T10:00:00Z',
                  'expected_at': null,
                  'confirmed_at': null,
                },
                {
                  'kind': 'arrived',
                  'state': 'pending',
                  'scheduled_at': '2026-12-22T13:00:00Z',
                  'expected_at': null,
                  'confirmed_at': null,
                },
              ],
            },
          ],
        );
        await _pump(
          tester,
          const DealDetailsScreen(dealId: 7),
          _dealBackend(deal),
          device: _tall,
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));
        expect(find.text(l.dealAwaitingTravelerUpdate), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('deal-all-steps')));
        await tester.pumpAndSettle();
        expect(find.text(l.trackingTitle), findsOneWidget);
        expect(find.text(l.trackingSubtitle), findsOneWidget);
      },
    );

    testWidgets(
      'the rail appears only on active funded deliveries and labels each side',
      (tester) async {
        final l = lookupL(const Locale('en'));

        await _pump(
          tester,
          const DealDetailsScreen(dealId: 7),
          _dealBackend(
            _deal(sender: true, status: 'payment_required', funded: false),
          ),
          device: _tall,
        );
        await tester.pumpAndSettle();
        expect(find.text(l.dealRailPaid), findsNothing);

        await _pump(
          tester,
          const DealDetailsScreen(dealId: 7),
          _dealBackend(_deal(sender: true, status: 'cancelled', funded: true)),
          device: _tall,
        );
        await tester.pumpAndSettle();
        expect(find.text(l.dealRailPaid), findsNothing);

        await _pump(
          tester,
          const DealDetailsScreen(dealId: 7),
          _dealBackend(
            _deal(
              sender: true,
              status: 'in_transit',
              pickupConfirmedAt: '2026-12-22T09:30:00Z',
            ),
          ),
          device: _tall,
        );
        await tester.pumpAndSettle();
        expect(find.text(l.dealRailPaid), findsOneWidget);
        expect(find.text(l.dealRailPickedUp), findsOneWidget);

        await _pump(
          tester,
          const DealDetailsScreen(dealId: 7),
          _dealBackend(
            _deal(
              sender: false,
              status: 'in_transit',
              pickupConfirmedAt: '2026-12-22T09:30:00Z',
            ),
          ),
          device: _tall,
        );
        await tester.pumpAndSettle();
        expect(find.text(l.dealRailPaidBy('Sarah')), findsOneWidget);
        expect(find.text(l.dealRailMoneyToYou), findsOneWidget);
      },
    );

    testWidgets('the counterparty row offers chat and the visible profile', (
      tester,
    ) async {
      final deal = _deal(
        sender: true,
        status: 'pickup_ready',
        canRevealPickup: true,
      );
      (deal['counterparty'] as Map<String, dynamic>)['public_profile_id'] =
          'prof-1';
      await _pump(tester, const DealScreen(dealId: 7), _dealBackend(deal));
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      expect(
        find.widgetWithText(AppButton, l.chatWith('Karim')),
        findsOneWidget,
      );
      expect(find.widgetWithText(AppButton, l.dealChatPill), findsNothing);
      await tester.tap(find.text('Karim'));
      await tester.pumpAndSettle();
      expect(find.textContaining('at person'), findsOneWidget);
      expect(find.textContaining('prof-1'), findsOneWidget);
    });

    testWidgets('an open problem stays visible above the rest of the page', (
      tester,
    ) async {
      final deal = _deal(
        sender: true,
        status: 'picked_up',
        pickupConfirmedAt: '2026-12-20T10:00:00Z',
        openIssue: true,
      );
      await _pump(
        tester,
        const DealScreen(dealId: 7),
        _dealBackend(
          deal,
          problems: [
            {
              'id': 9,
              'kind': 'parcel_delayed',
              'status': 'open',
              'reported_by_me': false,
              'note': 'Still waiting for the flight.',
              'created_at': '2026-12-20T12:00:00Z',
            },
          ],
        ),
        device: _tall,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      expect(find.text(l.situationProblemReported), findsOneWidget);
      final kind = find.text(l.problemKindParcelDelayed);
      expect(kind, findsOneWidget);
      expect(
        tester.getTopLeft(kind).dy,
        lessThan(tester.getTopLeft(find.text(l.dealDetails)).dy),
      );
    });
  });

  group('parcel workspace', () {
    testWidgets('awaiting payment shows one pay action and no asks', (
      tester,
    ) async {
      final backend = _requestBackend(
        request: _requestJson(status: 'awaiting_deposit'),
        pricing: _pricing(status: 'awaiting_deposit', canPay: true),
        postingPayment: true,
      );
      await _pump(tester, const RequestDetailScreen(requestId: 42), backend);
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.requestNotPublishedTitle), findsOneWidget);
      expect(find.text(l.requestStatusAwaitingDeposit), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.postingPaymentPayAction('€37.50')),
        findsOneWidget,
      );
      expect(find.text(l.requestMatchesSection), findsNothing);
    });

    testWidgets('an open parcel shows the ask waiting for an answer', (
      tester,
    ) async {
      final backend = _requestBackend(
        request: _requestJson(),
        pricing: _pricing(),
        matches: [_askMatch()],
      );
      await _pump(tester, const RequestDetailScreen(requestId: 42), backend);
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.requestOpenTitle), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.requestFindTraveler),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text(l.parcelStatusWaitingForAnswer('Karim')),
        200,
        scrollable: _verticalScroll.first,
      );
      expect(
        find.text(l.parcelStatusWaitingForAnswer('Karim')),
        findsOneWidget,
      );
      expect(find.text(l.offerStatusDeclined), findsNothing);
    });

    testWidgets('a declined ask says Declined', (tester) async {
      final match = _askMatch()
        ..['latest_offer'] = {
          ...(_askMatch()['latest_offer'] as Map<String, dynamic>),
          'status': 'declined',
          'awaiting_party': null,
          'awaiting_user_id': null,
          'allowed_actions': <String>[],
        };
      final backend = _requestBackend(
        request: _requestJson(),
        pricing: _pricing(),
        matches: [match],
      );
      await _pump(tester, const RequestDetailScreen(requestId: 42), backend);
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      await tester.scrollUntilVisible(
        find.text(l.offerStatusDeclined),
        200,
        scrollable: _verticalScroll.first,
      );
      expect(find.text(l.offerStatusDeclined), findsOneWidget);
    });

    testWidgets('deadline passed never says Finding a traveler', (
      tester,
    ) async {
      final autoRefund = DateTime.now()
          .add(const Duration(days: 7))
          .toUtc()
          .toIso8601String();
      final backend = _requestBackend(
        request: _requestJson(),
        pricing: _pricing(
          deadlinePassed: true,
          canExtend: true,
          autoRefundAt: autoRefund,
        ),
      );
      await _pump(tester, const RequestDetailScreen(requestId: 42), backend);
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.requestDeadlinePassedTitle), findsOneWidget);
      expect(find.text(l.requestStatusOpen), findsNothing);
      expect(find.text(l.parcelStatusDeadlinePassed), findsOneWidget);
      expect(find.text(l.requestExtendDeadlineAction), findsOneWidget);
      expect(find.text(l.requestAllOfIt), findsOneWidget);
      expect(find.text(l.requestFindTraveler), findsNothing);
    });

    testWidgets(
      'deadline passed shows inline failure with retry when pricing fails',
      (tester) async {
        var attempts = 0;
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/parcels/42',
            FakeResponse(200, {
              ..._requestJson(),
              'deadline_at': DateTime.now()
                  .toUtc()
                  .subtract(const Duration(days: 1))
                  .toIso8601String(),
            }),
          )
          ..on('GET', '/api/matches', const FakeResponse(200, <Object>[]))
          ..handle('GET', '/api/parcels/42/pricing', (_) {
            attempts++;
            return attempts == 1
                ? const FakeResponse(500, {'detail': 'boom'})
                : FakeResponse(
                    200,
                    _pricing(deadlinePassed: true, canExtend: true),
                  );
          });
        await _pump(tester, const RequestDetailScreen(requestId: 42), backend);
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));

        expect(find.text(l.requestDeadlinePassedTitle), findsOneWidget);
        expect(find.byType(InlineFailure), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(InlineFailure),
            matching: find.text(l.actionRetry),
          ),
        );
        await tester.pumpAndSettle();

        expect(attempts, 2);
        expect(find.byType(InlineFailure), findsNothing);
        expect(find.text(l.requestAllOfIt), findsOneWidget);
        expect(find.text(l.requestExtendDeadlineAction), findsOneWidget);
      },
    );

    testWidgets('the meeting page names the new departure after a change', (
      tester,
    ) async {
      final deal = _deal(
        sender: true,
        status: 'pickup_ready',
        canRevealPickup: true,
        serverTime: '2026-12-22T08:00:00Z',
        tracking: [
          {
            'leg_id': 101,
            'position': 0,
            'mode': 'FLIGHT',
            'events': [
              {
                'kind': 'departed',
                'state': 'pending',
                'scheduled_at': '2026-12-22T17:00:00Z',
                'expected_at': null,
                'confirmed_at': null,
              },
              {
                'kind': 'arrived',
                'state': 'pending',
                'scheduled_at': '2026-12-22T20:00:00Z',
                'expected_at': null,
                'confirmed_at': null,
              },
            ],
          },
        ],
      )..['agreed_pickup_at'] = '2026-12-22T17:00:00Z';
      await _pump(
        tester,
        const DealScreen(dealId: 7),
        _dealBackend(deal),
        device: _tall,
      );
      await tester.pumpAndSettle();

      // 17:00Z in Europe/Paris is 18:00 (not the frozen 10:00Z / 11:00).
      expect(find.textContaining('18:00'), findsOneWidget);
      expect(find.textContaining('11:00'), findsNothing);
    });

    testWidgets('a booked parcel opens the delivery', (tester) async {
      final backend = _requestBackend(
        request: _requestJson(status: 'matched'),
        pricing: _pricing(),
        matches: [_askMatch(dealId: 7, status: 'accepted')],
      );
      await _pump(
        tester,
        const RequestDetailScreen(requestId: 42),
        backend,
        extraRoutes: [marker(Routes.deal, '/deals/:id')],
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.requestBookedWith('Karim')), findsOneWidget);
      expect(find.text(l.requestFindTraveler), findsNothing);
      expect(find.text(l.requestMatchesSection), findsNothing);
      await tester.tap(
        find.widgetWithText(AppButton, l.paymentSuccessViewDeliveryAction),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('at deal'), findsOneWidget);
    });
  });

  group('360 x 760, 1.3x text, English and Arabic', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      final l = lookupL(locale);

      testWidgets('delivery sender and traveler fit in $language', (
        tester,
      ) async {
        const device = _large;
        await _pump(
          tester,
          const DealScreen(dealId: 7),
          _dealBackend(
            _deal(sender: true, status: 'pickup_ready', canRevealPickup: true),
          ),
          locale: locale,
          device: _large,
        );
        await tester.pumpAndSettle();
        expect(
          Directionality.of(tester.element(find.byType(DealScreen))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(l.readyGive('Karim')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());

        await _pump(
          tester,
          const DealScreen(dealId: 7),
          _dealBackend(
            _deal(
              sender: false,
              status: 'picked_up',
              pickupConfirmedAt: '2026-12-20T10:00:00Z',
              canSubmitDelivery: true,
            ),
            sender: false,
          ),
          locale: locale,
          device: device,
        );
        await tester.pumpAndSettle();
        expect(find.text(l.situationHandToRecipient), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('parcel workspace fits in $language', (tester) async {
        await _pump(
          tester,
          const RequestDetailScreen(requestId: 42),
          _requestBackend(
            request: _requestJson(),
            pricing: _pricing(),
            matches: [_askMatch()],
          ),
          locale: locale,
          device: _large,
        );
        await tester.pumpAndSettle();
        expect(
          Directionality.of(tester.element(find.byType(RequestDetailScreen))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(l.requestOpenTitle), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.drag(_verticalScroll.first, const Offset(0, -700));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('screenshots', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);

      testWidgets('delivery sender $language', (tester) async {
        final boundary = GlobalKey();
        await _pump(
          tester,
          const DealScreen(dealId: 7),
          _dealBackend(
            _deal(sender: true, status: 'pickup_ready', canRevealPickup: true),
          ),
          locale: locale,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'delivery-sender-$language');
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('delivery traveler $language', (tester) async {
        final boundary = GlobalKey();
        await _pump(
          tester,
          const DealScreen(dealId: 7),
          _dealBackend(
            _deal(
              sender: false,
              status: 'picked_up',
              pickupConfirmedAt: '2026-12-20T10:00:00Z',
              canSubmitDelivery: true,
            ),
            sender: false,
          ),
          locale: locale,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'delivery-traveler-$language');
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('parcel open $language', (tester) async {
        final boundary = GlobalKey();
        await _pump(
          tester,
          const RequestDetailScreen(requestId: 42),
          _requestBackend(
            request: _requestJson(),
            pricing: _pricing(),
            matches: [_askMatch()],
          ),
          locale: locale,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'parcel-open-$language');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });
}

/// The parcel workspace and the delivery screen for both sides.
List<UxMatrixScreen> uxParcelWorkspaceMatrixScreens() => [
  UxMatrixScreen(
    name: 'Parcel workspace',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        const RequestDetailScreen(requestId: 42),
        _requestBackend(
          request: _requestJson(),
          pricing: _pricing(),
          matches: [_askMatch()],
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.requestFindTraveler),
  ),
  UxMatrixScreen(
    name: 'Delivery screen sender',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        const DealScreen(dealId: 7),
        _dealBackend(
          _deal(sender: true, status: 'pickup_ready', canRevealPickup: true),
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) =>
        find.widgetWithText(AppButton, l.readyWithSender('Karim')),
  ),
  UxMatrixScreen(
    name: 'Delivery screen traveler',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        const DealScreen(dealId: 7),
        _dealBackend(
          _deal(
            sender: false,
            status: 'picked_up',
            pickupConfirmedAt: '2026-12-20T10:00:00Z',
            canSubmitDelivery: true,
          ),
          sender: false,
        ),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) =>
        find.widgetWithText(AppButton, l.nextActionConfirmDelivery),
  ),
];
