/// Device-level app settings: language, appearance and currency.
///
/// All are stored and apply without a restart; the currency has its own file
/// (`local_currency.dart`). The language follows the
/// device until the person chooses one; the appearance starts light until
/// they choose, as [ThemeModeController] explains.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format/locale_formats.dart';
import '../core/money/local_prices.dart';
import '../core/session/session.dart';
import '../core/session/token_store.dart';
import '../l10n/app_localizations.dart';

/// The languages ShipTrip ships. All three are launch languages, not
/// afterthoughts: French and Arabic are the corridor's own languages and
/// English is the fallback.
const supportedLocales = <Locale>[Locale('en'), Locale('fr'), Locale('ar')];

/// The app's strings plus Flutter's own, with Material formatting dates and
/// numbers the way the rest of the app does (see [LocaleFormats]).
const appLocalizationsDelegates = <LocalizationsDelegate<Object>>[
  L.delegate,
  LocaleFormats.materialDelegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

/// The phone's language, appearance and currency. They belong to the device, not to a
/// member: `main()` creates them once, outside every member's container, so
/// the screens after a sign-out show the same language and theme.
class DeviceSettings {
  /// `null` means "follow the device".
  Locale? locale;

  /// Light until the person chooses; see [ThemeModeController].
  ThemeMode themeMode = ThemeMode.light;

  /// Null until it is guessed or chosen.
  String? currency;

  /// The last exchange rates the server served.
  LocalPrices? localPrices;
}

/// A keystore that never answers must not hold the first frame.
const _storedReadBudget = Duration(seconds: 2);

/// Reads the phone's stored settings into [settings], before the first frame,
/// so a dark screen never starts light and a price never starts in euros.
///
/// A missing, unknown or unreadable value means the default: the language
/// follows the device, the appearance stays light and prices are in euros.
Future<void> loadDeviceSettings(
  DeviceSettings settings,
  TokenStore store,
) async {
  Future<String?> read(Future<String?> Function() value) async {
    try {
      return await value().timeout(_storedReadBudget);
    } on Object {
      return null;
    }
  }

  final language = await read(store.readLocale);
  final appearance = await read(store.readThemeMode);
  final currency = await read(store.readCurrency);
  final prices = await read(store.readLocalPrices);
  settings
    ..locale = supportedLocales
        .where((locale) => locale.languageCode == language)
        .firstOrNull
    ..themeMode =
        ThemeMode.values.where((mode) => mode.name == appearance).firstOrNull ??
        ThemeMode.light
    ..currency = localCurrencyFlags.containsKey(currency) ? currency : null
    ..localPrices = _storedPrices(prices);
}

LocalPrices? _storedPrices(String? json) {
  if (json == null) return null;
  try {
    return LocalPrices.fromJson(jsonDecode(json));
  } on FormatException {
    return null;
  }
}

/// The one [DeviceSettings]. `main()` passes its own into every member's
/// container; a container built without it (a test) has its own.
final deviceSettingsProvider = Provider<DeviceSettings>(
  (ref) => DeviceSettings(),
);

/// `null` means "follow the device".
final localeProvider = NotifierProvider<LocaleController, Locale?>(
  LocaleController.new,
);

class LocaleController extends Notifier<Locale?> {
  DeviceSettings get _settings => ref.read(deviceSettingsProvider);

  @override
  Locale? build() => _settings.locale;

  /// Pass null to go back to following the device.
  void set(Locale? locale) {
    state = _settings.locale = locale;
    unawaited(ref.read(tokenStoreProvider).writeLocale(locale?.languageCode));
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  /// Light, not `system`, until the person chooses.
  ///
  /// ShipTrip is a parchment app. The whole identity — the paper ground, the
  /// grain, the stamps, the ink — is a light-mode design, and the original
  /// build shipped no dark theme at all. Following the device meant that
  /// every user with dark mode switched on opened a dark navy app that looks
  /// nothing like the product, without ever choosing it.
  ///
  /// The dark theme still exists and is still complete; it is now something
  /// a user opts into from Profile → Appearance rather than something the
  /// operating system decides on their behalf.
  @override
  ThemeMode build() => ref.read(deviceSettingsProvider).themeMode;

  /// The screen changes now; the choice is written behind the phone's other
  /// writes, in the order made.
  void set(ThemeMode mode) {
    ref.read(deviceSettingsProvider).themeMode = mode;
    state = mode;
    unawaited(ref.read(tokenStoreProvider).writeThemeMode(mode.name));
  }
}

/// Resolves the locale actually in force, for the code that formats money and
/// dates and cannot ask the widget tree.
///
/// `Localizations.localeOf` is the right answer inside a build method; this is
/// for controllers and repositories, which have no context.
final effectiveLocaleProvider = Provider<Locale>((ref) {
  final chosen = ref.watch(localeProvider);
  if (chosen != null) return chosen;

  // The engine's dispatcher, not WidgetsBinding's: a repository may ask for
  // the locale before the first frame exists (and tests have no binding).
  final device = PlatformDispatcher.instance.locales;
  for (final candidate in device) {
    final match = supportedLocales
        .where((l) => l.languageCode == candidate.languageCode)
        .firstOrNull;
    if (match != null) return match;
  }
  return const Locale('en');
});

/// The language of [effectiveLocaleProvider], for the reads whose place names
/// the server localizes: a change of language re-reads them, a region does not.
final placeLanguageProvider = Provider<String>(
  (ref) => ref.watch(effectiveLocaleProvider).languageCode,
);

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}
