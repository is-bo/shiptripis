/// O2, the app half of N-07: a sender can approach the same traveler again
/// and again.
///
/// What these tests hold to: a row publishes what the sender already did with
/// this trip (a waiting offer, a received counter, a decline) and the client
/// renders it rather than guessing; an open negotiation is viewed where it
/// lives; after a decline the next offer is strictly higher, and the server's
/// own refusals land in the field that can fix them; the sender can raise a
/// waiting offer; and a traveler may close their trip to a parcel's offers in
/// the same decline.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/find_travelers.dart';
import 'package:shiptrip/domain/offer.dart';
import 'package:shiptrip/features/common/traveler_candidate_card.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/requests/discovery_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';
import 'package:shiptrip/l10n/app_localizations_en.dart';

import 'phase_j5_find_travelers_test.dart' as j5;
import 'support/discovery_harness.dart' show marker;
import 'support/fake_api.dart';
import 'support/harness.dart';

const _en = Locale('en');
const _requestId = 5;

// ---------------------------------------------------------------------------
// The Find Travelers row
// ---------------------------------------------------------------------------

Map<String, dynamic> _negotiation({
  required String state,
  int? matchId,
  int amount = 2500,
  bool canOfferAgain = false,
}) => {
  'match_id': matchId,
  'state': state,
  'amount_eur_cents': amount,
  'can_offer_again': canOfferAgain,
};

List<Map<String, dynamic>> _rowActions({
  bool propose = true,
  bool viewOffer = false,
  String? proposeReason,
}) => [
  {'code': 'view_journey', 'available': true},
  {'code': 'propose_offer', 'available': propose, 'reason': proposeReason},
  {
    'code': 'view_offer',
    'available': viewOffer,
    'reason': viewOffer ? null : 'no_offer',
  },
];

Map<String, dynamic> _page(Map<String, dynamic> row) => j5.pageFixture(
  candidates: [row],
  request: {
    'id': _requestId,
    'chosen_reward_eur_cents': 2500,
    'boost_eur_cents': 0,
    'total_offered_reward_eur_cents': 2500,
    'actual_weight_kg': 2.0,
    'chargeable_weight_kg': 2.0,
    'deadline_at': '2026-09-25T18:00:00Z',
  },
);

FakeBackend _discoveryBackend(Map<String, dynamic> row) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on(
    'GET',
    '/api/journeys/pricing-policy',
    const FakeResponse(200, {'enabled': false}),
  )
  ..on('GET', '/api/matches/find-travelers', FakeResponse(200, _page(row)));

Future<void> _pumpDiscovery(WidgetTester tester, FakeBackend backend) =>
    pumpApp(
      tester,
      const DiscoveryScreen(requestId: _requestId),
      container: containerFor(backend),
      routed: true,
      extraRoutes: [marker(Routes.negotiation, '/matches/:id')],
    );

Future<void> _openTripSheet(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.tap(find.text('Karim'));
  await tester.pumpAndSettle();
}

L _l(WidgetTester tester) => L.of(tester.element(find.byType(DiscoveryScreen)));

/// The declined row a re-offer starts from: €25.00 refused, one more try.
Map<String, dynamic> _declinedRow() => j5.candidateFixture(
  negotiation: _negotiation(state: 'declined', canOfferAgain: true),
  actions: _rowActions(propose: true),
);

