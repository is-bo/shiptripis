/// Phase 8F-A: the route model, without a widget in sight.
///
/// The finding these exist for is a single sentence: a traveller with
/// Jijel → Paris who wanted Jijel → Algiers → Paris had to delete Paris to get
/// there. So the first group is that exact sequence, asserted on the model
/// rather than described in a comment.
///
/// The mode group is written as country pairs on purpose. The rule is about
/// road networks, not about Algeria being special, and the same code has to
/// keep France ↔ Germany driveable while refusing Jijel ↔ Marseille.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/time/place_clock.dart';
import 'package:shiptrip/data/repositories.dart' show TransportModeDraft;
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/journey.dart';
import 'package:shiptrip/domain/transport_rules.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';

// ---------------------------------------------------------------------------
// Catalogue fixtures
// ---------------------------------------------------------------------------

int _nextId = 1;

CanonicalPlace _city(String name, String country, {String? zone}) {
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

/// An airport resolves to the city it serves, which is what makes
/// "CDG then Paris" the same stop twice rather than a leg.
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
    );

late CanonicalPlace jijel;
late CanonicalPlace algiers;
late CanonicalPlace oran;
late CanonicalPlace paris;
late CanonicalPlace marseille;
late CanonicalPlace madrid;
late CanonicalPlace berlin;
late CanonicalPlace canary;
late CanonicalPlace gjl;
late CanonicalPlace alg;
late CanonicalPlace cdg;
late CanonicalPlace mad;

void _buildCatalogue() {
  jijel = _city('Jijel', 'DZ', zone: 'Africa/Algiers');
  algiers = _city('Algiers', 'DZ', zone: 'Africa/Algiers');
  oran = _city('Oran', 'DZ', zone: 'Africa/Algiers');
  paris = _city('Paris', 'FR', zone: 'Europe/Paris');
  marseille = _city('Marseille', 'FR', zone: 'Europe/Paris');
  madrid = _city('Madrid', 'ES', zone: 'Europe/Madrid');
  berlin = _city('Berlin', 'DE', zone: 'Europe/Berlin');
  canary = _city('Las Palmas', 'ES', zone: 'Atlantic/Canary');
  gjl = _airport('Jijel Ferhat Abbas', 'GJL', jijel);
  alg = _airport('Houari Boumediene', 'ALG', algiers);
  cdg = _airport('Charles de Gaulle', 'CDG', paris);
  mad = _airport('Barajas', 'MAD', madrid);
}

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

/// Fills in everything a segment needs so validation is about the route,
/// not about blank fields.
void _completeSegments(JourneyRouteDraft draft, {DateTime? from}) {
  final start = from ?? DateTime(2026, 10, 1, 8);
  draft.sharedCapacity.text = '10.00';
  for (var i = 0; i < draft.segments.length; i++) {
    final segment = draft.segments[i];
    draft.setSegmentDeparture(i, start.add(Duration(hours: i * 6)));
    draft.setSegmentArrival(i, start.add(Duration(hours: i * 6 + 3)));
    if (segment.mode.isFlight) segment.flightNumber.text = 'AH1006';
  }
}

