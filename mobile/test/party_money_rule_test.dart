/// Party-money visibility rule across every money-bearing screen.
///
/// The sender sees only what they pay in total and what comes back to them.
/// The traveler sees only what they are paid. Neither sees Wassla's fee, a
/// commission rate, a split, or the other side's amount.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/find_travelers.dart';
import 'package:shiptrip/features/common/traveler_candidate_card.dart';
import 'package:shiptrip/features/deals/cancel_screen.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/deals/parcel_refused_screen.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/deals/schedule_change_answer_screen.dart';
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/requests/boost_screen.dart';
import 'package:shiptrip/features/requests/discovery_screen.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/features/requests/product_editor.dart';
import 'package:shiptrip/features/requests/request_create_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'phase_j5_find_travelers_test.dart' as j5;
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/parcel_catalogue_fixture.dart';
import 'support/request_detail.dart';
import 'support/request_form_walk.dart';

const _me = 42;
const _other = 99;
const _en = Locale('en');

void _expectNoFeesOrSplit() {
  for (final forbidden in const [
    'Wassla fee',
    'Boost fee',
    'Frais Wassla',
    'Frais Boost',
    'رسوم Wassla',
    'رسوم التعزيز',
    'Traveler receives',
    'commission',
  ]) {
    expect(find.textContaining(forbidden), findsNothing, reason: forbidden);
  }
}

Map<String, dynamic> _placeJson(int id, String name, String country) => {
  'id': id,
  'country_code': country,
  'place_type': 'locality',
  'name': name,
  'display_label': name,
  'parent_name': '',
  'matching_locality': {'id': id, 'name': name},
};

Map<String, dynamic> _dealJson({
  required bool viewerIsSender,
  String status = 'funded',
  Map<String, dynamic>? terms,
}) => {
  'id': 7,
  'accepted_offer_id': 8,
  'delivery_request_id': 42,
  'journey_id': 21,
  'match_id': 77,
  'sender_id': viewerIsSender ? _me : _other,
  'traveler_id': viewerIsSender ? _other : _me,
  'status': status,
  'activity_state': 'active',
  'is_legacy': false,
  'pickup_city': 'Paris',
  'delivery_city': 'Algiers',
  'counterparty': {
    'id': _other,
    'name': viewerIsSender ? 'Amine' : 'Sofiane',
    'photo': null,
  },
  'parcel': {'title': 'Blue box', 'category': 'clothing', 'weight_kg': 2.0},
  'tracking_number': 'WSL-7K3M9QXD',
  'open_issue': false,
  'funded_at': '2026-12-20T09:00:00Z',
  'pickup_confirmed_at': null,
  'delivery_confirmed_at': null,
  'leg_allocations': <Object>[],
  'terms': ?terms,
  'cancellation': {'allowed': true, 'mode': 'funded', 'refusal_code': ''},
};

