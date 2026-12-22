/// UI series: the selected states of the browse chips, the rows of the browse
/// lists, and Home's compact sections.
///
/// The colours are read off what is rendered — the chip's own fill and the
/// label and arrow actually painted on it — not off the widget arguments, so a
/// parent style that overrides a child still fails here. The list checks are
/// geometric: every row runs from gutter to gutter, and nothing overflows at
/// the narrowest width or in Arabic.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/earth.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';
import 'package:shiptrip/features/home/home_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

/// Tall enough that every Home section is built, so a test is about what a
/// section shows and not about how far down it is.
const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

/// The narrowest phone, with the text enlarged.
const _narrow = DeviceProfile(
  name: 'narrowest (320x3000 @1.6)',
  size: Size(320, 3000),
  textScale: 1.6,
);

Future<void> _pumpMemberHome(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
}) => pumpDiscovery(
  tester,
  const HomeScreen(),
  backend,
  locale: locale,
  device: device,
);

/// Find travelers as an account-less visitor sees it.
Future<void> _pumpBrowse(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
}) => pumpDiscovery(
  tester,
  const BrowseTripsScreen(),
  backend,
  locale: locale,
  device: device,
  guest: true,
);

AppColorScheme _colors(WidgetTester tester) =>
    AppTheme.of(tester.element(find.byType(BrowseTripsScreen))).colors;

/// A corridor chip by its spoken label, optionally in one selection state.
Finder _chip(String label, {bool? selected}) => find
    .byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.label == label &&
          (selected == null || w.properties.selected == selected),
      description: 'corridor chip "$label"',
    )
    .first;

Color? _labelColor(WidgetTester tester, Finder parent) {
  final rich = tester.widget<RichText>(
    find.descendant(of: parent, matching: find.byType(RichText)).first,
  );
  return (rich.text as TextSpan).style?.color;
}

Color? _fill(WidgetTester tester, Finder parent) => tester
    .widget<Material>(
      find.descendant(of: parent, matching: find.byType(Material)).first,
    )
    .color;

Future<void> _pumpChoiceChips(
  WidgetTester tester, {
  required Brightness brightness,
}) async {
  await pumpApp(
    tester,
    Scaffold(
      body: Center(
        child: Wrap(
          children: [
            ChoiceChip(
              label: const Text('Chosen'),
              selected: true,
              onSelected: (_) {},
            ),
            ChoiceChip(
              label: const Text('Plain'),
              selected: false,
              onSelected: (_) {},
            ),
            const ChoiceChip(
              label: Text('Off'),
              selected: false,
              onSelected: null,
            ),
          ],
        ),
      ),
    ),
    brightness: brightness,
  );
  await tester.pumpAndSettle();
}

Color? _choiceChipFill(WidgetTester tester, String label) {
  final chip = find.widgetWithText(ChoiceChip, label);
  final ink = tester.widget<Ink>(
    find.descendant(of: chip, matching: find.byType(Ink)).first,
  );
  return (ink.decoration! as ShapeDecoration).color;
}

FakeBackend _backendWithTrips() => discoveryBackend()
  ..on(
    'GET',
    '/api/discovery/trips',
    discoveryPage([
      tripCardFixture(11, name: 'Nadia'),
      tripCardFixture(12, name: 'Lina'),
      tripCardFixture(13, name: 'Samir'),
    ]),
  );

