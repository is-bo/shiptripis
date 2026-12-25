/// Prices in the reader's own currency: the estimate, the setting, and what
/// the phone keeps.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/local_currency.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/money/local_prices.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/domain/payment.dart';
import 'package:shiptrip/features/profile/currency_screen.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';

const _path = '/api/payments/currencies';

const _aed = {
  'code': 'AED',
  'pay_rate_micros': 4000100,
  'earn_rate_micros': 3930000,
  'step_minor': 100,
};
const _usd = {
  'code': 'USD',
  'pay_rate_micros': 1091000,
  'earn_rate_micros': 1050000,
  'step_minor': 1,
};

Map<String, Object?> _answer({
  String here = 'AED',
  String? country = 'AE',
  List<Object?> currencies = const [_aed, _usd],
}) => {'here': here, 'here_country': country, 'currencies': currencies};

LocalRate _rate(Map<String, Object> json) => LocalRate.fromJson(json)!;

void phoneIn(String zone) => TestWidgetsFlutterBinding
    .instance
    .defaultBinaryMessenger
    .setMockMethodCallHandler(timeZoneChannel, (_) async => zone);

void main() {
  setUpAll(LocaleFormats.ensureInitialized);

  group('an estimate', () {
    test('rounds up for the payer and down for the earner', () {
      final euros = Money.eurCents(3355);
      // 134.20 and 131.85 dirhams, in whole dirhams.
      expect(
        _rate(_aed).estimate(euros, MoneySide.pays),
        Money.minor(13500, 'AED', 2),
      );
      expect(
        _rate(_aed).estimate(euros, MoneySide.earns),
        Money.minor(13100, 'AED', 2),
      );
      // Dollars keep their cents.
      expect(
        _rate(_usd).estimate(Money.eurCents(3630), MoneySide.pays),
        Money.minor(3961, 'USD', 2),
      );
      expect(
        _rate(_usd).estimate(Money.eurCents(3630), MoneySide.earns),
        Money.minor(3811, 'USD', 2),
      );
      expect(_rate(_aed).estimate(Money.zeroEur, MoneySide.pays).isZero, true);
    });

    test('reads as the server writes it, in three languages', () {
      final aed = Money.minor(13641, 'AED', 2);
      expect(aed.format(const Locale('en')), '136.41\u00a0AED');
      expect(aed.format(const Locale('fr')), '136,41\u00a0AED');
      expect(aed.format(const Locale('ar')), '\u2066136,41\u00a0AED\u2069');
      expect(
        Money.minor(13500, 'AED', 2).format(const Locale('en')),
        '135\u00a0AED',
      );
      String en(String currency) =>
          Money.minor(3960, currency, 2).format(const Locale('en'));
      expect(en('USD'), r'$39.60');
      expect(en('GBP'), '£39.60');
      expect(en('CAD'), r'CA$39.60');
      expect(en('EUR'), '€39.60');
      expect(
        Money.minor(3960, 'USD', 2).format(const Locale('fr')),
        '39,60\u00a0\$',
      );
    });
  });

  group('what a card paid', () {
    test('gives back the exact charge, whatever the amount', () {
      for (final (cents, charged) in [
        (3125, 13641),
        (1, 5),
        (3, 14),
        (99999, 5233947),
        (437, 377),
      ]) {
        final rate = LocalRate.paid({
          'amount_minor': charged,
          'currency': 'AED',
          'amount_eur_cents': cents,
        })!;
        expect(
          rate.estimate(Money.eurCents(cents), MoneySide.pays),
          Money.minor(charged, 'AED', 2),
        );
      }
    });

    test('is nothing without a local charge', () {
      for (final json in [
        null,
        {'amount_minor': 100, 'currency': 'XXX', 'amount_eur_cents': 100},
        {'amount_minor': 100, 'currency': 'AED', 'amount_eur_cents': 0},
      ]) {
        expect(LocalRate.paid(json), isNull);
      }
    });
  });

  group("the server's answer", () {
    test('drops a currency it cannot read and keeps the others', () {
      final prices = LocalPrices.fromJson(
        _answer(
          currencies: [
            _usd,
            {..._aed, 'pay_rate_micros': 0},
            {..._aed, 'code': 'JPY'},
            'x',
            null,
          ],
        ),
        readAt: DateTime(2027),
      )!;
      expect(prices.rates.keys, ['USD']);
      // The place's own currency has no rate, so payments read in euros.
      expect(prices.here, 'EUR');
    });

    test('survives being kept on the phone, and grows old after 3 days', () {
      final at = DateTime.utc(2027, 1, 1);
      final kept = LocalPrices.fromJson(
        jsonDecode(jsonEncode(LocalPrices.fromJson(_answer(), readAt: at))),
      )!;
      expect(kept.here, 'AED');
      expect(kept.hereCountry, 'AE');
      expect(kept.rates['AED']!.payRateMicros, 4000100);
      expect(kept.isFreshAt(at.add(const Duration(days: 2))), true);
      expect(kept.isFreshAt(at.add(const Duration(days: 3))), false);
      expect(kept.isFreshAt(at.subtract(const Duration(days: 1))), false);
    });

    test('that is no answer is none', () {
      expect(LocalPrices.fromJson('x', readAt: DateTime(2027)), isNull);
      expect(LocalPrices.fromJson({}, readAt: DateTime(2027)), isNull);
      expect(LocalPrices.fromJson(_answer()), isNull);
    });
  });

  group('the setting', () {
    late FakeTokenStore tokens;
    late DeviceSettings settings;

    ProviderContainer open(FakeBackend backend) {
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          tokenStoreProvider.overrideWithValue(tokens),
          deviceSettingsProvider.overrideWithValue(settings),
          sessionCoreProvider.overrideWithValue(
            coreFor(backend, signedIn: false),
          ),
          fakeApiClient(backend),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      tokens = FakeTokenStore();
      settings = DeviceSettings();
    });

    test('is guessed once, then a trip does not change it', () async {
      final backend = FakeBackend()
        ..on('GET', _path, FakeResponse(200, _answer()));
      final container = open(backend);
      expect(container.read(currencyProvider), 'EUR');
      expect(container.read(localRateProvider), isNull);

      await container.read(localPricesProvider.notifier).refresh();
      expect(container.read(currencyProvider), 'AED');
      expect(container.read(localRateProvider)!.currency, 'AED');
      await pumpEventQueue();
      expect(await tokens.readCurrency(), 'AED');

      backend.on(
        'GET',
        _path,
        FakeResponse(200, _answer(here: 'EUR', country: 'DZ')),
      );
      phoneIn('Africa/Algiers');
      await container.read(localPricesProvider.notifier).refresh();
      expect(container.read(currencyProvider), 'AED');
      expect(container.read(localPricesProvider)!.here, 'EUR');

      // The next launch opens on it, before any answer.
      final next = DeviceSettings();
      await loadDeviceSettings(next, tokens);
      expect(next.currency, 'AED');
      expect(next.localPrices!.rates.keys, ['AED', 'USD']);
    });

    test(
      'an unknown place or an answer without rates guesses nothing',
      () async {
        final backend = FakeBackend()
          ..on(
            'GET',
            _path,
            FakeResponse(200, _answer(here: 'EUR', country: null)),
          );
        final container = open(backend);
        await container.read(localPricesProvider.notifier).refresh();
        expect(await tokens.readCurrency(), isNull);

        backend.on(
          'GET',
          _path,
          FakeResponse(200, _answer(here: 'EUR', currencies: const [])),
        );
        phoneIn('Asia/Dubai');
        await container.read(localPricesProvider.notifier).refresh();
        expect(await tokens.readCurrency(), isNull);
      },
    );

    test(
      'the server is asked again after an hour or in another zone',
      () async {
        final backend = FakeBackend()
          ..on('GET', _path, FakeResponse(200, _answer()));
        final container = open(backend);
        final prices = container.read(localPricesProvider.notifier);
        await prices.refresh();
        await prices.refresh();
        expect(backend.to('GET', _path), hasLength(1));

        phoneIn('Asia/Dubai');
        await prices.refresh();
        expect(backend.to('GET', _path), hasLength(2));
        expect(backend.lastTo('GET', _path)!.query['time_zone'], 'Asia/Dubai');

        settings.localPrices = LocalPrices.fromJson(
          _answer(),
          readAt: DateTime.now().subtract(const Duration(minutes: 61)),
          timeZone: 'Asia/Dubai',
        );
        await prices.refresh();
        expect(backend.to('GET', _path), hasLength(3));
      },
    );

    test('with no network the kept rates serve until they are old', () async {
      settings
        ..currency = 'AED'
        ..localPrices = LocalPrices.fromJson(
          _answer(),
          readAt: DateTime.now().subtract(const Duration(days: 1)),
        );
      final container = open(
        FakeBackend()..on('GET', _path, const FakeResponse(503)),
      );
      await container.read(localPricesProvider.notifier).refresh();
      expect(container.read(localRateProvider)!.currency, 'AED');

      settings.localPrices = LocalPrices.fromJson(
        _answer(),
        readAt: DateTime.now().subtract(const Duration(days: 4)),
      );
      await container.read(localPricesProvider.notifier).refresh();
      expect(container.read(localRateProvider), isNull);
    });

    test('a stored value nobody can read is the default', () async {
      await tokens.writeCurrency('JPY');
      await tokens.writeLocalPrices('{');
      await loadDeviceSettings(settings, tokens);
      expect(settings.currency, isNull);
      expect(settings.localPrices, isNull);
    });

    testWidgets('the phone names its time zone to the server', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        timeZoneChannel,
        (call) async => call.method == 'current' ? 'Asia/Dubai' : null,
      );
      expect(await deviceTimeZone(), 'Asia/Dubai');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        timeZoneChannel,
        (_) async => throw PlatformException(code: 'x'),
      );
      expect(await deviceTimeZone(), '');
    });

    for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
      testWidgets('every currency can be chosen ($locale)', (tester) async {
        final container = open(FakeBackend());
        await pumpApp(
          tester,
          const CurrencyScreen(),
          device: const DeviceProfile(name: '360', size: Size(360, 640)),
          locale: locale,
          container: container,
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        // The code of the chosen one gives way to its tick.
        expect(find.text('EUR'), findsNothing);
        await tester.ensureVisible(find.text('CNY'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('CNY'));
        await tester.pumpAndSettle();
        expect(container.read(currencyProvider), 'CNY');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('a card payment', () {
    test('names the place and the choice of euros, never an amount', () async {
      final backend = FakeBackend()
        ..on(
          'POST',
          '/api/payments/orders/ord_1/checkout',
          const FakeResponse(200, <String, Object>{}),
        )
        ..on(
          'POST',
          '/api/payments/guest/tok/checkout',
          const FakeResponse(200, <String, Object>{}),
        );
      final container = containerFor(backend);
      addTearDown(container.dispose);
      final payments = container.read(paymentRepositoryProvider);
      phoneIn('Asia/Dubai');
      await payments.checkout(
        reference: 'ord_1',
        provider: PaymentProviderId.stripe,
        payInEuros: false,
      );
      await payments.guestCheckout(
        token: 'tok',
        provider: PaymentProviderId.stripe,
        payInEuros: true,
      );
      expect(
        backend.lastTo('POST', '/api/payments/orders/ord_1/checkout')!.body,
        {
          'provider': 'stripe',
          'time_zone': 'Asia/Dubai',
          'pay_in_euros': false,
        },
      );
      expect(backend.lastTo('POST', '/api/payments/guest/tok/checkout')!.body, {
        'provider': 'stripe',
        'time_zone': 'Asia/Dubai',
        'pay_in_euros': true,
        'accept_terms': true,
      });
    });

    test('what the card was charged is read as the server says it', () {
      const charged = {'amount_minor': 13641, 'currency': 'AED'};
      final aed = Money.minor(13641, 'AED', 2);
      expect(PaymentAttempt.fromJson({'charged': charged}).charged, aed);
      expect(PaymentRefund.fromJson({'charged': charged}).charged, aed);
      expect(PaymentSettlement.fromJson({'charged': charged}).charged, aed);
      expect(PaymentAttempt.fromJson({'charged': null}).charged, isNull);
    });
  });

  testWidgets(
    'a price reads in the own currency, dinars and euros as they are',
    (tester) async {
      late BuildContext context;
      Future<void> pump(LocalRate? rate) => pumpApp(
        tester,
        LocalMoney(
          rate: rate,
          child: Builder(
            builder: (inner) {
              context = inner;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final euros = Money.eurCents(3355);
      await pump(_rate(_aed));
      expect(euros.textFor(context, MoneySide.pays), '135\u00a0AED');
      expect(euros.textFor(context, MoneySide.earns), '131\u00a0AED');
      expect(
        Money.minor(40500, 'DZD', 0).localOf(context, MoneySide.pays),
        isNull,
      );
      await pump(null);
      expect(euros.textFor(context, MoneySide.pays), '€33.55');
      expect(euros.localOf(context, MoneySide.pays), isNull);
    },
  );
}
