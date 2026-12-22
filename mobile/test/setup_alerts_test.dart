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
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/canonical_place.dart';
import 'package:shiptrip/domain/delivery_request.dart';
import 'package:shiptrip/domain/journey.dart';
import 'package:shiptrip/domain/public_discovery.dart';
import 'package:shiptrip/features/discovery/alerts_screen.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';
import 'package:shiptrip/features/home/setup_prompt.dart';

import 'support/browse.dart';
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
  if (find.bySemanticsLabel('From').evaluate().isEmpty) {
    await openBrowseFilters(tester);
  }
  await tester.tap(find.bySemanticsLabel('From'));
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel('To'));
  await tester.pumpAndSettle();
}

/// A trip and a parcel posted on whatever route is searched.
void _postListings(FakeBackend backend) => backend
  ..on(
    'GET',
    '/api/discovery/trips',
    discoveryPage([tripCardFixture(11, name: 'Nadia')]),
  )
  ..on(
    'GET',
    '/api/discovery/requests',
    discoveryPage([requestCardFixture(31, title: 'Passport photos')]),
  );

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

/// A catalogue city as the domain models decode it.
Map<String, dynamic> _locality(int id, String name, [String country = 'FR']) =>
    {
      'id': id,
      'country_code': country,
      'place_type': 'locality',
      'name': name,
      'matching_locality_id': id,
      'matching_locality_name': name,
      'available_for_matching': true,
    };

/// An airport standing for the city the catalogue resolves it to.
Map<String, dynamic> _airport({int? cityId = 1, String? cityName = 'Paris'}) =>
    {
      'id': 11,
      'country_code': 'FR',
      'place_type': 'airport',
      'name': 'Paris CDG',
      'matching_locality_id': cityId,
      'matching_locality_name': cityName,
      'available_for_matching': true,
    };

Journey _journey({
  int travelerId = 42,
  String status = 'active',
  Map<String, dynamic>? start,
  Map<String, dynamic>? destination,
  List<Map<String, dynamic>> routes = const [],
}) => Journey.fromJson({
  'id': 7,
  'traveler_id': travelerId,
  'status': status,
  'start_place': start ?? _locality(1, 'Paris'),
  'destination_place': destination ?? _locality(2, 'Algiers', 'DZ'),
  'legs': [<String, dynamic>{}],
  'routes': routes,
});

DeliveryRequest _request({
  int senderId = 42,
  String status = 'open',
  int? targetTravelerId,
  Map<String, dynamic>? pickup,
  Map<String, dynamic>? delivery,
}) => DeliveryRequest.fromJson({
  'id': 8,
  'sender_id': senderId,
  'status': status,
  'target_traveler_id': targetTravelerId,
  'pickup_place': pickup ?? _locality(1, 'Paris'),
  'delivery_place': delivery ?? _locality(2, 'Algiers', 'DZ'),
  'deadline_passed': false,
});

Future<FakeBackend> _pumpPublishedPrompt(
  WidgetTester tester,
  Widget prompt, {
  FakeBackend? backend,
}) async {
  final server = backend ?? discoveryBackend();
  await pumpDiscovery(tester, Scaffold(body: prompt), server, now: () => _now);
  // The public preview resolves first and schedules the async alerts read.
  await tester.pump();
  await tester.pumpAndSettle();
  return server;
}

