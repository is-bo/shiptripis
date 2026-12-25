/// New look area B branch coverage: dispute states & evidence ownership,
/// cancellation states, problem-report money hint, partial payment caption,
/// and review tag capitalization & Arabic route isolation.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/trip.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/features/deals/cancel_screen.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/deals/rate_screen.dart';
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/problems/problem_widgets.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));

Map<String, dynamic> _deal({
  required bool sender,
  required String status,
  List<String> actions = const [],
  Map<String, dynamic>? terms,
  bool canRate = false,
}) => {
  'id': 7,
  'sender_id': sender ? 42 : 99,
  'traveler_id': sender ? 99 : 42,
  'status': status,
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'pickup_city': 'Paris',
  'delivery_city': 'Algiers',
  'counterparty': {
    'id': sender ? 99 : 42,
    'name': sender ? 'Karim Benali' : 'Nadia Haddad',
  },
  'parcel': {'title': 'Winter clothes', 'category': 'clothing'},
  'available_actions': actions,
  'terms': ?terms,
  'ratings': canRate
      ? {
          'state': 'available',
          'deal_id': 7,
          'window_open': true,
          'can_rate': true,
          'submitted': false,
          'allowed_tags': const ['punctual', 'careful_handling'],
        }
      : null,
};

Map<String, dynamic> _dispute({
  required String status,
  String? resolution,
  int? senderRefund,
  int? collectedTotal,
  int? travelerPayout,
  int openedById = 42,
  String openedByRole = 'sender',
  bool payoutFrozen = true,
  bool payoutAlreadySettled = false,
  List<Map<String, dynamic>> evidence = const [],
}) => {
  'id': 9,
  'public_reference': 'DSP-9',
  'deal_id': 7,
  'status': status,
  'category': 'damaged',
  'reason_text': 'Damaged.',
  'opened_by_id': openedById,
  'opened_by_role': openedByRole,
  'resolution': resolution,
  'sender_refund_eur_cents': ?senderRefund,
  'collected_total_eur_cents': ?collectedTotal,
  'traveler_payout_eur_cents': ?travelerPayout,
  'payout_frozen': payoutFrozen,
  'payout_already_settled': payoutAlreadySettled,
  'evidence': evidence,
  'events': <Object>[],
};

