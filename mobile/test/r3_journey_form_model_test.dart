/// R3, part 1: the journey form's model.
///
/// Three rules are pinned here. Capacity is entered once for the whole trip
/// and sent on every leg, because a traveller who carries from the first leg
/// to the last should not type it twice; per-leg values are only what the
/// traveller explicitly asked for. A handover window is optional and can be a
/// quick choice relative to the stop's own times, so it follows a moved
/// departure and can always be cleared. And validation is answered per step,
/// with the whole form valid exactly when every step is.
///
/// Times are always built in a place's own zone with [PlaceClock], so the
/// assertions do not depend on the machine running them.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/time/place_clock.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/journey.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

int _nextId = 1;

CanonicalPlace _city(String name, String country, String zone) {
  final id = _nextId++;
  return CanonicalPlace(
    id: id,
    countryCode: country,
    type: CanonicalPlaceType.locality,
    name: name,
    displayLabel: name,
    parentName: '',
    parentAdminLevel: '',
    matchingLocalityId: id,
    matchingLocalityName: name,
    timeZone: zone,
  );
}

CanonicalPlace _airport(String name, String iata, CanonicalPlace serves) =>
    CanonicalPlace(
      id: _nextId++,
      countryCode: serves.countryCode,
      type: CanonicalPlaceType.airport,
      name: name,
      displayLabel: '$name ($iata)',
      parentName: serves.name,
      parentAdminLevel: '',
      iataCode: iata,
      matchingLocalityId: serves.matchingLocalityId,
      matchingLocalityName: serves.name,
      timeZone: serves.timeZone,
    );

late CanonicalPlace jijel;
late CanonicalPlace algiers;
late CanonicalPlace oran;
late CanonicalPlace marseille;
late CanonicalPlace lyon;
late CanonicalPlace paris;
late CanonicalPlace gjl;
late CanonicalPlace cdg;

void _buildCatalogue() {
  jijel = _city('Jijel', 'DZ', 'Africa/Algiers');
  algiers = _city('Algiers', 'DZ', 'Africa/Algiers');
  oran = _city('Oran', 'DZ', 'Africa/Algiers');
  marseille = _city('Marseille', 'FR', 'Europe/Paris');
  lyon = _city('Lyon', 'FR', 'Europe/Paris');
  paris = _city('Paris', 'FR', 'Europe/Paris');
  gjl = _airport('Jijel Ferhat Abbas', 'GJL', jijel);
  cdg = _airport('Charles de Gaulle', 'CDG', paris);
}

/// The active server parent keys offered to a traveller.
const _activeRoots = [
  'documents',
  'clothing',
  'electronics',
  'beauty_care',
  'food',
  'medicine',
  'other',
];

const RouteCopy _copy = (
  departRequired: 'depart-required',
  departNotAfterPrevious: 'depart-order',
  departBeforePreviousArrival: 'depart-before-arrival',
  arriveRequired: 'arrive-required',
  arriveBeforeDepart: 'arrive-order',
  capacityInvalid: 'capacity',
  parcelsInvalid: 'parcels',
  windowIncomplete: 'window-incomplete',
  windowOrder: 'window-order',
  windowOutside: 'window-outside',
  required: 'required',
);

/// Jijel → Algiers → Paris, with nothing filled in yet.
JourneyRouteDraft _threeStops() => JourneyRouteDraft()
  ..setOrigin(jijel)
  ..setDestination(paris)
  ..insertStopAfter(0, algiers);

/// Oran → Marseille → Lyon, Oran → Marseille by air at 09:20 Algiers time.
/// Marseille is reached at 11:10 and left at 12:10; Lyon is reached at 15:30.
/// Each instant is built in the zone of the place it belongs to.
JourneyRouteDraft _timedThreeStops() {
  final draft = JourneyRouteDraft()
    ..setOrigin(oran)
    ..setDestination(lyon);
  draft.insertStopAfter(0, marseille);
  final departs = PlaceClock.instant(
    'Africa/Algiers',
    DateTime(2026, 12, 6, 9, 20),
  );
  draft
    ..setSegmentDeparture(0, departs)
    ..setSegmentDuration(0, const Duration(hours: 1, minutes: 50))
    ..setSegmentTransfer(1, const Duration(hours: 1))
    ..setSegmentDuration(1, const Duration(hours: 3, minutes: 20));
  return draft;
}

