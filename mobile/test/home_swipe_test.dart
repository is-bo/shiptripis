/// Home's horizontal swipe row of live trips and parcels (H1–H4).
///
/// Covers ordering, the 10-card cap, every title and strip, button routes,
/// matches loading/failed honesty, Arabic RTL order, single-card full width,
/// 320 px @ 1.6x Arabic and landscape with equal card heights, vertical scroll
/// and pull-to-refresh starting on a card, zero rebuilds/requests on swipe,
/// and shared Earth disc caching.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/design/earth.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/home/home_trip.dart';
import 'package:shiptrip/features/journeys/trip_requests_page.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _narrowAr = DeviceProfile(
  name: '320x640 @1.6',
  size: Size(320, 640),
  textScale: 1.6,
);
const _landscape = DeviceProfile(name: '844x390', size: Size(844, 390));

final _now = DateTime.utc(2026, 12, 20, 12);

Map<String, dynamic> _place(int id, String name, String cc, String zone) => {
  'id': id,
  'country_code': cc,
  'place_type': 'locality',
  'name': name,
  'display_label': name,
  'time_zone': zone,
  'matching_locality': {'id': id, 'name': name},
};

Map<String, dynamic> _trip({
  required int id,
  String status = 'active',
  String from = 'Montréal',
  String fromCc = 'CA',
  String fromZone = 'America/Toronto',
  String to = 'Algiers',
  String toCc = 'DZ',
  String toZone = 'Africa/Algiers',
  DateTime? depart,
  DateTime? arrive,
  String mode = 'FLIGHT',
}) {
  final dep = depart ?? DateTime.utc(2026, 12, 25, 15, 37);
  final arr = arrive ?? dep.add(const Duration(hours: 8));
  return {
    'id': id,
    'traveler_id': 42,
    'status': status,
    'start_place': _place(id * 10 + 1, from, fromCc, fromZone),
    'destination_place': _place(id * 10 + 2, to, toCc, toZone),
    'legs': [
      {
        'id': id * 100,
        'position': 0,
        'mode': mode,
        'depart_at': dep.toIso8601String(),
        'arrive_at': arr.toIso8601String(),
      },
    ],
  };
}

Map<String, dynamic> _request({
  required int id,
  String status = 'open',
  String title = 'Medicine',
  String category = 'medicine',
  String from = 'Montréal',
  String fromCc = 'CA',
  String to = 'Jijel',
  String toCc = 'DZ',
  DateTime? deadline,
  bool deadlinePassed = false,
}) => {
  'id': id,
  'sender_id': 42,
  'status': status,
  'schema_version': 3,
  'title': title,
  'handling_notes': '',
  'category': category,
  'fragile': false,
  'media': const <Object>[],
  'pickup_place': _place(id * 10 + 1, from, fromCc, 'America/Toronto'),
  'delivery_place': _place(id * 10 + 2, to, toCc, 'Africa/Algiers'),
  'deadline_at': (deadline ?? DateTime.utc(2026, 12, 28, 12)).toIso8601String(),
  'deadline_passed': deadlinePassed,
};

Map<String, dynamic> _deal({
  required int id,
  required String status,
  int senderId = 42,
  int travelerId = 99,
  int? journeyId,
  int? matchId,
  int? requestId,
  String title = 'Medicine',
  String category = 'medicine',
  String from = 'Montréal',
  String fromCc = 'CA',
  String to = 'Algiers',
  String toCc = 'DZ',
  String? counterparty = 'Test',
  bool verified = false,
  String mode = 'FLIGHT',
  DateTime? depart,
  DateTime? arrive,
  DateTime? agreedPickupAt,
  Map<String, dynamic> attention = const {},
}) {
  final dep = depart ?? DateTime.utc(2026, 12, 25, 15, 37);
  final arr = arrive ?? dep.add(const Duration(hours: 8));
  return {
    'id': id,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'status': status,
    'activity_state': 'active',
    'is_legacy': false,
    'leg_allocations': const <Object>[],
    'journey_id': ?journeyId,
    'match_id': ?matchId,
    'delivery_request_id': ?requestId,
    'pickup_city': from,
    'delivery_city': to,
    'pickup_country_code': fromCc,
    'delivery_country_code': toCc,
    'agreed_pickup_at': agreedPickupAt?.toIso8601String(),
    'parcel': {'title': title, 'category': category},
    if (counterparty != null)
      'counterparty': {
        'id': senderId == 42 ? travelerId : senderId,
        'name': counterparty,
        'identity_verified': verified,
      },
    'legs': [
      {
        'leg_id': id * 10,
        'position': 0,
        'mode': mode,
        'depart_at': dep.toIso8601String(),
        'arrive_at': arr.toIso8601String(),
        'origin': {
          'kind': 'place',
          'name': from,
          'display_label': from,
          'country_code': fromCc,
          'time_zone': 'America/Toronto',
        },
        'destination': {
          'kind': 'place',
          'name': to,
          'display_label': to,
          'country_code': toCc,
          'time_zone': 'Africa/Algiers',
        },
      },
    ],
    'attention': {
      'can_reveal_pickup_code': false,
      'can_submit_pickup_code': false,
      'can_reveal_delivery_code': false,
      'can_submit_delivery_code': false,
      'can_rate': false,
      ...attention,
    },
  };
}

