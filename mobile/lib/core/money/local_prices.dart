/// Euro prices in the person's own currency.
///
/// Euros stay the only real amounts: the server sends every one of them. What
/// this file adds beside them is an **estimate** in a local currency, at the
/// rates the server serves (`GET /api/payments/currencies`). An estimate is
/// shown, never sent, compared or added. What a card was really charged comes
/// from the server, as its own [Money].
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'money.dart';

/// What an amount is to the person who reads it.
///
/// Stripe takes a fee when it changes money. Someone who pays bears it on top;
/// someone who is paid loses it. So one euro amount has two local ones.
enum MoneySide { pays, earns }

/// The currencies prices can be shown in, in the order the setting lists them,
/// each with the flag it carries there.
const localCurrencyFlags = <String, String>{
  'EUR': 'EU',
  'AED': 'AE',
  'USD': 'US',
  'GBP': 'GB',
  'CAD': 'CA',
  'CHF': 'CH',
  'MAD': 'MA',
  'SAR': 'SA',
  'QAR': 'QA',
  'TRY': 'TR',
  'CNY': 'CN',
};

/// What a euro is worth in one currency.
@immutable
class LocalRate {
  const LocalRate({
    required this.currency,
    required this.payRateMicros,
    required this.earnRateMicros,
    required this.stepMinor,
  });

  final String currency;

  /// Local units per euro x 1,000,000.
  final int payRateMicros;
  final int earnRateMicros;

  /// What an estimate is rounded to: 1 shows cents, 100 whole units.
  final int stepMinor;

  static LocalRate? fromJson(Object? json) => switch (json) {
    {
      'code': final String code,
      'pay_rate_micros': final int pay,
      'earn_rate_micros': final int earn,
      'step_minor': final int step,
    }
        when localCurrencyFlags.containsKey(code) &&
            pay > 0 &&
            earn > 0 &&
            step > 0 =>
      LocalRate(
        currency: code,
        payRateMicros: pay,
        earnRateMicros: earn,
        stepMinor: step,
      ),
    _ => null,
  };

  /// The rate a card really paid, from the server's `card_charge`: the exact
  /// charge for the whole amount, and the same rate for a part that comes back.
  static LocalRate? paid(Object? json) => switch (json) {
    {
      'amount_minor': final int charged,
      'currency': final String code,
      'amount_eur_cents': final int cents,
    }
        when localCurrencyFlags.containsKey(code) && charged > 0 && cents > 0 =>
      LocalRate(
        currency: code,
        payRateMicros: charged * 1000000 ~/ cents,
        earnRateMicros: charged * 1000000 ~/ cents,
        stepMinor: 1,
      ),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is LocalRate &&
      other.currency == currency &&
      other.payRateMicros == payRateMicros &&
      other.earnRateMicros == earnRateMicros &&
      other.stepMinor == stepMinor;

  @override
  int get hashCode =>
      Object.hash(currency, payRateMicros, earnRateMicros, stepMinor);

  Map<String, Object> toJson() => {
    'code': currency,
    'pay_rate_micros': payRateMicros,
    'earn_rate_micros': earnRateMicros,
    'step_minor': stepMinor,
  };

  /// About what [euros] is here. A payer's estimate rounds up and an earner's
  /// down, so neither is promised better than they get.
  Money estimate(Money euros, MoneySide side) {
    assert(euros.currency == 'EUR', 'Only euros have a rate');
    const micros = 1000000;
    final unit = micros * stepMinor;
    final steps = switch (side) {
      MoneySide.pays => (euros.minorUnits * payRateMicros + unit - 1) ~/ unit,
      MoneySide.earns => euros.minorUnits * earnRateMicros ~/ unit,
    };
    return Money.minor(steps * stepMinor, currency, 2);
  }
}

/// The server's answer: its rates, and the money used where this phone is.
@immutable
class LocalPrices {
  const LocalPrices({
    required this.here,
    required this.hereCountry,
    required this.rates,
    required this.timeZone,
    required this.readAt,
  });

