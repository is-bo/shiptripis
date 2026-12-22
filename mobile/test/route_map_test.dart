/// The parcel's route on the app's own Earth.
///
/// What must hold: the map is offered only when every city has a position, it
/// never claims to know more than the times say, it follows the delivery while
/// it is open, and it is still when nothing changes.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/design/earth.dart';
import 'package:shiptrip/design/route_earth.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/route_map_page.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _left = '2026-12-21T19:10:00Z', _lands = '2026-12-21T21:35:00Z';

Map<String, dynamic> _place(
  String city,
  String country,
  String zone, [
  double? latitude,
  double? longitude,
]) => {
  'kind': 'place',
  'id': city.length,
  'name': '$city airport',
  'display_label': '$city airport',
  'place_type': 'airport',
  'iata_code': 'XXX',
  'country_code': country,
  'parent_name': city,
  'time_zone': zone,
  'latitude': latitude,
  'longitude': longitude,
};

final _algiers = _place('Algiers', 'DZ', 'Africa/Algiers', 36.69, 3.21);
final _paris = _place('Paris', 'FR', 'Europe/Paris', 49.01, 2.55);
final _constantine = _place('Constantine', 'DZ', 'Africa/Algiers', 36.28, 6.62);
final _oran = _place('Oran', 'DZ', 'Africa/Algiers', 35.62, -0.62);

Map<String, dynamic> _leg(
  Map<String, dynamic> from,
  Map<String, dynamic> to, {
  int position = 0,
  String mode = 'FLIGHT',
}) => {
  'leg_id': position + 1,
  'position': position,
  'mode': mode,
  'origin': from,
  'destination': to,
  'depart_at': _left,
  'arrive_at': _lands,
};

Map<String, dynamic> _event(String kind, String at, {bool done = false}) => {
  'kind': kind,
  'scheduled_at': at,
  'expected_at': null,
  'confirmed_at': done ? at : null,
  'state': done ? 'confirmed' : 'pending',
};

Map<String, dynamic> _deal({
  Map<String, dynamic>? from,
  bool sender = true,
  String now = '2026-12-21T20:42:00Z',
  String status = 'in_transit',
}) => {
  ...dealFixture(
    status: status,
    pickupConfirmedAt: '2026-12-21T16:41:00Z',
    recipient: sender ? recipientFixture() : {'recorded': true},
  ),
  'sender_id': sender ? 42 : 99,
  'traveler_id': sender ? 99 : 42,
  'server_time': now,
  'delivery_confirmed_at': status == 'in_transit' ? null : now,
  'counterparty': {'id': 1, 'name': 'Karim', 'photo': null},
  'handover': {
    'deal_status': status,
    'pickup_confirmed_at': '2026-12-21T16:41:00Z',
    'delivery_confirmed_at': status == 'in_transit' ? null : now,
  },
  'route': {
    'basis': 'funded_snapshot',
    'journey_id': 501,
    'legs': [_leg(from ?? _algiers, _paris)],
    'handover_stops': <Object>[],
  },
  'tracking': [
    {
      'leg_id': 1,
      'position': 0,
      'mode': 'FLIGHT',
      'events': [
        _event('departed', _left, done: true),
        _event('arrived', _lands),
      ],
    },
  ],
};

List<RouteStop>? _stops(List<Map<String, dynamic>> legs) =>
    mapStops([for (final leg in legs) DealRouteLeg.fromJson(leg)]);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Map<String, dynamic> Function() deal, {
  String language = 'en',
  Brightness brightness = Brightness.light,
  DeviceProfile device = DeviceProfile.android,
}) async {
  final backend = discoveryBackend()
    ..handle('GET', '/api/deals/7', (_) => FakeResponse(200, deal()))
    ..on(
      'GET',
      '/api/deals/7/problems',
      const FakeResponse(200, {'results': <Object>[]}),
    );
  return pumpDiscovery(
    tester,
    const DealScreen(dealId: 7),
    backend,
    locale: Locale(language),
    brightness: brightness,
    device: device,
  );
}

final _open = find.byIcon(Icons.map_outlined);

