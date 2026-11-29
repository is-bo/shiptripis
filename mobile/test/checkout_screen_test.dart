import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/guest/guest_pay_screen.dart';
import 'package:shiptrip/features/requests/deposit_screen.dart';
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
  ],
};

FakeBackend _backend({required bool deposit, required String state}) {
  final order = _order(deposit: deposit, state: state);
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/deals/7', FakeResponse(200, dealFixture(id: 7)))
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
            : 'awaiting_deposit',
        'order': order,
      }),
    )
    ..on('GET', '/api/payments/orders/$_reference', FakeResponse(200, order));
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
              ? const DepositScreen(requestId: 77)
              : const DealPaymentScreen(dealId: 7),
          container: containerFor(_backend(deposit: deposit, state: state)),
          device: _phone,
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));
        final title = switch (state) {
          'ready' => l.paymentChooseProvider,
          'resumable' => l.paymentContinueTitle,
          'guest_paying' => l.guestPayingNowTitle,
          'settling' => l.payResultStillCheckingTitle,
          'in_progress' => l.paymentInProgressTitle,
          'under_review' => l.paymentUnderReviewTitle,
          'paid' => l.payResultAlreadyCompleteTitle,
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
