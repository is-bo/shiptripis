/// O-01: payment and fit refusals on the request screen say why, and stay on
/// it.
///
/// The bug this holds shut: Accept answered a 409 with the bare word "Refresh"
/// in a snackbar that had gone before the user read it, while the request ran
/// out. Every refusal now names itself on the screen and, where the user can
/// fix it, links to the fix.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _me = 42;
const _other = 99;

const _phone = DeviceProfile(
  name: 'phone (360x800)',
  size: Size(360, 800),
  viewPadding: EdgeInsets.only(top: 24, bottom: 24),
);

/// A pending request between [_other] and [_me], waiting for the traveler.
Map<String, dynamic> _offer({
  int id = 5,
  List<String> actions = const ['accept', 'decline'],
  int reward = 2500,
}) => {
  'id': id,
  'match': 77,
  'proposed_by': 'sender',
  'proposer_id': _other,
  'economics_version': 'v1_eur',
  'currency': 'EUR',
  'traveler_reward_minor': reward,
  'commission_rate_bps': 2500,
  'platform_fee_minor': reward ~/ 4,
  'sender_total_minor': reward + reward ~/ 4,
  'boost_terms_status': 'provisional',
  'boost_amount_minor': 0,
  'boost_traveler_bonus_minor': 0,
  'boost_platform_fee_minor': 0,
  'traveler_total_minor': reward,
  'sender_total_with_boost_minor': reward + reward ~/ 4,
  'status': 'pending',
  'note': '',
  'expires_at': DateTime.now()
      .add(const Duration(hours: 5))
      .toUtc()
      .toIso8601String(),
  'awaiting_party': 'traveler',
  'awaiting_user_id': _me,
  'allowed_actions': actions,
};

Map<String, dynamic> _match(Map<String, dynamic> offer) => {
  'id': 77,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'sender_id': _other,
  'traveler_id': _me,
  'sender_name': 'Amina',
  'traveler_name': 'Karim',
  'status': 'pending',
  'latest_offer': offer,
  'parcel': {
    'id': 12,
    'kind': 'delivery',
    'actual_weight_kg': '2.50',
    'origin': {'id': 1, 'name': 'Paris', 'country_code': 'FR'},
    'destination': {'id': 2, 'name': 'Alger', 'country_code': 'DZ'},
  },
};

/// The destinations this screen navigates to by name.
final _routes = <RouteBase>[
  marker(Routes.deal, '/deals/:id'),
  marker(Routes.profilePayoutMethods, '/profile/payout-methods'),
];

FakeBackend _backend({FakeHandler? accept}) {
  final offer = _offer();
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle('GET', '/api/matches/77', (_) => FakeResponse(200, _match(offer)))
    ..handle(
      'POST',
      '/api/offers/5/accept',
      accept ??
          (_) => FakeResponse(201, dealFixture(status: 'payment_required')),
    )
    ..on('POST', '/api/offers/5/decline', FakeResponse(200, offer))
    // Anything the shell reads that these tests do not care about.
    ..fallback = (_) => const FakeResponse(200, <String, dynamic>{});
}

Future<FakeBackend> _pump(
  WidgetTester tester, {
  FakeHandler? accept,
  Locale locale = const Locale('en'),
}) async {
  final backend = _backend(accept: accept);
  await pumpApp(
    tester,
    const NegotiationScreen(matchId: 77),
    container: containerFor(backend),
    locale: locale,
    device: _phone,
    routed: true,
    extraRoutes: _routes,
  );
  await tester.pumpAndSettle();
  return backend;
}

L _l(WidgetTester tester) =>
    L.of(tester.element(find.byType(NegotiationScreen)));

String _acceptLabel(WidgetTester tester, L l) {
  final locale = Localizations.localeOf(
    tester.element(find.byType(NegotiationScreen)),
  );
  return l.offerAcceptEarn(Money.eurCents(2500).format(locale));
}

/// Taps Accept on the action bar, then confirms it in the dialog.
Future<void> _tapAccept(WidgetTester tester, L l) async {
  await tester.tap(find.widgetWithText(AppButton, _acceptLabel(tester, l)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l.offerAccept).last);
  await tester.pumpAndSettle();
}

FakeResponse _refused(String code, [Map<String, dynamic> extra = const {}]) =>
    FakeResponse(409, {'code': code, 'detail': 'Refused.', ...extra});

