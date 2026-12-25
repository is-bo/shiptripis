/// L3B through real screens, over the real client.
///
/// What is asserted is what a traveller experiences and what reaches Django:
/// Lille → Constantine can be built on a 360 px phone in Arabic with a ferry
/// in the middle, a failed list of ferry lines never stops anyone editing a
/// flight or a road leg, a refused ferry leg shows the server's reason on that
/// leg, and a staff pause never explains itself to the traveller.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/transport_rules.dart';
import 'package:shiptrip/features/journeys/journey_create_screen.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';
import 'package:shiptrip/features/journeys/leg_proof_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/journey_form_walk.dart';
import 'support/trip_page.dart';
import 'support/parcel_catalogue_fixture.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const _phone360 = DeviceProfile(
  name: 'phone (360x640)',
  size: Size(360, 640),
  viewPadding: EdgeInsets.only(top: 24, bottom: 24),
);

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

/// The active parent keys the server offers, in fixture order
/// (`documents` first).
final List<String> _carryRoots = [
  for (final root in testParcelCategories['categories']! as List)
    (root as Map<String, dynamic>)['key'] as String,
];

final _lille = _city(1, 'Lille', 'FR');
final _marseille = _city(2, 'Marseille', 'FR');
final _algiers = _city(3, 'Algiers', 'DZ');
final _constantine = _city(4, 'Constantine', 'DZ');

Map<String, dynamic> _placeJson(CanonicalPlace p) => {
  'id': p.id,
  'name': p.name,
  'display_label': p.displayLabel,
  'place_type': 'locality',
  'country_code': p.countryCode,
  'parent_name': '',
  'matching_locality_id': p.matchingLocalityId,
  'matching_locality_name': p.name,
};

Map<String, dynamic> _crossings({bool enabled = true}) => {
  'enabled': enabled,
  'crossings': [
    {
      'origin': {'id': _marseille.id},
      'destination': {'id': _algiers.id},
    },
    {
      'origin': {'id': _algiers.id},
      'destination': {'id': _marseille.id},
    },
  ],
};

/// Lille → Marseille → Algiers → Constantine, every field filled so the form is
/// valid the moment the ferry is chosen.
JourneyRouteDraft _draft() {
  final draft = JourneyRouteDraft()
    ..setOrigin(_lille)
    ..setDestination(_constantine)
    ..insertStopAfter(0, _marseille)
    ..insertStopAfter(1, _algiers);
  final start = DateTime(2026, 10, 1, 8);
  draft.sharedCapacity.text = '10.00';
  for (var i = 0; i < draft.segments.length; i++) {
    draft.setSegmentDeparture(i, start.add(Duration(hours: i * 8)));
    draft.setSegmentArrival(i, start.add(Duration(hours: i * 8 + 4)));
    if (draft.segments[i].mode.isFlight) {
      draft.segments[i].flightNumber.text = 'AH1006';
    }
  }
  return draft;
}

Map<String, dynamic> _leg(
  int id,
  int position,
  String mode,
  CanonicalPlace from,
  CanonicalPlace to, {
  String proofState = 'not_required',
  bool proofRequired = false,
}) => {
  'id': id,
  'position': position,
  'mode': mode,
  'origin_place': _placeJson(from),
  'destination_place': _placeJson(to),
  'depart_at': '2026-10-01T${8 + position * 4}:00:00Z',
  'arrive_at': '2026-10-01T${10 + position * 4}:00:00Z',
  'capacity_kg': '10.00',
  'capacity_parcels': position == 1 ? 3 : null,
  'flight_number': mode == 'FLIGHT' ? 'AH1006' : '',
  'has_approved_proof': proofState == 'approved',
  'proof_required': proofRequired,
  'proof_state': proofState,
  'distance_meters': 100000,
  'proofs': const <Object>[],
};

Map<String, dynamic> _journey({
  String status = 'active',
  Map<String, dynamic>? pause,
  String ferryProof = 'approved',
  String secondMode = 'SEA',
  bool autoPublish = false,
}) => {
  'id': 7,
  'auto_publish': autoPublish,
  'traveler_id': 42,
  'traveler_name': 'Amina Bouzid',
  'status': status,
  'notes': '',
  'editable': false,
  'edit_blocked_code': 'journey_not_editable',
  'start_place': _placeJson(_lille),
  'destination_place': _placeJson(_constantine),
  'legs': [
    _leg(100, 0, 'DRIVE', _lille, _marseille),
    _leg(
      101,
      1,
      secondMode,
      _marseille,
      _algiers,
      proofRequired: secondMode != 'DRIVE',
      proofState: secondMode == 'DRIVE' ? 'not_required' : ferryProof,
    ),
    _leg(102, 2, 'DRIVE', _algiers, _constantine),
  ],
  'stops': [
    {
      'position': 1,
      'accepts_pickup': true,
      'accepts_dropoff': false,
      'handover_note': 'Café by the terminal',
      'window_start': '2026-10-01T12:00:00Z',
      'window_end': '2026-10-01T13:00:00Z',
    },
  ],
  'refused_categories': ['electronics'],
  'accepts_fragile': false,
  'pause': ?pause,
};

