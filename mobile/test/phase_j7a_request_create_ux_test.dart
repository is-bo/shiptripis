/// Phase J7A + FP: the request form shows the server's fixed price, and Boost
/// is not on it.
///
/// **The product rule.** The sender pays one fixed price, computed by the
/// server, with no reward choice, no deposit choice and no Boost while the
/// request is being written. Boost is what a *published* request can be given
/// afterwards, and it takes effect only after payment.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/data/repositories.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/delivery_request.dart';
import 'package:shiptrip/domain/parcel_catalogue.dart';
import 'package:shiptrip/features/requests/boost_screen.dart';
import 'package:shiptrip/features/requests/product_editor.dart';
import 'package:shiptrip/features/requests/request_create_screen.dart';
import 'package:shiptrip/features/requests/request_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/request_form_walk.dart';
import 'support/parcel_catalogue_fixture.dart';

const _quotePath = '/api/parcels/pricing-quote';
const _createPath = '/api/parcels/delivery/v1';
const _categoriesPath = '/api/parcels/categories';

// ---------------------------------------------------------------------------
// Fixtures — server answers, written out literally.
// ---------------------------------------------------------------------------

Map<String, dynamic> _quote({String actual = '2.00'}) => {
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
  'actual_weight_kg': actual,
  'volumetric_weight_kg': '0.000',
  'chargeable_weight_kg': actual,
};

FakeBackend _backend({Map<String, dynamic>? quote}) => FakeBackend()
  ..handle(
    'GET',
    _categoriesPath,
    (_) async => FakeResponse(200, testParcelCategories),
  )
  ..handle(
    'POST',
    _quotePath,
    (_) async => FakeResponse(200, quote ?? _quote()),
  );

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
    products: const [
      ProductDraft(
        category: 'clothing',
        subcategory: 'clothes',
        quantity: '1',
        weight: '2.50',
        value: '60.00',
      ),
    ],
    readyStart: start,
    readyEnd: start.add(const Duration(hours: 2)),
    deadline: start.add(const Duration(days: 2)),
  );
}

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

Future<L> _pumpCreate(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = DeviceProfile.android,
  RequestCreatePricingSeed? seed,
  bool routed = false,
}) async {
  await pumpApp(
    tester,
    RequestCreateScreen(debugPricingSeed: seed ?? _seed()),
    container: routed
        ? await _signedIn(
            tester,
            backend..on('GET', '/api/me', FakeResponse(200, meFixture())),
          )
        : containerFor(backend),
    locale: locale,
    device: device,
    routed: routed,
    extraRoutes: routed
        ? [
            GoRoute(
              path: '/posted/:id',
              name: Routes.requestDetail,
              builder: (_, _) => const Scaffold(body: Text('posted')),
            ),
            GoRoute(
              path: '/posted/:id/payment',
              name: Routes.requestPayment,
              builder: (_, _) => const Scaffold(body: Text('payment')),
            ),
          ]
        : const [],
  );
  await _tick(tester);
  await _tick(tester);
  return L.of(tester.element(find.byType(RequestCreateScreen)));
}

