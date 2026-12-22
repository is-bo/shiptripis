/// Phase 8F-F4: live events refresh the mounted authoritative screens.
///
/// These tests deliberately drive the shared LiveUpdates bus and then let the
/// real Riverpod providers make their normal HTTP reads through FakeBackend.
/// No event payload is copied into a widget model by the test.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/delivery_screen.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/deals/pickup_screen.dart';
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _viewerId = 42;

Map<String, dynamic> _travelerDeal({
  required bool pickedUp,
  String status = 'pickup_ready',
}) {
  final deliveryCodeAvailableAt = pickedUp
      ? DateTime.now()
            .add(const Duration(minutes: 24))
            .toUtc()
            .toIso8601String()
      : null;
  final payload = dealFixture(
    id: 7,
    status: status,
    pickupConfirmedAt: pickedUp ? '2026-08-30T10:00:00Z' : null,
  );
  payload['sender_id'] = 99;
  payload['traveler_id'] = _viewerId;
  payload['delivery_code_available_at'] = deliveryCodeAvailableAt;
  payload['handover'] = {
    'deal_status': status,
    'pickup_confirmed_at': pickedUp ? '2026-08-30T10:00:00Z' : null,
    'pickup': {
      'exists': !pickedUp,
      'status': pickedUp ? 'used' : 'active',
      'rotation': 1,
    },
    'delivery_code_available_at': deliveryCodeAvailableAt,
    'delivery': {
      'exists': pickedUp,
      'status': pickedUp ? 'buffered' : 'unknown',
    },
    'can_reveal_pickup_code': false,
    'can_reveal_delivery_code': false,
    'traveler_can_view_delivery_code': false,
    'can_submit_pickup_code': !pickedUp,
    'can_submit_delivery_code': false,
    'in_delivery_code_buffer': pickedUp,
  };
  return payload;
}

Map<String, dynamic> _senderDeal({
  required String status,
  String? pickupConfirmedAt,
  Map<String, dynamic>? recipient,
}) {
  final payload = dealFixture(
    id: 7,
    status: status,
    pickupConfirmedAt: pickupConfirmedAt,
    recipient: recipient,
  );
  payload['match_id'] = 77;
  payload['handover'] = {
    'deal_status': status,
    'pickup_confirmed_at': pickupConfirmedAt,
    'pickup': {
      'exists': pickupConfirmedAt == null,
      'status': pickupConfirmedAt == null ? 'active' : 'used',
      'rotation': 1,
    },
    'delivery': {'exists': false, 'status': 'unknown'},
    'can_reveal_pickup_code':
        pickupConfirmedAt == null &&
        status == 'pickup_ready' &&
        recipient != null,
    'can_reveal_delivery_code': false,
    'traveler_can_view_delivery_code': false,
    'can_submit_pickup_code': false,
    'can_submit_delivery_code': false,
    'in_delivery_code_buffer': false,
  };
  return payload;
}

Map<String, dynamic> _offer({
  required int id,
  required String status,
  required List<String> allowedActions,
  required int reward,
}) => {
  'id': id,
  'match': 77,
  'parent_offer': null,
  'proposed_by': 'traveler',
  'proposer_id': 99,
  'economics_version': 'v1_eur',
  'currency': 'EUR',
  'traveler_reward_minor': reward,
  'commission_rate_bps': 1000,
  'platform_fee_minor': 300,
  'sender_total_minor': reward + 300,
  'status': status,
  'note': '',
  'awaiting_party': status == 'accepted' ? null : 'sender',
  'awaiting_user_id': status == 'accepted' ? null : _viewerId,
  'allowed_actions': allowedActions,
};

Map<String, dynamic> _matchWithOffer(Map<String, dynamic> offer) => {
  'id': 77,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'sender_id': _viewerId,
  'traveler_id': 99,
  'sender_name': 'Amina',
  'traveler_name': 'Karim',
  'status': 'pending',
  'latest_offer': offer,
  'parcel': {
    'id': 12,
    'kind': 'delivery',
    'actual_weight_kg': '2.50',
    'origin': {'id': 1, 'name': 'Paris', 'country_code': 'FR'},
    'destination': {'id': 2, 'name': 'Alger', 'country_code': 'DZ'},
  },
};