void main() {
  testWidgets('the screen names the fixed-price request and its two actions', (
    tester,
  ) async {
    await _pump(tester);
    final l = _l(tester);

    expect(find.text(l.offerProposeTitle), findsOneWidget);
    expect(find.text(l.offerTravelerHeading('Amina')), findsOneWidget);
    expect(
      find.widgetWithText(AppButton, _acceptLabel(tester, l)),
      findsOneWidget,
    );
    expect(find.widgetWithText(AppButton, l.offerDecline), findsOneWidget);
    expect(find.widgetWithText(AppButton, l.offerWithdraw), findsNothing);
  });

  group('a refusal that stays on the screen', () {
    testWidgets('the traveler is sent to choose a payout currency', (
      tester,
    ) async {
      await _pump(
        tester,
        accept: (_) => _refused('payout_preference_required'),
      );
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.offerPayoutCurrencyTitle), findsOneWidget);
      expect(find.text(l.offerPayoutCurrencyTraveler), findsOneWidget);
      expect(find.text(l.offerChoosePayoutCurrency), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(l.staleTryAgain), findsNothing);

      await tester.tap(find.text(l.offerChoosePayoutCurrency));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('at ${Routes.profilePayoutMethods}'),
        findsOneWidget,
      );
    });

    testWidgets('the traveler is sent to add the parcel currency', (
      tester,
    ) async {
      await _pump(
        tester,
        accept: (_) => _refused('payment_currency_not_accepted'),
      );
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.offerPaymentCurrencyTitle), findsOneWidget);
      expect(find.text(l.offerPaymentCurrencyTraveler), findsOneWidget);
      expect(find.text(l.offerChoosePayoutCurrency), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(l.staleTryAgain), findsNothing);

      await tester.tap(find.text(l.offerChoosePayoutCurrency));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('at ${Routes.profilePayoutMethods}'),
        findsOneWidget,
      );
    });

    testWidgets('the traveler can accept a euro offer before account setup', (
      tester,
    ) async {
      final backend = await _pump(tester);
      final l = _l(tester);
      await _tapAccept(tester, l);
      expect(backend.to('POST', '/api/offers/5/accept'), hasLength(1));
      expect(find.textContaining('at ${Routes.deal}'), findsOneWidget);
      expect(find.text(l.payoutActionSetupEur), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('the traveler is told their payout choice cannot receive it', (
      tester,
    ) async {
      await _pump(tester, accept: (_) => _refused('funding_route_unavailable'));
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.offerDepositRouteTraveler), findsOneWidget);
      await tester.tap(find.text(l.payoutMethodsTitle));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('at ${Routes.profilePayoutMethods}'),
        findsOneWidget,
      );
    });

    testWidgets('acceptance paused says payments are being set up', (
      tester,
    ) async {
      await _pump(tester, accept: (_) => _refused('payout_profiles_disabled'));
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.offerCannotAcceptTitle), findsOneWidget);
      expect(find.text(l.offerPaymentsPaused), findsOneWidget);
    });

    testWidgets('a pair that no longer fits lists the server reasons', (
      tester,
    ) async {
      var withReasons = true;
      await _pump(
        tester,
        accept: (_) => _refused('incompatible_candidate', {
          'rejection_codes': withReasons
              ? ['capacity_available_on_every_leg']
              : <String>[],
        }),
      );
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.staleTitle), findsOneWidget);
      expect(
        find.text('${l.carryIncompatible}\n• ${l.rejectCapacity}'),
        findsOneWidget,
      );

      withReasons = false;
      await _tapAccept(tester, l);
      expect(find.text(l.offerNoLongerFits), findsOneWidget);
      expect(find.textContaining(l.carryIncompatible), findsNothing);
    });

    testWidgets('an unknown refusal names the generic recovery', (
      tester,
    ) async {
      await _pump(tester, accept: (_) => _refused('something_new'));
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.staleTryAgain), findsOneWidget);
      expect(find.text('Refresh'), findsNothing);
    });

    testWidgets('the notice clears when the next action starts', (
      tester,
    ) async {
      var accepts = 0;
      await _pump(
        tester,
        accept: (_) {
          accepts++;
          return accepts == 1
              ? _refused('payout_preference_required')
              : FakeResponse(201, dealFixture(status: 'payment_required'));
        },
      );
      final l = _l(tester);
      await _tapAccept(tester, l);
      expect(find.text(l.offerPayoutCurrencyTraveler), findsOneWidget);

      await _tapAccept(tester, l);
      expect(find.text(l.offerPayoutCurrencyTraveler), findsNothing);
      expect(find.textContaining('at ${Routes.deal}'), findsOneWidget);
    });
  });

  group('Arabic', () {
    testWidgets('the screen and the currency notice render RTL at 360 px', (
      tester,
    ) async {
      await _pump(
        tester,
        locale: const Locale('ar'),
        accept: (_) => _refused('payment_currency_not_accepted'),
      );
      final l = _l(tester);

      expect(find.text(l.offerProposeTitle), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, _acceptLabel(tester, l)),
        findsOneWidget,
      );

      await _tapAccept(tester, l);
      final body = find.text(l.offerPaymentCurrencyTraveler);
      expect(body, findsOneWidget);
      expect(Directionality.of(tester.element(body)), TextDirection.rtl);
      expect(tester.takeException(), isNull);
    });
  });
}
