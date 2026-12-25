/// Phase J6.3: the Boost-inclusive totals are the server's, and nothing is
/// recomputed in Dart.
///
/// The per-request pricing payload publishes `chosen_terms` — the sender's own
/// totals only, with no traveler reward and no fee — and screens print them
/// verbatim.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/domain/pricing.dart';

// ---------------------------------------------------------------------------
// Fixtures — server answers, written out literally. The fake server does no
// arithmetic either, so a test can tell a read value from a computed one.
// ---------------------------------------------------------------------------

Map<String, dynamic> _terms({
  required int baseTotal,
  required int senderTotal,
  String status = 'provisional',
}) => {
  'terms_status': status,
  'currency': 'EUR',
  'sender_total_minor': baseTotal,
  'sender_total_with_boost_minor': senderTotal,
};

final _zeroBoost = _terms(baseTotal: 3750, senderTotal: 3750);

final _fiveBoost = _terms(baseTotal: 3750, senderTotal: 4250);

Map<String, dynamic> _price() => const {
  'currency': 'EUR',
  'economics': {'sender_total_minor': 3750},
  'pricing_version': 'v1',
};

Map<String, dynamic> _requestPricing({
  int boostSenderCost = 0,
  required Map<String, dynamic> terms,
}) => {
  'delivery_request_id': 42,
  'request_status': 'open',
  'currency': 'EUR',
  'price': _price(),
  'boost': {
    'currency': 'EUR',
    'boost_sender_cost_eur_cents': boostSenderCost,
    'policy': {
      'currency': 'EUR',
      'enabled': true,
      'minimum_sender_cost_eur_cents': 100,
      'maximum_sender_cost_eur_cents': 10000,
      'settings_version': 'v1',
      'affects_compatibility': false,
      'has_expiry': false,
    },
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
  for (final key in ['sender_total_minor', 'sender_total_with_boost_minor'])
    key: null,
};

void main() {
  group('the pricing contract carries the sender totals verbatim', () {
    test('zero Boost: the total is the base total and Boost cost is zero', () {
      final pricing = RequestPricing.fromJson(
        _requestPricing(terms: _zeroBoost),
      );
      final terms = pricing.chosenTerms;
      expect(terms.hasTotals, isTrue);
      expect(pricing.boost.isBoosted, isFalse);
      expect(terms.baseSenderTotal, Money.eurCents(3750));
      expect(terms.senderTotalWithBoost, Money.eurCents(3750));
      expect(pricing.price.senderTotal, Money.eurCents(3750));
    });

    test('+€5 Boost: base total, Boost cost and total with Boost are read', () {
      final pricing = RequestPricing.fromJson(
        _requestPricing(boostSenderCost: 500, terms: _fiveBoost),
      );
      final terms = pricing.chosenTerms;
      expect(pricing.boost.isBoosted, isTrue);
      expect(pricing.boost.senderCost, Money.eurCents(500));
      // The base total keeps its meaning and is not the obligation.
      expect(terms.baseSenderTotal, Money.eurCents(3750));
      expect(terms.senderTotalWithBoost, Money.eurCents(4250));
    });

    test('a custom Boost is whatever the server says', () {
      final terms = ChosenTerms.fromJson(
        _terms(baseTotal: 3752, senderTotal: 4529),
      );
      expect(terms.baseSenderTotal, Money.eurCents(3752));
      expect(terms.senderTotalWithBoost, Money.eurCents(4529));
    });

    test(
      'nothing is recomputed: an inconsistent server answer is shown as is',
      () {
        // Deliberately not base + Boost. A client that added the parts up
        // would print €42.50 instead of €99.99.
        final terms = ChosenTerms.fromJson(
          _terms(baseTotal: 3750, senderTotal: 9999),
        );
        expect(terms.baseSenderTotal, Money.eurCents(3750));
        expect(terms.senderTotalWithBoost, Money.eurCents(9999));
      },
    );

    test('an unavailable terms block publishes no totals', () {
      expect(ChosenTerms.fromJson(_unavailable()).hasTotals, isFalse);
      expect(ChosenTerms.fromJson(null).hasTotals, isFalse);
      final pricing = RequestPricing.fromJson(
        _requestPricing(boostSenderCost: 500, terms: _unavailable()),
      );
      expect(pricing.chosenTerms.hasTotals, isFalse);
    });

    test('the Boost block reads the sender-only keys the server sends', () {
      final boost = PricingBoostQuote.fromJson(
        _requestPricing(boostSenderCost: 500, terms: _fiveBoost)['boost']
            as Map<String, dynamic>,
      );
      expect(boost.currency, 'EUR');
      expect(boost.senderCost, Money.eurCents(500));
      expect(boost.isBoosted, isTrue);
      expect(boost.policy?.minimumSenderCost, Money.eurCents(100));
      expect(boost.policy?.maximumSenderCost, Money.eurCents(10000));
    });
  });
}
