/// R3: the six-step trip form, answered the way a traveller answers it.
///
/// Every step is one question, leaving it is what validates it, and a step the
/// traveller leaves is left from its top. This file pins the rules the step
/// split exists for: the order of the steps and their line, a refused Next on
/// a long step finding the field it names, values surviving a walk backwards,
/// Android back walking the steps, the Direct / with-stops choice, the wire of
/// capacity and pickup windows, a step no route touches staying hidden, an
/// edit opening on per-leg capacity, a refused save landing on the step that
/// owns it, and every step laying out on a 360 px phone in both directions.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/features/journeys/journey_create_screen.dart';
import 'package:shiptrip/features/journeys/journey_edit_screen.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'phase8fa_journey_screens_test.dart' show journeyFixture;
import 'support/discovery_harness.dart' show stubPlacePicker;
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/journey_form_walk.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const _phone = DeviceProfile(
  name: 'phone (360x800)',
  size: Size(360, 800),
  viewPadding: EdgeInsets.only(top: 24, bottom: 24),
);

const _phoneLargeText = DeviceProfile(
  name: 'phone (360x800 @1.3)',
  size: Size(360, 800),
  viewPadding: EdgeInsets.only(top: 24, bottom: 24),
  textScale: 1.3,
);

/// Wide enough for the indicator to print every step's name, which is what a
/// forward jump is tapped on.
const _wide = DeviceProfile(name: 'wide (600x900)', size: Size(600, 900));

