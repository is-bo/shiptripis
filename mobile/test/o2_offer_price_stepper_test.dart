/// Package O2, finding N-05: adjusting the offer price must not reload the
/// whole section.
///
/// The server's minimum, recommendation and deposit do not depend on the
/// chosen reward — only the totals do — yet every press of `−`/`+` used to
/// clear the band and the recommendation note and shift the screen. These
/// tests hold the app to the narrower rule: the band and the note stay put
/// while a reward is priced, the totals card keeps its place, a press is one
/// euro, a held press repeats it, and the propose sheet's button says the
/// amount it will send.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/find_travelers.dart';
import 'package:shiptrip/domain/offer.dart';
import 'package:shiptrip/features/requests/discovery_screen.dart';
import 'package:shiptrip/features/requests/request_create_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'phase_j5_find_travelers_test.dart'
    show FakeMatchingRepository, pageFixture;
import 'support/fake_api.dart';
import 'support/harness.dart';

const _quotePath = '/api/parcels/pricing-quote';

// ---------------------------------------------------------------------------
// The fake server. Its fee is the server's 25% contract rate, written as
// arithmetic here because the figures this file asserts are sums it can state
// exactly: a quarter of an integer cent amount.
// ---------------------------------------------------------------------------

Map<String, dynamic> _quote(int? chosen) {
  final fee = chosen == null ? null : chosen * 25 ~/ 100;
  return {
    'currency': 'EUR',
    'minimum_reward_eur_cents': 2000,
    'recommended_reward_eur_cents': 3000,
    'chosen_reward_eur_cents': chosen,
    'minimum_economics': {
      'traveler_reward_minor': 2000,
      'platform_fee_minor': 500,
      'sender_total_minor': 2500,
    },
    'recommended_economics': {
      'traveler_reward_minor': 3000,
      'platform_fee_minor': 750,
      'sender_total_minor': 3750,
    },
    'chosen_economics': chosen == null
        ? null
        : {
            'traveler_reward_minor': chosen,
            'platform_fee_minor': fee,
            'sender_total_minor': chosen + fee!,
          },
    'chosen_is_below_minimum': false,
    'chosen_is_below_recommended': chosen != null && chosen < 3000,
    'commission_rate_bps': 2500,
    'pricing_version': 'v1',
    'boost': {
      'currency': 'EUR',
      'boost_eur_cents': 0,
      'boost_traveler_bonus_eur_cents': 0,
      'boost_platform_fee_eur_cents': 0,
      'boost_sender_cost_eur_cents': 0,
    },
    'chosen_terms': chosen == null
        ? {'terms_status': 'unavailable', 'currency': 'EUR'}
        : {
            'terms_status': 'provisional',
            'currency': 'EUR',
            'traveler_reward_minor': chosen,
            'commission_rate_bps': 2500,
            'platform_fee_minor': fee,
            'sender_total_minor': chosen + fee!,
            'boost_economics_version': 'additive_commission_v2',
            'boost_amount_minor': 0,
            'boost_traveler_bonus_minor': 0,
            'boost_platform_fee_minor': 0,
            'traveler_total_minor': chosen,
            'sender_total_with_boost_minor': chosen + fee,
          },
    'deposit': {
      'currency': 'EUR',
      'required': true,
      'recommended_eur_cents': 375,
      'minimum_eur_cents': 300,
      'percent_bps': 1000,
      'recommendation_basis_eur_cents': 3750,
      'maximum_eur_cents': chosen == null ? null : chosen + fee!,
      'is_flexible': true,
    },
  };
}

int? _rewardOf(RecordedRequest r) =>
    r.body['chosen_reward_eur_cents'] as int?;

FakeBackend _backend({Completer<void>? hold, int? holdReward}) =>
    FakeBackend()..handle('POST', _quotePath, (request) async {
      final reward = _rewardOf(request);
      if (hold != null && reward == holdReward) await hold.future;
      return FakeResponse(200, _quote(reward));
    });