Map<String, dynamic> _payment({
  required String orderStatus,
  required String attemptStatus,
}) => {
  'deal_id': 7,
  'deal_status': 'payment_required',
  'currency': 'EUR',
  'sender_total_eur_cents': 3500,
  'traveler_reward_eur_cents': 3000,
  'platform_fee_eur_cents': 500,
  'order': {
    'public_reference': 'ord_7',
    'purpose': 'deal_balance',
    'status': orderStatus,
    'currency': 'EUR',
    'amount_eur_cents': 3500,
    'outstanding_eur_cents': orderStatus == 'paid' ? 0 : 3500,
    'paid_eur_cents': orderStatus == 'paid' ? 3500 : 0,
    'attempts': [
      {
        'id': 1,
        'provider': 'stripe',
        'status': attemptStatus,
        'amount_eur_cents': 3500,
        'currency': 'EUR',
        'created_at': '2026-08-30T09:00:00Z',
      },
    ],
    'refunds': <Object>[],
    'providers': <Object>[],
    // The server's word on the next tap: the Sender's own payment is
    // settling (G1).
    if (attemptStatus == 'processing') 'checkout_state': 'settling',
  },
};

Map<String, dynamic> _dispute({required String status}) => {
  'id': 9,
  'public_reference': 'DSP-9',
  'deal_id': 7,
  'deal_status': status == 'resolved' ? 'completed' : 'disputed',
  'status': status,
  'category': 'not_delivered',
  'reason_text': 'The parcel did not arrive.',
  'opened_by_id': _viewerId,
  'opened_by_role': 'sender',
  'opened_at': '2026-08-29T09:00:00Z',
  'protection_ends_at': '2026-09-01T09:00:00Z',
  'resolution': status == 'resolved' ? 'full_sender_refund' : null,
  'sender_refund_eur_cents': status == 'resolved' ? 3500 : null,
  'traveler_payout_eur_cents': 0,
  'platform_fee_eur_cents': 0,
  'collected_total_eur_cents': 3500,
  'resolution_note': status == 'resolved' ? 'Refund approved.' : null,
  'resolved_at': status == 'resolved' ? '2026-08-30T12:00:00Z' : null,
  'closed_at': null,
  'payout_frozen': status != 'resolved',
  'payout_already_settled': false,
  'evidence': <Object>[],
  'events': <Object>[],
};