  /// The currency a card payment is taken in at this place.
  final String here;

  /// The launch country the phone's clock is in, or null.
  final String? hereCountry;

  final Map<String, LocalRate> rates;

  /// The zone this phone was in, and when it asked.
  final String timeZone;
  final DateTime readAt;

  /// The server reads new rates about every hour.
  static const _currentFor = Duration(hours: 1);

  /// Whether asking again from [zone] would answer the same.
  bool isCurrentAt(DateTime now, String zone) =>
      zone == timeZone &&
      !readAt.isAfter(now) &&
      now.difference(readAt) < _currentFor;

  /// Older rates are not shown: prices go back to euros alone.
  static const _maxAge = Duration(days: 3);

  bool isFreshAt(DateTime now) =>
      !readAt.isAfter(now) && now.difference(readAt) < _maxAge;

  static LocalPrices? fromJson(
    Object? json, {
    DateTime? readAt,
    String? timeZone,
  }) {
    if (json is! Map) return null;
    final rows = json['currencies'];
    final zone = timeZone ?? json['time_zone'];
    final stored = json['read_at'];
    final at = readAt ?? (stored is String ? DateTime.tryParse(stored) : null);
    if (rows is! List || at == null) return null;
    final rates = {
      for (final rate in rows.map(LocalRate.fromJson).nonNulls)
        rate.currency: rate,
    };
    final here = json['here'];
    final country = json['here_country'];
    return LocalPrices(
      here: rates.containsKey(here) ? here as String : 'EUR',
      hereCountry: country is String ? country : null,
      rates: rates,
      timeZone: zone is String ? zone : '',
      readAt: at,
    );
  }

  Map<String, Object?> toJson() => {
    'here': here,
    'here_country': hereCountry,
    'currencies': [for (final rate in rates.values) rate.toJson()],
    'time_zone': timeZone,
    'read_at': readAt.toUtc().toIso8601String(),
  };
}

/// Puts the reader's own rate above every screen; null shows euros alone.
class LocalMoney extends InheritedWidget {
  const LocalMoney({required this.rate, required super.child, super.key});

  /// Money a card already paid, at the [rate] it paid. Without one (euros, or
  /// someone else's card), the reader's own rate stays. The tree keeps its
  /// shape, so a rate that arrives late does not reset the screen under it.
  static Widget paid({required LocalRate? rate, required Widget child}) =>
      Builder(
        builder: (context) =>
            LocalMoney(rate: rate ?? rateOf(context), child: child),
      );

  final LocalRate? rate;

  static LocalRate? rateOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LocalMoney>()?.rate;

  @override
  bool updateShouldNotify(LocalMoney oldWidget) => rate != oldWidget.rate;
}

extension LocalAmount on Money {
  /// This amount in the reader's own currency, or null when they read euros.
  /// A [rate] of its own replaces the screen's.
  Money? localOf(BuildContext context, MoneySide side, {LocalRate? rate}) =>
      currency == 'EUR'
      ? (rate ?? LocalMoney.rateOf(context))?.estimate(this, side)
      : null;

  /// This amount inside a sentence: the reader's own currency when they have
  /// one, else as it is.
  String textFor(BuildContext context, MoneySide side, {LocalRate? rate}) =>
      (localOf(context, side, rate: rate) ?? this).format(
        Localizations.localeOf(context),
      );
}

/// The platform method that names the phone's own time zone (IANA), which is
/// how the server knows the place, and so the money, of a payment.
const timeZoneChannel = MethodChannel('wassla/time_zone');

/// The phone's IANA time zone, or an empty string, which the server reads as
/// an unknown place: euros.
Future<String> deviceTimeZone() async {
  try {
    return await timeZoneChannel.invokeMethod<String>('current') ?? '';
  } on PlatformException {
    return '';
  } on MissingPluginException {
    return '';
  }
}
