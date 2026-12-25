/// Phase J6.1: an offer's money includes the Boost, and the server says so.
///
/// Before J6.1 an Offer carried the base reward and nothing else, so a
/// Traveler with a €30 base and a €5 Boost read "You receive €30" at
/// the moment they decided whether to accept €35. The server now publishes
/// the Boost and the totals that include it, under the names a Deal's terms
/// already use. These tests hold the client to rendering those — never adding
/// them up — and to sending back what it showed when accepting.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/find_travelers.dart';
import 'package:shiptrip/domain/money_perspective.dart';
import 'package:shiptrip/domain/offer.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/requests/discovery_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'phase_j5_find_travelers_test.dart' as j5;
import 'support/fake_api.dart';
import 'support/harness.dart';

const _viewerId = 42;
const _otherPartyId = 99;
const _en = Locale('en');

String _eur(int cents) => Money.eurCents(cents).format(_en);

/// An offer as the server publishes it to one party: each side receives only
/// its own money fields and never Wassla's fee or the other side's amounts.
Map<String, dynamic> _offer({
  int id = 1,
  int boost = 500,
  String status = 'pending',
  String boostTermsStatus = 'provisional',
  bool viewerProposed = false,
  bool viewerIsSender = false,
  List<String> allowedActions = const ['accept', 'decline'],
  int? travelerTotal,
  int? senderTotal,
}) {
  final available = boostTermsStatus != 'unavailable';
  final proposerIsSender = viewerProposed == viewerIsSender;
  return {
    'id': id,
    'match': 77,
    'parent_offer': null,
    'proposed_by': proposerIsSender ? 'sender' : 'traveler',
    'proposer_id': viewerProposed ? _viewerId : _otherPartyId,
    'economics_version': 'v1_eur',
    'currency': 'EUR',
    'boost_terms_status': boostTermsStatus,
    if (viewerIsSender) ...{
      'sender_total_minor': 3750,
      'sender_total_with_boost_minor': available
          ? (senderTotal ?? 3750 + boost)
          : null,
    } else ...{
      'traveler_reward_minor': 3000,
      'boost_amount_minor': available ? boost : null,
      'boost_traveler_bonus_minor': available ? boost : null,
      'traveler_total_minor': available
          ? (travelerTotal ?? 3000 + boost)
          : null,
    },
    'status': status,
    'note': '',
    'awaiting_party': status == 'pending'
        ? (proposerIsSender ? 'traveler' : 'sender')
        : null,
    'awaiting_user_id': status == 'pending'
        ? (viewerProposed ? _otherPartyId : _viewerId)
        : null,
    'allowed_actions': allowedActions,
  };
}

Map<String, dynamic> _match({
  required bool viewerIsSender,
  required Map<String, dynamic> latestOffer,
}) => {
  'id': 77,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'sender_id': viewerIsSender ? _viewerId : _otherPartyId,
  'traveler_id': viewerIsSender ? _otherPartyId : _viewerId,
  'sender_name': viewerIsSender ? 'Amina' : 'Karim',
  'traveler_name': viewerIsSender ? 'Karim' : 'Amina',
  'status': 'pending',
  'latest_offer': latestOffer,
  'parcel': {
    'id': 12,
    'kind': 'delivery',
    'actual_weight_kg': '2.50',
    'origin': {'id': 1, 'name': 'Paris', 'country_code': 'FR'},
    'destination': {'id': 2, 'name': 'Alger', 'country_code': 'DZ'},
  },
};