List<RouteBase> _extraRoutes() => [
  marker(Routes.requestDetail, '/requests/:id'),
  marker(Routes.requestPayment, '/requests/:id/payment'),
  marker(Routes.deal, '/deals/:id'),
  marker(Routes.chatThread, '/chat/thread/:matchId'),
  marker(Routes.negotiation, '/matches/:id'),
];

Future<void> _pumpHome(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
  bool settle = true,
}) => pumpDiscovery(
  tester,
  const HomeScreen(),
  backend,
  locale: locale,
  device: device,
  now: () => _now,
  settle: settle,
  extraRoutes: _extraRoutes(),
);

FakeBackend _tenCardBackend() {
  final journeys = [
    for (var i = 1; i <= 6; i++)
      _trip(id: i, to: 'City $i', depart: DateTime.utc(2026, 12, 21 + i, 10)),
  ];
  final requests = [
    for (var i = 1; i <= 6; i++)
      _request(
        id: 100 + i,
        title: 'Parcel $i',
        to: 'Town $i',
        deadline: DateTime.utc(2026, 12, 21 + i, 18),
      ),
  ];
  return discoveryBackend()
    ..on('GET', '/api/journeys', FakeResponse(200, journeys))
    ..on('GET', '/api/parcels', FakeResponse(200, requests));
}

