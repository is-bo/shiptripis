/// UX redesign phase 2, part A: the owner's trip dashboard.
///
/// Summary figures and per-currency expected earnings, travel progress, and
/// the Deliveries · Offers · Trip details tabs, plus the draft checklist,
/// multi-stop filter, Arabic RTL at 360 px and the screenshots.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/domain/money_totals.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/common/delivery_card.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/offers/offer_deadline.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _rtlPhone = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);
const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));
const _en = Locale('en');

const _eurTotal = 8000;
const _dzdTotal = 40000;

String _future() =>
    DateTime.now().toUtc().add(const Duration(days: 10)).toIso8601String();

Map<String, dynamic> _place(int id, String name, String country) => {
  'id': id,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'iata_code': null,
  'country_code': country,
  'parent_name': '',
  'matching_locality_id': id,
  'matching_locality_name': name,
};

Map<String, dynamic> _leg({
  required int id,
  required int position,
  required String mode,
  required String from,
  required String to,
  String fromCountry = 'FR',
  String toCountry = 'DZ',
  String depart = '2026-12-22T10:00:00Z',
  String arrive = '2026-12-22T13:00:00Z',
  double capacity = 12,
  int? capacityParcels,
  bool proofRequired = false,
  String proofState = 'not_required',
  String flightNumber = '',
}) => {
  'id': id,
  'position': position,
  'mode': mode,
  'origin_place': _place(100 + id, from, fromCountry),
  'destination_place': _place(200 + id, to, toCountry),
  'depart_at': depart,
  'arrive_at': arrive,
  'capacity_kg': capacity.toStringAsFixed(2),
  'capacity_parcels': capacityParcels,
  'flight_number': flightNumber,
  'has_approved_proof': proofRequired && proofState == 'approved',
  'proof_required': proofRequired,
  'proof_state': proofState,
  'distance_meters': 300000,
  'proofs': <Object>[],
};

final _twoLegs = [
  _leg(
    id: 1,
    position: 0,
    mode: 'DRIVE',
    from: 'Paris',
    to: 'Lyon',
    capacityParcels: 3,
  ),
  _leg(
    id: 2,
    position: 1,
    mode: 'FLIGHT',
    from: 'Lyon',
    to: 'Algiers',
    fromCountry: 'FR',
    depart: '2026-12-22T15:00:00Z',
    arrive: '2026-12-22T18:00:00Z',
    proofRequired: true,
    proofState: 'approved',
    flightNumber: 'AH1006',
  ),
];

final _draftLegs = [
  _leg(
    id: 10,
    position: 0,
    mode: 'FLIGHT',
    from: 'Lyon',
    to: 'Algiers',
    proofRequired: true,
    proofState: 'missing',
    flightNumber: 'AH1006',
  ),
];

Map<String, dynamic> _journey({
  int id = 501,
  String status = 'active',
  bool editable = false,
  String? editBlockedCode = 'journey_not_editable',
  List<Map<String, dynamic>>? legs,
  String notes = 'Meet by the station',
  String startName = 'Paris',
  String endName = 'Algiers',
}) => {
  'id': id,
  'traveler_id': 42,
  'traveler_name': 'Amina Bouzid',
  'status': status,
  'notes': notes,
  'editable': editable,
  'edit_blocked_code': ?editBlockedCode,
  'published_at': editable ? null : '2026-12-01T08:00:00Z',
  'start_place': _place(501, startName, 'FR'),
  'destination_place': _place(502, endName, 'DZ'),
  'start_location': null,
  'destination_location': null,
  'legs': legs ?? _twoLegs,
};

