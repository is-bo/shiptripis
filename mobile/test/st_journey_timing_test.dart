/// Journey times on the clock of the place they happen in.
///
/// Two things are being pinned. First, the editor's arithmetic: a duration
/// follows the departure, a transfer chip times the next leg from the previous
/// arrival, and a conflict is never fixed behind the traveller's back. Second,
/// the display: every time is read through the zone of the stop it belongs to,
/// so the result does not depend on the phone or the machine running this test.
///
/// Zones are always explicit (`Europe/Paris`, `Africa/Algiers`, `Asia/Tokyo`),
/// and the expected strings are built with the same public formatter a screen
/// uses.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/time/place_clock.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/features/common/formatters.dart' show formatDuration;
import 'package:shiptrip/features/journeys/journey_form.dart';
import 'package:shiptrip/features/journeys/journey_route_draft.dart';
import 'package:shiptrip/features/journeys/journey_route_steps.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart' show stubPlacePicker;
import 'support/harness.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

CanonicalPlace _city(int id, String name, String country, String zone) =>
    CanonicalPlace(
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

final _oran = _city(1, 'Oran', 'DZ', 'Africa/Algiers');
final _marseille = _city(2, 'Marseille', 'FR', 'Europe/Paris');
final _lyon = _city(3, 'Lyon', 'FR', 'Europe/Paris');
final _tokyo = _city(4, 'Tokyo', 'JP', 'Asia/Tokyo');

/// Tall enough that the whole editor is laid out at once; only the 360 px
/// case deliberately uses a real phone height.
const _tallPhone = DeviceProfile(name: 'tall phone', size: Size(430, 2600));
const _phone360 = DeviceProfile(name: 'phone (360x740)', size: Size(360, 740));

/// Oran → Marseille → Lyon, the cahier des charges scenario: a 1 h 50 flight
/// out of Oran, then a 1 h transfer and a drive.
JourneyRouteDraft _oranMarseilleLyon() {
  final draft = JourneyRouteDraft()
    ..setOrigin(_oran)
    ..setDestination(_lyon);
  draft.insertStopAfter(0, _marseille);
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

Future<void> _pumpEditor(
  WidgetTester tester,
  JourneyRouteDraft draft, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tallPhone,
  List<CanonicalPlace> places = const [],
}) async {
  addTearDown(draft.dispose);
  final anchors = JourneyAnchors();
  addTearDown(anchors.dispose);
  await pumpApp(
    tester,
    Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.gutter),
          child: JourneyLegsStep(
            draft: draft,
            enabled: true,
            showErrors: false,
            anchors: anchors,
          ),
        ),
      ),
    ),
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [
      if (places.isNotEmpty) stubPlacePicker([...places]),
    ],
  );
  await tester.pumpAndSettle();
}

L _l(WidgetTester tester) => L.of(tester.element(find.byType(JourneyLegsStep)));

/// A chip by its label, inside leg [leg]'s card.
Finder _chip(String label, {required int leg}) => find.descendant(
  of: find.byType(AppCard).at(leg),
  matching: find.widgetWithText(ChoiceChip, label),
);

const _en = Locale('en');

