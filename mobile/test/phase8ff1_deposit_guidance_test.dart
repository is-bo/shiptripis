/// The posting payment screen shows the server's fixed price and full-payment
/// note before opening a checkout.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/fp_screenshots.dart';
import 'support/harness.dart';

const _reference = 'pay-ref-42';

Map<String, dynamic> _order() => const {
  'public_reference': _reference,
  'purpose': 'posting_deposit',
  'status': 'pending',
  'currency': 'EUR',
  'amount_eur_cents': 2063,
  'outstanding_eur_cents': 2063,
  'checkout_state': 'ready',
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'settlement_amount_minor': 2063,
      'settlement_amount_exponent': 2,
    },
  ],
};

Map<String, dynamic> _price() => const {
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
  'actual_weight_kg': '3.00',
  'volumetric_weight_kg': '1.50',
  'chargeable_weight_kg': '3.0',
};

FakeBackend paymentBackend() => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/parcels/42', FakeResponse(200, ownRequestFixture(42)))
  ..on(
    'GET',
    '/api/parcels/42/posting-deposit',
    FakeResponse(200, {
      'request_status': 'awaiting_deposit',
      'order': _order(),
      'price': _price(),
    }),
  )
  ..on('GET', '/api/payments/orders/$_reference', FakeResponse(200, _order()));

Future<L> pumpPayment(
  WidgetTester tester,
  Locale locale, {
  DeviceProfile device = DeviceProfile.android,
}) async {
  await pumpApp(
    tester,
    const PostingPaymentScreen(requestId: 42),
    container: containerFor(paymentBackend()),
    locale: locale,
    device: device,
  );
  await tester.pumpAndSettle();
  return L.of(tester.element(find.byType(PostingPaymentScreen)));
}

void main() {
  loadFpScreenshotFonts();

  for (final language in const ['en', 'ar']) {
    testWidgets('360 px posting payment in $language', (tester) async {
      final boundary = GlobalKey();
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 42),
        container: containerFor(paymentBackend()),
        locale: Locale(language),
        device: const DeviceProfile(name: '360x740', size: Size(360, 740)),
        captureBoundary: boundary,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await saveFpScreenshot(tester, boundary, 'posting-payment-$language');
    });
  }

  for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
    testWidgets(
      'the fixed price and breakdown render in ${locale.languageCode}',
      (tester) async {
        final l = await pumpPayment(tester, locale);
        expect(find.text(l.postingPaymentTitle), findsOneWidget);
        expect(find.text(l.moneyTravelerReceives), findsWidgets);
        expect(find.text(l.moneyPlatformFee), findsWidgets);
        expect(find.text(l.moneyYouPay), findsWidgets);
        expect(find.text(Money.eurCents(1650).format(locale)), findsWidgets);
        expect(find.text(Money.eurCents(413).format(locale)), findsWidgets);
        expect(find.text(Money.eurCents(2063).format(locale)), findsWidgets);
        await tester.scrollUntilVisible(
          find.text(l.postingPaymentFullPriceNote),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(l.postingPaymentFullPriceNote), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text(l.paymentChooseProvider), findsOneWidget);
        final payLabel = l.paymentPayWith(
          Money.eurCents(2063).format(locale),
          l.paymentProviderStripe,
        );
        await tester.scrollUntilVisible(
          find.text(payLabel),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(payLabel), findsOneWidget);
        final payButton = find.ancestor(
          of: find.text(payLabel),
          matching: find.byType(AppButton),
        );
        expect(
          tester.getSize(payButton.first).height,
          greaterThanOrEqualTo(AppSpace.minTapTarget),
        );
      },
    );
  }

  testWidgets('there is no amount chooser and no posting POST', (tester) async {
    final server = paymentBackend();
    await pumpApp(
      tester,
      const PostingPaymentScreen(requestId: 42),
      container: containerFor(server),
      locale: const Locale('en'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('Deposit'), findsNothing);
    expect(server.to('POST', '/api/parcels/42/posting-deposit'), isEmpty);
  });

  testWidgets('Arabic payment screen remains RTL', (tester) async {
    await pumpPayment(tester, const Locale('ar'));
    expect(
      Directionality.of(tester.element(find.byType(PostingPaymentScreen))),
      TextDirection.rtl,
    );
  });

  testWidgets('large text stays scrollable', (tester) async {
    await pumpPayment(
      tester,
      const Locale('fr'),
      device: DeviceProfile.largeText,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollable), findsWidgets);
  });
}