void main() {
  group('selected and unselected', () {
    testWidgets('a selected corridor chip is white on navy, arrow included', (
      tester,
    ) async {
      await _pumpBrowse(tester, discoveryBackend());
      final c = _colors(tester);

      final all = _chip('All routes', selected: true);
      expect(_fill(tester, all), c.brand);
      expect(_labelColor(tester, all), c.onBrand);

      final france = _chip('From France to Algeria', selected: false);
      expect(_fill(tester, france), c.surface);
      expect(
        tester
            .widget<Text>(
              find.descendant(of: france, matching: find.text('France')),
            )
            .style
            ?.color,
        c.textPrimary,
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: france,
                matching: find.byIcon(Icons.arrow_forward_rounded),
              ),
            )
            .color,
        c.textTertiary,
      );

      await tester.tap(france);
      await tester.pumpAndSettle();

      final selected = _chip('From France to Algeria', selected: true);
      expect(_fill(tester, selected), c.brand);
      expect(
        tester
            .widget<Text>(
              find.descendant(of: selected, matching: find.text('France')),
            )
            .style
            ?.color,
        c.onBrand,
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: selected,
                matching: find.byIcon(Icons.arrow_forward_rounded),
              ),
            )
            .color,
        c.onBrand,
      );
      expect(
        _labelColor(tester, _chip('All routes', selected: false)),
        c.textPrimary,
      );
    });

    testWidgets('tapping a corridor chip selects it and narrows the read', (
      tester,
    ) async {
      final backend = discoveryBackend();
      await _pumpBrowse(tester, backend);

      await tester.tap(_chip('From France to Algeria'));
      await tester.pumpAndSettle();

      expect(_chip('From France to Algeria', selected: true), findsOneWidget);
      expect(_chip('All routes', selected: false), findsOneWidget);
      final sent = backend.lastTo('GET', '/api/discovery/trips')!;
      expect(sent.query['origin_country'], 'FR');
      expect(sent.query['destination_country'], 'DZ');
    });

    for (final brightness in Brightness.values) {
      testWidgets('a selected ChoiceChip is filled in $brightness', (
        tester,
      ) async {
        await _pumpChoiceChips(tester, brightness: brightness);
        final c = brightness == Brightness.dark
            ? AppColorScheme.dark
            : AppColorScheme.light;

        expect(_choiceChipFill(tester, 'Chosen'), c.choice);
        expect(
          _labelColor(tester, find.widgetWithText(ChoiceChip, 'Chosen')),
          c.onBrand,
        );
        expect(_choiceChipFill(tester, 'Plain'), c.surface);
        expect(
          _labelColor(tester, find.widgetWithText(ChoiceChip, 'Plain')),
          c.textPrimary,
        );
        expect(_choiceChipFill(tester, 'Off'), c.neutralSoft);
        expect(
          _labelColor(tester, find.widgetWithText(ChoiceChip, 'Off')),
          c.textTertiary,
        );
      });
    }
  });

  group('the rows of a list', () {
    for (final (device, locale) in [
      (_tall, const Locale('en')),
      (_narrow, const Locale('fr')),
      (_narrow, const Locale('ar')),
    ]) {
      testWidgets('run from gutter to gutter, ${device.name}, '
          '${locale.languageCode}', (tester) async {
        await _pumpBrowse(
          tester,
          _backendWithTrips(),
          device: device,
          locale: locale,
        );

        final rows = find.byType(TripListingCard);
        expect(rows, findsNWidgets(3));
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 3; i++) {
          final row = tester.getRect(rows.at(i));
          expect(row.left, AppSpace.gutter);
          expect(row.right, device.size.width - AppSpace.gutter);
          if (i > 0) {
            expect(row.top, greaterThan(tester.getRect(rows.at(i - 1)).bottom));
          }
        }
      });
    }

    testWidgets('read from the right in Arabic', (tester) async {
      await _pumpBrowse(
        tester,
        _backendWithTrips(),
        locale: const Locale('ar'),
      );

      final row = find.byType(TripListingCard).first;
      expect(
        tester
            .getCenter(find.descendant(of: row, matching: find.text('Nadia')))
            .dx,
        lessThan(
          tester
              .getCenter(
                find.descendant(of: row, matching: find.byType(AppAvatar)),
              )
              .dx,
        ),
        reason: 'the traveler comes first, on the reading side',
      );
    });
  });

  group('compact Home', () {
    testWidgets(
      'a member with nothing sees the two actions and the way to look',
      (tester) async {
        await _pumpMemberHome(tester, discoveryBackend());

        expect(find.text('Send a parcel'), findsOneWidget);
        expect(find.text("I'm traveling"), findsOneWidget);
        expect(find.text('How Wassla works'), findsOneWidget);
        expect(find.text('Find travelers'), findsOneWidget);
        expect(find.text('Find parcels'), findsOneWidget);
        expect(find.text('Needs your attention'), findsNothing);
        expect(find.text('In progress'), findsNothing);
      },
    );

    testWidgets('items posted, nothing matching: the plain rows', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/matches', (r) {
          return FakeResponse(200, {
            'state': r.query['role'] == 'traveler' ? 'no_active_items' : 'none',
            'groups': const <Object>[],
          });
        });
      await _pumpMemberHome(tester, backend);

      expect(find.text('See who is leaving soon'), findsOneWidget);
      expect(find.text('See what you could carry'), findsOneWidget);
      expect(find.text('Some fit your parcel'), findsNothing);
      expect(find.text('Some fit your trip'), findsNothing);
      expect(find.text('Send a parcel'), findsOneWidget);
    });

    testWidgets('both actions stay available, with no role switch', (
      tester,
    ) async {
      await _pumpMemberHome(tester, discoveryBackend());

      expect(find.text('Send a parcel'), findsOneWidget);
      expect(find.text("I'm traveling"), findsOneWidget);
      expect(find.text('Sending'), findsNothing);
      expect(find.text('Traveling'), findsNothing);
    });

    testWidgets('a parcel on its way is on top, before its hours are known', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [
            {
              ...dealFixture(id: 7, status: 'in_transit'),
              'activity_state': 'active',
            },
          ]),
        );
      await _pumpMemberHome(tester, backend);

      expect(find.text('Your parcel is on its way'), findsOneWidget);
      expect(find.text('In progress'), findsNothing);
      expect(find.byType(EarthEdge), findsNothing);
    });
  });
}
