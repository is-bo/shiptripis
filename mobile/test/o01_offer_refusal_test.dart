/// O-01: payment and fit refusals on the negotiation screen say why, and stay
/// on it.
///
/// The bug this holds shut: Accept answered a 409 with the bare word "Refresh"
/// in a snackbar that had gone before the user read it, while the offer ran
/// out. Every refusal now names itself on the screen and, where the user can
/// fix it, links to the fix. A counter too low for the server's floor comes
/// back into the sheet's own field instead of closing it.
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

/// A pending offer between [_me] and [_other]. The viewer is always the one
/// who must answer it.
Map<String, dynamic> _offer({
  int id = 5,
  required bool proposedBySender,
  required int proposerId,
  List<String> actions = const ['accept', 'counter', 'decline'],
  int reward = 2500,
  int? parent,
}) => {
  'id': id,
  'match': 77,
  'parent_offer': parent,
  'proposed_by': proposedBySender ? 'sender' : 'traveler',
  'proposer_id': proposerId,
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
  'awaiting_party': proposedBySender ? 'traveler' : 'sender',
  'awaiting_user_id': _me,
  'allowed_actions': actions,
};

Map<String, dynamic> _match(
  Map<String, dynamic> offer, {
  required bool meIsSender,
}) => {
  'id': 77,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'sender_id': meIsSender ? _me : _other,
  'traveler_id': meIsSender ? _other : _me,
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
  marker(Routes.dealPayment, '/deals/:id/payment'),
  marker(Routes.profilePayoutMethods, '/profile/payout-methods'),
];

FakeBackend _backend({
  required bool meIsSender,
  FakeHandler? accept,
  FakeHandler? counter,
}) {
  final offer = _offer(
    proposedBySender: !meIsSender,
    proposerId: _other,
    parent: meIsSender ? 4 : null,
  );
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle(
      'GET',
      '/api/matches/77',
      (_) => FakeResponse(200, _match(offer, meIsSender: meIsSender)),
    )
    ..handle('GET', '/api/matches/77/offers', (_) => FakeResponse(200, [offer]))
    ..handle(
      'POST',
      '/api/offers/5/accept',
      accept ??
          (_) => FakeResponse(201, dealFixture(status: 'payment_required')),
    )
    ..handle(
      'POST',
      '/api/offers/5/counter',
      counter ?? (_) => FakeResponse(201, offer),
    )
    ..on('POST', '/api/offers/5/decline', FakeResponse(200, offer))
    // Anything the shell reads that these tests do not care about.
    ..fallback = (_) => const FakeResponse(200, <String, dynamic>{});
}

Future<FakeBackend> _pump(
  WidgetTester tester, {
  required bool meIsSender,
  FakeHandler? accept,
  FakeHandler? counter,
  Locale locale = const Locale('en'),
}) async {
  final backend = _backend(
    meIsSender: meIsSender,
    accept: accept,
    counter: counter,
  );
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

/// Taps Accept on the action bar, then confirms it in the dialog.
Future<void> _tapAccept(WidgetTester tester, L l) async {
  await tester.tap(find.text(l.offerAccept));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l.offerAccept).last);
  await tester.pumpAndSettle();
}

Future<void> _openCounter(WidgetTester tester, L l) async {
  await tester.tap(find.widgetWithText(AppButton, l.offerProposeAnotherPrice));
  await tester.pumpAndSettle();
}

FakeResponse _refused(String code, [Map<String, dynamic> extra = const {}]) =>
    FakeResponse(409, {'code': code, 'detail': 'Refused.', ...extra});