/// The naive-clock route the per-leg window rules were always tested with:
/// Lille-style stops at 08:00–11:00, 14:00–17:00 and 20:00.
JourneyRouteDraft _naiveThreeStops() {
  final draft = JourneyRouteDraft()
    ..setOrigin(jijel)
    ..setDestination(paris);
  draft.insertStopAfter(0, algiers);
  for (var i = 0; i < draft.segments.length; i++) {
    draft.setSegmentDeparture(i, DateTime(2026, 10, 1, 8 + i * 6));
    draft.setSegmentArrival(i, DateTime(2026, 10, 1, 11 + i * 6));
    draft.segments[i].flightNumber.text = 'AH1006';
  }
  return draft;
}

/// Naive-clock times on every leg, enough for the wire to be built.
void _schedule(JourneyRouteDraft draft) {
  for (var i = 0; i < draft.segments.length; i++) {
    draft.setSegmentDeparture(i, DateTime(2026, 10, 1, 8 + i * 6));
    draft.setSegmentArrival(i, DateTime(2026, 10, 1, 11 + i * 6));
  }
}

/// The whole route filled in: a domestic drive, so no airports or flight
/// numbers are owed.
JourneyRouteDraft _validTwoStops() {
  final draft = JourneyRouteDraft()
    ..setOrigin(jijel)
    ..setDestination(algiers);
  draft
    ..sharedCapacity.text = '10.00'
    ..setSegmentDeparture(0, DateTime(2026, 10, 1, 8))
    ..setSegmentArrival(0, DateTime(2026, 10, 1, 11));
  return draft;
}

Map<String, dynamic> _placeJson(CanonicalPlace place) => {
  'id': place.id,
  'name': place.name,
  'display_label': place.displayLabel,
  'place_type': place.isAirport ? 'airport' : 'locality',
  if (place.iataCode != null) 'iata_code': place.iataCode,
  'country_code': place.countryCode,
  'matching_locality_id': place.matchingLocalityId,
  'matching_locality_name': place.matchingLocalityName,
};

Map<String, dynamic> _legJson({
  required int position,
  required CanonicalPlace from,
  required CanonicalPlace to,
  required String mode,
  required DateTime departAt,
  required DateTime arriveAt,
  required String capacityKg,
  int? capacityParcels,
  String flightNumber = '',
}) => {
  'id': 101 + position,
  'position': position,
  'mode': mode,
  'origin_place': _placeJson(from),
  'destination_place': _placeJson(to),
  'depart_at': departAt.toIso8601String(),
  'arrive_at': arriveAt.toIso8601String(),
  'capacity_kg': capacityKg,
  'capacity_parcels': ?capacityParcels,
  'flight_number': flightNumber,
  'proofs': const <Object>[],
};

/// The same Oran → Marseille → Lyon run as [_timedThreeStops], as the server
/// would send it back.
Journey _savedJourney({
  String capacityA = '12.00',
  String capacityB = '12.00',
  int? parcelsA,
  int? parcelsB,
  List<Map<String, dynamic>> stops = const [],
}) {
  final departs = PlaceClock.instant(
    'Africa/Algiers',
    DateTime(2026, 12, 6, 9, 20),
  );
  final marseilleArrive = departs.add(const Duration(hours: 1, minutes: 50));
  final marseilleDepart = marseilleArrive.add(const Duration(hours: 1));
  final lyonArrive = marseilleDepart.add(const Duration(hours: 3, minutes: 20));
  return Journey.fromJson({
    'id': 7,
    'traveler_id': 42,
    'traveler_name': 'Amina',
    'status': 'draft',
    'start_place': _placeJson(oran),
    'destination_place': _placeJson(lyon),
    'legs': [
      _legJson(
        position: 0,
        from: oran,
        to: marseille,
        mode: 'FLIGHT',
        departAt: departs,
        arriveAt: marseilleArrive,
        capacityKg: capacityA,
        capacityParcels: parcelsA,
        flightNumber: 'AH1006',
      ),
      _legJson(
        position: 1,
        from: marseille,
        to: lyon,
        mode: 'DRIVE',
        departAt: marseilleDepart,
        arriveAt: lyonArrive,
        capacityKg: capacityB,
        capacityParcels: parcelsB,
      ),
    ],
    'stops': stops,
  });
}