void main() {
  // -------------------------------------------------------------------------
  testWidgets('Oran → Marseille → Lyon reads on each city clock', (
    tester,
  ) async {
    final draft = JourneyRouteDraft()
      ..setOrigin(_oran)
      ..setDestination(_marseille);
    final departs = PlaceClock.instant(
      'Africa/Algiers',
      DateTime(2026, 12, 6, 9, 20),
    );
    draft
      ..setSegmentDeparture(0, departs)
      ..setSegmentDuration(0, const Duration(hours: 1, minutes: 50));

    await _pumpEditor(tester, draft, places: [_lyon]);

    expect(
      find.text(
        LocaleFormats.preciseDateTime(_en, departs, zone: 'Africa/Algiers'),
      ),
      findsOneWidget,
    );
    final landing = draft.segments[0].arriveAt!;
    // The flight lands 1 h 50 later, at 11:10 on the Marseille clock (Oran
    // and Marseille are both UTC+1 in December, so the zone shift is zero).
    expect(LocaleFormats.time(_en, landing, zone: 'Europe/Paris'), '11:10');
    expect(
      find.text(
        LocaleFormats.preciseDateTime(_en, landing, zone: 'Europe/Paris'),
      ),
      findsOneWidget,
    );

    // The stop is added on the route step; the leg it creates is timed here,
    // on its own step.
    draft.appendStop(_lyon);
    await tester.pumpAndSettle();
    final l = _l(tester);

    expect(draft.stops.map((stop) => stop.place.name), [
      'Oran',
      'Marseille',
      'Lyon',
    ]);
    expect(find.text('Lyon'), findsWidgets);

    // A one-hour transfer leaves Marseille at 12:10.
    await tester.tap(_chip('1h', leg: 1));
    await tester.pumpAndSettle();

    final leaves = draft.segments[1].departAt!;
    expect(LocaleFormats.time(_en, leaves, zone: 'Europe/Paris'), '12:10');

    // A journey time the chips do not offer: 3 h 20 from the "Other" sheet.
    final otherChips = find.descendant(
      of: find.byType(AppCard).at(1),
      matching: find.widgetWithText(ChoiceChip, l.routeOther),
    );
    await tester.ensureVisible(otherChips.last);
    await tester.pumpAndSettle();
    await tester.tap(otherChips.last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(AppSelectField, l.routeHoursLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppSelectField, l.routeMinutesLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, l.actionDone));
    await tester.pumpAndSettle();

    expect(draft.segments[1].duration, const Duration(hours: 3, minutes: 20));

    final arrives = draft.segments[1].arriveAt!;
    expect(LocaleFormats.time(_en, arrives, zone: 'Europe/Paris'), '15:30');
    expect(
      find.text(
        LocaleFormats.preciseDateTime(_en, arrives, zone: 'Europe/Paris'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        l.routeCalculatedFrom(
          formatDuration(
            tester.element(find.byType(JourneyLegsStep)),
            const Duration(hours: 3, minutes: 20),
          ),
        ),
      ),
      findsOneWidget,
    );
  });

  // -------------------------------------------------------------------------
  testWidgets('a place on another clock says so under its time', (
    tester,
  ) async {
    final draft = JourneyRouteDraft()
      ..setOrigin(_marseille)
      ..setDestination(_tokyo);
    final departs = PlaceClock.instant(
      'Europe/Paris',
      DateTime(2026, 12, 6, 9),
    );
    final arrives = departs.add(const Duration(hours: 12));
    draft
      ..setSegmentDeparture(0, departs)
      ..setSegmentArrival(0, arrives);

    await _pumpEditor(tester, draft);
    final l = _l(tester);

    // The helper's presence follows the same rule the screen uses, so the
    // expectation is right whatever zone the test machine runs in.
    final differs = PlaceClock.differsFromDevice('Asia/Tokyo', arrives);
    expect(
      find.text(l.journeyLocalTime('Tokyo')),
      differs ? findsOneWidget : findsNothing,
    );
  });

  // -------------------------------------------------------------------------
  testWidgets('the leg says whether its arrival is calculated or entered', (
    tester,
  ) async {
    final draft = JourneyRouteDraft()
      ..setOrigin(_marseille)
      ..setDestination(_lyon);
    // A day ahead of the real clock: the arrival picker offers no past date.
    final day = DateTime.now().add(const Duration(days: 30));
    draft.setSegmentDeparture(
      0,
      PlaceClock.instant(
        'Europe/Paris',
        DateTime(day.year, day.month, day.day, 9),
      ),
    );
    await _pumpEditor(tester, draft);
    final l = _l(tester);
    final context = tester.element(find.byType(JourneyLegsStep));

    await tester.tap(_chip('2h', leg: 0));
    await tester.pumpAndSettle();

    expect(draft.segments[0].duration, const Duration(hours: 2));
    expect(
      find.text(
        l.routeCalculatedFrom(
          formatDuration(context, const Duration(hours: 2)),
        ),
      ),
      findsOneWidget,
    );

    // Choosing the arrival by hand switches the leg to manual mode.
    await tester.tap(find.widgetWithText(AppSelectField, l.journeyArrives));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(draft.segments[0].duration, isNull);
    expect(
      find.text(
        l.routeEnteredByYou(formatDuration(context, const Duration(hours: 2))),
      ),
      findsOneWidget,
    );
  });

  // -------------------------------------------------------------------------
  testWidgets('a conflict shows at once, and only the tap fixes it', (
    tester,
  ) async {
    final draft = _oranMarseilleLyon();
    await _pumpEditor(tester, draft);
    final l = _l(tester);

    // The first leg now lands at 13:00 Marseille time, after leg 2 has left
    // at 12:10; nothing was rescheduled for the traveller.
    final late = PlaceClock.instant('Europe/Paris', DateTime(2026, 12, 6, 13));
    draft.setSegmentArrival(0, late);
    await tester.pumpAndSettle();

    expect(find.text(l.journeyLegDepartBeforePreviousArrival), findsOneWidget);
    expect(draft.departsBeforePreviousArrival(1), isTrue);
    expect(
      draft.segments[1].departAt,
      PlaceClock.instant('Europe/Paris', DateTime(2026, 12, 6, 12, 10)),
    );

    final recalculate = find.widgetWithText(
      AppButton,
      l.routeRecalculateAction,
    );
    await tester.ensureVisible(recalculate);
    await tester.pumpAndSettle();
    await tester.tap(recalculate);
    await tester.pumpAndSettle();

    // Leg 2 keeps its 1 h transfer and its 3 h 20 length.
    expect(draft.segments[1].departAt, late.add(const Duration(hours: 1)));
    expect(
      draft.segments[1].arriveAt,
      late.add(const Duration(hours: 4, minutes: 20)),
    );
    expect(find.text(l.routeRecalculateDone(1)), findsOneWidget);
    expect(find.text(l.journeyLegDepartBeforePreviousArrival), findsNothing);
  });

  // -------------------------------------------------------------------------
  testWidgets('chips hold at 360 px in Arabic', (tester) async {
    final draft = _oranMarseilleLyon();
    await _pumpEditor(
      tester,
      draft,
      locale: const Locale('ar'),
      device: _phone360,
    );
    final context = tester.element(find.byType(JourneyLegsStep));
    final l = L.of(context);

    expect(Directionality.of(context), TextDirection.rtl);
    expect(l.routeJourneyTime, isNot('Journey time'));

    await tester.scrollUntilVisible(
      find.byType(ChoiceChip).last,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text(l.routeLeavesAfterArriving), findsOneWidget);
    expect(find.byType(ChoiceChip), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  // -------------------------------------------------------------------------
  testWidgets('the picker reads and returns the clock of the zone', (
    tester,
  ) async {
    DateTime? picked;
    await pumpApp(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                picked = await pickJourneyDateTime(
                  context,
                  null,
                  zone: 'Asia/Tokyo',
                );
              },
              child: const Text('pick'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();

    final dateDialog = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final timeDialog = tester.widget<TimePickerDialog>(
      find.byType(TimePickerDialog),
    );
    // What the dialogs show is the wall time at the place, and that is what
    // the result must mean there.
    final initialDate = dateDialog.initialDate!;
    final expectedWall = DateTime.utc(
      initialDate.year,
      initialDate.month,
      initialDate.day,
      timeDialog.initialTime.hour,
      timeDialog.initialTime.minute,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(picked, PlaceClock.instant('Asia/Tokyo', expectedWall));
    expect(picked!.isUtc, isTrue);
    expect(PlaceClock.wall('Asia/Tokyo', picked!), expectedWall);
  });
}