Future<void> _emit(
  WidgetTester tester,
  ProviderContainer container, {
  required String type,
  required String eventId,
  required Map<String, dynamic> data,
}) async {
  final live = container.read(liveUpdatesProvider);
  live.bindAccount(_viewerId);
  live.ingest({
    'type': type,
    'event_id': eventId,
    ...data,
  }, source: LiveEventSource.websocket);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'traveler pickup submit renders the authoritative post-pickup state',
    (tester) async {
      var pickedUp = false;
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _travelerDeal(
              pickedUp: pickedUp,
              status: pickedUp ? 'picked_up' : 'pickup_ready',
            ),
          ),
        )
        ..handle('POST', '/api/deals/7/handover/pickup', (request) {
          expect(request.body, {'code': 'ABCD1234'});
          pickedUp = true;
          return const FakeResponse(200, {
            'deal_id': 7,
            'kind': 'pickup',
            'status': 'picked_up',
            'changed': true,
          });
        });
      final container = containerFor(backend);

      await pumpApp(
        tester,
        const PickupScreen(dealId: 7),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(PickupScreen)));
      await tester.tap(find.text(l.collectYes));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ABCD1234');
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.pickupConfirmAction).last);
      await tester.pumpAndSettle();

      expect(find.text(l.pickupCollectedTitle), findsWidgets);
      expect(find.text(l.pickupCollectedTravelerBody), findsOneWidget);
      expect(find.text(l.handoverBackToTripAction), findsOneWidget);
      expect(find.text(l.deliveryConfirmAction), findsNothing);
      expect(backend.to('GET', '/api/deals/7').length, greaterThanOrEqualTo(2));
    },
  );

  testWidgets('mounted DealScreen refreshes after a pickup event', (
    tester,
  ) async {
    var pickedUp = false;
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..handle(
        'GET',
        '/api/deals/7',
        (_) => FakeResponse(
          200,
          _senderDeal(
            status: pickedUp ? 'picked_up' : 'funded',
            pickupConfirmedAt: pickedUp ? '2026-08-30T10:00:00Z' : null,
          ),
        ),
      );
    final container = containerFor(backend);

    await pumpApp(tester, const DealScreen(dealId: 7), container: container);
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(DealScreen)));
    final title = l.wayHasParcel(l.dealTheTraveler);
    expect(find.textContaining(title.substring(1)), findsNothing);

    pickedUp = true;
    await _emit(
      tester,
      container,
      type: 'match.in_transit',
      eventId: 'pickup-7',
      data: {'deal_id': 7},
    );

    expect(find.textContaining(title.substring(1)), findsWidgets);
    expect(backend.to('GET', '/api/deals/7').length, greaterThanOrEqualTo(2));
  });

  testWidgets('mounted negotiation screen renders an accepted live offer', (
    tester,
  ) async {
    var accepted = false;
    final initial = _offer(
      id: 1,
      status: 'pending',
      allowedActions: const ['accept', 'decline'],
      reward: 3000,
    );
    final updated = _offer(
      id: 2,
      status: 'accepted',
      allowedActions: const [],
      reward: 3200,
    );
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..handle(
        'GET',
        '/api/matches/77',
        (_) => FakeResponse(200, _matchWithOffer(accepted ? updated : initial)),
      )
      ..handle(
        'GET',
        '/api/matches/77/offers',
        (_) => FakeResponse(200, accepted ? [updated, initial] : [initial]),
      );
    final container = containerFor(backend);

    await pumpApp(
      tester,
      const NegotiationScreen(matchId: 77),
      container: container,
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(NegotiationScreen)));
    expect(find.widgetWithText(AppButton, l.offerYes), findsOneWidget);

    accepted = true;
    await _emit(
      tester,
      container,
      type: 'offer.accepted',
      eventId: 'offer-accepted-2',
      data: {'match_id': 77, 'deal_id': 7},
    );

    expect(find.text(l.offerSaidYes('Karim')), findsOneWidget);
    expect(find.widgetWithText(AppButton, l.offerYes), findsNothing);
    expect(
      backend.to('GET', '/api/matches/77').length,
      greaterThanOrEqualTo(2),
    );
  });

  testWidgets('accepted request uses updated leg times from tracking', (
    tester,
  ) async {
    final offer = {
      'id': 901,
      'match': 77,
      'status': 'accepted',
      'currency': 'EUR',
      'traveler_reward_minor': 3000,
      'traveler_total_minor': 3000,
      'sender_total_minor': 3500,
      'sender_total_with_boost_minor': 3500,
      'platform_fee_minor': 500,
      'awaiting_party': null,
      'awaiting_user_id': null,
      'allowed_actions': const <String>[],
    };
    final deal = dealFixture(id: 7, status: 'pickup_ready')
      ..['route'] = {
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
            'origin': {
              'kind': 'locality',
              'id': 1,
              'name': 'Paris',
              'display_label': 'Paris',
              'time_zone': 'Europe/Paris',
            },
            'destination': {
              'kind': 'locality',
              'id': 2,
              'name': 'Algiers',
              'display_label': 'Algiers',
              'time_zone': 'Africa/Algiers',
            },
          },
        ],
        'handover_stops': <Object>[],
      }
      ..['tracking'] = [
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
      ];
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/matches/77',
        FakeResponse(200, {
          ..._matchWithOffer(offer),
          'deal_id': 7,
          'status': 'accepted',
        }),
      )
      ..on('GET', '/api/matches/77/offers', FakeResponse(200, [offer]))
      ..on('GET', '/api/deals/7', FakeResponse(200, deal));
    await pumpApp(
      tester,
      const NegotiationScreen(matchId: 77),
      container: containerFor(backend),
    );
    await tester.pumpAndSettle();

    // 17:00Z in Paris is 18:00; 20:00Z in Algiers is 21:00.
    expect(find.textContaining('18:00'), findsWidgets);
    expect(find.text('21:00'), findsOneWidget);
    expect(find.textContaining('11:00'), findsNothing);
  });

  testWidgets('payment screen refreshes from captured and failed events', (
    tester,
  ) async {
    var paymentStatus = 'pending';
    var attemptStatus = 'processing';
    var dealStatus = 'payment_required';
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..handle(
        'GET',
        '/api/deals/7',
        (_) => FakeResponse(200, _senderDeal(status: dealStatus)),
      )
      ..on(
        'GET',
        '/api/payments/providers',
        const FakeResponse(200, {
          'timing_mode': 'after_acceptance',
          'canonical_currency': 'EUR',
          'providers': [
            {
              'provider': 'stripe',
              'available': true,
              'settlement_currency': 'EUR',
              'supports_guest_payment': false,
              'unavailable_reason': '',
              'settlement_amount_eur_cents': 3500,
            },
          ],
        }),
      )
      ..handle(
        'GET',
        '/api/deals/7/payment',
        (_) => FakeResponse(
          200,
          _payment(orderStatus: paymentStatus, attemptStatus: attemptStatus),
        ),
      )
      ..handle(
        'GET',
        '/api/payments/orders/ord_7',
        (_) => FakeResponse(
          200,
          _payment(
            orderStatus: paymentStatus,
            attemptStatus: attemptStatus,
          )['order'],
        ),
      );
    final container = containerFor(backend);

    await pumpApp(
      tester,
      const DealPaymentScreen(dealId: 7),
      container: container,
      routed: true,
      extraRoutes: [
        GoRoute(
          path: '/deals/:id/recipient',
          name: Routes.dealRecipient,
          builder: (_, state) =>
              Scaffold(body: Text('recipient ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(DealPaymentScreen)));
    // G1: the Sender's own payment is settling, so the screen waits for it
    // instead of offering a rail the server would refuse.
    expect(find.text(l.payResultStillCheckingTitle), findsOneWidget);
    expect(find.bySemanticsLabel(l.paymentChooseProvider), findsNothing);

    paymentStatus = 'paid';
    attemptStatus = 'succeeded';
    dealStatus = 'funded';
    await _emit(
      tester,
      container,
      type: 'payment.captured',
      eventId: 'payment-captured-7',
      data: {'deal_id': 7},
    );
    // A payment that funds the deal opens the recipient form next.
    expect(find.text('recipient 7'), findsOneWidget);
  });

  testWidgets('payment screen refreshes to failed after a failed event', (
    tester,
  ) async {
    var attemptStatus = 'processing';
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(200, _senderDeal(status: 'funded')),
      )
      ..on(
        'GET',
        '/api/payments/providers',
        const FakeResponse(200, {
          'timing_mode': 'after_acceptance',
          'canonical_currency': 'EUR',
          'providers': <Object>[],
        }),
      )
      ..handle(
        'GET',
        '/api/deals/7/payment',
        (_) => FakeResponse(
          200,
          _payment(orderStatus: 'pending', attemptStatus: attemptStatus),
        ),
      )
      ..handle(
        'GET',
        '/api/payments/orders/ord_7',
        (_) => FakeResponse(
          200,
          _payment(
            orderStatus: 'pending',
            attemptStatus: attemptStatus,
          )['order'],
        ),
      );
    final container = containerFor(backend);

    await pumpApp(
      tester,
      const DealPaymentScreen(dealId: 7),
      container: container,
    );
    await tester.pumpAndSettle();
    attemptStatus = 'failed';
    await _emit(
      tester,
      container,
      type: 'payment.failed',
      eventId: 'payment-failed-7',
      data: {'deal_id': 7},
    );
    // The private payment provider was invalidated and re-read while the
    // mounted checkout section remains in its own confirmation lifecycle.
    expect(
      backend.to('GET', '/api/deals/7/payment').length,
      greaterThanOrEqualTo(2),
    );
  });

  for (final language in ['en', 'fr', 'ar']) {
    testWidgets(
      'dispute accepts photos and notes but only views videos ($language)',
      (tester) async {
        final dispute = _dispute(status: 'open')
          ..['evidence'] = [
            {'id': 1, 'dispute_id': 9, 'kind': 'video', 'has_file': true},
          ];
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on('GET', '/api/disputes/9', FakeResponse(200, dispute));
        await pumpApp(
          tester,
          const DisputeDetailScreen(disputeId: 9),
          container: containerFor(backend),
          device: DeviceProfile.smallAndroid,
          locale: Locale(language),
        );
        await tester.pumpAndSettle();
        final l = L.of(tester.element(find.byType(DisputeDetailScreen)));
        expect(
          find.widgetWithText(AppButton, l.disputeAddPhoto),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text(l.disputeEvidenceKindVideo),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(l.disputeAddNote), findsOneWidget);
        expect(find.text(l.disputeEvidenceKindVideo), findsOneWidget);
        expect(find.text(l.disputeEvidenceView), findsOneWidget);
        // The existing file has the only video icon, with no upload action.
        expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
      },
    );
  }

  testWidgets('mounted dispute detail refreshes to a resolved settlement', (
    tester,
  ) async {
    var resolved = false;
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..handle(
        'GET',
        '/api/disputes/9',
        (_) =>
            FakeResponse(200, _dispute(status: resolved ? 'resolved' : 'open')),
      );
    final container = containerFor(backend);

    await pumpApp(
      tester,
      const DisputeDetailScreen(disputeId: 9),
      container: container,
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(DisputeDetailScreen)));
    expect(find.text(l.disputeStatusOpen), findsOneWidget);

    resolved = true;
    await _emit(
      tester,
      container,
      type: 'dispute.resolved',
      eventId: 'dispute-resolved-9',
      data: {'dispute_id': 9, 'deal_id': 7},
    );

    expect(find.text(l.disputeStatusResolved), findsOneWidget);
    expect(find.text(l.disputeResolutionRefunded), findsOneWidget);
    expect(
      backend.to('GET', '/api/disputes/9').length,
      greaterThanOrEqualTo(2),
    );
  });

  testWidgets('live code availability overrides an older device countdown', (
    tester,
  ) async {
    var available = false;
    final deviceFuture = DateTime.now()
        .add(const Duration(minutes: 15))
        .toUtc()
        .toIso8601String();
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..handle('GET', '/api/deals/7', (_) {
        final deal = _senderDeal(
          status: 'picked_up',
          pickupConfirmedAt: '2026-08-30T10:00:00Z',
        );
        deal['handover'] = {
          'deal_status': 'picked_up',
          'pickup_confirmed_at': '2026-08-30T10:00:00Z',
          'delivery_code_available_at': deviceFuture,
          'in_delivery_code_buffer': !available,
          'can_reveal_delivery_code': available,
          'traveler_can_view_delivery_code': false,
          'can_submit_delivery_code': available,
          'pickup': {'exists': true, 'status': 'used'},
          'delivery': {
            'exists': true,
            'status': available ? 'active' : 'buffered',
          },
        };
        return FakeResponse(200, deal);
      });
    final container = containerFor(backend);
    await pumpApp(
      tester,
      const DeliveryScreen(dealId: 7),
      container: container,
    );
    await tester.pumpAndSettle();
    final l = L.of(tester.element(find.byType(DeliveryScreen)));
    expect(find.text(l.deliveryCodeReveal), findsNothing);
    available = true;
    await _emit(
      tester,
      container,
      type: 'handover.delivery_code_available',
      eventId: 'code-ready-7',
      data: {'deal_id': 7, 'match_id': 77},
    );
    expect(find.text(l.deliverySafetyWaitingSenderBody), findsNothing);
    expect(find.text(l.deliveryCodeReveal), findsOneWidget);
  });
}