void main() {
  testWidgets('trips search with no results offers to tell; its form is '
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
    expect(find.text('No trips here yet'), findsOneWidget);
    expect(
      find.text('We can tell you when someone posts one.'),
      findsOneWidget,
    );
    expect(_hasWrite(backend), isFalse);

    await tester.tap(find.text('Tell me'));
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
    expect(find.text('Route alert saved'), findsOneWidget);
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
    expect(find.text('Route alert saved'), findsOneWidget);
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

    await openBrowseFilters(tester);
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

    // Nor when nothing of that kind is posted there.
    backend.on('GET', '/api/discovery/requests', discoveryPage(const []));
    await tester.fling(
      find.text('Passport photos'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('No parcels here yet'), findsOneWidget);
    expect(find.text('Tell me'), findsNothing);
    expect(backend.to('GET', '/api/discovery/alerts'), isEmpty);
  });

  for (final (screenName, requestScreen, alertWatches, shown)
      in <(String, bool, String, bool)>[
        ('trips', false, 'trips', false),
        ('trips', false, 'requests', true),
        ('requests', true, 'requests', false),
        ('requests', true, 'trips', true),
      ]) {
    for (final posted in [true, false]) {
      testWidgets('$screenName search ${posted ? '' : 'with no results '}'
          'against a $alertWatches alert: prompt '
          '${shown ? 'shown' : 'hidden'}', (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/discovery/alerts',
            FakeResponse(200, {
              'results': [alertFixture(4, watches: alertWatches)],
            }),
          );
        if (posted) _postListings(backend);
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
          find.text(posted ? 'Watch this route?' : 'Tell me'),
          shown ? findsOneWidget : findsNothing,
        );
        if (!posted) {
          expect(
            find.text(
              shown
                  ? 'We can tell you when someone posts one.'
                  : 'We’ll tell you when someone posts one.',
            ),
            findsOneWidget,
          );
        }
      });
    }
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
    _postListings(backend);
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await _pickRoute(tester);

    expect(find.text('Watch this route?'), findsOneWidget);
    expect(
      find.text(
        'Get an alert when someone posts a new trip between these cities, '
        'on any date.',
      ),
      findsOneWidget,
    );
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
    expect(find.text('Tell me'), findsNothing);
    expect(
      find.text('No trips here yet'),
      findsOneWidget,
      reason: 'the list still works',
    );
  });

  testWidgets('dismissing hides the prompt and spends the account claim', (
    tester,
  ) async {
    final backend = discoveryBackend();
    _postListings(backend);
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

      await openBrowseFilters(tester);
      await tester.tap(find.bySemanticsLabel('From'));
      await tester.pumpAndSettle();

      expect(find.text('Watch this route?'), findsNothing);
      expect(find.text('Tell me'), findsNothing);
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

  testWidgets('a published journey prompts a requests alert, maps an airport '
      'to its city, and posts once on create', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'POST',
        '/api/discovery/alerts',
        FakeResponse(201, alertFixture(9, watches: 'requests')),
      );
    await _pumpPublishedPrompt(
      tester,
      PublishedRoutePrompt.journey(journey: _journey(start: _airport())),
      backend: backend,
    );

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

    expect(find.text('New route alert'), findsOneWidget);
    expect(_watch(tester), AlertWatch.requests);
    expect(_fields(tester), [
      'Paris',
      'Algiers',
    ], reason: 'the airport stands for the city the catalogue resolves it to');
    expect(
      _hasWrite(backend),
      isFalse,
      reason: 'opening the form sends nothing',
    );

    await tester.tap(find.text('Create alert'));
    await tester.pumpAndSettle();

    expect(backend.to('POST', '/api/discovery/alerts'), hasLength(1));
    expect(backend.lastTo('POST', '/api/discovery/alerts')!.body, {
      'watches': 'requests',
      'origin_place_id': 1,
      'destination_place_id': 2,
    });
    expect(find.text('Route alert saved'), findsOneWidget);
  });

  testWidgets('a published parcel prompts a trips alert and posts once on '
      'create', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'POST',
        '/api/discovery/alerts',
        FakeResponse(201, alertFixture(9, watches: 'trips')),
      );
    await _pumpPublishedPrompt(
      tester,
      PublishedRoutePrompt.parcel(request: _request()),
      backend: backend,
    );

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

    await tester.tap(find.text('Create alert'));
    await tester.pumpAndSettle();

    expect(backend.to('POST', '/api/discovery/alerts'), hasLength(1));
    expect(backend.lastTo('POST', '/api/discovery/alerts')!.body, {
      'watches': 'trips',
      'origin_place_id': 1,
      'destination_place_id': 2,
    });
    expect(find.text('Route alert saved'), findsOneWidget);
  });

  for (final (name, build) in <(String, Widget Function())>[
    ('journey', () => PublishedRoutePrompt.journey(journey: _journey())),
    ('parcel', () => PublishedRoutePrompt.parcel(request: _request())),
  ]) {
    testWidgets('dismissing the published $name prompt hides it and sends '
        'nothing', (tester) async {
      final backend = discoveryBackend();
      await _pumpPublishedPrompt(tester, build(), backend: backend);

      expect(find.text('Watch this route?'), findsOneWidget);
      await tester.tap(find.byTooltip('Not now'));
      await tester.pumpAndSettle();

      expect(find.text('Watch this route?'), findsNothing);
      expect(find.text('Set up an alert'), findsNothing);
      expect(_hasWrite(backend), isFalse);
    });
  }

  void tenAlertsIncludingPerson(
    FakeBackend backend, {
    required String routeWatches,
    required String personWatches,
  }) => backend.on(
    'GET',
    '/api/discovery/alerts',
    FakeResponse(200, {
      'results': [
        for (var i = 1; i <= 9; i++) alertFixture(i, watches: routeWatches),
        alertFixture(
          10,
          watches: personWatches,
          subject: {'id': 'p-9', 'display_name': 'Samira'},
        ),
      ],
    }),
  );

  for (final (name, build, stage)
      in <(String, Widget Function(), void Function(FakeBackend)?)>[
        (
          'a journey owned by someone else',
          () => PublishedRoutePrompt.journey(journey: _journey(travelerId: 7)),
          null,
        ),
        (
          'a journey that is not active',
          () => PublishedRoutePrompt.journey(
            journey: _journey(status: 'pending_verification'),
          ),
          null,
        ),
        (
          'a journey whose full route is excluded',
          () => PublishedRoutePrompt.journey(
            journey: _journey(
              routes: [
                {'pickup': 0, 'dropoff': 1, 'enabled': false},
              ],
            ),
          ),
          null,
        ),
        (
          'a journey starting at an airport with no matching city',
          () => PublishedRoutePrompt.journey(
            journey: _journey(start: _airport(cityId: null)),
          ),
          null,
        ),
        (
          'a journey while parcel listings are disabled',
          () => PublishedRoutePrompt.journey(journey: _journey()),
          (b) => b.on(
            'GET',
            '/api/discovery/requests',
            const FakeResponse(200, {'state': 'disabled', 'results': []}),
          ),
        ),
        (
          'a journey when parcel listings fail',
          () => PublishedRoutePrompt.journey(journey: _journey()),
          (b) => b.on(
            'GET',
            '/api/discovery/requests',
            const FakeResponse(500, {'detail': 'boom'}),
          ),
        ),
        (
          'a journey when ten alerts exist including a person',
          () => PublishedRoutePrompt.journey(journey: _journey()),
          (b) => tenAlertsIncludingPerson(
            b,
            routeWatches: 'trips',
            personWatches: 'requests',
          ),
        ),
        (
          'a targeted parcel',
          () => PublishedRoutePrompt.parcel(
            request: _request(targetTravelerId: 9),
          ),
          null,
        ),
        (
          'a parcel owned by someone else',
          () => PublishedRoutePrompt.parcel(request: _request(senderId: 7)),
          null,
        ),
        (
          'a parcel that is not open',
          () => PublishedRoutePrompt.parcel(
            request: _request(status: 'pending_approval'),
          ),
          null,
        ),
        (
          'a parcel starting at an airport with no matching city',
          () => PublishedRoutePrompt.parcel(
            request: _request(pickup: _airport(cityId: null)),
          ),
          null,
        ),
        (
          'a parcel while trip listings are disabled',
          () => PublishedRoutePrompt.parcel(request: _request()),
          (b) => b.on(
            'GET',
            '/api/discovery/trips',
            const FakeResponse(200, {'state': 'disabled', 'results': []}),
          ),
        ),
        (
          'a parcel when trip listings fail',
          () => PublishedRoutePrompt.parcel(request: _request()),
          (b) => b.on(
            'GET',
            '/api/discovery/trips',
            const FakeResponse(500, {'detail': 'boom'}),
          ),
        ),
        (
          'a parcel when ten alerts exist including a person',
          () => PublishedRoutePrompt.parcel(request: _request()),
          (b) => tenAlertsIncludingPerson(
            b,
            routeWatches: 'requests',
            personWatches: 'trips',
          ),
        ),
      ]) {
    testWidgets('no published route prompt for $name', (tester) async {
      final backend = discoveryBackend();
      stage?.call(backend);
      await _pumpPublishedPrompt(tester, build(), backend: backend);

      expect(find.text('Watch this route?'), findsNothing);
      expect(find.text('Set up an alert'), findsNothing);
      expect(_hasWrite(backend), isFalse);
    });
  }

  testWidgets('a search while the tier is switched off offers no alert prompt '
      'and sends nothing', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/discovery/trips',
        const FakeResponse(200, {'state': 'disabled', 'results': <Object>[]}),
      );
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await _pickRoute(tester);

    final search = backend.lastTo('GET', '/api/discovery/trips')!;
    expect(search.query['origin_place_id'], 1);
    expect(search.query['destination_place_id'], 2);
    expect(find.text('Not available right now'), findsOneWidget);
    expect(find.text('Watch this route?'), findsNothing);
    expect(find.text('Set up an alert'), findsNothing);
    expect(backend.to('GET', '/api/discovery/alerts'), isEmpty);
    expect(_hasWrite(backend), isFalse);
  });

  testWidgets('a failed search shows the failure, offers no alert prompt and '
      'sends nothing', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/discovery/trips',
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

    expect(find.text('Something went wrong on our side'), findsOneWidget);
    expect(find.text('Watch this route?'), findsNothing);
    expect(find.text('Set up an alert'), findsNothing);
    expect(backend.to('GET', '/api/discovery/alerts'), isEmpty);
    expect(_hasWrite(backend), isFalse);
  });

  testWidgets('a search with ten alerts shows no alert prompt and sends '
      'nothing', (tester) async {
    final backend = discoveryBackend()
      ..on(
        'GET',
        '/api/discovery/alerts',
        FakeResponse(200, {
          'results': [
            for (var i = 1; i <= 9; i++) alertFixture(i, watches: 'requests'),
            alertFixture(
              10,
              watches: 'trips',
              subject: {'id': 'p-9', 'display_name': 'Samira'},
            ),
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

    expect(backend.to('GET', '/api/discovery/alerts'), hasLength(1));
    expect(find.text('No trips here yet'), findsOneWidget);
    expect(find.text('Tell me'), findsNothing);
    expect(find.text('Watch this route?'), findsNothing);
    expect(find.text('Set up an alert'), findsNothing);
    expect(_hasWrite(backend), isFalse);
  });

  testWidgets('the alert form refuses the same city twice, shows the message '
      'and sends nothing', (tester) async {
    final backend = discoveryBackend();
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [
        stubPlacePicker(_places([cityPlace(1, 'Paris', 'FR')])),
      ],
    );

    await _pickRoute(tester);
    await tester.tap(find.text('Tell me'));
    await tester.pumpAndSettle();
    expect(_fields(tester), ['Paris', 'Algiers']);

    await tester.tap(find.byType(AppSelectField).last);
    await tester.pumpAndSettle();

    expect(_fields(tester), ['Paris', 'Paris']);
    expect(find.text('Choose two different cities.'), findsOneWidget);
    final create = tester.widget<AppButton>(
      find.widgetWithText(AppButton, 'Create alert'),
    );
    expect(create.onPressed, isNull);

    await tester.tap(find.text('Create alert'));
    await tester.pumpAndSettle();

    expect(find.text('New route alert'), findsOneWidget);
    expect(_hasWrite(backend), isFalse);
  });

  testWidgets('a failed alert create keeps the form and says nothing was '
      'saved; retrying succeeds and then shows "Route alert saved"', (
    tester,
  ) async {
    var attempts = 0;
    final backend = discoveryBackend()
      ..handle('POST', '/api/discovery/alerts', (_) {
        attempts++;
        return attempts == 1
            ? const FakeResponse(500, {'detail': 'boom'})
            : FakeResponse(201, alertFixture(9));
      });
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      backend,
      now: () => _now,
      extraRoutes: [stubPlacePicker(_places())],
    );

    await _pickRoute(tester);
    await tester.tap(find.text('Tell me'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create alert'));
    await tester.pumpAndSettle();

    expect(backend.to('POST', '/api/discovery/alerts'), hasLength(1));
    expect(find.text('New route alert'), findsOneWidget);
    expect(
      find.text("This isn't your fault. Try again in a moment."),
      findsOneWidget,
    );
    expect(find.text('Route alert saved'), findsNothing);

    await tester.tap(find.text('Create alert'));
    await tester.pumpAndSettle();

    final posts = backend.to('POST', '/api/discovery/alerts');
    expect(posts, hasLength(2));
    expect(posts.last.body, {
      'watches': 'trips',
      'origin_place_id': 1,
      'destination_place_id': 2,
    });
    expect(find.text('New route alert'), findsNothing);
    expect(find.text('Route alert saved'), findsOneWidget);
  });
}
