import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/boost.dart';
import 'package:shiptrip/features/requests/boost_screen.dart';
import 'package:shiptrip/features/requests/checkout_section.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _boost = '/api/parcels/42/boost';
const _order = '/api/payments/orders/boost-ref';
const _phone = DeviceProfile(name: '360 px', size: Size(360, 800));
const _en = Locale('en');
final _l = lookupL(_en);

/// A paid €5.01 Boost with a €1.26 fee. Raising it to €10 costs
/// €4.99 plus €1.24, not a new €10 and not a fresh commission of €1.25.
class _Server {
  _Server({this.pending = true, this.dinars = false});
  bool pending;
  final bool dinars;
  bool paid = false;
  bool canEdit = true;
  String? orderStatus;
  List<Map<String, dynamic>>? refunds;
  List<Map<String, dynamic>>? history;
  String? attempt;
  String purpose = 'boost';
  String? editRefusal;
  Map<String, dynamic>? badQuote;

  Map<String, dynamic> pendingPayment({int target = 1000}) => {
    'public_reference': 'boost-ref',
    'payment_currency': dinars ? 'DZD' : 'EUR',
    'boost_eur_cents': target,
    'increase_eur_cents': 499,
    'platform_fee_eur_cents': 124,
    'amount_eur_cents': 623,
    'traveler_total_eur_cents': 4000,
  };

  Map<String, dynamic> state() => {
    'delivery_request_id': 42,
    'request_status': canEdit ? 'open' : 'matched',
    'is_owner': true,
    'can_edit': canEdit,
    'ranking_boost_active': true,
    'boost_eur_cents': paid ? 1000 : 501,
    'economics': {
      'boost_traveler_bonus_eur_cents': paid ? 1000 : 501,
      'boost_platform_fee_eur_cents': paid ? 250 : 126,
      'boost_sender_cost_eur_cents': paid ? 1250 : 627,
    },
    'policy': {
      'enabled': true,
      'minimum_boost_eur_cents': 100,
      'maximum_boost_eur_cents': 10000,
    },
    if (pending && !paid && canEdit) 'pending_payment': pendingPayment(),
    if (history != null) 'history': history,
  };

  late final api = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle('GET', _boost, (_) => FakeResponse(200, state()))
    ..handle('PUT', _boost, (request) {
      if (editRefusal != null) {
        return FakeResponse(409, {'code': editRefusal, 'detail': 'busy'});
      }
      if (badQuote != null) {
        return FakeResponse(200, {...state(), ...badQuote!});
      }
      expect(request.body, {'boost_eur_cents': 1000});
      pending = true;
      return FakeResponse(200, state());
    })
    ..handle(
      'GET',
      _order,
      (_) => FakeResponse(200, {
        'public_reference': 'boost-ref',
        'purpose': purpose,
        'delivery_request_id': 42,
        'amount_eur_cents': 623,
        'status': orderStatus ?? (paid ? 'paid' : 'pending'),
        'outstanding_eur_cents': (paid || orderStatus != null) ? 0 : 623,
        'paid_eur_cents': paid ? 623 : 0,
        if (refunds != null) 'refunds': refunds,
        'providers': [
          {
            'provider': dinars ? 'chargily' : 'stripe',
            'payment_currency': dinars ? 'DZD' : 'EUR',
            'available': true,
            'settlement_amount_minor': dinars ? 935 : 623,
            'settlement_amount_exponent': dinars ? 0 : 2,
            'canonical_amount_eur_cents': 623,
            if (dinars) 'eur_dzd_rate': '150.000000',
          },
        ],
        if (attempt != null)
          'attempts': [
            {'status': attempt, 'provider': 'stripe'},
          ],
      }),
    )
    ..on(
      'POST',
      '$_order/checkout',
      const FakeResponse(201, {
        'status': 'checkout_pending',
        'provider': 'stripe',
        'checkout_url': 'https://checkout.stripe.test/boost',
      }),
    );
}