void main() {
  group('the route is drawn only when it can be drawn truly', () {
    test('every city is a stop, in order', () {
      final stops = _stops([
        _leg(_constantine, _algiers, mode: 'DRIVE'),
        _leg(_algiers, _paris, position: 1),
      ])!;
      expect(stops.map((stop) => stop.name), [
        'Constantine',
        'Algiers',
        'Paris',
      ]);
      expect((stops.last.latitude, stops.last.longitude), (49.01, 2.55));
    });

    test('a place with no position means no map', () {
      final nowhere = _place('Algiers', 'DZ', 'Africa/Algiers');
      expect(_stops([_leg(nowhere, _paris)]), isNull);
      expect(_stops([_leg(_algiers, nowhere)]), isNull);
      expect(_stops([]), isNull);
    });

    test('legs that do not meet, or cities side by side, mean no map', () {
      expect(
        _stops([_leg(_oran, _algiers), _leg(_oran, _paris, position: 1)]),
        isNull,
      );
      final blida = _place('Blida', 'DZ', 'Africa/Algiers', 36.47, 2.83);
      expect(_stops([_leg(_algiers, blida, mode: 'DRIVE')]), isNull);
    });
  });

  test('the land is where it is on Earth', () {
    for (final (lat, lon) in [
      (36.5, 3.2), // south of Algiers
      (48.9, 2.4), // Paris
      (45.5, -73.6), // Montreal
      (25.0, 55.5), // inland of Dubai
      (-33.5, 149.0), // inland of Sydney
      (72.0, -40.0), // Greenland
    ]) {
      expect(isLand(lat, lon), isTrue, reason: '$lat, $lon');
    }
    for (final (lat, lon) in [
      (39.0, 5.5), // between Algeria and France
      (45.0, -35.0), // the Atlantic
      (0.0, -150.0), // the Pacific
      (-50.0, 90.0), // the Indian Ocean
    ]) {
      expect(isLand(lat, lon), isFalse, reason: '$lat, $lon');
    }
  });

  testWidgets('without positions the flight page is as it was', (tester) async {
    await _pump(
      tester,
      () => _deal(from: _place('Algiers', 'DZ', 'Africa/Algiers')),
    );
    expect(find.text('Flying to Paris'), findsOneWidget);
    expect(find.byType(EarthPage), findsOneWidget);
    expect(_open, findsNothing);
  });

  testWidgets('the map opens, says it is not GPS, and goes back', (
    tester,
  ) async {
    await _pump(tester, _deal);
    await tester.tap(_open);
    await tester.pumpAndSettle();
    expect(find.byType(RouteMapPage), findsOneWidget);
    expect(find.text('Flying to Paris'), findsOneWidget);
    expect(find.text('Landing about 22:35'), findsOneWidget);
    expect(
      find.text('We work this out from what Karim tells us. It isn’t GPS.'),
      findsOneWidget,
    );
    final earth = tester.widget<RouteEarth>(find.byType(RouteEarth));
    expect(earth.progress, closeTo(92 / 145, 0.01));
    expect(earth.arrived, isFalse);

    // Nothing moves once the plane is in its place.
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await tester.pumpAndSettle();
    expect(find.byType(RouteMapPage), findsNothing);
    expect(find.byType(EarthPage), findsOneWidget);
  });

  testWidgets('a landing the next day names the day', (tester) async {
    await _pump(tester, () {
      final deal = _deal();
      final arrived =
          ((deal['tracking'] as List).first as Map)['events'] as List;
      arrived[1] = _event('arrived', '2026-12-22T06:35:00Z');
      return deal;
    });
    await tester.tap(_open);
    await tester.pumpAndSettle();
    expect(find.text('Landing on Dec 22, about 07:35'), findsOneWidget);
  });

  testWidgets('the traveler reads that it comes from their own steps', (
    tester,
  ) async {
    await _pump(tester, () => _deal(sender: false));
    await tester.tap(_open);
    await tester.pumpAndSettle();
    expect(
      find.text('We work this out from what you confirm. It isn’t GPS.'),
      findsOneWidget,
    );
  });

  testWidgets('it follows the delivery, and closes when the trip is over', (
    tester,
  ) async {
    var deal = _deal();
    final container = await _pump(tester, () => deal);
    await tester.tap(_open);
    await tester.pumpAndSettle();

    deal = _deal();
    (((deal['tracking'] as List).first as Map)['events'] as List)[1] = _event(
      'arrived',
      '2026-12-21T20:40:00Z',
      done: true,
    );
    container.invalidate(dealDetailProvider(7));
    await tester.pumpAndSettle();
    expect(find.text('Karim is in Paris'), findsOneWidget);
    expect(tester.widget<RouteEarth>(find.byType(RouteEarth)).arrived, isTrue);

    deal = _deal(status: 'delivered');
    container.invalidate(dealDetailProvider(7));
    await tester.pumpAndSettle();
    expect(find.byType(RouteMapPage), findsNothing);
    expect(find.byType(DealScreen), findsOneWidget);
  });

  testWidgets('a phone on its side keeps the whole route in view', (
    tester,
  ) async {
    await _pump(tester, _deal, device: DeviceProfile.landscape);
    await tester.tap(_open);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(RouteEarth)).height, 390);
    expect(find.text('Flying to Paris'), findsOneWidget);
  });

  for (final language in ['en', 'fr', 'ar']) {
    for (final brightness in Brightness.values) {
      testWidgets('$language ${brightness.name}: small phone, 200% text', (
        tester,
      ) async {
        await _pump(
          tester,
          _deal,
          language: language,
          brightness: brightness,
          device: const DeviceProfile(
            name: '320x568 at 200%',
            size: Size(320, 568),
            textScale: 2,
          ),
        );
        await tester.tap(_open);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(RouteEarth), findsOneWidget);
        expect(
          tester.getSize(find.byType(RouteEarth)).height,
          greaterThanOrEqualTo(280),
        );
      });
    }
  }
}
