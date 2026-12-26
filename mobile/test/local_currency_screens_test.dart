/// Local currency across every app screen family.
///
/// Covers:
/// - Money components and screen-reader semantics ("about" local, then euros).
/// - Payment pages (sender posting, deal balance, guest) in the three places:
///   local currency (Dubai), Algeria/Tunisia (euros + notice), euro/chosen-EUR
///   (as today), plus Chargily dinars (as today).
/// - Paid results and refunds with exact `charged`, and guest privacy (a guest
///   payment never reveals a currency or shows an estimate to the owner).
/// - Traveler money: manual EUR (UAE), Stripe non-EUR (UK), euro account, and
///   dinar payouts.
/// - Every screen family (discovery, requests, boost, offers, deals, cancel,
///   refusal, disputes, journeys, guest sheet, onboarding) with a 4.0 AED rate
///   for sender and traveler in English, French and Arabic at 360 px with no
///   overflow.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/money/local_prices.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/payment.dart';
import 'package:shiptrip/domain/public_discovery.dart';
import 'package:shiptrip/features/common/payment_result.dart';
import 'package:shiptrip/features/deals/arrived_page.dart';
import 'package:shiptrip/features/deals/cancel_screen.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/parcel_refused_screen.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/deals/schedule_change_answer_screen.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';
import 'package:shiptrip/features/disputes/dispute_detail_screen.dart';
import 'package:shiptrip/features/guest/guest_pay_screen.dart';
import 'package:shiptrip/features/guest/guest_payment_sheet.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/journeys/trip_details_page.dart';
import 'package:shiptrip/features/journeys/trip_requests_page.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/onboarding/benefits_screen.dart';
import 'package:shiptrip/features/profile/payout_detail_screen.dart';
import 'package:shiptrip/features/profile/payouts_screen.dart';
import 'package:shiptrip/features/requests/boost_screen.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'phase8fh6b_payout_screens_test.dart'
    show payoutMethodsFixture, payoutMobileFixture;
import 'support/fake_api.dart';
import 'support/harness.dart';

const _locales = [Locale('en'), Locale('fr'), Locale('ar')];
const _phone360 = DeviceProfile(name: '360', size: Size(360, 760));

const _aed4 = LocalRate(
  currency: 'AED',
  payRateMicros: 4000000,
  earnRateMicros: 4000000,
  stepMinor: 100,
);

const _gbp = LocalRate(
  currency: 'GBP',
  payRateMicros: 860000,
  earnRateMicros: 820000,
  stepMinor: 1,
);

const _usd = LocalRate(
  currency: 'USD',
  payRateMicros: 1100000,
  earnRateMicros: 1050000,
  stepMinor: 1,
);

LocalPrices _prices({
  String here = 'AED',
  String? hereCountry = 'AE',
  Map<String, LocalRate> rates = const {'AED': _aed4, 'GBP': _gbp, 'USD': _usd},
}) => LocalPrices(
  here: here,
  hereCountry: hereCountry,
  rates: rates,
  timeZone: '',
  readAt: DateTime.now(),
);

ProviderContainer _localContainer(
  FakeBackend backend, {
  String currency = 'AED',
  String here = 'AED',
  String? hereCountry = 'AE',
  bool withPrices = true,
  Map<String, LocalRate> rates = const {'AED': _aed4, 'GBP': _gbp, 'USD': _usd},
}) {
  final settings = DeviceSettings()
    ..currency = currency
    ..localPrices = withPrices
        ? _prices(here: here, hereCountry: hereCountry, rates: rates)
        : null;
  final store = FakeTokenStore();
  return ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      deviceSettingsProvider.overrideWithValue(settings),
      tokenStoreProvider.overrideWithValue(store),
      sessionCoreProvider.overrideWithValue(backend.session),
      fakeApiClient(backend),
    ],
  );
}

String _fmt(Money amount, Locale locale) => amount.format(locale);
Money _aed(int whole) => Money.minor(whole * 100, 'AED', 2);

Map<String, dynamic> _place(int id, String name, String country) => {
  'id': id,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'iata_code': null,
  'country_code': country,
  'parent_name': null,
  'matching_locality_id': id,
  'matching_locality_name': name,
};

Map<String, dynamic> _requestJson({
  int id = 77,
  String status = 'awaiting_deposit',
  int declaredCents = 15000,
  bool isBoosted = false,
}) => {
  'id': id,
  'sender_id': 42,
  'target_traveler_id': null,
  'kind': 'delivery',
  'status': status,
  'schema_version': 3,
  'title': 'Medicine',
  'description': 'Box of medicine.',
  'category': 'medicine',
  'fragile': false,
  'handling_notes': '',
  'actual_weight_kg': '0.50',
  'declared_value_eur_cents': declaredCents,
  'is_boosted': isBoosted,
  'ready_window_start': '2026-12-26T09:00:00Z',
  'ready_window_end': '2026-12-27T16:00:00Z',
  'deadline_at': '2026-12-28T18:00:00Z',
  'media': <Object>[],
  'item_photo_media_id': null,
  'pickup_location': null,
  'delivery_location': null,
  'pickup_place': _place(11, 'Dubai', 'AE'),
  'delivery_place': _place(22, 'Paris', 'FR'),
  'products': [
    {
      'category_key': 'medicine',
      'category_label_en': 'Medicine',
      'category_label_fr': 'Médicaments',
      'category_label_ar': 'أدوية',
      'quantity': 1,
      'total_weight_kg': '0.50',
      'total_value_eur_cents': declaredCents,
    },
  ],
};

Map<String, dynamic> _orderJson({
  String reference = 'ord_local_1',
  String purpose = 'posting_deposit',
  String status = 'pending',
  int amount = 3355,
  int paid = 0,
  int outstanding = 3355,
  int refunded = 0,
  int? dealId,
  int? requestId = 77,
  String? lastPaidBy,
  Map<String, dynamic>? charged,
  List<Map<String, dynamic>>? refunds,
  bool withChargily = false,
}) => {
  'public_reference': reference,
  'purpose': purpose,
  'status': status,
  'currency': 'EUR',
  'amount_eur_cents': amount,
  'deposit_credit_eur_cents': 0,
  'paid_eur_cents': paid,
  'refunded_eur_cents': refunded,
  'outstanding_eur_cents': outstanding,
  'deal_id': dealId,
  'delivery_request_id': requestId,
  'paid_at': status == 'paid' ? '2026-12-25T10:00:00Z' : null,
  'checkout_state': 'ready',
  'attempts': [
    if (paid > 0)
      {
        'id': 1,
        'provider': 'stripe',
        'status': 'succeeded',
        'amount_eur_cents': paid,
        'payment_currency': 'EUR',
        'is_guest_payment': lastPaidBy == 'guest',
        'failure_code': '',
        'charged': lastPaidBy == 'guest' ? null : charged,
        'created_at': '2026-12-25T09:55:00Z',
      },
  ],
  'refunds': refunds ?? const <Object>[],
  'providers': status == 'pending'
      ? [
          {
            'provider': 'stripe',
            'available': true,
            'settlement_currency': 'EUR',
            'supports_guest_payment': true,
            'unavailable_reason': '',
            'settlement_amount_minor': outstanding,
            'settlement_amount_exponent': 2,
          },
          if (withChargily)
            {
              'provider': 'chargily',
              'available': true,
              'settlement_currency': 'DZD',
              'supports_guest_payment': false,
              'unavailable_reason': '',
              'settlement_amount_minor': 5033,
              'settlement_amount_exponent': 0,
              'canonical_amount_eur_cents': outstanding,
              'eur_dzd_rate': '150.000000',
            },
        ]
      : const <Object>[],
  'settlement': {
    'is_settled': status == 'paid',
    'purpose': purpose,
    'currency': 'EUR',
    'amount_eur_cents': amount,
    'paid_eur_cents': paid,
    'deposit_credited_eur_cents': 0,
    'remaining_eur_cents': outstanding,
    'refunded_eur_cents': refunded,
    'deal_id': dealId,
    'delivery_request_id': requestId,
    'paid_by': paid > 0 ? (lastPaidBy ?? 'self') : null,
    'last_payment_eur_cents': paid > 0 ? paid : null,
    'last_paid_by': paid > 0 ? (lastPaidBy ?? 'self') : null,
    'charged': lastPaidBy == 'guest' ? null : charged,
    'next_step': status == 'paid' ? 'await_offers' : 'pay_posting_deposit',
    'paid_at': status == 'paid' ? '2026-12-25T10:00:00Z' : null,
  },
};