CanonicalPlace _place(int id, String name, String country) =>
    CanonicalPlace.fromJson({
      'id': id,
      'country_code': country,
      'place_type': 'locality',
      'name': name,
      'display_label': name,
      'parent_name': '',
      'matching_locality': {'id': id, 'name': name},
    });

RequestCreatePricingSeed _seed() {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day + 1, 9);
  return RequestCreatePricingSeed(
    pickup: _place(101, 'Paris', 'FR'),
    delivery: _place(202, 'Algiers', 'DZ'),
    weightKg: '2.50',
    readyStart: start,
    readyEnd: start.add(const Duration(hours: 2)),
    deadline: start.add(const Duration(days: 2)),
  );
}

/// A fixed tick, never `pumpAndSettle`: while the form holds a reward the
/// quote was not priced for, the totals card animates an indeterminate
/// progress bar, and an indefinite animation never settles.
Future<void> _tick(WidgetTester tester, [int ms = 400]) async {
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
  await tester.pump();
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder target, {
  int delta = 120,
}) async {
  await tester.scrollUntilVisible(
    target,
    delta.toDouble(),
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 80,
  );
  await tester.pump();
}

Future<void> _scrollBackTo(WidgetTester tester, Finder target) =>
    _scrollTo(tester, target, delta: -120);

Future<L> _pumpCreate(WidgetTester tester, FakeBackend backend) async {
  await pumpApp(
    tester,
    RequestCreateScreen(debugPricingSeed: _seed()),
    container: containerFor(backend),
    device: DeviceProfile.android,
  );
  // Two reads: one with no reward, then one for the prefilled recommendation.
  await _tick(tester);
  await _tick(tester);
  final l = L.of(tester.element(find.byType(RequestCreateScreen)));
  await _scrollTo(tester, find.byType(AppAmountStepper));
  await _scrollBackTo(tester, find.text(l.pricingMinimumLabel));
  return l;
}

Finder get _rewardField => find.descendant(
  of: find.byType(AppAmountStepper),
  matching: find.byType(TextField),
);

String _rewardText(WidgetTester tester) =>
    tester.widget<TextField>(_rewardField).controller!.text;

Future<void> _typeReward(WidgetTester tester, String value) async {
  await tester.enterText(_rewardField, value);
  await tester.pump();
}

Finder _stepControl(String semanticLabel) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      w.properties.label == semanticLabel &&
      (w.properties.button ?? false),
);

Future<void> _tapStep(WidgetTester tester, String semanticLabel) async {
  await tester.tap(_stepControl(semanticLabel).first, warnIfMissed: false);
  await tester.pump();
}

Future<List<(String, String)>> _cardLines(WidgetTester tester) async {
  final breakdown = find.descendant(
    of: find.byKey(const ValueKey('request-pricing-totals')),
    matching: find.byType(MoneyBreakdown),
  );
  await _scrollTo(tester, breakdown);
  final widget = tester.widget<MoneyBreakdown>(breakdown);
  final locale = Localizations.localeOf(tester.element(breakdown));
  return [
    for (final line in widget.lines) (line.label, line.amount.format(locale)),
  ];
}

RequestQuoteInputs _inputs({
  int origin = 1,
  int destination = 2,
  String? category,
  double? weight = 2,
  double? length,
  double? width,
  double? height,
  DateTime? readyEnd,
  DateTime? deadline,
  int? reward = 3000,
}) => (
  pickupPlaceId: origin,
  deliveryPlaceId: destination,
  category: category,
  weightKg: weight,
  lengthCm: length,
  widthCm: width,
  heightCm: height,
  readyWindowEnd: readyEnd ?? DateTime.utc(2026, 10, 1),
  deadlineAt: deadline ?? DateTime.utc(2026, 10, 2),
  rewardCents: reward,
);

