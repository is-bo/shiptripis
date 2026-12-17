/// Phase J3 Acceptance: Pricing quote, Deposit presets & guidance,
/// Additive Boost, Guest Payer Sheet, and Wax Seal Payment Success UX.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/domain/communication_language.dart';
import 'package:shiptrip/domain/payment.dart';
import 'package:shiptrip/domain/pricing.dart';
import 'package:shiptrip/design/components/route.dart';
import 'package:shiptrip/features/common/payment_result.dart';
import 'package:shiptrip/features/guest/guest_payment_sheet.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

PaymentOrder _mockOrder({
  required String ref,
  required PaymentPurpose purpose,
  required PaymentOrderStatus status,
  Money? paid,
  Money? outstanding,
  PaymentSettlement? settlement,
}) => PaymentOrder(
  publicReference: ref,
  purpose: purpose,
  status: status,
  currency: 'EUR',
  attempts: const [],
  refunds: const [],
  providers: const [],
  paid: paid,
  outstanding: outstanding,
  settlement: settlement,
);

/// The shared J7D result for [order], as the app builds it for a settled
/// payment. Replaces the J3 receipt widget.
Widget _settledResult(PaymentOrder order, {bool published = false}) => Builder(
  builder: (context) => SingleChildScrollView(
    child: PaymentResultView(
      content: settledPaymentResult(
        l: L.of(context),
        locale: Localizations.localeOf(context),
        order: order,
        justPaid: true,
        requestPublished: published,
      ),
      routeStops: const [
        InlineRouteStop(label: 'Paris'),
        InlineRouteStop(label: 'Algiers'),
      ],
    ),
  ),
);

