/// Phase J6.3: the Boost-inclusive totals are the server's, and nothing is
/// recomputed in Dart.
///
/// The per-request pricing payload publishes `chosen_terms` — the same fields
/// an Offer and a Deal carry — with the fixed posting price. Screens print
/// them verbatim.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/domain/pricing.dart';

// ---------------------------------------------------------------------------
// Fixtures — server answers, written out literally. The fake server does no
// arithmetic either, so a test can tell a read value from a computed one.
// ---------------------------------------------------------------------------

Map<String, dynamic> _terms({
  required int reward,
  required int fee,
  required int baseTotal,
  int boost = 0,
  int boostFee = 0,
  required int travelerTotal,
  required int senderTotal,
  String status = 'provisional',
}) => {
  'terms_status': status,
  'currency': 'EUR',
  'traveler_reward_minor': reward,
  'commission_rate_bps': 2500,
  'platform_fee_minor': fee,
  'sender_total_minor': baseTotal,
  'boost_economics_version': 'additive_commission_v2',
  'boost_amount_minor': boost,
  'boost_traveler_bonus_minor': boost,
  'boost_platform_fee_minor': boostFee,
  'traveler_total_minor': travelerTotal,
  'sender_total_with_boost_minor': senderTotal,
};

final _zeroBoost = _terms(
  reward: 3000,
  fee: 750,
  baseTotal: 3750,
  travelerTotal: 3000,
  senderTotal: 3750,
);

final _fiveBoost = _terms(
  reward: 3000,
  fee: 750,
  baseTotal: 3750,
  boost: 500,
  boostFee: 125,
  travelerTotal: 3500,
  senderTotal: 4375,
);

Map<String, dynamic> _price() => const {
  'currency': 'EUR',
  'traveler_reward_eur_cents': 3000,
  'economics': {
    'traveler_reward_minor': 3000,
    'commission_rate_bps': 2500,
    'platform_fee_minor': 750,
    'sender_total_minor': 3750,
  },
  'commission_rate_bps': 2500,
  'pricing_version': 'v1',
};

Map<String, dynamic> _requestPricing({
  int boost = 0,
  required Map<String, dynamic> terms,
}) => {
  'delivery_request_id': 42,
  'request_status': 'open',
  'currency': 'EUR',
  'price': _price(),
  'boost': {
    'economics_version': 'additive_commission_v2',
    'currency': 'EUR',
    'boost_eur_cents': boost,
    'boost_commission_rate_bps': 2500,
    'boost_traveler_bonus_eur_cents': boost,
    'boost_platform_fee_eur_cents': terms['boost_platform_fee_minor'] ?? 0,
    'boost_sender_cost_eur_cents': boost == 0 ? 0 : 625,
    'base_reward_eur_cents': 3000,
    'total_offered_reward_eur_cents': terms['traveler_total_minor'],
  },
  'chosen_terms': terms,
  'actions': {
    'can_pay': false,
    'can_edit_boost': true,
    'can_extend_deadline': false,
    'can_cancel': true,
  },
};

Map<String, dynamic> _unavailable() => {
  'terms_status': 'unavailable',
  'currency': 'EUR',
  for (final key in [
    'traveler_reward_minor',
    'commission_rate_bps',
    'platform_fee_minor',
    'sender_total_minor',
    'boost_economics_version',
    'boost_amount_minor',
    'boost_traveler_bonus_minor',
    'boost_platform_fee_minor',
    'traveler_total_minor',
    'sender_total_with_boost_minor',
  ])
    key: null,
};

void main() {
  group('the pricing contract carries the Boost-inclusive totals', () {
    test('zero Boost: the total is the base total, and no Boost is named', () {
      final pricing = RequestPricing.fromJson(
        _requestPricing(terms: _zeroBoost),
      );
      final terms = pricing.chosenTerms;
      expect(terms.hasTotals, isTrue);
      expect(terms.hasBoost, isFalse);
      expect(terms.travelerTotal, Money.eurCents(3000));
      expect(terms.platformFee, Money.eurCents(750));
      expect(terms.senderTotalWithBoost, Money.eurCents(3750));
      expect(pricing.price.senderTotal, Money.eurCents(3750));
    });

    test('+€5 Boost: Traveler total, Boost fee and sender total are read', () {
      final pricing = RequestPricing.fromJson(
        _requestPricing(boost: 500, terms: _fiveBoost),
      );
      final terms = pricing.chosenTerms;
      expect(terms.hasBoost, isTrue);
      expect(terms.baseReward, Money.eurCents(3000));
      expect(terms.boostAmount, Money.eurCents(500));
      expect(terms.travelerTotal, Money.eurCents(3500));
      expect(terms.boostFee, Money.eurCents(125));
      // The base total keeps its meaning and is not the obligation.
      expect(terms.baseSenderTotal, Money.eurCents(3750));
      expect(terms.senderTotalWithBoost, Money.eurCents(4375));
    });

    test('a custom Boost at a different rate is whatever the server says', () {
      // €7.77 at 15%: ceil(116.55) = 117. Written out, not derived.
      final terms = ChosenTerms.fromJson(
        _terms(
          reward: 3001,
          fee: 751,
          baseTotal: 3752,
          boost: 777,
          boostFee: 117,
          travelerTotal: 3778,
          senderTotal: 4646,
        ),
      );
      expect(terms.boostFee, Money.eurCents(117));
      expect(terms.travelerTotal, Money.eurCents(3778));
      expect(terms.senderTotalWithBoost, Money.eurCents(4646));
    });

    test(
      'nothing is recomputed: an inconsistent server answer is shown as is',
      () {
        // Deliberately not base + Boost + fee. A client that added the parts
        // up would print €43.75 and €35.00.
        final terms = ChosenTerms.fromJson(
          _terms(
            reward: 3000,
            fee: 750,
            baseTotal: 3750,
            boost: 500,
            boostFee: 125,
            travelerTotal: 1234,
            senderTotal: 9999,
          ),
        );
        expect(terms.travelerTotal, Money.eurCents(1234));
        expect(terms.senderTotalWithBoost, Money.eurCents(9999));
      },
    );

    test('an unavailable terms block publishes no totals', () {
      expect(ChosenTerms.fromJson(_unavailable()).hasTotals, isFalse);
      expect(ChosenTerms.fromJson(null).hasTotals, isFalse);
      final pricing = RequestPricing.fromJson(
        _requestPricing(boost: 500, terms: _unavailable()),
      );
      expect(pricing.chosenTerms.hasTotals, isFalse);
    });

    test('the Boost block reads the keys the server actually sends', () {
      final boost = PricingBoostQuote.fromJson(
        _requestPricing(boost: 500, terms: _fiveBoost)['boost']
            as Map<String, dynamic>,
      );
      expect(boost.amount, Money.eurCents(500));
      expect(boost.travelerBonus, Money.eurCents(500));
      expect(boost.commissionFee, Money.eurCents(125));
      expect(boost.senderCost, Money.eurCents(625));
      expect(boost.totalOfferedReward, Money.eurCents(3500));
    });
  });
}
