import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/guest/guest_pay_screen.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _reference = 'g1c-fixture';
const _phone = DeviceProfile(name: '360 px', size: Size(360, 800));
const _capture = bool.fromEnvironment('G1C_SCREENSHOTS');

Map<String, dynamic> _order({required bool deposit, required String state}) => {
  'public_reference': _reference,
  'purpose': deposit ? 'posting_deposit' : 'deal_balance',
  'status': switch (state) {
    'paid' => 'paid',
    'inactive' => 'cancelled',
    _ => 'pending',
  },
  'amount_eur_cents': 4200,
  'paid_eur_cents': state == 'paid' ? 4200 : 0,
  'outstanding_eur_cents': state == 'paid' ? 0 : 4200,
  'deal_id': deposit ? null : 7,
  'delivery_request_id': deposit ? 77 : null,
  'checkout_state': state,
  'resume_provider': state == 'resumable' ? 'stripe' : null,
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'settlement_amount_minor': 4200,
      'settlement_amount_exponent': 2,
      'supports_guest_payment': true,
    },
    // The rail the payer can switch to while their Stripe checkout is open.
    if (state == 'resumable')
      {
        'provider': 'chargily',
        'available': true,
        'payment_currency': 'DZD',
        'settlement_amount_minor': 6300,
        'settlement_amount_exponent': 0,
        'canonical_amount_eur_cents': 4200,
        'eur_dzd_rate': '150.000000',
        'supports_guest_payment': false,
      },
  ],
};

FakeBackend _backend({required bool deposit, required String state}) {
  final order = _order(deposit: deposit, state: state);
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/parcels/77', FakeResponse(200, ownRequestFixture(77)))
    ..on('GET', '/api/deals/7', FakeResponse(200, dealFixture(id: 7)))
    // Opening a checkout for any rail is answered as already under way: the
    // request is what these tests assert on, not the browser.
    ..on(
      'POST',
      '/api/payments/orders/$_reference/checkout',
      const FakeResponse(409, {
        'code': 'checkout_in_progress',
        'detail': 'A payment for this order is already under way.',
      }),
    )
    ..on(
      'GET',
      '/api/deals/7/payment',
      FakeResponse(200, {
        'deal_id': 7,
        'traveler_reward_eur_cents': 3500,
        'traveler_total_eur_cents': 3500,
        'platform_fee_eur_cents': 700,
        'sender_total_with_boost_eur_cents': 4200,
        'order': order,
      }),
    )
    ..on(
      'GET',
      '/api/parcels/77/posting-deposit',
      FakeResponse(200, {
        'deposit_required': true,
        'request_status': state == 'inactive'
            ? 'cancelled'
            : state == 'paid'
            ? 'open'
            : 'awaiting_deposit',
        'order': order,
      }),
    )
    ..on('GET', '/api/payments/orders/$_reference', FakeResponse(200, order));
}