Future<ProviderContainer> _signedIn(
  WidgetTester tester,
  FakeBackend backend, {
  FakeHandler? categories,
}) async {
  backend
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on(
      'GET',
      '/api/parcels/categories',
      FakeResponse(200, testParcelCategories),
    );
  if (categories != null) {
    backend.handle('GET', '/api/parcels/categories', categories);
  }
  final container = containerFor(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  return container;
}

L _l(WidgetTester tester) => L.of(tester.element(find.byType(Scaffold).first));

/// The create screen over the real client, with a draft already built.
Future<(FakeBackend, JourneyRouteDraft)> _pumpCreate(
  WidgetTester tester, {
  required FakeResponse crossings,
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone360,
  double? keyboardInset,
  FakeHandler? categories,
  JourneyRouteDraft? initial,
}) async {
  final backend = FakeBackend()
    ..on('GET', '/api/geography/sea-crossings', crossings);
  final container = await _signedIn(tester, backend, categories: categories);
  // The screen owns the draft it is handed and disposes it with itself.
  final draft = initial ?? _draft();
  await pumpApp(
    tester,
    JourneyCreateScreen(debugDraft: draft, debugNow: () => DateTime(2026, 9)),
    container: container,
    locale: locale,
    device: device,
    keyboardInset: keyboardInset,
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
  return (backend, draft);
}

// Tall, so that nothing on a lazily built page has to be scrolled to.
const _tall360 = DeviceProfile(
  name: 'phone (360x2400)',
  size: Size(360, 2400),
  viewPadding: EdgeInsets.only(top: 24, bottom: 24),
);

Map<String, dynamic> _category(
  String key,
  String en,
  String fr,
  String ar, {
  bool selectable = true,
  List<Map<String, dynamic>> children = const [],
}) => {
  'key': key,
  'labels': {'en': en, 'fr': fr, 'ar': ar},
  'selectable': selectable,
  'children': children,
};

/// A staff-added root and a child that only the catalogue can name.
final Map<String, dynamic> _customCatalogue = {
  'categories': [
    _category('documents', 'Documents', 'Documents', 'مستندات'),
    _category('dry_food', 'Dry food', 'Aliments secs', 'أغذية جافة'),
    _category(
      'beauty',
      'Beauty & care',
      'Beauté et soins',
      'الجمال والعناية',
      selectable: false,
      children: [
        _category('perfumes', 'Perfumes', 'Parfums', 'عطور'),
        _category('makeup', 'Makeup', 'Maquillage', 'مكياج'),
      ],
    ),
  ],
};

// `tinned_goods` is a saved key the catalogue no longer lists.
const _refused = ['dry_food', 'tinned_goods'];
const _exceptions = {'perfumes': false};
const _names = {
  'en': 'Dry food, Perfumes',
  'fr': 'Aliments secs, Parfums',
  'ar': 'أغذية جافة, عطور',
};

FakeResponse _loaded(RecordedRequest _) => FakeResponse(200, _customCatalogue);
FakeResponse _failed(RecordedRequest _) => const FakeResponse(500);
FakeResponse _empty(RecordedRequest _) =>
    const FakeResponse(200, {'categories': <Object>[]});

Finder _loadingPlaceholder(L l) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics && widget.properties.label == l.a11yLoadingContent,
);

void _expectNoKeys() {
  for (final key in [..._refused, ..._exceptions.keys]) {
    expect(find.textContaining(key), findsNothing, reason: key);
  }
}

/// A skeleton that shimmers would never let `pumpAndSettle` finish.
void _stillSkeletons(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// The trip's Details tab, with its "what I carry" summary.
Future<FakeBackend> _openSummary(
  WidgetTester tester, {
  required FakeHandler categories,
  List<String> refused = _refused,
  Map<String, bool> exceptions = _exceptions,
  Locale locale = const Locale('en'),
}) async {
  _stillSkeletons(tester);
  final backend = FakeBackend()
    ..on(
      'GET',
      '/api/journeys/7',
      FakeResponse(200, {
        ..._journey(),
        'refused_categories': refused,
        'category_exceptions': exceptions,
      }),
    )
    ..on(
      'GET',
      '/api/journeys/7/progress',
      FakeResponse(200, {'journey_id': 7, 'status': 'active', 'legs': []}),
    )
    ..on(
      'GET',
      '/api/journeys/7/schedule-changes',
      FakeResponse(200, {'results': <Object>[]}),
    )
    ..on('GET', '/api/deals', FakeResponse(200, <Object>[]))
    ..on('GET', '/api/matches', FakeResponse(200, <Object>[]))
    ..on(
      'GET',
      '/api/matches/compatible-requests',
      FakeResponse(200, {'candidates': []}),
    );
  final container = await _signedIn(tester, backend, categories: categories);
  await pumpRouted(
    tester,
    const JourneyDetailScreen(journeyId: 7),
    container: container,
    locale: locale,
    device: _tall360,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l(tester).tripTabDetails));
  await tester.pumpAndSettle();
  return backend;
}

/// The create form walked to step [step], 6 being the review.
Future<FakeBackend> _openForm(
  WidgetTester tester, {
  required FakeHandler categories,
  List<String> refused = _refused,
  Map<String, bool> exceptions = _exceptions,
  Locale locale = const Locale('en'),
  bool kinds = false,
}) async {
  _stillSkeletons(tester);
  final initial = _draft()
    ..refusedCategories.addAll(refused)
    ..categoryExceptions.addAll(exceptions);
  final (backend, draft) = await _pumpCreate(
    tester,
    crossings: FakeResponse(200, _crossings()),
    categories: categories,
    initial: initial,
    locale: locale,
    device: _tall360,
  );
  // The form lets nobody past the water leg until it is a ferry.
  draft.setSegmentMode(1, LegMode.sea);
  await tester.pumpAndSettle();
  await journeyWalkTo(tester, _l(tester), kinds ? 3 : 4);
  if (kinds) await journeyOpenKinds(tester, _l(tester));
  return backend;
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
}

void main() {
  // -------------------------------------------------------------------------
  group('building Lille to Constantine', () {
    for (final locale in const ['en', 'ar']) {
      testWidgets(
        'on a 360 px phone in $locale, with the ferry in the middle',
        (tester) async {
          final (backend, draft) = await _pumpCreate(
            tester,
            crossings: FakeResponse(200, _crossings()),
            locale: Locale(locale),
          );
          final l = _l(tester);

          // The ferry is offered on step 2, on the Marseille → Algiers leg,
          // next to flight.
          await journeyWalkTo(tester, l, 2);
          final ferry = find.text(l.journeyModeSea);
          await _scrollTo(tester, ferry);
          expect(ferry, findsOneWidget);
          await tester.tap(ferry);
          await tester.pumpAndSettle();
          expect(draft.segments[1].mode, LegMode.sea);
          expect(find.text(l.routeSeaTicketNote), findsOneWidget);

          // Nothing overflows and nothing scrolls sideways, all the way down.
          for (var i = 0; i < 12; i++) {
            await tester.drag(
              find.byType(Scrollable).first,
              const Offset(0, -400),
            );
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byWidgetPredicate(
              // A text field scrolls its own line sideways; the page must not.
              (w) =>
                  w is Scrollable &&
                  w.axis == Axis.horizontal &&
                  w.restorationId != 'editable',
            ),
            findsNothing,
          );

          // The review step's last field clears the pinned Save button once the
          // step is scrolled to its end.
          await journeyWalkTo(tester, l, 4);
          for (var i = 0; i < 12; i++) {
            await tester.drag(
              find.byType(Scrollable).first,
              const Offset(0, -400),
            );
            await tester.pump();
          }
          await tester.pumpAndSettle();
          final notes = find.text(l.journeyAddNote);
          final save = find.widgetWithText(AppButton, l.journeySaveDraft);
          expect(
            tester.getRect(notes).bottom,
            lessThanOrEqualTo(tester.getRect(save).top + 0.5),
          );

          // And the save puts the ferry on the wire with its cities.
          backend.handle(
            'POST',
            '/api/journeys',
            (_) => FakeResponse(201, _journey()),
          );
          await journeySubmit(tester, l.journeySaveDraft);
          final sent = backend.lastTo('POST', '/api/journeys')!.body;
          final legs = (sent['legs'] as List).cast<Map<String, dynamic>>();
          expect(legs.map((x) => x['mode']), ['DRIVE', 'SEA', 'DRIVE']);
          expect(legs[1]['origin_place_id'], _marseille.id);
          expect(legs[1]['destination_place_id'], _algiers.id);
          expect(legs[1]['flight_number'], '');
          expect(sent['stops'], isEmpty);
          expect(sent['refused_categories'], isEmpty);
          expect(sent['accepts_fragile'], isTrue);
        },
      );
    }

    testWidgets(
      'a switch that is off says so in one line and offers no ferry',
      (tester) async {
        await _pumpCreate(
          tester,
          crossings: FakeResponse(200, _crossings(enabled: false)),
        );
        final l = _l(tester);

        await journeyWalkTo(tester, l, 2);
        await _scrollTo(tester, find.text(l.routeSeaSwitchedOff));
        expect(find.text(l.routeSeaSwitchedOff), findsOneWidget);
        expect(find.text(l.journeyModeSea), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a failed list never blocks the form and can be retried', (
      tester,
    ) async {
      final (backend, draft) = await _pumpCreate(
        tester,
        crossings: const FakeResponse(500, {'detail': 'boom'}),
      );
      final l = _l(tester);

      await journeyWalkTo(tester, l, 2);
      expect(find.text(l.routeSeaLinesFailedTitle), findsOneWidget);
      // Flight and road legs still edit.
      expect(draft.modesFor(0), {LegMode.flight, LegMode.drive});
      draft.setSegmentMode(0, LegMode.flight);
      expect(draft.segments[0].mode, LegMode.flight);

      backend.on(
        'GET',
        '/api/geography/sea-crossings',
        FakeResponse(200, _crossings()),
      );
      await tester.tap(find.text(l.actionRetry));
      await tester.pumpAndSettle();

      expect(backend.to('GET', '/api/geography/sea-crossings'), hasLength(2));
      expect(find.text(l.routeSeaLinesFailedTitle), findsNothing);
      expect(draft.modesFor(1), contains(LegMode.sea));
    });

    testWidgets('a refused ferry leg shows the server reason on that leg', (
      tester,
    ) async {
      final (backend, draft) = await _pumpCreate(
        tester,
        crossings: FakeResponse(200, _crossings()),
      );
      final l = _l(tester);
      draft.setSegmentMode(1, LegMode.sea);
      await tester.pumpAndSettle();

      // Serializer-raised refusals arrive with every value in a list.
      backend.handle(
        'POST',
        '/api/journeys',
        (_) => const FakeResponse(400, {
          'code': ['journey_leg_mode_unavailable'],
          'detail': ['no active sea crossing joins these two ports'],
          'leg_position': ['1'],
          'declared_mode': ['SEA'],
          'reason': ['sea_crossing_unavailable'],
        }),
      );
      await journeyWalkTo(tester, l, 4);
      await journeySubmit(tester, l.journeySaveDraft);

      expect(draft.seaProblemFor(1), SeaRefusal.noCrossing);
      await _scrollTo(tester, find.text(l.routeSeaRefusedNoCrossing));
      expect(find.text(l.routeSeaRefusedNoCrossing), findsOneWidget);
    });

    testWidgets('what I carry and a stop\'s handover note are sent', (
      tester,
    ) async {
      final (backend, draft) = await _pumpCreate(
        tester,
        crossings: FakeResponse(200, _crossings()),
      );
      final l = _l(tester);
      draft.setSegmentMode(1, LegMode.sea);
      draft
        ..setCarries(_carryRoots.first, carries: false, available: _carryRoots)
        ..setAcceptsFragile(false);
      draft.stops[1].note.text = 'Café by the terminal';
      await tester.pumpAndSettle();

      backend.handle(
        'POST',
        '/api/journeys',
        (_) => FakeResponse(201, _journey()),
      );
      await journeyWalkTo(tester, l, 4);
      await journeySubmit(tester, l.journeySaveDraft);

      final sent = backend.lastTo('POST', '/api/journeys')!.body;
      expect(sent['refused_categories'], ['documents']);
      expect(sent['accepts_fragile'], isFalse);
      final stops = (sent['stops'] as List).cast<Map<String, dynamic>>();
      expect(stops, hasLength(1));
      expect(stops.single['position'], 1);
      expect(stops.single.containsKey('accepts_dropoff'), isFalse);
      expect(stops.single['handover_note'], 'Café by the terminal');
    });
  });

  // -------------------------------------------------------------------------
  group('the route editor, mode by mode', () {
    testWidgets(
      'road and flight legs offer those two; the water leg adds Ferry',
      (tester) async {
        await _pumpCreate(tester, crossings: FakeResponse(200, _crossings()));
        final l = _l(tester);

        await journeyWalkTo(tester, l, 2);
        // Lille → Marseille and Algiers → Constantine: road or air, no ferry.
        expect(find.text(l.journeyModeDrive), findsWidgets);
        await _scrollTo(tester, find.text(l.journeyModeSea));
        expect(
          find.text(l.journeyModeSea),
          findsOneWidget,
          reason: 'one water leg',
        );
        expect(find.text(l.journeyModeFlight), findsWidgets);
      },
    );

    testWidgets('the parcel limit sits behind "More capacity options"', (
      tester,
    ) async {
      final (_, draft) = await _pumpCreate(
        tester,
        crossings: FakeResponse(200, _crossings()),
      );
      final l = _l(tester);
      draft.setSegmentMode(1, LegMode.sea);
      await tester.pumpAndSettle();
      await journeyWalkTo(tester, l, 3);
      expect(find.text(l.routeParcelsLabel), findsNothing);

      final more = find.text(l.routeCapacityMore).first;
      await _scrollTo(tester, more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text(l.routeParcelsLabel), findsOneWidget);
      // The per-leg volume field is gone; its old label never renders.
      expect(find.text('Volume (litres)'), findsNothing);

      await tester.enterText(
        find.widgetWithText(AppTextField, l.routeParcelsLabel),
        '4',
      );
      // One parcel limit answers for the whole trip until per-leg is asked.
      expect(draft.sharedParcels.text, '4');
    });

    testWidgets('a stop\'s pickup card keeps its window and note', (
      tester,
    ) async {
      final (_, draft) = await _pumpCreate(
        tester,
        crossings: FakeResponse(200, _crossings()),
      );
      final l = _l(tester);
      draft.setSegmentMode(1, LegMode.sea);
      await tester.pumpAndSettle();
      await journeyWalkTo(tester, l, 4);
      await journeyOpenPickup(tester);

      // Every stop a route touches has a card of its own.
      expect(find.text(l.journeyAddNote), findsNWidgets(4));

      // "2 h before" computes the window from the stop's own times.
      final twoHours = find.text(l.journeyMeetHoursBefore(2)).first;
      await _scrollTo(tester, twoHours);
      await tester.tap(twoHours);
      await tester.pumpAndSettle();
      expect(draft.stops[0].windowHours, 2);
      final window = draft.effectiveWindow(0)!;
      expect(
        draft.segments[0].departAt!.difference(window.start),
        const Duration(hours: 2),
      );
      expect(window.end, draft.segments[0].departAt);

      final addNote = find.text(l.journeyAddNote).first;
      await _scrollTo(tester, addNote);
      await tester.tap(addNote);
      await tester.pumpAndSettle();
      final note = find
          .widgetWithText(AppTextField, l.routeHandoverNoteLabel)
          .first;
      await _scrollTo(tester, note);
      await tester.enterText(note, 'Café by the terminal');
      await tester.pumpAndSettle();
      expect(draft.stops[0].note.text, 'Café by the terminal');

      // Pressing the chosen time again takes the window away entirely.
      await _scrollTo(tester, twoHours);
      await tester.tap(twoHours);
      await tester.pumpAndSettle();
      expect(draft.stops[0].windowHours, isNull);
      expect(draft.effectiveWindow(0), isNull);
      expect(tester.takeException(), isNull);
    });

    for (final locale in const ['en', 'ar']) {
      testWidgets('the pickup note clears an open keyboard ($locale)', (
        tester,
      ) async {
        final (_, draft) = await _pumpCreate(
          tester,
          crossings: FakeResponse(200, _crossings()),
          locale: Locale(locale),
          keyboardInset: 300,
        );
        final l = _l(tester);
        draft.setSegmentMode(1, LegMode.sea);
        await tester.pumpAndSettle();
        await journeyWalkTo(tester, l, 4);
        await journeyOpenPickup(tester);

        // With a 300 px keyboard up, a stop's note scrolls clear of the
        // pinned button rather than hiding under it.
        final addNote = find.text(l.journeyAddNote).first;
        await tester.ensureVisible(addNote);
        await tester.pumpAndSettle();
        await tester.tap(addNote);
        await tester.pumpAndSettle();
        final note = find
            .widgetWithText(AppTextField, l.routeHandoverNoteLabel)
            .first;
        await tester.ensureVisible(note);
        await tester.pumpAndSettle();
        // A further drag brings the whole field above the pinned button.
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
        await tester.pumpAndSettle();
        final next = find.widgetWithText(AppButton, l.actionSave);
        expect(
          tester.getRect(note).bottom,
          lessThanOrEqualTo(tester.getRect(next).top + 0.5),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the last kind of item cannot be switched off', (tester) async {
      final (_, draft) = await _pumpCreate(
        tester,
        crossings: FakeResponse(200, _crossings()),
      );
      final l = _l(tester);
      draft.setSegmentMode(1, LegMode.sea);
      await tester.pumpAndSettle();
      await journeyWalkTo(tester, l, 3);
      await journeyOpenKinds(tester, l);
      for (final category in _carryRoots.skip(1)) {
        draft.setCarries(category, carries: false, available: _carryRoots);
      }
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text(l.routeCarryLastOne));
      expect(find.text(l.routeCarryLastOne), findsOneWidget);
      draft.setCarries(
        _carryRoots.first,
        carries: false,
        available: _carryRoots,
      );
      expect(draft.refusedCategories, isNot(contains(_carryRoots.first)));
      // Let the rebuilt step finish laying out.
      await tester.pumpAndSettle();
    });

    for (final locale in const ['en', 'ar']) {
      testWidgets(
        'declining Perfumes inside Beauty & care saves a partial exception in $locale',
        (tester) async {
          final (backend, draft) = await _pumpCreate(
            tester,
            crossings: FakeResponse(200, _crossings()),
            locale: Locale(locale),
          );
          final l = _l(tester);
          final beauty = locale == 'ar' ? 'الجمال والعناية' : 'Beauty & care';
          final perfumes = locale == 'ar' ? 'عطور' : 'Perfumes';
          draft.setSegmentMode(1, LegMode.sea);
          await tester.pumpAndSettle();

          await journeyWalkTo(tester, l, 3);
          await journeyOpenKinds(tester, l);
          final expand = find.byTooltip('${l.a11yExpandSection} · $beauty');
          await _scrollTo(tester, expand);
          await tester.tap(expand);
          await tester.pumpAndSettle();

          await _scrollTo(tester, find.text(perfumes));
          await tester.tap(find.text(perfumes));
          await tester.pumpAndSettle();

          expect(draft.categoryExceptions, {'perfumes': false});
          expect(draft.refusedCategories, isEmpty);
          final partial = find.text(l.routeCarryAcceptedCount(2, 3));
          await _scrollTo(tester, partial);
          expect(partial, findsOneWidget);

          await journeySubmit(tester, l.actionSave);
          await journeyWalkTo(tester, l, 4);
          final summary = find.text(l.journeyCarryRefuses(perfumes));
          await _scrollTo(tester, summary);
          expect(summary, findsOneWidget);
          expect(find.text(l.journeyCarryRefuses(beauty)), findsNothing);

          backend.handle(
            'POST',
            '/api/journeys',
            (_) => FakeResponse(201, _journey()),
          );
          await journeySubmit(tester, l.journeySaveDraft);
          final sent = backend.lastTo('POST', '/api/journeys')!.body;
          expect(sent['category_exceptions'], {'perfumes': false});
          expect(sent['refused_categories'], isEmpty);
        },
      );
    }
  });

  // -------------------------------------------------------------------------
  group('a category is never shown by its key', () {
    for (final (screen, open, everything) in [
      ('the trip summary', _openSummary, (L l) => l.journeyCarryAll),
      ('the review step', _openForm, (L l) => l.journeyAnyKindAnySize),
    ]) {
      group(screen, () {
        for (final MapEntry(key: language, value: names) in _names.entries) {
          testWidgets('says it is loading, then the names, in $language', (
            tester,
          ) async {
            final gate = Completer<FakeResponse>();
            await open(
              tester,
              categories: (_) => gate.future,
              locale: Locale(language),
            );
            final l = _l(tester);
            expect(find.text(l.a11yLoadingContent), findsOneWidget);
            expect(find.text(everything(l)), findsNothing);
            _expectNoKeys();

            gate.complete(FakeResponse(200, _customCatalogue));
            await tester.pumpAndSettle();
            expect(find.text(l.a11yLoadingContent), findsNothing);
            expect(find.text(l.journeyCarryRefuses(names)), findsOneWidget);
            _expectNoKeys();
          });
        }

        testWidgets('a failure offers a retry that brings the names', (
          tester,
        ) async {
          final backend = await open(tester, categories: _failed);
          final l = _l(tester);
          expect(find.text(l.actionRetry), findsOneWidget);
          expect(find.text(everything(l)), findsNothing);
          expect(find.textContaining('Perfumes'), findsNothing);
          _expectNoKeys();

          backend.handle('GET', '/api/parcels/categories', _loaded);
          await tester.tap(find.text(l.actionRetry));
          await tester.pumpAndSettle();
          expect(
            find.text(l.journeyCarryRefuses(_names['en']!)),
            findsOneWidget,
          );
          expect(find.text(l.actionRetry), findsNothing);
          _expectNoKeys();
        });

        testWidgets('an empty catalogue offers a retry too', (tester) async {
          await open(tester, categories: _empty);
          final l = _l(tester);
          expect(find.text(l.actionRetry), findsOneWidget);
          expect(find.text(everything(l)), findsNothing);
          _expectNoKeys();
        });

        for (final MapEntry(key: language, value: names) in _names.entries) {
          testWidgets('loaded, the names read in $language', (tester) async {
            await open(tester, categories: _loaded, locale: Locale(language));
            expect(
              find.text(_l(tester).journeyCarryRefuses(names)),
              findsOneWidget,
            );
            _expectNoKeys();
            expect(tester.takeException(), isNull);
          });
        }

        testWidgets('nothing refused is said without waiting', (tester) async {
          final gate = Completer<FakeResponse>();
          await open(
            tester,
            categories: (_) => gate.future,
            refused: const [],
            exceptions: const {},
          );
          final l = _l(tester);
          expect(find.text(everything(l)), findsOneWidget);
          expect(find.text(l.a11yLoadingContent), findsNothing);
          gate.complete(FakeResponse(200, _customCatalogue));
          await tester.pumpAndSettle();
        });
      });
    }

    group('the carry step', () {
      testWidgets('loading shows a placeholder and no key', (tester) async {
        final gate = Completer<FakeResponse>();
        await _openForm(tester, categories: (_) => gate.future, kinds: true);
        final l = _l(tester);
        expect(_loadingPlaceholder(l), findsOneWidget);
        _expectNoKeys();
        gate.complete(FakeResponse(200, _customCatalogue));
        await tester.pumpAndSettle();
        expect(find.text('Dry food'), findsOneWidget);
        _expectNoKeys();
      });

      for (final (name, answer) in [('failed', _failed), ('empty', _empty)]) {
        testWidgets('a $name catalogue offers a retry that brings the names', (
          tester,
        ) async {
          final backend = await _openForm(
            tester,
            categories: answer,
            kinds: true,
          );
          final l = _l(tester);
          expect(find.text(l.actionRetry), findsOneWidget);
          expect(find.text(l.journeyCarryAll), findsNothing);
          expect(find.textContaining('Perfumes'), findsNothing);
          _expectNoKeys();

          backend.handle('GET', '/api/parcels/categories', _loaded);
          await tester.tap(find.text(l.actionRetry));
          await tester.pumpAndSettle();
          expect(find.text('Dry food'), findsOneWidget);
          _expectNoKeys();
        });
      }

      for (final (language, name) in const [
        ('en', 'Dry food'),
        ('fr', 'Aliments secs'),
        ('ar', 'أغذية جافة'),
      ]) {
        testWidgets('loaded, the choices read in $language', (tester) async {
          await _openForm(
            tester,
            categories: _loaded,
            locale: Locale(language),
            kinds: true,
          );
          expect(find.text(name), findsOneWidget);
          _expectNoKeys();
          expect(tester.takeException(), isNull);
        });
      }
    });

    testWidgets('refusals the catalogue never named are still sent', (
      tester,
    ) async {
      final backend = await _openForm(tester, categories: _failed);
      backend.handle(
        'POST',
        '/api/journeys',
        (_) => FakeResponse(201, _journey()),
      );
      await journeySubmit(tester, _l(tester).journeySaveDraft);
      final sent = backend.lastTo('POST', '/api/journeys')!.body;
      expect(sent['refused_categories'], _refused);
      expect(sent['category_exceptions'], _exceptions);
    });
  });

  // -------------------------------------------------------------------------
  group('the ticket screen', () {
    Future<void> pumpProof(
      WidgetTester tester, {
      required int legId,
      String secondMode = 'SEA',
      bool autoPublish = false,
      Locale locale = const Locale('en'),
    }) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/journeys/7',
          FakeResponse(
            200,
            _journey(
              status: 'draft',
              ferryProof: 'missing',
              secondMode: secondMode,
              autoPublish: autoPublish,
            ),
          ),
        );
      final container = await _signedIn(tester, backend);
      await pumpRouted(
        tester,
        LegProofScreen(journeyId: 7, legId: legId),
        container: container,
        locale: locale,
        device: _phone360,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a ferry leg asks for a ferry ticket and says what to show', (
      tester,
    ) async {
      await pumpProof(tester, legId: 101);
      final l = _l(tester);
      expect(find.text(l.proofShowsCrossing), findsOneWidget);
      expect(find.text(l.proofShowsPorts), findsOneWidget);
      await _scrollTo(tester, find.text(l.proofExplainerSea));
      expect(find.text(l.proofExplainerFlight), findsNothing);
      expect(find.text(l.proofTakePhoto), findsOneWidget);
      expect(find.text(l.photoFromLibrary), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a flight leg keeps the boarding-pass copy', (tester) async {
      await pumpProof(tester, legId: 101, secondMode: 'FLIGHT');
      final l = _l(tester);
      expect(find.text(l.proofShowsFlight), findsOneWidget);
      expect(find.text(l.proofShowsAirports), findsOneWidget);
      await _scrollTo(tester, find.text(l.proofExplainerFlight));
      expect(find.text(l.proofExplainerSea), findsNothing);
    });

    testWidgets(
      'says the trip goes live by itself when the traveler chose it',
      (tester) async {
        await pumpProof(
          tester,
          legId: 101,
          secondMode: 'FLIGHT',
          autoPublish: true,
        );
        final l = _l(tester);
        await _scrollTo(tester, find.text(l.proofExplainerFlightAuto));
        expect(find.text(l.proofExplainerFlight), findsNothing);

        await pumpProof(tester, legId: 101, autoPublish: true);
        await _scrollTo(tester, find.text(l.proofExplainerSeaAuto));
        expect(find.text(l.proofExplainerSea), findsNothing);
      },
    );

    testWidgets('a road leg needs nothing, and the server says so', (
      tester,
    ) async {
      await pumpProof(tester, legId: 100);
      final l = _l(tester);
      expect(find.text(l.proofDriveNotRequired), findsOneWidget);
      expect(find.text(l.proofExplainerSea), findsNothing);
      expect(find.text(l.proofTakePhoto), findsNothing);
    });

    testWidgets('renders in Arabic on a 360 px phone without overflow', (
      tester,
    ) async {
      await pumpProof(tester, legId: 101, locale: const Locale('ar'));
      expect(tester.takeException(), isNull);
    });
  });

  // -------------------------------------------------------------------------
  group('pausing a journey', () {
    Future<FakeBackend> pumpDetail(
      WidgetTester tester, {
      Map<String, dynamic>? pause,
      Locale locale = const Locale('en'),
    }) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/journeys/7',
          FakeResponse(200, _journey(pause: pause)),
        )
        ..on(
          'GET',
          '/api/journeys/7/progress',
          FakeResponse(200, {'journey_id': 7, 'status': 'active', 'legs': []}),
        )
        ..on(
          'GET',
          '/api/journeys/7/schedule-changes',
          FakeResponse(200, {'results': <Object>[]}),
        )
        ..on('GET', '/api/deals', FakeResponse(200, <Object>[]))
        ..on('GET', '/api/matches', FakeResponse(200, <Object>[]))
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          FakeResponse(200, {'candidates': []}),
        );
      final container = await _signedIn(tester, backend);
      await pumpRouted(
        tester,
        const JourneyDetailScreen(journeyId: 7),
        container: container,
        locale: locale,
        device: _phone360,
      );
      await tester.pumpAndSettle();
      return backend;
    }

    testWidgets('shows the ferry, the limits and what the owner set', (
      tester,
    ) async {
      await pumpDetail(tester, pause: {'paused': false});
      final l = _l(tester);
      await openTripDetails(tester);

      await _scrollTo(
        tester,
        find.textContaining(l.journeyCapacityParcelsValue(3)),
      );
      expect(
        find.textContaining(l.journeyCapacityParcelsValue(3)),
        findsOneWidget,
      );
      expect(find.textContaining('120 L'), findsNothing);
      await _scrollTo(tester, find.text(l.journeyCarryRefuses('Electronics')));
      expect(find.text(l.journeyCarryRefuses('Electronics')), findsOneWidget);
      expect(find.text(l.journeyCarryNoFragile), findsOneWidget);
      await _scrollTo(tester, find.textContaining('Café by the terminal'));
      expect(find.textContaining('Café by the terminal'), findsOneWidget);
      // Let the rebuilt detail finish laying out.
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the owner pauses after being told what stays as it is', (
      tester,
    ) async {
      final backend = await pumpDetail(tester, pause: {'paused': false});
      final l = _l(tester);
      backend.handle('POST', '/api/journeys/7/pause', (_) {
        backend.on(
          'GET',
          '/api/journeys/7',
          FakeResponse(
            200,
            _journey(
              pause: {
                'paused': true,
                'paused_at': '2026-10-02T09:00:00Z',
                'paused_by_staff': false,
              },
            ),
          ),
        );
        return FakeResponse(200, _journey());
      });

      await openTripDetails(tester);
      await _scrollTo(tester, find.text(l.journeyPauseAction));
      await tester.tap(find.text(l.journeyPauseAction));
      await tester.pumpAndSettle();
      expect(find.text(l.journeyPauseConfirmBody), findsOneWidget);
      await tester.tap(find.text(l.journeyPauseAction).last);
      await tester.pumpAndSettle();

      expect(backend.to('POST', '/api/journeys/7/pause'), hasLength(1));
      // The trip page says it at the top.
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();
      expect(find.text(l.journeyPausedBannerTitle), findsOneWidget);
      expect(find.text(l.journeyResumeAction), findsOneWidget);
    });

    testWidgets('a staff pause has no Resume and never gives a reason', (
      tester,
    ) async {
      await pumpDetail(
        tester,
        pause: {
          'paused': true,
          'paused_at': '2026-10-02T09:00:00Z',
          'paused_by_staff': true,
        },
      );
      final l = _l(tester);

      expect(find.text(l.journeyPausedBannerTitle), findsOneWidget);
      expect(find.text(l.journeyPausedStaffBody), findsOneWidget);
      expect(find.text(l.actionContactSupport), findsOneWidget);
      expect(find.text(l.journeyResumeAction), findsNothing);
      expect(find.text(l.journeyPauseAction), findsNothing);
    });

    testWidgets('renders in Arabic on a 360 px phone without overflow', (
      tester,
    ) async {
      await pumpDetail(
        tester,
        pause: {'paused': true, 'paused_by_staff': false},
        locale: const Locale('ar'),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
