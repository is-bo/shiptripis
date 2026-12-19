/// Route-alert setup suggestions on the real Browse searches: when the prompt
/// appears, which watch and cities it carries into the editable form, what a
/// manual create posts, and what a guest, a partial filter, a covering alert
/// or an unreadable alerts list keeps it from doing.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/public_discovery.dart';
import 'package:shiptrip/features/discovery/alerts_screen.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/parcel_catalogue_fixture.dart';

final _now = DateTime.utc(2026, 12, 19, 10);

List<CanonicalPlace> _places([List<CanonicalPlace>? more]) => [
  cityPlace(1, 'Paris', 'FR'),
  cityPlace(2, 'Algiers', 'DZ'),
  ...?more,
];

/// Picks Paris then Algiers through the real filter pills and place picker.
Future<void> _pickRoute(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('From'));
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel('To'));
  await tester.pumpAndSettle();
}

AlertWatch _watch(WidgetTester tester) => tester
    .widget<AppSegmentedChoice<AlertWatch>>(
      find.byType(AppSegmentedChoice<AlertWatch>),
    )
    .selected!;

List<String?> _fields(WidgetTester tester) => [
  for (final field in tester.widgetList<AppSelectField>(
    find.byType(AppSelectField),
  ))
    field.value,
];

bool _hasWrite(FakeBackend backend) =>
    backend.requests.any((r) => r.method != 'GET');

void _expectNoPrivateReads(FakeBackend backend) {
  expect(backend.to('GET', '/api/discovery/alerts'), isEmpty);
  expect(backend.to('GET', '/api/journeys'), isEmpty);
  expect(_hasWrite(backend), isFalse);
}

Future<void> _pumpGuest(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend,
  List<CanonicalPlace> places,
) async {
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
    screen,
    container: container,
    routed: true,
    extraRoutes: [...discoveryMarkers(), stubPlacePicker(places)],
  );
  await tester.pumpAndSettle();
}

/// The member session a test moves by hand while the screen stays mounted,
/// as another sign-in replacing the first would.
final _sessionSlotProvider = NotifierProvider<_SessionSlot, AccountSession?>(
  _SessionSlot.new,
);

class _SessionSlot extends Notifier<AccountSession?> {
  @override
  AccountSession? build() => (accountId: 42, sid: 'sid-a');

  void switchTo(AccountSession next) => state = next;
}

/// Pumps [screen] with the session read from [_sessionSlotProvider].
Future<ProviderContainer> _pumpWithSession(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  List<RouteBase> extraRoutes = const [],
}) async {
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(FakeTokenStore()),
      sessionCoreProvider.overrideWithValue(backend.session),
      accountSessionProvider.overrideWith(
        (ref) => ref.watch(_sessionSlotProvider),
      ),
      fakeApiClient(backend),
    ],
  );
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    screen,
    container: container,
    routed: true,
    extraRoutes: [...discoveryMarkers(), ...extraRoutes],
  );
  await tester.pumpAndSettle();
  return container;
}

/// A place picker that answers with [places] only once [gate] completes, so a
/// test can change the session while the picker is open.
GoRoute _gatedPlacePicker(List<CanonicalPlace> places, Completer<void> gate) =>
    GoRoute(
      path: '/location/pick',
      name: Routes.locationPicker,
      builder: (_, _) => _GatedPicker(places: places, gate: gate.future),
    );

class _GatedPicker extends StatefulWidget {
  const _GatedPicker({required this.places, required this.gate});

  final List<CanonicalPlace> places;
  final Future<void> gate;

  @override
  State<_GatedPicker> createState() => _GatedPickerState();
}