Map<String, dynamic> _windowJson(int position, DateTime start, DateTime end) =>
    {
      'position': position,
      'handover_note': '',
      'window_start': start.toIso8601String(),
      'window_end': end.toIso8601String(),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_buildCatalogue);

  // -------------------------------------------------------------------------
  group('one capacity for the whole trip', () {
    test('the shared value is sent on every leg', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);
      _schedule(draft);
      draft
        ..sharedCapacity.text = '10.00'
        ..sharedParcels.text = '3';

      final legs = draft.toLegDrafts();

      expect(legs, hasLength(2));
      for (final leg in legs) {
        expect(leg.capacityKg, 10.0);
        expect(leg.capacityParcels, 3);
      }
    });

    test('per-leg values are sent once the switch is on', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);
      _schedule(draft);
      draft.sharedCapacity.text = '10.00';
      draft.setPerLegCapacity(true);
      draft.segments[0].capacity.text = '4.50';
      draft.segments[0].parcels.text = '1';
      draft.segments[1].capacity.text = '7';

      final legs = draft.toLegDrafts();

      expect(legs[0].capacityKg, 4.5);
      expect(legs[0].capacityParcels, 1);
      expect(legs[1].capacityKg, 7.0);
      expect(legs[1].capacityParcels, isNull);
    });

    test('turning the switch on pre-fills only what is empty', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);
      draft
        ..sharedCapacity.text = '7.5'
        ..sharedParcels.text = '2';
      draft.segments[1].capacity.text = '3';
      draft.segments[1].parcels.text = '9';

      draft.setPerLegCapacity(true);

      expect(draft.perLegCapacity, isTrue);
      expect(draft.segments[0].capacity.text, '7.5');
      expect(draft.segments[0].parcels.text, '2');
      // What the traveller already typed is never overwritten.
      expect(draft.segments[1].capacity.text, '3');
      expect(draft.segments[1].parcels.text, '9');
    });

    test('turning it off keeps the leg values but sends the shared ones', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);
      _schedule(draft);
      draft
        ..sharedCapacity.text = '5.00'
        ..setPerLegCapacity(true);
      draft.segments[0].capacity.text = '4';
      draft.segments[1].capacity.text = '6';

      draft.setPerLegCapacity(false);

      expect(draft.segments[0].capacity.text, '4', reason: 'kept in memory');
      expect(draft.segments[1].capacity.text, '6');
      expect(draft.toLegDrafts().map((leg) => leg.capacityKg), [5.0, 5.0]);
    });

    test('a leg added while per-leg is on starts from the shared values', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      addTearDown(draft.dispose);
      draft.sharedCapacity.text = '8.00';
      draft.sharedParcels.text = '4';
      draft.setPerLegCapacity(true);

      draft.appendStop(paris);
      expect(draft.segments.last.capacity.text, '8.00');
      expect(draft.segments.last.parcels.text, '4');

      // A stop inserted in the middle splits a leg; its new half starts from
      // the shared values too.
      draft.insertStopAfter(0, marseille);
      expect(draft.segments[1].capacity.text, '8.00');
      expect(draft.segments[1].parcels.text, '4');
    });

    test('validation of the shared weight and parcel limit', () {
      final draft = JourneyRouteDraft();
      addTearDown(draft.dispose);

      expect(draft.sharedCapacityIssues(_copy).capacity, 'capacity');
      for (final invalid in ['0', '0.001', '20000.01', '1.234']) {
        draft.sharedCapacity.text = invalid;
        expect(
          draft.sharedCapacityIssues(_copy).capacity,
          'capacity',
          reason: invalid,
        );
      }
      for (final valid in ['0.01', '5,5', '10.00', '20000']) {
        draft.sharedCapacity.text = valid;
        expect(
          draft.sharedCapacityIssues(_copy).capacity,
          isNull,
          reason: valid,
        );
      }

      expect(draft.sharedCapacityIssues(_copy).parcels, isNull);
      for (final invalid in ['0', '10001', '2.5']) {
        draft.sharedParcels.text = invalid;
        expect(
          draft.sharedCapacityIssues(_copy).parcels,
          'parcels',
          reason: invalid,
        );
      }
      draft.sharedParcels.text = '10000';
      expect(draft.sharedCapacityIssues(_copy).parcels, isNull);
    });

    test('a leg reports a capacity problem only in per-leg mode', () {
      final draft = _validTwoStops();
      addTearDown(draft.dispose);
      expect(draft.issuesFor(0, _copy).capacity, isNull);

      draft.setPerLegCapacity(true);
      draft.segments.first.capacity.text = '0';

      expect(draft.issuesFor(0, _copy).capacity, 'capacity');
      expect(draft.sharedCapacityIssues(_copy).capacity, isNull);
    });

    test(
      'editing equal legs fills the shared field and keeps the switch off',
      () {
        final draft = JourneyRouteDraft.fromJourney(_savedJourney());
        addTearDown(draft.dispose);

        expect(draft.perLegCapacity, isFalse);
        expect(draft.sharedCapacity.text, '12.00');
        expect(draft.sharedParcels.text, isEmpty);
        expect(draft.toLegDrafts().map((leg) => leg.capacityKg), [12.0, 12.0]);
      },
    );

    test(
      'editing unequal legs keeps each one and sends them back unchanged',
      () {
        final journey = _savedJourney(
          capacityA: '10.00',
          capacityB: '20.00',
          parcelsA: 2,
          parcelsB: 3,
        );
        final draft = JourneyRouteDraft.fromJourney(journey);
        addTearDown(draft.dispose);

        expect(draft.perLegCapacity, isTrue);
        expect(draft.segments[0].capacity.text, '10.00');
        expect(draft.segments[1].capacity.text, '20.00');

        // An untouched edit is the same journey back.
        final legs = draft.toLegDrafts();
        expect(legs.map((leg) => leg.capacityKg), [10.0, 20.0]);
        expect(legs.map((leg) => leg.capacityParcels), [2, 3]);
      },
    );
  });

  // -------------------------------------------------------------------------
  group('the handover window', () {
    ({DateTime start, DateTime end})? windowOf(JourneyRouteDraft draft) =>
        draft.effectiveWindow(1);

    test('before a flight the quick choices end an hour before it leaves', () {
      final draft = _timedThreeStops();
      addTearDown(draft.dispose);
      final leaves = draft.segments[0].departAt!;
      final gate = leaves.subtract(const Duration(hours: 1));

      expect(draft.quickHoursFor(0), [2, 3]);
      for (final hours in [2, 3]) {
        draft.setStopWindowHours(0, hours);
        expect(draft.effectiveWindow(0), (
          start: leaves.subtract(Duration(hours: hours)),
          end: gate,
        ));
      }

      // One hour before is when the traveler is at the gate: not a choice.
      draft.setStopWindowHours(0, 1);
      expect(draft.stops[0].windowHours, 3);
    });

    test('before a drive the quick choices run until leaving', () {
      final draft = _naiveThreeStops();
      addTearDown(draft.dispose);
      final leaves = draft.segments[0].departAt!;

      expect(draft.quickHoursFor(0), [1, 2]);
      draft.setStopWindowHours(0, 1);
      expect(draft.effectiveWindow(0), (
        start: leaves.subtract(const Duration(hours: 1)),
        end: leaves,
      ));
    });

    test('at an intermediate stop the start is clamped to the arrival', () {
      final draft = _timedThreeStops();
      addTearDown(draft.dispose);
      final arrives = draft.segments[0].arriveAt!;
      final leaves = draft.segments[1].departAt!;
      final oneHourBefore = leaves.subtract(const Duration(hours: 1));
      final twoHoursBefore = leaves.subtract(const Duration(hours: 2));
      expect(oneHourBefore.isBefore(arrives), isFalse);

      draft.setStopWindowHours(1, 1);
      expect(windowOf(draft), (start: oneHourBefore, end: leaves));

      draft.setStopWindowHours(1, 2);
      expect(twoHoursBefore.isBefore(arrives), isTrue);
      expect(windowOf(draft), (start: arrives, end: leaves));
    });

    test('quick choices at the last stop run after arriving', () {
      final draft = _timedThreeStops();
      addTearDown(draft.dispose);
      final arrives = draft.segments[1].arriveAt!;

      draft.setStopWindowHours(2, 1);
      expect(draft.effectiveWindow(2), (
        start: arrives,
        end: arrives.add(const Duration(hours: 1)),
      ));

      draft.setStopWindowHours(2, 2);
      expect(draft.effectiveWindow(2), (
        start: arrives,
        end: arrives.add(const Duration(hours: 2)),
      ));
    });

    test('a quick choice follows a departure that moves', () {
      final draft = _timedThreeStops();
      addTearDown(draft.dispose);
      draft.setStopWindowHours(1, 2);
      expect(
        windowOf(draft)!.start,
        draft.segments[0].arriveAt,
        reason: '2 h before 12:10 is before the 11:10 arrival',
      );

      // A three-hour transfer leaves Marseille at 14:10; two hours before it
      // is now after the arrival, so the window moves with the departure.
      draft.setSegmentTransfer(1, const Duration(hours: 3));

      final leaves = draft.segments[1].departAt!;
      expect(windowOf(draft), (
        start: leaves.subtract(const Duration(hours: 2)),
        end: leaves,
      ));
      expect(windowOf(draft)!.start, isNot(draft.segments[0].arriveAt));
    });

    test('a quick choice with no times yet is no window, not an error', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(oran)
        ..setDestination(lyon);
      addTearDown(draft.dispose);

      draft.setStopWindowHours(0, 2);

      expect(draft.effectiveWindow(0), isNull);
      expect(draft.stopIssuesFor(0, _copy).window, isNull);
      expect(draft.toStopDrafts(), isEmpty);
      expect(draft.stepIsValid(JourneyFormStep.pickup, _copy), isTrue);
    });

    test('a custom window needs both ends, in order, inside the stop', () {
      final draft = _naiveThreeStops();
      addTearDown(draft.dispose);
      // Stop 1 is reached at 11:00 and left at 14:00.
      expect(draft.stopIssuesFor(1, _copy).window, isNull);

      draft.setStopWindowCustom(1, start: DateTime(2026, 10, 1, 11, 30));
      expect(draft.stopIssuesFor(1, _copy).window, 'window-incomplete');

      draft.setStopWindowCustom(1, end: DateTime(2026, 10, 1, 11, 0));
      expect(draft.stopIssuesFor(1, _copy).window, 'window-order');

      draft.setStopWindowCustom(1, end: DateTime(2026, 10, 1, 15, 0));
      expect(draft.stopIssuesFor(1, _copy).window, 'window-outside');

      draft.setStopWindowCustom(1, end: DateTime(2026, 10, 1, 13, 30));
      expect(draft.stopIssuesFor(1, _copy).window, isNull);
      final sent = draft.toStopDrafts().single;
      expect(sent.position, 1);
      expect(sent.windowStart, DateTime(2026, 10, 1, 11, 30));
      expect(sent.windowEnd, DateTime(2026, 10, 1, 13, 30));
    });

    test(
      'a quick choice replaces a custom window, and clear removes either',
      () {
        final draft = _naiveThreeStops();
        addTearDown(draft.dispose);
        draft.setStopWindowCustom(
          1,
          start: DateTime(2026, 10, 1, 11, 30),
          end: DateTime(2026, 10, 1, 13, 30),
        );

        final hours = draft.quickHoursFor(1).first;
        draft.setStopWindowHours(1, hours);

        expect(draft.stops[1].windowStart, isNull);
        expect(draft.stops[1].windowEnd, isNull);
        expect(draft.stops[1].windowHours, hours);

        draft.clearStopWindow(1);

        expect(draft.stops[1].windowHours, isNull);
        expect(draft.effectiveWindow(1), isNull);
        expect(draft.toStopDrafts(), isEmpty);
      },
    );

    test('an edit seeds a stored quick window as that quick choice', () {
      final saved = _savedJourney();
      final marseilleArrive = saved.legs[0].arriveAt!;
      final marseilleDepart = saved.legs[1].departAt!;
      final draft = JourneyRouteDraft.fromJourney(
        _savedJourney(
          stops: [
            _windowJson(
              1,
              marseilleDepart.subtract(const Duration(hours: 1)),
              marseilleDepart,
            ),
          ],
        ),
      );
      addTearDown(draft.dispose);

      expect(draft.stops[1].windowHours, 1);
      expect(draft.stops[1].windowStart, isNull);
      expect(draft.effectiveWindow(1), (
        start: marseilleDepart.subtract(const Duration(hours: 1)),
        end: marseilleDepart,
      ));
      expect(
        draft.effectiveWindow(1)!.start.isBefore(marseilleArrive),
        isFalse,
      );
    });

    test('a stored last-stop quick window seeds too', () {
      final saved = _savedJourney();
      final lyonArrive = saved.legs[1].arriveAt!;
      final draft = JourneyRouteDraft.fromJourney(
        _savedJourney(
          stops: [
            _windowJson(
              2,
              lyonArrive,
              lyonArrive.add(const Duration(hours: 2)),
            ),
          ],
        ),
      );
      addTearDown(draft.dispose);

      expect(draft.stops[2].windowHours, 2);
      expect(
        draft.effectiveWindow(2)!.end,
        lyonArrive.add(const Duration(hours: 2)),
      );
    });

    test('any other stored window seeds the absolute times', () {
      final saved = _savedJourney();
      final arrives = saved.legs[1].arriveAt!;
      final start = arrives.add(const Duration(minutes: 20));
      final end = arrives.add(const Duration(minutes: 50));
      final draft = JourneyRouteDraft.fromJourney(
        _savedJourney(stops: [_windowJson(2, start, end)]),
      );
      addTearDown(draft.dispose);

      expect(draft.stops[2].windowHours, isNull);
      expect(draft.stops[2].windowStart, start);
      expect(draft.stops[2].windowEnd, end);
      expect(draft.effectiveWindow(2), (start: start, end: end));
    });
  });

  // -------------------------------------------------------------------------
  group('validation per step', () {
    test('the two ends swap only while there is nothing between them', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      addTearDown(draft.dispose);
      draft.swapEnds();
      expect(draft.stops.map((stop) => stop.place), [algiers, jijel]);

      final three = _naiveThreeStops();
      addTearDown(three.dispose);
      final before = [for (final stop in three.stops) stop.place];
      three.swapEnds();
      expect(three.stops.map((stop) => stop.place), before);
    });

    test('route: both ends, and no stop equal to its neighbour', () {
      final empty = JourneyRouteDraft();
      addTearDown(empty.dispose);
      expect(empty.stepIsValid(JourneyFormStep.route, _copy), isFalse);

      final oneStop = JourneyRouteDraft()..setOrigin(jijel);
      addTearDown(oneStop.dispose);
      expect(oneStop.stepIsValid(JourneyFormStep.route, _copy), isFalse);

      final samePlace = JourneyRouteDraft()
        ..setOrigin(cdg)
        ..setDestination(paris);
      addTearDown(samePlace.dispose);
      expect(samePlace.stepIsValid(JourneyFormStep.route, _copy), isFalse);

      final twoStops = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      addTearDown(twoStops.dispose);
      expect(twoStops.stepIsValid(JourneyFormStep.route, _copy), isTrue);
    });

    test('legs: times, flight number and airports', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(gjl)
        ..setDestination(cdg);
      addTearDown(draft.dispose);

      expect(draft.stepIsValid(JourneyFormStep.legs, _copy), isFalse);

      draft
        ..setSegmentDeparture(0, DateTime(2026, 10, 1, 8))
        ..setSegmentArrival(0, DateTime(2026, 10, 1, 12));
      expect(
        draft.stepIsValid(JourneyFormStep.legs, _copy),
        isFalse,
        reason: 'the flight number is missing',
      );

      draft.segments.first.flightNumber.text = 'AH1006';
      expect(draft.stepIsValid(JourneyFormStep.legs, _copy), isTrue);

      draft.setSegmentArrival(0, DateTime(2026, 10, 1, 6));
      expect(draft.issuesFor(0, _copy).arrive, 'arrive-order');
      expect(draft.stepIsValid(JourneyFormStep.legs, _copy), isFalse);

      draft.setSegmentArrival(0, DateTime(2026, 10, 1, 12));
      expect(draft.stepIsValid(JourneyFormStep.legs, _copy), isTrue);
    });

    test('legs: a city that must fly and has no airport is not complete', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      addTearDown(draft.dispose);
      draft
        ..setSegmentDeparture(0, DateTime(2026, 10, 1, 8))
        ..setSegmentArrival(0, DateTime(2026, 10, 1, 12));
      draft.segments.first.flightNumber.text = 'AH1006';

      expect(draft.issuesFor(0, _copy).needsAirports, isTrue);
      expect(draft.stepIsValid(JourneyFormStep.legs, _copy), isFalse);

      draft
        ..setStopAirport(0, gjl)
        ..setStopAirport(1, cdg);
      expect(draft.stepIsValid(JourneyFormStep.legs, _copy), isTrue);
    });

    test('the past is only refused when a clock is given', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      addTearDown(draft.dispose);
      draft
        ..sharedCapacity.text = '10.00'
        ..setSegmentDeparture(0, DateTime(2026, 10, 1, 8))
        ..setSegmentArrival(0, DateTime(2026, 10, 1, 11));

      final now = DateTime(2026, 10, 1, 9);
      expect(draft.stepIsValid(JourneyFormStep.legs, _copy), isTrue);
      expect(draft.stepIsValid(JourneyFormStep.legs, _copy, now: now), isFalse);
    });

    test('carry is always complete', () {
      final draft = JourneyRouteDraft();
      addTearDown(draft.dispose);
      expect(draft.stepIsValid(JourneyFormStep.kinds, _copy), isTrue);
      draft.setCarries(
        _activeRoots.first,
        carries: false,
        available: _activeRoots,
      );
      expect(draft.stepIsValid(JourneyFormStep.kinds, _copy), isTrue);
    });

    test('capacity: the shared field, or every leg', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      addTearDown(draft.dispose);

      expect(draft.stepIsValid(JourneyFormStep.space, _copy), isFalse);

      draft.sharedCapacity.text = '10.00';
      expect(draft.stepIsValid(JourneyFormStep.space, _copy), isTrue);

      draft.setPerLegCapacity(true);
      expect(draft.stepIsValid(JourneyFormStep.space, _copy), isTrue);

      draft.segments.first.capacity.text = '0';
      expect(draft.stepIsValid(JourneyFormStep.space, _copy), isFalse);
    });

    test('pickup: only a broken window blocks it', () {
      final draft = _naiveThreeStops();
      addTearDown(draft.dispose);
      expect(draft.stepIsValid(JourneyFormStep.pickup, _copy), isTrue);

      draft.setStopWindowCustom(1, start: DateTime(2026, 10, 1, 11, 30));
      expect(draft.stepIsValid(JourneyFormStep.pickup, _copy), isFalse);

      draft.setStopWindowCustom(1, end: DateTime(2026, 10, 1, 13, 30));
      expect(draft.stepIsValid(JourneyFormStep.pickup, _copy), isTrue);
    });

    test('review is complete on its own', () {
      final draft = JourneyRouteDraft();
      addTearDown(draft.dispose);
      expect(draft.stepIsValid(JourneyFormStep.review, _copy), isTrue);
    });

    test('the form is valid exactly when every step is', () {
      final draft = _validTwoStops();
      addTearDown(draft.dispose);

      for (final step in JourneyFormStep.values) {
        expect(draft.stepIsValid(step, _copy), isTrue, reason: '$step');
      }
      expect(draft.isValid(_copy), isTrue);

      // One answer taken away makes its own step fail, and the whole form.
      draft.sharedCapacity.text = '';
      expect(draft.isValid(_copy), isFalse);
      for (final step in JourneyFormStep.values) {
        expect(
          draft.stepIsValid(step, _copy),
          step != JourneyFormStep.space,
          reason: '$step',
        );
      }
    });
  });
}