void main() {
  test('the band is current while only the reward differs', () {
    final quoted = _inputs();
    expect(requestQuoteBandIsCurrent(quoted, quoted), isTrue);
    expect(requestQuoteBandIsCurrent(quoted, _inputs(reward: 3500)), isTrue);
    expect(requestQuoteBandIsCurrent(quoted, _inputs(reward: null)), isTrue);
    // Every other input is a different parcel, and the band must be re-read.
    expect(requestQuoteBandIsCurrent(quoted, _inputs(weight: 3)), isFalse);
    expect(requestQuoteBandIsCurrent(quoted, _inputs(origin: 4)), isFalse);
    expect(requestQuoteBandIsCurrent(quoted, _inputs(destination: 5)), isFalse);
    expect(requestQuoteBandIsCurrent(quoted, _inputs(length: 10)), isFalse);
    expect(requestQuoteBandIsCurrent(quoted, _inputs(width: 11)), isFalse);
    expect(requestQuoteBandIsCurrent(quoted, _inputs(height: 12)), isFalse);
    expect(
      requestQuoteBandIsCurrent(quoted, _inputs(category: 'documents')),
      isFalse,
    );
    expect(
      requestQuoteBandIsCurrent(
        quoted,
        _inputs(deadline: DateTime.utc(2026, 10, 3)),
      ),
      isFalse,
    );
    expect(
      requestQuoteBandIsCurrent(
        quoted,
        _inputs(readyEnd: DateTime.utc(2026, 10, 1, 6)),
      ),
      isFalse,
    );
    // Both sides have to exist to be compared.
    expect(requestQuoteBandIsCurrent(null, quoted), isFalse);
    expect(requestQuoteBandIsCurrent(quoted, null), isFalse);
    expect(requestQuoteBandIsCurrent(null, null), isFalse);
  });

  testWidgets('three fast taps move three euros and keep the band and note', (
    tester,
  ) async {
    final backend = _backend();
    final l = await _pumpCreate(tester, backend);
    final before = backend.to('POST', _quotePath).length;

    expect(find.text(l.pricingMinimumLabel), findsOneWidget);
    expect(find.text(l.pricingRecommendedLabel), findsOneWidget);
    expect(find.text(l.pricingCompetitive), findsOneWidget);

    for (final expected in ['31.00', '32.00', '33.00']) {
      await _tapStep(tester, l.pricingIncrementStep);
      await tester.pump(const Duration(milliseconds: 60));
      expect(_rewardText(tester), expected);
      // The band and the note never leave while the reward changes: neither
      // depends on it.
      expect(find.text(l.pricingMinimumLabel), findsOneWidget);
      expect(find.text(l.pricingRecommendedLabel), findsOneWidget);
      expect(find.text(l.pricingCompetitive), findsOneWidget);
    }
    // The presses alone asked the server nothing.
    expect(backend.to('POST', _quotePath).length, before);

    await _tick(tester);
    final reads = backend.to('POST', _quotePath).skip(before).toList();
    expect(reads, hasLength(1));
    expect(_rewardOf(reads.single), 3300);
  });

  testWidgets('a slow older answer never replaces the newer amount or totals', (
    tester,
  ) async {
    final hold = Completer<void>();
    final backend = _backend(hold: hold, holdReward: 3100);
    final l = await _pumpCreate(tester, backend);

    await _typeReward(tester, '31.00');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    // The sender changes their mind before the €31.00 answer arrives.
    await _typeReward(tester, '32.00');
    await tester.pump(const Duration(milliseconds: 400));
    hold.complete();
    await _tick(tester);
    await _tick(tester);

    expect(_rewardText(tester), '32.00');
    expect(await _cardLines(tester), [
      (l.moneyTravelerReceives, '€32.00'),
      (l.moneyPlatformFee, '€8.00'),
      (l.moneyYouPay, '€40.00'),
    ]);
    // €31.00's total is nowhere.
    expect(find.text('€38.75'), findsNothing);
  });

  testWidgets('holding + repeats it and reads one quote after release', (
    tester,
  ) async {
    final backend = _backend();
    final l = await _pumpCreate(tester, backend);
    final before = backend.to('POST', _quotePath).length;

    final gesture = await tester.startGesture(
      tester.getCenter(_stepControl(l.pricingIncrementStep)),
    );
    // One repeat at 400 ms, then every 100 ms.
    await tester.pump(const Duration(milliseconds: 1000));

    expect(_rewardText(tester), '37.00');
    expect(backend.to('POST', _quotePath).length, before);

    await gesture.up();
    await tester.pump();
    // The release ends the hold; it is not another press.
    expect(_rewardText(tester), '37.00');

    await _tick(tester);
    final reads = backend.to('POST', _quotePath).skip(before).toList();
    expect(reads, hasLength(1));
    expect(_rewardOf(reads.single), 3700);
  });

  testWidgets('a hold that turns into a drag stops stepping', (tester) async {
    final backend = _backend();
    final l = await _pumpCreate(tester, backend);
    final before = backend.to('POST', _quotePath).length;

    final gesture = await tester.startGesture(
      tester.getCenter(_stepControl(l.pricingIncrementStep)),
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(_rewardText(tester), '31.00');

    // Past the touch slop the finger is scrolling the form, not stepping.
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump(const Duration(seconds: 1));
    expect(_rewardText(tester), '31.00');

    await gesture.up();
    await tester.pump();
    expect(_rewardText(tester), '31.00');

    // The one step taken before the drag is still priced once.
    await _tick(tester);
    final reads = backend.to('POST', _quotePath).skip(before).toList();
    expect(reads, hasLength(1));
    expect(_rewardOf(reads.single), 3100);
  });

  testWidgets('the totals card keeps its place while a new price is fetched', (
    tester,
  ) async {
    final l = await _pumpCreate(tester, _backend());
    final card = find.byKey(const ValueKey('request-pricing-totals'));
    await _scrollTo(tester, card);
    final plus = tester.getRect(_stepControl(l.pricingIncrementStep));
    expect(plus.top, greaterThanOrEqualTo(0));
    expect(plus.bottom, lessThanOrEqualTo(DeviceProfile.android.size.height));

    final before = tester.getTopLeft(card);
    await _tapStep(tester, l.pricingIncrementStep);
    expect(_rewardText(tester), '31.00');
    // Stale totals, same place: the progress bar's slot is reserved.
    expect(tester.getTopLeft(card), before);

    await _tick(tester);
    expect(tester.getTopLeft(card), before);
  });

  testWidgets('the propose button states the amount it will offer', (
    tester,
  ) async {
    final repo = FakeMatchingRepository(
      findTravelersHandler:
          ({required parcelId, limit, offset, sort, cancelToken}) async =>
              FindTravelersPage.fromJson(pageFixture()),
      proposeHandler:
          ({
            required parcelId,
            required journeyId,
            required startLegId,
            required endLegId,
            required travelerRewardEurCents,
            note = '',
          }) async => Offer.fromJson({'id': 51, 'match': 19}),
    );
    await pumpApp(
      tester,
      const DiscoveryScreen(requestId: 5),
      container: ProviderContainer(
        overrides: [matchingRepositoryProvider.overrideWithValue(repo)],
      ),
      routed: true,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karim'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make an offer'));
    await tester.pumpAndSettle();

    final l = L.of(tester.element(find.byType(DiscoveryScreen)));
    final sheetField = find.byType(TextField).first;

    // The sheet opens on the sender's own €30.00.
    expect(
      find.widgetWithText(FilledButton, l.offerSendListed('€30.00')),
      findsOneWidget,
    );

    await tester.enterText(sheetField, '30');
    await tester.pump();
    expect(
      find.widgetWithText(FilledButton, l.offerSendListed('€30.00')),
      findsOneWidget,
    );

    // An unusable or empty field can only fall back to the plain action.
    for (final unusable in ['..,,', '']) {
      await tester.enterText(sheetField, unusable);
      await tester.pump();
      expect(find.text(l.offerSend), findsOneWidget);
      expect(find.text(l.offerSendListed('€30.00')), findsNothing);
    }
  });
}
