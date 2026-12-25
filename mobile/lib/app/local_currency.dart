/// The reader's own currency: the setting, and the rates it is shown at.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/money/local_prices.dart';
import '../core/session/session.dart';
import 'app_settings.dart';

/// The currency prices are shown in. Guessed once from where the phone is,
/// then only the person changes it: a trip abroad does not.
final currencyProvider = NotifierProvider<CurrencyController, String>(
  CurrencyController.new,
);

class CurrencyController extends Notifier<String> {
  DeviceSettings get _settings => ref.read(deviceSettingsProvider);

  @override
  String build() => _settings.currency ?? 'EUR';

  void set(String currency) {
    state = _settings.currency = currency;
    unawaited(ref.read(tokenStoreProvider).writeCurrency(currency));
  }

  /// Takes the first known place's currency. A place Wassla does not know, or
  /// an answer without rates, says nothing about the person, so it is not kept.
  void guess(LocalPrices prices) {
    if (_settings.currency != null ||
        prices.hereCountry == null ||
        prices.rates.isEmpty) {
      return;
    }
    set(prices.here);
  }
}

/// The server's rates: the ones kept on the phone at once, then today's.
/// Null shows euros alone. Read again when the app comes back an hour later or in
/// another time zone.
final localPricesProvider =
    NotifierProvider<LocalPricesController, LocalPrices?>(
      LocalPricesController.new,
    );

class LocalPricesController extends Notifier<LocalPrices?> {
  DeviceSettings get _settings => ref.read(deviceSettingsProvider);

  LocalPrices? get _kept {
    final kept = _settings.localPrices;
    return kept != null && kept.isFreshAt(DateTime.now()) ? kept : null;
  }

  @override
  LocalPrices? build() => _kept;

  Future<void> refresh() async {
    final timeZone = await deviceTimeZone();
    if (!ref.mounted ||
        (_settings.localPrices?.isCurrentAt(DateTime.now(), timeZone) ??
            false)) {
      return;
    }
    LocalPrices? read;
    try {
      read = LocalPrices.fromJson(
        await ref
            .read(apiClientProvider)
            .getObject(
              '/api/payments/currencies',
              query: {'time_zone': timeZone},
            ),
        readAt: DateTime.now(),
        timeZone: timeZone,
      );
    } on Object {
      // No network: the kept rates serve until they are too old.
    }
    if (!ref.mounted) return;
    if (read != null) {
      _settings.localPrices = read;
      unawaited(
        ref.read(tokenStoreProvider).writeLocalPrices(jsonEncode(read)),
      );
      ref.read(currencyProvider.notifier).guess(read);
    }
    state = _kept;
  }
}

/// The rate prices are shown at, or null for euros alone.
final localRateProvider = Provider<LocalRate?>(
  (ref) => ref.watch(localPricesProvider)?.rates[ref.watch(currencyProvider)],
);