void main() {
  group('J3 Domain Models & Backend Contract Parsing', () {
    test('PostingPrice parses the fixed posting price contract', () {
      final quote = PostingPrice.fromJson(const {
        'currency': 'EUR',
        'traveler_reward_eur_cents': 1650,
        'economics': {
          'traveler_reward_minor': 1650,
          'commission_rate_bps': 2500,
          'platform_fee_minor': 413,
          'sender_total_minor': 2063,
        },
        'commission_rate_bps': 2500,
        'pricing_version': 'v1',
        'actual_weight_kg': '1.00',
        'volumetric_weight_kg': '1.50',
        'chargeable_weight_kg': '1.5',
      });

      expect(quote.currency, 'EUR');
      expect(quote.travelerReward, Money.eurCents(1650));
      expect(quote.economics.travelerReward, Money.eurCents(1650));
      expect(quote.platformFee, Money.eurCents(413));
      expect(quote.senderTotal, Money.eurCents(2063));
      expect(quote.commissionRateBps, 2500);
      expect(quote.pricingVersion, 'v1');
      expect(quote.isPricedBySize, isTrue);
    });

    test('RequestPricing parses the fixed price, payment and actions', () {
      final json = {
        'delivery_request_id': 42,
        'request_status': 'open',
        'currency': 'EUR',
        'price': {
          'currency': 'EUR',
          'traveler_reward_eur_cents': 1650,
          'economics': {
            'traveler_reward_minor': 1650,
            'commission_rate_bps': 2500,
            'platform_fee_minor': 413,
            'sender_total_minor': 2063,
          },
          'commission_rate_bps': 2500,
          'pricing_version': 'v1',
        },
        'boost': {
          'boost_eur_cents': 500,
          'boost_platform_fee_eur_cents': 125,
          'boost_sender_cost_eur_cents': 625,
          'boost_traveler_bonus_eur_cents': 500,
          'base_reward_eur_cents': 1650,
          'total_offered_reward_eur_cents': 2150,
        },
        'chosen_terms': {
          'terms_status': 'frozen',
          'currency': 'EUR',
          'traveler_reward_minor': 1650,
          'platform_fee_minor': 413,
          'sender_total_minor': 2063,
          'boost_amount_minor': 500,
          'boost_platform_fee_minor': 125,
          'traveler_total_minor': 2150,
          'sender_total_with_boost_minor': 2688,
        },
        'payment': {
          'reference': 'pay-ref',
          'amount_eur_cents': 2063,
          'paid_eur_cents': 2063,
          'outstanding_eur_cents': 0,
          'order_status': 'paid',
        },
        'deadline_passed': true,
        'auto_refund_at': '2026-12-24T09:00:00Z',
        'actions': {
          'can_pay': false,
          'can_edit_boost': true,
          'can_extend_deadline': true,
          'can_cancel': true,
        },
      };

      final reqPricing = RequestPricing.fromJson(json);
      expect(reqPricing.price.senderTotal, Money.eurCents(2063));
      expect(reqPricing.boost.amount, Money.eurCents(500));
      expect(reqPricing.chosenTerms.senderTotalWithBoost, Money.eurCents(2688));
      expect(reqPricing.payment?.amount, Money.eurCents(2063));
      expect(reqPricing.deadlinePassed, isTrue);
      expect(reqPricing.autoRefundAt!.toUtc(), DateTime.utc(2026, 12, 24, 9));
      expect(reqPricing.actions.canPay, isFalse);
      expect(reqPricing.actions.canEditBoost, isTrue);
      expect(reqPricing.actions.canExtendDeadline, isTrue);
      expect(reqPricing.actions.canCancel, isTrue);
    });

    test('PaymentSettlement parses settlement next steps', () {
      final depositJson = {
        'is_settled': true,
        'purpose': 'posting_deposit',
        'paid_eur_cents': 500,
        'currency': 'EUR',
        'paid_by': 'sender',
        'next_step': 'await_offers',
      };
      final depositSettlement = PaymentSettlement.fromJson(depositJson);
      expect(depositSettlement.purpose, PaymentPurpose.postingDeposit);
      expect(depositSettlement.nextStep, PaymentSettlementNextStep.awaitOffers);
      expect(depositSettlement.paid, Money.eurCents(500));

      final dealJson = {
        'is_settled': true,
        'purpose': 'deal_balance',
        'paid_eur_cents': 3500,
        'currency': 'EUR',
        'paid_by': 'guest',
        'next_step': 'await_pickup',
      };
      final dealSettlement = PaymentSettlement.fromJson(dealJson);
      expect(dealSettlement.purpose, PaymentPurpose.dealBalance);
      expect(dealSettlement.nextStep, PaymentSettlementNextStep.awaitPickup);
      expect(dealSettlement.paidBy, 'guest');
    });

    test('GuestPaymentLink parses token and paymentLink', () {
      final json = {
        'token': 'test_token_abc',
        'currency': 'EUR',
        'communication_language': 'en',
        'payment_link': 'https://test.shiptrip.app/pay/test_token_abc',
        'expires_at': '2026-09-20T12:00:00Z',
        'reissued': false,
      };
      final link = GuestPaymentLink.fromJson(json);
      expect(link.token, 'test_token_abc');
      expect(link.paymentLink, 'https://test.shiptrip.app/pay/test_token_abc');
      expect(link.reissued, isFalse);
      expect(link.communicationLanguage, CommunicationLanguage.english);
    });
  });

  group('J3 Wax Seal Receipt & Payment Success View', () {
    for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
      testWidgets(
        'renders wax seal, receipt, and next step in ${locale.languageCode}',
        (tester) async {
          final settlement = PaymentSettlement(
            isSettled: true,
            purpose: PaymentPurpose.postingDeposit,
            currency: 'EUR',
            amount: Money.eurCents(500),
            paid: Money.eurCents(500),
            depositCredited: null,
            remaining: null,
            refunded: null,
            paidBy: 'sender',
            nextStep: PaymentSettlementNextStep.awaitOffers,
          );

          final order = _mockOrder(
            ref: 'order_test_ref_9999',
            purpose: PaymentPurpose.postingDeposit,
            status: PaymentOrderStatus.paid,
            paid: Money.eurCents(500),
            settlement: settlement,
          );

          await pumpApp(
            tester,
            Scaffold(body: _settledResult(order, published: true)),
            locale: locale,
          );
          await tester.pumpAndSettle();

          final l = L.of(tester.element(find.byType(PaymentResultView)));

          // The seal carries a check *icon*: the app's faces have no check
          // glyph, and a "✓" rendered as an empty box on a real screen (J7C).
          expect(find.text('✓'), findsNothing);
          expect(find.byIcon(Icons.check_rounded), findsWidgets);

          // The route is the shared InlineRoute, whose arrow mirrors itself in
          // Arabic; the stops read in travel order either way.
          expect(find.text('Paris'), findsOneWidget);
          expect(find.text('Algiers'), findsOneWidget);
          final paris = tester.getCenter(find.text('Paris')).dx;
          final algiers = tester.getCenter(find.text('Algiers')).dx;
          expect(
            locale.languageCode == 'ar' ? paris > algiers : paris < algiers,
            isTrue,
          );

          // Purpose-aware outcome and next step.
          expect(find.text(l.payResultRequestPublished), findsOneWidget);
          expect(find.text(l.payResultPaymentNext), findsOneWidget);
        },
      );
    }

    testWidgets('Arabic payment success keeps RTL directionality', (
      tester,
    ) async {
      final settlement = PaymentSettlement(
        isSettled: true,
        purpose: PaymentPurpose.dealBalance,
        currency: 'EUR',
        amount: Money.eurCents(4000),
        paid: Money.eurCents(4000),
        depositCredited: null,
        remaining: null,
        refunded: null,
        paidBy: 'guest',
        nextStep: PaymentSettlementNextStep.awaitPickup,
      );

      final order = _mockOrder(
        ref: 'order_test_ref_8888',
        purpose: PaymentPurpose.dealBalance,
        status: PaymentOrderStatus.paid,
        paid: Money.eurCents(4000),
        settlement: settlement,
      );

      await pumpApp(
        tester,
        Scaffold(body: _settledResult(order)),
        locale: const Locale('ar'),
      );
      await tester.pumpAndSettle();

      expect(
        Directionality.of(tester.element(find.byType(PaymentResultView))),
        TextDirection.rtl,
      );
      final l = L.of(tester.element(find.byType(PaymentResultView)));
      expect(find.text(l.payResultDealNext), findsOneWidget);
      expect(find.text(l.payResultPaidInFull), findsOneWidget);
    });
  });

  group('J3 Guest Payment Sheet', () {
    testWidgets(
      'renders guest payment link generation and share/copy buttons',
      (tester) async {
        final backend = FakeBackend()
          ..on(
            'POST',
            '/api/payments/orders/order_test_123/guest-link',
            const FakeResponse(201, {
              'state': 'active',
              'can_create': true,
              'can_revoke': true,
              'token': 'token_xyz_456',
              'currency': 'EUR',
              'communication_language': 'en',
              'payment_link':
                  'https://test.shiptrip.app/guest-pay/token_xyz_456',
              'expires_at': '2026-09-20T12:00:00Z',
              'reissued': false,
            }),
          )
          ..on(
            'GET',
            '/api/payments/orders/order_test_123/guest-link',
            const FakeResponse(200, {
              'state': 'none',
              'can_create': true,
              'can_revoke': false,
            }),
          );

        final order = _mockOrder(
          ref: 'order_test_123',
          purpose: PaymentPurpose.dealBalance,
          status: PaymentOrderStatus.pending,
          outstanding: Money.eurCents(3500),
        );

        await pumpApp(
          tester,
          Scaffold(body: GuestPaymentSheet(order: order)),
          container: containerFor(backend),
          locale: const Locale('en'),
        );
        await tester.pumpAndSettle();

        final l = L.of(tester.element(find.byType(GuestPaymentSheet)));

        expect(find.text(l.guestPaymentTitle), findsOneWidget);
        expect(find.text(l.guestShareLead), findsOneWidget);
        expect(find.text(l.guestCopyAction), findsOneWidget);
        expect(find.byIcon(Icons.copy_rounded), findsWidgets);
        expect(
          backend.to('POST', '/api/payments/orders/order_test_123/guest-link'),
          hasLength(1),
        );
      },
    );
  });
}