Future<void> _openProposeSheet(WidgetTester tester, FakeBackend backend) async {
  await _pumpDiscovery(tester, backend);
  await _openTripSheet(tester);
  await tester.tap(find.text('Make an offer'));
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------
// The negotiation screen
// ---------------------------------------------------------------------------

const _me = 42;
const _other = 99;

Map<String, dynamic> _offer({
  int id = 5,
  required bool proposedBySender,
  required int proposerId,
  List<String> actions = const ['raise', 'withdraw'],
  int reward = 2500,
  String status = 'pending',
  Map<String, dynamic>? termsPricing,
}) => {
  'id': id,
  'match': 77,
  'parent_offer': null,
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
  'status': status,
  'note': '',
  'expires_at': null,
  'awaiting_party': proposedBySender ? 'traveler' : 'sender',
  'awaiting_user_id': proposedBySender ? _other : _me,
  'allowed_actions': actions,
  'terms_snapshot': termsPricing == null ? null : {'pricing': termsPricing},
};

Map<String, dynamic> _match(
  Map<String, dynamic> offer, {
  required bool senderIsMe,
  Map<String, dynamic>? parcel,
}) => {
  'id': 77,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'sender_id': senderIsMe ? _me : _other,
  'traveler_id': senderIsMe ? _other : _me,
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
    ...?parcel,
  },
};

FakeBackend _negotiationBackend(
  Map<String, dynamic> offer, {
  required bool senderIsMe,
  List<Map<String, dynamic>>? history,
  Map<String, dynamic>? parcel,
  FakeHandler? raise,
  FakeHandler? decline,
}) {
  final backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture(id: _me)))
    ..on(
      'GET',
      '/api/matches/77',
      FakeResponse(200, _match(offer, senderIsMe: senderIsMe, parcel: parcel)),
    )
    ..on('GET', '/api/matches/77/offers', FakeResponse(200, history ?? [offer]))
    // Everything else the shell or a refresh reads, calm and empty.
    ..fallback = (_) => const FakeResponse(200, <String, dynamic>{});
  if (raise != null) backend.handle('POST', '/api/offers/5/raise', raise);
  if (decline != null) {
    backend.handle('POST', '/api/offers/5/decline', decline);
  }
  return backend;
}

Future<void> _pumpNegotiation(WidgetTester tester, FakeBackend backend) async {
  await pumpApp(
    tester,
    const NegotiationScreen(matchId: 77),
    container: containerFor(backend),
    routed: true,
  );
  await tester.pumpAndSettle();
}

L _nl(WidgetTester tester) =>
    L.of(tester.element(find.byType(NegotiationScreen)));

String _amount(int cents) => Money.eurCents(cents).format(_en);

