/// UX redesign phase 3A: the offer decision, the payment screens, the
/// recipient form and the published-parcel success screen.
///
/// Every amount comes from the server fixture; the app must render it as
/// published, gate every action on `allowed_actions`, never announce a parcel
/// as published before the server confirms it, and return to the same offer
/// after fixing a prerequisite.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/common/parcel_context.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/payment_screen.dart';
import 'package:shiptrip/features/deals/recipient_screen.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/requests/checkout_section.dart';
import 'package:shiptrip/features/requests/posting_payment_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart' show marker;
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _large = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);

const _reward = 5000;
const _fee = 1250;
const _total = 6250;

String _eur(int cents, Locale locale) => Money.eurCents(cents).format(locale);

String _future() =>
    DateTime.now().toUtc().add(const Duration(days: 5)).toIso8601String();

// ---------------------------------------------------------------------------
// Offer fixtures
// ---------------------------------------------------------------------------

Map<String, dynamic> _offer({
  required bool viewerIsSender,
  String status = 'pending',
  List<String>? actions,
  String? respondedAt,
}) => {
  'id': 5,
  'match': 77,
  'tracking_number': 'WSL-7K3M9QXD',
  'proposed_by': 'sender',
  'proposer_id': viewerIsSender ? 42 : 99,
  'economics_version': 'v1_eur',
  'currency': 'EUR',
  'boost_terms_status': status == 'pending' ? 'provisional' : 'unavailable',
  if (viewerIsSender) ...{
    'sender_total_minor': _total,
    'sender_total_with_boost_minor': status == 'pending' ? _total : null,
  } else ...{
    'traveler_reward_minor': _reward,
    'boost_amount_minor': status == 'pending' ? 0 : null,
    'boost_traveler_bonus_minor': status == 'pending' ? 0 : null,
    'traveler_total_minor': status == 'pending' ? _reward : null,
  },
  'status': status,
  'note': '',
  'expires_at': status == 'pending' ? _future() : null,
  'created_at': '2026-12-17T09:00:00Z',
  'responded_at': respondedAt,
  'awaiting_party': status == 'pending' ? 'traveler' : null,
  'awaiting_user_id': status == 'pending' ? (viewerIsSender ? 99 : 42) : null,
  'allowed_actions':
      actions ??
      switch (status) {
        'pending' =>
          viewerIsSender ? const ['withdraw'] : const ['accept', 'decline'],
        _ => const <String>[],
      },
};

Map<String, dynamic> _match({
  required bool viewerIsSender,
  required Map<String, dynamic> offer,
  String status = 'pending',
  int? dealId,
}) => {
  'id': 77,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'deal_id': dealId,
  'sender_id': viewerIsSender ? 42 : 99,
  'traveler_id': viewerIsSender ? 99 : 42,
  'sender_name': viewerIsSender ? 'Amina' : 'Sarah',
  'traveler_name': viewerIsSender ? 'Karim' : 'Amina',
  'status': status,
  'tracking_number': 'WSL-7K3M9QXD',
  'latest_offer': offer,
  'parcel': {
    'id': 12,
    'kind': 'delivery',
    'title': 'Winter clothes',
    'category': 'clothing',
    'actual_weight_kg': '2.50',
    'origin': {
      'id': 1,
      'public_label': 'Paris',
      'city': 'Paris',
      'country_code': 'FR',
    },
    'destination': {
      'id': 2,
      'public_label': 'Algiers',
      'city': 'Algiers',
      'country_code': 'DZ',
    },
  },
};

FakeBackend _negotiationBackend({
  required bool viewerIsSender,
  required Map<String, dynamic> Function() offer,
  String Function()? matchStatus,
  int? dealId,
  FakeHandler? accept,
  FakeHandler? decline,
  FakeHandler? withdraw,
}) {
  final backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle(
      'GET',
      '/api/matches/77',
      (_) => FakeResponse(
        200,
        _match(
          viewerIsSender: viewerIsSender,
          offer: offer(),
          status: matchStatus?.call() ?? 'pending',
          dealId: dealId,
        ),
      ),
    )
    ..handle(
      'GET',
      '/api/matches/77/offers',
      (_) => FakeResponse(200, [offer()]),
    );
  if (accept != null) backend.handle('POST', '/api/offers/5/accept', accept);
  if (decline != null) {
    backend.handle('POST', '/api/offers/5/decline', decline);
  }
  if (withdraw != null) {
    backend.handle('POST', '/api/offers/5/withdraw', withdraw);
  }
  return backend;
}

