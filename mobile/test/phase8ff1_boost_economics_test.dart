/// J3: Additive boost economics, server-authoritative gating, and preset chips.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/requests/boost_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

FakeBackend j3BoostBackend({
  bool canEdit = true,
  int currentBoostCents = 500,
  int? expectedPutCents,
}) {
  final backend = FakeBackend()
    ..on(
      'GET',
      '/api/boosts/policy',
      const FakeResponse(200, {
        'currency': 'EUR',
        'enabled': true,
        'minimum_sender_cost_eur_cents': 500,
        'maximum_sender_cost_eur_cents': 10000,
      }),
    )
    ..on(
      'GET',
      '/api/parcels/42/boost',
      FakeResponse(200, {
        'delivery_request_id': 42,
        'request_status': 'open',
        'is_owner': true,
        'ranking_boost_active': currentBoostCents > 0,
        'boost_sender_cost_eur_cents': currentBoostCents,
        'policy': {
          'currency': 'EUR',
          'enabled': true,
          'minimum_sender_cost_eur_cents': 500,
          'maximum_sender_cost_eur_cents': 10000,
          'settings_version': 'v1',
          'affects_compatibility': false,
          'has_expiry': false,
        },
        'can_edit': canEdit,
        'history': <Object>[],
      }),
    );

  if (expectedPutCents != null) {
    backend.handle('PUT', '/api/parcels/42/boost', (request) {
      expect(request.body, {'boost_sender_cost_eur_cents': expectedPutCents});
      return FakeResponse(200, {
        'delivery_request_id': 42,
        'request_status': 'open',
        'is_owner': true,
        'ranking_boost_active': false,
        'boost_sender_cost_eur_cents': currentBoostCents,
        'policy': {
          'currency': 'EUR',
          'enabled': true,
          'minimum_sender_cost_eur_cents': 500,
          'maximum_sender_cost_eur_cents': 10000,
          'settings_version': 'v1',
          'affects_compatibility': false,
          'has_expiry': false,
        },
        'pending_payment': {
          'public_reference': 'quote',
          'boost_sender_cost_eur_cents': expectedPutCents,
          'amount_eur_cents': expectedPutCents - currentBoostCents,
          'payment_currency': 'EUR',
        },
        'can_edit': canEdit,
        'history': <Object>[],
      });
    });
  }

  backend.on(
    'GET',
    '/api/payments/orders/quote',
    const FakeResponse(200, {
      'public_reference': 'quote',
      'amount_eur_cents': 1000,
      'purpose': 'boost',
      'delivery_request_id': 42,
      'outstanding_eur_cents': 1000,
      'status': 'pending',
    }),
  );
  return backend;
}

Future<L> pumpBoost(
  WidgetTester tester,
  Locale locale, {
  FakeBackend? backend,
  DeviceProfile device = DeviceProfile.android,
}) async {
  await pumpApp(
    tester,
    const BoostScreen(requestId: 42),
    container: containerFor(backend ?? j3BoostBackend()),
    locale: locale,
    device: device,
  );
  await tester.pumpAndSettle();
  return L.of(tester.element(find.byType(BoostScreen)));
}

void main() {
  for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
    testWidgets(
      'renders additive boost explainer and presets in ${locale.languageCode}',
      (tester) async {
        final l = await pumpBoost(tester, locale);
        expect(find.text(l.boostRaiseTitle), findsOneWidget);
        expect(find.text(l.boostExplainer), findsOneWidget);
        expect(find.text(l.boostReview), findsOneWidget);
        final action = find.ancestor(
          of: find.text(l.boostReview),
          matching: find.byType(AppButton),
        );
        expect(
          tester.getSize(action.first).height,
          greaterThanOrEqualTo(AppSpace.minTapTarget),
        );
      },
    );
  }

  testWidgets('Arabic boost screen keeps the whole screen RTL', (tester) async {
    await pumpBoost(tester, const Locale('ar'));
    expect(
      Directionality.of(tester.element(find.byType(BoostScreen))),
      TextDirection.rtl,
    );
  });

  testWidgets('sender can select a preset chip to request a Boost quote', (
    tester,
  ) async {
    final backend = j3BoostBackend(
      currentBoostCents: 0,
      expectedPutCents: 1000,
    );
    final container = containerFor(backend);
    await launchPumped(tester, container);
    await pumpApp(
      tester,
      const BoostScreen(requestId: 42),
      container: container,
    );
    await tester.pumpAndSettle();
    final l = lookupL(const Locale('en'));

    await tester.tap(find.text(l.boostPreset10));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l.boostReview));
    await tester.pumpAndSettle();
    expect(backend.to('PUT', '/api/parcels/42/boost'), hasLength(1));
    expect(find.text(l.moneyYouPay), findsOneWidget);
    expect(find.text('€10'), findsOneWidget);
    expect(find.text(l.boostAsSoonAsYouPay), findsOneWidget);
    // No fee or traveler bonus shown to the sender.
    expect(find.textContaining('Wassla fee'), findsNothing);
    expect(find.textContaining('Boost fee'), findsNothing);
    expect(find.textContaining('Traveler receives'), findsNothing);
    expect(find.text(l.boostCurrentActive('€10')), findsNothing);
  });

  testWidgets('disables editing when can_edit is false from server', (
    tester,
  ) async {
    final backend = j3BoostBackend(canEdit: false);
    final l = await pumpBoost(tester, const Locale('en'), backend: backend);

    expect(find.text(l.boostNotEditable), findsWidgets);
    expect(find.byType(AppButton), findsNothing);
  });

  testWidgets('boost screen remains scrollable with large accessible text', (
    tester,
  ) async {
    await pumpBoost(
      tester,
      const Locale('en'),
      device: DeviceProfile.largeText,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollable), findsWidgets);
  });
}