/// The lines behind the total, in the details of the last page.
Future<List<(String, String)>> _cardLines(WidgetTester tester) async {
  final l = L.of(tester.element(find.byType(RequestCreateScreen)));
  await tapInForm(tester, find.text(l.requestDetails));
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

// ---------------------------------------------------------------------------
// The published request, for the post-publication half.
// ---------------------------------------------------------------------------

Map<String, dynamic> _requestFixture({int boostCents = 0}) => {
  'id': 42,
  'sender_id': 42,
  'status': 'open',
  'schema_version': 3,
  'title': 'Wedding photos album',
  'description': 'A thin album, well wrapped.',
  'category': 'documents',
  'fragile': false,
  'handling_notes': '',
  'actual_weight_kg': 2.5,
  'declared_value_eur_cents': 6000,
  'traveler_reward_eur_cents': 3000,
  'boost_eur_cents': boostCents,
  'total_offered_reward_eur_cents': 3000 + boostCents,
  'ready_window_start': '2026-10-01T09:00:00Z',
  'ready_window_end': '2026-10-01T11:00:00Z',
  'deadline_at': '2026-10-03T09:00:00Z',
  'media': <Object>[],
  'pickup_place': {
    'id': 101,
    'country_code': 'FR',
    'place_type': 'locality',
    'name': 'Paris',
    'display_label': 'Paris',
    'parent_name': '',
  },
  'delivery_place': {
    'id': 202,
    'country_code': 'DZ',
    'place_type': 'locality',
    'name': 'Algiers',
    'display_label': 'Algiers',
    'parent_name': '',
  },
};

Map<String, dynamic> _requestPricingFixture({
  int boostCents = 0,
  bool canEditBoost = true,
}) => {
  'delivery_request_id': 42,
  'request_status': 'open',
  'currency': 'EUR',
  'price': _quote(),
  'boost': {
    'currency': 'EUR',
    'boost_eur_cents': boostCents,
    'boost_traveler_bonus_eur_cents': boostCents,
    'boost_platform_fee_eur_cents': (boostCents * 0.25).round(),
    'boost_sender_cost_eur_cents': boostCents + (boostCents * 0.25).round(),
  },
  'chosen_terms': {'terms_status': 'unavailable', 'currency': 'EUR'},
  'payment': {
    'reference': 'pay-ref',
    'amount_eur_cents': 3750,
    'paid_eur_cents': 3750,
    'outstanding_eur_cents': 0,
    'order_status': 'paid',
  },
  'deadline_passed': false,
  'auto_refund_at': null,
  'actions': {
    'can_pay': false,
    'can_edit_boost': canEditBoost,
    'can_extend_deadline': false,
    'can_cancel': true,
  },
};

Map<String, dynamic> _boostStateFixture({int boostCents = 0}) => {
  'delivery_request_id': 42,
  'request_status': 'open',
  'is_owner': true,
  'ranking_boost_active': false,
  'ranking_boost_weight': 0,
  'affects_compatibility': false,
  'active_count': 0,
  'occupied_slots': 0,
  'purchases': <Object>[],
  'boost_eur_cents': boostCents,
  'can_edit': true,
  'economics': {
    'economics_version': 'additive_commission_v2',
    'currency': 'EUR',
    'boost_eur_cents': boostCents,
    'boost_commission_rate_bps': 1500,
    'boost_traveler_bonus_eur_cents': boostCents,
    'boost_platform_fee_eur_cents': boostCents == 500 ? 75 : 0,
    'boost_sender_cost_eur_cents': boostCents == 500 ? 575 : 0,
    'rounding_rule': 'ceil',
  },
  'policy': {
    'currency': 'EUR',
    'enabled': true,
    'minimum_boost_eur_cents': 100,
    'maximum_boost_eur_cents': 10000,
    'boost_commission_rate_bps': 1500,
    'settings_version': 7,
    'affects_compatibility': false,
    'has_expiry': false,
  },
  'history': <Object>[],
};

FakeBackend _publishedBackend({
  int boostCents = 0,
  bool canEditBoost = true,
  void Function(RecordedRequest)? onSetBoost,
  Future<void>? holdSetBoost,
}) {
  final boost = boostCents;
  return FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle(
      'GET',
      '/api/parcels/42',
      (_) async => FakeResponse(200, _requestFixture(boostCents: boost)),
    )
    ..handle(
      'GET',
      '/api/parcels/42/pricing',
      (_) async => FakeResponse(
        200,
        _requestPricingFixture(boostCents: boost, canEditBoost: canEditBoost),
      ),
    )
    ..handle(
      'GET',
      '/api/parcels/42/boost',
      (_) async => FakeResponse(200, _boostStateFixture(boostCents: boost)),
    )
    ..handle('PUT', '/api/parcels/42/boost', (request) async {
      onSetBoost?.call(request);
      if (holdSetBoost != null) await holdSetBoost;
      return FakeResponse(200, {
        ..._boostStateFixture(boostCents: boost),
        'pending_payment': {
          'public_reference': 'boost-ref',
          'payment_currency': 'EUR',
          'boost_eur_cents': request.body['boost_eur_cents'],
          'increase_eur_cents': 500,
          'platform_fee_eur_cents': 75,
          'amount_eur_cents': 575,
          'traveler_total_eur_cents': 3500,
        },
      });
    })
    ..on(
      'GET',
      '/api/payments/orders/boost-ref',
      const FakeResponse(200, {
        'public_reference': 'boost-ref',
        'amount_eur_cents': 575,
        'purpose': 'boost',
        'delivery_request_id': 42,
        'outstanding_eur_cents': 575,
        'status': 'pending',
      }),
    )
    ..on('GET', '/api/matches', FakeResponse(200, <Object>[]));
}

Future<ProviderContainer> _signedIn(
  WidgetTester tester,
  FakeBackend backend,
) async {
  final container = containerFor(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  return container;
}

/// A seed complete enough to post: every earlier step already answered.
RequestCreatePricingSeed _postableSeed() {
  final base = _seed();
  return RequestCreatePricingSeed(
    pickup: base.pickup,
    delivery: base.delivery,
    products: const [ProductDraft(category: 'documents')],
    readyStart: base.readyStart,
    readyEnd: base.readyEnd,
    deadline: base.deadline,
    title: 'Wedding photos album',
    itemPhotoMediaId: 9001,
  );
}

void main() {
  testWidgets('pickup start and end can be set on the same day', (
    tester,
  ) async {
    final backend = _backend();
    final seed = _postableSeed();
    final l = await _pumpCreate(tester, backend, seed: seed);
    await tester.tap(find.byKey(const ValueKey('step-0')));
    await tester.pumpAndSettle();
    await tapInForm(tester, find.byIcon(Icons.edit_outlined));

    expect(find.text(l.requestReadyWindowHelp), findsOneWidget);
    final readyUntil = find.descendant(
      of: find.widgetWithText(AppSelectField, l.requestReadyUntil),
      matching: find.byType(InkWell),
    );
    await _scrollTo(tester, readyUntil);
    await tester.tap(readyUntil);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final quotes = backend.to('POST', _quotePath).length;
    // Kind, the envelope's photo, then the last look.
    await formNext(tester);
    await formNext(tester);
    await tester.tap(find.text(l.actionNext));
    await _tick(tester);
    expect(find.text(l.requestReviewTitle), findsOneWidget);
    final updatedQuote = backend.to('POST', _quotePath).skip(quotes).single;
    expect(
      updatedQuote.body['ready_window_end'],
      seed.readyEnd.toUtc().toIso8601String(),
    );
  });

  // -------------------------------------------------------------------------
  group('Boost is not offered while the request is being written', () {
    testWidgets('no Boost control, no Boost copy, no Boost fee', (
      tester,
    ) async {
      final l = await _pumpCreate(tester, _backend());

      for (final gone in [
        l.boostSectionTitle,
        'No Boost (€0)',
        l.boostPreset5,
        l.boostPreset10,
        l.boostPresetCustom,
        l.boostCustomAmountLabel,
        l.boostExplainer,
        l.boostTitle,
        l.boostAddAction,
        l.moneyBoostFee,
        l.moneyBoostBonus,
        l.moneyBaseReward,
      ]) {
        expect(
          find.text(gone),
          findsNothing,
          reason: 'Boost copy "$gone" is on the creation screen',
        );
      }
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.textContaining('Boost'), findsNothing);
      expect(
        (await _cardLines(tester)).map((line) => line.$1),
        isNot(contains(l.moneyBoostFee)),
      );
    });

    testWidgets('and the quote is never asked for a reward or a Boost', (
      tester,
    ) async {
      final backend = _backend();
      await _pumpCreate(tester, backend);
      final calls = backend.to('POST', _quotePath);
      expect(calls, isNotEmpty);
      for (final call in calls) {
        expect(call.body.containsKey('boost_eur_cents'), isFalse);
        expect(call.body.containsKey('chosen_reward_eur_cents'), isFalse);
      }
    });

    testWidgets('the fixed price card is three server lines and the note', (
      tester,
    ) async {
      final l = await _pumpCreate(tester, _backend());
      // The total is on the page before anything is opened.
      expect(find.text('€37.50'), findsOneWidget);
      expect(await _cardLines(tester), [
        (l.moneyTravelerReceives, '€30'),
        (l.moneyPlatformFee, '€7.50'),
        (l.moneyYouPay, '€37.50'),
      ]);
      await _scrollTo(tester, find.text(l.postingPaymentFullPriceNote));
      expect(find.text(l.postingPaymentFullPriceNote), findsOneWidget);
    });

    test('the draft omits the removed reward, deposit and Boost fields', () {
      final body = DeliveryRequestDraft(
        pickupPlaceId: 101,
        deliveryPlaceId: 202,
        readyWindowStart: DateTime.utc(2026, 10, 1, 9),
        readyWindowEnd: DateTime.utc(2026, 10, 1, 11),
        deadlineAt: DateTime.utc(2026, 10, 3, 9),
        products: const [
          ParcelProduct(
            category: 'clothing',
            subcategory: 'clothes',
            quantity: 1,
            totalWeightKg: 2.5,
            totalValueEurCents: 6000,
          ),
        ],
        title: 'Album',
        handlingNotes: '',
        fragile: false,
        itemPhotoMediaId: 9001,
        acknowledgements: const SafetyAcknowledgements(
          descriptionIsAccurate: true,
          itemIsLegal: true,
          noProhibitedGoods: true,
          declaredValueIsAccurate: true,
          customsResponsibilitiesUnderstood: true,
        ),
      ).toJson();
      expect(body['products'], [
        {
          'category': 'clothing',
          'subcategory': 'clothes',
          'quantity': 1,
          'total_weight_kg': '2.50',
          'total_value_eur_cents': 6000,
        },
      ]);
      for (final removed in [
        'boost_eur_cents',
        'sender_proposed_reward_eur_cents',
        'posting_deposit_eur_cents',
        'actual_weight_kg',
        'declared_value_eur_cents',
        'category',
      ]) {
        expect(body.containsKey(removed), isFalse, reason: removed);
      }
    });

    testWidgets('posting the form sends no reward, deposit or Boost', (
      tester,
    ) async {
      final backend = _backend()
        ..handle(
          'POST',
          _createPath,
          (_) async => FakeResponse(201, _requestFixture()),
        );
      final l = await _pumpCreate(
        tester,
        backend,
        seed: _postableSeed(),
        routed: true,
      );

      for (final ack in [
        l.requestAckCustoms,
        l.requestAckValueAccurate,
        l.requestAckNoProhibited,
        l.requestAckItemLegal,
        l.requestAckDescriptionAccurate,
      ]) {
        await _scrollBackTo(tester, find.text(ack));
        await tester.tap(find.text(ack));
        await tester.pump();
      }
      await tester.tap(find.text(l.requestPostAction));
      await _tick(tester, 600);

      final created = backend.lastTo('POST', _createPath);
      expect(created, isNotNull, reason: 'the request was never posted');
      for (final removed in [
        'boost_eur_cents',
        'sender_proposed_reward_eur_cents',
        'posting_deposit_eur_cents',
      ]) {
        expect(created!.body.containsKey(removed), isFalse, reason: removed);
      }
    });

    testWidgets('the button counts the boxes left and opens with the last', (
      tester,
    ) async {
      final backend = _backend();
      final l = await _pumpCreate(tester, backend, seed: _postableSeed());
      final acks = [
        l.requestAckDescriptionAccurate,
        l.requestAckItemLegal,
        l.requestAckNoProhibited,
        l.requestAckValueAccurate,
        l.requestAckCustoms,
      ];
      for (final (i, ack) in acks.indexed) {
        final waiting = find.widgetWithText(
          AppButton,
          l.requestTicksLeft(acks.length - i),
        );
        expect(tester.widget<AppButton>(waiting).onPressed, isNull);
        await tapInForm(tester, find.text(ack));
      }
      expect(
        tester
            .widget<AppButton>(
              find.widgetWithText(AppButton, l.requestPostAction),
            )
            .onPressed,
        isNotNull,
      );
      expect(backend.to('POST', _createPath), isEmpty);
    });

    testWidgets('rapid Post taps create one request', (tester) async {
      final release = Completer<void>();
      final backend = _backend()
        ..handle('POST', _createPath, (_) async {
          await release.future;
          return FakeResponse(201, _requestFixture());
        });
      final l = await _pumpCreate(
        tester,
        backend,
        seed: _postableSeed(),
        routed: true,
      );
      for (final ack in [
        l.requestAckCustoms,
        l.requestAckValueAccurate,
        l.requestAckNoProhibited,
        l.requestAckItemLegal,
        l.requestAckDescriptionAccurate,
      ]) {
        await _scrollBackTo(tester, find.text(ack));
        await tester.tap(find.text(ack));
        await tester.pump();
      }
      final post = find.text(l.requestPostAction);
      final action = tester
          .widget<FilledButton>(
            find.ancestor(of: post, matching: find.byType(FilledButton)),
          )
          .onPressed!;
      action();
      action();
      for (var i = 0; i < 20 && backend.to('POST', _createPath).isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(backend.to('POST', _createPath), hasLength(1));
      release.complete();
      await _tick(tester);
    });
  });

  // -------------------------------------------------------------------------
  group('the price step shows the server fixed price', () {
    testWidgets('no reward input, stepper, band or deposit choice', (
      tester,
    ) async {
      final l = await _pumpCreate(tester, _backend());
      await tapInForm(tester, find.text(l.requestDetails));
      expect(find.byType(AppAmountStepper), findsNothing);
      expect(find.byType(AppAmountField), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text(l.moneyTravelerReceives), findsWidgets);
      expect(find.text(l.moneyPlatformFee), findsWidgets);
      expect(find.text(l.moneyYouPay), findsWidgets);
    });

    testWidgets('a quote priced by size says so under the price', (
      tester,
    ) async {
      final backend = _backend(
        quote: {
          ..._quote(),
          'actual_weight_kg': '2.00',
          'volumetric_weight_kg': '5.000',
          'chargeable_weight_kg': '5.000',
        },
      );
      final l = await _pumpCreate(tester, backend);

      await _scrollTo(tester, find.text(l.sizePricingWhy));
      expect(find.text(l.sizePricingCountsAs('5 kg', '2 kg')), findsOneWidget);
      expect(find.text(l.sizePricingWhy), findsOneWidget);
    });

    testWidgets('a quote priced by weight shows no size note', (tester) async {
      final l = await _pumpCreate(tester, _backend());
      expect(find.text(l.sizePricingWhy), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  group('the quote request carries the parcel and no price choice', () {
    test(
      'the quote sends offset-aware instants for local pickup times',
      () async {
        final backend = _backend();
        final container = containerFor(backend);
        addTearDown(container.dispose);
        final readyEnd = DateTime.utc(2027, 1, 2, 9).toLocal();
        final deadline = DateTime.utc(2027, 1, 2, 18).toLocal();

        final quote = await container
            .read(requestRepositoryProvider)
            .quotePricingDraft(
              pickupPlaceId: 101,
              deliveryPlaceId: 202,
              products: const [
                ParcelProduct(
                  category: 'clothing',
                  subcategory: 'clothes',
                  quantity: 1,
                  totalWeightKg: 2.5,
                  totalValueEurCents: 6000,
                ),
              ],
              readyWindowEnd: readyEnd,
              deadlineAt: deadline,
            );

        expect(quote.travelerReward, Money.eurCents(3000));
        expect(quote.senderTotal, Money.eurCents(3750));
        final sent = backend.to('POST', _quotePath).single;
        expect(sent.body['ready_window_end'], '2027-01-02T09:00:00.000Z');
        expect(sent.body['deadline_at'], '2027-01-02T18:00:00.000Z');
        // The quote carries the product lines, not the retired singleton
        // parcel fields.
        expect(sent.body['products'], [
          {
            'category': 'clothing',
            'subcategory': 'clothes',
            'quantity': 1,
            'total_weight_kg': '2.50',
            'total_value_eur_cents': 6000,
          },
        ]);
        for (final retired in [
          'category',
          'weight_kg',
          'actual_weight_kg',
          'declared_value_eur_cents',
        ]) {
          expect(sent.body.containsKey(retired), isFalse, reason: retired);
        }
      },
    );
  });

  // -------------------------------------------------------------------------
  group('a published request is where Boost is offered', () {
    Future<L> pumpDetail(WidgetTester tester, FakeBackend backend) async {
      final container = await _signedIn(tester, backend);
      await pumpApp(
        tester,
        const RequestDetailScreen(requestId: 42),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(RequestDetailScreen)));
      final priceHeader = find.text(l.requestPriceSection);
      await _scrollTo(tester, priceHeader);
      await tester.tap(priceHeader);
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text(l.boostExplainer));
      await tester.pumpAndSettle();
      return l;
    }

    testWidgets('an open request with no Boost offers Add Boost', (
      tester,
    ) async {
      final l = await pumpDetail(tester, _publishedBackend());

      expect(find.text(l.boostAddAction), findsWidgets);
      expect(find.text(l.boostPostPublicationOnly), findsOneWidget);
      expect(find.text(l.boostPayFirst), findsOneWidget);
      expect(find.text(l.boostEditAction), findsNothing);
    });

    testWidgets('a boosted request offers Increase Boost and states it', (
      tester,
    ) async {
      final l = await pumpDetail(tester, _publishedBackend(boostCents: 500));

      expect(find.text(l.boostCurrentActive('€5')), findsOneWidget);
      expect(find.text(l.boostEditAction), findsWidgets);
      expect(find.text(l.boostAddAction), findsNothing);
    });

    testWidgets('the server can still refuse the edit, and the card says so', (
      tester,
    ) async {
      final l = await pumpDetail(
        tester,
        _publishedBackend(boostCents: 500, canEditBoost: false),
      );
      expect(find.text(l.boostNotEditable), findsOneWidget);
    });

    testWidgets('setting a Boost afterwards still works, at server prices', (
      tester,
    ) async {
      RecordedRequest? sent;
      final backend = _publishedBackend(onSetBoost: (r) => sent = r);
      final container = await _signedIn(tester, backend);
      await pumpApp(
        tester,
        const BoostScreen(requestId: 42),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(BoostScreen)));

      expect(find.text(l.boostPayFirst), findsOneWidget);
      await tester.tap(find.text(l.boostPreset5));
      await tester.pumpAndSettle();
      expect(find.text('€0.75'), findsNothing);
      await tester.tap(find.text(l.boostReview));
      await tester.pumpAndSettle();
      expect(find.text('€0.75'), findsOneWidget);
      expect(find.text('€5.75'), findsOneWidget);
      expect(find.text(l.boostCurrentActive('€5')), findsNothing);

      expect(sent, isNotNull);
      expect(sent!.body['boost_eur_cents'], 500);
    });

    testWidgets('Boost review locks selection and shows the server result', (
      tester,
    ) async {
      final release = Completer<void>();
      final backend = _publishedBackend(holdSetBoost: release.future);
      final container = await _signedIn(tester, backend);
      await pumpApp(
        tester,
        const BoostScreen(requestId: 42),
        container: container,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(BoostScreen)));
      await tester.tap(find.text(l.boostPreset5));
      await tester.pump();

      final save = find.text(l.boostReview);
      tester
          .widget<FilledButton>(
            find.ancestor(of: save, matching: find.byType(FilledButton)),
          )
          .onPressed!();
      for (
        var i = 0;
        i < 20 && backend.to('PUT', '/api/parcels/42/boost').isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(backend.to('PUT', '/api/parcels/42/boost'), hasLength(1));
      final ten = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, l.boostPreset10),
      );
      expect(ten.onSelected, isNull);
      expect(
        tester.widget<AppAmountField>(find.byType(AppAmountField)).enabled,
        isFalse,
      );

      release.complete();
      await tester.pumpAndSettle();
      expect(backend.to('PUT', '/api/parcels/42/boost'), hasLength(1));
      expect(find.text(l.boostQuoteTitle), findsOneWidget);
      expect(find.text('€5'), findsNWidgets(2));
      expect(find.text('€5.75'), findsOneWidget);
      expect(find.text(l.boostCurrentActive('€5')), findsNothing);
    });
  });
}