FakeBackend _postingBackend(
  Map<String, dynamic> order, {
  String requestStatus = 'awaiting_deposit',
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on(
    'GET',
    '/api/parcels/77',
    FakeResponse(200, _requestJson(status: requestStatus)),
  )
  ..on(
    'GET',
    '/api/parcels/77/posting-deposit',
    FakeResponse(200, {
      'request_status': requestStatus,
      'order': order,
      'price': {
        'currency': 'EUR',
        'economics': {'sender_total_minor': order['amount_eur_cents']},
        'pricing_version': 'v1',
      },
    }),
  )
  ..on(
    'GET',
    '/api/payments/orders/${order['public_reference']}',
    FakeResponse(200, order),
  )
  ..on(
    'GET',
    '/api/payments/orders/${order['public_reference']}/guest-link',
    const FakeResponse(200, {'state': 'none', 'can_create': true}),
  );

Map<String, dynamic> _dealRichJson({
  int id = 7,
  int senderId = 42,
  int travelerId = 99,
  String status = 'funded',
  int senderTotal = 3355,
  int travelerTotal = 2750,
  Map<String, dynamic>? payoutSummary,
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'delivery_request_id': 77,
  'match_id': 55,
  'status': status,
  'activity_state': 'active',
  'is_legacy': false,
  'recipient': recipientFixture(),
  'funded_at': '2026-12-25T08:00:00Z',
  'delivery_confirmed_at': status == 'delivered'
      ? '2026-12-26T14:00:00Z'
      : null,
  'leg_allocations': <Object>[],
  'parcel': {
    'title': 'Medicine',
    'category': 'medicine',
    'actual_weight_kg': '0.50',
  },
  'counterparty': {'id': senderId == 42 ? 99 : 42, 'name': 'Nadia'},
  'route': {
    'legs': [
      {
        'leg_id': 1,
        'position': 0,
        'mode': 'flight',
        'carries_parcel': true,
        'origin': {
          'name': 'Dubai',
          'display_label': 'Dubai',
          'country_code': 'AE',
        },
        'destination': {
          'name': 'Paris',
          'display_label': 'Paris',
          'country_code': 'FR',
        },
      },
    ],
  },
  'terms': {
    'currency': 'EUR',
    if (senderId == 42) ...{
      'sender_total_minor': senderTotal,
      'sender_total_with_boost_eur_cents': senderTotal,
    } else ...{
      'traveler_reward_minor': travelerTotal,
      'traveler_total_minor': travelerTotal,
    },
  },
  'payout_summary': ?payoutSummary,
};

void main() {
  setUpAll(LocaleFormats.ensureInitialized);

  group('money components and semantics', () {
    for (final locale in _locales) {
      testWidgets('read "about" local then euros in $locale', (tester) async {
        final l = lookupL(locale);
        final semantics = tester.ensureSemantics();
        try {
          final euros = Money.eurCents(3355);
          await pumpApp(
            tester,
            Scaffold(
              body: Column(
                children: [
                  MoneyText(
                    euros,
                    side: MoneySide.pays,
                    showEuros: true,
                    semanticPrefix: l.moneyYouPay,
                  ),
                  MoneyHero(
                    amount: Money.eurCents(2750),
                    label: l.earningsOnTheWay,
                    side: MoneySide.earns,
                  ),
                  MoneyBreakdown(
                    side: MoneySide.pays,
                    lines: [
                      MoneyLine.total(label: l.moneyYouPay, amount: euros),
                    ],
                  ),
                  MoneyText.exact(Money.eurCents(15000)),
                ],
              ),
            ),
            device: _phone360,
            locale: locale,
            container: _localContainer(FakeBackend()),
          );
          await tester.pumpAndSettle();

          final aed135 = _fmt(_aed(135), locale);
          final eur3355 = _fmt(euros, locale);
          final aed110 = _fmt(_aed(110), locale);
          final eur2750 = _fmt(Money.eurCents(2750), locale);

          expect(find.text(aed135), findsNWidgets(2));
          expect(find.text(eur3355), findsNWidgets(2));
          expect(find.text(aed110), findsOneWidget);
          expect(find.text(eur2750), findsOneWidget);
          // Declared/inEuros stays in euros.
          expect(
            find.text(_fmt(Money.eurCents(15000), locale)),
            findsOneWidget,
          );
          expect(find.text(_fmt(_aed(600), locale)), findsNothing);

          expect(
            find.bySemanticsLabel(
              '${l.moneyYouPay} ${l.a11yMoneyEstimate(aed135, eur3355)}',
            ),
            findsNWidgets(2),
          );
          expect(
            find.bySemanticsLabel(
              '${l.earningsOnTheWay} ${l.a11yMoneyEstimate(aed110, eur2750)}',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      });
    }
  });

  group('payment page in the three places (sender and guest)', () {
    for (final locale in _locales) {
      testWidgets('Dubai (local currency) on posting payment in $locale', (
        tester,
      ) async {
        final l = lookupL(locale);
        final backend = _postingBackend(_orderJson());
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          device: _phone360,
          locale: locale,
          container: _localContainer(
            backend,
            currency: 'USD', // Place (AED) decides, not setting (USD).
            here: 'AED',
            hereCountry: 'AE',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(_fmt(_aed(135), locale)), findsOneWidget);
        expect(find.text(_fmt(Money.eurCents(3355), locale)), findsOneWidget);
        expect(
          find.text(l.paymentCardExactAmount(l.currencyWord('AED'))),
          findsOneWidget,
        );
        expect(find.text(l.paymentPayByCard), findsOneWidget);
        expect(
          find.text(l.paymentPayAction(_fmt(Money.eurCents(3355), locale))),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'Algeria and Tunisia show euro hero, about AED, and note ($locale)',
        (tester) async {
          final l = lookupL(locale);
          for (final country in const ['DZ', 'TN']) {
            final backend = _postingBackend(_orderJson());
            await pumpApp(
              tester,
              const PostingPaymentScreen(requestId: 77),
              device: _phone360,
              locale: locale,
              container: _localContainer(
                backend,
                currency: 'AED',
                here: 'EUR',
                hereCountry: country,
              ),
            );
            await tester.pumpAndSettle();

            final eur = _fmt(Money.eurCents(3355), locale);
            expect(find.text(eur), findsOneWidget);
            expect(
              find.text(l.moneyAbout(_fmt(_aed(135), locale))),
              findsOneWidget,
            );
            expect(find.text(l.paymentPlaceNowTitle(country)), findsOneWidget);
            expect(find.text(l.paymentPlaceEurosBody(country)), findsOneWidget);
            expect(find.text(l.paymentPayAction(eur)), findsOneWidget);
            expect(find.text(l.paymentPayByCard), findsNothing);
            expect(tester.takeException(), isNull);
          }
        },
      );

      testWidgets('Paris or chosen EUR stays in euros as today ($locale)', (
        tester,
      ) async {
        final l = lookupL(locale);
        final eur = _fmt(Money.eurCents(3355), locale);

        // In Paris with AED setting: card pays euros, hero shows "about 135 AED".
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          device: _phone360,
          locale: locale,
          container: _localContainer(
            _postingBackend(_orderJson()),
            currency: 'AED',
            here: 'EUR',
            hereCountry: 'FR',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(eur), findsOneWidget);
        expect(
          find.text(l.moneyAbout(_fmt(_aed(135), locale))),
          findsOneWidget,
        );
        expect(find.text(l.paymentPayAction(eur)), findsOneWidget);
        expect(find.text(l.paymentPayByCard), findsNothing);
        expect(tester.takeException(), isNull);

        // In Dubai with EUR chosen: stays in euros as today.
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          device: _phone360,
          locale: locale,
          container: _localContainer(
            _postingBackend(_orderJson()),
            currency: 'EUR',
            here: 'AED',
            hereCountry: 'AE',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(eur), findsOneWidget);
        expect(find.text(_fmt(_aed(135), locale)), findsNothing);
        expect(find.text(l.paymentPayAction(eur)), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('choosing Chargily dinars switches back to EUR/DZD as today', (
      tester,
    ) async {
      final l = lookupL(const Locale('en'));
      final backend = _postingBackend(_orderJson(withChargily: true));
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        device: _phone360,
        container: _localContainer(
          backend,
          currency: 'AED',
          here: 'AED',
          hereCountry: 'AE',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l.paymentPayByCard), findsOneWidget);

      await tester.ensureVisible(find.text(l.paymentProviderChargily));
      await tester.tap(find.text(l.paymentProviderChargily));
      await tester.pumpAndSettle();

      expect(find.text(l.paymentPayByCard), findsNothing);
      expect(find.text('135\u00a0AED'), findsNothing);
      expect(find.textContaining('1 EUR = 150.000000 DZD'), findsOneWidget);
      expect(
        find.text(
          l.paymentPayAction(
            _fmt(Money.minor(5033, 'DZD', 0), const Locale('en')),
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    for (final locale in _locales) {
      testWidgets(
        'GuestPayScreen follows place in Dubai, Algeria and Paris ($locale)',
        (tester) async {
          final l = lookupL(locale);
          FakeBackend guestBackend() => FakeBackend()
            ..on(
              'GET',
              '/pay/guest/tok',
              const FakeResponse(200, {
                'amount_eur_cents': 3355,
                'currency': 'EUR',
                'description': 'For a Wassla delivery',
                'purpose': 'posting_deposit',
                'expires_at': '2099-01-01T00:00:00Z',
                'checkout_state': 'ready',
                'providers': [
                  {
                    'provider': 'stripe',
                    'available': true,
                    'settlement_currency': 'EUR',
                    'supports_guest_payment': true,
                    'unavailable_reason': '',
                    'settlement_amount_minor': 3355,
                    'settlement_amount_exponent': 2,
                  },
                ],
              }),
            );

          // Dubai
          await pumpApp(
            tester,
            const GuestPayScreen(token: 'tok'),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              guestBackend(),
              currency: 'AED',
              here: 'AED',
              hereCountry: 'AE',
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(_fmt(_aed(135), locale)), findsWidgets);
          expect(find.text(_fmt(Money.eurCents(3355), locale)), findsOneWidget);
          expect(find.text(l.paymentPayByCard), findsOneWidget);
          final exactLine = find.text(
            l.paymentCardExactAmount(l.currencyWord('AED')),
          );
          await tester.scrollUntilVisible(
            exactLine,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(exactLine, findsOneWidget);
          expect(tester.takeException(), isNull);

          // Algeria
          await pumpApp(
            tester,
            const GuestPayScreen(token: 'tok'),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              guestBackend(),
              currency: 'AED',
              here: 'EUR',
              hereCountry: 'DZ',
            ),
          );
          await tester.pumpAndSettle();
          final eur = _fmt(Money.eurCents(3355), locale);
          expect(
            find.text(l.moneyAbout(_fmt(_aed(135), locale))),
            findsOneWidget,
          );
          final dzTitle = find.text(l.paymentPlaceNowTitle('DZ'));
          await tester.scrollUntilVisible(
            dzTitle,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(dzTitle, findsOneWidget);
          expect(find.text(l.paymentPayAction(eur)), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Paris
          await pumpApp(
            tester,
            const GuestPayScreen(token: 'tok'),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              guestBackend(),
              currency: 'AED',
              here: 'EUR',
              hereCountry: 'FR',
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(_fmt(_aed(135), locale)), findsNothing);
          expect(find.text(l.paymentPayAction(eur)), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('paid result with charged, refunds, and guest privacy', () {
    const exactCharged = {'amount_minor': 13641, 'currency': 'AED'};
    final chargedMoney = Money.minor(13641, 'AED', 2);

    for (final locale in _locales) {
      testWidgets(
        'paid result shows exact charged big, euros under it, and refund row ($locale)',
        (tester) async {
          final l = lookupL(locale);
          final order = _orderJson(
            status: 'paid',
            paid: 3355,
            outstanding: 0,
            charged: exactCharged,
          );
          final backend = _postingBackend(order, requestStatus: 'open')
            ..on(
              'GET',
              '/api/me/usual-routes',
              const FakeResponse(200, <Object>[]),
            )
            ..on('GET', '/api/alerts', const FakeResponse(200, <Object>[]));
          await pumpApp(
            tester,
            const PostingPaymentScreen(requestId: 77),
            device: _phone360,
            locale: locale,
            container: _localContainer(backend),
          );
          await tester.pumpAndSettle();

          final chargedText = _fmt(chargedMoney, locale);
          final eurText = _fmt(Money.eurCents(3355), locale);
          expect(find.text(chargedText), findsOneWidget);
          expect(find.text(eurText), findsOneWidget);
          // Never the estimate (135 AED).
          expect(find.text(_fmt(_aed(135), locale)), findsNothing);
          expect(find.text(l.payResultFullRefundTitle), findsOneWidget);
          expect(
            find.text(l.payResultFullRefundBody(chargedText)),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // Also check PaymentResultView directly (used by deal balance & pending publish).
          final parsed = PaymentOrder.fromJson(order);
          await pumpApp(
            tester,
            Scaffold(
              body: SingleChildScrollView(
                child: PaymentResultView(
                  content: settledPaymentResult(
                    l: l,
                    locale: locale,
                    order: parsed,
                    justPaid: true,
                  ),
                ),
              ),
            ),
            device: _phone360,
            locale: locale,
            container: _localContainer(FakeBackend()),
          );
          await tester.pumpAndSettle();
          expect(find.text(chargedText), findsOneWidget);
          expect(find.text(eurText), findsOneWidget);
          expect(find.text(l.payResultFullRefundTitle), findsOneWidget);
          expect(
            find.text(l.payResultFullRefundBody(chargedText)),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'a guest payment never shows a currency or estimate to the owner',
      (tester) async {
        final l = lookupL(const Locale('en'));
        // Even if a guest paid in AED (server strips `charged` for guest),
        // the owner with an AED rate sees only canonical euros.
        final guestOrder = _orderJson(
          purpose: 'deal_balance',
          status: 'paid',
          paid: 3355,
          outstanding: 0,
          dealId: 7,
          requestId: 77,
          lastPaidBy: 'guest',
          charged: exactCharged,
        );
        // Also simulate a defensive case where a guest payload mistakenly had charged.
        (guestOrder['settlement'] as Map<String, dynamic>)['charged'] =
            exactCharged;

        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on('GET', '/api/deals/7', FakeResponse(200, _dealRichJson()))
          ..on('GET', '/api/parcels/77', FakeResponse(200, _requestJson()))
          ..on(
            'GET',
            '/api/deals/7/payment',
            FakeResponse(200, {
              'deal_id': 7,
              'deal_status': 'funded',
              'currency': 'EUR',
              'sender_total_with_boost_eur_cents': 3355,
              'order': guestOrder,
            }),
          )
          ..on(
            'GET',
            '/api/payments/orders/ord_local_1',
            FakeResponse(200, guestOrder),
          );

        await pumpApp(
          tester,
          const DealPaymentScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(backend, currency: 'AED'),
        );
        await tester.pumpAndSettle();

        expect(find.text('€33.55'), findsOneWidget);
        expect(find.textContaining('AED'), findsNothing);
        expect(find.textContaining('136.41'), findsNothing);
        expect(find.textContaining('135'), findsNothing);
        expect(find.text(l.payResultFullRefundTitle), findsNothing);
        expect(tester.takeException(), isNull);

        // And in GuestPaymentSheet._PaidView: no guest currency, no estimate.
        await pumpApp(
          tester,
          Scaffold(
            body: GuestPaymentSheet(order: PaymentOrder.fromJson(guestOrder)),
          ),
          device: _phone360,
          container: _localContainer(backend, currency: 'AED'),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('€33.55'), findsOneWidget);
        expect(find.textContaining('AED'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'refunded order shows exact charged refund, never an estimate',
      (tester) async {
        final refundedOrder = _orderJson(
          status: 'refunded',
          paid: 3355,
          outstanding: 0,
          refunded: 3355,
          refunds: const [
            {
              'id': 9,
              'status': 'succeeded',
              'reason': 'deposit_expiry',
              'amount_eur_cents': 3355,
              'charged': exactCharged,
            },
          ],
        );
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          device: _phone360,
          container: _localContainer(
            _postingBackend(refundedOrder, requestStatus: 'rejected'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('136.41\u00a0AED'), findsOneWidget);
        expect(find.text('€33.55'), findsOneWidget);
        expect(find.text('135\u00a0AED'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test('chargedRefundOf sums active refunds in one currency', () {
      PaymentOrder orderWith({
        int? refunded = 1213,
        required List<Map<String, dynamic>> refunds,
      }) => PaymentOrder.fromJson({
        'public_reference': 'ord_ref_sum',
        'purpose': 'posting_deposit',
        'status': 'partially_refunded',
        'currency': 'EUR',
        'amount_eur_cents': 3355,
        'deposit_credit_eur_cents': 0,
        'paid_eur_cents': 3355,
        'refunded_eur_cents': refunded,
        'outstanding_eur_cents': 0,
        'attempts': const <Object>[],
        'refunds': refunds,
      });

      final twoUsd = orderWith(
        refunds: const [
          {
            'id': 1,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 501,
            'charged': {'amount_minor': 557, 'currency': 'USD'},
          },
          {
            'id': 2,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 712,
            'charged': {'amount_minor': 792, 'currency': 'USD'},
          },
        ],
      );
      expect(chargedRefundOf(twoUsd), Money.minor(1349, 'USD', 2));

      final oneMissingCharged = orderWith(
        refunds: const [
          {
            'id': 1,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 501,
            'charged': {'amount_minor': 557, 'currency': 'USD'},
          },
          {
            'id': 2,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 712,
            'charged': null,
          },
        ],
      );
      expect(chargedRefundOf(oneMissingCharged), isNull);

      final twoCurrencies = orderWith(
        refunds: const [
          {
            'id': 1,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 501,
            'charged': {'amount_minor': 557, 'currency': 'USD'},
          },
          {
            'id': 2,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 712,
            'charged': {'amount_minor': 600, 'currency': 'GBP'},
          },
        ],
      );
      expect(chargedRefundOf(twoCurrencies), isNull);

      final withFailed = orderWith(
        refunds: const [
          {
            'id': 1,
            'status': 'failed',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 501,
            'charged': null,
          },
          {
            'id': 2,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 501,
            'charged': {'amount_minor': 557, 'currency': 'USD'},
          },
          {
            'id': 3,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 712,
            'charged': {'amount_minor': 792, 'currency': 'USD'},
          },
        ],
      );
      expect(chargedRefundOf(withFailed), Money.minor(1349, 'USD', 2));

      final single = orderWith(
        refunded: 501,
        refunds: const [
          {
            'id': 1,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 501,
            'charged': {'amount_minor': 557, 'currency': 'USD'},
          },
        ],
      );
      expect(chargedRefundOf(single), Money.minor(557, 'USD', 2));

      final mismatchedEuroTotal = orderWith(
        refunded: 1214,
        refunds: const [
          {
            'id': 1,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 501,
            'charged': {'amount_minor': 557, 'currency': 'USD'},
          },
          {
            'id': 2,
            'status': 'succeeded',
            'reason': 'deal_cancelled',
            'amount_eur_cents': 712,
            'charged': {'amount_minor': 792, 'currency': 'USD'},
          },
        ],
      );
      expect(chargedRefundOf(mismatchedEuroTotal), isNull);
    });
  });

  group('traveler money (manual EUR, Stripe non-EUR, euro, dinar)', () {
    FakeBackend payoutsBackend({
      required String country,
      required String rail,
      bool isDzd = false,
    }) {
      final methods = payoutMethodsFixture(
        preference: isDzd ? 'dzd_only' : 'eur_only',
        country: country,
        countries: const ['FR', 'GB', 'US', 'CA', 'CH'],
      );
      final eur = Map<String, dynamic>.from(methods['eur'] as Map);
      eur['rail'] = rail == 'manual_eur' ? 'manual' : 'stripe_connect';
      eur['account_country'] = country;
      eur['manual_countries'] = const [
        'AE',
        'TR',
        'CN',
        'QA',
        'SA',
        'MA',
        'TN',
      ];
      methods['eur'] = eur;

      final mobile = payoutMobileFixture(
        reference: 'po-traveler',
        dealId: 7,
        rail: isDzd ? 'manual_dzd' : rail,
        amountEurCents: 2750,
        dzdAmount: isDzd ? 7150 : null,
        fxRateMicros: isDzd ? 260000000 : null,
        displayState: 'protection_active',
      );
      return FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on('GET', '/api/payouts/methods', FakeResponse(200, methods))
        ..on('GET', '/api/payouts/po-traveler', FakeResponse(200, mobile))
        ..on(
          'GET',
          '/api/payouts',
          FakeResponse(200, {
            'count': 1,
            'next': null,
            'previous': null,
            'results': [
              {
                'id': 1,
                'deal_id': 7,
                'amount_eur_cents': 2750,
                'method': isDzd ? 'dzd_manual' : rail,
                'status': 'scheduled',
                'reference': 'po-traveler',
                'payout_currency': isDzd ? 'DZD' : 'EUR',
                'payout_amount': isDzd ? '7150' : '27.50',
                'mobile': mobile,
              },
            ],
          }),
        )
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [
            _dealRichJson(
              id: 8,
              senderId: 99,
              travelerId: 42,
              status: 'funded',
              travelerTotal: 2000,
            ),
          ]),
        )
        ..on('GET', '/api/deals/history', const FakeResponse(200, <Object>[]));
    }

    for (final locale in _locales) {
      testWidgets(
        'manual EUR in Dubai shows "You\'re sent" and bank note ($locale)',
        (tester) async {
          final l = lookupL(locale);
          final backend = payoutsBackend(country: 'AE', rail: 'manual_eur');
          await pumpApp(
            tester,
            const PayoutsScreen(),
            device: _phone360,
            locale: locale,
            container: _localContainer(backend, currency: 'AED'),
          );
          await tester.pumpAndSettle();

          final aed110 = _fmt(_aed(110), locale);
          final eur2750 = _fmt(Money.eurCents(2750), locale);
          expect(find.text(aed110), findsWidgets);
          expect(find.text(l.earningsSentEuros(eur2750)), findsOneWidget);
          expect(find.text(l.earningsManualNoteTitle), findsOneWidget);
          expect(
            find.text(l.earningsManualNoteBody(l.currencyWord('AED'))),
            findsOneWidget,
          );
          // Expected earnings row (still being carried: €20 -> 80 AED + €20).
          final expectedAed = find.text(_fmt(_aed(80), locale));
          await tester.scrollUntilVisible(
            expectedAed,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(expectedAed, findsOneWidget);
          expect(find.text(_fmt(Money.eurCents(2000), locale)), findsOneWidget);
          expect(tester.takeException(), isNull);

          // PayoutDetailScreen too.
          await pumpApp(
            tester,
            const PayoutDetailScreen(reference: 'po-traveler'),
            device: _phone360,
            locale: locale,
            container: _localContainer(backend, currency: 'AED'),
          );
          await tester.pumpAndSettle();
          expect(find.text(aed110), findsOneWidget);
          expect(find.text(l.earningsSentEuros(eur2750)), findsOneWidget);
          expect(find.text(l.earningsManualNoteTitle), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('Stripe UK shows "From" and pounds note ($locale)', (
        tester,
      ) async {
        final l = lookupL(locale);
        final backend = payoutsBackend(country: 'GB', rail: 'stripe_eur');
        await pumpApp(
          tester,
          const PayoutsScreen(),
          device: _phone360,
          locale: locale,
          container: _localContainer(
            backend,
            currency: 'GBP',
            here: 'GBP',
            hereCountry: 'GB',
          ),
        );
        await tester.pumpAndSettle();

        final gbp2255 = _fmt(Money.minor(2255, 'GBP', 2), locale);
        final eur2750 = _fmt(Money.eurCents(2750), locale);
        expect(find.text(gbp2255), findsWidgets);
        expect(find.text(l.earningsFromEuros(eur2750)), findsOneWidget);
        expect(
          find.text(l.earningsStripeNoteTitle(l.currencyWord('GBP'))),
          findsOneWidget,
        );
        expect(find.text(l.earningsStripeNoteBody), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('dinar payout stays in dinars with no bank or Stripe note', (
      tester,
    ) async {
      final l = lookupL(const Locale('en'));
      final backend = payoutsBackend(
        country: 'DZ',
        rail: 'manual_dzd',
        isDzd: true,
      );
      await pumpApp(
        tester,
        const PayoutDetailScreen(reference: 'po-traveler'),
        device: _phone360,
        container: _localContainer(backend, currency: 'AED'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(_fmt(Money.minor(7150, 'DZD', 0), const Locale('en'))),
        findsOneWidget,
      );
      expect(find.textContaining('1 EUR = 260 DZD'), findsOneWidget);
      expect(find.text(l.earningsManualNoteTitle), findsNothing);
      expect(find.textContaining('AED'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('screen families with 4.0 AED rate at 360 px in EN, FR, AR', () {
    for (final locale in _locales) {
      testWidgets('discovery card (traveler) in $locale', (tester) async {
        final card = RequestCard.fromJson(
          requestCardFixture(1, title: 'Medicine', from: 'Dubai', to: 'Paris')
            ..['total_offered_reward_eur_cents'] = 2750,
        );
        await pumpApp(
          tester,
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: RequestListingCard(card: card, onTap: () {}),
            ),
          ),
          device: _phone360,
          locale: locale,
          container: _localContainer(
            FakeBackend()..on(
              'GET',
              '/api/parcel-categories',
              const FakeResponse(200, []),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(_fmt(_aed(110), locale)), findsOneWidget);
        expect(find.text(_fmt(Money.eurCents(2750), locale)), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('request detail (sender) and declared value in $locale', (
        tester,
      ) async {
        final l = lookupL(locale);
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/parcels/77',
            FakeResponse(
              200,
              _requestJson(
                status: 'open',
                declaredCents: 15000,
                isBoosted: true,
              ),
            ),
          )
          ..on(
            'GET',
            '/api/parcels/77/pricing',
            const FakeResponse(200, {
              'delivery_request_id': 77,
              'request_status': 'open',
              'currency': 'EUR',
              'price': {
                'currency': 'EUR',
                'economics': {'sender_total_minor': 3355},
                'pricing_version': 'v1',
              },
              'boost': {'currency': 'EUR', 'boost_sender_cost_eur_cents': 500},
              'payment': {
                'amount_eur_cents': 3355,
                'paid_eur_cents': 3355,
                'outstanding_eur_cents': 0,
                'refundable_currency': 'EUR',
                'refundable_amount_minor': 3355,
                'order_status': 'paid',
              },
              'deadline_passed': false,
              'actions': {
                'can_pay': false,
                'can_edit_boost': true,
                'can_extend_deadline': true,
                'can_cancel': true,
              },
            }),
          )
          ..on('GET', '/api/matches', const FakeResponse(200, <Object>[]));

        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 77),
          device: _phone360,
          locale: locale,
          container: _localContainer(backend),
        );
        await tester.pumpAndSettle();

        // Held price & active boost in AED.
        expect(find.textContaining(_fmt(_aed(135), locale)), findsWidgets);
        expect(find.textContaining(_fmt(_aed(20), locale)), findsOneWidget);

        // Open details page: price in AED + euros, declared value stays EUR.
        await tester.tap(find.byKey(const ValueKey('parcel-details')));
        await tester.pumpAndSettle();
        expect(find.text(_fmt(Money.eurCents(15000), locale)), findsWidgets);
        expect(find.text(_fmt(_aed(600), locale)), findsNothing);
        expect(find.text(l.parcelWorthLabel), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'boost screen presets and custom euro input estimate ($locale)',
        (tester) async {
          final l = lookupL(locale);
          final backend = FakeBackend()
            ..on('GET', '/api/me', FakeResponse(200, meFixture()))
            ..on('GET', '/api/parcels/77', FakeResponse(200, _requestJson()))
            ..on(
              'GET',
              '/api/parcels/77/boost',
              const FakeResponse(200, {
                'delivery_request_id': 77,
                'request_status': 'open',
                'is_owner': true,
                'can_edit': true,
                'ranking_boost_active': false,
                'boost_sender_cost_eur_cents': 0,
                'policy': {
                  'currency': 'EUR',
                  'enabled': true,
                  'minimum_sender_cost_eur_cents': 100,
                  'maximum_sender_cost_eur_cents': 5000,
                },
                'history': <Object>[],
              }),
            );

          await pumpApp(
            tester,
            const BoostScreen(requestId: 77),
            device: _phone360,
            locale: locale,
            container: _localContainer(backend),
          );
          await tester.pumpAndSettle();

          // €5 -> 20 AED, €10 -> 40 AED with euros under them.
          expect(find.text(_fmt(_aed(20), locale)), findsOneWidget);
          expect(find.text(_fmt(_aed(40), locale)), findsOneWidget);

          // Typing 12 euros in the euro field shows "about 48 AED" under it.
          await tester.tap(find.text(l.boostPresetCustom));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField), '12');
          await tester.pumpAndSettle();
          expect(
            find.text(l.moneyAbout(_fmt(_aed(48), locale))),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('offer negotiation (traveler and sender) in $locale', (
        tester,
      ) async {
        final l = lookupL(locale);
        Map<String, dynamic> matchJson({required bool viewerIsSender}) => {
          'id': 55,
          'status': 'proposed',
          'sender_id': viewerIsSender ? 42 : 99,
          'traveler_id': viewerIsSender ? 99 : 42,
          'parcel_id': 77,
          'journey_id': 12,
          'sender_name': 'Sara',
          'traveler_name': 'Nadia',
          'parcel': {
            'id': 77,
            'title': 'Medicine',
            'category': 'medicine',
            'actual_weight_kg': '0.50',
            'origin': {'name': 'Dubai', 'country_code': 'AE'},
            'destination': {'name': 'Paris', 'country_code': 'FR'},
          },
          'latest_offer': {
            'id': 88,
            'match_id': 55,
            'status': 'pending',
            'proposed_by_id': viewerIsSender ? 42 : 99,
            'awaiting_user_id': 42,
            'currency': 'EUR',
            'can_accept': !viewerIsSender,
            'can_decline': !viewerIsSender,
            'can_withdraw': viewerIsSender,
            'can_confirm_total': false,
            'has_boost': true,
            'boost_terms_status': 'provisional',
            if (viewerIsSender) ...{
              'sender_total_minor': 3355,
              'sender_total_with_boost_eur_cents': 3855,
            } else ...{
              'traveler_reward_minor': 2250,
              'boost_traveler_bonus_minor': 500,
              'traveler_total_minor': 2750,
            },
            'created_at': '2026-12-25T08:00:00Z',
          },
        };

        // Traveler sees 110 AED / €27.50, never sender's 155 AED.
        final travelerBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/matches/55',
            FakeResponse(200, matchJson(viewerIsSender: false)),
          );
        await pumpApp(
          tester,
          const NegotiationScreen(matchId: 55),
          device: _phone360,
          locale: locale,
          container: _localContainer(travelerBackend),
        );
        await tester.pumpAndSettle();
        // Traveler sees 110 AED / €27.50 and Boost line (20 AED), never sender's 155 AED.
        expect(find.text(_fmt(_aed(110), locale)), findsOneWidget);
        expect(find.text(_fmt(Money.eurCents(2750), locale)), findsOneWidget);
        expect(
          find.text(l.offerBoostLine(_fmt(_aed(20), locale))),
          findsOneWidget,
        );
        expect(find.text(_fmt(_aed(155), locale)), findsNothing);
        expect(tester.takeException(), isNull);

        // Sender sees breakdown in AED (155 AED / €38.55), never traveler's 110 AED.
        final senderBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/matches/55',
            FakeResponse(200, matchJson(viewerIsSender: true)),
          );
        await pumpApp(
          tester,
          const NegotiationScreen(matchId: 55),
          device: _phone360,
          locale: locale,
          container: _localContainer(senderBackend),
        );
        await tester.pumpAndSettle();
        // Expand details fold to inspect sender breakdown.
        final fold = find.byType(ExpansionTile);
        if (fold.evaluate().isNotEmpty) {
          await tester.ensureVisible(fold.first);
          await tester.tap(fold.first);
          await tester.pumpAndSettle();
        }
        expect(find.text(_fmt(_aed(110), locale)), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'deal details, arrived, cancel, refusal and dispute ($locale)',
        (tester) async {
          // 1. DealDetailsScreen (traveler with EUR payout) + ArrivedPage
          final travelerDeal = _dealRichJson(
            senderId: 99,
            travelerId: 42,
            status: 'delivered',
            travelerTotal: 2750,
            payoutSummary: payoutMobileFixture(
              rail: 'manual_eur',
              amountEurCents: 2750,
              dzdAmount: null,
              displayState: 'protection_active',
            ),
          );
          final dealBackend = FakeBackend()
            ..on('GET', '/api/me', FakeResponse(200, meFixture()))
            ..on('GET', '/api/deals/7', FakeResponse(200, travelerDeal))
            ..on(
              'GET',
              '/api/deals/7/problems',
              const FakeResponse(200, {
                'deal_id': 7,
                'can_report': false,
                'available_kinds': <Object>[],
                'photo_kinds': <Object>[],
                'claimable_kinds': <Object>[],
                'reports': <Object>[],
              }),
            );
          await pumpApp(
            tester,
            const DealDetailsScreen(dealId: 7),
            device: _phone360,
            locale: locale,
            container: _localContainer(dealBackend),
          );
          await tester.pumpAndSettle();
          final aed110 = find.text(_fmt(_aed(110), locale));
          await tester.scrollUntilVisible(
            aed110,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(aed110, findsWidgets);
          expect(find.text(_fmt(Money.eurCents(2750), locale)), findsWidgets);
          expect(tester.takeException(), isNull);

          // 2. ArrivedPage (traveler)
          await pumpApp(
            tester,
            ArrivedPage(
              deal: Deal.fromJson(travelerDeal),
              isSender: false,
              onDone: () {},
              onDetails: () {},
            ),
            device: _phone360,
            locale: locale,
            container: _localContainer(dealBackend),
          );
          await tester.pumpAndSettle();
          expect(find.text(_fmt(_aed(110), locale)), findsOneWidget);
          expect(find.text(_fmt(Money.eurCents(2750), locale)), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 3. DealScreen (sender collecting hint)
          final senderDeal = _dealRichJson(
            senderId: 42,
            travelerId: 99,
            status: 'pickup_ready',
            senderTotal: 3355,
          );
          await pumpApp(
            tester,
            const DealScreen(dealId: 7),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              FakeBackend()
                ..on('GET', '/api/me', FakeResponse(200, meFixture()))
                ..on('GET', '/api/deals/7', FakeResponse(200, senderDeal))
                ..on(
                  'GET',
                  '/api/deals/7/problems',
                  const FakeResponse(200, {
                    'deal_id': 7,
                    'can_report': false,
                    'available_kinds': <Object>[],
                    'photo_kinds': <Object>[],
                    'claimable_kinds': <Object>[],
                    'reports': <Object>[],
                  }),
                )
                ..on(
                  'GET',
                  '/api/deals/7/schedule-changes',
                  const FakeResponse(200, <Object>[]),
                ),
            ),
          );
          await tester.pumpAndSettle();
          final readyHint = find.textContaining(_fmt(_aed(135), locale));
          await tester.scrollUntilVisible(
            readyHint,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(readyHint, findsOneWidget);
          expect(tester.takeException(), isNull);

          // 4. CancelScreen (sender breakdown + traveler compensation)
          await pumpApp(
            tester,
            const CancelScreen(dealId: 7),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              FakeBackend()
                ..on('GET', '/api/me', FakeResponse(200, meFixture()))
                ..on(
                  'GET',
                  '/api/deals/7/cancellation',
                  const FakeResponse(200, {
                    'deal_id': 7,
                    'allowed': true,
                    'actor_role': 'sender',
                    'currency': 'EUR',
                    'collected_eur_cents': 3355,
                    'not_refunded_eur_cents': 500,
                    'sender_refund_eur_cents': 2855,
                  }),
                ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining(_fmt(_aed(135), locale)), findsOneWidget);
          expect(find.text(_fmt(_aed(115), locale)), findsOneWidget);
          expect(tester.takeException(), isNull);

          await pumpApp(
            tester,
            const CancelScreen(dealId: 7),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              FakeBackend()
                ..on('GET', '/api/me', FakeResponse(200, meFixture()))
                ..on(
                  'GET',
                  '/api/deals/7/cancellation',
                  const FakeResponse(200, {
                    'deal_id': 7,
                    'allowed': true,
                    'actor_role': 'traveler',
                    'currency': 'EUR',
                    'traveler_compensation_eur_cents': 1000,
                  }),
                ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining(_fmt(_aed(40), locale)), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 5. ParcelRefusedScreen (traveler)
          await pumpApp(
            tester,
            const ParcelRefusedScreen(dealId: 7),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              FakeBackend()
                ..on('GET', '/api/me', FakeResponse(200, meFixture()))
                ..on('GET', '/api/deals/7', FakeResponse(200, travelerDeal))
                ..on(
                  'GET',
                  '/api/deals/7/problems',
                  const FakeResponse(200, {
                    'deal_id': 7,
                    'can_report': false,
                    'available_kinds': <Object>[],
                    'photo_kinds': <Object>[],
                    'claimable_kinds': <Object>[],
                    'refusal_settlement': {
                      'traveler_compensation_eur_cents': 1000,
                    },
                    'reports': [
                      {
                        'id': 1,
                        'kind': 'pickup_refused',
                        'status': 'open',
                        'stage': 'before_pickup',
                        'reported_by_me': true,
                        'has_photo': true,
                        'note': '',
                      },
                    ],
                  }),
                )
                ..on(
                  'GET',
                  '/api/deals/7/cancellation',
                  const FakeResponse(200, {
                    'deal_id': 7,
                    'allowed': true,
                    'actor_role': 'traveler',
                    'currency': 'EUR',
                    'traveler_compensation_eur_cents': 1000,
                  }),
                ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining(_fmt(_aed(40), locale)), findsWidgets);
          expect(tester.takeException(), isNull);

          // 6. DisputeDetailScreen (sender resolved settlement)
          await pumpApp(
            tester,
            const DisputeDetailScreen(disputeId: 91),
            device: _phone360,
            locale: locale,
            container: _localContainer(
              FakeBackend()
                ..on('GET', '/api/me', FakeResponse(200, meFixture()))
                ..on('GET', '/api/deals/7', FakeResponse(200, senderDeal))
                ..on(
                  'GET',
                  '/api/disputes/91',
                  const FakeResponse(200, {
                    'id': 91,
                    'deal_id': 7,
                    'status': 'resolved',
                    'category': 'damaged',
                    'reason_text': 'Damaged box.',
                    'resolution': 'partial_split',
                    'collected_total_eur_cents': 3355,
                    'sender_refund_eur_cents': 2000,
                    'payout_frozen': false,
                    'payout_already_settled': false,
                    'evidence': <Object>[],
                    'timeline': <Object>[],
                  }),
                ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining(_fmt(_aed(135), locale)), findsOneWidget);
          expect(find.text(_fmt(_aed(80), locale)), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('journeys, guest sheet, and onboarding benefits ($locale)', (
        tester,
      ) async {
        final tripBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/journeys/12',
            FakeResponse(
              200,
              liveJourneyFixture(12, from: 'Dubai', to: 'Paris'),
            ),
          )
          ..on(
            'GET',
            '/api/deals',
            FakeResponse(200, [
              _dealRichJson(
                id: 7,
                senderId: 99,
                travelerId: 42,
                status: 'funded',
                travelerTotal: 2750,
              )..['journey_id'] = 12,
            ]),
          )
          ..on('GET', '/api/deals/history', const FakeResponse(200, <Object>[]))
          ..on('GET', '/api/matches', const FakeResponse(200, <Object>[]))
          ..on(
            'GET',
            '/api/matches/compatible-requests',
            FakeResponse(200, {
              'count': 1,
              'results': [
                compatibleRequestFixture(77, from: 'Dubai', to: 'Paris')
                  ..['pricing'] = {'minimum_reward_eur_cents': 2000},
              ],
            }),
          );

        // JourneyDetailScreen subtitle ("You earn 110 AED")
        await pumpApp(
          tester,
          const JourneyDetailScreen(journeyId: 12),
          device: _phone360,
          locale: locale,
          container: _localContainer(tripBackend),
        );
        await tester.pumpAndSettle();
        final journeyEarn = find.textContaining(_fmt(_aed(110), locale));
        await tester.scrollUntilVisible(
          journeyEarn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(journeyEarn, findsOneWidget);
        expect(tester.takeException(), isNull);

        // TripDetailsPage expected earnings (110 AED + €27.50)
        await pumpApp(
          tester,
          const TripDetailsPage(journeyId: 12),
          device: _phone360,
          locale: locale,
          container: _localContainer(tripBackend),
        );
        await tester.pumpAndSettle();
        final tripEarn = find.text(_fmt(_aed(110), locale));
        await tester.scrollUntilVisible(
          tripEarn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tripEarn, findsOneWidget);
        expect(find.text(_fmt(Money.eurCents(2750), locale)), findsOneWidget);
        expect(tester.takeException(), isNull);

        // TripRequestsPage minimum reward (80 AED)
        await pumpApp(
          tester,
          const TripRequestsPage(journeyId: 12, live: true),
          device: _phone360,
          locale: locale,
          container: _localContainer(tripBackend),
        );
        await tester.pumpAndSettle();
        final minReward = find.textContaining(_fmt(_aed(80), locale));
        await tester.scrollUntilVisible(
          minReward,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(minReward, findsOneWidget);
        expect(tester.takeException(), isNull);

        // GuestPaymentSheet (sender unpaid hero: 135 AED + €33.55)
        final pendingOrder = _orderJson();
        final sheetBackend = _postingBackend(pendingOrder);
        await pumpApp(
          tester,
          GuestPaymentSheet(order: PaymentOrder.fromJson(pendingOrder)),
          device: _phone360,
          locale: locale,
          container: _localContainer(sheetBackend),
        );
        await tester.pumpAndSettle();
        expect(find.text(_fmt(_aed(135), locale)), findsOneWidget);
        expect(find.text(_fmt(Money.eurCents(3355), locale)), findsOneWidget);
        expect(tester.takeException(), isNull);

        // BenefitsScreen (onboarding traveler example: €20 -> 80 AED)
        await pumpApp(
          tester,
          const BenefitsScreen(),
          device: _phone360,
          locale: locale,
          container: _localContainer(FakeBackend()),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(PageView),
          Offset(locale.languageCode == 'ar' ? 300 : -300, 0),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(_fmt(_aed(80), locale)), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'asymmetric pay/earn rates keep sender pays and traveler earns distinct',
      (tester) async {
        const splitRate = LocalRate(
          currency: 'AED',
          payRateMicros: 4000100,
          earnRateMicros: 3930000,
          stepMinor: 100,
        );
        final euros = Money.eurCents(3355);
        await pumpApp(
          tester,
          Scaffold(
            body: Column(
              children: [
                MoneyText(euros, side: MoneySide.pays, showEuros: true),
                MoneyText(euros, side: MoneySide.earns, showEuros: true),
              ],
            ),
          ),
          device: _phone360,
          container: _localContainer(
            FakeBackend(),
            rates: const {'AED': splitRate},
          ),
        );
        await tester.pumpAndSettle();
        // 33.55 * 4.0001 = 134.20 -> 135 AED (pays rounds up).
        // 33.55 * 3.93   = 131.85 -> 131 AED (earns rounds down).
        expect(find.text('135\u00a0AED'), findsOneWidget);
        expect(find.text('131\u00a0AED'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('round 2: paid rate, payment hero, payout note, copy, button', () {
    const cardCharge = {
      'amount_minor': 13641,
      'currency': 'AED',
      'amount_eur_cents': 3125,
    };
    final paidRate = LocalRate.paid(cardCharge)!;
    final paidAed = _fmt(Money.minor(13641, 'AED', 2), const Locale('en'));
    final todayAed = _fmt(_aed(125), const Locale('en'));
    final partialEur = Money.eurCents(1500);
    final partialPaidAed = _fmt(
      paidRate.estimate(partialEur, MoneySide.pays),
      const Locale('en'),
    );
    final partialTodayAed = _fmt(
      _aed4.estimate(partialEur, MoneySide.pays),
      const Locale('en'),
    );

    Map<String, dynamic> pricingWithPaid({
      required bool withCardCharge,
      bool deadlinePassed = false,
      int refundableCents = 3125,
    }) => {
      'delivery_request_id': 77,
      'request_status': 'open',
      'currency': 'EUR',
      'price': {
        'currency': 'EUR',
        'economics': {'sender_total_minor': 3125},
        'pricing_version': 'v1',
      },
      'boost': {'currency': 'EUR', 'boost_sender_cost_eur_cents': 0},
      'chosen_terms': {
        'terms_status': 'frozen',
        'currency': 'EUR',
        'sender_total_minor': 3125,
        'sender_total_with_boost_minor': 3125,
      },
      'payment': {
        'amount_eur_cents': 3125,
        'paid_eur_cents': 3125,
        'outstanding_eur_cents': 0,
        'refundable_currency': 'EUR',
        'refundable_amount_minor': refundableCents,
        'order_status': 'paid',
        if (withCardCharge) 'card_charge': cardCharge,
      },
      'deadline_passed': deadlinePassed,
      'actions': {
        'can_pay': false,
        'can_edit_boost': false,
        'can_extend_deadline': deadlinePassed,
        'can_cancel': true,
      },
    };

    FakeBackend requestBackend({
      required bool withCardCharge,
      bool deadlinePassed = false,
    }) => FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/parcels/77',
        FakeResponse(200, _requestJson(status: 'open')),
      )
      ..on(
        'GET',
        '/api/parcels/77/pricing',
        FakeResponse(
          200,
          pricingWithPaid(
            withCardCharge: withCardCharge,
            deadlinePassed: deadlinePassed,
          ),
        ),
      )
      ..on('GET', '/api/matches', const FakeResponse(200, <Object>[]));

    testWidgets(
      'request detail open and timed-out refund dialog use card_charge rate',
      (tester) async {
        final l = lookupL(const Locale('en'));

        // Open request: held + "if no one takes it" read 136.41 AED, not 125 AED.
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 77),
          device: _phone360,
          container: _localContainer(requestBackend(withCardCharge: true)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(paidAed), findsNWidgets(2));
        expect(find.textContaining(todayAed), findsNothing);
        expect(tester.takeException(), isNull);

        // Details sheet also uses card_charge rate.
        await tester.tap(find.byKey(const ValueKey('parcel-details')));
        await tester.pumpAndSettle();
        expect(find.text(paidAed), findsOneWidget);
        expect(find.text(todayAed), findsNothing);
        expect(tester.takeException(), isNull);

        // Timed out: "get X back" row AND confirm dialog read 136.41 AED.
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 77),
          device: _phone360,
          container: _localContainer(
            requestBackend(withCardCharge: true, deadlinePassed: true),
          ),
        );
        await tester.pumpAndSettle();
        final refundRow = find.text(l.requestGetAmountBack(paidAed));
        expect(refundRow, findsOneWidget);
        expect(find.textContaining(todayAed), findsNothing);

        await tester.tap(refundRow);
        await tester.pumpAndSettle();
        expect(find.text(l.requestRefundConfirmBody(paidAed)), findsOneWidget);
        expect(find.textContaining(todayAed), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('without card_charge request detail keeps today estimate', (
      tester,
    ) async {
      final l = lookupL(const Locale('en'));
      await pumpApp(
        tester,
        const RequestDetailScreen(requestId: 77),
        device: _phone360,
        container: _localContainer(
          requestBackend(withCardCharge: false, deadlinePassed: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l.requestGetAmountBack(todayAed)), findsOneWidget);
      expect(find.textContaining(paidAed), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a cancellation across two card rates shows each part exactly',
      (tester) async {
        final l = lookupL(const Locale('en'));
        // €75 at 40 lira and a €5 Boost at 46: the Boost goes back first.
        final backend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealRichJson(senderTotal: 8000, status: 'pickup_ready')
                ..['card_charge'] = {
                  'amount_minor': 323000,
                  'currency': 'TRY',
                  'amount_eur_cents': 8000,
                },
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/cancellation',
            const FakeResponse(200, {
              'deal_id': 7,
              'allowed': true,
              'refusal_code': '',
              'is_late': true,
              'is_full_refund': false,
              'cutoff_at': null,
              'actor_role': 'sender',
              'collected_eur_cents': 8000,
              'sender_refund_eur_cents': 5000,
              'not_refunded_eur_cents': 3000,
              'card_amounts': {
                'currency': 'TRY',
                'collected_minor': 323000,
                'sender_refund_minor': 203000,
                'not_refunded_minor': 120000,
              },
            }),
          );
        const locale = Locale('en');
        String lira(int minor) => Money.minor(minor, 'TRY', 2).format(locale);

        await pumpApp(
          tester,
          const CancelScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(backend),
        );
        await tester.pumpAndSettle();
        expect(find.text(lira(203000)), findsOneWidget);
        expect(find.textContaining(lira(323000)), findsOneWidget);
        expect(find.textContaining(lira(120000)), findsOneWidget);
        expect(find.textContaining(lira(201875)), findsNothing);

        await tester.tap(find.text(l.cancelConfirmAction));
        await tester.pumpAndSettle();
        expect(find.text(lira(203000)), findsNWidgets(2));
        expect(find.text(lira(120000)), findsOneWidget);
        expect(tester.takeException(), isNull);

        await pumpApp(
          tester,
          const ParcelRefusedScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(backend),
        );
        await tester.pumpAndSettle();
        expect(find.text(lira(203000)), findsOneWidget);
        expect(find.text(lira(120000)), findsOneWidget);
      },
    );

    testWidgets(
      'deal screen, details, cancel dialog, refused, schedule change and dispute use paid rate; traveler unchanged',
      (tester) async {
        final l = lookupL(const Locale('en'));
        Map<String, dynamic> senderDeal({required bool withCardCharge}) =>
            _dealRichJson(senderTotal: 3125, status: 'pickup_ready')
              ..['terms'] = {
                'currency': 'EUR',
                'sender_total_minor': 3125,
                'sender_total_with_boost_minor': 3125,
              }
              ..addAll(withCardCharge ? {'card_charge': cardCharge} : const {});

        final partialCancelQuote = {
          'deal_id': 7,
          'allowed': true,
          'refusal_code': '',
          'is_late': true,
          'is_full_refund': false,
          'cutoff_at': null,
          'actor_role': 'sender',
          'collected_eur_cents': 3125,
          'sender_refund_eur_cents': 1500,
          'not_refunded_eur_cents': 1625,
        };

        FakeBackend dealBackend({required bool withCardCharge}) => FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(200, senderDeal(withCardCharge: withCardCharge)),
          )
          ..on(
            'GET',
            '/api/deals/7/cancellation',
            FakeResponse(200, partialCancelQuote),
          )
          ..on(
            'GET',
            '/api/deals/7/problems',
            const FakeResponse(200, {
              'reports': <Object>[],
              'general_kinds': <String>[],
            }),
          )
          ..on(
            'GET',
            '/api/deals/7/schedule-change',
            const FakeResponse(200, {
              'change': {
                'id': 1,
                'deal_id': 7,
                'status': 'pending_senders',
                'consent_state': 'declined',
                'material': true,
                'can_answer': false,
                'informed': false,
                'reason': 'Traffic',
                'reasons': <String>[],
                'actions': <String>[],
                'pickup_before': '2026-12-26T09:00:00Z',
                'pickup_after': '2026-12-26T12:00:00Z',
                'arrival_before': '2026-12-27T09:00:00Z',
                'arrival_after': '2026-12-27T12:00:00Z',
                'legs': <Object>[],
              },
            }),
          )
          ..on(
            'GET',
            '/api/disputes/99',
            const FakeResponse(200, {
              'id': 99,
              'deal_id': 7,
              'public_reference': 'DSP-99',
              'status': 'resolved',
              'category': 'not_delivered',
              'reason_text': 'Missing',
              'opened_by_id': 42,
              'opened_by_role': 'sender',
              'payout_frozen': false,
              'resolution': 'partial_split',
              'collected_total_eur_cents': 3125,
              'sender_refund_eur_cents': 1500,
              'evidence': <Object>[],
              'events': <Object>[],
            }),
          );

        // DealScreen (sender)
        await pumpApp(
          tester,
          const DealScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(dealBackend(withCardCharge: true)),
        );
        await tester.pumpAndSettle();
        final dealPaidText = find.textContaining(paidAed);
        await tester.scrollUntilVisible(
          dealPaidText,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(dealPaidText, findsOneWidget);
        expect(find.textContaining(todayAed), findsNothing);
        expect(tester.takeException(), isNull);

        // DealDetailsScreen (sender)
        await pumpApp(
          tester,
          const DealDetailsScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(dealBackend(withCardCharge: true)),
        );
        await tester.pumpAndSettle();
        expect(find.text(paidAed), findsOneWidget);
        expect(find.text(todayAed), findsNothing);
        expect(tester.takeException(), isNull);

        // CancelScreen + confirm dialog (sender, partial refund)
        await pumpApp(
          tester,
          const CancelScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(dealBackend(withCardCharge: true)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(paidAed), findsOneWidget);
        expect(find.text(partialPaidAed), findsOneWidget);
        expect(find.text(partialTodayAed), findsNothing);

        await tester.tap(find.text(l.cancelConfirmAction));
        await tester.pumpAndSettle();
        expect(find.textContaining(paidAed), findsNWidgets(2));
        expect(find.text(partialPaidAed), findsNWidgets(2));
        expect(find.text(partialTodayAed), findsNothing);
        expect(tester.takeException(), isNull);

        // ParcelRefusedScreen (sender, partial refund)
        await pumpApp(
          tester,
          const ParcelRefusedScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(dealBackend(withCardCharge: true)),
        );
        await tester.pumpAndSettle();
        expect(find.text(paidAed), findsOneWidget);
        expect(find.text(partialPaidAed), findsOneWidget);
        expect(find.text(partialTodayAed), findsNothing);
        expect(tester.takeException(), isNull);

        // ScheduleChangeAnswerScreen (sender, partial refund after decline)
        await pumpApp(
          tester,
          const ScheduleChangeAnswerScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(dealBackend(withCardCharge: true)),
        );
        await tester.pumpAndSettle();
        expect(find.text(paidAed), findsOneWidget);
        expect(find.text(partialPaidAed), findsOneWidget);
        expect(find.text(partialTodayAed), findsNothing);
        expect(tester.takeException(), isNull);

        // DisputeDetailScreen (sender, partial refund, reusing deal already loaded)
        final disputeBackend = dealBackend(withCardCharge: true);
        final disputeContainer = _localContainer(disputeBackend);
        await pumpApp(
          tester,
          const DisputeDetailScreen(disputeId: 99),
          device: _phone360,
          container: disputeContainer,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(paidAed), findsOneWidget);
        expect(find.text(partialPaidAed), findsOneWidget);
        expect(find.text(partialTodayAed), findsNothing);
        expect(
          disputeBackend.requests.where((r) => r.path == '/api/deals/7').length,
          1,
        );
        expect(tester.takeException(), isNull);

        // Without card_charge on CancelScreen: keeps today's estimate.
        await pumpApp(
          tester,
          const CancelScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(dealBackend(withCardCharge: false)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(todayAed), findsOneWidget);
        expect(find.text(partialTodayAed), findsOneWidget);
        expect(find.textContaining(paidAed), findsNothing);
        expect(tester.takeException(), isNull);

        // Traveler's DealScreen is unchanged even if card_charge were sent.
        final travelerBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(
              200,
              _dealRichJson(
                senderId: 99,
                travelerId: 42,
                status: 'pickup_ready',
                travelerTotal: 3125,
              )..['card_charge'] = cardCharge,
            ),
          )
          ..on(
            'GET',
            '/api/deals/7/problems',
            const FakeResponse(200, {
              'reports': <Object>[],
              'general_kinds': <String>[],
            }),
          );
        await pumpApp(
          tester,
          const DealScreen(dealId: 7),
          device: _phone360,
          container: _localContainer(travelerBackend),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(todayAed), findsOneWidget);
        expect(find.textContaining(paidAed), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'euro card payment shows "about" in FR, ES, DZ, TN and unknown place with AED setting',
      (tester) async {
        final l = lookupL(const Locale('en'));
        final eur = _fmt(Money.eurCents(3355), const Locale('en'));
        final about = l.moneyAbout(_fmt(_aed(135), const Locale('en')));
        for (final country in <String?>['FR', 'ES', 'DZ', 'TN', null]) {
          await pumpApp(
            tester,
            const PostingPaymentScreen(requestId: 77),
            device: _phone360,
            container: _localContainer(
              _postingBackend(_orderJson()),
              currency: 'AED',
              here: 'EUR',
              hereCountry: country,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(eur), findsOneWidget);
          expect(find.text(about), findsOneWidget);
          expect(find.text(l.paymentPayAction(eur)), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'travelerPayoutCopy skips TN/DZ manual accounts and paid payouts show no bank note',
      (tester) async {
        final l = lookupL(const Locale('en'));
        Map<String, dynamic> methodsFor(String country) {
          final methods = payoutMethodsFixture(
            preference: 'eur_only',
            country: country,
            countries: const ['FR', 'GB', 'US', 'CA', 'CH'],
          );
          final eur = Map<String, dynamic>.from(methods['eur'] as Map);
          eur['rail'] = 'manual';
          eur['account_country'] = country;
          methods['eur'] = eur;
          return methods;
        }

        for (final country in const ['TN', 'DZ']) {
          final mobile = payoutMobileFixture(
            reference: 'po-$country',
            rail: 'manual_eur',
            displayState: 'processing',
          );
          final backend = FakeBackend()
            ..on('GET', '/api/me', FakeResponse(200, meFixture()))
            ..on(
              'GET',
              '/api/payouts/methods',
              FakeResponse(200, methodsFor(country)),
            )
            ..on('GET', '/api/payouts/po-$country', FakeResponse(200, mobile));
          await pumpApp(
            tester,
            PayoutDetailScreen(reference: 'po-$country'),
            device: _phone360,
            container: _localContainer(backend, currency: 'AED'),
          );
          await tester.pumpAndSettle();
          expect(find.text(l.earningsManualNoteTitle), findsNothing);
          expect(find.text(l.earningsStripeNoteBody), findsNothing);
          expect(tester.takeException(), isNull);
        }

        // Paid payout in Dubai shows no bank note on detail or history-only list.
        final paidMobile = payoutMobileFixture(
          reference: 'po-paid',
          rail: 'manual_eur',
          displayState: 'paid',
        )..['paid_at'] = '2026-12-20T12:00:00Z';
        final aeMethods = methodsFor('AE');
        final paidBackend = FakeBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on('GET', '/api/payouts/methods', FakeResponse(200, aeMethods))
          ..on('GET', '/api/payouts/po-paid', FakeResponse(200, paidMobile))
          ..on(
            'GET',
            '/api/payouts',
            FakeResponse(200, {
              'count': 1,
              'next': null,
              'previous': null,
              'results': [
                {
                  'id': 1,
                  'deal_id': 7,
                  'amount_eur_cents': 2750,
                  'method': 'manual_eur',
                  'status': 'paid',
                  'reference': 'po-paid',
                  'payout_currency': 'EUR',
                  'payout_amount': '27.50',
                  'mobile': paidMobile,
                },
              ],
            }),
          )
          ..on('GET', '/api/deals', const FakeResponse(200, <Object>[]))
          ..on(
            'GET',
            '/api/deals/history',
            const FakeResponse(200, <Object>[]),
          );

        await pumpApp(
          tester,
          const PayoutDetailScreen(reference: 'po-paid'),
          device: _phone360,
          container: _localContainer(paidBackend, currency: 'AED'),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.earningsManualNoteTitle), findsNothing);
        expect(tester.takeException(), isNull);

        await pumpApp(
          tester,
          const PayoutsScreen(),
          device: _phone360,
          container: _localContainer(paidBackend, currency: 'AED'),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.earningsManualNoteTitle), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'earningsFromEuros says "converted from" in French and Arabic',
      (tester) async {
        expect(
          lookupL(const Locale('fr')).earningsFromEuros('27,50 €'),
          'Converti depuis 27,50 €',
        );
        expect(
          lookupL(const Locale('ar')).earningsFromEuros('€27.50'),
          'محوّل من €27.50',
        );
      },
    );

    testWidgets(
      'request detail pay button says Pay by card when local rate is active',
      (tester) async {
        final l = lookupL(const Locale('en'));
        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 77),
          device: _phone360,
          container: _localContainer(_postingBackend(_orderJson())),
        );
        await tester.pumpAndSettle();
        expect(find.text(l.paymentPayByCard), findsOneWidget);
        expect(find.textContaining('135\u00a0AED'), findsNothing);
        expect(tester.takeException(), isNull);

        await pumpApp(
          tester,
          const RequestDetailScreen(requestId: 77),
          device: _phone360,
          container: _localContainer(
            _postingBackend(_orderJson()),
            currency: 'EUR',
            here: 'EUR',
            hereCountry: 'FR',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            l.postingPaymentPayAction(
              _fmt(Money.eurCents(3355), const Locale('en')),
            ),
          ),
          findsOneWidget,
        );
        expect(find.text(l.paymentPayByCard), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