Map<String, dynamic> _deal({
  required int id,
  required String status,
  required String senderName,
  String title = 'Winter clothes',
  String category = 'clothing',
  double? weightKg = 2.5,
  String pickup = 'Paris',
  String delivery = 'Algiers',
  int? journeyId = 501,
  int senderId = 7,
  int travelerId = 42,
  Map<String, dynamic> attention = const {},
  String? pickupConfirmedAt,
  String? deliveryConfirmedAt,
  bool openIssue = false,
  int? matchId,
  String currency = 'EUR',
  int travelerMinor = 0,
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'status': status,
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'journey_id': ?journeyId,
  'match_id': ?matchId,
  'pickup_city': pickup,
  'delivery_city': delivery,
  'counterparty': {'id': senderId, 'name': senderName},
  'parcel': {'title': title, 'category': category, 'weight_kg': weightKg},
  'open_issue': openIssue,
  'attention': {
    'can_reveal_pickup_code': false,
    'can_submit_pickup_code': false,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'can_rate': false,
    ...attention,
  },
  'terms': {
    'currency': currency,
    'is_legacy': false,
    'traveler_reward_minor': travelerMinor,
    'traveler_total_minor': travelerMinor,
  },
  'funded_at': '2026-12-01T09:00:00Z',
  'pickup_confirmed_at': pickupConfirmedAt,
  'delivery_confirmed_at': deliveryConfirmedAt,
  'activity_state': status == 'completed' ? 'completed' : 'active',
};

final _issueDeal = _deal(
  id: 301,
  status: 'picked_up',
  senderName: 'Yacine',
  title: 'Camera lens',
  category: 'electronics',
  weightKg: 1.2,
  pickup: 'Lyon',
  delivery: 'Algiers',
  openIssue: true,
  pickupConfirmedAt: '2026-12-22T09:00:00Z',
  matchId: 701,
  currency: 'DZD',
  travelerMinor: _dzdTotal,
);
final _toCollectDeal = _deal(
  id: 302,
  status: 'pickup_ready',
  senderName: 'Samir',
  title: 'Winter clothes',
  category: 'clothing',
  weightKg: 2.5,
  pickup: 'Paris',
  delivery: 'Algiers',
  attention: const {'can_submit_pickup_code': true},
  matchId: 702,
  travelerMinor: 3000,
);
final _inCareDeal = _deal(
  id: 303,
  status: 'picked_up',
  senderName: 'Nadia',
  title: 'Passport papers',
  category: 'documents',
  weightKg: null,
  pickup: 'Paris',
  delivery: 'Lyon',
  pickupConfirmedAt: '2026-12-22T09:30:00Z',
  attention: const {'can_submit_delivery_code': true},
  matchId: 703,
  travelerMinor: 2500,
);
final _awaitingDeal = _deal(
  id: 304,
  status: 'funded',
  senderName: 'Leila',
  title: 'Books',
  category: 'other',
  weightKg: 3,
  pickup: 'Paris',
  delivery: 'Algiers',
  travelerMinor: 1000,
);
final _deliveredDeal = _deal(
  id: 305,
  status: 'protection_window',
  senderName: 'Amina',
  title: 'Gift box',
  category: 'small_box',
  weightKg: 1,
  pickup: 'Paris',
  delivery: 'Algiers',
  pickupConfirmedAt: '2026-12-20T09:00:00Z',
  deliveryConfirmedAt: '2026-12-21T10:00:00Z',
  matchId: 705,
  travelerMinor: 1500,
);
final _cancelledDeal = _deal(
  id: 306,
  status: 'cancelled',
  senderName: 'Hicham',
  title: 'Cancelled parcel',
  travelerMinor: 9999,
);

final _currentDeals = [
  _issueDeal,
  _toCollectDeal,
  _inCareDeal,
  _awaitingDeal,
  _deliveredDeal,
];
final _historyDeals = [_deliveredDeal, _cancelledDeal];

Map<String, dynamic> _match({
  required int id,
  required int journeyId,
  int senderId = 7,
  int travelerId = 42,
  String senderName = 'Samir',
  String travelerName = 'Amina Bouzid',
  String parcelTitle = 'Asked parcel',
  String from = 'Paris',
  String to = 'Algiers',
  int? awaitingUserId = 42,
  int travelerTotalMinor = 3000,
  String offerStatus = 'pending',
}) => {
  'id': id,
  'parcel_id': 900 + id,
  'journey_id': journeyId,
  'deal_id': null,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'sender_name': senderName,
  'traveler_name': travelerName,
  'status': 'pending',
  'parcel': {
    'id': 900 + id,
    'kind': 'delivery',
    'title': parcelTitle,
    'category': 'documents',
    'actual_weight_kg': 2,
    'origin': {'id': 1, 'public_label': from, 'city': from},
    'destination': {'id': 2, 'public_label': to, 'city': to},
  },
  'latest_offer': {
    'id': id * 10,
    'match': id,
    'status': offerStatus,
    'awaiting_party': awaitingUserId == travelerId ? 'traveler' : 'sender',
    'awaiting_user_id': ?awaitingUserId,
    'allowed_actions': awaitingUserId == travelerId
        ? const ['accept', 'decline']
        : const <String>[],
    'expires_at': _future(),
    'currency': 'EUR',
    'traveler_reward_minor': travelerTotalMinor,
    'traveler_total_minor': travelerTotalMinor,
    'sender_total_minor': travelerTotalMinor + 500,
    'sender_total_with_boost_minor': travelerTotalMinor + 500,
    'platform_fee_minor': 500,
  },
};

final _waitingAsk = _match(
  id: 801,
  journeyId: 501,
  senderName: 'Samir',
  parcelTitle: 'Asked parcel',
);
final _otherTripAsk = _match(
  id: 802,
  journeyId: 999,
  senderName: 'Other',
  parcelTitle: 'Elsewhere parcel',
);

FakeBackend _backend({
  Map<String, dynamic>? journey,
  List<Map<String, dynamic>>? currentDeals,
  List<Map<String, dynamic>>? historyDeals,
  List<Map<String, dynamic>>? matches,
  List<Map<String, dynamic>>? compatibles,
  Map<String, dynamic>? progress,
  bool kycVerified = true,
}) => FakeBackend()
  ..on(
    'GET',
    '/api/me',
    FakeResponse(200, {
      ...meFixture(),
      'id': 42,
      'is_kyc_verified': kycVerified,
      'kyc_status': kycVerified ? 'verified' : 'unverified',
    }),
  )
  ..on('GET', '/api/journeys/501', FakeResponse(200, journey ?? _journey()))
  ..on(
    'GET',
    '/api/journeys/501/progress',
    FakeResponse(
      200,
      progress ?? {'journey_id': 501, 'status': 'active', 'legs': <Object>[]},
    ),
  )
  ..on(
    'GET',
    '/api/journeys/501/schedule-changes',
    FakeResponse(200, {'results': <Object>[]}),
  )
  ..handle(
    'GET',
    '/api/deals',
    (r) => FakeResponse(
      200,
      r.query['scope'] == 'history'
          ? (historyDeals ?? _historyDeals)
          : (currentDeals ?? _currentDeals),
    ),
  )
  ..on(
    'GET',
    '/api/matches',
    FakeResponse(200, matches ?? [_waitingAsk, _otherTripAsk]),
  )
  ..on(
    'GET',
    '/api/matches/compatible-requests',
    FakeResponse(200, {
      'count': compatibles?.length ?? 0,
      'results': compatibles ?? const <Object>[],
    }),
  )
  ..on(
    'GET',
    '/api/notifications/unread-count',
    FakeResponse(200, {'unread': 0}),
  );

List<RouteBase> _markers() => [
  marker(Routes.deal, '/deals/:id'),
  marker(Routes.dealPickup, '/deals/:id/pickup'),
  marker(Routes.chatThread, '/chat/thread/:matchId'),
  marker(Routes.negotiation, '/matches/:id'),
  marker(Routes.kyc, '/kyc'),
];

Future<L> _pump(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = _en,
  DeviceProfile device = _tall,
  GlobalKey? captureBoundary,
  List<RouteBase> extraRoutes = const [],
}) async {
  await pumpDiscovery(
    tester,
    const JourneyDetailScreen(journeyId: 501),
    backend,
    locale: locale,
    device: device,
    captureBoundary: captureBoundary,
    extraRoutes: extraRoutes,
  );
  return lookupL(locale);
}