CanonicalPlace _city(int id, String name, String country) => CanonicalPlace(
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

CanonicalPlace _airport(
  int id,
  String name,
  String iata,
  CanonicalPlace city,
) => CanonicalPlace(
  id: id,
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

late CanonicalPlace jijel;
late CanonicalPlace algiers;
late CanonicalPlace paris;
late CanonicalPlace lille;
late CanonicalPlace lyon;
late CanonicalPlace marseille;
late CanonicalPlace alg;
late CanonicalPlace cdg;

DateTime _start() => DateTime(2027, 3, 1, 8);

void _fillTimes(JourneyRouteDraft draft) {
  final start = _start();
  for (var i = 0; i < draft.segments.length; i++) {
    draft.setSegmentDeparture(i, start.add(Duration(hours: 6 * i)));
    draft.setSegmentArrival(i, start.add(Duration(hours: 6 * i + 2)));
    if (draft.segments[i].mode.isFlight) {
      draft.segments[i].flightNumber.text = 'AH1006';
    }
  }
}

/// Lille → Paris → Marseille, all on one road network: nothing to fly, no
/// airports to choose, so a test about a step is about that step.
JourneyRouteDraft _twoLegs() {
  final draft = JourneyRouteDraft()
    ..setOrigin(lille)
    ..setDestination(marseille)
    ..insertStopAfter(0, paris);
  _fillTimes(draft);
  draft.sharedCapacity.text = '10.00';
  return draft;
}

/// The same, with one more stop, so step 2 is long enough to be scrolled.
JourneyRouteDraft _threeLegs() {
  final draft = JourneyRouteDraft()
    ..setOrigin(lille)
    ..setDestination(marseille)
    ..insertStopAfter(0, paris)
    ..insertStopAfter(1, lyon);
  _fillTimes(draft);
  draft.sharedCapacity.text = '10.00';
  return draft;
}

/// Jijel → Algiers → Paris, the second leg by air with its airports chosen.
JourneyRouteDraft _flightRoute() {
  final draft = JourneyRouteDraft()
    ..setOrigin(jijel)
    ..setDestination(paris)
    ..insertStopAfter(0, algiers);
  draft
    ..setStopAirport(1, alg)
    ..setStopAirport(2, cdg);
  _fillTimes(draft);
  draft.sharedCapacity.text = '10.00';
  return draft;
}

L _l(WidgetTester tester) => L.of(tester.element(find.byType(Scaffold).first));

/// The page's own scroll offset.
double _offset(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

Future<void> _dragToBottom(WidgetTester tester, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Pumps the create screen over the fake API, with the create call answering
/// success unless a test replaces it.
Future<FakeBackend> _pumpCreate(
  WidgetTester tester, {
  required JourneyRouteDraft draft,
  List<CanonicalPlace> places = const [],
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
}) async {
  final backend = FakeBackend()
    ..on(
      'GET',
      '/api/geography/sea-crossings',
      const FakeResponse(200, {'enabled': true, 'crossings': <Object>[]}),
    )
    ..on(
      'GET',
      '/api/journeys/pricing-policy',
      const FakeResponse(200, {'enabled': false}),
    )
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..handle(
      'POST',
      '/api/journeys',
      (_) => FakeResponse(201, journeyFixture()),
    );
  final container = containerFor(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    JourneyCreateScreen(debugDraft: draft),
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [
      stubPlacePicker([...places]),
      GoRoute(
        name: Routes.journeyDetail,
        path: '/journeys/:id',
        builder: (_, _) => const Scaffold(body: Text('detail')),
      ),
    ],
  );
  await tester.pumpAndSettle();
  return backend;
}

List<Map<String, dynamic>> _sentLegs(FakeBackend backend) =>
    (backend.lastTo('POST', '/api/journeys')!.body['legs'] as List)
        .cast<Map<String, dynamic>>();

List<Map<String, dynamic>> _sentStops(FakeBackend backend) =>
    (backend.lastTo('POST', '/api/journeys')!.body['stops'] as List)
        .cast<Map<String, dynamic>>();

Map<String, dynamic> _unequalJourney() {
  final json = journeyFixture();
  final legs = (json['legs'] as List)
      .map((leg) => {...(leg as Map<String, dynamic>)})
      .toList();
  legs[1]['capacity_kg'] = '8.00';
  return {...json, 'legs': legs};
}

void main() {
  setUp(() {
    jijel = _city(1, 'Jijel', 'DZ');
    algiers = _city(2, 'Algiers', 'DZ');
    paris = _city(3, 'Paris', 'FR');
    lille = _city(4, 'Lille', 'FR');
    lyon = _city(5, 'Lyon', 'FR');
    marseille = _city(6, 'Marseille', 'FR');
    alg = _airport(11, 'Houari Boumediene', 'ALG', algiers);
    cdg = _airport(12, 'Charles de Gaulle', 'CDG', paris);
  });

  // -------------------------------------------------------------------------
  testWidgets('the six steps appear in order, each named by its line', (
    tester,
  ) async {
    final draft = _twoLegs();
    await _pumpCreate(tester, draft: draft);
    final l = _l(tester);
    final titles = journeyStepTitles(l);
    final markers = <Finder>[
      find.text(l.journeyRouteWhere),
      find.text(l.journeyModeDrive),
      find.text(l.routeCarryTitle),
      find.text(l.journeyCapacityTitle),
      find.text(l.journeyStepPickup),
      find.text(l.journeyReviewTitle),
    ];
    for (var step = 1; step <= 6; step++) {
      expect(journeyStepNumber(tester, l), step);
      expect(
        find.text(l.journeyStepProgress(step, 6, titles[step - 1])),
        findsOneWidget,
        reason: 'step $step names itself',
      );
      expect(markers[step - 1], findsWidgets, reason: 'step $step body');
      if (step < 6) await journeyNext(tester, l);
    }
  });

  // -------------------------------------------------------------------------
  testWidgets('Next with a missing answer stays and points at the field', (
    tester,
  ) async {
    final draft = JourneyRouteDraft();
    await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyNext(tester, l);
    expect(journeyStepNumber(tester, l), 1);
    expect(find.text(l.validationRequired), findsNWidgets(2));
    // The first field the message names is on screen.
    expect(find.widgetWithText(AppSelectField, l.journeyFrom), findsOneWidget);
  });

  testWidgets('Next on capacity with no weight stays and shows the error', (
    tester,
  ) async {
    final draft = _twoLegs()..sharedCapacity.clear();
    await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 4);
    await journeyNext(tester, l);
    expect(journeyStepNumber(tester, l), 4);
    expect(find.text(l.journeyCapacityInvalid), findsOneWidget);
    expect(
      find.widgetWithText(AppTextField, l.journeyCapacity),
      findsOneWidget,
    );
  });

  testWidgets('a refused Next at the bottom of a long step scrolls to its '
      'field', (tester) async {
    final draft = _threeLegs()..setSegmentArrival(2, null);
    await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 2);
    await _dragToBottom(tester);
    expect(_offset(tester), greaterThan(0));

    await journeyNext(tester, l);
    expect(journeyStepNumber(tester, l), 2);
    expect(find.text(l.journeyLegArriveRequired), findsOneWidget);

    // The third leg's arrival is the field that was missing, and it was
    // scrolled back above the pinned button rather than left behind.
    final arrival = tester.getRect(
      find.widgetWithText(AppSelectField, l.journeyArrives).last,
    );
    final footer = tester.getRect(find.widgetWithText(AppButton, l.actionNext));
    expect(arrival.bottom, lessThanOrEqualTo(footer.top + 0.5));
    expect(arrival.top, greaterThanOrEqualTo(0));
  });

  testWidgets(
    'a successful Next at the bottom opens the next step at its top',
    (tester) async {
      final draft = _threeLegs();
      await _pumpCreate(tester, draft: draft);
      final l = _l(tester);

      await journeyWalkTo(tester, l, 2);
      await _dragToBottom(tester);
      expect(_offset(tester), greaterThan(0));

      await journeyNext(tester, l);
      expect(journeyStepNumber(tester, l), 3);
      expect(_offset(tester), 0);
    },
  );

  // -------------------------------------------------------------------------
  testWidgets('Back keeps every answer, and system back walks the steps', (
    tester,
  ) async {
    final draft = _twoLegs();
    await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 5);
    await _tapVisible(tester, find.text(l.journeyPickupTwoHoursBefore).first);
    expect(draft.stops.first.windowHours, 2);

    await journeyBack(tester, l);
    expect(journeyStepNumber(tester, l), 4);
    expect(find.text('10.00'), findsWidgets);

    await journeyBack(tester, l);
    expect(journeyStepNumber(tester, l), 3);

    await journeyBack(tester, l);
    expect(journeyStepNumber(tester, l), 2);
    final locale = Localizations.localeOf(
      tester.element(find.byType(Scaffold).first),
    );
    expect(
      find.text(
        LocaleFormats.preciseDateTime(
          locale,
          draft.segments.first.departAt!,
          zone: draft.stops.first.timeZone,
        ),
      ),
      findsWidgets,
    );

    await journeyBack(tester, l);
    expect(journeyStepNumber(tester, l), 1);
    expect(find.text(l.journeyFrom), findsOneWidget);
    expect(draft.stops.length, 3);

    // Forward again: the chosen chip is still chosen.
    await journeyWalkTo(tester, l, 5);
    expect(
      tester
          .widget<ChoiceChip>(
            find
                .widgetWithText(ChoiceChip, l.journeyPickupTwoHoursBefore)
                .first,
          )
          .selected,
      isTrue,
    );

    // Android system back walks back through steps 6 to 2.
    await journeyWalkTo(tester, l, 6);
    for (var step = 6; step > 1; step--) {
      expect(journeyStepNumber(tester, l), step);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(journeyStepNumber(tester, l), 1);
  });

  // -------------------------------------------------------------------------
  testWidgets('Direct asks before it removes the stops on the way', (
    tester,
  ) async {
    final draft = JourneyRouteDraft();
    await _pumpCreate(tester, draft: draft, places: [jijel, paris, algiers]);
    final l = _l(tester);

    await _tapVisible(
      tester,
      find.widgetWithText(AppSelectField, l.journeyFrom),
    );
    await _tapVisible(tester, find.widgetWithText(AppSelectField, l.journeyTo));
    expect(draft.stops.map((stop) => stop.place.name), ['Jijel', 'Paris']);

    await _tapVisible(tester, find.text(l.journeyRouteWithStops));
    await _tapVisible(tester, find.text(l.routeAddStopHere));
    expect(draft.stops.map((stop) => stop.place.name), [
      'Jijel',
      'Algiers',
      'Paris',
    ]);

    await _tapVisible(tester, find.text(l.journeyRouteDirect));
    expect(find.text(l.journeyRouteRemoveStops(1)), findsOneWidget);
    await _tapVisible(tester, find.text(l.journeyRouteRemoveStopsAction));
    expect(draft.stops.map((stop) => stop.place.name), ['Jijel', 'Paris']);
  });

  // -------------------------------------------------------------------------
  testWidgets('one capacity typed once is sent on every leg', (tester) async {
    final draft = _threeLegs();
    final backend = await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 6);
    await journeySubmit(tester, l.journeySaveDraft);

    expect(_sentLegs(backend).map((leg) => leg['capacity_kg']), [
      '10.00',
      '10.00',
      '10.00',
    ]);
  });

  testWidgets('per-leg capacity on sends each leg its own weight', (
    tester,
  ) async {
    final draft = _threeLegs();
    final backend = await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 4);
    await _tapVisible(
      tester,
      find.widgetWithText(AppCheckTile, l.journeyCapacityPerLeg),
    );
    expect(draft.perLegCapacity, isTrue);

    final fields = find.widgetWithText(AppTextField, l.journeyCapacity);
    expect(fields, findsNWidgets(3));
    await tester.enterText(fields.at(0), '5.00');
    await tester.enterText(fields.at(1), '6.00');
    await tester.enterText(fields.at(2), '7.00');
    await tester.pumpAndSettle();

    await journeyWalkTo(tester, l, 6);
    await journeySubmit(tester, l.journeySaveDraft);

    expect(_sentLegs(backend).map((leg) => leg['capacity_kg']), [
      '5.00',
      '6.00',
      '7.00',
    ]);
  });

  // -------------------------------------------------------------------------
  testWidgets('"2 h before I leave" sends that window', (tester) async {
    final draft = _flightRoute();
    final backend = await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 5);
    await _tapVisible(tester, find.text(l.journeyPickupTwoHoursBefore).first);
    final departure = draft.segments.first.departAt!;

    await journeyNext(tester, l);
    await journeySubmit(tester, l.journeySaveDraft);

    final stop = _sentStops(backend).single;
    expect(stop['position'], 0);
    expect(
      stop['window_start'],
      departure.subtract(const Duration(hours: 2)).toUtc().toIso8601String(),
    );
    expect(stop['window_end'], departure.toUtc().toIso8601String());
  });

  testWidgets('Remove leaves no window on the wire', (tester) async {
    final draft = _flightRoute();
    final backend = await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 5);
    await _tapVisible(tester, find.text(l.journeyPickupTwoHoursBefore).first);
    await _tapVisible(tester, find.text(l.journeyPickupWindowRemove).first);
    expect(draft.stops.first.windowHours, isNull);

    await journeyNext(tester, l);
    await journeySubmit(tester, l.journeySaveDraft);
    expect(_sentStops(backend), isEmpty);
  });

  testWidgets('"Other times" sends the times that were picked', (tester) async {
    final draft = _flightRoute();
    final backend = await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 5);
    await _tapVisible(tester, find.text(l.journeyPickupOtherTimes).first);

    // From: a 06:00 start, an hour before the guessed departure.
    await _tapVisible(
      tester,
      find.widgetWithText(AppSelectField, l.routeHandoverWindowFrom).first,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to text input mode'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(TimePickerDialog),
            matching: find.byType(TextFormField),
          )
          .at(0),
      '6',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final start = draft.stops.first.windowStart;
    expect(start, isNotNull);

    // To: the guessed end, unchanged.
    await _tapVisible(
      tester,
      find.widgetWithText(AppSelectField, l.routeHandoverWindowTo).first,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final window = draft.effectiveWindow(0);
    expect(window, isNotNull);
    expect(window!.end.isAfter(window.start), isTrue);

    await journeyNext(tester, l);
    await journeySubmit(tester, l.journeySaveDraft);

    final stop = _sentStops(backend).single;
    expect(stop['window_start'], window.start.toUtc().toIso8601String());
    expect(stop['window_end'], window.end.toUtc().toIso8601String());
  });

  testWidgets('a stop no route touches shows no card and sends no window', (
    tester,
  ) async {
    final draft = _flightRoute()
      ..setRouteEnabled(1, 2, enabled: false)
      ..setRouteEnabled(0, 1, enabled: false)
      ..setStopWindowHours(1, 2);
    final backend = await _pumpCreate(tester, draft: draft);
    final l = _l(tester);

    await journeyWalkTo(tester, l, 5);
    // Only Jijel and Paris are a pickup or a drop-off; Algiers has no card,
    // and the window it was holding was dropped leaving the carry step.
    expect(find.text(l.routeHandoverNoteLabel), findsNWidgets(2));
    expect(find.text('Algiers'), findsNothing);
    expect(draft.stops[1].windowHours, isNull);

    await journeyNext(tester, l);
    await journeySubmit(tester, l.journeySaveDraft);
    expect(_sentStops(backend), isEmpty);
  });

  // -------------------------------------------------------------------------
  testWidgets('an edit opens per-leg and saves the legs as they were', (
    tester,
  ) async {
    final journey = _unequalJourney();
    final backend = FakeBackend()
      ..on('GET', '/api/me', FakeResponse(200, meFixture()))
      ..on(
        'GET',
        '/api/journeys/pricing-policy',
        const FakeResponse(200, {'enabled': false}),
      )
      ..on('GET', '/api/journeys/7', FakeResponse(200, journey))
      ..handle(
        'PATCH',
        '/api/journeys/7',
        (_) => FakeResponse(200, {
          ...journey,
          'route_change': {
            'legs_created': 0,
            'legs_updated': 2,
            'legs_removed': 0,
            'proofs_reset_for_review': 0,
            'proofs_discarded': 0,
          },
        }),
      );
    final container = containerFor(backend);
    addTearDown(container.dispose);
    await launchPumped(tester, container);
    await pumpApp(
      tester,
      const JourneyEditScreen(journeyId: 7),
      container: container,
      device: _wide,
      routed: true,
    );
    await tester.pumpAndSettle();
    final l = _l(tester);

    await journeyWalkTo(tester, l, 4);
    expect(
      tester
          .widget<AppCheckTile>(
            find.widgetWithText(AppCheckTile, l.journeyCapacityPerLeg),
          )
          .value,
      isTrue,
      reason: 'unequal legs open on their own numbers',
    );
    expect(find.text('12.00'), findsOneWidget);
    expect(find.text('8.00'), findsOneWidget);

    // The indicator jumps straight to a step every earlier answer allows.
    await _tapVisible(tester, find.text(l.journeyStepReview));
    expect(journeyStepNumber(tester, l), 6);

    await journeySubmit(tester, l.journeySaveChanges);
    final sent = backend.lastTo('PATCH', '/api/journeys/7');
    expect(sent, isNotNull);
    final legs = (sent!.body['legs'] as List).cast<Map<String, dynamic>>();
    expect(legs.map((leg) => leg['capacity_kg']), ['12.00', '8.00']);
  });

  // -------------------------------------------------------------------------
  testWidgets('a refusal on save lands on the step that owns it', (
    tester,
  ) async {
    final draft = _twoLegs();
    final backend = await _pumpCreate(tester, draft: draft);
    backend.handle(
      'POST',
      '/api/journeys',
      (_) => const FakeResponse(400, {
        'code': ['journey_routes_invalid'],
        'detail': ['the offered routes are not valid'],
      }),
    );
    final l = _l(tester);

    await journeyWalkTo(tester, l, 6);
    await journeySubmit(tester, l.journeySaveDraft);

    expect(journeyStepNumber(tester, l), 3);
    expect(find.text(l.formServerRefusedOnStep), findsOneWidget);
  });

  // -------------------------------------------------------------------------
  for (final locale in const ['en', 'ar']) {
    testWidgets('every step lays out at 360 px in $locale with large text', (
      tester,
    ) async {
      final draft = _threeLegs()..setStopWindowHours(0, 2);
      await _pumpCreate(
        tester,
        draft: draft,
        locale: Locale(locale),
        device: _phoneLargeText,
      );
      final l = _l(tester);

      for (var step = 1; step <= 6; step++) {
        expect(journeyStepNumber(tester, l), step);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'step $step overflows');
        expect(
          find.text(
            l.journeyStepProgress(step, 6, journeyStepTitles(l)[step - 1]),
          ),
          findsOneWidget,
        );
        // The page itself never scrolls sideways; only a text field may.
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axis == Axis.horizontal &&
                widget.restorationId != 'editable',
          ),
          findsNothing,
        );
        if (step < 6) await journeyNext(tester, l);
      }
    });
  }
}
