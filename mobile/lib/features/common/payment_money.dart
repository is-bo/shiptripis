/// What currency a card payment page shows, decided by where the phone is.
///
/// The place decides, not the currency setting:
/// - `here` is a local currency and the person did not choose euros -> local
///   currency hero with euros under it, card-page note, "Pay by card" button;
/// - card pays euros (France, Spain, Algeria, Tunisia, unknown place...) ->
///   euro hero (with "about X" in the person's setting when they chose another
///   currency), plus the Algeria/Tunisia note in DZ/TN, and "Pay €X";
/// - dinar rail chosen -> euros as today.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/local_currency.dart';
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../design/components/money.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

@immutable
class PaymentMoney {
  const PaymentMoney({this.localRate, this.euroPlaceCountry, this.settingRate});

  static const euros = PaymentMoney();

  /// Rate when the card page itself charges this local currency.
  final LocalRate? localRate;

  /// `DZ` or `TN` when the phone is in a country where cards pay euros.
  final String? euroPlaceCountry;

  /// The reader's own setting rate when the card pays euros, to show
  /// "about X" under the euro hero.
  final LocalRate? settingRate;

  bool get isLocal => localRate != null;
  bool get hasNotice => localRate != null || euroPlaceCountry != null;

  /// Resolves what a payment page shows for the currently chosen rail.
  static PaymentMoney of(WidgetRef ref, {required bool byCard}) {
    if (!byCard) return euros;
    final prices = ref.watch(localPricesProvider);
    if (prices == null) return euros;
    final setting = ref.watch(currencyProvider);
    final hereRate = prices.here == 'EUR' ? null : prices.rates[prices.here];
    if (hereRate != null && setting != 'EUR') {
      return PaymentMoney(localRate: hereRate);
    }
    final country = prices.hereCountry;
    return PaymentMoney(
      euroPlaceCountry: country == 'DZ' || country == 'TN' ? country : null,
      settingRate: ref.watch(localRateProvider),
    );
  }

  /// Label for the primary payment button.
  String payButtonLabel(L l, Locale locale, Money? railCharge) => isLocal
      ? l.paymentPayByCard
      : railCharge == null
      ? l.actionContinue
      : l.paymentPayAction(railCharge.format(locale));

  @override
  bool operator ==(Object other) =>
      other is PaymentMoney &&
      other.localRate == localRate &&
      other.euroPlaceCountry == euroPlaceCountry &&
      other.settingRate == settingRate;

  @override
  int get hashCode => Object.hash(localRate, euroPlaceCountry, settingRate);
}

/// Puts [mode] and its [LocalMoney] rate above a payment page's summary.
class PaymentMoneyScope extends StatelessWidget {
  const PaymentMoneyScope({required this.mode, required this.child, super.key});

  final PaymentMoney mode;
  final Widget child;

  static PaymentMoney? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_PaymentMoneyInherited>()
      ?.mode;

  @override
  Widget build(BuildContext context) => _PaymentMoneyInherited(
    mode: mode,
    child: LocalMoney(rate: mode.localRate, child: child),
  );
}

class _PaymentMoneyInherited extends InheritedWidget {
  const _PaymentMoneyInherited({required this.mode, required super.child});

  final PaymentMoney mode;

  @override
  bool updateShouldNotify(_PaymentMoneyInherited oldWidget) =>
      mode != oldWidget.mode;
}

/// The payment page's hero, driven by [PaymentMoneyScope].
class PaymentAmountHero extends StatelessWidget {
  const PaymentAmountHero({
    required this.amount,
    required this.label,
    this.caption,
    super.key,
  });

  final Money amount;
  final String label;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final mode = PaymentMoneyScope.maybeOf(context);
    if (mode == null || mode.isLocal) {
      return MoneyHero(
        amount: amount,
        label: label,
        side: MoneySide.pays,
        caption: caption,
      );
    }
    final settingRate = mode.settingRate;
    return MoneyHero.exact(
      amount: amount,
      label: label,
      subline: settingRate == null || amount.currency != 'EUR'
          ? null
          : L
                .of(context)
                .moneyAbout(
                  settingRate
                      .estimate(amount, MoneySide.pays)
                      .format(Localizations.localeOf(context)),
                ),
      caption: caption,
    );
  }
}

/// The payment-currency line or Algeria/Tunisia notice, when one applies.
class PaymentMoneyNotice extends StatelessWidget {
  const PaymentMoneyNotice({required this.mode, super.key});

  final PaymentMoney mode;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (mode.localRate case final rate?) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.md),
        child: HintLine(
          text: l.paymentCardExactAmount(l.currencyWord(rate.currency)),
        ),
      );
    }
    if (mode.euroPlaceCountry case final country?) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.md),
        child: InfoNotice(
          title: l.paymentPlaceNowTitle(country),
          message: l.paymentPlaceEurosBody(country),
          icon: Icons.info_outline_rounded,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