Future<void> _open(
  WidgetTester tester,
  _Server server, {
  Locale locale = _en,
  Brightness brightness = Brightness.light,
}) async {
  await pumpApp(
    tester,
    const BoostScreen(requestId: 42),
    container: containerFor(server.api),
    device: _phone,
    locale: locale,
    brightness: brightness,
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  test('a pending order is private to the sender', () {
    final json = _Server().state()..['is_owner'] = false;
    expect(BoostState.fromJson(json).pendingPayment, isNull);
  });

  for (final language in ['en', 'fr', 'ar']) {
    for (final brightness in Brightness.values) {
      testWidgets('review an increase in $language, ${brightness.name}', (
        tester,
      ) async {
        final locale = Locale(language);
        final l = lookupL(locale);
        final server = _Server(pending: false);
        await _open(tester, server, locale: locale, brightness: brightness);
        expect(find.text(l.boostPreset5), findsNothing);
        expect(
          find.text(l.boostCurrentActive(Money.eurCents(501).format(locale))),
          findsOneWidget,
        );
        await _tap(tester, l.boostPreset10);
        await tester.pumpAndSettle();
        await _tap(tester, l.boostReview);
        await tester.pumpAndSettle();
        expect(server.api.to('PUT', _boost), hasLength(1));
        expect(server.api.to('POST', '$_order/checkout'), isEmpty);
        String eur(int cents) => Money.eurCents(cents).format(locale);
        expect(find.text(eur(623)), findsOneWidget);
        expect(find.text(l.boostSplit(eur(499), eur(124))), findsOneWidget);
        expect(find.text(l.boostGoesUp(eur(501), eur(1000))), findsOneWidget);
        expect(find.text(eur(4000)), findsOneWidget);
        expect(
          find.text(l.boostCurrentActive(Money.eurCents(1000).format(locale))),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'zero, lower, same, above the maximum and excess precision cannot create an order',
    (tester) async {
      final server = _Server(pending: false);
      await _open(tester, server);
      final field = find.byType(AppAmountField);
      expect(field, findsNothing);
      await _tap(tester, _l.boostPresetCustom);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        field,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(field);
      for (final input in ['0', '5', '5.01', '100.01', '6.001']) {
        await tester.enterText(find.byType(EditableText), input);
        await tester.pumpAndSettle();
        final button = tester.widget<AppButton>(
          find.widgetWithText(AppButton, _l.boostReview),
        );
        expect(button.onPressed, isNull);
        expect(tester.widget<AppAmountField>(field).errorText, isNotEmpty);
      }
      expect(server.api.to('PUT', _boost), isEmpty);
    },
  );

  testWidgets(
    'resumes an existing order in dinars and shows its server quote',
    (tester) async {
      final server = _Server(dinars: true);
      await _open(tester, server);
      final charge = Money.minor(935, 'DZD', 0).format(_en);
      expect(find.text(_l.paymentPayAction(charge)), findsOneWidget);
      expect(find.text(_l.paymentProviderStripe), findsNothing);
      expect(server.api.to('PUT', _boost), isEmpty);
      await _tap(tester, _l.boostChangeQuote);
      await tester.pumpAndSettle();
      // The bonus being changed is the one already chosen.
      await tester.ensureVisible(find.text(_l.boostPreset10));
      expect(
        tester.getSemantics(find.text(_l.boostPreset10)),
        isSemantics(isSelected: true, isButton: true),
      );
      expect(server.api.to('PUT', _boost), isEmpty);
    },
  );

  testWidgets('a mismatched payment never opens checkout', (tester) async {
    final server = _Server()..purpose = 'deal_balance';
    await _open(tester, server);
    expect(find.text(_l.boostRefresh), findsOneWidget);
    expect(find.byType(CheckoutSection), findsNothing);
  });

  testWidgets('mismatch refresh reloads order and Boost once without looping', (
    tester,
  ) async {
    final server = _Server()..purpose = 'deal_balance';
    await _open(tester, server);
    expect(find.text(_l.boostRefresh), findsOneWidget);
    final boostGets = server.api.to('GET', _boost).length;
    final orderGets = server.api.to('GET', _order).length;
    await _tap(tester, _l.actionRefresh);
    await tester.pumpAndSettle();
    expect(server.api.to('GET', _boost), hasLength(boostGets + 1));
    expect(server.api.to('GET', _order), hasLength(orderGets + 1));
    expect(find.text(_l.boostRefresh), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(server.api.to('GET', _boost), hasLength(boostGets + 1));
    expect(server.api.to('GET', _order), hasLength(orderGets + 1));
    server.purpose = 'boost';
    await _tap(tester, _l.actionRefresh);
    await tester.pumpAndSettle();
    expect(find.text(_l.paymentPayAction('€6.23')), findsOneWidget);
    expect(find.text(_l.boostRefresh), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final code in ['checkout_in_progress', 'payment_under_review']) {
    testWidgets(
      'a blocked edit at $code returns to the server pending checkout',
      (tester) async {
        final server = _Server()..editRefusal = code;
        await _open(tester, server);
        final pay = _l.paymentPayAction('€6.23');
        expect(find.text(pay), findsOneWidget);
        await _tap(tester, _l.boostChangeQuote);
        await tester.pumpAndSettle();
        await _tap(tester, _l.boostPresetCustom);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byType(AppAmountField),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byType(AppAmountField));
        await tester.enterText(find.byType(EditableText), '12.00');
        await tester.pumpAndSettle();
        final boostGets = server.api.to('GET', _boost).length;
        await _tap(tester, _l.boostReview);
        await tester.pumpAndSettle();
        expect(server.api.to('PUT', _boost).single.body, {
          'boost_eur_cents': 1200,
        });
        expect(server.api.to('GET', _boost), hasLength(boostGets + 1));
        expect(find.text(pay), findsOneWidget);
        expect(find.byType(AppAmountField), findsNothing);
        expect(find.text(_l.boostRefresh), findsNothing);
        expect(server.api.to('POST', '$_order/checkout'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a malformed quote is refused and the screen reloads', (
    tester,
  ) async {
    final server = _Server(pending: false);
    await _open(tester, server);
    await _tap(tester, _l.boostPreset10);
    await tester.pumpAndSettle();
    final badQuotes = <Map<String, dynamic>>[
      {'delivery_request_id': 43},
      {'is_owner': false},
      {'can_edit': false},
      {'pending_payment': server.pendingPayment(target: 1200)},
    ];
    final boostGets = server.api.to('GET', _boost).length;
    for (final (index, bad) in badQuotes.indexed) {
      server.badQuote = bad;
      await _tap(tester, _l.boostReview);
      await tester.pumpAndSettle();
      expect(server.api.to('PUT', _boost), hasLength(index + 1));
      expect(server.api.to('PUT', _boost).last.body, {'boost_eur_cents': 1000});
      expect(server.api.to('GET', _boost), hasLength(boostGets + index + 1));
      expect(find.text(_l.boostRefresh), findsOneWidget);
      expect(find.byType(CheckoutSection), findsNothing);
    }
    expect(server.api.to('POST', '$_order/checkout'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final outcome in ['failed', 'cancelled', 'paid']) {
    testWidgets('server confirms $outcome after a hosted payment', (
      tester,
    ) async {
      final server = _Server();
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => true,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await _open(tester, server);
      final pay = _l.paymentPayAction('€6.23');
      await _tap(tester, pay);
      await tester.tap(find.text(pay), warnIfMissed: false);
      await _settle(tester);
      expect(server.api.to('POST', '$_order/checkout').single.body, {
        'provider': 'stripe',
        'time_zone': 'Europe/Paris',
        'pay_in_euros': true,
      });
      expect(find.text(_l.payResultCheckingTitle), findsOneWidget);
      expect(find.text(_l.boostCurrentActive('€10')), findsNothing);
      final before = server.api.to('GET', _boost).length;
      server.paid = outcome == 'paid';
      server.attempt = server.paid ? 'succeeded' : outcome;
      await tester.pump(const Duration(seconds: 3));
      await _settle(tester);
      if (server.paid) {
        expect(server.api.to('GET', _boost), hasLength(before + 1));
        expect(find.text(_l.boostPaidTitle), findsOneWidget);
        expect(find.text('€6.23'), findsOneWidget);
        expect(find.text(_l.protectionTitle), findsNothing);
        expect(find.text(_l.payResultDealNext), findsNothing);
        expect(find.byType(CheckoutSection), findsNothing);
      } else {
        expect(
          find.text(
            outcome == 'failed'
                ? _l.paymentFailedTitle
                : _l.payResultCancelledTitle,
          ),
          findsOneWidget,
        );
        await _tap(tester, _l.actionRetry);
        await tester.pumpAndSettle();
        expect(find.text(pay), findsOneWidget);
        expect(find.text(_l.boostGoesUp('€5.01', '€10')), findsOneWidget);
        expect(server.api.to('POST', '$_order/checkout'), hasLength(1));
      }
      expect(server.api.to('PUT', _boost), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (refundStatus, expectPending, expectRefunded) in [
    ('pending', true, false),
    ('processing', true, false),
    ('succeeded', false, true),
    ('failed', false, false),
    (null, false, false),
  ]) {
    testWidgets(
      'a late cancelled Boost with refund=$refundStatus tells the truth',
      (tester) async {
        final server = _Server()
          ..orderStatus = 'cancelled'
          ..refunds = refundStatus == null
              ? const []
              : [
                  {
                    'id': 1,
                    'reason': 'unapplied_payment',
                    'status': refundStatus,
                    'amount_eur_cents': 623,
                  },
                ];
        await _open(tester, server);
        expect(
          find.text(_l.boostLateRefundPending),
          expectPending ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(_l.boostLateRefunded),
          expectRefunded ? findsOneWidget : findsNothing,
        );
        if (!expectPending && !expectRefunded) {
          expect(find.text(_l.boostRefresh), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a late Boost refund stays visible after Boost state refreshes', (
    tester,
  ) async {
    final server = _Server();
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => true,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await _open(tester, server);
    final pay = _l.paymentPayAction('€6.23');
    await _tap(tester, pay);
    await tester.tap(find.text(pay), warnIfMissed: false);
    await _settle(tester);

    server
      ..canEdit = false
      ..orderStatus = 'cancelled'
      ..refunds = const [
        {
          'id': 1,
          'reason': 'unapplied_payment',
          'status': 'pending',
          'amount_eur_cents': 623,
        },
      ];
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);

    expect(find.text(_l.paymentStatusRefundPending), findsOneWidget);
    expect(find.text(_l.boostLateRefundPending), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('removed Boost history reasons fall back to generic label', (
    tester,
  ) async {
    final server = _Server(pending: false)
      ..history = const [
        {
          'reason': 'sender_decreased',
          'previous_eur_cents': 1000,
          'amount_eur_cents': 500,
          'created_at': '2026-12-01T10:00:00Z',
        },
        {
          'reason': 'sender_removed',
          'previous_eur_cents': 500,
          'amount_eur_cents': 0,
          'created_at': '2026-12-02T10:00:00Z',
        },
      ];
    await _open(tester, server);
    await tester.scrollUntilVisible(
      find.text(_l.boostHistoryTitle),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tap(tester, _l.boostHistoryTitle);
    await tester.pumpAndSettle();
    expect(find.text(_l.boostHistoryReasonOther), findsNWidgets(2));
    expect(find.textContaining('sender_'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
