/// A deal balance after the fixed price (FP): the posting payment is credited.
///
/// The sender paid the whole fixed price before posting, so a deal balance only
/// exists when a Boost is still to pay. The screen shows the posting payment as
/// already paid and the rest to pay, and offers card payment before the
/// traveler's payout setup.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _reference = 'fp-deal-fixture';
const _phone = DeviceProfile(name: '360 px', size: Size(360, 800));

/// A deal balance order: the posting payment credited, a Boost left to pay.
Map<String, dynamic> _order({int credit = 4200}) => {
  'public_reference': _reference,
  'purpose': 'deal_balance',
  'status': 'pending',
  'currency': 'EUR',
  'amount_eur_cents': 4825,
  'deposit_credit_eur_cents': credit,
  'paid_eur_cents': 0,
  'outstanding_eur_cents': 4825 - credit,
  'deal_id': 7,
  'checkout_state': 'ready',
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'settlement_amount_minor': 625,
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
      'sender_total_with_boost_eur_cents': 4825,
      'order': order,
    }),
  )
  ..on('GET', '/api/payments/orders/$_reference', FakeResponse(200, order));

void main() {
  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      'the posting payment reads as already paid in ${locale.languageCode}',
      (tester) async {
        await pumpApp(
          tester,
          const DealPaymentScreen(dealId: 7),
          container: containerFor(_backend(_order())),
          device: _phone,
          locale: locale,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);

        expect(find.text(l.paymentPayWhatIsLeftTitle), findsOneWidget);
        expect(find.text(l.paymentLeftToPay), findsOneWidget);
        await tester.tap(find.text(l.requestDetails));
        await tester.pumpAndSettle();
        expect(find.text(l.moneyDepositPaid), findsOneWidget);
        expect(find.text(l.moneyBoostBonus), findsNothing);
        expect(find.textContaining('Wassla fee'), findsNothing);
        expect(find.textContaining('Boost fee'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'euro checkout offers card payment before traveler payout setup',
    (tester) async {
      await pumpApp(
        tester,
        const DealPaymentScreen(dealId: 7),
        container: containerFor(_backend(_order(credit: 0))),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.paymentProviderStripe), findsOneWidget);
      // Named by the card it takes, ready to be paid with.
      expect(
        tester
            .widget<AppButton>(
              find.widgetWithText(AppButton, l.paymentPayAction('€6.25')),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.text(l.payoutActionSetupEur), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
