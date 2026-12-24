/// Home's trip card: the parcel on its way, and the trip its traveler makes.
///
/// The place on the line comes from the hours alone, so the hours and the
/// words are what is tested: before, during, after, late, landed, a stopover,
/// and no hours at all.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/earth.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/transport_mode.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/home/home_trip.dart';
import 'package:shiptrip/features/journeys/progress_widgets.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _phone = DeviceProfile(name: '360x1600', size: Size(360, 1600));
final _depart = DateTime.utc(2026, 12, 21, 19);
final _arrive = DateTime.utc(2026, 12, 21, 22);

Map<String, dynamic> _end(String name, String country, String zone) => {
  'kind': 'place',
  'id': 1,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'country_code': country,
  'time_zone': zone,
};

Map<String, dynamic> _deal({
  int id = 1,
  int senderId = 42,
  String status = 'in_transit',
  int? journeyId,
  Map<String, dynamic>? detail,
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': senderId == 42 ? 99 : 42,
  'status': status,
  'activity_state': 'active',
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'journey_id': ?journeyId,
  'pickup_city': 'Jijel',
  'delivery_city': 'Paris',
  'parcel': {'title': 'Winter clothes', 'category': 'clothing'},
  'counterparty': {'id': 99, 'name': 'Karim'},
  'attention': {
    'can_reveal_pickup_code': false,
    'can_submit_pickup_code': false,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'can_rate': false,
  },
  ...?detail,
};

Map<String, dynamic> _detail({
  List<Map<String, dynamic>> events = const [],
  String mode = 'FLIGHT',
}) => {
  'route': {
    'basis': 'funded_snapshot',
    'legs': [
      {
        'leg_id': 1,
        'position': 0,
        'mode': mode,
        'depart_at': _depart.toIso8601String(),
        'arrive_at': _arrive.toIso8601String(),
        'origin': _end('Jijel', 'DZ', 'Africa/Algiers'),
        'destination': _end('Paris', 'FR', 'Europe/Paris'),
      },
    ],
  },
  'tracking': [
    {'leg_id': 1, 'position': 0, 'mode': mode, 'events': events},
  ],
};

Map<String, dynamic> _journey({String status = 'in_progress'}) => {
  'id': 5,
  'traveler_id': 42,
  'status': status,
  'start_place': _place(1, 'Jijel', 'DZ', 'Africa/Algiers'),
  'destination_place': _place(2, 'Paris', 'FR', 'Europe/Paris'),
  'legs': [
    {
      'id': 1,
      'position': 0,
      'mode': 'FLIGHT',
      'depart_at': _depart.toIso8601String(),
      'arrive_at': _arrive.toIso8601String(),
    },
  ],
};

Map<String, dynamic> _place(int id, String name, String cc, String zone) => {
  'id': id,
  'country_code': cc,
  'place_type': 'locality',
  'name': name,
  'display_label': name,
  'time_zone': zone,
  'matching_locality': {'id': id, 'name': name},
};

Map<String, dynamic> _progress({bool canLand = true}) => {
  'journey_id': 5,
  'legs': [
    {
      'leg_id': 1,
      'position': 0,
      'mode': 'FLIGHT',
      'origin_name': 'Jijel',
      'destination_name': 'Paris',
      'next_actions': [
        {'kind': 'arrived', 'can_report_now': canLand},
      ],
    },
  ],
};

Future<FakeBackend> _pumpParcel(
  WidgetTester tester, {
  required DateTime now,
  Map<String, dynamic>? detail,
  List<Map<String, dynamic>> others = const [],
  FakeResponse? answer,
}) async {
  final backend = discoveryBackend()
    ..on('GET', '/api/deals', FakeResponse(200, [_deal(), ...others]))
    ..on(
      'GET',
      '/api/deals/1',
      answer ?? FakeResponse(200, _deal(detail: detail ?? _detail())),
    );
  await pumpDiscovery(
    tester,
    const HomeScreen(),
    backend,
    device: _phone,
    now: () => now,
  );
  expect(tester.takeException(), isNull);
  return backend;
}

FakeBackend _tripBackend({
  String status = 'in_progress',
  bool canLand = true,
}) => discoveryBackend()
  ..on('GET', '/api/journeys', FakeResponse(200, [_journey(status: status)]))
  ..on(
    'GET',
    '/api/journeys/5/progress',
    FakeResponse(200, _progress(canLand: canLand)),
  )
  ..on(
    'GET',
    '/api/deals',
    FakeResponse(200, [
      _deal(id: 7, senderId: 90, journeyId: 5),
      _deal(id: 8, senderId: 91, journeyId: 5),
      _deal(id: 9, senderId: 92, journeyId: 5, status: 'pickup_ready'),
    ]),
  );

FlightLine _line(WidgetTester tester) =>
    tester.widget<EarthEdge>(find.byType(EarthEdge)).line;

void main() {
  group('how far a trip is', () {
    LegHours leg(DateTime? depart, DateTime? arrive, {bool? arrived}) =>
        LegHours(
          mode: TransportMode.flight,
          depart: depart,
          arrive: arrive,
          arrived: arrived,
        );
    final one = [leg(_depart, _arrive)];

    test('0 before it leaves, 1 at the end, the hours in between', () {
      expect(tripProgress(one, _depart.subtract(const Duration(hours: 2))), 0);
      expect(tripProgress(one, _depart.add(const Duration(minutes: 90))), 0.5);
      expect(tripProgress(one, _arrive.add(const Duration(days: 1))), 1);
    });

    test('a stopover stands still', () {
      final legs = [
        leg(_depart, _arrive),
        leg(
          _arrive.add(const Duration(hours: 10)),
          _arrive.add(const Duration(hours: 12)),
        ),
      ];
      expect(tripProgress(legs, _arrive.add(const Duration(hours: 1))), 0.5);
      expect(tripProgress(legs, _arrive.add(const Duration(hours: 9))), 0.5);
      expect(tripProgress(legs, _arrive.add(const Duration(hours: 11))), 0.75);
    });

    test('a confirmed arrival ends its leg, whatever the hour', () {
      expect(tripProgress([leg(null, null, arrived: true)], _depart), 1);
    });

    test('no hours, no place on the line', () {
      expect(tripProgress(const [], _depart), isNull);
      expect(tripProgress([leg(_depart, null)], _depart), isNull);
      expect(tripProgress([leg(_arrive, _depart)], _depart), isNull);
    });
  });

  group('the parcel on its way', () {
    testWidgets('before the flight: when it leaves, on the city\'s clock', (
      tester,
    ) async {
      await _pumpParcel(tester, now: DateTime.utc(2026, 12, 21, 16));
      expect(find.text('Your parcel is on its way'), findsOneWidget);
      expect(find.text('Karim leaves at 20:00'), findsOneWidget);
      expect(_line(tester).progress, 0);
    });

    testWidgets('a flight on another day names the day', (tester) async {
      await _pumpParcel(tester, now: DateTime.utc(2026, 12, 19, 16));
      expect(find.text('Karim leaves on Dec 21 at 20:00'), findsOneWidget);
    });

    testWidgets('in the air: when it lands, and never that it is followed', (
      tester,
    ) async {
      final backend = await _pumpParcel(
        tester,
        now: _depart.add(const Duration(minutes: 90)),
      );
      expect(find.text('Karim lands about 23:00'), findsOneWidget);
      expect(_line(tester).progress, 0.5);
      expect(_line(tester).arrived, isFalse);
      expect(find.textContaining('live'), findsNothing);
      expect(backend.to('GET', '/api/deals/1'), hasLength(1));
    });

    testWidgets('a later arrival the traveler gave moves the hour', (
      tester,
    ) async {
      await _pumpParcel(
        tester,
        now: _depart.add(const Duration(hours: 2)),
        detail: _detail(
          events: [
            {
              'kind': 'arrived',
              'state': 'pending',
              'scheduled_at': _arrive.toIso8601String(),
              'expected_at': '2026-12-21T23:00:00Z',
            },
          ],
        ),
      );
      expect(find.text('Karim lands about 00:00'), findsNothing);
      expect(find.text('Karim lands on Dec 22, about 00:00'), findsOneWidget);
      expect(_line(tester).progress, 0.5);
    });

    testWidgets('past the hour, unconfirmed: the plan, not a landing', (
      tester,
    ) async {
      await _pumpParcel(tester, now: _arrive.add(const Duration(hours: 1)));
      expect(find.text('Arrival was planned for 23:00'), findsOneWidget);
      expect(_line(tester).arrived, isFalse);
    });

    testWidgets('the hour to leave passed with no word: asked, and still', (
      tester,
    ) async {
      await _pumpParcel(
        tester,
        now: _depart.add(const Duration(minutes: 30)),
        detail: _detail(
          events: const [
            {'kind': 'departed', 'state': 'pending'},
            {'kind': 'arrived', 'state': 'pending'},
          ],
        ),
      );
      expect(find.text('Has Karim left?'), findsOneWidget);
      expect(_line(tester).progress, 0);
    });

    testWidgets('on board before the hour is not in the air', (tester) async {
      await _pumpParcel(
        tester,
        now: _depart.subtract(const Duration(minutes: 10)),
        detail: _detail(
          events: [
            {
              'kind': 'departed',
              'state': 'confirmed',
              'expected_at': _depart.toIso8601String(),
              'confirmed_at': _depart
                  .subtract(const Duration(minutes: 40))
                  .toIso8601String(),
            },
            {'kind': 'arrived', 'state': 'pending'},
          ],
        ),
      );
      expect(_line(tester).progress, 0);
      expect(find.textContaining('Karim leaves at'), findsOneWidget);
    });

    testWidgets('confirmed: the traveler is there', (tester) async {
      await _pumpParcel(
        tester,
        now: _arrive.add(const Duration(minutes: 5)),
        detail: _detail(
          events: [
            {
              'kind': 'arrived',
              'state': 'confirmed',
              'confirmed_at': _arrive.toIso8601String(),
            },
          ],
        ),
      );
      expect(find.text('Karim is in Paris'), findsOneWidget);
      expect(_line(tester).arrived, isTrue);
    });

    testWidgets('a drive arrives, it does not land', (tester) async {
      await _pumpParcel(
        tester,
        now: _depart.add(const Duration(hours: 1)),
        detail: _detail(mode: 'DRIVE'),
      );
      expect(find.text('Karim arrives about 23:00'), findsOneWidget);
      expect(_line(tester).mode, TransportMode.drive);
    });

    testWidgets('hours that cannot be read leave the route, no Earth', (
      tester,
    ) async {
      await _pumpParcel(
        tester,
        now: _depart,
        answer: const FakeResponse(500, {'detail': 'boom'}),
      );
      expect(find.text('Your parcel is on its way'), findsOneWidget);
      expect(find.text('Jijel'), findsOneWidget);
      expect(find.text('Paris'), findsOneWidget);
      expect(find.byType(EarthEdge), findsNothing);
    });

    testWidgets('with a second one, both are named cards in the swipe row', (
      tester,
    ) async {
      final backend = await _pumpParcel(
        tester,
        now: _depart,
        others: [_deal(id: 2)],
      );
      expect(find.byKey(const ValueKey('home-card-row')), findsOneWidget);
      expect(find.text('Winter clothes, on its way'), findsNWidgets(2));
      expect(find.text('In progress'), findsNothing);
      expect(find.text('Collected and on its way'), findsNWidgets(2));
      expect(find.byType(EarthEdge), findsOneWidget);
      expect(backend.to('GET', '/api/deals/2'), isEmpty);
    });
  });

  group('the traveler\'s trip', () {
    testWidgets('in the air: one thing to press, and it reports the landing', (
      tester,
    ) async {
      final backend = _tripBackend()
        ..on(
          'POST',
          '/api/journeys/5/legs/1/progress',
          const FakeResponse(201, {'id': 1}),
        );
      await pumpDiscovery(
        tester,
        const HomeScreen(),
        backend,
        device: _phone,
        now: () => _depart.add(const Duration(minutes: 90)),
      );

      expect(find.text('You’re flying to Paris'), findsOneWidget);
      expect(find.text('Landing about 23:00'), findsOneWidget);
      expect(_line(tester).progress, 0.5);
      expect(find.text('We tell your 2 senders'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(HomeJourneyTrip),
          matching: find.text('2 parcels to give'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(HomeJourneyWhatsNext),
          matching: find.text('2 parcels to give'),
        ),
        findsOneWidget,
      );
      expect(find.text('1 parcel to collect'), findsOneWidget);
      expect(find.text('In progress'), findsNothing);
      expect(backend.requests.where((r) => r.path == '/api/deals/7'), isEmpty);

      await tester.tap(find.widgetWithText(AppButton, 'I’ve landed'));
      await tester.pumpAndSettle();
      expect(backend.lastTo('POST', '/api/journeys/5/legs/1/progress')!.body, {
        'kind': 'arrived',
      });
    });

    testWidgets('no button before the server takes the step', (tester) async {
      await pumpDiscovery(
        tester,
        const HomeScreen(),
        _tripBackend(canLand: false),
        device: _phone,
        now: () => _depart.add(const Duration(minutes: 5)),
      );
      expect(find.text('Press when you land'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(HomeJourneyWhatsNext),
          matching: find.text('2 parcels to give'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a question that is due is asked here, once', (tester) async {
      final backend = _tripBackend()
        ..on(
          'GET',
          '/api/journeys/progress/pending',
          const FakeResponse(200, {
            'results': [
              {
                'journey_id': 5,
                'leg_id': 1,
                'kind': 'arrived',
                'mode': 'FLIGHT',
                'place_name': 'Paris',
              },
            ],
          }),
        );
      await pumpDiscovery(
        tester,
        const HomeScreen(),
        backend,
        device: _phone,
        now: () => _arrive.add(const Duration(minutes: 5)),
      );
      expect(find.byType(ProgressQuestionCard), findsOneWidget);
      expect(find.text('Press when you land'), findsNothing);
      expect(find.text('Needs your attention'), findsNothing);
    });

    testWidgets(
      'a trip that has not begun is a card on top with a still Earth',
      (tester) async {
        await pumpDiscovery(
          tester,
          const HomeScreen(),
          _tripBackend(status: 'active')
            ..on('GET', '/api/deals', const FakeResponse(200, <Object>[]))
            ..matchCounts(journeys: {5: 0}),
          device: _phone,
          now: () => _depart.subtract(const Duration(days: 2)),
        );
        expect(find.byType(EarthEdge), findsOneWidget);
        expect(_line(tester).progress, 0);
        expect(find.text('Your trip to Paris'), findsOneWidget);
        expect(find.text('No parcel yet'), findsOneWidget);
        expect(find.text('Find one'), findsOneWidget);
      },
    );

    testWidgets('waitsToLeave checks the next leg that has not arrived', (
      tester,
    ) async {
      final secondDepart = _arrive.add(const Duration(hours: 2));
      final secondArrive = _arrive.add(const Duration(hours: 5));
      await _pumpParcel(
        tester,
        now: secondDepart.add(const Duration(minutes: 20)),
        detail: {
          'route': {
            'basis': 'funded_snapshot',
            'legs': [
              {
                'leg_id': 1,
                'position': 0,
                'mode': 'DRIVE',
                'depart_at': _depart.toIso8601String(),
                'arrive_at': _arrive.toIso8601String(),
                'origin': _end('Jijel', 'DZ', 'Africa/Algiers'),
                'destination': _end('Algiers', 'DZ', 'Africa/Algiers'),
              },
              {
                'leg_id': 2,
                'position': 1,
                'mode': 'FLIGHT',
                'depart_at': secondDepart.toIso8601String(),
                'arrive_at': secondArrive.toIso8601String(),
                'origin': _end('Algiers', 'DZ', 'Africa/Algiers'),
                'destination': _end('Paris', 'FR', 'Europe/Paris'),
              },
            ],
          },
          'tracking': [
            {
              'leg_id': 1,
              'position': 0,
              'mode': 'DRIVE',
              'events': [
                {
                  'kind': 'departed',
                  'state': 'confirmed',
                  'confirmed_at': _depart.toIso8601String(),
                },
                {
                  'kind': 'arrived',
                  'state': 'confirmed',
                  'confirmed_at': _arrive.toIso8601String(),
                },
              ],
            },
            {
              'leg_id': 2,
              'position': 1,
              'mode': 'FLIGHT',
              'events': const [
                {'kind': 'departed', 'state': 'pending'},
                {'kind': 'arrived', 'state': 'pending'},
              ],
            },
          ],
        },
      );
      expect(find.text('Has Karim left?'), findsOneWidget);
    });
  });

  test('French landing vs arrival and route alert wording', () {
    final en = lookupL(const Locale('en'));
    final fr = lookupL(const Locale('fr'));
    final ar = lookupL(const Locale('ar'));
    expect(fr.homePressWhenLanded, isNot(fr.homePressWhenArrived));
    expect(en.alertsWatchingTitle(1), contains('route'));
    expect(fr.alertsWatchingTitle(1), contains('itinéraire'));
    expect(ar.alertsWatchingTitle(1), contains('مسار'));
  });
}
