/// Summing the server's own money amounts, one currency at a time.
///
/// The trip dashboard shows expected earnings: the sum of the traveler totals
/// the server froze on each deal. That is a display figure built only from
/// published amounts, never a price, and it never converts or mixes EUR and
/// DZD — the two currencies have different exponents and no client-side rate.
library;

import '../core/money/money.dart';

/// One [Money] per currency in [amounts], each the sum of that currency's
/// server-published minor units. Currencies are never added together.
Map<String, Money> sumMoneyByCurrency(Iterable<Money> amounts) {
  final totals = <String, ({int minor, int exponent})>{};
  for (final amount in amounts) {
    final previous = totals[amount.currency];
    totals[amount.currency] = (
      minor: (previous?.minor ?? 0) + amount.minorUnits,
      exponent: previous?.exponent ?? amount.exponent,
    );
  }
  return {
    for (final entry in totals.entries)
      entry.key: Money.minor(
        entry.value.minor,
        entry.key,
        entry.value.exponent,
      ),
  };
}