void main() {
  group('the row contract', () {
    test('each negotiation state is read as published', () {
      final sent = TravelerCandidate.fromJson(
        j5.candidateFixture(
          negotiation: _negotiation(
            state: 'offer_sent',
            matchId: 77,
            amount: 2500,
          ),
        ),
      ).negotiation!;
      expect(sent.state, NegotiationState.offerSent);
      expect(sent.matchId, 77);
      expect(sent.amount.minorUnits, 2500);
      expect(sent.canOfferAgain, isFalse);
      expect(sent.isOpen, isTrue);
      expect(sent.isClosed, isFalse);
      expect(sent.isReopenable, isFalse);

      final countered = TravelerCandidate.fromJson(
        j5.candidateFixture(
          negotiation: _negotiation(
            state: 'counter_received',
            matchId: 77,
            amount: 3000,
          ),
        ),
      ).negotiation!;
      expect(countered.state, NegotiationState.counterReceived);
      expect(countered.amount.minorUnits, 3000);
      expect(countered.isOpen, isTrue);

      final declined = TravelerCandidate.fromJson(
        j5.candidateFixture(
          negotiation: _negotiation(state: 'declined', canOfferAgain: true),
        ),
      ).negotiation!;
      expect(declined.state, NegotiationState.declined);
      expect(declined.matchId, isNull);
      expect(declined.amount.minorUnits, 2500);
      expect(declined.isReopenable, isTrue);
      expect(declined.isClosed, isFalse);

      final closed = TravelerCandidate.fromJson(
        j5.candidateFixture(negotiation: _negotiation(state: 'declined')),
      ).negotiation!;
      expect(closed.isClosed, isTrue);
      expect(closed.isReopenable, isFalse);
    });

    test('a row without the key has no negotiation', () {
      final json = j5.candidateFixture()..remove('negotiation');
      expect(TravelerCandidate.fromJson(json).negotiation, isNull);
    });

    test('view_offer is a known action and gates nothing by itself', () {
      final candidate = TravelerCandidate.fromJson(
        j5.candidateFixture(
          actions: _rowActions(propose: false, viewOffer: true),
        ),
      );
      expect(candidate.can(CandidateAction.viewOffer), isTrue);
      expect(candidate.can(CandidateAction.proposeOffer), isFalse);
    });
  });

  testWidgets('the card shows each negotiation label with its amount', (
    tester,
  ) async {
    final l = LEn();
    final cases = <(Map<String, dynamic>, String)>[
      (
        _negotiation(state: 'offer_sent', matchId: 77),
        l.findTravelersOfferSent(_amount(2500)),
      ),
      (
        _negotiation(state: 'counter_received', matchId: 77, amount: 3000),
        l.findTravelersCounterOffer(_amount(3000)),
      ),
      (
        _negotiation(state: 'declined', canOfferAgain: true),
        l.findTravelersDeclinedAmount(_amount(2500)),
      ),
      (_negotiation(state: 'declined'), l.offerStatusDeclined),
    ];

    for (final (negotiation, expected) in cases) {
      await pumpApp(
        tester,
        Scaffold(
          body: TravelerCandidateCard(
            candidate: TravelerCandidate.fromJson(
              j5.candidateFixture(negotiation: negotiation),
            ),
            onTap: null,
          ),
        ),
      );
      expect(find.text(expected), findsOneWidget, reason: expected);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    expect(l.offerStatusDeclined, 'Declined');
    expect(l.findTravelersOfferSent(_amount(2500)), 'Offer sent · €25.00');
    expect(
      l.findTravelersCounterOffer(_amount(3000)),
      'Counter-offer · €30.00',
    );
  });

  group('the trip sheet', () {
    testWidgets('a waiting offer says View offer and opens its match', (
      tester,
    ) async {
      final backend = _discoveryBackend(
        j5.candidateFixture(
          negotiation: _negotiation(state: 'offer_sent', matchId: 77),
          actions: _rowActions(
            propose: false,
            viewOffer: true,
            proposeReason: 'offer_pending',
          ),
        ),
      );
      await _pumpDiscovery(tester, backend);
      await _openTripSheet(tester);

      expect(find.text('View offer'), findsOneWidget);
      expect(find.text('Make an offer'), findsNothing);

      await tester.tap(find.text('View offer'));
      await tester.pumpAndSettle();
      expect(find.textContaining('at negotiation {id: 77}'), findsOneWidget);
    });

    testWidgets('a received counter says Answer counter-offer', (tester) async {
      final backend = _discoveryBackend(
        j5.candidateFixture(
          negotiation: _negotiation(
            state: 'counter_received',
            matchId: 77,
            amount: 3000,
          ),
          actions: _rowActions(
            propose: false,
            viewOffer: true,
            proposeReason: 'offer_pending',
          ),
        ),
      );
      await _pumpDiscovery(tester, backend);
      await _openTripSheet(tester);

      await tester.tap(find.text('Answer counter-offer'));
      await tester.pumpAndSettle();
      expect(find.textContaining('at negotiation {id: 77}'), findsOneWidget);
    });

    testWidgets('a closed decline says so and offers no button', (
      tester,
    ) async {
      final backend = _discoveryBackend(
        j5.candidateFixture(
          negotiation: _negotiation(state: 'declined'),
          actions: _rowActions(
            propose: false,
            proposeReason: 'traveler_declined',
          ),
        ),
      );
      await _pumpDiscovery(tester, backend);
      await _openTripSheet(tester);

      final l = _l(tester);
      expect(find.text(l.discoveryDeclinedChooseAnother), findsOneWidget);
      expect(find.text('Make an offer'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Make an offer'), findsNothing);
      // The generic "refresh and try again" would contradict the reason.
      expect(find.text(l.discoveryProposeBlocked), findsNothing);
    });

    testWidgets('a decline that allows more keeps Make an offer, with the '
        'amount to beat', (tester) async {
      final backend = _discoveryBackend(_declinedRow());
      await _pumpDiscovery(tester, backend);
      await _openTripSheet(tester);

      final l = _l(tester);
      expect(
        find.text(l.discoveryDeclinedCanOfferMore('Karim', _amount(2500))),
        findsOneWidget,
      );
      expect(find.text('Make an offer'), findsOneWidget);
    });
  });

  group('proposing again after a decline', () {
    testWidgets('the sheet opens empty when nothing beats the decline', (
      tester,
    ) async {
      final backend = _discoveryBackend(_declinedRow());
      await _openProposeSheet(tester, backend);

      final l = _l(tester);
      expect(find.text(l.offerMoreThan(_amount(2500))), findsOneWidget);
      // Nothing on the row beats €25.00, so there is no amount to prefill.
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        isEmpty,
      );
    });

    testWidgets('a listed price at or below the decline is not offered in '
        'one tap', (tester) async {
      final backend = _discoveryBackend(
        j5.candidateFixture(
          negotiation: _negotiation(state: 'declined', canOfferAgain: true),
          actions: _rowActions(propose: true),
          economics: {
            'currency': 'EUR',
            'minimum_reward_eur_cents': 2000,
            'listed': {
              'reward_eur_cents': 2400,
              'economics': {'currency': 'EUR'},
              'basis': 'traveler_minimum',
            },
          },
        ),
      );
      await _openProposeSheet(tester, backend);
      final l = _l(tester);

      expect(find.text(l.offerUseListed), findsNothing);
      expect(find.text(l.offerListedLabel), findsNothing);
      expect(find.text('Offer €24.00'), findsNothing);
      // The field takes over, empty: €24.00 does not beat the decline either.
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        isEmpty,
      );
    });

    testWidgets('the suggested amount is offered only above the decline', (
      tester,
    ) async {
      Future<void> openWithRecommended(int cents) async {
        final backend = _discoveryBackend(
          j5.candidateFixture(
            negotiation: _negotiation(state: 'declined', canOfferAgain: true),
            actions: _rowActions(propose: true),
            economics: {
              'currency': 'EUR',
              'minimum_reward_eur_cents': 2000,
              'recommended_reward_eur_cents': cents,
            },
          ),
        );
        await _openProposeSheet(tester, backend);
      }

      // The suggestion is at the declined amount: it cannot be sent.
      await openWithRecommended(2500);
      expect(find.text(_l(tester).offerUseRecommended), findsNothing);

      // Above it, the one-tap suggestion stays.
      await openWithRecommended(3000);
      expect(find.text(_l(tester).offerUseRecommended), findsOneWidget);
    });

    testWidgets('an amount above the decline opens in the field', (
      tester,
    ) async {
      final backend = _discoveryBackend(
        j5.candidateFixture(
          negotiation: _negotiation(state: 'declined', canOfferAgain: true),
          actions: _rowActions(propose: true),
          economics: {
            'currency': 'EUR',
            'minimum_reward_eur_cents': 2000,
            'listed': {
              'reward_eur_cents': 2700,
              'economics': {'currency': 'EUR'},
              'basis': 'traveler_minimum',
            },
          },
        ),
      );
      await _openProposeSheet(tester, backend);
      final l = _l(tester);

      // €27.00 beats the decline, so it can be sent in one tap...
      expect(find.text(l.offerSendListed('€27.00')), findsOneWidget);
      // ...and it is the amount the field opens with for a different one.
      await tester.tap(find.text(l.offerDifferentAmount));
      await tester.pumpAndSettle();
      expect(find.text('27.00'), findsOneWidget);
    });

    testWidgets('an amount at or below the decline is refused locally', (
      tester,
    ) async {
      final backend = _discoveryBackend(_declinedRow());
      await _openProposeSheet(tester, backend);

      await tester.enterText(find.byType(TextFormField), '25.00');
      await tester.pump();
      await tester.tap(find.text('Offer €25.00'));
      await tester.pumpAndSettle();

      expect(backend.to('POST', '/api/matches/propose'), isEmpty);
      expect(
        find.text(_l(tester).offerMoreThan(_amount(2500))),
        findsOneWidget,
      );
    });

    testWidgets('a higher amount is sent', (tester) async {
      final backend = _discoveryBackend(_declinedRow());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(201, {'id': 51, 'match': 19}),
      );
      await _openProposeSheet(tester, backend);

      await tester.enterText(find.byType(TextFormField), '27.00');
      await tester.pump();
      await tester.tap(find.text('Offer €27.00'));
      await tester.pumpAndSettle();

      expect(
        backend.lastTo('POST', '/api/matches/propose')!.body,
        containsPair('traveler_reward_eur_cents', 2700),
      );
      expect(find.textContaining('at negotiation {id: 19}'), findsOneWidget);
    });

    testWidgets('a server offer_not_higher comes back into the field', (
      tester,
    ) async {
      final backend = _discoveryBackend(_declinedRow());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(409, {
          'code': 'offer_not_higher',
          'detail': 'Raise the amount.',
          'previous_reward_eur_cents': 2600,
        }),
      );
      await _openProposeSheet(tester, backend);

      await tester.enterText(find.byType(TextFormField), '27.00');
      await tester.pump();
      await tester.tap(find.text('Offer €27.00'));
      await tester.pumpAndSettle();

      expect(
        find.text(_l(tester).offerMoreThan(_amount(2600))),
        findsOneWidget,
      );
      expect(find.text('27.00'), findsOneWidget);
    });

    testWidgets('an offer already waiting opens it, without the sent '
        'snackbar', (tester) async {
      final backend = _discoveryBackend(_declinedRow());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(409, {
          'code': 'offer_already_pending',
          'detail': 'An offer is waiting.',
          'match_id': 77,
        }),
      );
      await _openProposeSheet(tester, backend);
      // Read the copy before the marker route puts the list offstage.
      final l = _l(tester);

      await tester.enterText(find.byType(TextFormField), '27.00');
      await tester.pump();
      await tester.tap(find.text('Offer €27.00'));
      await tester.pumpAndSettle();

      expect(find.textContaining('at negotiation {id: 77}'), findsOneWidget);
      expect(find.text(l.discoveryOfferAlreadyPending), findsOneWidget);
      expect(find.text(l.discoveryProposalSent), findsNothing);
    });

    testWidgets('a traveler who closed their trip says so and refreshes', (
      tester,
    ) async {
      final backend = _discoveryBackend(_declinedRow());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(409, {
          'code': 'traveler_declined',
          'detail': 'No more offers.',
        }),
      );
      await _openProposeSheet(tester, backend);

      await tester.enterText(find.byType(TextFormField), '27.00');
      await tester.pump();
      await tester.tap(find.text('Offer €27.00'));
      await tester.pumpAndSettle();

      expect(find.text(_l(tester).discoveryTravelerDeclined), findsOneWidget);
      expect(backend.to('GET', '/api/matches/find-travelers').length, 2);
    });
  });

  group('raising a waiting offer', () {
    testWidgets('the sheet opens empty, names the waiting offer, and a higher '
        'amount is sent', (tester) async {
      Map<String, dynamic>? sentBody;
      final backend = _negotiationBackend(
        _offer(proposedBySender: true, proposerId: _me),
        senderIsMe: true,
        raise: (request) {
          sentBody = request.body;
          return FakeResponse(
            201,
            _offer(
              id: 6,
              proposedBySender: true,
              proposerId: _me,
              reward: 3000,
            ),
          );
        },
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      expect(find.widgetWithText(AppButton, l.offerRaise), findsOneWidget);

      await tester.tap(find.widgetWithText(AppButton, l.offerRaise));
      await tester.pumpAndSettle();

      expect(find.text(l.offerRaiseTitle), findsOneWidget);
      expect(find.text(l.offerRaiseExplainer(_amount(2500))), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        isEmpty,
      );

      // Not above the waiting offer: refused here, nothing sent.
      await tester.enterText(find.byType(TextFormField), '25.00');
      await tester.tap(find.widgetWithText(AppButton, l.offerSendHigher));
      await tester.pumpAndSettle();
      expect(backend.to('POST', '/api/offers/5/raise'), isEmpty);
      expect(find.text(l.offerMoreThan(_amount(2500))), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '30.00');
      await tester.tap(find.widgetWithText(AppButton, l.offerSendHigher));
      await tester.pumpAndSettle();

      expect(sentBody, {'traveler_reward_eur_cents': 3000});
      expect(find.text(l.offerRaiseTitle), findsNothing);
    });

    testWidgets('a server offer_not_higher stays in the field', (tester) async {
      final backend = _negotiationBackend(
        _offer(proposedBySender: true, proposerId: _me),
        senderIsMe: true,
        raise: (_) => const FakeResponse(409, {
          'code': 'offer_not_higher',
          'detail': 'Raise the amount.',
          'previous_reward_eur_cents': 2600,
        }),
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      await tester.tap(find.widgetWithText(AppButton, l.offerRaise));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '27.00');
      await tester.tap(find.widgetWithText(AppButton, l.offerSendHigher));
      await tester.pumpAndSettle();

      expect(find.text(l.offerMoreThan(_amount(2600))), findsOneWidget);
      expect(find.text(l.offerRaiseTitle), findsOneWidget);
    });

    testWidgets('a superseded offer reads Raised in the history', (
      tester,
    ) async {
      final current = _offer(
        id: 6,
        proposedBySender: true,
        proposerId: _me,
        reward: 3000,
      );
      final old = _offer(
        id: 5,
        proposedBySender: true,
        proposerId: _me,
        reward: 2500,
        status: 'superseded',
        actions: const [],
      );
      final backend = _negotiationBackend(
        current,
        senderIsMe: true,
        history: [current, old],
      );
      await _pumpNegotiation(tester, backend);

      expect(find.text(_nl(tester).offerStatusSuperseded), findsOneWidget);
      expect(_nl(tester).offerStatusSuperseded, 'Raised');
    });
  });

  group('declining', () {
    testWidgets('a traveler may close the trip to this parcel, and it is '
        'sent', (tester) async {
      var declined = false;
      final backend = _negotiationBackend(
        _offer(
          proposedBySender: true,
          proposerId: _other,
          actions: const ['accept', 'counter', 'decline'],
        ),
        senderIsMe: false,
        decline: (_) {
          declined = true;
          return FakeResponse(
            200,
            _offer(
              proposedBySender: true,
              proposerId: _other,
              status: 'declined',
              actions: const [],
            ),
          );
        },
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      await tester.tap(find.text(l.offerDecline));
      await tester.pumpAndSettle();
      expect(find.text(l.offerNoMoreOffers), findsOneWidget);

      await tester.tap(find.text(l.offerNoMoreOffers));
      await tester.pump();
      await tester.tap(find.text(l.offerDecline).last);
      await tester.pumpAndSettle();

      expect(declined, isTrue);
      expect(backend.lastTo('POST', '/api/offers/5/decline')!.body, {
        'no_more_offers': true,
      });
    });

    testWidgets('leaving it unticked sends no such choice', (tester) async {
      final backend = _negotiationBackend(
        _offer(
          proposedBySender: true,
          proposerId: _other,
          actions: const ['accept', 'counter', 'decline'],
        ),
        senderIsMe: false,
        decline: (_) => FakeResponse(
          200,
          _offer(
            proposedBySender: true,
            proposerId: _other,
            status: 'declined',
            actions: const [],
          ),
        ),
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      await tester.tap(find.text(l.offerDecline));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.offerDecline).last);
      await tester.pumpAndSettle();

      expect(backend.lastTo('POST', '/api/offers/5/decline')!.body, isEmpty);
    });

    testWidgets('a sender declining a counter sees no checkbox', (
      tester,
    ) async {
      final backend = _negotiationBackend(
        _offer(
          proposedBySender: false,
          proposerId: _other,
          actions: const ['accept', 'counter', 'decline'],
        ),
        senderIsMe: true,
        decline: (_) => FakeResponse(
          200,
          _offer(
            proposedBySender: false,
            proposerId: _other,
            status: 'declined',
            actions: const [],
          ),
        ),
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      await tester.tap(find.text(l.offerDecline));
      await tester.pumpAndSettle();
      expect(find.text(l.offerNoMoreOffers), findsNothing);

      await tester.tap(find.text(l.offerDecline).last);
      await tester.pumpAndSettle();
      expect(backend.lastTo('POST', '/api/offers/5/decline')!.body, isEmpty);
    });
  });

  group('the parcel summary above the offers', () {
    test('MatchParcel reads what is inside, its size, fragility and note', () {
      final match = Match.fromJson(
        _match(
          _offer(proposedBySender: true, proposerId: _other),
          senderIsMe: true,
          parcel: {
            'category': 'electronics',
            'title': 'A camera',
            'fragile': true,
            'handling_notes': 'Keep it upright',
            'length_cm': '40.0',
            'width_cm': '30.0',
            'height_cm': '25.0',
          },
        ),
      );

      final parcel = match.parcel!;
      expect(parcel.title, 'A camera');
      expect(parcel.fragile, isTrue);
      expect(parcel.handlingNotes, 'Keep it upright');
      expect(parcel.lengthCm, 40);
      expect(parcel.widthCm, 30);
      expect(parcel.heightCm, 25);
    });

    testWidgets('the header shows the title, weight-and-size line, fragile '
        'pill and note', (tester) async {
      final backend = _negotiationBackend(
        _offer(proposedBySender: true, proposerId: _other),
        senderIsMe: true,
        parcel: {
          'category': 'electronics',
          'title': 'A camera',
          'fragile': true,
          'handling_notes': 'Keep it upright',
          'length_cm': '40.0',
          'width_cm': '30.0',
          'height_cm': '25.0',
        },
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      expect(find.text('A camera'), findsOneWidget);
      expect(find.text('2.50 kg · 40 × 30 × 25 cm'), findsOneWidget);
      expect(find.text(l.requestFragile), findsOneWidget);
      expect(find.text(l.requestNoteLabel), findsOneWidget);
      expect(find.text('Keep it upright'), findsOneWidget);
      expect(find.text(l.sizePricingWhy), findsNothing);
    });

    testWidgets('a size-priced offer says why the price counts that weight', (
      tester,
    ) async {
      final backend = _negotiationBackend(
        _offer(
          proposedBySender: true,
          proposerId: _other,
          termsPricing: const {
            'currency': 'EUR',
            'actual_weight_kg': '2.00',
            'volumetric_weight_kg': '5.000',
            'chargeable_weight_kg': '5.000',
          },
        ),
        senderIsMe: true,
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      expect(find.text(l.sizePricingCountsAs('5 kg', '2 kg')), findsOneWidget);
      expect(find.text(l.sizePricingWhy), findsOneWidget);
    });

    testWidgets('a weight-priced offer shows no size note', (tester) async {
      final backend = _negotiationBackend(
        _offer(
          proposedBySender: true,
          proposerId: _other,
          termsPricing: const {
            'currency': 'EUR',
            'actual_weight_kg': '2.00',
            'volumetric_weight_kg': '0.000',
            'chargeable_weight_kg': '2.000',
          },
        ),
        senderIsMe: true,
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      expect(find.text(l.sizePricingWhy), findsNothing);
    });
  });
}