List<String> _stopNames(JourneyRouteDraft draft) =>
    draft.stops.map((s) => s.place.name).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_buildCatalogue);

  // -------------------------------------------------------------------------
  group('the finding: inserting a stop between two others', () {
    test('Jijel to Paris starts as one segment', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);

      expect(_stopNames(draft), ['Jijel', 'Paris']);
      expect(draft.segments, hasLength(1));
      addTearDown(draft.dispose);
    });

    test('Algiers goes in the middle without Paris coming out', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);

      draft.insertStopAfter(0, algiers);

      expect(_stopNames(draft), ['Jijel', 'Algiers', 'Paris']);
      // The destination is untouched — the whole point of the change.
      expect(draft.destination!.place.name, 'Paris');
      expect(draft.segments, hasLength(2));
      addTearDown(draft.dispose);
    });

    test('a second stop goes in without disturbing the first', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);

      draft.insertStopAfter(1, oran);

      expect(_stopNames(draft), ['Jijel', 'Algiers', 'Oran', 'Paris']);
      expect(draft.segments, hasLength(3));
      addTearDown(draft.dispose);
    });

    test('order follows where the stop was inserted, not when', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, oran);

      // Inserted before Oran, though added after it.
      draft.insertStopAfter(0, algiers);

      expect(_stopNames(draft), ['Jijel', 'Algiers', 'Oran', 'Paris']);
      addTearDown(draft.dispose);
    });

    test('removing a middle stop rejoins the route', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);

      draft.removeStop(1);

      expect(_stopNames(draft), ['Jijel', 'Paris']);
      expect(draft.segments, hasLength(1));
      addTearDown(draft.dispose);
    });

    test('an endpoint is not removable as if it were a stopover', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);

      draft
        ..removeStop(0)
        ..removeStop(2);

      expect(_stopNames(draft), ['Jijel', 'Algiers', 'Paris']);
      addTearDown(draft.dispose);
    });

    test('changing a middle stop leaves both ends alone', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);

      draft.setStop(1, oran);

      expect(_stopNames(draft), ['Jijel', 'Oran', 'Paris']);
      addTearDown(draft.dispose);
    });

    test('an intermediate stop can be reordered', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);
      draft.insertStopAfter(1, oran);

      draft.moveStop(2, earlier: true);

      expect(_stopNames(draft), ['Jijel', 'Oran', 'Algiers', 'Paris']);
      addTearDown(draft.dispose);
    });

    test('a reorder cannot push an endpoint out of position', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);

      draft.moveStop(1, earlier: true);

      expect(_stopNames(draft), ['Jijel', 'Algiers', 'Paris']);
      addTearDown(draft.dispose);
    });

    test('the leg chain is always connected end to end', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);
      draft.setStopAirport(1, alg);
      draft.setStopAirport(2, cdg);
      _completeSegments(draft);

      final legs = draft.toLegDrafts();

      expect(legs.map((l) => l.position), [0, 1]);
      for (var i = 0; i < legs.length - 1; i++) {
        expect(legs[i].destinationPlaceId, legs[i + 1].originPlaceId);
      }
      addTearDown(draft.dispose);
    });
  });

  // -------------------------------------------------------------------------
  group('modes follow what is physically possible', () {
    test('Algeria to France cannot be driven', () {
      expect(driveIsAvailable('DZ', 'FR'), isFalse);
      expect(availableModes(jijel, marseille), {LegMode.flight});
    });

    test('France to Algeria cannot be driven either', () {
      expect(availableModes(paris, algiers), {LegMode.flight});
    });

    test('Algerian domestic legs can be driven', () {
      expect(availableModes(jijel, algiers), {LegMode.flight, LegMode.drive});
    });

    test('France to Germany and France to Spain stay driveable', () {
      expect(availableModes(paris, berlin), contains(LegMode.drive));
      expect(availableModes(marseille, madrid), contains(LegMode.drive));
    });

    test('the new countries drive only where a road joins them', () {
      expect(driveIsAvailable('PT', 'ES'), isTrue);
      expect(driveIsAvailable('NL', 'BE'), isTrue);
      expect(driveIsAvailable('IT', 'CH'), isTrue);
      expect(driveIsAvailable('BE', 'DZ'), isFalse);
      expect(driveIsAvailable('TN', 'DZ'), isTrue);
      expect(driveIsAvailable('US', 'CA'), isTrue);
      expect(driveIsAvailable('SA', 'AE'), isTrue);
      expect(driveIsAvailable('QA', 'SA'), isTrue);
      expect(driveIsAvailable('GB', 'FR'), isFalse);
      expect(driveIsAvailable('MA', 'ES'), isFalse);
      expect(driveIsAvailable('TR', 'DE'), isFalse);
      expect(driveIsAvailable('CN', 'CN'), isTrue);
    });

    test('an undeclared country fails closed', () {
      expect(driveIsAvailable('DZ', 'MA'), isFalse);
      expect(driveIsAvailable('', 'FR'), isFalse);
    });

    test('the editor will not accept a drive across the boundary', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(marseille);

      draft.setSegmentMode(0, LegMode.drive);

      expect(draft.segments.first.mode, LegMode.flight);
      expect(draft.segmentMustFly(0), isTrue);
      addTearDown(draft.dispose);
    });

    test('a domestic segment accepts a drive', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);

      draft.setSegmentMode(0, LegMode.drive);

      expect(draft.segments.first.mode, LegMode.drive);
      expect(draft.segmentMustFly(0), isFalse);
      addTearDown(draft.dispose);
    });

    test('defaults help without inventing an impossible mode', () {
      expect(defaultModeFor(jijel, algiers), LegMode.drive);
      expect(defaultModeFor(paris, berlin), LegMode.drive);
      expect(defaultModeFor(alg, cdg), LegMode.flight);
      expect(defaultModeFor(jijel, paris), LegMode.flight);
    });

    test('a stop change that crosses the boundary re-derives the mode', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      draft.setSegmentMode(0, LegMode.drive);
      expect(draft.segments.first.mode, LegMode.drive);

      // Same journey, new destination — and now it cannot be driven.
      draft.setDestination(marseille);

      expect(draft.segments.first.mode, LegMode.flight);
      addTearDown(draft.dispose);
    });

    test('inserting a stop splits one flight into a drive and a flight', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      expect(draft.segments.first.mode, LegMode.flight);
      draft.segments.first.flightNumber.text = 'AH1006';

      draft.insertStopAfter(0, algiers);

      expect(draft.segments[0].mode, LegMode.drive);
      expect(draft.segments[1].mode, LegMode.flight);
      // The number belongs to the half that still flies, so it is carried
      // rather than retyped.
      expect(draft.segments[0].flightNumber.text, isEmpty);
      expect(draft.segments[1].flightNumber.text, 'AH1006');
      addTearDown(draft.dispose);
    });
  });

  // -------------------------------------------------------------------------
  group('a flight needs airports, and says so', () {
    test(
      'two cities across the boundary are flagged, not silently changed',
      () {
        final draft = JourneyRouteDraft()
          ..setOrigin(jijel)
          ..setDestination(paris);
        _completeSegments(draft);

        final issues = draft.issuesFor(0, _copy);

        expect(issues.needsAirports, isTrue);
        expect(draft.isValid(_copy), isFalse);
        // The cities are untouched: nothing became an airport behind the
        // traveller's back.
        expect(draft.stops.first.place.name, 'Jijel');
        expect(draft.stops.first.airport, isNull);
        addTearDown(draft.dispose);
      },
    );

    test('choosing an airport keeps the city as the stop', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);

      draft.setStopAirport(1, cdg);

      expect(draft.stops[1].place.name, 'Paris');
      expect(draft.stops[1].airport?.iataCode, 'CDG');
      expect(draft.stops[1].endpoint.iataCode, 'CDG');
      addTearDown(draft.dispose);
    });

    test('with both airports chosen the flight validates', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.setStopAirport(0, gjl);
      draft.setStopAirport(1, cdg);
      _completeSegments(draft);

      expect(draft.issuesFor(0, _copy).needsAirports, isFalse);
      expect(draft.isValid(_copy), isTrue);
      addTearDown(draft.dispose);
    });

    test('the airport is what the leg carries; the city is the journey', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);
      draft.setStopAirport(1, alg);
      draft.setStopAirport(2, cdg);
      _completeSegments(draft);

      final legs = draft.toLegDrafts();

      expect(legs[0].originPlaceId, jijel.id);
      expect(legs[0].destinationPlaceId, alg.id);
      expect(legs[1].originPlaceId, alg.id);
      expect(legs[1].destinationPlaceId, cdg.id);
      // The journey still starts in Jijel and ends in Paris.
      expect(draft.startPlaceId, jijel.id);
      expect(draft.destinationPlaceId, paris.id);
      addTearDown(draft.dispose);
    });

    test('an airport of another city stands for itself as the endpoint', () {
      // The traveller named Marseille, then searched and chose a Paris
      // airport. The server matches the journey's endpoints to its legs, so
      // sending Marseille with a CDG leg was refused on save.
      final draft = JourneyRouteDraft()
        ..setOrigin(algiers)
        ..setDestination(marseille);
      draft.setStopAirport(0, alg);
      draft.setStopAirport(1, cdg);
      _completeSegments(draft);

      final legs = draft.toLegDrafts();

      expect(legs.single.originPlaceId, alg.id);
      expect(legs.single.destinationPlaceId, cdg.id);
      expect(draft.startPlaceId, algiers.id);
      expect(draft.destinationPlaceId, cdg.id);
      addTearDown(draft.dispose);
    });

    test('changing the city drops an airport that no longer serves it', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.setStopAirport(1, cdg);
      expect(draft.stops[1].airport, isNotNull);

      draft.setStop(1, madrid);

      expect(draft.stops[1].airport, isNull);
      addTearDown(draft.dispose);
    });

    test('an airport chosen directly as a stop stands for itself', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(alg)
        ..setDestination(cdg);

      expect(draft.stops.first.resolvesToAirport, isTrue);
      expect(draft.stops.first.airport, isNull);
      expect(draft.segments.first.mode, LegMode.flight);
      addTearDown(draft.dispose);
    });
  });

  // -------------------------------------------------------------------------
  group('two stops in one city are not a leg', () {
    test('an airport and the city it serves are the same stop', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(cdg)
        ..setDestination(paris);
      _completeSegments(draft);

      expect(draft.issuesFor(0, _copy).stopsAreTheSamePlace, isTrue);
      expect(draft.isValid(_copy), isFalse);
      addTearDown(draft.dispose);
    });

    test('two different cities are a leg', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      _completeSegments(draft);

      expect(draft.issuesFor(0, _copy).stopsAreTheSamePlace, isFalse);
      expect(draft.isValid(_copy), isTrue);
      addTearDown(draft.dispose);
    });
  });

  // -------------------------------------------------------------------------
  group('reopening a saved journey', () {
    Journey savedJourney() => Journey.fromJson({
      'id': 7,
      'traveler_id': 42,
      'traveler_name': 'Amina',
      'status': 'draft',
      'notes': 'Driving to Algiers first',
      'editable': true,
      'start_place': {
        'id': jijel.id,
        'name': 'Jijel',
        'display_label': 'Jijel',
        'place_type': 'locality',
        'country_code': 'DZ',
        'matching_locality_id': jijel.matchingLocalityId,
      },
      'destination_place': {
        'id': paris.id,
        'name': 'Paris',
        'display_label': 'Paris',
        'place_type': 'locality',
        'country_code': 'FR',
        'matching_locality_id': paris.matchingLocalityId,
      },
      'legs': [
        {
          'id': 101,
          'position': 0,
          'mode': 'DRIVE',
          'origin_place': {
            'id': jijel.id,
            'name': 'Jijel',
            'display_label': 'Jijel',
            'place_type': 'locality',
            'country_code': 'DZ',
            'matching_locality_id': jijel.matchingLocalityId,
          },
          'destination_place': {
            'id': alg.id,
            'name': 'Houari Boumediene',
            'display_label': 'Houari Boumediene (ALG)',
            'place_type': 'airport',
            'iata_code': 'ALG',
            'country_code': 'DZ',
            'matching_locality_id': algiers.matchingLocalityId,
          },
          'depart_at': '2026-10-01T08:00:00Z',
          'arrive_at': '2026-10-01T13:00:00Z',
          'capacity_kg': '12.00',
          'flight_number': '',
          'proofs': const [],
        },
        {
          'id': 102,
          'position': 1,
          'mode': 'FLIGHT',
          'origin_place': {
            'id': alg.id,
            'name': 'Houari Boumediene',
            'display_label': 'Houari Boumediene (ALG)',
            'place_type': 'airport',
            'iata_code': 'ALG',
            'country_code': 'DZ',
            'matching_locality_id': algiers.matchingLocalityId,
          },
          'destination_place': {
            'id': cdg.id,
            'name': 'Charles de Gaulle',
            'display_label': 'Charles de Gaulle (CDG)',
            'place_type': 'airport',
            'iata_code': 'CDG',
            'country_code': 'FR',
            'matching_locality_id': paris.matchingLocalityId,
          },
          'depart_at': '2026-10-01T15:00:00Z',
          'arrive_at': '2026-10-01T18:00:00Z',
          'capacity_kg': '12.00',
          'flight_number': 'AH1006',
          'proofs': const [],
        },
      ],
    });

    test('every stop, mode, time and capacity is prepopulated', () {
      final draft = JourneyRouteDraft.fromJourney(savedJourney());

      expect(draft.stops, hasLength(3));
      expect(draft.segments, hasLength(2));
      expect(draft.segments[0].mode, LegMode.drive);
      expect(draft.segments[1].mode, LegMode.flight);
      expect(draft.segments[1].flightNumber.text, 'AH1006');
      expect(draft.sharedCapacity.text, '12.00');
      expect(draft.perLegCapacity, isFalse, reason: 'the legs agree');
      expect(draft.segments[0].departAt, isNotNull);
      addTearDown(draft.dispose);
    });

    test('the last stop reads as the city, reached via its airport', () {
      final draft = JourneyRouteDraft.fromJourney(savedJourney());

      expect(draft.stops.last.place.name, 'Paris');
      expect(draft.stops.last.airport?.iataCode, 'CDG');
      addTearDown(draft.dispose);
    });

    test('leg identity survives so proof can survive with it', () {
      final draft = JourneyRouteDraft.fromJourney(savedJourney());

      expect(draft.segments.map((s) => s.id), [101, 102]);
      expect(draft.toLegDrafts().map((l) => l.id), [101, 102]);
      addTearDown(draft.dispose);
    });

    test('inserting a stop makes the split half a new leg, not the old one', () {
      final draft = JourneyRouteDraft.fromJourney(savedJourney());

      draft.insertStopAfter(0, oran);

      // The flight is untouched and keeps its identity — and therefore its
      // reviewed proof. Neither half of the split drive does: a leg's identity
      // is the pair of places it joins, and both halves join a new pair.
      expect(draft.segments.last.id, 102);
      expect(draft.segments[0].id, isNull);
      expect(draft.segments[1].id, isNull);
      addTearDown(draft.dispose);
    });

    test('changing a stop drops the identity of the legs it touches', () {
      final draft = JourneyRouteDraft.fromJourney(savedJourney());

      draft.setStop(1, oran);

      expect(draft.segments[0].id, isNull);
      expect(draft.segments[1].id, isNull);
      addTearDown(draft.dispose);
    });

    test('an untouched route sends every leg back with its id', () {
      final draft = JourneyRouteDraft.fromJourney(savedJourney());

      final legs = draft.toLegDrafts();

      expect(legs[0].id, 101);
      expect(legs[1].id, 102);
      expect(legs[1].mode, TransportModeDraft.flight);
      expect(legs[1].flightNumber, 'AH1006');
      addTearDown(draft.dispose);
    });

    test(
      'saved legs come back timed by hand, with their gaps as transfers',
      () {
        final draft = JourneyRouteDraft.fromJourney(savedJourney());
        addTearDown(draft.dispose);

        expect(draft.segments[0].duration, isNull);
        expect(draft.segments[1].duration, isNull);
        expect(draft.segments[0].transfer, isNull);
        // Leg 0 lands at 13:00Z, leg 1 leaves at 15:00Z.
        expect(draft.segments[1].transfer, const Duration(hours: 2));
      },
    );
  });

  // -------------------------------------------------------------------------
  group('validation before the round trip', () {
    test('creation rejects past and current departures with a fixed clock', () {
      final now = DateTime.utc(2026, 10, 1, 8);
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      addTearDown(draft.dispose);
      draft.sharedCapacity.text = '10.00';

      for (final departure in [now.subtract(const Duration(seconds: 1)), now]) {
        draft.setSegmentDeparture(0, departure);
        draft.setSegmentArrival(0, departure.add(const Duration(hours: 1)));
        expect(draft.isValid(_copy, now: now), isFalse);
        expect(
          draft
              .issuesFor(0, _copy, now: now, pastDepartureError: 'past')
              .depart,
          'past',
        );
      }

      draft.setSegmentDeparture(0, now.add(const Duration(minutes: 1)));
      draft.setSegmentArrival(0, now.add(const Duration(hours: 1)));
      expect(draft.isValid(_copy, now: now), isTrue);
    });

    test('a segment with no departure is not submittable', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      draft.sharedCapacity.text = '10.00';

      expect(draft.issuesFor(0, _copy).depart, 'depart-required');
      expect(draft.isValid(_copy), isFalse);
      addTearDown(draft.dispose);
    });

    test('a flight with no number is not submittable', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(gjl)
        ..setDestination(cdg);
      _completeSegments(draft);
      draft.segments.first.flightNumber.text = '';

      expect(draft.issuesFor(0, _copy).flightNumber, 'required');
      addTearDown(draft.dispose);
    });

    test('capacity that rounds to zero is refused', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      _completeSegments(draft);
      draft.sharedCapacity.text = '0.004';

      expect(draft.sharedCapacityIssues(_copy).capacity, 'capacity');
      expect(draft.isValid(_copy), isFalse);
      addTearDown(draft.dispose);
    });

    test('legs must depart in order', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);
      draft.setStopAirport(1, alg);
      draft.setStopAirport(2, cdg);
      _completeSegments(draft);
      draft.setSegmentDeparture(1, DateTime(2026, 9, 1, 8));

      expect(draft.issuesFor(1, _copy).depart, isNotNull);
      addTearDown(draft.dispose);
    });

    test('a full valid route submits every leg in order', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      draft.insertStopAfter(0, algiers);
      draft.setStopAirport(1, alg);
      draft.setStopAirport(2, cdg);
      _completeSegments(draft);

      expect(draft.isValid(_copy), isTrue);
      final legs = draft.toLegDrafts();
      expect(legs, hasLength(2));
      expect(legs[0].mode, TransportModeDraft.drive);
      expect(legs[1].mode, TransportModeDraft.flight);
      expect(legs[0].departAt.isBefore(legs[1].departAt), isTrue);
      addTearDown(draft.dispose);
    });
  });

  // -------------------------------------------------------------------------
  group('journey times: duration mode, transfers and rescheduling', () {
    const parisZone = 'Europe/Paris';
    const algiersZone = 'Africa/Algiers';

    DateTime at(String zone, DateTime wall) => PlaceClock.instant(zone, wall);
    DateTime wallAt(String zone, DateTime instant) =>
        PlaceClock.wall(zone, instant);

    JourneyRouteDraft oranToMarseille() => JourneyRouteDraft()
      ..setOrigin(oran)
      ..setDestination(marseille);

    test('duration mode recalculates the arrival when the departure moves', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      draft.setSegmentDeparture(0, departs);
      draft.setSegmentDuration(0, const Duration(hours: 1, minutes: 50));
      expect(
        draft.segments[0].arriveAt,
        departs.add(const Duration(hours: 1, minutes: 50)),
      );

      final later = departs.add(const Duration(hours: 2, minutes: 30));
      draft.setSegmentDeparture(0, later);

      expect(draft.segments[0].duration, const Duration(hours: 1, minutes: 50));
      expect(
        draft.segments[0].arriveAt,
        later.add(const Duration(hours: 1, minutes: 50)),
      );
    });

    test('a hand-entered arrival is kept until a duration replaces it', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      final arrival = departs.add(const Duration(hours: 3));
      draft
        ..setSegmentDeparture(0, departs)
        ..setSegmentArrival(0, arrival);
      expect(draft.segments[0].duration, isNull);

      draft.setSegmentDeparture(0, departs.add(const Duration(minutes: 30)));
      expect(draft.segments[0].arriveAt, arrival);
      expect(draft.segments[0].duration, isNull);
    });

    test('a duration after a manual arrival switches the leg back', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      draft
        ..setSegmentDeparture(0, departs)
        ..setSegmentArrival(0, departs.add(const Duration(hours: 3)));

      draft.setSegmentDuration(0, const Duration(hours: 2));

      expect(draft.segments[0].duration, const Duration(hours: 2));
      expect(draft.segments[0].arriveAt, departs.add(const Duration(hours: 2)));
    });

    test('the arrival field always returns the leg to manual mode', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      final arrival = departs.add(const Duration(hours: 3));
      draft
        ..setSegmentDeparture(0, departs)
        ..setSegmentDuration(0, const Duration(hours: 2));

      draft.setSegmentArrival(0, arrival);

      expect(draft.segments[0].duration, isNull);
      expect(draft.segments[0].arriveAt, arrival);
    });

    test('a transfer chip times the departure from the previous arrival', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(oran)
        ..setDestination(paris);
      addTearDown(draft.dispose);
      draft.insertStopAfter(0, marseille);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      draft.setSegmentDeparture(0, departs);
      draft.setSegmentDuration(0, const Duration(hours: 1, minutes: 50));
      final landed = draft.segments[0].arriveAt!;

      draft.setSegmentTransfer(1, const Duration(hours: 1));

      expect(draft.segments[1].departAt, landed.add(const Duration(hours: 1)));
      expect(draft.segments[1].transfer, const Duration(hours: 1));
      // Oran 09:20 is 08:20 UTC; +1h50 +1h transfer is 12:10 in Marseille.
      expect(
        wallAt(parisZone, draft.segments[1].departAt!),
        DateTime.utc(2026, 12, 6, 12, 10),
      );
    });

    test('a transfer chip recalculates a duration-mode arrival too', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(oran)
        ..setDestination(paris);
      addTearDown(draft.dispose);
      draft.insertStopAfter(0, marseille);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      draft.setSegmentDeparture(0, departs);
      draft.setSegmentDuration(0, const Duration(hours: 1, minutes: 50));
      draft
        ..setSegmentTransfer(1, const Duration(hours: 1))
        ..setSegmentDuration(1, const Duration(hours: 2));
      final before = draft.segments[1].arriveAt!;

      draft.setSegmentTransfer(1, const Duration(hours: 3));

      expect(
        draft.segments[1].departAt,
        draft.segments[0].arriveAt!.add(const Duration(hours: 3)),
      );
      expect(
        draft.segments[1].arriveAt,
        draft.segments[0].arriveAt!.add(const Duration(hours: 5)),
      );
      expect(before, isNot(draft.segments[1].arriveAt));
    });

    test('an invalid manual departure never overwrites the transfer', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(oran)
        ..setDestination(paris);
      addTearDown(draft.dispose);
      draft.insertStopAfter(0, marseille);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      draft.setSegmentDeparture(0, departs);
      draft.setSegmentDuration(0, const Duration(hours: 1, minutes: 50));
      final landed = draft.segments[0].arriveAt!;
      draft.setSegmentTransfer(1, const Duration(hours: 1));

      final earlier = landed.subtract(const Duration(minutes: 30));
      draft.setSegmentDeparture(1, earlier);

      expect(draft.segments[1].departAt, earlier);
      expect(draft.segments[1].transfer, const Duration(hours: 1));
      expect(draft.departsBeforePreviousArrival(1), isTrue);
    });

    test('an evening arrival plus a transfer departs after midnight', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(paris)
        ..setDestination(madrid);
      addTearDown(draft.dispose);
      draft.insertStopAfter(0, marseille);
      draft
        ..setSegmentDeparture(0, at(parisZone, DateTime(2026, 7, 10, 21)))
        ..setSegmentArrival(0, at(parisZone, DateTime(2026, 7, 10, 23, 30)));

      draft.setSegmentTransfer(1, const Duration(hours: 2));

      expect(
        wallAt(parisZone, draft.segments[1].departAt!),
        DateTime.utc(2026, 7, 11, 1, 30),
      );
    });

    test('a four-hour journey from 22:30 lands at 02:30 the next day', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      draft.setSegmentDeparture(
        0,
        at(parisZone, DateTime(2026, 7, 10, 22, 30)),
      );

      draft.setSegmentDuration(0, const Duration(hours: 4));

      expect(
        wallAt(parisZone, draft.segments[0].arriveAt!),
        DateTime.utc(2026, 7, 11, 2, 30),
      );
    });

    test('a custom duration the chips do not offer is honoured', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      draft.setSegmentDeparture(0, departs);

      draft.setSegmentDuration(0, const Duration(hours: 2, minutes: 45));

      expect(
        draft.segments[0].arriveAt,
        departs.add(const Duration(hours: 2, minutes: 45)),
      );
    });

    test('a flight from Algiers lands in Paris on the Paris clock', () {
      for (final (departure, landingHour) in [
        (DateTime(2026, 7, 10, 10), 13),
        (DateTime(2026, 1, 10, 10), 12),
      ]) {
        final draft = oranToMarseille();
        addTearDown(draft.dispose);
        draft.setSegmentDeparture(0, at(algiersZone, departure));
        draft.setSegmentDuration(0, const Duration(hours: 2));

        expect(
          wallAt(parisZone, draft.segments[0].arriveAt!),
          DateTime.utc(
            departure.year,
            departure.month,
            departure.day,
            landingHour,
          ),
        );
      }
    });

    test('a drive across the spring clock change keeps its real duration', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(paris)
        ..setDestination(berlin);
      addTearDown(draft.dispose);
      draft.setSegmentDeparture(0, at(parisZone, DateTime(2026, 3, 29, 1)));

      draft.setSegmentDuration(0, const Duration(hours: 3));

      expect(
        wallAt(parisZone, draft.segments[0].arriveAt!),
        DateTime.utc(2026, 3, 29, 5),
      );
    });

    group('recalculate from the arrival', () {
      JourneyRouteDraft threeLegs() {
        final draft = JourneyRouteDraft()
          ..setOrigin(oran)
          ..setDestination(paris);
        draft.insertStopAfter(0, algiers);
        draft.insertStopAfter(1, marseille);
        return draft;
      }

      /// 08:00–10:00, then 11:00–13:00, then 15:00–18:00, with 1 h and 2 h
      /// transfers and duration-mode legs after the first.
      void schedule(JourneyRouteDraft draft) {
        DateTime h(int hour) => at(algiersZone, DateTime(2026, 12, 6, hour));
        draft
          ..setSegmentDeparture(0, h(8))
          ..setSegmentArrival(0, h(10))
          ..setSegmentTransfer(1, const Duration(hours: 1))
          ..setSegmentDuration(1, const Duration(hours: 2))
          ..setSegmentTransfer(2, const Duration(hours: 2))
          ..setSegmentDuration(2, const Duration(hours: 3));
      }

      test(
        'moves only the legs that overlap, keeping their lengths and gaps',
        () {
          final draft = threeLegs();
          addTearDown(draft.dispose);
          schedule(draft);

          // The first leg now lands at 12:00, after the second leaves at 11:00.
          draft.setSegmentArrival(
            0,
            at(algiersZone, DateTime(2026, 12, 6, 12)),
          );
          expect(draft.departsBeforePreviousArrival(1), isTrue);

          final moved = draft.rescheduleFrom(1);

          expect(moved, 1);
          expect(
            draft.segments[1].departAt,
            at(algiersZone, DateTime(2026, 12, 6, 13)),
          );
          expect(
            draft.segments[1].arriveAt,
            at(algiersZone, DateTime(2026, 12, 6, 15)),
          );
          expect(draft.segments[1].transfer, const Duration(hours: 1));
          // It leaves exactly as the previous one lands: no overlap, untouched.
          expect(
            draft.segments[2].departAt,
            at(algiersZone, DateTime(2026, 12, 6, 15)),
          );
          expect(
            draft.segments[2].arriveAt,
            at(algiersZone, DateTime(2026, 12, 6, 18)),
          );
          expect(draft.segments[2].transfer, const Duration(hours: 2));
        },
      );

      test('a later leg the move makes overlap moves too', () {
        final draft = threeLegs();
        addTearDown(draft.dispose);
        schedule(draft);
        draft.setSegmentArrival(0, at(algiersZone, DateTime(2026, 12, 6, 14)));

        final moved = draft.rescheduleFrom(1);

        expect(moved, 2);
        expect(
          draft.segments[1].departAt,
          at(algiersZone, DateTime(2026, 12, 6, 15)),
        );
        expect(
          draft.segments[1].arriveAt,
          at(algiersZone, DateTime(2026, 12, 6, 17)),
        );
        expect(
          draft.segments[2].departAt,
          at(algiersZone, DateTime(2026, 12, 6, 19)),
        );
        expect(
          draft.segments[2].arriveAt,
          at(algiersZone, DateTime(2026, 12, 6, 22)),
        );
        expect(draft.segments[2].transfer, const Duration(hours: 2));
      });
    });

    test('splitting a leg moves its arrival to the second half', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 9, 20));
      final arrives = at(parisZone, DateTime(2026, 12, 6, 12));
      draft
        ..setSegmentDeparture(0, departs)
        ..setSegmentArrival(0, arrives);

      draft.insertStopAfter(0, algiers);

      expect(draft.segments[0].departAt, departs);
      expect(draft.segments[0].arriveAt, isNull);
      expect(draft.segments[0].duration, isNull);
      expect(draft.segments[1].departAt, isNull);
      expect(draft.segments[1].arriveAt, arrives);
      expect(draft.segments[1].duration, isNull);
      expect(draft.segments[1].transfer, isNull);
    });

    test('continue the trip appends a leg from the old destination', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);

      draft.appendStop(madrid);

      expect(_stopNames(draft), ['Oran', 'Marseille', 'Madrid']);
      expect(draft.segments, hasLength(2));
      expect(draft.segments.last.mode, defaultModeFor(marseille, madrid));
      expect(draft.segments.last.departAt, isNull);
      expect(draft.segments.last.arriveAt, isNull);
    });

    test('removing a stop hands the arrival to the survivor, by hand', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(oran)
        ..setDestination(paris);
      addTearDown(draft.dispose);
      draft.insertStopAfter(0, marseille);
      final departs = at(algiersZone, DateTime(2026, 12, 6, 8));
      final arrival = at(parisZone, DateTime(2026, 12, 6, 18));
      draft
        ..setSegmentDeparture(0, departs)
        ..setSegmentDuration(0, const Duration(hours: 2))
        ..setSegmentDeparture(1, at(parisZone, DateTime(2026, 12, 6, 14)))
        ..setSegmentArrival(1, arrival);

      draft.removeStop(1);

      expect(draft.segments, hasLength(1));
      expect(draft.segments[0].arriveAt, arrival);
      expect(draft.segments[0].duration, isNull);
    });

    test('changing a stop keeps the agreed instants, read in the new zone', () {
      final draft = oranToMarseille();
      addTearDown(draft.dispose);
      final arrives = at(parisZone, DateTime(2026, 12, 6, 11, 10));
      draft
        ..setSegmentDeparture(0, at(algiersZone, DateTime(2026, 12, 6, 9, 20)))
        ..setSegmentArrival(0, arrives);

      draft.setStop(1, canary);

      expect(draft.segments[0].arriveAt, arrives);
      expect(
        wallAt('Atlantic/Canary', draft.segments[0].arriveAt!),
        DateTime.utc(2026, 12, 6, 10, 10),
      );
    });
  });
}
