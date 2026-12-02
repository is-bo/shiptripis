/// UI series: Home's selected states, its edge-to-edge rows and its compact
/// sections.
///
/// The colours are read off what is rendered — the chip's own fill and the
/// label and arrow actually painted on it — not off the widget arguments, so a
/// parent style that overrides a child still fails here. The carousel checks
/// are geometric: where the first card starts, where the last one ends once
/// scrolled, and that nothing overflows at the narrowest width or in Arabic.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/layout/app_scaffold.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/features/common/delivery_card.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';
import 'package:shiptrip/features/home/home_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

/// Tall enough that every Home section is built, so a test is about what a
/// section shows and not about how far down it is.
const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

Future<void> _pumpHome(
  WidgetTester tester,
  FakeBackend backend, {
  RoleContext role = RoleContext.sender,
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
}) => pumpDiscovery(
  tester,
  const HomeScreen(),
  backend,
  role: role,
  locale: locale,
  device: device,
);

/// Home as an account-less visitor sees it: the same fake server, no member.
Future<void> _pumpGuestHome(WidgetTester tester, FakeBackend backend) async {
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(FakeTokenStore()),
      sessionCoreProvider.overrideWithValue(coreFor(backend, signedIn: false)),
      fakeApiClient(backend),
    ],
  );
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    const HomeScreen(),
    container: container,
    device: _tall,
    routed: true,
    extraRoutes: discoveryMarkers(),
  );
  await tester.pumpAndSettle();
}

AppColorScheme _colors(WidgetTester tester) =>
    AppTheme.of(tester.element(find.byType(HomeScreen))).colors;

/// A corridor chip by its spoken label, optionally in one selection state.
Finder _chip(String label, {bool? selected}) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      w.properties.label == label &&
      (selected == null || w.properties.selected == selected),
  description: 'corridor chip "$label"',
);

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
      await _pumpHome(tester, discoveryBackend());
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
      await _pumpHome(tester, backend);

      await tester.tap(_chip('From France to Algeria'));
      await tester.pumpAndSettle();

      expect(_chip('From France to Algeria', selected: true), findsOneWidget);
      expect(_chip('All routes', selected: false), findsOneWidget);
      final sent = backend.lastTo('GET', '/api/discovery/trips')!;
      expect(sent.query['origin_country'], 'FR');
      expect(sent.query['destination_country'], 'DZ');
    });

    for (final brightness in Brightness.values) {
      testWidgets('a selected ChoiceChip is the brand fill in $brightness', (
        tester,
      ) async {
        await _pumpChoiceChips(tester, brightness: brightness);
        final c = brightness == Brightness.dark
            ? AppColorScheme.dark
            : AppColorScheme.light;

        expect(_choiceChipFill(tester, 'Chosen'), c.brand);
        expect(
          _labelColor(tester, find.widgetWithText(ChoiceChip, 'Chosen')),
          c.onBrand,
        );
        expect(_choiceChipFill(tester, 'Plain'), c.surfaceSunken);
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

  group('horizontal listings', () {
    testWidgets('run as a carousel, the first card at the gutter', (
      tester,
    ) async {
      await _pumpHome(tester, _backendWithTrips());

      final cards = find.byType(TripListingCard);
      expect(cards, findsNWidgets(3));
      expect(tester.getTopLeft(cards.first).dx, AppSpace.gutter);
      expect(
        tester.getTopLeft(cards.at(1)).dy,
        tester.getTopLeft(cards.first).dy,
        reason: 'one row, not a vertical list',
      );
      expect(
        tester.getTopLeft(cards.at(1)).dx,
        greaterThan(tester.getTopLeft(cards.first).dx),
      );

      await tester.drag(find.byType(HorizontalCards), const Offset(-2000, 0));
      await tester.pumpAndSettle();

      expect(
        tester.getTopRight(cards.last).dx,
        moreOrLessEquals(_tall.size.width - AppSpace.gutter, epsilon: 0.5),
        reason: 'the last card scrolls fully into view with the gutter after',
      );
    });

    for (final device in [
      const DeviceProfile(name: '320', size: Size(320, 3000)),
      _tall,
    ]) {
      testWidgets('no overflow on ${device.name} px', (tester) async {
        await _pumpHome(tester, _backendWithTrips(), device: device);

        expect(find.byType(TripListingCard), findsNWidgets(3));
        expect(tester.takeException(), isNull);
        expect(
          tester.getTopLeft(find.byType(TripListingCard).first).dx,
          AppSpace.gutter,
        );
      });
    }

    testWidgets('in Arabic the carousel starts at the right gutter', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/trips',
          discoveryPage([
            tripCardFixture(11, name: 'نادية'),
            tripCardFixture(12, name: 'لينا'),
            tripCardFixture(13, name: 'سمير'),
          ]),
        );
      await _pumpHome(tester, backend, locale: const Locale('ar'));

      final cards = find.byType(TripListingCard);
      expect(cards, findsNWidgets(3));
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopRight(cards.first).dx,
        _tall.size.width - AppSpace.gutter,
        reason: 'the first card starts at the reading-side gutter',
      );

      await tester.drag(find.byType(HorizontalCards), const Offset(2000, 0));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(cards.last).dx,
        moreOrLessEquals(AppSpace.gutter, epsilon: 0.5),
      );
    });
  });

  group('compact Home', () {
    testWidgets('no deliveries: one "Send a parcel", in the footer', (
      tester,
    ) async {
      await _pumpHome(tester, discoveryBackend());

      expect(find.text('No active deliveries'), findsOneWidget);
      expect(find.text('Send a parcel'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppFooterBar),
          matching: find.text('Send a parcel'),
        ),
        findsOneWidget,
        reason: 'the footer is the one primary action',
      );
      expect(find.text('Nothing listed yet'), findsOneWidget);
    });

    testWidgets('nothing posted hides Matches entirely', (tester) async {
      await _pumpHome(tester, discoveryBackend());

      expect(find.text('Matches for you'), findsNothing);
      expect(find.text('No matches yet'), findsNothing);
    });

    testWidgets('items posted, nothing matching: a compact waiting row', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/matches',
          const FakeResponse(200, {'state': 'none', 'groups': <Object>[]}),
        );
      await _pumpHome(tester, backend);

      expect(find.text('Matches for you'), findsOneWidget);
      expect(
        find.textContaining('No traveler fits your open parcels yet'),
        findsOneWidget,
      );
      expect(find.text('No matches yet'), findsNothing);
      expect(find.text('Send a parcel'), findsOneWidget);
    });

    testWidgets('the traveler side still offers one "Add a journey"', (
      tester,
    ) async {
      await _pumpHome(tester, discoveryBackend(), role: RoleContext.traveler);

      expect(find.text('No active deliveries'), findsOneWidget);
      expect(find.text('Add a journey'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppFooterBar),
          matching: find.text('Add a journey'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('an active delivery still shows', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [
            {...dealFixture(id: 7), 'activity_state': 'active'},
          ]),
        );
      await _pumpHome(tester, backend);

      expect(find.byType(DeliveryCard), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
    });

    testWidgets('a guest still sees the listings and the post button', (
      tester,
    ) async {
      await _pumpGuestHome(tester, _backendWithTrips());

      expect(find.text('Trips leaving soon'), findsOneWidget);
      expect(find.text('Nadia'), findsOneWidget);
      expect(find.text('Send a parcel'), findsOneWidget);
      expect(find.text('How Wassla works'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