void main() {
  testWidgets(
    'dispute waiting for proof asks for it and distinguishes both sides proof',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(200, _deal(sender: true, status: 'disputed')),
        )
        ..on(
          'GET',
          '/api/disputes/9',
          FakeResponse(
            200,
            _dispute(
              status: 'awaiting_evidence',
              openedById: 99,
              openedByRole: 'traveler',
              evidence: const [
                {
                  'id': 1,
                  'dispute_id': 9,
                  'submitted_by_id': 42,
                  'kind': 'text',
                  'text': 'My note',
                  'has_file': false,
                },
                {
                  'id': 2,
                  'dispute_id': 9,
                  'submitted_by_id': 99,
                  'kind': 'text',
                  'text': 'Other note',
                  'has_file': false,
                },
              ],
            ),
          ),
        );
      await pumpApp(
        tester,
        const DisputeDetailScreen(disputeId: 9),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.disputeWaitingProofTitle), findsOneWidget);
      expect(find.text(l.disputeStageOtherTold('Karim')), findsOneWidget);
      expect(find.text(l.disputeWhatBothSent), findsOneWidget);
      expect(find.text(l.disputePayoutFrozenTitle), findsOneWidget);
    },
  );

  testWidgets(
    'dispute decision with no amounts hides money hero and money rows',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(200, _deal(sender: true, status: 'completed')),
        )
        ..on(
          'GET',
          '/api/disputes/9',
          FakeResponse(
            200,
            _dispute(
              status: 'resolved',
              resolution: 'partial_split',
              payoutFrozen: false,
            ),
          ),
        );
      await pumpApp(
        tester,
        const DisputeDetailScreen(disputeId: 9),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.disputeDecidedSplitSenderTitle), findsOneWidget);
      expect(find.byType(MoneyHero), findsNothing);
      expect(find.text(l.disputeBackHowPaidTitle), findsNothing);
      expect(find.text(l.disputeNoRefundSentTitle), findsNothing);
      expect(find.text(l.disputeDecisionNotReceiptShort), findsOneWidget);
      expect(find.byType(StepRail), findsOneWidget);
    },
  );

  testWidgets(
    'dispute decision shows instead-of only when traveler pay arrives',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(
            200,
            _deal(
              sender: false,
              status: 'completed',
              terms: const {'currency': 'EUR', 'traveler_total_minor': 3400},
            ),
          ),
        )
        ..on(
          'GET',
          '/api/disputes/9',
          FakeResponse(
            200,
            _dispute(
              status: 'resolved',
              resolution: 'partial_split',
              openedById: 99,
              openedByRole: 'sender',
              travelerPayout: 1700,
              payoutFrozen: false,
            ),
          ),
        );
      await pumpApp(
        tester,
        const DisputeDetailScreen(disputeId: 9),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.disputeInsteadOf('€34')), findsOneWidget);
      expect(find.text(l.disputeSentLikeOtherPayTitle), findsOneWidget);
      expect(find.text(l.disputeFollowInYourMoney), findsOneWidget);
      expect(find.text(l.disputeDecisionNotReceiptShort), findsOneWidget);
    },
  );

  testWidgets(
    'early sender cancel shows Free until cutoff and keeps confirm dialog figures',
    (tester) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(200, _deal(sender: true, status: 'funded')),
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
            'collected_eur_cents': 4250,
            'sender_refund_eur_cents': 4250,
            'not_refunded_eur_cents': 0,
            'is_moneyless': false,
            'is_full_refund': true,
            'is_late': false,
            'cutoff_at': '2026-12-26T12:30:00Z',
          }),
        );
      await pumpApp(
        tester,
        const CancelScreen(dealId: 7),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.cancelTitle), findsOneWidget);
      expect(find.text(l.cancelYouGetBack), findsOneWidget);
      expect(find.text(l.cancelFullRefund), findsOneWidget);
      expect(find.textContaining('Free until'), findsOneWidget);
      expect(find.text(l.cancelKeepAction), findsOneWidget);

      await tester.tap(find.text(l.cancelConfirmAction));
      await tester.pumpAndSettle();
      expect(find.byType(MoneyBreakdown), findsOneWidget);
      expect(find.text(l.moneyTotalPaid), findsOneWidget);
      expect(find.text(l.moneyRefundToYou), findsOneWidget);
    },
  );

  testWidgets(
    'problem report shows dispute hint only when a dispute can be opened',
    (tester) async {
      Future<void> pumpFor({required bool canDispute}) async {
        final dealMap = _deal(
          sender: true,
          status: 'in_transit',
          actions: canDispute ? const ['open_dispute'] : const [],
        );
        final deal = Deal.fromJson(dealMap);
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on('GET', '/api/deals/7', FakeResponse(200, dealMap))
          ..on(
            'GET',
            '/api/deals/7/problems',
            const FakeResponse(200, {
              'deal_id': 7,
              'viewer_role': 'sender',
              'no_show_kind': 'traveler_no_show',
              'can_report_no_show': false,
              'reportable_kinds': ['parcel_damaged'],
              'claimable_kinds': <Object>[],
              'photo_kinds': ['parcel_damaged'],
              'results': <Object>[],
            }),
          );
        await pumpApp(
          tester,
          Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: FilledButton(
                  onPressed: () => showDeliveryHelp(ctx, deal),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
          container: containerFor(backend),
          device: _phone,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));
        await tester.tap(find.text(l.disputeReasonDamaged));
        await tester.pumpAndSettle();
      }

      final l = lookupL(const Locale('en'));
      await pumpFor(canDispute: true);
      expect(find.text(l.problemDoesNotStopMoney), findsOneWidget);
      expect(find.text(l.problemNextBody), findsNothing);
      expect(find.text(l.problemPhotoOnlyStaff), findsOneWidget);

      await pumpFor(canDispute: false);
      expect(find.text(l.problemDoesNotStopMoney), findsNothing);
      expect(find.text(l.problemNextBody), findsOneWidget);
    },
  );

  testWidgets(
    'partial payment with both paid and deposit credit moves both into Details',
    (tester) async {
      final order = {
        'public_reference': 'ord_both',
        'purpose': 'deal_balance',
        'status': 'partially_paid',
        'currency': 'EUR',
        'amount_eur_cents': 5000,
        'deposit_credit_eur_cents': 1000,
        'paid_eur_cents': 1500,
        'outstanding_eur_cents': 2500,
        'deal_id': 7,
        'attempts': <Object>[],
        'refunds': <Object>[],
        'providers': const [
          {
            'provider': 'stripe',
            'available': true,
            'payment_currency': 'EUR',
            'settlement_amount_minor': 2500,
            'settlement_amount_exponent': 2,
            'supports_guest_payment': false,
            'unavailable_reason': '',
          },
        ],
        'checkout_state': 'ready',
      };
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(200, _deal(sender: true, status: 'payment_required')),
        )
        ..on(
          'GET',
          '/api/deals/7/payment',
          FakeResponse(200, {
            'deal_id': 7,
            'deal_status': 'payment_required',
            'currency': 'EUR',
            'sender_total_with_boost_eur_cents': 5000,
            'order': order,
          }),
        )
        ..on('GET', '/api/payments/orders/ord_both', FakeResponse(200, order));
      await pumpApp(
        tester,
        const DealPaymentScreen(dealId: 7),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.paymentPayWhatIsLeftTitle), findsOneWidget);
      expect(find.text(l.paymentLeftToPay), findsOneWidget);
      // Neither paid nor credit alone equals total paid; no client addition.
      expect(find.textContaining('of €50 is already paid'), findsNothing);

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text(l.moneyTotal), findsOneWidget);
      expect(find.text(l.paymentSummaryAlreadyPaid), findsOneWidget);
      expect(find.text(l.moneyDepositPaid), findsOneWidget);
    },
  );

  testWidgets('Arabic review isolates Latin parcel and route names', (
    tester,
  ) async {
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(
          200,
          _deal(sender: true, status: 'completed', canRate: true),
        ),
      );
    await pumpApp(
      tester,
      const RateScreen(dealId: 7, score: 5),
      container: containerFor(backend),
      device: _phone,
      locale: const Locale('ar'),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        '\u2068Winter clothes\u2069 · \u2067Paris\u200F ← Algiers\u200F\u2069',
      ),
      findsOneWidget,
    );
  });
}
