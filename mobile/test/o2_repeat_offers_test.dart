/// O2, the app half of N-07 under the fixed price: one request at a time per
/// traveler, and a decline closes the pair.
///
/// What these tests hold to: a row publishes what the sender already did with
/// this trip (a waiting request, or a decline) and the client renders it
/// rather than guessing; an open request is viewed where it lives; a decline
/// closes the parcel and trip with no "no more offers" choice; the propose
/// confirmation shows the fixed server amounts and sends no reward.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/forms.dart';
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
import 'support/fp_screenshots.dart';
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
}) => {'match_id': matchId, 'state': state, 'amount_eur_cents': amount};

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

Future<void> _openProposeSheet(WidgetTester tester, FakeBackend backend) async {
  await _pumpDiscovery(tester, backend);
  await _openTripSheet(tester);
  await tester.tap(find.text('Request to carry'));
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------
// The request screen
// ---------------------------------------------------------------------------

const _me = 42;
const _other = 99;

Map<String, dynamic> _offer({
  int id = 5,
  List<String> actions = const ['accept', 'decline'],
  int reward = 2500,
  String status = 'pending',
  Map<String, dynamic>? termsPricing,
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
  'boost_terms_status': status == 'pending' ? 'provisional' : 'unavailable',
  'boost_amount_minor': status == 'pending' ? 0 : null,
  'boost_traveler_bonus_minor': status == 'pending' ? 0 : null,
  'boost_platform_fee_minor': status == 'pending' ? 0 : null,
  'traveler_total_minor': status == 'pending' ? reward : null,
  'sender_total_with_boost_minor': status == 'pending'
      ? reward + reward ~/ 4
      : null,
  'status': status,
  'note': '',
  'expires_at': null,
  'awaiting_party': status == 'pending' ? 'traveler' : null,
  'awaiting_user_id': status == 'pending' ? _me : null,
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
  Map<String, dynamic> Function() offer, {
  required bool senderIsMe,
  Map<String, dynamic>? parcel,
  FakeHandler? decline,
}) {
  final backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture(id: _me)))
    ..handle(
      'GET',
      '/api/matches/77',
      (_) => FakeResponse(
        200,
        _match(offer(), senderIsMe: senderIsMe, parcel: parcel),
      ),
    )
    // Everything else the shell or a refresh reads, calm and empty.
    ..fallback = (_) => const FakeResponse(200, <String, dynamic>{});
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
  loadFpScreenshotFonts();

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
      expect(sent.amount!.minorUnits, 2500);
      expect(sent.isOpen, isTrue);
      expect(sent.isClosed, isFalse);

      // A declined row closes with no propose action; the amount may be
      // absent and the row still reads.
      final declined = TravelerCandidate.fromJson(
        j5.candidateFixture(
          negotiation: {'match_id': null, 'state': 'declined'},
        ),
      ).negotiation!;
      expect(declined.state, NegotiationState.declined);
      expect(declined.matchId, isNull);
      expect(declined.amount, isNull);
      expect(declined.isOpen, isFalse);
      expect(declined.isClosed, isTrue);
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

  testWidgets('the card shows the waiting request, the decline and what the '
      'traveler receives', (tester) async {
    final l = LEn();
    final cases = <(Map<String, dynamic>, String)>[
      (
        _negotiation(state: 'offer_sent', matchId: 77),
        l.findTravelersOfferSent(_amount(2500)),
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
            travelerReceives: Money.eurCents(2500),
            onTap: null,
          ),
        ),
      );
      expect(find.text(expected), findsOneWidget, reason: expected);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    await pumpApp(
      tester,
      Scaffold(
        body: TravelerCandidateCard(
          candidate: TravelerCandidate.fromJson(
            j5.candidateFixture(negotiation: _negotiation(state: 'declined')),
          ),
          travelerReceives: Money.eurCents(2500),
          onTap: null,
        ),
      ),
    );
    expect(find.text(l.discoveryTheyReceive('€25')), findsOneWidget);
    expect(l.offerStatusDeclined, 'Declined');
    expect(l.findTravelersOfferSent(_amount(2500)), 'Offer sent · €25');
  });

  group('the trip sheet', () {
    testWidgets('a waiting request says View offer and opens its match', (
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
      expect(find.text('Request to carry'), findsNothing);

      await tester.tap(find.text('View offer'));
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
      expect(find.text('Request to carry'), findsNothing);
      // The generic "refresh and try again" would contradict the reason.
      expect(find.text(l.discoveryProposeBlocked), findsNothing);
    });
  });

  group('the propose confirmation', () {
    testWidgets('shows the fixed amounts and sends no reward', (tester) async {
      final backend = _discoveryBackend(j5.candidateFixture());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(201, {'id': 51, 'match': 19}),
      );
      await _openProposeSheet(tester, backend);
      final l = _l(tester);

      expect(find.text(l.discoveryAskToCarry('Karim')), findsOneWidget);
      expect(find.text(l.discoveryTheyReceive('€25')), findsWidgets);
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.text(l.discoveryAskToCarry('Karim')));
      await tester.pumpAndSettle();

      final sent = backend.lastTo('POST', '/api/matches/propose')!;
      expect(sent.body, {
        'parcel_id': _requestId,
        'journey_id': 101,
        'start_leg_id': 1,
        'end_leg_id': 1,
        'note': '',
      });
      expect(
        find.text(l.findTravelersAskSentNoDeadline('Karim')),
        findsOneWidget,
      );
      expect(find.textContaining('at negotiation {id: 19}'), findsNothing);
    });

    testWidgets('a currency refusal keeps the sheet open with the sender '
        'copy', (tester) async {
      final backend = _discoveryBackend(j5.candidateFixture());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(409, {
          'code': 'payment_currency_not_accepted',
          'detail': 'Refused.',
        }),
      );
      await _openProposeSheet(tester, backend);
      final l = _l(tester);

      await tester.tap(find.text(l.discoveryAskToCarry('Karim')));
      await tester.pumpAndSettle();

      expect(find.text(l.offerPaymentCurrencySender), findsOneWidget);
      expect(find.text(l.discoveryAskToCarry('Karim')), findsOneWidget);
    });

    testWidgets('a request already waiting opens it, without the sent '
        'snackbar', (tester) async {
      final backend = _discoveryBackend(j5.candidateFixture());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(409, {
          'code': 'offer_already_pending',
          'detail': 'A request is waiting.',
          'match_id': 77,
        }),
      );
      await _openProposeSheet(tester, backend);
      // Read the copy before the marker route puts the list offstage.
      final l = _l(tester);

      await tester.tap(find.text(l.discoveryAskToCarry('Karim')));
      await tester.pumpAndSettle();

      expect(find.textContaining('at negotiation {id: 77}'), findsOneWidget);
      expect(find.text(l.discoveryOfferAlreadyPending), findsOneWidget);
      expect(
        find.text(l.findTravelersAskSentNoDeadline('Karim')),
        findsNothing,
      );
    });

    testWidgets('a traveler who declined says so and refreshes', (
      tester,
    ) async {
      final backend = _discoveryBackend(j5.candidateFixture());
      backend.handle(
        'POST',
        '/api/matches/propose',
        (_) => const FakeResponse(409, {
          'code': 'traveler_declined',
          'detail': 'Declined.',
        }),
      );
      await _openProposeSheet(tester, backend);
      final l = _l(tester);

      await tester.tap(find.text(l.discoveryAskToCarry('Karim')));
      await tester.pumpAndSettle();

      expect(find.text(l.discoveryDeclinedChooseAnother), findsOneWidget);
      expect(backend.to('GET', '/api/matches/find-travelers').length, 2);
    });
  });

  group('declining', () {
    testWidgets('a traveler decline closes the pair with no checkbox and no '
        'extra body', (tester) async {
      var current = _offer(actions: const ['accept', 'decline']);
      final backend = _negotiationBackend(
        () => current,
        senderIsMe: false,
        decline: (_) {
          current = _offer(status: 'declined', actions: const []);
          return FakeResponse(200, current);
        },
      );
      await _pumpNegotiation(tester, backend);
      final l = _nl(tester);

      await tester.tap(find.widgetWithText(AppButton, l.offerNo));
      await tester.pumpAndSettle();
      expect(find.text(l.offerDeclineConfirmTitle), findsOneWidget);
      expect(find.text(l.offerDeclineConfirmBody), findsOneWidget);
      expect(find.byType(AppCheckTile), findsNothing);

      await tester.tap(find.text(l.offerDecline).last);
      await tester.pumpAndSettle();

      expect(backend.lastTo('POST', '/api/offers/5/decline')!.body, isEmpty);
      expect(find.text(l.offerStatusDeclined), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.offerAccept), findsNothing);
      expect(find.widgetWithText(AppButton, l.offerNo), findsNothing);
    });
  });

  group('the parcel summary above the offers', () {
    test('MatchParcel reads what is inside, its size, fragility and note', () {
      final match = Match.fromJson(
        _match(
          _offer(),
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
        () => _offer(),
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
      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text('2.5 kg · 40 × 30 × 25 cm'), findsOneWidget);
      expect(find.text(l.requestFragile), findsOneWidget);
      expect(find.text(l.requestNoteLabel), findsOneWidget);
      expect(find.text('Keep it upright'), findsOneWidget);
      expect(find.text(l.sizePricingWhy), findsNothing);
    });

    testWidgets('a size-priced offer says why the price counts that weight', (
      tester,
    ) async {
      final backend = _negotiationBackend(
        () => _offer(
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

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text(l.sizePricingCountsAs('5 kg', '2 kg')), findsOneWidget);
      expect(find.text(l.sizePricingWhy), findsOneWidget);
    });

    testWidgets('a weight-priced offer shows no size note', (tester) async {
      final backend = _negotiationBackend(
        () => _offer(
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

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text(l.moneyBreakdownTitle), findsOneWidget);
      expect(find.text(l.sizePricingWhy), findsNothing);
    });
  });
  group('360 px, English and Arabic', () {
    const phone = DeviceProfile(name: '360x740', size: Size(360, 740));
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);

      testWidgets('the traveler accepts or declines in $language', (
        tester,
      ) async {
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          const NegotiationScreen(matchId: 77),
          container: containerFor(
            _negotiationBackend(_offer, senderIsMe: false),
          ),
          routed: true,
          locale: locale,
          device: phone,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        final l = _nl(tester);
        expect(find.widgetWithText(AppButton, l.offerYes), findsOneWidget);
        expect(find.widgetWithText(AppButton, l.offerNo), findsOneWidget);
        expect(tester.takeException(), isNull);
        await saveFpScreenshot(tester, boundary, 'offer-traveler-$language');
      });

      testWidgets('the propose confirmation in $language', (tester) async {
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          const DiscoveryScreen(requestId: _requestId),
          container: containerFor(_discoveryBackend(j5.candidateFixture())),
          routed: true,
          extraRoutes: [marker(Routes.negotiation, '/matches/:id')],
          locale: locale,
          device: phone,
          captureBoundary: boundary,
        );
        await _openTripSheet(tester);
        final l = _l(tester);
        await tester.tap(find.text(l.offerProposeTitle));
        await tester.pumpAndSettle();
        expect(find.text(l.discoveryAskToCarry('Karim')), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(tester.takeException(), isNull);
        await saveFpScreenshot(tester, boundary, 'propose-$language');
      });
    }
  });
}
