/// P-series: how a posting deposit is used on the deal balance, and the
/// `payout_account_required` refusal at checkout.
///
/// A deposit paid in dinars cannot go to a traveler paid in euros, so the
/// server reports it as counting toward Wassla's fee, states the currency it
/// was paid in, and says what part of it is refunded. The deal payment screen
/// must say those three things plainly — the sender paid this money and is
/// owed a true sentence about where it went.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/domain/payment.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _reference = 'p-series-fixture';
const _phone = DeviceProfile(name: '360 px', size: Size(360, 800));

/// A deal balance order whose deposit credit carries the P-series fields.
Map<String, dynamic> _order({
  String kind = 'fee',
  String currency = 'EUR',
  int unused = 0,
  int credit = 700,
  List<Map<String, dynamic>>? providers,
  String? reason,
}) => {
  'public_reference': _reference,
  'purpose': 'deal_balance',
  'status': 'pending',
  'currency': 'EUR',
  'amount_eur_cents': 4200,
  'deposit_credit_eur_cents': credit,
  'deposit_credit_kind': kind,
  'deposit_currency': currency,
  'deposit_unused_eur_cents': unused,
  'paid_eur_cents': 0,
  'outstanding_eur_cents': 4200,
  'deal_id': 7,
  'checkout_state': 'ready',
  'payment_options_reason': reason,
  'providers':
      providers ??
      [
        {
          'provider': 'stripe',
          'available': true,
          'payment_currency': 'EUR',
          'settlement_amount_minor': 4200,
          'settlement_amount_exponent': 2,
          'supports_guest_payment': true,
        },
      ],
};

FakeBackend _backend(Map<String, dynamic> order) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/deals/7', FakeResponse(200, dealFixture(id: 7)))
  ..on(
    'GET',
    '/api/deals/7/payment',
    FakeResponse(200, {
      'deal_id': 7,
      'deal_status': 'payment_required',
      'currency': 'EUR',
      'traveler_reward_eur_cents': 3500,
      'traveler_total_eur_cents': 3500,
      'platform_fee_eur_cents': 700,
      'sender_total_with_boost_eur_cents': 4200,
      'order': order,
    }),
  )
  ..on('GET', '/api/payments/orders/$_reference', FakeResponse(200, order));

void main() {
  group('the order carries how the deposit was used', () {
    test('present fields are read', () {
      final order = PaymentOrder.fromJson(const {
        'public_reference': 'ref-1',
        'purpose': 'deal_balance',
        'status': 'pending',
        'currency': 'EUR',
        'amount_eur_cents': 4200,
        'deposit_credit_eur_cents': 700,
        'deposit_credit_kind': 'fee',
        'deposit_currency': 'DZD',
        'deposit_unused_eur_cents': 500,
        'outstanding_eur_cents': 3500,
      });

      expect(order.depositCreditKind, 'fee');
      expect(order.depositCurrency, 'DZD');
      expect(order.depositUnused, Money.eurCents(500));
    });

    test('absent fields read empty and zero, never invented', () {
      final order = PaymentOrder.fromJson(const {
        'public_reference': 'ref-1',
        'purpose': 'deal_balance',
        'status': 'pending',
        'currency': 'EUR',
        'amount_eur_cents': 4200,
        'deposit_credit_eur_cents': 700,
        'outstanding_eur_cents': 3500,
      });

      expect(order.depositCreditKind, isEmpty);
      expect(order.depositCurrency, isEmpty);
      expect(order.depositUnused, Money.zeroEur);
    });
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    group(
      'the deal payment screen explains the deposit in ${locale.languageCode}',
      () {
        Future<void> pump(
          WidgetTester tester,
          Map<String, dynamic> order,
        ) async {
          await pumpApp(
            tester,
            const DealPaymentScreen(dealId: 7),
            container: containerFor(_backend(order)),
            device: _phone,
            locale: locale,
          );
          await tester.pumpAndSettle();
        }

        testWidgets('a fee deposit in euros, with nothing unused', (
          tester,
        ) async {
          await pump(tester, _order(kind: 'fee', currency: 'EUR'));
          final l = lookupL(locale);

          expect(find.text(l.moneyDepositPaidFee), findsOneWidget);
          expect(find.text(l.moneyDepositPaid), findsNothing);
          expect(
            find.text(l.moneyDepositFeeNotice(l.moneyCurrencyEuros)),
            findsOneWidget,
          );
          expect(
            find.textContaining(l.moneyDepositRefundDzdNote),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        });

        testWidgets('a fee deposit in dinars with an unused part to refund', (
          tester,
        ) async {
          await pump(tester, _order(kind: 'fee', currency: 'DZD', unused: 500));
          final l = lookupL(locale);
          final refund = [
            l.moneyDepositRefundNotice(
              Money.eurCents(500).format(locale),
              l.moneyCurrencyDinars,
            ),
            l.moneyDepositRefundDzdNote,
          ].join(' ');

          expect(find.text(l.moneyDepositPaidFee), findsOneWidget);
          expect(
            find.text(l.moneyDepositFeeNotice(l.moneyCurrencyDinars)),
            findsOneWidget,
          );
          expect(find.text(refund), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('a price deposit keeps the old label and adds nothing', (
          tester,
        ) async {
          await pump(tester, _order(kind: 'price', currency: 'EUR'));
          final l = lookupL(locale);

          expect(find.text(l.moneyDepositPaid), findsOneWidget);
          expect(find.text(l.moneyDepositPaidFee), findsNothing);
          expect(
            find.textContaining(l.moneyDepositFeeNotice(l.moneyCurrencyEuros)),
            findsNothing,
          );
          expect(
            find.textContaining(l.moneyDepositRefundDzdNote),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        });
      },
    );
  }

  testWidgets('a payout account requirement is said at checkout', (
    tester,
  ) async {
    await pumpApp(
      tester,
      const DealPaymentScreen(dealId: 7),
      container: containerFor(
        _backend(
          _order(
            kind: '',
            credit: 0,
            providers: const [],
            reason: 'payout_account_required',
          ),
        ),
      ),
      device: _phone,
    );
    await tester.pumpAndSettle();
    final l = lookupL(const Locale('en'));

    expect(find.text(l.paymentPayoutAccountRequired), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