/// url_launcher's default channel, answering "opened" to every launch — the
/// payer is now on the provider's page as far as the app can tell.
void _stubBrowser(WidgetTester tester, List<String> opened) {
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

Future<void> _screenshot(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  await tester.runAsync(() async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('../docs/screenshots/g1c/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  if (_capture) {
    setUpAll(() async {
      for (final (family, file) in [
        ('Fraunces', 'assets/fonts/Fraunces-Variable.ttf'),
        ('DMSans', 'assets/fonts/DMSans-Variable.ttf'),
        ('NotoSansArabic', 'assets/fonts/NotoSansArabic-Variable.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(file))).load();
      }
    });
  }

  testWidgets('a failed delivery read offers retry before checkout', (
    tester,
  ) async {
    final backend = _backend(deposit: false, state: 'ready')
      ..on('GET', '/api/deals/7', const FakeResponse(503));
    final l = lookupL(const Locale('en'));
    await pumpApp(
      tester,
      const DealPaymentScreen(dealId: 7),
      container: containerFor(backend),
      device: _phone,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(backend.to('GET', '/api/deals/7/payment'), isEmpty);
    expect(find.text(l.actionRetry), findsOneWidget);

    backend.on('GET', '/api/deals/7', FakeResponse(200, dealFixture()));
    await tester.tap(find.text(l.actionRetry));
    await tester.pumpAndSettle();
    expect(find.text(l.paymentChooseProvider), findsOneWidget);
    expect(backend.to('GET', '/api/deals/7'), hasLength(2));
  });

  testWidgets('a non-party sees a refusal and no payment request', (
    tester,
  ) async {
    final backend = _backend(deposit: false, state: 'ready')
      ..on(
        'GET',
        '/api/deals/7',
        FakeResponse(200, {...dealFixture(), 'sender_id': 55}),
      );
    await pumpApp(
      tester,
      const DealPaymentScreen(dealId: 7),
      container: containerFor(backend),
      device: _phone,
    );
    await tester.pumpAndSettle();
    final l = lookupL(const Locale('en'));
    expect(find.text(l.stateForbiddenTitle), findsOneWidget);
    expect(backend.to('GET', '/api/deals/7/payment'), isEmpty);
  });

  for (final deposit in [false, true]) {
    for (final state in [
      'ready',
      'resumable',
      'guest_paying',
      'settling',
      'in_progress',
      'under_review',
      'paid',
      'inactive',
    ]) {
      testWidgets('${deposit ? 'deposit' : 'owner detail'} shows $state', (
        tester,
      ) async {
        await pumpApp(
          tester,
          deposit
              ? const PostingPaymentScreen(requestId: 77)
              : const DealPaymentScreen(dealId: 7),
          container: containerFor(_backend(deposit: deposit, state: state)),
          device: _phone,
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));
        final title = switch (state) {
          'ready' => l.paymentChooseProvider,
          'resumable' => l.paymentWaitingTitle,
          'guest_paying' => l.guestPayingNowTitle,
          'settling' => l.payResultStillCheckingTitle,
          'in_progress' => l.paymentInProgressTitle,
          'under_review' => l.paymentUnderReviewTitle,
          'paid' =>
            deposit ? l.publishedTitle : l.payResultAlreadyCompleteTitle,
          _ => l.paymentOrderClosedTitle,
        };
        expect(find.text(title), findsOneWidget);
        expect(
          find.text(l.paymentContinueAction),
          state == 'resumable' ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  // The old behaviour hid every other rail while a checkout was open, so a
  // payer who could not finish on that rail had to abandon the obligation.
  for (final deposit in [false, true]) {
    for (final language in ['en', 'ar']) {
      testWidgets(
        '${deposit ? 'deposit' : 'owner detail'} resumable offers the other rail under "Or pay another way" and switches on tap ($language)',
        (tester) async {
          final locale = Locale(language);
          final backend = _backend(deposit: deposit, state: 'resumable');
          await pumpApp(
            tester,
            deposit
                ? const PostingPaymentScreen(requestId: 77)
                : const DealPaymentScreen(dealId: 7),
            container: containerFor(backend),
            device: _phone,
            locale: locale,
          );
          await tester.pumpAndSettle();
          final l = lookupL(locale);

          expect(find.text(l.paymentWaitingTitle), findsOneWidget);
          expect(find.text(l.paymentContinueAction), findsOneWidget);
          expect(find.text(l.paymentCheckAgain), findsOneWidget);

          await tester.ensureVisible(find.text(l.paymentProviderChargily));
          await tester.pumpAndSettle();
          final heading = find.text(l.paymentPayAnotherWay);
          expect(heading, findsOneWidget);
          expect(
            Directionality.of(tester.element(heading)),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(find.text(l.paymentProviderChargily), findsOneWidget);
          // The open rail is resumed by "Continue", not listed a second time.
          expect(find.text(l.paymentProviderStripe), findsNothing);

          await tester.tap(find.text(l.paymentProviderChargily));
          await tester.pumpAndSettle();

          final sent = backend.to(
            'POST',
            '/api/payments/orders/$_reference/checkout',
          );
          expect(sent, hasLength(1));
          expect(sent.single.body['provider'], 'chargily');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('the switch is reachable from the checking screen', (
    tester,
  ) async {
    final opened = <String>[];
    _stubBrowser(tester, opened);
    final backend = _backend(deposit: false, state: 'resumable')
      ..on(
        'POST',
        '/api/payments/orders/$_reference/checkout',
        const FakeResponse(201, {
          'id': 5,
          'provider': 'stripe',
          'status': 'checkout_pending',
          'amount_eur_cents': 4200,
          'payment_currency': 'EUR',
          'is_guest_payment': false,
          'failure_code': '',
          'checkout_url': 'https://checkout.stripe.test/c/pay_1',
          'expires_at': '2099-01-01T00:00:00Z',
        }),
      );
    await pumpApp(
      tester,
      const DealPaymentScreen(dealId: 7),
      container: containerFor(backend),
      device: _phone,
    );
    await tester.pumpAndSettle();
    final l = lookupL(const Locale('en'));

    await tester.ensureVisible(find.text(l.paymentContinueAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.paymentContinueAction));
    // The checking view animates, so settle by hand rather than letting
    // pumpAndSettle run the whole backup poll schedule out.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(opened, ['https://checkout.stripe.test/c/pay_1']);
    expect(find.text(l.payResultCheckingTitle), findsOneWidget);

    await tester.tap(find.text(l.payResultBackToPayment));
    await tester.pumpAndSettle();

    expect(find.text(l.paymentWaitingTitle), findsOneWidget);
    expect(find.text(l.paymentPayAnotherWay), findsOneWidget);
    expect(find.text(l.paymentProviderChargily), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'proof-required refusal replaces the chooser with help and the parcel action',
    (tester) async {
      final backend = _backend(deposit: true, state: 'ready')
        ..on(
          'POST',
          '/api/payments/orders/$_reference/checkout',
          const FakeResponse(409, {
            'code': 'order_not_collectable',
            'detail': 'This parcel needs proof before it can be paid.',
            'reason': 'proof_required',
          }),
        );
      final l = lookupL(const Locale('en'));
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final payLabel = l.paymentPayWith(
        Money.eurCents(4200).format(const Locale('en')),
        l.paymentProviderStripe,
      );
      expect(find.text(l.paymentChooseProvider), findsOneWidget);
      await tester.ensureVisible(find.text(payLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(payLabel));
      await tester.pumpAndSettle();

      expect(
        backend.to('POST', '/api/payments/orders/$_reference/checkout'),
        hasLength(1),
      );
      expect(find.text(l.paymentProofRequiredTitle), findsOneWidget);
      expect(find.text(l.paymentProofRequiredBody), findsOneWidget);
      expect(find.text(l.paymentSuccessViewRequestAction), findsOneWidget);
      expect(find.text(l.paymentChooseProvider), findsNothing);
      expect(find.text(payLabel), findsNothing);
      expect(find.text(l.guestPaymentTitle), findsNothing);
      // The order re-read after the refusal leaves the help in place.
      expect(
        backend.to('GET', '/api/payments/orders/$_reference').length,
        greaterThanOrEqualTo(2),
      );
      expect(find.text(l.paymentProofRequiredTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('other order_not_collectable refusals keep the normal chooser', (
    tester,
  ) async {
    final backend = _backend(deposit: true, state: 'ready')
      ..on(
        'POST',
        '/api/payments/orders/$_reference/checkout',
        const FakeResponse(409, {
          'code': 'order_not_collectable',
          'detail': 'This payment was closed.',
          'reason': 'closed',
        }),
      );
    final l = lookupL(const Locale('en'));
    await pumpApp(
      tester,
      const PostingPaymentScreen(requestId: 77),
      container: containerFor(backend),
      device: _phone,
    );
    await tester.pumpAndSettle();
    final payLabel = l.paymentPayWith(
      Money.eurCents(4200).format(const Locale('en')),
      l.paymentProviderStripe,
    );
    await tester.ensureVisible(find.text(payLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(payLabel));
    await tester.pumpAndSettle();

    expect(find.text(l.paymentOrderClosedTitle), findsOneWidget);
    expect(find.text(l.paymentProofRequiredTitle), findsNothing);
    expect(find.text(l.paymentChooseProvider), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'ar']) {
    for (final guest in [false, true]) {
      testWidgets('${guest ? 'guest' : 'owner'} held at 360 px in $language', (
        tester,
      ) async {
        final locale = Locale(language);
        final boundary = GlobalKey();
        final backend = _backend(deposit: false, state: 'under_review')
          ..on(
            'GET',
            '/pay/guest/fixture',
            const FakeResponse(200, {'checkout_state': 'in_progress'}),
          );
        await pumpApp(
          tester,
          RepaintBoundary(
            key: boundary,
            child: guest
                ? const GuestPayScreen(token: 'fixture')
                : const DealPaymentScreen(dealId: 7),
          ),
          container: containerFor(backend),
          device: _phone,
          locale: locale,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);
        final body = find.text(l.paymentUnderReviewBody);
        expect(body, findsOneWidget);
        expect(find.text(l.paymentCheckAgain), findsOneWidget);
        expect(find.text(l.paymentFailedBody), findsNothing);
        expect(
          Directionality.of(tester.element(body)),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(tester.takeException(), isNull);
        if (_capture) {
          await _screenshot(
            tester,
            boundary,
            '${guest ? 'guest' : 'owner'}-$language',
          );
        }
      });
    }
  }
}