Finder get _verticalScroll => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

Finder _cardOf(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(ParcelCard));

void main() {
  loadUxScreenshotFonts();

  test(
    'server amounts are summed per currency and never across currencies',
    () {
      final sums = sumMoneyByCurrency([
        Money.eurCents(3000),
        Money.minor(40000, 'DZD', 0),
        Money.eurCents(2500),
      ]);
      expect(sums['EUR'], Money.eurCents(5500));
      expect(sums['DZD'], Money.minor(40000, 'DZD', 0));
      expect(sums, hasLength(2));
    },
  );

  group('the published trip dashboard', () {
    testWidgets(
      'groups the five deliveries once each by stage, with figures, earnings '
      'and badges',
      (tester) async {
        final l = await _pump(tester, _backend());

        Finder figure(String name) => find.byKey(ValueKey('trip-figure-$name'));
        expect(
          find.descendant(of: figure('booked'), matching: find.text('5')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: figure('collected'), matching: find.text('3')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: figure('delivered'), matching: find.text('1')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: figure('expected'),
            matching: find.text(Money.eurCents(_eurTotal).format(_en)),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: figure('expected'),
            matching: find.text(Money.minor(_dzdTotal, 'DZD', 0).format(_en)),
          ),
          findsOneWidget,
        );

        // Group headers, in order, each with its count.
        final headers =
            [
                  l.tripGroupIssues,
                  l.tripGroupToCollect,
                  l.tripGroupInCare,
                  l.tripGroupAwaitingConfirmation,
                  l.tripGroupDelivered,
                ]
                .map((label) => find.text(l.tripGroupHeader(label, 1)))
                .toList(growable: false);
        for (final header in headers) {
          expect(header, findsOneWidget);
        }
        var lastY = -1.0;
        for (final header in headers) {
          final y = tester.getTopLeft(header).dy;
          expect(y, greaterThan(lastY));
          lastY = y;
        }

        // Each delivery appears once; the cancelled one is left out.
        for (final title in [
          'Camera lens',
          'Winter clothes',
          'Passport papers',
          'Books',
          'Gift box',
        ]) {
          expect(find.text(title), findsOneWidget, reason: title);
        }
        expect(find.text('Cancelled parcel'), findsNothing);

        // The right button on each card, and the message icon only when the
        // deal has a match.
        final issueCard = _cardOf('Camera lens');
        expect(
          find.descendant(
            of: issueCard,
            matching: find.widgetWithText(AppButton, l.nextActionViewIssue),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: issueCard,
            matching: find.byIcon(Icons.forum_outlined),
          ),
          findsOneWidget,
        );

        final collectCard = _cardOf('Winter clothes');
        expect(
          find.descendant(
            of: collectCard,
            matching: find.widgetWithText(
              AppButton,
              l.nextActionConfirmCollection,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: collectCard,
            matching: find.text(l.tripDeliveryFrom('Samir')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: collectCard,
            matching: find.text(l.situationCollectFrom('Samir')),
          ),
          findsOneWidget,
        );

        final careCard = _cardOf('Passport papers');
        expect(
          find.descendant(
            of: careCard,
            matching: find.widgetWithText(
              AppButton,
              l.nextActionConfirmDelivery,
            ),
          ),
          findsOneWidget,
        );

        final awaitingCard = _cardOf('Books');
        expect(
          find.descendant(of: awaitingCard, matching: find.byType(AppButton)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: awaitingCard,
            matching: find.byIcon(Icons.forum_outlined),
          ),
          findsNothing,
        );

        final deliveredCard = _cardOf('Gift box');
        expect(
          find.descendant(of: deliveredCard, matching: find.byType(AppButton)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: deliveredCard,
            matching: find.byIcon(Icons.forum_outlined),
          ),
          findsOneWidget,
        );

        // Badges: three deliveries need the traveler, one ask waits.
        final tabs = find.byKey(const ValueKey('trip-tabs'));
        expect(
          find.descendant(of: tabs, matching: find.text('3')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tabs, matching: find.text('1')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'after the final arrival the progress card says how many parcels are '
      'in the traveler’s care, directly under the summary',
      (tester) async {
        Map<String, dynamic> report(int id) => {
          'id': id,
          'kind': 'arrived',
          'source': 'traveler',
          'reported_at': '2026-12-22T18:30:00Z',
          'retracted_at': null,
          'can_retract': false,
          'retractable_until': null,
        };
        final progress = {
          'journey_id': 501,
          'status': 'active',
          'server_time': '2026-12-22T19:00:00Z',
          'legs': [
            {
              'leg_id': 1,
              'position': 0,
              'mode': 'DRIVE',
              'origin_name': 'Paris',
              'destination_name': 'Lyon',
              'depart_at': '2026-12-22T10:00:00Z',
              'arrive_at': '2026-12-22T13:00:00Z',
              'reports': [report(11)],
              'next_actions': <Object>[],
              'events': <Object>[],
            },
            {
              'leg_id': 2,
              'position': 1,
              'mode': 'FLIGHT',
              'origin_name': 'Lyon',
              'destination_name': 'Algiers',
              'depart_at': '2026-12-22T15:00:00Z',
              'arrive_at': '2026-12-22T18:00:00Z',
              'reports': [report(12)],
              'next_actions': <Object>[],
              'events': <Object>[],
            },
          ],
        };
        final l = await _pump(tester, _backend(progress: progress));

        final summaryY = tester
            .getTopLeft(find.byKey(const ValueKey('trip-figure-booked')))
            .dy;
        final progressY = tester.getTopLeft(find.text(l.progressTitle)).dy;
        final tabsY = tester
            .getTopLeft(find.byKey(const ValueKey('trip-tabs')))
            .dy;
        expect(summaryY, lessThan(progressY));
        expect(progressY, lessThan(tabsY));
        expect(find.text(l.tripProgressInCare(1)), findsOneWidget);
      },
    );

    testWidgets('pull to refresh re-reads the journey, deals and matches', (
      tester,
    ) async {
      final backend = _backend();
      await _pump(tester, backend);
      await tester.pumpAndSettle();
      final journeyBefore = backend.to('GET', '/api/journeys/501').length;
      final dealsBefore = backend.to('GET', '/api/deals').length;
      final matchesBefore = backend.to('GET', '/api/matches').length;

      final indicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await indicator.onRefresh();
      await tester.pumpAndSettle();

      expect(
        backend.to('GET', '/api/journeys/501').length,
        greaterThan(journeyBefore),
      );
      expect(backend.to('GET', '/api/deals').length, greaterThan(dealsBefore));
      expect(
        backend.to('GET', '/api/matches').length,
        greaterThan(matchesBefore),
      );
    });

    testWidgets('a non-owner keeps the public view without the dashboard', (
      tester,
    ) async {
      final journey = {
        ..._journey(),
        'traveler_id': 99,
        'traveler_name': 'Karim',
      };
      final backend = _backend(
        journey: journey,
        currentDeals: const [],
        historyDeals: const [],
        matches: const [],
      );
      final l = await _pump(tester, backend);
      expect(find.byKey(const ValueKey('trip-tabs')), findsNothing);
      expect(find.byKey(const ValueKey('trip-figure-booked')), findsNothing);
      expect(find.text(l.tripTabDeliveries), findsNothing);
      expect(find.text(l.journeyRouteShape), findsOneWidget);
      expect(find.text('Meet by the station'), findsOneWidget);
      expect(backend.to('GET', '/api/deals'), isEmpty);
      expect(backend.to('GET', '/api/matches'), isEmpty);
    });

    testWidgets('a delivery card opens its deal', (tester) async {
      final backend = _backend(
        currentDeals: [_toCollectDeal],
        historyDeals: const [],
        matches: const [],
      );
      await _pump(tester, backend, extraRoutes: _markers());
      await tester.tap(find.text('Winter clothes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('at deal'), findsOneWidget);
    });

    testWidgets('the primary action opens its handover screen', (tester) async {
      final backend = _backend(
        currentDeals: [_toCollectDeal],
        historyDeals: const [],
        matches: const [],
      );
      final l = await _pump(tester, backend, extraRoutes: _markers());
      await tester.tap(find.text(l.nextActionConfirmCollection));
      await tester.pumpAndSettle();
      expect(find.textContaining('at deal-pickup'), findsOneWidget);
    });

    testWidgets('the message icon opens the chat thread', (tester) async {
      final backend = _backend(
        currentDeals: [_toCollectDeal],
        historyDeals: const [],
        matches: const [],
      );
      await _pump(tester, backend, extraRoutes: _markers());
      await tester.tap(
        find.descendant(
          of: _cardOf('Winter clothes'),
          matching: find.byIcon(Icons.forum_outlined),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('at chat-thread'), findsOneWidget);
    });
  });

  group('the Offers tab', () {
    testWidgets(
      'shows the waiting ask with sender, parcel, route, earnings and '
      'deadline, and opens the negotiation',
      (tester) async {
        final l = await _pump(tester, _backend(), extraRoutes: _markers());
        await tester.tap(find.text(l.tripTabOffers));
        await tester.pumpAndSettle();

        final heading = find.text(l.offerTravelerHeading('Samir'));
        expect(heading, findsOneWidget);
        final card = find.ancestor(of: heading, matching: find.byType(AppCard));
        expect(
          find.descendant(of: card, matching: find.text('Asked parcel')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Paris')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Algiers')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text(Money.eurCents(3000).format(_en)),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.byType(OfferDeadline)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text(l.offerAwaitingYou)),
          findsOneWidget,
        );
        expect(find.text('Elsewhere parcel'), findsNothing);

        await tester.tap(heading);
        await tester.pumpAndSettle();
        expect(find.textContaining('at negotiation'), findsOneWidget);
      },
    );

    testWidgets(
      'lists compatible parcels and Find parcels opens Browse with this trip',
      (tester) async {
        final backend = _backend(
          compatibles: [compatibleRequestFixture(21, from: 'Algiers')],
        );
        final l = await _pump(tester, backend);
        await tester.tap(find.text(l.tripTabOffers));
        await tester.pumpAndSettle();

        expect(find.text(l.tripOffersCompatibleTitle), findsOneWidget);
        expect(find.text('I can carry this'), findsOneWidget);
        final browse = find.text(l.homeFindParcels);
        await tester.scrollUntilVisible(
          browse,
          300,
          scrollable: _verticalScroll.first,
        );
        await tester.tap(browse);
        await tester.pumpAndSettle();
        expect(find.textContaining('at browse-requests'), findsOneWidget);
        expect(find.textContaining('journey: 501'), findsOneWidget);
      },
    );
  });

  group('the Deliveries tab', () {
    testWidgets('a multi-stop trip filters by stop', (tester) async {
      final l = await _pump(tester, _backend());
      for (final city in ['all', 'Paris', 'Lyon', 'Algiers']) {
        expect(find.byKey(ValueKey('trip-stop-$city')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('trip-stop-all')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trip-stop-Lyon')));
      await tester.pumpAndSettle();

      // Lyon is the pickup stop of the issue and the delivery stop of the
      // parcel in care.
      expect(find.text('Camera lens'), findsOneWidget);
      expect(find.text('Passport papers'), findsOneWidget);
      expect(find.text('Winter clothes'), findsNothing);
      expect(find.text('Books'), findsNothing);
      expect(find.text('Gift box'), findsNothing);
      expect(
        find.text(l.tripGroupHeader(l.tripGroupIssues, 1)),
        findsOneWidget,
      );
      expect(
        find.text(l.tripGroupHeader(l.tripGroupInCare, 1)),
        findsOneWidget,
      );
      expect(
        find.text(l.tripGroupHeader(l.tripGroupToCollect, 1)),
        findsNothing,
      );
      expect(
        find.text(l.tripGroupHeader(l.tripGroupDelivered, 1)),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('trip-stop-all')));
      await tester.pumpAndSettle();
      expect(find.text('Winter clothes'), findsOneWidget);
      expect(find.text('Gift box'), findsOneWidget);
    });

    testWidgets('a one-leg trip shows no stop filter', (tester) async {
      final oneLeg = _journey(
        legs: [
          _leg(
            id: 1,
            position: 0,
            mode: 'FLIGHT',
            from: 'Paris',
            to: 'Algiers',
            proofRequired: true,
            proofState: 'approved',
          ),
        ],
      );
      await _pump(tester, _backend(journey: oneLeg));
      expect(find.byKey(const ValueKey('trip-stop-all')), findsNothing);
    });

    testWidgets('with no deliveries it points to Offers and Find parcels', (
      tester,
    ) async {
      final backend = _backend(
        currentDeals: const [],
        historyDeals: const [],
        matches: const [],
      );
      final l = await _pump(tester, backend);
      expect(find.text(l.tripDeliveriesEmptyTitle), findsOneWidget);
      expect(find.text(l.tripDeliveriesEmptyBody), findsOneWidget);
      expect(find.text(l.tripViewOffersAction), findsOneWidget);
      expect(find.text(l.homeFindParcels), findsOneWidget);

      await tester.tap(find.text(l.tripViewOffersAction));
      await tester.pumpAndSettle();
      expect(find.text(l.tripOffersCompatibleTitle), findsOneWidget);
    });

    testWidgets('EUR and DZD earnings are shown separately', (tester) async {
      final eur = _deal(
        id: 401,
        status: 'pickup_ready',
        senderName: 'Samir',
        title: 'Winter clothes',
        attention: const {'can_submit_pickup_code': true},
        travelerMinor: 3000,
      );
      final dzd = _deal(
        id: 402,
        status: 'picked_up',
        senderName: 'Nadia',
        title: 'Camera lens',
        pickupConfirmedAt: '2026-12-22T09:30:00Z',
        attention: const {'can_submit_delivery_code': true},
        currency: 'DZD',
        travelerMinor: 40000,
      );
      final closed = _deal(
        id: 403,
        status: 'cancelled',
        senderName: 'Hicham',
        title: 'Cancelled parcel',
        travelerMinor: 9999,
      );
      final backend = _backend(
        currentDeals: [eur, dzd],
        historyDeals: [closed],
        matches: const [],
      );
      await _pump(tester, backend);
      final expected = find.byKey(const ValueKey('trip-figure-expected'));
      expect(
        find.descendant(
          of: expected,
          matching: find.text(Money.eurCents(3000).format(_en)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: expected,
          matching: find.text(Money.minor(40000, 'DZD', 0).format(_en)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: expected,
          matching: find.text(Money.eurCents(9999).format(_en)),
        ),
        findsNothing,
      );
    });
  });

  group('a draft trip', () {
    testWidgets('shows the checklist first, no tabs and the publish footer', (
      tester,
    ) async {
      final backend = _backend(
        journey: _journey(
          status: 'draft',
          editable: true,
          editBlockedCode: null,
          legs: _draftLegs,
          notes: '',
          startName: 'Lyon',
        ),
        currentDeals: const [],
        historyDeals: const [],
        matches: const [],
        kycVerified: false,
      );
      final l = await _pump(
        tester,
        backend,
        device: _phone,
        extraRoutes: _markers(),
      );

      expect(find.text(l.journeyPublish), findsOneWidget);
      expect(find.text(l.kycRequiredForJourney), findsOneWidget);
      expect(find.text(l.kycStartAction), findsOneWidget);
      expect(find.text(l.journeyLegsNeedProofTitle), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(l.kycRequiredForJourney)).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const ValueKey('trip-figure-booked')))
              .dy,
        ),
      );

      expect(find.byKey(const ValueKey('trip-tabs')), findsNothing);
      expect(find.text(l.tripTabDeliveries), findsNothing);
      expect(find.text(l.tripTabOffers), findsNothing);
      expect(find.text(l.tripTabDetails), findsNothing);

      await tester.scrollUntilVisible(
        find.text(l.journeyRouteShape),
        300,
        scrollable: _verticalScroll.first,
      );
      expect(find.text(l.journeyRouteShape), findsOneWidget);
    });
  });

  group('Arabic right-to-left at 360 x 760, 1.3x text', () {
    testWidgets('the published dashboard, Offers and Trip details fit', (
      tester,
    ) async {
      final l = await _pump(
        tester,
        _backend(compatibles: [compatibleRequestFixture(21)]),
        locale: const Locale('ar'),
        device: _rtlPhone,
      );
      expect(
        Directionality.of(tester.element(find.byType(JourneyDetailScreen))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.drag(_verticalScroll.first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      final offersTab = find.text(l.tripTabOffers);
      await tester.scrollUntilVisible(
        offersTab,
        200,
        scrollable: _verticalScroll.first,
      );
      await tester.ensureVisible(offersTab);
      await tester.pumpAndSettle();
      await tester.tap(offersTab);
      await tester.pumpAndSettle();
      expect(find.text(l.tripOffersCompatibleTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, -1400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.drag(_verticalScroll.first, const Offset(0, 5000));
      await tester.pumpAndSettle();
      final detailsTab = find.text(l.tripTabDetails);
      await tester.scrollUntilVisible(
        detailsTab,
        200,
        scrollable: _verticalScroll.first,
      );
      await tester.ensureVisible(detailsTab);
      await tester.pumpAndSettle();
      await tester.tap(detailsTab);
      await tester.pumpAndSettle();
      expect(find.text(l.journeyRouteShape), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, -1800));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the draft checklist fits', (tester) async {
      final backend = _backend(
        journey: _journey(
          status: 'draft',
          editable: true,
          editBlockedCode: null,
          legs: _draftLegs,
          notes: '',
          startName: 'Lyon',
        ),
        currentDeals: const [],
        historyDeals: const [],
        matches: const [],
        kycVerified: false,
      );
      await _pump(
        tester,
        backend,
        locale: const Locale('ar'),
        device: _rtlPhone,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('screenshots', () {
    testWidgets('trip dashboard and draft', (tester) async {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        final boundary = GlobalKey();
        await _pump(
          tester,
          _backend(),
          locale: locale,
          device: _phone,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(
          tester,
          boundary,
          'trip-dashboard-${locale.languageCode}',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }

      final draftBoundary = GlobalKey();
      await _pump(
        tester,
        _backend(
          journey: _journey(
            status: 'draft',
            editable: true,
            editBlockedCode: null,
            legs: _draftLegs,
            notes: '',
            startName: 'Lyon',
          ),
          currentDeals: const [],
          historyDeals: const [],
          matches: const [],
          kycVerified: false,
        ),
        device: _phone,
        captureBoundary: draftBoundary,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, draftBoundary, 'trip-draft-en');
    });

    testWidgets('trip offers in English', (tester) async {
      final boundary = GlobalKey();
      final l = await _pump(
        tester,
        _backend(compatibles: [compatibleRequestFixture(21, from: 'Algiers')]),
        device: _phone,
        captureBoundary: boundary,
      );
      await tester.tap(find.text(l.tripTabOffers));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'trip-offers-en');
    });
  });
}

Future<void> _openTripTab(WidgetTester tester, String label) async {
  final tab = find.text(label);
  if (tab.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      tab,
      200,
      scrollable: _verticalScroll.first,
      maxScrolls: 80,
    );
  } else {
    await tester.ensureVisible(tab.first);
  }
  await tester.pumpAndSettle();
  await tester.tap(tab.first);
  await tester.pumpAndSettle();
}

/// The owner's trip dashboard, one screen per tab.
List<UxMatrixScreen> uxTripDashboardMatrixScreens() => [
  UxMatrixScreen(
    name: 'Trip dashboard · Deliveries',
    pump: (tester, device, locale) async {
      await _pump(tester, _backend(), locale: locale, device: device);
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.nextActionViewIssue),
  ),
  UxMatrixScreen(
    name: 'Trip dashboard · Offers',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        _backend(compatibles: [compatibleRequestFixture(21)]),
        locale: locale,
        device: device,
      );
      await _openTripTab(tester, lookupL(locale).tripTabOffers);
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.homeFindParcels),
  ),
  UxMatrixScreen(
    name: 'Trip dashboard · Trip details',
    pump: (tester, device, locale) async {
      await _pump(tester, _backend(), locale: locale, device: device);
      await _openTripTab(tester, lookupL(locale).tripTabDetails);
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.journeyCancel),
  ),
];