class _GatedPickerState extends State<_GatedPicker> {
  @override
  void initState() {
    super.initState();
    widget.gate.then((_) {
      if (mounted) context.pop(widget.places.removeAt(0));
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

void main() {
  testWidgets('trips search with no results shows the prompt; its form is '
      'prefilled, editable, and posts only on create', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'POST',
        '/api/discovery/alerts',
        FakeResponse(201, alertFixture(9, watches: 'requests', from: 'Lyon')),
      );
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [
        stubPlacePicker(_places([cityPlace(7, 'Lyon', 'FR')])),
      ],
    );

    await _pickRoute(tester);

    final search = backend.lastTo('GET', '/api/discovery/trips')!;
    expect(search.query['origin_place_id'], 1);
    expect(search.query['destination_place_id'], 2);
    expect(find.text('No results'), findsOneWidget);
    expect(find.text('Watch this route?'), findsOneWidget);
    expect(
      find.text(
        'Get an alert when someone posts a new trip between these cities, '
        'on any date.',
      ),
      findsOneWidget,
    );
    expect(_hasWrite(backend), isFalse);

    await tester.tap(find.text('Set up an alert'));
    await tester.pumpAndSettle();

    expect(find.text('New route alert'), findsOneWidget);
    expect(_watch(tester), AlertWatch.trips);
    expect(_fields(tester), ['Paris', 'Algiers']);
    expect(
      _hasWrite(backend),
      isFalse,
      reason: 'opening the form sends nothing',
    );

    // Both the cities and the purpose stay editable before anything is sent.
    await tester.tap(find.byType(AppSelectField).first);
    await tester.pumpAndSettle();
    expect(_fields(tester), ['Lyon', 'Algiers']);

    await tester.tap(find.text('New parcels'));
    await tester.pumpAndSettle();
    expect(_watch(tester), AlertWatch.requests);
    expect(
      _hasWrite(backend),
      isFalse,
      reason: 'editing the form sends nothing',
    );

    await tester.tap(find.text('Create alert'));
    await tester.pumpAndSettle();

    expect(backend.to('POST', '/api/discovery/alerts'), hasLength(1));
    expect(backend.lastTo('POST', '/api/discovery/alerts')!.body, {
      'watches': 'requests',
      'origin_place_id': 7,
      'destination_place_id': 2,
    });
    expect(find.text('New route alert'), findsNothing);
  });

  testWidgets('requests search with results shows the prompt and its form '
      'posts the prefilled parcels watch', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/parcels/categories',
        FakeResponse(200, testParcelCategories),
      )
      ..on(
        'GET',
        '/api/discovery/requests',
        discoveryPage([requestCardFixture(31, title: 'Passport photos')]),
      )
      ..on(
        'POST',
        '/api/discovery/alerts',
        FakeResponse(201, alertFixture(9, watches: 'requests')),
      );
    await pumpDiscovery(
      tester,
      const BrowseRequestsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await _pickRoute(tester);

    final search = backend.lastTo('GET', '/api/discovery/requests')!;
    expect(search.query['origin_place_id'], 1);
    expect(search.query['destination_place_id'], 2);
    expect(find.text('Passport photos'), findsOneWidget);
    expect(find.text('Watch this route?'), findsOneWidget);
    expect(
      find.text(
        'Get an alert for new parcels between these cities, on any date.',
      ),
      findsOneWidget,
    );
    expect(_hasWrite(backend), isFalse);

    await tester.tap(find.text('Set up an alert'));
    await tester.pumpAndSettle();

    expect(_watch(tester), AlertWatch.requests);
    expect(_fields(tester), ['Paris', 'Algiers']);
    expect(_hasWrite(backend), isFalse);

    await tester.tap(find.text('Create alert'));
    await tester.pumpAndSettle();

    expect(backend.to('POST', '/api/discovery/alerts'), hasLength(1));
    expect(backend.lastTo('POST', '/api/discovery/alerts')!.body, {
      'watches': 'requests',
      'origin_place_id': 1,
      'destination_place_id': 2,
    });
    expect(find.text('New route alert'), findsNothing);
  });