void main() {
  group('CancelScreen', () {
    testWidgets(
      'sender late cancel shows Total paid, Not refunded, Refund to you; no fee or traveler pay',
      (tester) async {
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7/cancellation',
            const FakeResponse(200, {
              'deal_id': 7,
              'actor_role': 'sender',
              'allowed': true,
              'refusal_code': '',
              'collected_eur_cents': 4800,
              'sender_refund_eur_cents': 3000,
              'not_refunded_eur_cents': 1800,
              'is_moneyless': false,
              'is_full_refund': false,
              'is_late': true,
            }),
          );
        await pumpApp(
          tester,
          const CancelScreen(dealId: 7),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = lookupL(_en);

        expect(find.byType(MoneyHero), findsOneWidget);
        expect(find.text(l.cancelYouGetBack), findsOneWidget);
        expect(find.text(l.disputeOfYouPaid('€48')), findsOneWidget);
        expect(find.text(l.cancelNotRefundedTitle('€18')), findsOneWidget);
        expect(find.text('€30'), findsOneWidget);
        expect(find.text('€10'), findsNothing);
        expect(find.text('€8'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );

    testWidgets('sender early cancel omits Not refunded when zero', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7/cancellation',
          const FakeResponse(200, {
            'deal_id': 7,
            'actor_role': 'sender',
            'allowed': true,
            'refusal_code': '',
            'collected_eur_cents': 4800,
            'sender_refund_eur_cents': 4800,
            'not_refunded_eur_cents': 0,
            'is_moneyless': false,
            'is_full_refund': true,
            'is_late': false,
          }),
        );
      await pumpApp(
        tester,
        const CancelScreen(dealId: 7),
        container: containerFor(backend),
      );
      await tester.pumpAndSettle();
      final l = lookupL(_en);

      expect(find.text(l.cancelYouGetBack), findsOneWidget);
      expect(find.text(l.disputeOfYouPaid('€48')), findsOneWidget);
      expect(find.text(l.cancelFullRefund), findsOneWidget);
      expect(find.textContaining('isn’t refunded'), findsNothing);
      _expectNoFeesOrSplit();
    });

    testWidgets(
      'traveler cancel has no table and shows compensation or plain text without sender totals',
      (tester) async {
        final l = lookupL(_en);
        final cases = <(Map<String, dynamic>, String)>[
          (
            {
              'deal_id': 7,
              'actor_role': 'traveler',
              'allowed': true,
              'refusal_code': '',
              'traveler_compensation_eur_cents': 1000,
              'is_moneyless': false,
              'is_full_refund': false,
              'is_late': false,
            },
            l.cancelTravelerCompensation('€10'),
          ),
          (
            {
              'deal_id': 7,
              'actor_role': 'traveler',
              'allowed': true,
              'refusal_code': '',
              'traveler_compensation_eur_cents': 0,
              'is_moneyless': false,
              'is_full_refund': true,
              'is_late': false,
            },
            l.cancelTravelerFullRefund,
          ),
          (
            {
              'deal_id': 7,
              'actor_role': 'traveler',
              'allowed': true,
              'refusal_code': '',
              'traveler_compensation_eur_cents': 0,
              'is_moneyless': false,
              'is_full_refund': false,
              'is_late': false,
            },
            l.cancelTravelerNoPay,
          ),
        ];

        for (final (quote, expectedText) in cases) {
          final backend = FakeBackend()
            ..on('GET', '/api/me', FakeResponse(200, meFixture()))
            ..on('GET', '/api/deals/7/cancellation', FakeResponse(200, quote));
          await pumpApp(
            tester,
            const CancelScreen(dealId: 7),
            container: containerFor(backend),
          );
          await tester.pumpAndSettle();

          expect(find.byType(MoneyBreakdown), findsNothing);
          expect(find.text(expectedText), findsOneWidget);
          expect(find.text(l.moneyTotalPaid), findsNothing);
          expect(find.text(l.moneyRefundToYou), findsNothing);
          expect(find.text('€48'), findsNothing);
          expect(find.text('€30'), findsNothing);
          _expectNoFeesOrSplit();
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  });

  group('ParcelRefusedScreen', () {
    testWidgets(
      'traveler sees compensation and full-refund text with no MoneyBreakdown or sender total',
      (tester) async {
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealJson(viewerIsSender: false, status: 'pickup_ready'),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/problems',
            const FakeResponse(200, {
              'deal_id': 7,
              'tracking_number': 'WSL-7K3M9QXD',
              'viewer_role': 'traveler',
              'no_show_kind': 'sender_unavailable',
              'can_report_no_show': false,
              'no_show_reason': 'not_open',
              'reportable_kinds': <String>[],
              'claimable_kinds': <String>[],
              'photo_kinds': ['pickup_refused'],
              'refusal_settlement': {'traveler_compensation_eur_cents': 1000},
              'results': [
                {
                  'id': 18,
                  'kind': 'pickup_refused',
                  'status': 'escalated',
                  'reporter_role': 'traveler',
                  'reported_by_me': true,
                  'stage': 'before_pickup',
                  'refusal_reason': 'another_item',
                  'note': '',
                  'has_photo': true,
                  'escalated': true,
                  'created_at': '2026-12-24T15:54:00Z',
                },
              ],
            }),
          )
          ..on(
            'GET',
            '/api/deals/7/cancellation',
            const FakeResponse(200, {
              'deal_id': 7,
              'actor_role': 'traveler',
              'allowed': true,
              'refusal_code': '',
              'traveler_compensation_eur_cents': 0,
              'is_moneyless': false,
              'is_full_refund': true,
              'is_late': false,
            }),
          );
        await pumpApp(
          tester,
          const ParcelRefusedScreen(dealId: 7),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = lookupL(_en);

        expect(find.byType(MoneyBreakdown), findsNothing);
        expect(find.text(l.refusedTravelerWasslaBody('€10')), findsOneWidget);
        expect(
          find.text(l.refusedTravelerCancelFullRefund('Sofiane')),
          findsOneWidget,
        );
        expect(find.text('€48'), findsNothing);
        expect(find.text('€30'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );
  });

  group('ScheduleChangeAnswerScreen', () {
    testWidgets(
      'declined consequence shows Total paid, Not refunded, Refund to you with no fee or traveler pay',
      (tester) async {
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(200, _dealJson(viewerIsSender: true)),
          )
          ..on(
            'GET',
            '/api/deals/7/schedule-change',
            const FakeResponse(200, {
              'deal_id': 7,
              'tracking_number': 'WSL-7K3M9QXD',
              'change': {
                'id': 11,
                'status': 'pending_senders',
                'reason': 'The airline moved my flight.',
                'created_at': '2026-12-01T09:00:00Z',
                'applied_at': null,
                'withdrawn_at': null,
                'material': true,
                'informed': false,
                'reasons': ['shift'],
                'arrival_before': '2026-12-22T13:00:00Z',
                'arrival_after': '2026-12-23T13:00:00Z',
                'pickup_before': '2026-12-22T10:00:00Z',
                'pickup_after': '2026-12-23T10:00:00Z',
                'pickup_time_zone': 'Europe/Paris',
                'delivery_time_zone': 'Africa/Algiers',
                'deadline_at': '2026-12-22T20:00:00Z',
                'consent_state': 'declined',
                'can_answer': false,
                'actions': <String>[],
                'legs': [
                  {
                    'leg_id': 100,
                    'position': 0,
                    'mode': 'FLIGHT',
                    'origin_name': 'Paris',
                    'destination_name': 'Algiers',
                    'origin_time_zone': 'Europe/Paris',
                    'destination_time_zone': 'Africa/Algiers',
                    'depart_at_before': '2026-12-22T10:00:00Z',
                    'arrive_at_before': '2026-12-22T13:00:00Z',
                    'depart_at_after': '2026-12-23T10:00:00Z',
                    'arrive_at_after': '2026-12-23T13:00:00Z',
                    'changed': true,
                  },
                ],
              },
            }),
          )
          ..on(
            'GET',
            '/api/deals/7/cancellation',
            const FakeResponse(200, {
              'deal_id': 7,
              'actor_role': 'sender',
              'caused_by': 'sender',
              'allowed': true,
              'refusal_code': '',
              'collected_eur_cents': 4800,
              'sender_refund_eur_cents': 3000,
              'not_refunded_eur_cents': 1800,
              'is_moneyless': false,
              'is_full_refund': false,
              'is_late': true,
            }),
          );
        await pumpApp(
          tester,
          const ScheduleChangeAnswerScreen(dealId: 7),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = lookupL(_en);

        await tester.scrollUntilVisible(
          find.byType(MoneyBreakdown),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(l.moneyTotalPaid), findsOneWidget);
        expect(find.text(l.moneyNotRefunded), findsOneWidget);
        expect(find.text(l.moneyRefundToYou), findsOneWidget);
        expect(find.text('€48'), findsOneWidget);
        expect(find.text('€18'), findsOneWidget);
        expect(find.text('€30'), findsOneWidget);
        expect(find.text('€10'), findsNothing);
        expect(find.text('€8'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );
  });

  group('DealDetailsScreen (_MoneySection)', () {
    testWidgets(
      'sender sees only You pay; traveler sees only their reward and Boost bonus',
      (tester) async {
        final l = lookupL(_en);
        final senderBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealJson(
                viewerIsSender: true,
                terms: const {
                  'currency': 'EUR',
                  'sender_total_minor': 3750,
                  'sender_total_with_boost_minor': 4250,
                  'is_legacy': false,
                },
              ),
            ),
          );
        await pumpApp(
          tester,
          const DealDetailsScreen(dealId: 7),
          container: containerFor(senderBackend),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.offerYouPaid), findsOneWidget);
        expect(find.text('€42.50'), findsOneWidget);
        expect(find.text(l.moneyBaseReward), findsNothing);
        expect(find.text(l.moneyBoostBonus), findsNothing);
        expect(find.text('€30'), findsNothing);
        expect(find.text('€34'), findsNothing);
        _expectNoFeesOrSplit();

        await tester.pumpWidget(const SizedBox.shrink());

        final travelerBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealJson(
                viewerIsSender: false,
                terms: const {
                  'currency': 'EUR',
                  'traveler_reward_minor': 3000,
                  'boost_amount_minor': 400,
                  'boost_traveler_bonus_minor': 400,
                  'traveler_total_minor': 3400,
                  'is_legacy': false,
                },
              ),
            ),
          );
        await pumpApp(
          tester,
          const DealDetailsScreen(dealId: 7),
          container: containerFor(travelerBackend),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.dealYouGet), findsOneWidget);
        expect(find.text('€34'), findsOneWidget);
        expect(find.textContaining(l.offerBoostLine('€4')), findsOneWidget);
        final allSteps = find.byKey(const ValueKey('deal-all-steps'));
        await tester.scrollUntilVisible(
          allSteps,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(allSteps);
        await tester.pumpAndSettle();
        await tester.tap(allSteps);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(l.moneyBaseReward),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(l.moneyBaseReward), findsOneWidget);
        expect(find.text(l.moneyBoostBonus), findsOneWidget);
        expect(find.text(l.moneyTotalYouReceive), findsOneWidget);
        expect(find.text('€34'), findsWidgets);
        expect(find.text(l.moneyYouPay), findsNothing);
        expect(find.text('€42.50'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );

    for (final compensated in [true, false]) {
      testWidgets('a cancelled delivery never promises the traveler the agreed '
          'pay (${compensated ? 'compensated' : 'nothing due'})', (
        tester,
      ) async {
        final l = lookupL(_en);
        await pumpApp(
          tester,
          const DealDetailsScreen(dealId: 7),
          container: containerFor(
            FakeBackend()
              ..on('GET', '/api/me', FakeResponse(200, meFixture()))
              ..on(
                'GET',
                '/api/deals/7',
                FakeResponse(200, {
                  ..._dealJson(
                    viewerIsSender: false,
                    status: 'cancelled',
                    terms: const {
                      'currency': 'EUR',
                      'traveler_reward_minor': 3000,
                      'boost_traveler_bonus_minor': 400,
                      'traveler_total_minor': 3400,
                      'is_legacy': false,
                    },
                  ),
                  if (compensated)
                    'payout_summary': const {
                      'reference': 'po-7',
                      'deal_id': 7,
                      'amount_eur_cents': 1200,
                      'settlement_currency': 'EUR',
                      'state': 'ready',
                      'display_state': 'ready',
                    },
                }),
              ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('€34'), findsNothing);
        expect(find.textContaining('€4'), findsNothing);
        expect(find.text('€12'), compensated ? findsOneWidget : findsNothing);
        expect(
          find.text(l.dealYouGet),
          compensated ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  group('DealPaymentScreen', () {
    testWidgets(
      'sender sees only payment totals; traveler sees only earnings and status',
      (tester) async {
        final l = lookupL(_en);
        final order = {
          'public_reference': 'ord-7',
          'purpose': 'deal_balance',
          'status': 'pending',
          'currency': 'EUR',
          'amount_eur_cents': 4250,
          'deposit_credit_eur_cents': 3750,
          'paid_eur_cents': 0,
          'outstanding_eur_cents': 500,
          'deal_id': 7,
          'checkout_state': 'ready',
          'attempts': <Object>[],
          'refunds': <Object>[],
          'providers': <Object>[],
        };
        final senderBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealJson(viewerIsSender: true, status: 'payment_required'),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/payment',
            FakeResponse(200, {
              'deal_id': 7,
              'deal_status': 'payment_required',
              'currency': 'EUR',
              'sender_total_with_boost_eur_cents': 4250,
              'order': order,
            }),
          )
          ..on('GET', '/api/payments/orders/ord-7', FakeResponse(200, order));

        await pumpApp(
          tester,
          const DealPaymentScreen(dealId: 7),
          container: containerFor(senderBackend),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.paymentPayWhatIsLeftTitle), findsOneWidget);
        expect(find.text(l.paymentLeftToPay), findsOneWidget);
        await tester.tap(find.text(l.requestDetails));
        await tester.pumpAndSettle();
        expect(find.text(l.moneyDepositPaid), findsOneWidget);
        expect(find.textContaining('€42.50'), findsWidgets);
        expect(find.text(l.moneyBoostBonus), findsNothing);
        expect(find.text('€34'), findsNothing);
        expect(find.text('€30'), findsNothing);
        _expectNoFeesOrSplit();

        await tester.pumpWidget(const SizedBox.shrink());

        final travelerBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealJson(viewerIsSender: false, status: 'payment_required'),
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/payment',
            const FakeResponse(200, {
              'deal_id': 7,
              'deal_status': 'payment_required',
              'currency': 'EUR',
              'traveler_total_eur_cents': 3400,
              'order': {'status': 'required'},
            }),
          );
        await pumpApp(
          tester,
          const DealPaymentScreen(dealId: 7),
          container: containerFor(travelerBackend),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.moneyTotalYouReceive), findsOneWidget);
        expect(find.text('€34'), findsOneWidget);
        expect(find.text(l.moneyYouPay), findsNothing);
        expect(find.text('€42.50'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );
  });

  group('DisputeDetailScreen (_Settlement)', () {
    testWidgets(
      'sender sees Total paid and Refund to you; traveler sees You receive only',
      (tester) async {
        final l = lookupL(_en);
        Map<String, dynamic> baseDispute({required bool traveler}) => {
          'id': 9,
          'public_reference': 'DSP-9',
          'deal_id': 7,
          'deal_status': 'completed',
          'status': 'resolved',
          'category': 'damaged',
          'reason_text': 'Damaged.',
          'opened_by_id': traveler ? _other : _me,
          'opened_by_role': 'sender',
          'opened_at': '2026-08-29T09:00:00Z',
          'protection_ends_at': '2026-09-01T09:00:00Z',
          'resolution': 'partial_split',
          if (traveler)
            'traveler_payout_eur_cents': 1500
          else ...{
            'collected_total_eur_cents': 3500,
            'sender_refund_eur_cents': 2000,
          },
          'resolved_at': '2026-08-30T12:00:00Z',
          'payout_frozen': false,
          'payout_already_settled': false,
          'evidence': <Object>[],
          'events': <Object>[],
        };

        final senderBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/disputes/9',
            FakeResponse(200, baseDispute(traveler: false)),
          );
        await pumpApp(
          tester,
          const DisputeDetailScreen(disputeId: 9),
          container: containerFor(senderBackend),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.disputeOfYouPaid('€35')), findsOneWidget);
        expect(find.text(l.moneyRefundToYou), findsOneWidget);
        expect(find.text('€20'), findsOneWidget);
        expect(find.text(l.moneyYouReceive), findsNothing);
        expect(find.text('€15'), findsNothing);
        _expectNoFeesOrSplit();

        await tester.pumpWidget(const SizedBox.shrink());

        final travelerBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/disputes/9',
            FakeResponse(200, baseDispute(traveler: true)),
          );
        await pumpApp(
          tester,
          const DisputeDetailScreen(disputeId: 9),
          container: containerFor(travelerBackend),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.moneyYouReceive), findsOneWidget);
        expect(find.text('€15'), findsOneWidget);
        expect(find.text(l.moneyTotalPaid), findsNothing);
        expect(find.text(l.moneyRefundToYou), findsNothing);
        expect(find.text('€35'), findsNothing);
        expect(find.text('€20'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );
  });

  group('NegotiationScreen', () {
    testWidgets(
      'sender accepting sends only sender_total_with_boost_minor and sees no fee or traveler pay',
      (tester) async {
        final l = lookupL(_en);
        final senderOffer = {
          'id': 11,
          'match': 77,
          'proposed_by': 'traveler',
          'proposer_id': _other,
          'economics_version': 'v1_eur',
          'currency': 'EUR',
          'boost_terms_status': 'provisional',
          'sender_total_minor': 3750,
          'sender_total_with_boost_minor': 4250,
          'status': 'pending',
          'note': '',
          'awaiting_party': 'sender',
          'awaiting_user_id': _me,
          'allowed_actions': const ['accept', 'decline'],
        };
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/matches/77',
            FakeResponse(200, {
              'id': 77,
              'parcel_id': 42,
              'journey_id': 21,
              'start_leg_id': 31,
              'end_leg_id': 32,
              'sender_id': _me,
              'traveler_id': _other,
              'sender_name': 'Amina',
              'traveler_name': 'Karim',
              'status': 'pending',
              'latest_offer': senderOffer,
              'parcel': {
                'id': 42,
                'kind': 'delivery',
                'actual_weight_kg': '2.00',
                'origin': {'id': 1, 'name': 'Paris', 'country_code': 'FR'},
                'destination': {
                  'id': 2,
                  'name': 'Algiers',
                  'country_code': 'DZ',
                },
              },
            }),
          )
          ..on(
            'GET',
            '/api/matches/77/offers',
            FakeResponse(200, [senderOffer]),
          )
          ..on(
            'POST',
            '/api/offers/11/accept',
            FakeResponse(201, _dealJson(viewerIsSender: true)),
          );

        await pumpApp(
          tester,
          const NegotiationScreen(matchId: 77),
          container: containerFor(backend),
          routed: true,
          extraRoutes: [
            GoRoute(
              path: '/deals/:id',
              name: Routes.deal,
              builder: (_, state) => Text('deal ${state.pathParameters['id']}'),
            ),
          ],
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(l.requestDetails));
        await tester.pumpAndSettle();
        expect(find.text(l.offerYouPaid), findsOneWidget);
        expect(find.text('€42.50'), findsOneWidget);
        expect(find.text(l.offerBoostIncludedSender), findsOneWidget);
        expect(find.text('€34'), findsNothing);
        expect(find.text('€30'), findsNothing);
        _expectNoFeesOrSplit();

        await tester.tap(find.widgetWithText(AppButton, l.offerYes));
        await tester.pumpAndSettle();
        expect(
          find.text(l.offerAcceptSenderConfirmTitle('€42.50')),
          findsOneWidget,
        );
        expect(find.text(l.offerAcceptSenderBody), findsOneWidget);
        await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
        await tester.pumpAndSettle();

        final sent = backend.lastTo('POST', '/api/offers/11/accept')!;
        expect(sent.body, {'sender_total_with_boost_minor': 4250});
      },
    );
  });

  group('RequestDetailScreen (_PriceSection and is_boosted)', () {
    testWidgets(
      'shows single sender total and recognises is_boosted without boost_eur_cents',
      (tester) async {
        final l = lookupL(_en);
        Map<String, dynamic> requestJson({required bool boosted}) => {
          'id': 42,
          'sender_id': _me,
          'status': 'open',
          'schema_version': 3,
          'title': 'Books',
          'description': '',
          'category': 'documents',
          'fragile': false,
          'handling_notes': '',
          'actual_weight_kg': '2.00',
          'declared_value_eur_cents': 5000,
          'is_boosted': boosted,
          'pickup_place': _placeJson(1, 'Paris', 'FR'),
          'delivery_place': _placeJson(2, 'Algiers', 'DZ'),
          'ready_window_start': '2099-01-02T09:00:00Z',
          'ready_window_end': '2099-01-02T11:00:00Z',
          'deadline_at': '2099-01-05T18:00:00Z',
          'deadline_passed': false,
          'media': <Object>[],
        };
        Map<String, dynamic> pricingJson({required int boostCost}) => {
          'delivery_request_id': 42,
          'request_status': 'open',
          'currency': 'EUR',
          'price': {
            'currency': 'EUR',
            'economics': {'sender_total_minor': 3750},
            'pricing_version': 'v1',
          },
          'boost': {
            'currency': 'EUR',
            'boost_sender_cost_eur_cents': boostCost,
          },
          'chosen_terms': {
            'terms_status': 'frozen',
            'currency': 'EUR',
            'sender_total_minor': 3750,
            'sender_total_with_boost_minor': 3750 + boostCost,
          },
          'payment': {
            'reference': 'pay-42',
            'amount_eur_cents': 3750 + boostCost,
            'paid_eur_cents': 3750 + boostCost,
            'outstanding_eur_cents': 0,
            'order_status': 'paid',
          },
          'deadline_passed': false,
          'actions': {
            'can_pay': false,
            'can_edit_boost': true,
            'can_extend_deadline': false,
            'can_cancel': true,
          },
        };

        // Unboosted paid parcel shows fixed-price caption and no fee/reward.
        final unboosted = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/parcels/42',
            FakeResponse(200, requestJson(boosted: false)),
          )
          ..on(
            'GET',
            '/api/parcels/42/pricing',
            FakeResponse(200, pricingJson(boostCost: 0)),
          )
          ..on('GET', '/api/matches', const FakeResponse(200, <Object>[]));
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 42),
          container: containerFor(unboosted),
        );
        await tester.pumpAndSettle();
        await openParcelDetails(tester);
        expect(find.text(l.offerYouPaid), findsOneWidget);
        expect(find.text('€37.50'), findsWidgets);
        expect(find.text(l.requestFixedPriceCaption), findsOneWidget);
        expect(find.text('€30'), findsNothing);
        expect(find.text('€7.50'), findsNothing);
        _expectNoFeesOrSplit();

        await tester.pumpWidget(const SizedBox.shrink());

        // Boosted parcel uses is_boosted + boost_sender_cost_eur_cents.
        final boosted = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/parcels/42',
            FakeResponse(200, requestJson(boosted: true)),
          )
          ..on(
            'GET',
            '/api/parcels/42/pricing',
            FakeResponse(200, pricingJson(boostCost: 500)),
          )
          ..on('GET', '/api/matches', const FakeResponse(200, <Object>[]));
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 42),
          container: containerFor(boosted),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.boostSeenFirstNow), findsOneWidget);
        expect(find.text(l.boostCurrentActive('€5')), findsOneWidget);
        await openParcelDetails(tester);
        expect(find.text(l.offerYouPaid), findsOneWidget);
        expect(find.text('€42.50'), findsWidgets);
        expect(find.text(l.requestFixedPriceCaption), findsNothing);
        expect(find.text('€30'), findsNothing);
        expect(find.text('€4'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );
  });

  group('RequestCreateScreen, PostingPaymentScreen, BoostScreen, Discovery', () {
    testWidgets(
      'RequestCreateScreen shows single You pay total and no fee or reward',
      (tester) async {
        final now = DateTime.now();
        final start = DateTime(now.year, now.month, now.day + 1, 9);
        final backend = FakeBackend()
          ..on(
            'GET',
            '/api/parcels/categories',
            FakeResponse(200, testParcelCategories),
          )
          ..on(
            'POST',
            '/api/parcels/pricing-quote',
            const FakeResponse(200, {
              'currency': 'EUR',
              'economics': {'sender_total_minor': 3750},
              'pricing_version': 'v1',
              'actual_weight_kg': '2.00',
              'volumetric_weight_kg': '0.000',
              'chargeable_weight_kg': '2.00',
            }),
          );
        await pumpApp(
          tester,
          RequestCreateScreen(
            debugPricingSeed: RequestCreatePricingSeed(
              pickup: CanonicalPlace.fromJson(_placeJson(1, 'Paris', 'FR')),
              delivery: CanonicalPlace.fromJson(_placeJson(2, 'Algiers', 'DZ')),
              products: const [
                ProductDraft(
                  category: 'clothing',
                  subcategory: 'clothes',
                  quantity: '1',
                  weight: '2.00',
                  value: '60.00',
                ),
              ],
              readyStart: start,
              readyEnd: start.add(const Duration(hours: 2)),
              deadline: start.add(const Duration(days: 2)),
            ),
          ),
          container: containerFor(backend),
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        final l = lookupL(_en);

        await tapInForm(tester, find.text(l.requestDetails));
        final breakdown = tester.widget<MoneyBreakdown>(
          find.descendant(
            of: find.byKey(const ValueKey('request-pricing-totals')),
            matching: find.byType(MoneyBreakdown),
          ),
        );
        expect(breakdown.lines, hasLength(1));
        expect(breakdown.lines.single.label, l.moneyYouPay);
        expect(breakdown.lines.single.amount, Money.eurCents(3750));
        expect(find.text('€30'), findsNothing);
        expect(find.text('€7.50'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );

    testWidgets(
      'PostingPaymentScreen renders total with no split caption or fee',
      (tester) async {
        final order = {
          'public_reference': 'post-ref',
          'purpose': 'posting_deposit',
          'status': 'pending',
          'currency': 'EUR',
          'amount_eur_cents': 3750,
          'outstanding_eur_cents': 3750,
          'checkout_state': 'ready',
          'providers': <Object>[],
        };
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/parcels/42',
            FakeResponse(200, ownRequestFixture(42)),
          )
          ..on(
            'GET',
            '/api/parcels/42/posting-deposit',
            FakeResponse(200, {
              'request_status': 'awaiting_deposit',
              'order': order,
              'price': const {
                'currency': 'EUR',
                'economics': {'sender_total_minor': 3750},
                'pricing_version': 'v1',
              },
            }),
          )
          ..on(
            'GET',
            '/api/payments/orders/post-ref',
            FakeResponse(200, order),
          );
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 42),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final hero = tester.widget<MoneyHero>(find.byType(MoneyHero));
        expect(hero.amount, Money.eurCents(3750));
        expect(hero.caption, isNull);
        expect(find.text('€30'), findsNothing);
        expect(find.text('€7.50'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );

    testWidgets(
      'BoostScreen sends boost_sender_cost_eur_cents, allows 1-cent rounding, and hides fees',
      (tester) async {
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/parcels/42/boost',
            const FakeResponse(200, {
              'delivery_request_id': 42,
              'request_status': 'open',
              'is_owner': true,
              'can_edit': true,
              'ranking_boost_active': false,
              'boost_sender_cost_eur_cents': 0,
              'policy': {
                'currency': 'EUR',
                'enabled': true,
                'minimum_sender_cost_eur_cents': 100,
                'maximum_sender_cost_eur_cents': 10000,
                'settings_version': 'v1',
                'affects_compatibility': false,
                'has_expiry': false,
              },
              'history': <Object>[],
            }),
          )
          ..handle('PUT', '/api/parcels/42/boost', (req) {
            expect(req.body, {'boost_sender_cost_eur_cents': 500});
            return const FakeResponse(200, {
              'delivery_request_id': 42,
              'request_status': 'open',
              'is_owner': true,
              'can_edit': true,
              'ranking_boost_active': false,
              'boost_sender_cost_eur_cents': 0,
              'policy': {
                'currency': 'EUR',
                'enabled': true,
                'minimum_sender_cost_eur_cents': 100,
                'maximum_sender_cost_eur_cents': 10000,
                'settings_version': 'v1',
                'affects_compatibility': false,
                'has_expiry': false,
              },
              'pending_payment': {
                'public_reference': 'b-ref',
                'boost_sender_cost_eur_cents': 499,
                'amount_eur_cents': 499,
                'payment_currency': 'EUR',
              },
              'history': <Object>[],
            });
          })
          ..on(
            'GET',
            '/api/payments/orders/b-ref',
            const FakeResponse(200, {
              'public_reference': 'b-ref',
              'purpose': 'boost',
              'delivery_request_id': 42,
              'amount_eur_cents': 499,
              'outstanding_eur_cents': 499,
              'status': 'pending',
            }),
          );
        await pumpApp(
          tester,
          const BoostScreen(requestId: 42),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        final l = lookupL(_en);

        await tester.tap(find.text(l.boostPreset5));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.boostReview));
        await tester.pumpAndSettle();

        expect(find.text(l.moneyYouPay), findsOneWidget);
        expect(find.text('€4.99'), findsOneWidget);
        expect(find.text(l.boostAsSoonAsYouPay), findsOneWidget);
        expect(find.text('€4'), findsNothing);
        _expectNoFeesOrSplit();
      },
    );

    testWidgets(
      'DiscoveryScreen propose sheet and TravelerCandidateCard hide amounts',
      (tester) async {
        final l = lookupL(_en);
        // TravelerCandidateCard pending pill has no amount.
        await pumpApp(
          tester,
          Scaffold(
            body: TravelerCandidateCard(
              candidate: TravelerCandidate.fromJson(
                j5.candidateFixture(
                  negotiation: const {'match_id': 77, 'state': 'offer_sent'},
                ),
              ),
              onTap: null,
            ),
          ),
        );
        expect(find.text(l.offerStatusPending), findsOneWidget);
        expect(find.textContaining('€'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());

        // DiscoveryScreen propose sheet has no money box about traveler pay.
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(200, j5.pageFixture()),
          );
        await pumpApp(
          tester,
          const DiscoveryScreen(requestId: 5),
          container: containerFor(backend),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Karim'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Request to carry'));
        await tester.pumpAndSettle();

        expect(find.text(l.discoveryAskToCarry('Karim')), findsOneWidget);
        expect(find.textContaining('€'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        _expectNoFeesOrSplit();
      },
    );
  });
}
