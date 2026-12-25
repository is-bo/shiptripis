/// UX redesign phase 2, part A: the owner's trip dashboard.
///
/// The trip page says one thing and lists the parcels, what needs a hand
/// first; the asks and the trip's details (figures, per-currency expected
/// earnings, progress steps) are one press away. Plus the draft checklist, the
/// multi-stop filter, Arabic RTL at 360 px and the screenshots.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/money/money.dart';
import 'package:shiptrip/domain/money_totals.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/offers/offer_deadline.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/trip_page.dart';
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

Finder _rowOf(int dealId) => find.byKey(ValueKey('trip-delivery-$dealId'));

Finder _inRow(int dealId, String text) => find.descendant(
  of: _rowOf(dealId),
  matching: find.textContaining(text, findRichText: true),
);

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
      'lists the five deliveries once each, what needs a hand first, and says '
      'who, what and where they stand',
      (tester) async {
        final l = await _pump(tester, _backend());

        // One parcel is left to collect, so that is what the page is about.
        expect(find.text(l.tripToCollectTitle(1)), findsOneWidget);

        // The problem, the one to collect, the one in the traveler's care;
        // then the ones that wait on someone else; then the delivered ones.
        final waiting = find.text(
          l.tripGroupHeader(l.tripGroupAwaitingConfirmation, 1),
        );
        final delivered = find.text(l.tripGroupHeader(l.tripGroupDelivered, 1));
        var lastY = -1.0;
        for (final item in [
          _rowOf(301),
          _rowOf(302),
          _rowOf(303),
          waiting,
          _rowOf(304),
          delivered,
          _rowOf(305),
        ]) {
          expect(item, findsOneWidget);
          final y = tester.getTopLeft(item).dy;
          expect(y, greaterThan(lastY));
          lastY = y;
        }
        for (final title in [
          'Camera lens',
          'Winter clothes',
          'Passport papers',
          'Books',
          'Gift box',
        ]) {
          expect(find.textContaining(title), findsOneWidget, reason: title);
        }
        expect(find.textContaining('Cancelled parcel'), findsNothing);

        expect(_inRow(301, l.situationProblemReported), findsOneWidget);
        expect(_inRow(301, l.tripDeliveryFrom('Yacine')), findsOneWidget);
        expect(_inRow(302, 'Samir'), findsOneWidget);
        expect(_inRow(303, l.tripYouHaveIt), findsOneWidget);
        expect(_inRow(304, l.situationWaitingSenderRecipient), findsOneWidget);
        expect(_inRow(305, l.situationDeliveredPayoutPending), findsOneWidget);

        // The ask that waits for an answer says so above the parcels.
        final asks = find.byKey(const ValueKey('trip-requests'));
        expect(
          find.descendant(
            of: asks,
            matching: find.text(l.tripCardAsksWaiting(1)),
          ),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(asks).dy,
          lessThan(tester.getTopLeft(_rowOf(301)).dy),
        );
      },
    );

    testWidgets('the details page has the figures and the earnings', (
      tester,
    ) async {
      final l = await _pump(tester, _backend());
      await openTripDetails(tester);

      expect(find.textContaining(l.tripParcelsCount(5)), findsOneWidget);
      expect(find.textContaining(l.tripCollectedCount(3)), findsOneWidget);
      expect(find.textContaining(l.tripDeliveredCount(1)), findsOneWidget);
      expect(find.text(Money.eurCents(_eurTotal).format(_en)), findsOneWidget);
      expect(
        find.text(Money.minor(_dzdTotal, 'DZD', 0).format(_en)),
        findsOneWidget,
      );
    });

    testWidgets(
      'after the final arrival the page turns to giving, and the details say '
      'how many parcels are in the traveler’s care, under the figures',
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

        expect(find.text(l.tripToGiveTitle(1)), findsOneWidget);
        expect(
          find.widgetWithText(AppButton, l.tripGiveParcel('Passport papers')),
          findsOneWidget,
        );

        await openTripDetails(tester);
        final heroY = tester.getTopLeft(find.text(l.tripYouWillEarn).first).dy;
        final progressRow = find.byKey(const ValueKey('trip-progress-row'));
        final progressRowY = tester.getTopLeft(progressRow).dy;
        expect(heroY, lessThan(progressRowY));
        await tester.tap(progressRow);
        await tester.pumpAndSettle();
        expect(find.text(l.progressTitle), findsOneWidget);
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
      expect(find.byKey(const ValueKey('trip-requests')), findsNothing);
      expect(find.byTooltip(l.tripTabDetails), findsNothing);
      expect(find.text(l.tripTabDetails), findsNothing);
      expect(find.text(l.journeyRouteShape), findsOneWidget);
      expect(find.text('Meet by the station'), findsOneWidget);
      expect(backend.to('GET', '/api/deals'), isEmpty);
      expect(backend.to('GET', '/api/matches'), isEmpty);
    });

    testWidgets('a delivery row opens its deal', (tester) async {
      final backend = _backend(
        currentDeals: [_toCollectDeal],
        historyDeals: const [],
        matches: const [],
      );
      await _pump(tester, backend, extraRoutes: _markers());
      await tester.tap(_rowOf(302));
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
      await tester.tap(
        find.widgetWithText(AppButton, l.tripWithPerson('Samir')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('at deal-pickup'), findsOneWidget);
    });

    testWidgets('a meet-by limit shows Meet by with day and time', (
      tester,
    ) async {
      final deal = {
        ..._toCollectDeal,
        'agreed_pickup_at': '2026-12-22T10:00:00Z',
      };
      final l = await _pump(tester, _backend(currentDeals: [deal]));
      final formatted = LocaleFormats.dateTime(
        _en,
        DateTime.utc(2026, 12, 22, 10),
      );
      expect(_inRow(302, l.parcelMeetBy(formatted)), findsOneWidget);
      expect(_inRow(302, 'Paris'), findsOneWidget);
    });
  });

  group('the requests page', () {
    testWidgets(
      'shows the waiting ask with sender, parcel, route, earnings and '
      'deadline, and opens the negotiation',
      (tester) async {
        final l = await _pump(tester, _backend(), extraRoutes: _markers());
        await openTripRequests(tester);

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
        await openTripRequests(tester);

        expect(find.text(l.tripOffersCompatibleTitle), findsOneWidget);
        expect(find.text('I can carry this'), findsOneWidget);
        final browse = find.text(l.tripFindParcels);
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

  group('the parcels on the trip page', () {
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
      expect(_rowOf(301), findsOneWidget);
      expect(_rowOf(303), findsOneWidget);
      expect(_rowOf(302), findsNothing);
      expect(_rowOf(304), findsNothing);
      expect(_rowOf(305), findsNothing);
      expect(
        find.text(l.tripGroupHeader(l.tripGroupDelivered, 1)),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('trip-stop-all')));
      await tester.pumpAndSettle();
      expect(_rowOf(302), findsOneWidget);
      expect(_rowOf(305), findsOneWidget);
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

    testWidgets(
      'with no deliveries it points to the requests and to Find parcels',
      (tester) async {
        final backend = _backend(
          currentDeals: const [],
          historyDeals: const [],
          matches: const [],
        );
        final l = await _pump(tester, backend);
        expect(find.text(l.tripNoParcelsTitle), findsOneWidget);
        expect(find.text(l.tripNoParcelsBody), findsOneWidget);
        expect(find.text(l.tripFindParcels), findsOneWidget);

        await openTripRequests(tester);
        expect(find.text(l.tripOffersCompatibleTitle), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await openTripDetails(tester);
        expect(find.text(l.tripParcelsCount(0)), findsOneWidget);
        expect(find.text('€0'), findsNothing);
      },
    );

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
      await openTripDetails(tester);
      expect(find.text(Money.eurCents(3000).format(_en)), findsOneWidget);
      expect(
        find.text(Money.minor(40000, 'DZD', 0).format(_en)),
        findsOneWidget,
      );
      expect(find.text(Money.eurCents(9999).format(_en)), findsNothing);
    });

    testWidgets(
      'a waiting schedule change hides the change row and keeps the card',
      (tester) async {
        final backend = _backend()
          ..on(
            'GET',
            '/api/journeys/501/schedule-changes',
            const FakeResponse(200, {
              'results': [
                {
                  'id': 3,
                  'status': 'pending_senders',
                  'waiting_for': 1,
                  'legs': [
                    {
                      'leg_id': 2,
                      'position': 1,
                      'mode': 'FLIGHT',
                      'origin_name': 'Lyon',
                      'destination_name': 'Algiers',
                      'origin_time_zone': 'Europe/Paris',
                      'destination_time_zone': 'Africa/Algiers',
                      'depart_at_before': '2026-12-27T14:30:00Z',
                      'depart_at_after': '2026-12-27T16:30:00Z',
                      'arrive_at_before': '2026-12-27T17:00:00Z',
                      'arrive_at_after': '2026-12-27T19:00:00Z',
                      'changed': true,
                    },
                  ],
                  'parcels': [
                    {
                      'deal_id': 301,
                      'tracking_number': 'WSL-7K3M9QXD',
                      'material': true,
                      'consent_state': 'pending',
                    },
                  ],
                },
              ],
            }),
          );
        final l = await _pump(tester, backend);
        await openTripDetails(tester);
        expect(
          find.byKey(const ValueKey('trip-change-times-row')),
          findsNothing,
        );
        expect(find.text(l.scheduleWithdrawAction), findsOneWidget);
      },
    );
  });

  group('a draft trip', () {
    testWidgets('shows the checklist first, no asks and the publish footer', (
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
      expect(find.text(l.tripPublishTicket), findsOneWidget);
      expect(find.byKey(const ValueKey('trip-requests')), findsNothing);

      await openTripDetails(tester);
      expect(find.text(l.tripYouWillEarn), findsNothing);
      expect(find.text(l.journeyDraftNextSteps), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(l.journeyEditTitle),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(l.journeyEditTitle), findsOneWidget);
    });
  });

  testWidgets('a draft that goes live by itself says so and has no publish '
      'button', (tester) async {
    final backend = _backend(
      journey: {
        ..._journey(
          status: 'draft',
          editable: true,
          editBlockedCode: null,
          legs: _draftLegs,
          notes: '',
          startName: 'Lyon',
        ),
        'auto_publish': true,
      },
      currentDeals: const [],
      historyDeals: const [],
      matches: const [],
      kycVerified: false,
    );
    final l = await _pump(tester, backend, device: _phone);
    expect(find.text(l.tripAutoPublishChecklistBody), findsOneWidget);
    expect(find.text(l.journeyPublish), findsNothing);
    final choice = find.byKey(const ValueKey('trip-auto-publish'));
    await tester.scrollUntilVisible(
      choice,
      200,
      scrollable: _verticalScroll.first,
    );
    expect(tester.widget<SwitchListTile>(choice).value, isTrue);

    await openTripDetails(tester);
    expect(find.text(l.journeyDraftNextStepsAuto), findsOneWidget);
  });

  group('Arabic right-to-left at 360 x 760, 1.3x text', () {
    testWidgets('the trip page, the requests and the details fit', (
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
      await openTripRequests(tester);
      expect(find.text(l.tripOffersCompatibleTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.last, const Offset(0, -1400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final back = MaterialLocalizations.of(
        tester.element(find.byType(Scaffold).last),
      ).backButtonTooltip;
      await tester.tap(find.byTooltip(back).last);
      await tester.pumpAndSettle();
      await openTripDetails(tester);
      await tester.scrollUntilVisible(
        find.text(l.journeyCancel),
        200,
        scrollable: _verticalScroll.last,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.last, const Offset(0, -1800));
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
      await _pump(
        tester,
        _backend(compatibles: [compatibleRequestFixture(21, from: 'Algiers')]),
        device: _phone,
        captureBoundary: boundary,
      );
      await openTripRequests(tester);
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'trip-offers-en');
    });
  });
}

/// The owner's trip dashboard, one screen per page.
List<UxMatrixScreen> uxTripDashboardMatrixScreens() => [
  UxMatrixScreen(
    name: 'Trip dashboard',
    pump: (tester, device, locale) async {
      await _pump(tester, _backend(), locale: locale, device: device);
    },
    primary: (_, l, _) =>
        find.widgetWithText(AppButton, l.tripWithPerson('Samir')),
  ),
  UxMatrixScreen(
    name: 'Trip dashboard · Requests',
    pump: (tester, device, locale) async {
      await _pump(
        tester,
        _backend(compatibles: [compatibleRequestFixture(21)]),
        locale: locale,
        device: device,
      );
      await openTripRequests(tester);
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.tripFindParcels),
  ),
  UxMatrixScreen(
    name: 'Trip dashboard · Trip details',
    pump: (tester, device, locale) async {
      await _pump(tester, _backend(), locale: locale, device: device);
      await openTripDetails(tester);
    },
    primary: (_, l, _) => find.byKey(const ValueKey('trip-cancel-row')),
  ),
];
