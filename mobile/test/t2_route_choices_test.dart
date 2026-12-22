/// T2: the routes a trip offers, the biggest parcel it takes, and the airport
/// choices that follow a city.
///
/// The rules under test are the contract in `T2_CONTRACT.md`: pairs are kept
/// by stop identity so reordering never moves a choice, a trip always keeps
/// one route on, the wire takes positions rather than identities, and an
/// airport pick opens on the city's own airports before anything is typed.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/journey.dart';
import 'package:shiptrip/domain/transport_rules.dart' show LegMode;
import 'package:shiptrip/features/journeys/journey_create_screen.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/journeys/journey_form.dart';
import 'package:shiptrip/features/journeys/journey_form_steps.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';
import 'package:shiptrip/features/journeys/journey_route_steps.dart';
import 'package:shiptrip/features/location/canonical_place_picker_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart' show stubPlacePicker;
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/journey_form_walk.dart';
import 'support/parcel_catalogue_fixture.dart';

const _tallPhone = DeviceProfile(
  name: 'tall phone (360x1600)',
  size: Size(360, 1600),
);

late CanonicalPlace jijel;
late CanonicalPlace algiers;
late CanonicalPlace oran;
late CanonicalPlace paris;
late CanonicalPlace lyon;
late CanonicalPlace gjl;
late CanonicalPlace cdg;
late CanonicalPlace ory;
late CanonicalPlace lys;
late CanonicalPlace gjs;

int _nextId = 500;

CanonicalPlace _city(String name, String country) {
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
  );
}

CanonicalPlace _airport(String name, String iata, CanonicalPlace city) =>
    CanonicalPlace(
      id: _nextId++,
      countryCode: city.countryCode,
      type: CanonicalPlaceType.airport,
      name: name,
      displayLabel: '$name ($iata)',
      parentName: city.name,
      parentAdminLevel: '',
      iataCode: iata,
      matchingLocalityId: city.matchingLocalityId,
      matchingLocalityName: city.name,
    );

/// An airport as a search returned it, with the links the relation rules read.
CanonicalPlace _searchAirport({
  int? matchingLocalityId,
  CanonicalPlaceSearchRelation relation = CanonicalPlaceSearchRelation.unknown,
  int? contextId,
}) => CanonicalPlace(
  id: _nextId++,
  countryCode: 'DZ',
  type: CanonicalPlaceType.airport,
  name: 'Nearby Field',
  displayLabel: 'Nearby Field (NBY)',
  parentName: '',
  parentAdminLevel: '',
  iataCode: 'NBY',
  matchingLocalityId: matchingLocalityId,
  searchRelation: relation,
  searchContextId: contextId,
);

Map<String, dynamic> _placeJson(CanonicalPlace place) => {
  'id': place.id,
  'name': place.name,
  'display_label': place.displayLabel,
  'place_type': place.isAirport ? 'airport' : 'locality',
  'country_code': place.countryCode,
  'parent_name': place.parentName,
  'matching_locality_id': place.matchingLocalityId,
  'matching_locality_name': place.matchingLocalityName,
  if (place.iataCode != null) 'iata_code': place.iataCode,
};

Map<String, dynamic> _leg(
  int id,
  CanonicalPlace from,
  CanonicalPlace to, {
  String mode = 'DRIVE',
}) => {
  'id': 100 + id,
  'position': id,
  'mode': mode,
  'origin_place': _placeJson(from),
  'destination_place': _placeJson(to),
  'depart_at': '2026-12-06T0${8 + id}:00:00Z',
  'arrive_at': '2026-12-06T1${0 + id}:00:00Z',
  'capacity_kg': '10.00',
  'flight_number': mode == 'FLIGHT' ? 'AH1006' : '',
  'proof_required': false,
  'proof_state': 'not_required',
  'distance_meters': 100000,
  'proofs': const <Object>[],
};