FakeBackend _backend({
  required bool viewerIsSender,
  required Map<String, dynamic> Function() latest,
  List<Map<String, dynamic>> Function()? history,
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..handle(
    'GET',
    '/api/matches/77',
    (_) => FakeResponse(
      200,
      _match(viewerIsSender: viewerIsSender, latestOffer: latest()),
    ),
  )
  ..handle(
    'GET',
    '/api/matches/77/offers',
    (_) => FakeResponse(200, history?.call() ?? [latest()]),
  );

Future<L> _pump(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = _en,
  DeviceProfile device = DeviceProfile.android,
}) async {
  await pumpApp(
    tester,
    const NegotiationScreen(matchId: 77),
    container: containerFor(backend),
    locale: locale,
    device: device,
  );
  await tester.pumpAndSettle();
  return L.of(tester.element(find.byType(NegotiationScreen)));
}

void main() {
  testWidgets('rapid Accept taps open one dialog and send one mutation', (
    tester,
  ) async {
    final release = Completer<void>();
    final backend = _backend(viewerIsSender: false, latest: _offer)
      ..handle('POST', '/api/offers/1/accept', (_) async {
        await release.future;
        return const FakeResponse(409, {'code': 'offer_economics_changed'});
      });
    final l = await _pump(tester, backend);
    final accept = find.widgetWithText(AppButton, l.offerYes);

    final action = tester
        .widget<FilledButton>(
          find.descendant(of: accept, matching: find.byType(FilledButton)),
        )
        .onPressed!;
    action();
    action();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
    for (
      var i = 0;
      i < 20 && backend.to('POST', '/api/offers/1/accept').isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(backend.to('POST', '/api/offers/1/accept'), hasLength(1));
    release.complete();
    await tester.pumpAndSettle();
  });

  group('the offer contract', () {
    test('reads each side’s own total and omits the other side and fees', () {
      final forTraveler = Offer.fromJson(_offer(viewerIsSender: false));
      expect(forTraveler.travelerReward, Money.eurCents(3000));
      expect(forTraveler.boostTermsStatus, BoostTermsStatus.provisional);
      expect(forTraveler.boostAmount, Money.eurCents(500));
      expect(forTraveler.boostTravelerBonus, Money.eurCents(500));
      expect(forTraveler.travelerTotal, Money.eurCents(3500));
      expect(forTraveler.senderTotal, isNull);
      expect(forTraveler.senderTotalWithBoost, isNull);
      expect(forTraveler.hasBoost, isTrue);
      expect(
        forTraveler.amountFor(MoneyPerspective.traveler),
        Money.eurCents(3500),
      );
      expect(forTraveler.amountFor(MoneyPerspective.sender), isNull);

      final forSender = Offer.fromJson(_offer(viewerIsSender: true));
      expect(forSender.senderTotal, Money.eurCents(3750));
      expect(forSender.senderTotalWithBoost, Money.eurCents(4250));
      expect(forSender.travelerReward, isNull);
      expect(forSender.travelerTotal, isNull);
      expect(forSender.hasBoost, isTrue);
      expect(
        forSender.amountFor(MoneyPerspective.sender),
        Money.eurCents(4250),
      );
      expect(forSender.amountFor(MoneyPerspective.traveler), isNull);
    });

    test('a closed offer has no total and never falls back to the base', () {
      final offer = Offer.fromJson(
        _offer(status: 'declined', boostTermsStatus: 'unavailable'),
      );

      expect(offer.boostTermsStatus, BoostTermsStatus.unavailable);
      expect(offer.travelerReward, Money.eurCents(3000));
      expect(offer.hasTotals, isFalse);
      expect(offer.hasBoost, isFalse);
      // A fallback to the base reward here is the exact understatement J6.1
      // removed, so there is none.
      expect(offer.amountFor(MoneyPerspective.traveler), isNull);
      expect(offer.amountFor(MoneyPerspective.sender), isNull);
    });

    test('an accepted offer states the same totals as the Deal it became', () {
      final travelerOffer = Offer.fromJson(
        _offer(
          viewerIsSender: false,
          status: 'accepted',
          boostTermsStatus: 'frozen',
        ),
      );
      final travelerTerms = DealTerms.maybe({
        'currency': 'EUR',
        'traveler_reward_minor': 3000,
        'boost_amount_minor': 500,
        'boost_traveler_bonus_minor': 500,
        'traveler_total_minor': 3500,
        'is_legacy': false,
      })!;
      expect(travelerOffer.boostTermsStatus, BoostTermsStatus.frozen);
      expect(
        travelerOffer.amountFor(MoneyPerspective.traveler),
        travelerTerms.totalFor(MoneyPerspective.traveler),
      );
      expect(
        travelerOffer.boostTravelerBonus,
        travelerTerms.boostTravelerBonus,
      );

      final senderOffer = Offer.fromJson(
        _offer(
          viewerIsSender: true,
          status: 'accepted',
          boostTermsStatus: 'frozen',
        ),
      );
      final senderTerms = DealTerms.maybe({
        'currency': 'EUR',
        'sender_total_minor': 3750,
        'sender_total_with_boost_minor': 4250,
        'is_legacy': false,
      })!;
      expect(
        senderOffer.amountFor(MoneyPerspective.sender),
        senderTerms.totalFor(MoneyPerspective.sender),
      );
    });
  });

  group('the Traveler deciding on an offer', () {
    testWidgets('sees the total they are paid as the dominant figure', (
      tester,
    ) async {
      final backend = _backend(viewerIsSender: false, latest: _offer);
      final l = await _pump(tester, backend);

      final hero = tester.widget<OfferFigure>(find.byType(OfferFigure));
      expect(hero.amount, Money.eurCents(3500));
      expect(hero.label, l.offerYouEarn);
      // The beige breakdown is gone; the Boost is one small line under the hero
      // and the provisional explainer stays as a hint line.
      expect(find.byType(MoneyBreakdown), findsNothing);
      expect(find.text(l.moneyBaseReward), findsNothing);
      expect(find.text(l.moneyBoostBonus), findsNothing);
      expect(find.text(l.offerBoostLine(_eur(500))), findsOneWidget);
      expect(
        find.text(l.offerBoostIncludedTraveler(_eur(500))),
        findsOneWidget,
      );
      // No checkout framing, sender total, or fee for the Traveler.
      expect(find.text(l.moneyYouPay), findsNothing);
      expect(find.textContaining('€42.50'), findsNothing);
      expect(find.textContaining('Wassla fee'), findsNothing);
      expect(find.textContaining('Boost fee'), findsNothing);
    });

    testWidgets('a zero Boost stays exactly as clean as before', (
      tester,
    ) async {
      final backend = _backend(
        viewerIsSender: false,
        latest: () => _offer(boost: 0),
      );
      final l = await _pump(tester, backend);

      final hero = tester.widget<OfferFigure>(find.byType(OfferFigure));
      expect(hero.amount, Money.eurCents(3000));
      expect(find.text(l.moneyBoostBonus), findsNothing);
      expect(find.text(l.moneyBaseReward), findsNothing);
      expect(find.byType(MoneyBreakdown), findsNothing);
      expect(find.textContaining('Boost'), findsNothing);
    });

    testWidgets('confirms and sends back only the traveler total it showed', (
      tester,
    ) async {
      final backend = _backend(viewerIsSender: false, latest: _offer)
        ..on(
          'POST',
          '/api/offers/1/accept',
          const FakeResponse(409, {
            'code': 'offer_economics_changed',
            'detail': 'This offer\'s amounts changed.',
          }),
        );
      final l = await _pump(tester, backend);

      await tester.tap(find.widgetWithText(AppButton, l.offerYes));
      await tester.pumpAndSettle();
      expect(
        find.text(l.offerAcceptTravelerConfirmTitle(_eur(3500))),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
      await tester.pumpAndSettle();

      final sent = backend.lastTo('POST', '/api/offers/1/accept')!;
      expect(sent.body, {'traveler_total_minor': 3500});
    });

    testWidgets('a Boost changed underneath refreshes and says so', (
      tester,
    ) async {
      var boost = 500;
      final backend = _backend(
        viewerIsSender: false,
        latest: () => _offer(boost: boost),
      );
      backend.handle('POST', '/api/offers/1/accept', (_) {
        // The sender removed their Boost while the dialog was open.
        boost = 0;
        return const FakeResponse(409, {
          'code': 'offer_economics_changed',
          'detail': 'This offer\'s amounts changed.',
          'current_economics': {
            'boost_amount_minor': 0,
            'traveler_total_minor': 3000,
          },
        });
      });
      final l = await _pump(tester, backend);
      expect(
        tester.widget<OfferFigure>(find.byType(OfferFigure)).amount,
        Money.eurCents(3500),
      );

      await tester.tap(find.widgetWithText(AppButton, l.offerYes));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
      await tester.pumpAndSettle();

      expect(find.text(l.staleOfferEconomicsChanged), findsOneWidget);
      // The screen re-read the offer rather than keep a figure that no longer
      // binds.
      expect(
        tester.widget<OfferFigure>(find.byType(OfferFigure)).amount,
        Money.eurCents(3000),
      );
      expect(find.text(l.moneyBoostBonus), findsNothing);
    });

    for (final locale in const [Locale('fr'), Locale('ar')]) {
      testWidgets('the Boost breakdown renders in ${locale.languageCode}', (
        tester,
      ) async {
        final backend = _backend(viewerIsSender: false, latest: _offer);
        final l = await _pump(
          tester,
          backend,
          locale: locale,
          device: locale.languageCode == 'ar'
              ? DeviceProfile.largeText
              : DeviceProfile.smallAndroid,
        );

        final boostText = Money.eurCents(500).format(locale);
        expect(find.text(l.offerYouEarn), findsOneWidget);
        expect(find.text(l.offerBoostLine(boostText)), findsOneWidget);
        expect(find.byType(MoneyBreakdown), findsNothing);
        await tester.scrollUntilVisible(
          find.text(l.offerBoostIncludedTraveler(boostText)),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text(l.offerBoostIncludedTraveler(boostText)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        if (locale.languageCode == 'ar') {
          expect(
            Directionality.of(tester.element(find.byType(NegotiationScreen))),
            TextDirection.rtl,
          );
        }
      });
    }
  });

  group('the Sender reviewing an offer', () {
    testWidgets('reads only the full amount they pay with no fee or reward', (
      tester,
    ) async {
      final backend = _backend(
        viewerIsSender: true,
        latest: () =>
            _offer(viewerIsSender: true, allowedActions: const ['withdraw']),
      );
      final l = await _pump(tester, backend);

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      final lines = tester
          .widget<MoneyBreakdown>(find.byType(MoneyBreakdown))
          .lines;
      expect(lines, hasLength(1));
      expect(lines.single.label, l.offerYouPaid);
      expect(lines.single.amount, Money.eurCents(4250));
      expect(find.textContaining(_eur(4250)), findsWidgets);
      expect(find.text(l.offerBoostIncludedSender), findsOneWidget);

      // No fee, no split, no traveler amount.
      expect(find.text(l.moneyBaseReward), findsNothing);
      expect(find.text(l.moneyBoostBonus), findsNothing);
      expect(find.textContaining('Traveler receives'), findsNothing);
      expect(find.textContaining('Wassla fee'), findsNothing);
      expect(find.textContaining('Boost fee'), findsNothing);
      expect(find.textContaining(_eur(3000)), findsNothing);
      expect(find.textContaining(_eur(3500)), findsNothing);

      // The sender proposes and may only withdraw; there is no accept step.
      expect(find.widgetWithText(AppButton, l.offerWithdraw), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.offerYes), findsNothing);
    });

    testWidgets('a zero Boost shows one total and no Boost note', (
      tester,
    ) async {
      final backend = _backend(
        viewerIsSender: true,
        latest: () => _offer(
          viewerIsSender: true,
          boost: 0,
          allowedActions: const ['withdraw'],
        ),
      );
      final l = await _pump(tester, backend);

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      final lines = tester
          .widget<MoneyBreakdown>(find.byType(MoneyBreakdown))
          .lines;
      expect(lines, hasLength(1));
      expect(lines.single.label, l.offerYouPaid);
      expect(lines.single.amount, Money.eurCents(3750));
      expect(find.text(l.moneyBaseReward), findsNothing);
      expect(find.text(l.moneyBoostBonus), findsNothing);
      expect(find.textContaining('Wassla fee'), findsNothing);
      expect(find.textContaining('Boost'), findsNothing);
    });

    testWidgets(
      'an offer with no published total is labelled as excluding Boost',
      (tester) async {
        final backend = _backend(
          viewerIsSender: true,
          latest: () => _offer(
            viewerIsSender: true,
            status: 'declined',
            boostTermsStatus: 'unavailable',
            allowedActions: const [],
          ),
        );
        final l = await _pump(tester, backend);

        await tester.tap(find.text(l.requestDetails));
        await tester.pumpAndSettle();
        final lines = tester
            .widget<MoneyBreakdown>(find.byType(MoneyBreakdown))
            .lines;
        expect(lines, hasLength(1));
        expect(lines.single.label, l.moneyTotalExcludingBoost);
        expect(lines.single.amount, Money.eurCents(3750));
        expect(find.text(l.moneyBaseReward), findsNothing);
        expect(find.text(l.moneyYouPay), findsNothing);
        expect(find.textContaining('Wassla fee'), findsNothing);
      },
    );
  });

  group('the propose sheet shows no traveler pay and no price field', () {
    Future<L> pumpSheet(WidgetTester tester) async {
      final page = j5.pageFixture();
      final repo = j5.FakeMatchingRepository(
        findTravelersHandler:
            ({required parcelId, limit, offset, sort, cancelToken}) async =>
                FindTravelersPage.fromJson(page),
      );
      await pumpApp(
        tester,
        const DiscoveryScreen(requestId: 5),
        container: ProviderContainer(
          overrides: [matchingRepositoryProvider.overrideWithValue(repo)],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Karim').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request to carry').first);
      await tester.pumpAndSettle();
      return L.of(tester.element(find.byType(DiscoveryScreen)));
    }

    testWidgets(
      'asks the traveler without showing their pay or a price field',
      (tester) async {
        final l = await pumpSheet(tester);

        expect(find.text(l.discoveryAskToCarry('Karim')), findsOneWidget);
        expect(find.text(l.moneyBaseReward), findsNothing);
        expect(find.text(l.moneyBoostBonus), findsNothing);
        expect(find.textContaining('€35'), findsNothing);
        expect(find.textContaining('€30'), findsNothing);
        expect(find.byType(TextField), findsNothing);
      },
    );
  });
}