void main() {
  group('one card vs carousel', () {
    testWidgets('one card has no dots and fills the page width', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 1)]))
        ..matchCounts(journeys: {1: 0});
      await _pumpHome(tester, backend);

      expect(find.byKey(const ValueKey('home-card-row')), findsNothing);
      expect(find.bySemanticsLabel('1 of 1'), findsNothing);
      final card = tester.getRect(find.byType(HomeJourneyTrip));
      expect(card.left, AppSpace.gutter);
      expect(card.right, _phone.size.width - AppSpace.gutter);
      expect(find.text('Your trip to Algiers'), findsOneWidget);
      expect(find.text('Leaving on Dec 25 at 10:37'), findsOneWidget);
      expect(find.text('No parcel yet'), findsOneWidget);
      expect(find.text('Find one'), findsOneWidget);
    });

    testWidgets(
      '10-card cap, zero card rebuilds, single Earth paint, zero requests on swipe',
      (tester) async {
        resetEarthDiscCache();
        final backend = _tenCardBackend();
        final cardBuilds = <String, int>{};
        final previousPrint = debugPrint;
        debugPrintRebuildDirtyWidgets = true;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message == null) return;
          for (final match in RegExp(
            r"(?:HomeJourneyTrip|HomeParcelTrip)-\[<'([^']+)'>\]",
          ).allMatches(message)) {
            final key = match.group(1)!;
            cardBuilds[key] = (cardBuilds[key] ?? 0) + 1;
          }
        };

        try {
          await _pumpHome(tester, backend);

          final trips = tester.widgetList(find.byType(HomeJourneyTrip)).length;
          final parcels = tester.widgetList(find.byType(HomeParcelTrip)).length;
          expect(
            trips + parcels,
            10,
            reason: 'capped at 10 cards from 12 items',
          );
          expect(find.bySemanticsLabel('1 of 10'), findsOneWidget);
          expect(
            earthDiscPaintCount,
            1,
            reason: 'all 10 cards reuse one painted Earth disc',
          );

          final requestsBefore = backend.requests.length;
          final swipeRebuilds = <String>[];
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message == null) return;
            if (message.contains('HomeJourneyTrip') ||
                message.contains('HomeParcelTrip') ||
                message.contains('HomeScreen')) {
              swipeRebuilds.add(message);
            }
          };

          final row = find.byKey(const ValueKey('home-card-row'));
          for (var step = 0; step < 9; step++) {
            await tester.drag(row, const Offset(-300, 0));
            await tester.pumpAndSettle();
          }

          expect(find.bySemanticsLabel('10 of 10'), findsOneWidget);
          expect(
            cardBuilds.values,
            everyElement(lessThanOrEqualTo(1)),
            reason: 'no card may be built more than once: $cardBuilds',
          );
          expect(
            earthDiscPaintCount,
            1,
            reason:
                'swiping through all 10 cards never repaints the Earth disc',
          );
          expect(
            swipeRebuilds,
            isEmpty,
            reason: 'swiping must not rebuild cards or Home: $swipeRebuilds',
          );
          expect(
            backend.requests.length,
            requestsBefore,
            reason: 'swiping must send no HTTP request',
          );
          expect(tester.takeException(), isNull);
        } finally {
          debugPrintRebuildDirtyWidgets = false;
          debugPrint = previousPrint;
        }
      },
    );

    testWidgets(
      "only the first card's plane flies in, the others stand in place",
      (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/journeys',
            FakeResponse(200, [
              _trip(
                id: 1,
                status: 'in_progress',
                to: 'Paris',
                depart: _now.subtract(const Duration(hours: 1)),
                arrive: _now.add(const Duration(hours: 2)),
              ),
              _trip(
                id: 2,
                status: 'active',
                to: 'Lyon',
                depart: _now.add(const Duration(days: 2)),
              ),
            ]),
          )
          ..on(
            'GET',
            '/api/journeys/1/progress',
            const FakeResponse(200, {'journey_id': 1, 'legs': <Object>[]}),
          )
          ..on(
            'GET',
            '/api/deals',
            FakeResponse(200, [
              _deal(
                id: 3,
                status: 'in_transit',
                title: 'Coat',
                to: 'Rome',
                depart: _now.subtract(const Duration(hours: 1)),
                arrive: _now.add(const Duration(hours: 2)),
              ),
            ]),
          )
          ..on(
            'GET',
            '/api/deals/3',
            FakeResponse(
              200,
              _deal(
                id: 3,
                status: 'in_transit',
                title: 'Coat',
                to: 'Rome',
                depart: _now.subtract(const Duration(hours: 1)),
                arrive: _now.add(const Duration(hours: 2)),
              ),
            ),
          );

        await _pumpHome(tester, backend);
        Finder flyIn(String key) => find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(TweenAnimationBuilder<double>),
        );
        double progress(String key) => tester
            .widget<EarthEdge>(
              find.descendant(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(EarthEdge),
              ),
            )
            .line
            .progress;
        expect(flyIn('home-trip-1'), findsOneWidget);
        expect(flyIn('home-parcel-3'), findsNothing);
        expect(flyIn('home-trip-2'), findsNothing);
        expect(progress('home-parcel-3'), closeTo(1 / 3, 0.01));
        expect(progress('home-trip-2'), 0);

        await tester.drag(
          find.byKey(const ValueKey('home-card-row')),
          const Offset(-300, 0),
        );
        await tester.pump();
        expect(flyIn('home-parcel-3'), findsNothing);
        await tester.pumpAndSettle();
      },
    );
  });

  group('ordering and mixed trips and parcels', () {
    testWidgets('happening now first, then waiting for member, then by date', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/journeys',
          FakeResponse(200, [
            // Tier 2, later departure (Dec 29)
            _trip(id: 30, to: 'Lyon', depart: DateTime.utc(2026, 12, 29, 10)),
            // Tier 1, has parcel to collect (Dec 27)
            _trip(
              id: 20,
              to: 'Marseille',
              depart: DateTime.utc(2026, 12, 27, 10),
            ),
            // Tier 0, under way now
            _trip(
              id: 10,
              status: 'in_progress',
              to: 'Paris',
              depart: _now.subtract(const Duration(hours: 1)),
              arrive: _now.add(const Duration(hours: 2)),
            ),
          ]),
        )
        ..on(
          'GET',
          '/api/journeys/10/progress',
          const FakeResponse(200, {'journey_id': 10, 'legs': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/parcels',
          FakeResponse(200, [
            // Tier 2, earlier deadline (Dec 26)
            _request(
              id: 40,
              title: 'Books',
              to: 'Oran',
              deadline: DateTime.utc(2026, 12, 26, 12),
            ),
            // Tier 1, unpaid (Dec 24)
            _request(
              id: 50,
              status: 'awaiting_deposit',
              title: 'Laptop',
              to: 'Tunis',
              deadline: DateTime.utc(2026, 12, 24, 12),
            ),
          ]),
        )
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [
            // Carrying deal for trip 20 (to collect)
            _deal(
              id: 201,
              status: 'pickup_ready',
              senderId: 90,
              travelerId: 42,
              journeyId: 20,
              counterparty: 'Ismail',
            ),
            // Tier 0, sent parcel on its way
            _deal(
              id: 101,
              status: 'in_transit',
              senderId: 42,
              travelerId: 99,
              title: 'Coat',
              to: 'Rome',
              counterparty: 'Karim',
              depart: _now.subtract(const Duration(hours: 1)),
              arrive: _now.add(const Duration(hours: 2)),
            ),
          ]),
        )
        ..on(
          'GET',
          '/api/deals/101',
          FakeResponse(
            200,
            _deal(
              id: 101,
              status: 'in_transit',
              senderId: 42,
              travelerId: 99,
              title: 'Coat',
              to: 'Rome',
              counterparty: 'Karim',
              depart: _now.subtract(const Duration(hours: 1)),
              arrive: _now.add(const Duration(hours: 2)),
            ),
          ),
        );

      await _pumpHome(tester, backend);

      final orderedKeys = [
        'home-trip-10',
        'home-parcel-101',
        'home-request-50',
        'home-trip-20',
        'home-request-40',
        'home-trip-30',
      ];
      final xs = [
        for (final key in orderedKeys)
          tester.getTopLeft(find.byKey(ValueKey(key))).dx,
      ];
      for (var i = 1; i < xs.length; i++) {
        expect(
          xs[i],
          greaterThan(xs[i - 1]),
          reason: '${orderedKeys[i]} comes after ${orderedKeys[i - 1]}',
        );
      }
    });
  });

  group('each strip, title, and button target', () {
    testWidgets(
      'trip with no parcel: Find one opens Browse requests for trip',
      (tester) async {
        final backend = discoveryBackend()
          ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 7)]))
          ..matchCounts(journeys: {7: 0});
        await _pumpHome(tester, backend);

        expect(find.text('Your trip to Algiers'), findsOneWidget);
        expect(find.text('No parcel yet'), findsOneWidget);
        await tester.tap(find.text('Find one'));
        await tester.pumpAndSettle();
        expect(find.text('at browse-requests {} {journey: 7}'), findsOneWidget);
      },
    );

    testWidgets('trip leaving today says Leaving today at time', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/journeys',
          FakeResponse(200, [
            _trip(id: 7, depart: DateTime.utc(2026, 12, 20, 18, 30)),
          ]),
        );
      await _pumpHome(tester, backend);
      expect(find.text('Leaving today at 13:30'), findsOneWidget);
    });

    testWidgets('trip with fitting parcels: See opens TripRequestsPage', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 7)]))
        ..matchCounts(journeys: {7: 3})
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          const FakeResponse(200, {'results': <Object>[]}),
        );
      await _pumpHome(tester, backend);

      expect(find.text('3 parcels fit'), findsOneWidget);
      await tester.tap(find.text('See'));
      await tester.pumpAndSettle();
      expect(find.byType(TripRequestsPage), findsOneWidget);
    });

    testWidgets('trip with 1 parcel to collect shows sender name; 2 hides it', (
      tester,
    ) async {
      final one = discoveryBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 7)]))
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [
            _deal(
              id: 11,
              status: 'pickup_ready',
              senderId: 90,
              travelerId: 42,
              journeyId: 7,
              counterparty: 'Ismail',
            ),
          ]),
        );
      await _pumpHome(tester, one);
      expect(find.text('1 parcel to collect'), findsOneWidget);
      expect(find.text('From Ismail'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-trip-7')));
      await tester.pumpAndSettle();
      expect(find.text('at journey-detail {id: 7} {}'), findsOneWidget);

      final two = discoveryBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 8)]))
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [
            _deal(
              id: 12,
              status: 'pickup_ready',
              senderId: 90,
              travelerId: 42,
              journeyId: 8,
              counterparty: 'Ismail',
            ),
            _deal(
              id: 13,
              status: 'pickup_ready',
              senderId: 91,
              travelerId: 42,
              journeyId: 8,
              counterparty: 'Nadia',
            ),
          ]),
        );
      await _pumpHome(tester, two);
      expect(find.text('2 parcels to collect'), findsOneWidget);
      expect(find.text('From Ismail'), findsNothing);
    });

    testWidgets('parcel unpaid and waiting approval open payment / request', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/parcels',
          FakeResponse(200, [
            _request(
              id: 1,
              status: 'awaiting_deposit',
              title: 'Watch',
              to: 'Algiers',
            ),
            _request(
              id: 2,
              status: 'pending_approval',
              title: 'Medicine',
              to: 'Jijel',
            ),
          ]),
        );
      await _pumpHome(tester, backend);

      expect(find.text('Watch to Algiers'), findsOneWidget);
      expect(find.text('Not paid yet, so no one sees it'), findsOneWidget);
      expect(find.text('Medicine to Jijel'), findsOneWidget);
      expect(find.text('Wassla is checking'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-request-1')));
      await tester.pumpAndSettle();
      expect(find.text('at request-payment {id: 1} {}'), findsOneWidget);
    });

    testWidgets('a parcel nobody took in time says so and opens its page', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/parcels',
          FakeResponse(200, [_request(id: 3, deadlinePassed: true)]),
        )
        ..matchCounts(requests: {3: 0});
      await _pumpHome(tester, backend);

      final card = find.byKey(const ValueKey('home-request-3'));
      expect(
        find.descendant(of: card, matching: find.text('Deadline passed')),
        findsOneWidget,
      );
      expect(find.text('No traveler yet'), findsNothing);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('at request-detail {id: 3} {}'), findsOneWidget);
    });

    testWidgets('open parcel: nobody fits -> Look; travelers fit -> See', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/parcels',
          FakeResponse(200, [
            _request(
              id: 10,
              title: 'Medicine',
              to: 'Jijel',
              deadline: DateTime.utc(2026, 12, 28, 12),
            ),
            _request(
              id: 11,
              title: 'T-shirts',
              category: 'clothing',
              from: 'Jijel',
              fromCc: 'DZ',
              to: 'Paris',
              toCc: 'FR',
              deadline: DateTime.utc(2027, 1, 6, 12),
            ),
          ]),
        )
        ..matchCounts(requests: {10: 0, 11: 2});
      await _pumpHome(tester, backend);

      expect(find.text('Medicine to Jijel'), findsOneWidget);
      expect(find.text('Must arrive by Dec 28'), findsOneWidget);
      expect(find.text('No traveler yet'), findsOneWidget);
      expect(find.text('T-shirts to Paris'), findsOneWidget);
      expect(find.text('Must arrive by Jan 6'), findsOneWidget);
      expect(find.text('2 travelers fit'), findsOneWidget);

      await tester.tap(find.text('Look'));
      await tester.pumpAndSettle();
      expect(find.text('at request-discovery {id: 10} {}'), findsOneWidget);
    });

    testWidgets('open parcel asked: waiting for traveler answer', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on('GET', '/api/parcels', FakeResponse(200, [_request(id: 21)]))
        ..on(
          'GET',
          '/api/matches',
          FakeResponse(200, [
            {
              'id': 501,
              'parcel_id': 21,
              'journey_id': 9,
              'sender_id': 42,
              'traveler_id': 99,
              'sender_name': 'Amina',
              'traveler_name': 'Karim',
              'status': 'pending',
              'latest_offer': {
                'id': 901,
                'match': 501,
                'status': 'pending',
                'currency': 'EUR',
                'awaiting_party': 'traveler',
                'awaiting_user_id': 99,
                'allowed_actions': const <String>[],
              },
            },
          ]),
        );
      await _pumpHome(tester, backend);

      expect(find.text('Waiting for Karim to answer'), findsOneWidget);
      expect(find.text('No traveler yet'), findsNothing);
    });

    testWidgets(
      'accepted parcel: flight vs drive wording, Chat pill opens chat, card opens deal',
      (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/deals',
            FakeResponse(200, [
              _deal(
                id: 31,
                status: 'pickup_ready',
                matchId: 77,
                title: 'Medicine',
                to: 'Algiers',
                counterparty: 'Test',
                mode: 'FLIGHT',
                depart: DateTime.utc(2026, 12, 25, 15, 37),
              ),
              _deal(
                id: 32,
                status: 'pickup_ready',
                matchId: 78,
                title: 'Tools',
                to: 'Oran',
                counterparty: 'Samir',
                mode: 'DRIVE',
                depart: DateTime.utc(2026, 12, 26, 15, 37),
                agreedPickupAt: DateTime.utc(2026, 12, 26, 13),
              ),
            ]),
          );
        await _pumpHome(tester, backend);

        expect(find.text('Medicine to Algiers'), findsOneWidget);
        expect(find.text('Test flies on Dec 25 at 10:37'), findsOneWidget);
        expect(find.text('Test said yes'), findsOneWidget);
        expect(find.text('Agree a time'), findsOneWidget);
        expect(find.text('Samir leaves on Dec 26 at 10:37'), findsOneWidget);
        expect(find.text('Samir said yes'), findsOneWidget);
        expect(find.textContaining('Meet by'), findsOneWidget);
        expect(
          backend.requests.where((r) => r.path.startsWith('/api/deals/3')),
          isEmpty,
          reason: 'accepted cards before pickup do not fetch deal detail',
        );

        await tester.tap(find.text('Chat').first);
        await tester.pumpAndSettle();
        expect(
          find.text('at chat-thread {matchId: 77} {dealId: 31}'),
          findsOneWidget,
        );

        // Card tap opens the delivery.
        await _pumpHome(tester, backend);
        await tester.tap(find.text('Medicine to Algiers'));
        await tester.pumpAndSettle();
        expect(find.text('at deal {id: 31} {}'), findsOneWidget);
      },
    );

    testWidgets('parcel on its way shows trust line / next words, no pill', (
      tester,
    ) async {
      final deal = _deal(
        id: 41,
        status: 'in_transit',
        title: 'Jacket',
        to: 'Paris',
        counterparty: 'Karim',
        verified: true,
        depart: _now.subtract(const Duration(hours: 1)),
        arrive: _now.add(const Duration(hours: 2)),
      );
      final backend = discoveryBackend()
        ..on('GET', '/api/deals', FakeResponse(200, [deal]))
        ..on('GET', '/api/deals/41', FakeResponse(200, deal));
      await _pumpHome(tester, backend);

      expect(find.text('Your parcel is on its way'), findsOneWidget);
      expect(find.text('Collected and on its way'), findsOneWidget);
      expect(find.text('Karim'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('matches loading and failed never lie', () {
    testWidgets(
      'loading matches shows neither No traveler yet nor No parcel yet',
      (tester) async {
        final pending = Completer<FakeResponse>();
        final backend = discoveryBackend()
          ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 1)]))
          ..on('GET', '/api/parcels', FakeResponse(200, [_request(id: 2)]))
          ..handle('GET', '/api/discovery/matches', (_) => pending.future);

        await _pumpHome(tester, backend, settle: false);
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Your trip to Algiers'), findsOneWidget);
        expect(find.text('Medicine to Jijel'), findsOneWidget);
        expect(find.text('No parcel yet'), findsNothing);
        expect(find.text('No traveler yet'), findsNothing);

        // Each side reads its own groups from this one answer.
        pending.complete(
          senderMatches([
            {...senderMatchGroup(2, 0), ...travelerMatchGroup(1, 0)},
          ]),
        );
        await tester.pumpAndSettle();
        expect(find.text('No parcel yet'), findsOneWidget);
        expect(find.text('No traveler yet'), findsOneWidget);
      },
    );

    testWidgets('an item the server did not count offers a look, no claim', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 1)]))
        ..on('GET', '/api/parcels', FakeResponse(200, [_request(id: 2)]))
        ..matchCounts(requests: {9: 0}, journeys: {8: 0});

      await _pumpHome(tester, backend);

      Finder inCard(String key, String text) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.text(text),
      );
      expect(find.text('No parcel yet'), findsNothing);
      expect(find.text('No traveler yet'), findsNothing);
      expect(inCard('home-trip-1', 'Find parcels'), findsOneWidget);
      expect(inCard('home-request-2', 'Find travelers'), findsOneWidget);
      expect(find.text('Look'), findsNWidgets(2));
    });

    testWidgets('a paused trip says so and offers no parcel', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/journeys',
          FakeResponse(200, [
            {
              ..._trip(id: 1),
              'pause': {'paused': true},
            },
          ]),
        );

      await _pumpHome(tester, backend);

      expect(find.text('Paused'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('failed matches never shows No traveler yet or No parcel yet', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, [_trip(id: 1)]))
        ..on('GET', '/api/parcels', FakeResponse(200, [_request(id: 2)]))
        ..on(
          'GET',
          '/api/discovery/matches',
          const FakeResponse(500, {'detail': 'boom'}),
        );

      await _pumpHome(tester, backend);

      expect(find.text('No parcel yet'), findsNothing);
      expect(find.text('No traveler yet'), findsNothing);
    });
  });

  group('Arabic RTL, narrow 1.6x, landscape, and vertical scroll', () {
    testWidgets('Arabic starts on the right and swipes left-to-right', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/journeys',
          FakeResponse(200, [
            _trip(id: 1, to: 'الجزائر', depart: DateTime.utc(2026, 12, 22, 10)),
            _trip(id: 2, to: 'باريس', depart: DateTime.utc(2026, 12, 25, 10)),
            _trip(id: 3, to: 'وهران', depart: DateTime.utc(2026, 12, 28, 10)),
          ]),
        );
      await _pumpHome(tester, backend, locale: const Locale('ar'));

      final first = tester.getRect(find.byKey(const ValueKey('home-trip-1')));
      final second = tester.getRect(find.byKey(const ValueKey('home-trip-2')));
      expect(
        first.left,
        greaterThan(second.left),
        reason: 'first card starts at the right in Arabic',
      );
      expect(find.bySemanticsLabel('1 من 3'), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('home-card-row')),
        const Offset(280, 0),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('2 من 3'), findsOneWidget);
    });

    testWidgets(
      '320 px at 1.6x in Arabic: no overflow and equal card heights',
      (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/parcels',
            FakeResponse(200, [
              _request(
                id: 1,
                title: 'أدوية مستعجلة للعائلة في المستشفى',
                from: 'مونتريال',
                to: 'الجزائر العاصمة',
                deadline: DateTime.utc(2026, 12, 28, 12),
              ),
              _request(
                id: 2,
                title: 'كتب',
                from: 'باريس',
                to: 'جيجل',
                deadline: DateTime.utc(2026, 12, 30, 12),
              ),
            ]),
          )
          ..on(
            'GET',
            '/api/deals',
            FakeResponse(200, [
              _deal(
                id: 3,
                status: 'pickup_ready',
                matchId: 77,
                title: 'ملابس شتوية',
                from: 'مونتريال',
                to: 'الجزائر',
                counterparty: 'عبد الرحمن',
              ),
            ]),
          );

        await _pumpHome(
          tester,
          backend,
          locale: const Locale('ar'),
          device: _narrowAr,
        );
        expect(tester.takeException(), isNull);

        final heights = [
          tester.getSize(find.byKey(const ValueKey('home-parcel-3'))).height,
          tester.getSize(find.byKey(const ValueKey('home-request-1'))).height,
          tester.getSize(find.byKey(const ValueKey('home-request-2'))).height,
        ];
        expect(heights.toSet(), hasLength(1), reason: 'all cards share height');
        expect(
          tester.getSize(find.byKey(const ValueKey('home-parcel-3'))).width,
          lessThanOrEqualTo(_narrowAr.size.width - 44),
        );
      },
    );

    testWidgets('landscape fits with no overflow', (tester) async {
      final backend = _tenCardBackend();
      await _pumpHome(tester, backend, device: _landscape);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('home-card-row')), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('home-card-row')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('vertical scroll and pull to refresh work starting on a card', (
      tester,
    ) async {
      final backend = _tenCardBackend();
      await _pumpHome(tester, backend);
      final before = backend.to('GET', '/api/journeys').length;

      final firstCard = find.byKey(const ValueKey('home-trip-1'));
      await tester.drag(firstCard, const Offset(0, -240));
      await tester.pumpAndSettle();
      final vertical = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .firstWhere((s) => s.position.axis == Axis.vertical);
      expect(vertical.position.pixels, greaterThan(0));

      vertical.position.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.drag(firstCard, const Offset(0, 320));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(backend.to('GET', '/api/journeys').length, greaterThan(before));
    });
  });
}