  testWidgets('a category-filtered parcels search shows no route alert '
      'suggestion and reads no alerts', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/parcels/categories',
        FakeResponse(200, testParcelCategories),
      )
      ..on(
        'GET',
        '/api/discovery/requests',
        discoveryPage([requestCardFixture(31, title: 'Passport photos')]),
      );
    await pumpDiscovery(
      tester,
      const BrowseRequestsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await tester.tap(
      find.descendant(
        of: find.byType(RequestCategoryChips),
        matching: find.text('Documents'),
      ),
    );
    await tester.pumpAndSettle();
    await _pickRoute(tester);

    final search = backend.lastTo('GET', '/api/discovery/requests')!;
    expect(search.query['origin_place_id'], 1);
    expect(search.query['destination_place_id'], 2);
    expect(search.query['category'], 'documents');
    expect(find.text('Watch this route?'), findsNothing);
    expect(find.text('Set up an alert'), findsNothing);
    expect(backend.to('GET', '/api/discovery/alerts'), isEmpty);
  });

  for (final (screenName, requestScreen, alertWatches, shown)
      in <(String, bool, String, bool)>[
        ('trips', false, 'trips', false),
        ('trips', false, 'requests', true),
        ('requests', true, 'requests', false),
        ('requests', true, 'trips', true),
      ]) {
    testWidgets('$screenName search against a $alertWatches alert: prompt '
        '${shown ? 'shown' : 'hidden'}', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/alerts',
          FakeResponse(200, {
            'results': [alertFixture(4, watches: alertWatches)],
          }),
        );
      await pumpDiscovery(
        tester,
        requestScreen
            ? const BrowseRequestsScreen()
            : const BrowseTripsScreen(),
        backend,
        now: () => _now,
        extraRoutes: [stubPlacePicker(_places())],
      );

      await _pickRoute(tester);

      expect(
        find.text('Watch this route?'),
        shown ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('an alert that follows a person does not cover the route', (
    tester,
  ) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/discovery/alerts',
        FakeResponse(200, {
          'results': [
            alertFixture(4, subject: {'id': 'p-9', 'display_name': 'Samira'}),
          ],
        }),
      );
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await _pickRoute(tester);

    expect(find.text('Watch this route?'), findsOneWidget);
    expect(find.text('Set up an alert'), findsOneWidget);
  });

  testWidgets('an unreadable alerts list suppresses the prompt', (
    tester,
  ) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/discovery/alerts',
        const FakeResponse(500, {'detail': 'boom'}),
      );
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await _pickRoute(tester);

    expect(find.text('Watch this route?'), findsNothing);
    expect(
      find.text('No results'),
      findsOneWidget,
      reason: 'the list still works',
    );
  });

  testWidgets('dismissing hides the prompt and spends the account claim', (
    tester,
  ) async {
    final backend = discoveryBackend();
    final container = await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await _pickRoute(tester);
    expect(find.text('Watch this route?'), findsOneWidget);

    await tester.tap(find.byTooltip('Not now'));
    await tester.pumpAndSettle();

    expect(find.text('Watch this route?'), findsNothing);
    expect(find.text('Set up an alert'), findsNothing);
    final tokens = container.read(tokenStoreProvider);
    expect(
      await tokens.claimSetupPrompt(42, _now.add(const Duration(days: 13))),
      isFalse,
    );
    expect(
      await tokens.claimSetupPrompt(42, _now.add(const Duration(days: 14))),
      isTrue,
    );
  });

  for (final (name, screen) in <(String, Widget)>[
    ('trips', const BrowseTripsScreen()),
    ('requests', const BrowseRequestsScreen()),
  ]) {
    testWidgets('a guest searching $name gets no prompt and makes no private '
        'read', (tester) async {
      final backend = discoveryBackend();
      await _pumpGuest(tester, screen, backend, _places());

      await _pickRoute(tester);

      expect(find.text('Watch this route?'), findsNothing);
      _expectNoPrivateReads(backend);
      final path = screen is BrowseTripsScreen
          ? '/api/discovery/trips'
          : '/api/discovery/requests';
      final search = backend.lastTo('GET', path)!;
      expect(search.query['origin_place_id'], 1);
      expect(search.query['destination_place_id'], 2);
    });

    testWidgets('$name search with only one city picked shows no prompt and '
        'reads nothing private', (tester) async {
      final backend = discoveryBackend();
      await pumpDiscovery(
        tester,
        screen,
        backend,
        now: () => _now,
        extraRoutes: [
          stubPlacePicker([cityPlace(1, 'Paris', 'FR')]),
        ],
      );

      await tester.tap(find.bySemanticsLabel('From'));
      await tester.pumpAndSettle();

      expect(find.text('Watch this route?'), findsNothing);
      _expectNoPrivateReads(backend);
    });

    testWidgets('$name search on a country corridor shows no prompt and reads '
        'nothing private', (tester) async {
      final backend = discoveryBackend();
      await pumpDiscovery(
        tester,
        screen is BrowseTripsScreen
            ? const BrowseTripsScreen(corridor: Corridor('FR', 'DZ'))
            : const BrowseRequestsScreen(corridor: Corridor('FR', 'DZ')),
        backend,
        now: () => _now,
      );

      expect(find.text('Watch this route?'), findsNothing);
      _expectNoPrivateReads(backend);
    });
  }

  testWidgets('a session switch hides the open alert form with its picked '
      'places and create button, and sends nothing', (tester) async {
    final backend = discoveryBackend();
    final container = await _pumpWithSession(
      tester,
      const AlertsScreen(),
      backend,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await tester.tap(find.text('Add alert'));
    await tester.pumpAndSettle();
    expect(find.text('New route alert'), findsOneWidget);

    await tester.tap(find.byType(AppSelectField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppSelectField).last);
    await tester.pumpAndSettle();
    expect(_fields(tester), ['Paris', 'Algiers']);
    expect(find.text('Create alert'), findsOneWidget);

    container.read(_sessionSlotProvider.notifier).switchTo((
      accountId: 42,
      sid: 'sid-b',
    ));
    await tester.pumpAndSettle();

    expect(find.text('New route alert'), findsNothing);
    expect(find.text('Paris'), findsNothing);
    expect(find.byType(AppSelectField), findsNothing);
    expect(find.text('Create alert'), findsNothing);
    expect(_hasWrite(backend), isFalse);
  });

  testWidgets('a session switch while the city picker is open drops the '
      'picked city and the form stays gone', (tester) async {
    final backend = discoveryBackend();
    final gate = Completer<void>();
    final container = await _pumpWithSession(
      tester,
      const AlertsScreen(),
      backend,
      extraRoutes: [_gatedPlacePicker(_places(), gate)],
    );

    await tester.tap(find.text('Add alert'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppSelectField).first);
    await tester.pumpAndSettle();

    container.read(_sessionSlotProvider.notifier).switchTo((
      accountId: 42,
      sid: 'sid-b',
    ));
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('New route alert'), findsNothing);
    expect(find.text('Paris'), findsNothing);
    expect(find.byType(AppSelectField), findsNothing);
    expect(find.text('Create alert'), findsNothing);
    expect(_hasWrite(backend), isFalse);
  });

  testWidgets('a session switch while create is in flight keeps the sheet '
      'from popping for the new account', (tester) async {
    final gate = Completer<FakeResponse>();
    final backend = discoveryBackend()
      ..handle('POST', '/api/discovery/alerts', (_) => gate.future);
    final container = await _pumpWithSession(
      tester,
      const AlertsScreen(),
      backend,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await tester.tap(find.text('Add alert'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppSelectField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppSelectField).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create alert'));
    for (
      var i = 0;
      i < 20 && backend.to('POST', '/api/discovery/alerts').isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(backend.to('POST', '/api/discovery/alerts'), hasLength(1));

    container.read(_sessionSlotProvider.notifier).switchTo((
      accountId: 42,
      sid: 'sid-b',
    ));
    await tester.pumpAndSettle();
    gate.complete(FakeResponse(201, alertFixture(9)));
    await tester.pumpAndSettle();

    expect(find.text('New route alert'), findsNothing);
    expect(find.text('Create alert'), findsNothing);
    expect(
      find.byType(BottomSheet),
      findsOneWidget,
      reason: 'the sheet was not popped for the new session',
    );
    expect(backend.to('POST', '/api/discovery/alerts'), hasLength(1));
  });
}