Future<void> _pumpOffer(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
  bool routed = false,
  List<RouteBase> extraRoutes = const [],
  GlobalKey? captureBoundary,
}) async {
  await pumpApp(
    tester,
    const NegotiationScreen(matchId: 77),
    container: containerFor(backend),
    locale: locale,
    device: device,
    routed: routed,
    extraRoutes: extraRoutes,
    captureBoundary: captureBoundary,
  );
  await tester.pumpAndSettle();
}

L _offerL(WidgetTester tester) =>
    L.of(tester.element(find.byType(NegotiationScreen)));

Future<void> _confirmAccept(WidgetTester tester, L l) async {
  await tester.tap(find.widgetWithText(AppButton, l.offerYes));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(TextButton, l.offerAccept));
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------
// Posting payment fixtures
// ---------------------------------------------------------------------------

Map<String, dynamic> _place(int id, String name, String country) => {
  'id': id,
  'country_code': country,
  'place_type': 'locality',
  'name': name,
  'display_label': name,
  'parent_name': '',
  'matching_locality_id': {'id': id, 'name': name},
};

Map<String, dynamic> _requestJson({String status = 'awaiting_deposit'}) => {
  'id': 77,
  'sender_id': 42,
  'target_traveler_id': null,
  'kind': 'delivery',
  'status': status,
  'schema_version': 3,
  'title': 'Winter clothes',
  'description': '',
  'category': 'clothing',
  'fragile': false,
  'handling_notes': '',
  'actual_weight_kg': '2.50',
  'declared_value_eur_cents': 0,
  'is_boosted': false,
  'ready_window_start': _future(),
  'ready_window_end': _future(),
  'deadline_at': _future(),
  'media': <Object>[],
  'item_photo_media_id': null,
  'pickup_location': null,
  'delivery_location': null,
  'pickup_place': _place(11, 'Paris', 'FR'),
  'delivery_place': _place(22, 'Algiers', 'DZ'),
  'tracking_number': 'WSL-7K3M9QXD',
};

Map<String, dynamic> _priceJson() => const {
  'currency': 'EUR',
  'economics': {'sender_total_minor': _total},
  'pricing_version': 'v1',
  'actual_weight_kg': '2.50',
  'volumetric_weight_kg': '1.50',
  'chargeable_weight_kg': '2.50',
};

Map<String, dynamic> _orderJson({
  String status = 'pending',
  int paid = 0,
  String checkoutState = 'ready',
  List<Map<String, dynamic>> attempts = const [],
}) => {
  'public_reference': 'pub-ref',
  'purpose': 'posting_deposit',
  'status': status,
  'currency': 'EUR',
  'amount_eur_cents': _total,
  'deposit_credit_eur_cents': 0,
  'paid_eur_cents': paid,
  'outstanding_eur_cents': _total - paid,
  'delivery_request_id': 77,
  'tracking_number': 'WSL-7K3M9QXD',
  'checkout_state': checkoutState,
  'attempts': attempts,
  'refunds': <Object>[],
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'settlement_currency': 'EUR',
      'settlement_amount_minor': _total - paid,
      'settlement_amount_exponent': 2,
      'supports_guest_payment': false,
    },
  ],
  'settlement': {
    'is_settled': status == 'paid',
    'purpose': 'posting_deposit',
    'currency': 'EUR',
    'amount_eur_cents': _total,
    'paid_eur_cents': paid,
    'remaining_eur_cents': _total - paid,
  },
};

Map<String, dynamic> _attempt({String status = 'processing'}) => {
  'id': 3,
  'provider': 'stripe',
  'status': status,
  'amount_eur_cents': _total,
  'payment_currency': 'EUR',
  'is_guest_payment': false,
  'failure_code': '',
  'expires_at': '2099-01-01T00:00:00Z',
};

Map<String, dynamic> _dealOrder({
  String status = 'pending',
  int paid = 0,
  int refunded = 0,
}) => {
  'public_reference': 'deal-ref',
  'purpose': 'deal_balance',
  'status': status,
  'currency': 'EUR',
  'amount_eur_cents': 8750,
  'deposit_credit_eur_cents': 6250,
  'paid_eur_cents': paid,
  'refunded_eur_cents': refunded,
  'outstanding_eur_cents': 8750 - 6250 - paid,
  'deal_id': 7,
  'checkout_state': 'ready',
  'attempts': <Object>[],
  'refunds': <Object>[],
  'providers': [
    {
      'provider': 'stripe',
      'available': true,
      'payment_currency': 'EUR',
      'settlement_currency': 'EUR',
      'settlement_amount_minor': 8750 - 6250 - paid,
      'settlement_amount_exponent': 2,
      'supports_guest_payment': false,
    },
  ],
};