Map<String, dynamic> _journeyJson({
  List<Map<String, dynamic>> routes = const [],
  Object? maxParcelSize,
}) => {
  'id': 7,
  'traveler_id': 42,
  'traveler_name': 'Amina Bouzid',
  'status': 'active',
  'notes': '',
  'editable': false,
  'edit_blocked_code': 'journey_not_editable',
  'start_place': _placeJson(jijel),
  'destination_place': _placeJson(paris),
  'legs': [_leg(0, jijel, algiers), _leg(1, algiers, paris, mode: 'FLIGHT')],
  'stops': <Object>[],
  'routes': routes,
  'max_parcel_size': maxParcelSize,
  'refused_categories': <Object>[],
  'accepts_fragile': true,
};

JourneyRouteDraft _threeStops() => JourneyRouteDraft()
  ..setOrigin(jijel)
  ..setDestination(paris)
  ..insertStopAfter(0, algiers);

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _complete(JourneyRouteDraft draft) {
  final start = DateTime(2026, 10, 1, 8);
  draft.sharedCapacity.text = '10.00';
  for (var i = 0; i < draft.segments.length; i++) {
    draft.setSegmentDeparture(i, start.add(Duration(hours: i * 6)));
    draft.setSegmentArrival(i, start.add(Duration(hours: i * 6 + 3)));
    if (draft.segments[i].mode.isFlight) {
      draft.segments[i].flightNumber.text = 'AH1006';
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    jijel = _city('Jijel', 'DZ');
    algiers = _city('Algiers', 'DZ');
    oran = _city('Oran', 'DZ');
    paris = _city('Paris', 'FR');
    lyon = _city('Lyon', 'FR');
    gjl = _airport('Jijel Ferhat Abbas', 'GJL', jijel);
    cdg = _airport('Charles de Gaulle', 'CDG', paris);
    ory = _airport('Orly', 'ORY', paris);
    lys = _airport('Lyon Saint-Exupery', 'LYS', lyon);
    gjs = _airport('Jijel Second Field', 'GJS', jijel);
  });

  // -------------------------------------------------------------------------
  group('the route pairs', () {
    test('everything is on by default', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);
      expect(draft.routePairCount, 3);
      expect(draft.enabledRouteCount, 3);
      expect(draft.routePreset, RoutePreset.all);
      expect(draft.excludedRoutesWire, isEmpty);
    });

    test('international only leaves the domestic pair off', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);

      draft.applyRoutePreset(RoutePreset.international);

      expect(draft.routeEnabled(0, 1), isFalse, reason: 'Jijel → Algiers');
      expect(draft.routeEnabled(0, 2), isTrue, reason: 'Jijel → Paris');
      expect(draft.routeEnabled(1, 2), isTrue, reason: 'Algiers → Paris');
      expect(draft.routePreset, RoutePreset.international);
      expect(draft.excludedRoutesWire, [
        {'pickup': 0, 'dropoff': 1},
      ]);
    });

    test(
      'a manual change that matches no preset reads Custom and stays put',
      () {
        final draft = _threeStops();
        addTearDown(draft.dispose);

        draft.setRouteEnabled(1, 2, enabled: false);
        expect(draft.routePreset, RoutePreset.custom);
        final before = draft.excludedRoutesWire;

        draft.applyRoutePreset(RoutePreset.custom);
        expect(draft.excludedRoutesWire, before);
      },
    );

    test('the last pair on cannot be switched off', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);

      draft.setRouteEnabled(0, 1, enabled: false);
      draft.setRouteEnabled(0, 2, enabled: false);
      expect(draft.enabledRouteCount, 1);

      draft.setRouteEnabled(1, 2, enabled: false);
      expect(draft.routeEnabled(1, 2), isTrue);
      expect(draft.enabledRouteCount, 1);
    });

    test('choices follow the stops through an insert and a removal', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);

      draft.setRouteEnabled(0, 1, enabled: false);
      expect(draft.excludedRoutesWire, [
        {'pickup': 0, 'dropoff': 1},
      ]);

      // [Jijel, Algiers, Oran, Paris]: the new stop's pairs start on.
      draft.insertStopAfter(1, oran);
      expect(draft.routeEnabled(0, 1), isFalse);
      expect(draft.routeEnabled(1, 2), isTrue, reason: 'Algiers → Oran');
      expect(draft.routeEnabled(2, 3), isTrue, reason: 'Oran → Paris');
      expect(draft.excludedRoutesWire, [
        {'pickup': 0, 'dropoff': 1},
      ]);

      // Oran → Paris off, then Algiers removed: the excluded pair that named
      // Algiers disappears, and Oran → Paris keeps its exclusion at its new
      // positions.
      draft.setRouteEnabled(2, 3, enabled: false);
      draft.removeStop(1);
      expect(draft.stops.map((s) => s.place.name), ['Jijel', 'Oran', 'Paris']);
      expect(draft.excludedRoutesWire, [
        {'pickup': 1, 'dropoff': 2},
      ]);
    });

    test('a two-stop trip has nothing to exclude', () {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      addTearDown(draft.dispose);
      expect(draft.excludedRoutesWire, isEmpty);
    });

    test('removing a stop never leaves the trip carrying nothing', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);
      draft.setRouteEnabled(0, 2, enabled: false);
      // Only Jijel → Paris was off; removing Algiers leaves that one pair.
      draft.removeStop(1);
      expect(draft.excludedRoutesWire, isEmpty);
      expect(draft.enabledRouteCount, 1);

      final four = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris)
        ..insertStopAfter(0, algiers)
        ..insertStopAfter(1, oran);
      addTearDown(four.dispose);
      // Everything off except Oran → Paris, then Oran is removed.
      for (final pair in const [(0, 1), (0, 2), (0, 3), (1, 2), (1, 3)]) {
        four.setRouteEnabled(pair.$1, pair.$2, enabled: false);
      }
      four.removeStop(2);
      expect(four.enabledRouteCount, 1);
      expect(four.routeEnabled(0, 1), isTrue);
    });

    test('an edit starts from the journey\'s routes and biggest parcel', () {
      final journey = Journey.fromJson(
        _journeyJson(
          routes: [
            {'pickup': 0, 'dropoff': 1, 'enabled': false},
            {'pickup': 0, 'dropoff': 2, 'enabled': true},
            {'pickup': 1, 'dropoff': 2, 'enabled': true},
          ],
          maxParcelSize: 'small',
        ),
      );
      final draft = JourneyRouteDraft.fromJourney(journey);
      addTearDown(draft.dispose);

      expect(draft.stops.map((s) => s.place.name), [
        'Jijel',
        'Algiers',
        'Paris',
      ]);
      expect(draft.routeEnabled(0, 1), isFalse);
      expect(draft.routePreset, RoutePreset.international);
      expect(draft.excludedRoutesWire, [
        {'pickup': 0, 'dropoff': 1},
      ]);
      expect(draft.maxParcelSize, ParcelSizeLimit.small);
      expect(draft.maxParcelSize.wire, 'small');
    });

    test('the biggest parcel defaults to any and is sent as null', () {
      final draft = JourneyRouteDraft();
      addTearDown(draft.dispose);
      expect(draft.maxParcelSize, ParcelSizeLimit.any);
      expect(draft.maxParcelSize.wire, isNull);

      draft.setMaxParcelSize(ParcelSizeLimit.medium);
      expect(draft.maxParcelSize.wire, 'medium');
      draft.setMaxParcelSize(ParcelSizeLimit.any);
      expect(draft.maxParcelSize.wire, isNull);
    });

    test('the old per-leg volume field is gone from the leg payload', () {
      final draft = _threeStops();
      addTearDown(draft.dispose);
      _complete(draft);
      for (final leg in draft.toLegDrafts()) {
        expect(leg.toJson().containsKey('capacity_volume_l'), isFalse);
      }
    });
  });

  // -------------------------------------------------------------------------
  group('the routes section', () {
    Future<FakeBackend> pumpSection(
      WidgetTester tester,
      JourneyRouteDraft draft,
    ) async {
      addTearDown(draft.dispose);
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/geography/sea-crossings',
          const FakeResponse(200, {'enabled': true, 'crossings': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/parcels/categories',
          FakeResponse(200, testParcelCategories),
        );
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: JourneySpaceStep(
                draft: draft,
                enabled: true,
                showErrors: false,
                anchors: JourneyAnchors(),
                onOpenKinds: () {},
              ),
            ),
          ),
        ),
        container: containerFor(backend),
        device: _tallPhone,
      );
      await tester.pumpAndSettle();
      return backend;
    }

    testWidgets('a two-stop trip sees no route question', (tester) async {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris);
      await pumpSection(tester, draft);
      final l = L.of(tester.element(find.byType(JourneySpaceStep)));
      expect(find.text(l.routeOfferedTitle), findsNothing);
    });

    testWidgets('a three-stop trip reads its itinerary and offers the routes', (
      tester,
    ) async {
      final draft = _threeStops();
      await pumpSection(tester, draft);
      final l = L.of(tester.element(find.byType(JourneySpaceStep)));

      expect(find.text(l.routeOfferedTitle), findsOneWidget);
      expect(
        find.text('Jijel — Drive — Algiers — Flight — Paris'),
        findsOneWidget,
      );
      expect(find.text(l.routePresetAll), findsOneWidget);
      expect(find.text(l.routePresetInternational), findsOneWidget);
      expect(find.text(l.routePresetFinalDestination), findsOneWidget);
      expect(find.text(l.routePresetCustom), findsOneWidget);
      expect(find.text('Jijel → Algiers'), findsOneWidget);
      expect(find.text('Jijel → Paris'), findsOneWidget);
      expect(find.text('Algiers → Paris'), findsOneWidget);
      expect(find.text(l.routeSummaryOn(3, 3)), findsOneWidget);
    });

    testWidgets('International only leaves the domestic pair off', (
      tester,
    ) async {
      final draft = _threeStops();
      await pumpSection(tester, draft);
      final l = L.of(tester.element(find.byType(JourneySpaceStep)));

      await _tapVisible(tester, find.text(l.routePresetInternational));

      expect(draft.routeEnabled(0, 1), isFalse);
      expect(draft.routeEnabled(0, 2), isTrue);
      expect(draft.routeEnabled(1, 2), isTrue);
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, l.routePresetInternational),
            )
            .selected,
        isTrue,
      );
      expect(find.text(l.routeSummaryOn(2, 3)), findsOneWidget);
    });

    testWidgets('equivalent presets keep the label the traveler tapped', (
      tester,
    ) async {
      final draft = _threeStops();
      await pumpSection(tester, draft);
      final l = L.of(tester.element(find.byType(JourneySpaceStep)));

      for (final label in [
        l.routePresetInternational,
        l.routePresetFinalDestination,
        l.routePresetInternational,
      ]) {
        await _tapVisible(tester, find.text(label));
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
              .selected,
          isTrue,
        );
        expect(draft.excludedRoutesWire, [
          {'pickup': 0, 'dropoff': 1},
        ]);
      }
    });

    testWidgets('a manual change selects Custom', (tester) async {
      final draft = _threeStops();
      await pumpSection(tester, draft);
      final l = L.of(tester.element(find.byType(JourneySpaceStep)));

      await _tapVisible(
        tester,
        find.widgetWithText(AppCheckTile, 'Algiers → Paris'),
      );

      expect(draft.routePreset, RoutePreset.custom);
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, l.routePresetCustom),
            )
            .selected,
        isTrue,
      );
    });

    testWidgets('the last pair on is locked and says why', (tester) async {
      final draft = _threeStops();
      await pumpSection(tester, draft);
      final l = L.of(tester.element(find.byType(JourneySpaceStep)));

      draft.setRouteEnabled(0, 1, enabled: false);
      draft.setRouteEnabled(0, 2, enabled: false);
      await tester.pumpAndSettle();
      expect(find.text(l.routeLastPairLocked), findsOneWidget);
      final locked = find.widgetWithText(AppCheckTile, 'Algiers → Paris');
      expect(tester.widget<AppCheckTile>(locked).onChanged, isNull);
      expect(
        tester
            .widget<Checkbox>(
              find.descendant(of: locked, matching: find.byType(Checkbox)),
            )
            .onChanged,
        isNull,
      );
      expect(
        tester.getSemantics(locked),
        isSemantics(
          hasEnabledState: true,
          isEnabled: false,
          isChecked: true,
          hasTapAction: false,
        ),
      );

      await _tapVisible(
        tester,
        find.widgetWithText(AppCheckTile, 'Algiers → Paris'),
      );
      expect(draft.enabledRouteCount, 1);
      expect(draft.routeEnabled(1, 2), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  group('saving the choices', () {
    testWidgets('a two-stop trip sends no exclusions and its biggest parcel', (
      tester,
    ) async {
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      _complete(draft);

      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/geography/sea-crossings',
          const FakeResponse(200, {'enabled': true, 'crossings': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/parcels/categories',
          FakeResponse(200, testParcelCategories),
        )
        ..handle(
          'POST',
          '/api/journeys',
          (_) => FakeResponse(201, _journeyJson()),
        );
      final container = containerFor(backend);
      await launchPumped(tester, container);
      await pumpApp(
        tester,
        JourneyCreateScreen(
          debugDraft: draft,
          debugNow: () => DateTime(2026, 9, 1),
        ),
        container: container,
        device: _tallPhone,
        routed: true,
        extraRoutes: [
          GoRoute(
            name: Routes.journeyDetail,
            path: '/journeys/:id',
            builder: (_, _) => const Scaffold(body: Text('detail')),
          ),
        ],
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(JourneyCreateScreen)));

      await journeyWalkTo(tester, l, 3);
      await _tapVisible(tester, find.text(l.journeyTakeAnything));
      await _tapVisible(tester, find.text(l.requestSizeMedium));
      expect(find.text(l.requestSizeMediumHelp), findsOneWidget);
      await _tapVisible(tester, find.widgetWithText(AppButton, l.actionSave));

      await journeyWalkTo(tester, l, 4);
      await journeySubmit(tester, l.journeySaveDraft);

      final sent = backend.lastTo('POST', '/api/journeys')!.body;
      expect(sent['excluded_routes'], isEmpty);
      expect(sent['max_parcel_size'], 'medium');
    });
  });

  // -------------------------------------------------------------------------
  group('the airport picker opens on the city', () {
    FakeBackend pickerBackend(List<Map<String, dynamic>> rows) => FakeBackend()
      ..on(
        'GET',
        '/api/geography/countries',
        const FakeResponse(200, [
          {'code': 'DZ', 'name': 'Algeria', 'active': true},
          {'code': 'FR', 'name': 'France', 'active': true},
          {'code': 'ES', 'name': 'Spain', 'active': true},
          {'code': 'DE', 'name': 'Germany', 'active': true},
        ]),
      )
      ..handle(
        'GET',
        '/api/geography/places',
        (_) => FakeResponse(200, {'count': rows.length, 'results': rows}),
      );

    /// A nearby airport as the server shapes it: the search context is the
    /// city, but the catalogue resolves the airport to another city.
    Map<String, dynamic> nearbyRow(
      CanonicalPlace airport,
      CanonicalPlace city,
    ) => {
      ..._placeJson(airport),
      'matching_locality_id': oran.matchingLocalityId,
      'search_relation': 'nearby',
      'search_context': {
        'id': city.id,
        'name': city.name,
        'display_label': city.displayLabel,
      },
      'search_distance_km': 37.5,
    };

    /// A served airport the catalogue ties to another city: only the
    /// serves_place relation and the search context make it this city's.
    Map<String, dynamic> servedRow(
      CanonicalPlace airport,
      CanonicalPlace city,
    ) => {
      ..._placeJson(airport),
      'matching_locality_id': oran.matchingLocalityId,
      'search_relation': 'serves_place',
      'search_context': {
        'id': city.id,
        'name': city.name,
        'display_label': city.displayLabel,
      },
    };

    Future<void> pumpEditor(
      WidgetTester tester,
      FakeBackend backend,
      JourneyRouteDraft draft,
    ) async {
      addTearDown(draft.dispose);
      final anchors = JourneyAnchors();
      addTearDown(anchors.dispose);
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: JourneyLegsStep(
                draft: draft,
                enabled: true,
                showErrors: false,
                anchors: anchors,
              ),
            ),
          ),
        ),
        container: containerFor(backend),
        device: _tallPhone,
        routed: true,
        extraRoutes: [
          stubPlacePicker([jijel]),
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists the city\'s airports without typing', (tester) async {
      final backend = pickerBackend([
        _placeJson(cdg),
        _placeJson(ory),
        _placeJson(lys),
      ]);
      await pumpApp(
        tester,
        CanonicalPlacePickerScreen(
          airportOnly: true,
          current: cdg,
          airportsFor: paris,
        ),
        container: containerFor(backend),
        device: _tallPhone,
      );
      await tester.pumpAndSettle();

      final request = backend.lastTo('GET', '/api/geography/places');
      expect(request?.query['q'], 'Paris');
      expect(request?.query['place_type'], 'airport');
      expect(request?.query['country'], 'FR');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '',
      );

      expect(find.text('Airports for Paris'), findsOneWidget);
      expect(find.text('Charles de Gaulle'), findsOneWidget);
      expect(find.text('Orly'), findsOneWidget);
      expect(find.text('Lyon Saint-Exupery'), findsNothing);
      expect(find.text('CDG'), findsOneWidget);
      expect(find.text('ORY'), findsOneWidget);

      // Typing replaces the suggestion with normal results.
      await tester.enterText(find.byType(TextField), 'lyon');
      await tester.pump(const Duration(milliseconds: 301));
      await tester.pumpAndSettle();
      expect(find.text('Airports for Paris'), findsNothing);
      expect(find.text('Lyon Saint-Exupery'), findsOneWidget);
    });

    testWidgets('says so when the city has no airport', (tester) async {
      final backend = pickerBackend(const []);
      await pumpApp(
        tester,
        CanonicalPlacePickerScreen(airportOnly: true, airportsFor: paris),
        container: containerFor(backend),
        device: _tallPhone,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(CanonicalPlacePickerScreen)));

      expect(find.text(l.locationNoAirportsForCity('Paris')), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('a city with one airport gets it chosen right away', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle('GET', '/api/geography/places', (request) {
          final rows = request.query['q'] == 'Jijel'
              ? [_placeJson(gjl)]
              : <Map<String, dynamic>>[];
          return FakeResponse(200, {'count': rows.length, 'results': rows});
        });
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris)
        ..setSegmentMode(0, LegMode.flight);

      await pumpEditor(tester, backend, draft);

      expect(draft.stops.first.airport?.iataCode, 'GJL');
    });

    testWidgets('two airports leave the normal prompt in place', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle('GET', '/api/geography/places', (request) {
          final rows = request.query['q'] == 'Jijel'
              ? [_placeJson(gjl), _placeJson(gjs)]
              : <Map<String, dynamic>>[];
          return FakeResponse(200, {'count': rows.length, 'results': rows});
        });
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris)
        ..setSegmentMode(0, LegMode.flight);

      await pumpEditor(tester, backend, draft);
      final l = L.of(tester.element(find.byType(JourneyLegsStep)));

      expect(draft.stops.first.airport, isNull);
      expect(find.text(l.routeAirportNeededTitle), findsWidgets);
    });

    testWidgets('a nearby-only airport is never chosen automatically', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle('GET', '/api/geography/places', (request) {
          final rows = request.query['q'] == 'Jijel'
              ? [nearbyRow(gjl, jijel)]
              : <Map<String, dynamic>>[];
          return FakeResponse(200, {'count': rows.length, 'results': rows});
        });
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris)
        ..setSegmentMode(0, LegMode.flight);
      await pumpEditor(tester, backend, draft);
      final l = L.of(tester.element(find.byType(JourneyLegsStep)));

      expect(draft.stops.first.airport, isNull);
      expect(find.text(l.routeAirportNeededTitle), findsWidgets);
    });

    testWidgets('a serves_place row is chosen from the relation alone', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle('GET', '/api/geography/places', (request) {
          final rows = request.query['q'] == 'Jijel'
              ? [servedRow(gjl, jijel)]
              : <Map<String, dynamic>>[];
          return FakeResponse(200, {'count': rows.length, 'results': rows});
        });
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(paris)
        ..setSegmentMode(0, LegMode.flight);
      await pumpEditor(tester, backend, draft);

      expect(draft.stops.first.airport?.iataCode, 'GJL');
    });

    testWidgets('the city list keeps a nearby airport as a suggestion', (
      tester,
    ) async {
      final backend = pickerBackend([nearbyRow(gjl, jijel)]);
      await pumpApp(
        tester,
        CanonicalPlacePickerScreen(airportOnly: true, airportsFor: jijel),
        container: containerFor(backend),
        device: _tallPhone,
      );
      await tester.pumpAndSettle();
      final l = L.of(tester.element(find.byType(CanonicalPlacePickerScreen)));

      expect(find.text('Airports for Jijel'), findsOneWidget);
      expect(find.text('Jijel Ferhat Abbas'), findsOneWidget);
      expect(find.text(l.locationAirportNearbyDistance('38')), findsOneWidget);
      expect(find.text(l.locationNoAirportsForCity('Jijel')), findsNothing);
    });

    testWidgets('switching a leg to a flight gives the stop its airport', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..handle('GET', '/api/geography/places', (request) {
          final rows = request.query['q'] == 'Jijel'
              ? [_placeJson(gjl)]
              : <Map<String, dynamic>>[];
          return FakeResponse(200, {'count': rows.length, 'results': rows});
        });
      final draft = JourneyRouteDraft()
        ..setOrigin(jijel)
        ..setDestination(algiers);
      await pumpEditor(tester, backend, draft);
      expect(draft.segments.first.mode, LegMode.drive);
      final l = L.of(tester.element(find.byType(JourneyLegsStep)));

      await _tapVisible(tester, find.text(l.journeyModeFlight));

      expect(draft.segments.first.mode, LegMode.flight);
      expect(draft.stops.first.airport?.iataCode, 'GJL');
    });

    test('servesCity counts a catalogue locality match', () {
      final airport = _searchAirport(
        matchingLocalityId: jijel.matchingLocalityId,
      );
      expect(airport.servesCity(jijel), isTrue);
      expect(airport.isSuggestedFor(jijel), isTrue);
    });

    test('servesCity counts a serves_place search context alone', () {
      final airport = _searchAirport(
        matchingLocalityId: oran.matchingLocalityId,
        relation: CanonicalPlaceSearchRelation.servesPlace,
        contextId: jijel.id,
      );
      expect(airport.servesCity(jijel), isTrue);
      expect(airport.isSuggestedFor(jijel), isTrue);
    });

    test('a nearby search context is only a suggestion', () {
      final airport = _searchAirport(
        matchingLocalityId: oran.matchingLocalityId,
        relation: CanonicalPlaceSearchRelation.nearby,
        contextId: jijel.id,
      );
      expect(airport.servesCity(jijel), isFalse);
      expect(airport.isSuggestedFor(jijel), isTrue);
    });

    test('an airport of another city is neither served nor suggested', () {
      final airport = _searchAirport(
        matchingLocalityId: algiers.id,
        relation: CanonicalPlaceSearchRelation.servesPlace,
        contextId: algiers.id,
      );
      expect(airport.servesCity(jijel), isFalse);
      expect(airport.isSuggestedFor(jijel), isFalse);
    });
  });

  // -------------------------------------------------------------------------
  group('the journey page', () {
    Future<FakeBackend> pumpDetail(
      WidgetTester tester, {
      required List<Map<String, dynamic>> routes,
      Object? maxParcelSize,
    }) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/parcels/categories',
          FakeResponse(200, testParcelCategories),
        )
        ..on(
          'GET',
          '/api/journeys/7',
          FakeResponse(
            200,
            _journeyJson(routes: routes, maxParcelSize: maxParcelSize),
          ),
        )
        ..on(
          'GET',
          '/api/journeys/7/progress',
          const FakeResponse(200, {
            'journey_id': 7,
            'status': 'active',
            'legs': <Object>[],
          }),
        )
        ..on(
          'GET',
          '/api/journeys/7/schedule-changes',
          const FakeResponse(200, <Object>[]),
        )
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          const FakeResponse(200, {'candidates': <Object>[]}),
        )
        ..on('GET', '/api/deals', const FakeResponse(200, <Object>[]))
        ..on('GET', '/api/matches', const FakeResponse(200, <Object>[]));
      final container = containerFor(backend);
      await launchPumped(tester, container);
      await pumpApp(
        tester,
        const JourneyDetailScreen(journeyId: 7),
        container: container,
        device: _tallPhone,
        routed: true,
      );
      await tester.pumpAndSettle();
      return backend;
    }

    testWidgets('when a route is off it says which ones it carries', (
      tester,
    ) async {
      await pumpDetail(
        tester,
        routes: [
          {'pickup': 0, 'dropoff': 1, 'enabled': false},
          {'pickup': 0, 'dropoff': 2, 'enabled': true},
          {'pickup': 1, 'dropoff': 2, 'enabled': true},
        ],
        maxParcelSize: 'medium',
      );
      final l = L.of(tester.element(find.byType(JourneyDetailScreen)));
      await tester.tap(find.text(l.tripTabDetails));
      await tester.pumpAndSettle();

      final carries = find.text(
        l.journeyCarriesRoutes('Jijel → Paris, Algiers → Paris'),
      );
      await tester.scrollUntilVisible(carries, 300);
      await tester.pumpAndSettle();
      expect(carries, findsOneWidget);
      final biggest = find.text(
        l.journeyBiggestParcel(
          '${l.requestSizeMedium} (${l.requestSizeMediumHelp})',
        ),
      );
      await tester.scrollUntilVisible(biggest, 300);
      await tester.pumpAndSettle();
      expect(biggest, findsOneWidget);
    });

    testWidgets('when every route is on there is nothing extra to say', (
      tester,
    ) async {
      await pumpDetail(
        tester,
        routes: [
          {'pickup': 0, 'dropoff': 1, 'enabled': true},
          {'pickup': 0, 'dropoff': 2, 'enabled': true},
          {'pickup': 1, 'dropoff': 2, 'enabled': true},
        ],
      );
      final l = L.of(tester.element(find.byType(JourneyDetailScreen)));
      await tester.tap(find.text(l.tripTabDetails));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(l.journeyCarryAll), 300);
      await tester.pumpAndSettle();

      expect(find.textContaining('Carries parcels'), findsNothing);
      expect(find.textContaining('Biggest parcel'), findsNothing);
      expect(find.text(l.journeyCarryAll), findsOneWidget);
    });
  });
}