void main() {
  group('a refusal that stays on the screen', () {
    testWidgets('the traveler is sent to choose a payout currency', (
      tester,
    ) async {
      await _pump(
        tester,
        meIsSender: false,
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

    testWidgets('the sender is told the traveler has no payout choice', (
      tester,
    ) async {
      await _pump(
        tester,
        meIsSender: true,
        accept: (_) => _refused('payout_preference_required'),
      );
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.offerCannotAcceptTitle), findsOneWidget);
      expect(find.text(l.offerPayoutCurrencySender), findsOneWidget);
      expect(find.text(l.offerChoosePayoutCurrency), findsNothing);
    });

    testWidgets(
      'the sender is told payment is not possible for this traveler',
      (tester) async {
        await _pump(
          tester,
          meIsSender: true,
          accept: (_) => _refused('funding_route_unavailable'),
        );
        final l = _l(tester);
        await _tapAccept(tester, l);

        expect(find.text(l.offerFundingUnavailableSenderTitle), findsOneWidget);
        expect(find.text(l.offerFundingUnavailableSender), findsOneWidget);
        expect(find.text(l.offerDepositRouteTraveler), findsNothing);
      },
    );

    testWidgets('the traveler is sent to set up their euro payout account', (
      tester,
    ) async {
      await _pump(
        tester,
        meIsSender: false,
        accept: (_) => _refused('payout_account_required'),
      );
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.offerPayoutAccountTitle), findsOneWidget);
      expect(find.text(l.offerPayoutAccountTraveler), findsOneWidget);
      expect(find.text(l.payoutActionSetupEur), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(find.text(l.payoutActionSetupEur));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('at ${Routes.profilePayoutMethods}'),
        findsOneWidget,
      );
    });

    testWidgets('the sender is told the traveler has no euro payout account', (
      tester,
    ) async {
      await _pump(
        tester,
        meIsSender: true,
        accept: (_) => _refused('payout_account_required'),
      );
      final l = _l(tester);
      await _tapAccept(tester, l);

      expect(find.text(l.offerPayoutAccountSenderTitle), findsOneWidget);
      expect(find.text(l.offerPayoutAccountSender), findsOneWidget);
      expect(find.text(l.offerChoosePayoutCurrency), findsNothing);
    });

    testWidgets('the traveler is told their payout choice cannot receive it', (
      tester,
    ) async {
      await _pump(
        tester,
        meIsSender: false,
        accept: (_) => _refused('funding_route_unavailable'),
      );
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
      await _pump(
        tester,
        meIsSender: false,
        accept: (_) => _refused('payout_profiles_disabled'),
      );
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
        meIsSender: false,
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
      await _pump(
        tester,
        meIsSender: false,
        accept: (_) => _refused('something_new'),
      );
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
        meIsSender: false,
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

  group('proposing another price', () {
    testWidgets('a payout refusal closes the sheet and shows the notice', (
      tester,
    ) async {
      await _pump(
        tester,
        meIsSender: false,
        counter: (_) => _refused('payout_preference_required'),
      );
      final l = _l(tester);
      await _openCounter(tester, l);
      await tester.enterText(find.byType(TextFormField), '30.00');
      await tester.tap(find.widgetWithText(AppButton, l.offerSendCounter));
      await tester.pumpAndSettle();

      expect(find.text(l.offerSendCounter), findsNothing);
      expect(find.text(l.offerPayoutCurrencyTraveler), findsOneWidget);
    });

    testWidgets('a too-low price is corrected in the sheet, not thrown away', (
      tester,
    ) async {
      var sends = 0;
      await _pump(
        tester,
        meIsSender: false,
        counter: (request) {
          expect(request.body, {
            'traveler_reward_eur_cents': 1000,
            'shown_traveler_total_minor': 2500,
          });
          sends++;
          return sends == 1
              ? _refused('reward_below_minimum', {
                  'minimum_reward_eur_cents': 1800,
                })
              : FakeResponse(
                  201,
                  _offer(
                    id: 6,
                    proposedBySender: false,
                    proposerId: _me,
                    actions: const ['withdraw'],
                    reward: 3000,
                    parent: 5,
                  ),
                );
        },
      );
      final l = _l(tester);
      await _openCounter(tester, l);
      await tester.enterText(find.byType(TextFormField), '10.00');
      await tester.tap(find.widgetWithText(AppButton, l.offerSendCounter));
      await tester.pumpAndSettle();

      final locale = Localizations.localeOf(
        tester.element(find.byType(NegotiationScreen)),
      );
      final minimum = l.offerBelowMinimum(Money.eurCents(1800).format(locale));
      expect(find.text(minimum), findsOneWidget);
      expect(find.text(l.offerSendCounter), findsOneWidget);

      await tester.tap(find.widgetWithText(AppButton, l.offerSendCounter));
      await tester.pumpAndSettle();

      expect(find.text(l.offerSendCounter), findsNothing);
      expect(find.text(minimum), findsNothing);
    });
  });

  group('Arabic', () {
    testWidgets('the new labels and the notice render RTL at 360 px', (
      tester,
    ) async {
      await _pump(
        tester,
        meIsSender: false,
        locale: const Locale('ar'),
        accept: (_) => _refused('payout_preference_required'),
      );
      final l = _l(tester);

      expect(find.text(l.offerProposeAnotherPrice), findsOneWidget);

      await _tapAccept(tester, l);
      final body = find.text(l.offerPayoutCurrencyTraveler);
      expect(body, findsOneWidget);
      expect(Directionality.of(tester.element(body)), TextDirection.rtl);
      expect(tester.takeException(), isNull);
    });
  });
}