FakeBackend _dealPaymentBackend(Map<String, dynamic> order) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/deals/7', FakeResponse(200, _dealJson(recipient: true)))
  ..on(
    'GET',
    '/api/deals/7/payment',
    FakeResponse(200, {
      'deal_id': 7,
      'deal_status': 'payment_required',
      'currency': 'EUR',
      'sender_total_with_boost_eur_cents': 8750,
      'order': order,
    }),
  )
  ..on('GET', '/api/payments/orders/deal-ref', FakeResponse(200, order));

FakeBackend _postingBackend({
  required Map<String, dynamic> Function() order,
  required Map<String, dynamic> Function() request,
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..handle('GET', '/api/parcels/77', (_) => FakeResponse(200, request()))
  ..handle(
    'GET',
    '/api/parcels/77/posting-deposit',
    (_) => FakeResponse(200, {
      'request_status': (request()['status'] as String),
      'order': order(),
      'price': _priceJson(),
    }),
  )
  ..handle(
    'GET',
    '/api/payments/orders/pub-ref',
    (_) => FakeResponse(200, order()),
  );

// ---------------------------------------------------------------------------
// Recipient / delivery fixtures
// ---------------------------------------------------------------------------

Finder _recipientField(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(AppTextField)),
  matching: find.byType(TextFormField),
);

Map<String, dynamic> _dealJson({required bool recipient}) => {
  'id': 7,
  'match_id': 77,
  'delivery_request_id': 55,
  'journey_id': 9,
  'sender_id': 42,
  'traveler_id': 99,
  'status': 'funded',
  'activity_state': 'active',
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'pickup_city': 'Paris',
  'delivery_city': 'Algiers',
  'counterparty': {'id': 99, 'name': 'Karim'},
  'parcel': {
    'title': 'Winter clothes',
    'category': 'clothing',
    'weight_kg': '2.5',
  },
  'tracking_number': 'WSL-7K3M9QXD',
  'open_issue': false,
  'funded_at': '2026-12-17T09:00:00Z',
  'pickup_confirmed_at': null,
  'delivery_code_available_at': null,
  'delivery_confirmed_at': null,
  'route': null,
  'recipient': recipient
      ? {
          'full_name': 'Yacine Haddad',
          'email': 'yacine@example.com',
          'phone': '',
          'delivery_note': '',
          'communication_language': 'en',
          'revision': 1,
          'updated_at': '2026-12-17T09:10:00Z',
        }
      : null,
  'handover': {
    'deal_status': 'funded',
    'in_delivery_code_buffer': false,
    'pickup': {'exists': true, 'status': 'active'},
    'delivery': {'exists': false, 'status': 'unknown'},
    'can_reveal_pickup_code': recipient,
    'can_submit_pickup_code': false,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'traveler_can_view_delivery_code': false,
  },
  'ratings': {
    'deal_id': 7,
    'state': 'expired',
    'viewer_role': 'sender',
    'window_open': false,
    'can_rate': false,
    'submitted': false,
    'counterparty_submitted': false,
    'both_sides_submitted': false,
    'allowed_tags': <String>[],
    'ratings': <Object>[],
  },
};

FakeBackend _recipientBackend({required void Function() onSaved}) {
  var saved = false;
  late final FakeBackend backend;
  backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle(
      'GET',
      '/api/deals/7',
      (_) => FakeResponse(200, _dealJson(recipient: saved)),
    )
    ..handle('PUT', '/api/deals/7/recipient', (_) {
      saved = true;
      onSaved();
      return FakeResponse(200, {'deal': _dealJson(recipient: true)});
    })
    ..on(
      'GET',
      '/api/deals/7/problems',
      const FakeResponse(200, {
        'deal_id': 7,
        'tracking_number': 'WSL-7K3M9QXD',
        'viewer_role': 'sender',
        'no_show_kind': 'traveler_no_show',
        'can_report_no_show': false,
        'no_show_reason': 'pickup_time_not_reached',
        'no_show_available_at': null,
        'reportable_kinds': <String>[],
        'claimable_kinds': <String>[],
        'photo_kinds': <String>[],
        'results': <Object>[],
      }),
    )
    ..on(
      'GET',
      '/api/deals/7/schedule-change',
      const FakeResponse(200, {
        'deal_id': 7,
        'tracking_number': null,
        'change': null,
      }),
    );
  return backend;
}

void main() {
  loadUxScreenshotFonts();

  group('the traveler decides on the offer', () {
    testWidgets('shows the server earn amount and declines with confirmation', (
      tester,
    ) async {
      var current = _offer(viewerIsSender: false);
      final backend = _negotiationBackend(
        viewerIsSender: false,
        offer: () => current,
        decline: (_) {
          current = _offer(
            viewerIsSender: false,
            status: 'declined',
            respondedAt: '2026-12-17T10:00:00Z',
          );
          return FakeResponse(200, current);
        },
      );
      await _pumpOffer(tester, backend, locale: const Locale('en'));
      final l = _offerL(tester);

      expect(find.text(l.offerTravelerHeading('Sarah')), findsOneWidget);
      expect(find.text(l.offerYouEarn), findsOneWidget);
      expect(find.text(_eur(_reward, const Locale('en'))), findsOneWidget);
      expect(find.text(l.offerAcceptTravelerBody), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.offerYes), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.offerNo), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.offerWithdraw), findsNothing);
      await tester.scrollUntilVisible(
        find.text(l.requestDetails),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text(l.offerHistoryTitle), findsOneWidget);

      await tester.tap(find.widgetWithText(AppButton, l.offerNo));
      await tester.pumpAndSettle();
      expect(find.text(l.offerDeclineConfirmTitle), findsOneWidget);
      expect(find.text(l.offerDeclineConfirmBody), findsOneWidget);
      expect(l.offerDeclineConfirmBody, contains('closes for this trip'));
      await tester.tap(find.text(l.offerDecline).last);
      await tester.pumpAndSettle();

      expect(backend.lastTo('POST', '/api/offers/5/decline')!.body, isEmpty);
      expect(find.text(l.offerStatusDeclined), findsWidgets);
      expect(find.widgetWithText(AppButton, l.offerYes), findsNothing);
      expect(find.widgetWithText(AppButton, l.offerNo), findsNothing);
    });

    testWidgets('acceptance blocked by payout currency offers the fix and '
        'returns to the same offer', (tester) async {
      final backend = _negotiationBackend(
        viewerIsSender: false,
        offer: () => _offer(viewerIsSender: false),
        accept: (_) => const FakeResponse(409, {
          'code': 'payment_currency_not_accepted',
          'detail': 'Refused.',
        }),
      );
      await _pumpOffer(
        tester,
        backend,
        routed: true,
        extraRoutes: [
          marker(Routes.profilePayoutMethods, '/profile/payout-methods'),
        ],
      );
      final l = _offerL(tester);
      await _confirmAccept(tester, l);

      expect(find.text(l.offerPaymentCurrencyTitle), findsOneWidget);
      expect(find.text(l.offerPaymentCurrencyTraveler), findsOneWidget);
      expect(find.text(l.offerChoosePayoutCurrency), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(find.text(l.offerChoosePayoutCurrency));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('at ${Routes.profilePayoutMethods}'),
        findsOneWidget,
      );

      final reads = backend.to('GET', '/api/matches/77').length;
      GoRouter.of(
        tester.element(
          find.textContaining('at ${Routes.profilePayoutMethods}'),
        ),
      ).pop();
      await tester.pumpAndSettle();

      expect(find.byType(NegotiationScreen), findsOneWidget);
      expect(find.text(l.offerTravelerHeading('Sarah')), findsOneWidget);
      expect(find.text(l.offerPaymentCurrencyTraveler), findsNothing);
      expect(backend.to('GET', '/api/matches/77').length, greaterThan(reads));
    });

    testWidgets('acceptance blocked by identity check offers openKyc', (
      tester,
    ) async {
      final backend = _negotiationBackend(
        viewerIsSender: false,
        offer: () => _offer(viewerIsSender: false),
        accept: (_) => const FakeResponse(409, {
          'code': 'incompatible_candidate',
          'detail': 'Refused.',
          'rejection_codes': ['traveler_kyc_current'],
        }),
      );
      await _pumpOffer(
        tester,
        backend,
        routed: true,
        extraRoutes: [marker(Routes.kyc, '/kyc')],
      );
      final l = _offerL(tester);
      await _confirmAccept(tester, l);

      expect(find.text(l.offerIdentityTitle), findsOneWidget);
      expect(find.text(l.offerIdentityTraveler), findsOneWidget);
      await tester.tap(find.text(l.kycStartAction));
      await tester.pumpAndSettle();
      expect(find.textContaining('at ${Routes.kyc}'), findsOneWidget);
    });
  });

  group('the sender waits on the offer', () {
    testWidgets('shows only the amount paid with no fee or reward, and '
        'withdraws', (tester) async {
      var current = _offer(viewerIsSender: true);
      final backend = _negotiationBackend(
        viewerIsSender: true,
        offer: () => current,
        withdraw: (_) {
          current = _offer(
            viewerIsSender: true,
            status: 'withdrawn',
            respondedAt: '2026-12-17T10:00:00Z',
          );
          return FakeResponse(200, current);
        },
      );
      await _pumpOffer(tester, backend);
      final l = _offerL(tester);

      expect(find.text(l.offerWaitingForAnswer('Karim')), findsOneWidget);
      expect(find.byType(ParcelContextHeader), findsOneWidget);
      expect(find.textContaining('Traveler receives'), findsNothing);
      expect(find.widgetWithText(AppButton, l.offerWithdraw), findsOneWidget);
      expect(find.text(l.offerWithdraw), findsOneWidget);

      await tester.tap(find.text(l.requestDetails));
      await tester.pumpAndSettle();
      expect(find.text(l.offerYouPaid), findsOneWidget);
      expect(find.text(_eur(_total, const Locale('en'))), findsOneWidget);
      expect(find.textContaining('Traveler receives'), findsNothing);
      expect(find.textContaining('Wassla fee'), findsNothing);
      expect(find.text(_eur(_reward, const Locale('en'))), findsNothing);
      expect(find.text(_eur(_fee, const Locale('en'))), findsNothing);

      await tester.tap(find.widgetWithText(AppButton, l.offerWithdraw));
      await tester.pumpAndSettle();
      expect(backend.lastTo('POST', '/api/offers/5/withdraw'), isNotNull);
      expect(find.text(l.offerStatusWithdrawn), findsWidgets);
      expect(find.widgetWithText(AppButton, l.offerWithdraw), findsNothing);
    });

    testWidgets('an expired request sends the sender to another traveler', (
      tester,
    ) async {
      final backend = _negotiationBackend(
        viewerIsSender: true,
        offer: () => _offer(viewerIsSender: true, status: 'expired'),
      );
      await _pumpOffer(
        tester,
        backend,
        routed: true,
        extraRoutes: [
          marker(Routes.requestDiscovery, '/requests/:id/discovery'),
        ],
      );
      final l = _offerL(tester);

      expect(find.text(l.offerExpiredTitle), findsOneWidget);
      expect(find.text(l.offerExpiredBodySender), findsOneWidget);
      expect(find.text(l.offerExpiredActionSender), findsOneWidget);
      expect(find.widgetWithText(AppButton, l.offerWithdraw), findsNothing);

      await tester.tap(find.text(l.offerExpiredActionSender));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('at request-discovery {id: 12}'),
        findsOneWidget,
      );
    });

    testWidgets('an accepted offer opens its delivery', (tester) async {
      final backend = _negotiationBackend(
        viewerIsSender: false,
        offer: () => _offer(viewerIsSender: false, status: 'accepted'),
        matchStatus: () => 'accepted',
        dealId: 7,
      );
      await _pumpOffer(
        tester,
        backend,
        routed: true,
        extraRoutes: [marker(Routes.deal, '/deals/:id')],
      );
      final l = _offerL(tester);

      expect(find.text(l.offerAcceptedTitle), findsOneWidget);
      expect(find.text(l.offerAgreeWhereWhen), findsOneWidget);
      expect(
        find.widgetWithText(AppButton, l.chatWith('Sarah')),
        findsOneWidget,
      );
      await tester.tap(find.text(l.offerSeeDelivery));
      await tester.pumpAndSettle();
      expect(find.textContaining('at deal {id: 7}'), findsOneWidget);
    });
  });

  group('payment screens', () {
    testWidgets(
      'a posting payment that took money answers paid and left with no fee',
      (tester) async {
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(
            _postingBackend(
              order: () => _orderJson(paid: 500),
              request: () => _requestJson(),
            ),
          ),
          device: _phone,
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));

        expect(find.text(l.moneyYouPay), findsWidgets);
        expect(find.text(l.paymentSummaryAlreadyPaid), findsOneWidget);
        expect(find.text(l.moneyRemainingToPay), findsNWidgets(2));
        expect(find.textContaining('Traveler receives'), findsNothing);
        expect(find.textContaining('Wassla fee'), findsNothing);
        expect(find.text(_eur(_reward, const Locale('en'))), findsNothing);
        expect(find.text(_eur(_fee, const Locale('en'))), findsNothing);
        expect(
          find.text(l.paymentPayAction(_eur(_total - 500, const Locale('en')))),
          findsOneWidget,
        );
      },
    );

    testWidgets('a posting payment answers the total with no split caption', (
      tester,
    ) async {
      final backend = _postingBackend(
        order: () => _orderJson(),
        request: () => _requestJson(),
      );
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.byType(ParcelContextHeader), findsOneWidget);
      String eur(int cents) => _eur(cents, const Locale('en'));
      final hero = tester.widget<MoneyHero>(find.byType(MoneyHero));
      expect(hero.label, l.moneyYouPay);
      expect(hero.caption, isNull);
      expect(find.text(l.paymentSummaryAlreadyPaid), findsNothing);
      expect(find.textContaining('Wassla fee'), findsNothing);
      expect(find.textContaining(eur(_reward)), findsNothing);
      expect(find.textContaining(eur(_fee)), findsNothing);
      expect(find.text(l.paymentPayAction(eur(_total))), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a deal boost payment answers total, paid and left with no fee or bonus',
      (tester) async {
        await pumpApp(
          tester,
          const DealPaymentScreen(dealId: 7),
          container: containerFor(_dealPaymentBackend(_dealOrder())),
          device: _phone,
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));

        expect(find.text(l.paymentPayWhatIsLeftTitle), findsOneWidget);
        expect(find.text(l.paymentLeftToPay), findsOneWidget);
        expect(
          find.text(l.paymentAlreadyPaidOfTotal('€62.50', '€87.50')),
          findsOneWidget,
        );
        await tester.tap(find.text(l.requestDetails));
        await tester.pumpAndSettle();
        expect(find.byType(ParcelContextHeader), findsOneWidget);
        expect(find.text(l.moneyDepositPaid), findsOneWidget);
        expect(find.text(l.moneyBoostBonus), findsNothing);
        expect(find.textContaining('Boost fee'), findsNothing);
        expect(find.textContaining('Wassla fee'), findsNothing);
        expect(find.textContaining('€70'), findsNothing);
        expect(find.textContaining('€50'), findsNothing);
        expect(
          find.text(l.paymentPayAction(_eur(2500, const Locale('en')))),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a refunded deal balance is a clear refund state', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const DealPaymentScreen(dealId: 7),
        container: containerFor(
          _dealPaymentBackend(
            _dealOrder(status: 'refund_pending', refunded: 8750),
          ),
        ),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.paymentStatusRefundPending), findsOneWidget);
      expect(find.text(l.paymentRefundPendingBody), findsOneWidget);
      expect(find.byType(CheckoutSection), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('processing is never shown as booked or published', (
      tester,
    ) async {
      final backend = _postingBackend(
        order: () =>
            _orderJson(checkoutState: 'settling', attempts: [_attempt()]),
        request: () => _requestJson(),
      );
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.payResultStillCheckingTitle), findsOneWidget);
      expect(find.text(l.publishedTitle), findsNothing);
      expect(find.text(l.publishedBody), findsNothing);
      expect(find.text(l.guestPaidTitle), findsNothing);
      expect(find.text(l.payResultAlreadyCompleteTitle), findsNothing);
      expect(find.text(l.requestFindTraveler), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the published success appears only after the server confirms '
        'publication', (tester) async {
      var requestStatus = 'awaiting_deposit';
      final backend = _postingBackend(
        order: () => _orderJson(status: 'paid', paid: _total),
        request: () => _requestJson(status: requestStatus),
      );
      final container = containerFor(backend);
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        container: container,
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      // Paid, but the request is not published yet: no success screen.
      expect(find.text(l.publishedTitle), findsNothing);
      expect(find.text(l.publishedBody), findsNothing);
      expect(find.text(l.requestFindTraveler), findsNothing);
      expect(find.text(l.paymentSuccessViewRequestAction), findsOneWidget);

      requestStatus = 'open';
      final live = container.read(liveUpdatesProvider)..bindAccount(42);
      live.ingest({
        'type': 'payment.captured',
        'event_id': 'published-77',
        'payload': {'request_id': 77},
      }, source: LiveEventSource.websocket);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(find.text(l.publishedTitle), findsOneWidget);
      expect(find.text(l.publishedBody), findsOneWidget);
      expect(find.text(l.requestFindTraveler), findsOneWidget);
      expect(find.text(l.publishedViewParcelAction), findsOneWidget);
      expect(find.text(l.paymentSuccessViewRequestAction), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('refund pending and refunded are clear states', (tester) async {
      for (final (status, expected) in [
        ('refund_pending', 'paymentStatusRefundPending'),
        ('refunded', 'paymentStatusRefunded'),
      ]) {
        final backend = _postingBackend(
          order: () {
            final json = _orderJson(paid: _total);
            json['status'] = status;
            json['refunded_eur_cents'] = _total;
            return json;
          },
          request: () => _requestJson(status: 'cancelled'),
        );
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(backend),
          device: _phone,
        );
        await tester.pumpAndSettle();
        final l = lookupL(const Locale('en'));
        expect(
          find.text(
            expected == 'paymentStatusRefundPending'
                ? l.paymentStatusRefundPending
                : l.paymentStatusRefunded,
          ),
          findsOneWidget,
          reason: status,
        );
        expect(find.byType(CheckoutSection), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('an expired payment is an explicit state', (tester) async {
      final backend = _postingBackend(
        order: () {
          final json = _orderJson();
          json['status'] = 'cancelled';
          return json;
        },
        request: () => _requestJson(status: 'expired'),
      );
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.paymentExpiredTitle), findsOneWidget);
      expect(find.text(l.paymentExpiredBody), findsOneWidget);
      expect(find.byType(CheckoutSection), findsNothing);
    });
  });

  group('recipient', () {
    testWidgets('asks who receives the parcel and returns to the refreshed '
        'delivery screen', (tester) async {
      var saves = 0;
      final backend = _recipientBackend(onSaved: () => saves++);
      final container = containerFor(backend);
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      await pumpApp(
        tester,
        const RecipientScreen(dealId: 7),
        container: container,
        device: _phone,
        routed: true,
        extraRoutes: [
          GoRoute(
            path: '/deals/:id',
            name: Routes.deal,
            builder: (_, state) =>
                DealScreen(dealId: int.parse(state.pathParameters['id']!)),
          ),
        ],
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.recipientTitle), findsOneWidget);
      expect(l.recipientTitle, 'Who receives it?');
      expect(find.text(l.recipientStepEmailTitle), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(
        find.text(l.recipientNeverGiveToTraveler('Karim')),
        findsOneWidget,
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, 400));
      await tester.pumpAndSettle();

      await tester.enterText(_recipientField(l.recipientName), 'Yacine Haddad');
      await tester.enterText(
        _recipientField(l.recipientEmail),
        'yacine@example.com',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.recipientSave));
      await tester.pumpAndSettle();

      expect(saves, 1);
      expect(find.byType(RecipientScreen), findsNothing);
      expect(find.byType(DealScreen), findsOneWidget);
      expect(find.text(l.readyGive('Karim')), findsOneWidget);
      expect(find.text(l.readyWithSender('Karim')), findsOneWidget);
      expect(backend.to('GET', '/api/deals/7').length, greaterThanOrEqualTo(2));
    });
  });

  group('English and Arabic RTL at 360 x 760, text scale 1.3', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      final rtl = language == 'ar';

      testWidgets('offer screens fit in $language', (tester) async {
        for (final viewerIsSender in [false, true]) {
          final backend = _negotiationBackend(
            viewerIsSender: viewerIsSender,
            offer: () => _offer(viewerIsSender: viewerIsSender),
          );
          await _pumpOffer(tester, backend, locale: locale, device: _large);
          final l = _offerL(tester);
          expect(
            Directionality.of(tester.element(find.byType(NegotiationScreen))),
            rtl ? TextDirection.rtl : TextDirection.ltr,
          );
          if (viewerIsSender) {
            expect(find.text(l.offerWaitingForAnswer('Karim')), findsOneWidget);
            expect(
              find.widgetWithText(AppButton, l.offerWithdraw),
              findsOneWidget,
            );
          } else {
            expect(find.text(l.offerYouEarn), findsOneWidget);
            expect(find.widgetWithText(AppButton, l.offerYes), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      });

      testWidgets('payment screen fits in $language', (tester) async {
        final backend = _postingBackend(
          order: () => _orderJson(),
          request: () => _requestJson(),
        );
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(backend),
          locale: locale,
          device: _large,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);
        final header = find.byType(ParcelContextHeader);
        expect(header, findsOneWidget);
        expect(
          Directionality.of(tester.element(header)),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(
          find.text(l.paymentPayAction(_eur(_total, locale))),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('published success fits in $language', (tester) async {
        final backend = _postingBackend(
          order: () => _orderJson(status: 'paid', paid: _total),
          request: () => _requestJson(status: 'open'),
        );
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(backend),
          locale: locale,
          device: _large,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);
        final title = find.text(l.publishedTitle);
        expect(title, findsOneWidget);
        expect(
          Directionality.of(tester.element(title)),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(l.publishedBody), findsOneWidget);
        expect(find.text(l.requestFindTraveler), findsOneWidget);
        expect(
          find.text(l.publishedViewParcelAction, skipOffstage: false),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('recipient form fits in $language', (tester) async {
        final backend = _recipientBackend(onSaved: () {});
        final container = containerFor(backend);
        addTearDown(container.dispose);
        await launchPumped(tester, container);
        await pumpApp(
          tester,
          const RecipientScreen(dealId: 7),
          container: container,
          locale: locale,
          device: _large,
        );
        await tester.pumpAndSettle();
        final l = lookupL(locale);
        final title = find.text(l.recipientTitle);
        expect(title, findsOneWidget);
        expect(
          Directionality.of(tester.element(title)),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(find.text(l.recipientStepEmailTitle), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('screenshots', () {
    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);

      testWidgets('offer traveler $language', (tester) async {
        final boundary = GlobalKey();
        await _pumpOffer(
          tester,
          _negotiationBackend(
            viewerIsSender: false,
            offer: () => _offer(viewerIsSender: false),
          ),
          locale: locale,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'offer-traveler-$language');
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('published $language', (tester) async {
        final boundary = GlobalKey();
        final backend = _postingBackend(
          order: () => _orderJson(status: 'paid', paid: _total),
          request: () => _requestJson(status: 'open'),
        );
        await pumpApp(
          tester,
          const PostingPaymentScreen(requestId: 77),
          container: containerFor(backend),
          locale: locale,
          device: _phone,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'published-$language');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('offer sender en', (tester) async {
      final boundary = GlobalKey();
      await _pumpOffer(
        tester,
        _negotiationBackend(
          viewerIsSender: true,
          offer: () => _offer(viewerIsSender: true),
        ),
        captureBoundary: boundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'offer-sender-en');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('recipient en', (tester) async {
      final boundary = GlobalKey();
      final backend = _recipientBackend(onSaved: () {});
      final container = containerFor(backend);
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      await pumpApp(
        tester,
        const RecipientScreen(dealId: 7),
        container: container,
        device: _phone,
        captureBoundary: boundary,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'recipient-en');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

/// Offer, posting payment, published success and recipient.
List<UxMatrixScreen> uxOfferPaymentMatrixScreens() => [
  UxMatrixScreen(
    name: 'Offer traveler',
    pump: (tester, device, locale) => _pumpOffer(
      tester,
      _negotiationBackend(
        viewerIsSender: false,
        offer: () => _offer(viewerIsSender: false),
      ),
      locale: locale,
      device: device,
    ),
    primary: (_, l, locale) => find.widgetWithText(AppButton, l.offerYes),
  ),
  UxMatrixScreen(
    name: 'Offer sender',
    pump: (tester, device, locale) => _pumpOffer(
      tester,
      _negotiationBackend(
        viewerIsSender: true,
        offer: () => _offer(viewerIsSender: true),
      ),
      locale: locale,
      device: device,
    ),
    primary: (_, l, _) => find.widgetWithText(AppButton, l.offerWithdraw),
  ),
  UxMatrixScreen(
    name: 'Posting payment',
    pump: (tester, device, locale) async {
      final backend = _postingBackend(
        order: () => _orderJson(),
        request: () => _requestJson(),
      );
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        container: containerFor(backend),
        locale: locale,
        device: device,
      );
      await tester.pumpAndSettle();
    },
    primary: (_, l, locale) => find.widgetWithText(
      AppButton,
      l.paymentPayAction(_eur(_total, locale)),
    ),
  ),
  UxMatrixScreen(
    name: 'Published success',
    pump: (tester, device, locale) async {
      final backend = _postingBackend(
        order: () => _orderJson(status: 'paid', paid: _total),
        request: () => _requestJson(status: 'open'),
      );
      await pumpApp(
        tester,
        const PostingPaymentScreen(requestId: 77),
        container: containerFor(backend),
        locale: locale,
        device: device,
      );
      await tester.pumpAndSettle();
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.requestFindTraveler),
  ),
  UxMatrixScreen(
    name: 'Recipient',
    pump: (tester, device, locale) async {
      final backend = _recipientBackend(onSaved: () {});
      await pumpApp(
        tester,
        const RecipientScreen(dealId: 7),
        container: containerFor(backend),
        locale: locale,
        device: device,
      );
      await tester.pumpAndSettle();
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.recipientSave),
  ),
];
