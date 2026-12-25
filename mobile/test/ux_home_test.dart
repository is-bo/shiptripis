/// UX redesign phase 1: Home and the end of the role switch.
///
/// Signed-in Home and guest Home, in English and Arabic at 360 x 760, plus the
/// long French and Arabic text at 1.3x.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/earth.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/home/home_trip.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));

Map<String, dynamic> _deal({
  required int id,
  required String status,
  required int senderId,
  int travelerId = 99,
  String pickup = 'Paris',
  String delivery = 'Algiers',
  String title = 'Winter clothes',
  String category = 'clothing',
  String? counterparty = 'Karim',
  Map<String, dynamic> attention = const {},
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'status': status,
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'activity_state': 'active',
  'pickup_city': pickup,
  'delivery_city': delivery,
  'parcel': {'title': title, 'category': category, 'weight_kg': '1.0'},
  if (counterparty != null)
    'counterparty': {
      'id': senderId == 42 ? travelerId : senderId,
      'name': counterparty,
    },
  'attention': {
    'can_reveal_pickup_code': false,
    'can_submit_pickup_code': false,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'can_rate': false,
    ...attention,
  },
};

FakeBackend _backend({
  List<Map<String, dynamic>> deals = const [],
  List<Map<String, dynamic>> requests = const [],
  List<Map<String, dynamic>> journeys = const [],
  List<Map<String, dynamic>>? trips,
  List<Map<String, dynamic>>? parcels,
}) {
  final backend = discoveryBackend()
    ..on('GET', '/api/deals', FakeResponse(200, deals))
    ..on('GET', '/api/parcels', FakeResponse(200, requests))
    ..on('GET', '/api/journeys', FakeResponse(200, journeys))
    ..matchCounts(
      requests: {for (final row in requests) row['id'] as int: 0},
      journeys: {for (final row in journeys) row['id'] as int: 0},
    );
  if (trips != null) {
    backend.on('GET', '/api/discovery/trips', discoveryPage(trips));
  }
  if (parcels != null) {
    backend.on('GET', '/api/discovery/requests', discoveryPage(parcels));
  }
  return backend;
}

/// The two deals of the shared scenario: a paid parcel waiting for its
/// recipient (the fixed price is paid before posting) and a carried parcel
/// ready to collect.
List<Map<String, dynamic>> _twoPerspectives() => [
  _deal(
    id: 1,
    status: 'funded',
    senderId: 42,
    pickup: 'Paris',
    delivery: 'Algiers',
    title: 'Winter clothes',
    category: 'clothing',
    counterparty: 'Karim',
  ),
  _deal(
    id: 2,
    status: 'funded',
    senderId: 99,
    travelerId: 42,
    pickup: 'Lyon',
    delivery: 'Oran',
    title: 'Documents',
    category: 'documents',
    counterparty: 'Sarah',
    attention: {'can_submit_pickup_code': true},
  ),
];

Future<void> _pumpMember(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
  Brightness brightness = Brightness.light,
}) => pumpDiscovery(
  tester,
  const HomeScreen(),
  backend,
  locale: locale,
  device: device,
  extraRoutes: [marker(Routes.profile, '/profile')],
  captureBoundary: captureBoundary,
  brightness: brightness,
);

Future<void> _pumpGuest(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
}) async {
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
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: discoveryMarkers(),
    captureBoundary: captureBoundary,
  );
  await tester.pumpAndSettle();
}

void main() {
  loadUxScreenshotFonts();

  for (final language in const ['en', 'ar']) {
    final locale = Locale(language);
    final l = lookupL(locale);

    group('member Home in $language', () {
      testWidgets(
        'someone new sees the two actions, How it works and the way to look',
        (tester) async {
          await _pumpMember(tester, _backend(), locale: locale);

          expect(find.text(l.homeCreateRequest), findsOneWidget);
          expect(
            find.bySemanticsLabel(
              '${l.homeCreateRequest}. ${l.homeSendParcelHint}',
            ),
            findsOneWidget,
          );
          expect(find.text(l.homeTravelAction), findsOneWidget);
          expect(
            find.bySemanticsLabel('${l.homeTravelAction}. ${l.homeTravelHint}'),
            findsOneWidget,
          );
          expect(find.text(l.homeQuestion), findsOneWidget);
          expect(find.text(l.guestHowItWorks), findsOneWidget);
          expect(find.text(l.homeHowPostTitle), findsOneWidget);
          expect(find.text(l.homeLookTravelers), findsOneWidget);
          expect(find.text(l.homeLookParcels), findsOneWidget);
          expect(find.byType(EarthEdge), findsNothing);
          expect(find.text(l.homeNeedsAttention), findsNothing);
          expect(find.text(l.homeLookTravelersFits), findsNothing);
          expect(find.text(l.homeLookParcelsFits), findsNothing);
          expect(
            Directionality.of(tester.element(find.byType(HomeScreen))),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(find.bySemanticsLabel(l.profileButtonLabel), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.tap(find.bySemanticsLabel(l.profileButtonLabel));
          await tester.pumpAndSettle();
          expect(find.textContaining('at profile'), findsOneWidget);
        },
      );

      testWidgets(
        'both perspectives show, the recipient first, each with its one button',
        (tester) async {
          await _pumpMember(
            tester,
            _backend(deals: _twoPerspectives()),
            locale: locale,
          );

          expect(find.text(l.homeNeedsAttention), findsOneWidget);
          expect(find.text(l.homeQuestion), findsNothing);
          expect(find.byType(HomeParcelTrip), findsOneWidget);
          expect(find.text('Winter clothes'), findsOneWidget);
          expect(find.text('Documents'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(HomeParcelTrip),
              matching: find.text(l.situationRecipientNeeded),
            ),
            findsOneWidget,
          );
          expect(find.text(l.situationRecipientNeeded), findsNWidgets(2));
          expect(find.text(l.situationCollectFrom('Sarah')), findsOneWidget);
          expect(find.text(l.nextActionAddRecipient), findsOneWidget);
          expect(
            find.widgetWithText(AppButton, l.actionConfirm),
            findsOneWidget,
          );
          expect(find.text('Paris'), findsNWidgets(2));
          expect(find.text('Algiers'), findsNWidgets(2));
          expect(find.text('Lyon'), findsOneWidget);
          expect(find.text('Oran'), findsOneWidget);

          final payTop = tester.getTopLeft(find.text('Winter clothes')).dy;
          final collectTop = tester.getTopLeft(find.text('Documents')).dy;
          expect(payTop, lessThan(collectTop));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('more than 3 cards collapse behind View all (n)', (
        tester,
      ) async {
        final deals = [
          _deal(
            id: 1,
            status: 'payment_required',
            senderId: 42,
            title: 'Parcel one',
          ),
          _deal(id: 2, status: 'funded', senderId: 42, title: 'Parcel two'),
          _deal(
            id: 3,
            status: 'funded',
            senderId: 99,
            travelerId: 42,
            title: 'Parcel three',
            attention: {'can_submit_pickup_code': true},
          ),
          _deal(
            id: 4,
            status: 'in_transit',
            senderId: 99,
            travelerId: 42,
            title: 'Parcel four',
            attention: {'can_submit_delivery_code': true},
          ),
          _deal(
            id: 5,
            status: 'completed',
            senderId: 42,
            title: 'Parcel five',
            attention: {'can_rate': true},
          ),
        ];
        await _pumpMember(tester, _backend(deals: deals), locale: locale);

        expect(find.text('Parcel one'), findsOneWidget);
        expect(find.text('Parcel two'), findsOneWidget);
        expect(find.text('Parcel three'), findsOneWidget);
        expect(find.text('Parcel four'), findsNothing);
        expect(find.text('Parcel five'), findsNothing);
        expect(find.text(l.homeViewAllAttention(5)), findsOneWidget);

        await tester.ensureVisible(find.text(l.homeViewAllAttention(5)));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.homeViewAllAttention(5)));
        await tester.pumpAndSettle();

        expect(find.text('Parcel four'), findsOneWidget);
        expect(find.text('Parcel five'), findsOneWidget);
        expect(find.text(l.homeViewAllAttention(5)), findsNothing);
        expect(find.text(l.nextActionRate), findsOneWidget);
        final ratingTop = tester.getTopLeft(find.text(l.nextActionRate)).dy;
        final payTop = tester.getTopLeft(find.text(l.nextActionPay)).dy;
        expect(ratingTop, greaterThan(payTop));
        expect(tester.takeException(), isNull);
      });
    });

    group('guest Home in $language', () {
      testWidgets(
        'shows the actions, How it works and the way to the listings',
        (tester) async {
          final backend = _backend(
            trips: [tripCardFixture(11, name: 'Samira')],
            parcels: [
              requestCardFixture(
                31,
                title: 'Passport photos',
                sender: 'Yacine',
              ),
            ],
          );
          await _pumpGuest(tester, backend, locale: locale);

          expect(find.text(l.homeCreateRequest), findsOneWidget);
          expect(find.text(l.homeTravelAction), findsOneWidget);
          expect(find.text(l.guestHowItWorks), findsOneWidget);
          expect(find.text(l.homeQuestion), findsOneWidget);
          expect(find.text(l.homeLookTravelers), findsOneWidget);
          expect(find.text(l.homeLookParcels), findsOneWidget);
          expect(
            backend.requests.where((r) => r.path.startsWith('/api/discovery')),
            isEmpty,
            reason: 'the listings are read when they are opened',
          );
          expect(find.text(l.navNotifications), findsNothing);
          expect(find.bySemanticsLabel(l.profileButtonLabel), findsOneWidget);
          expect(
            Directionality.of(tester.element(find.byType(HomeScreen))),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(tester.takeException(), isNull);
        },
      );
    });
  }

  group('long text at 360 px and 1.3x', () {
    const large = DeviceProfile(
      name: '360x760 @1.3',
      size: Size(360, 760),
      textScale: 1.3,
    );
    for (final language in const ['fr', 'ar']) {
      final locale = Locale(language);
      testWidgets('member Home fits in $language', (tester) async {
        await _pumpMember(
          tester,
          _backend(deals: _twoPerspectives()),
          locale: locale,
          device: large,
        );
        final l = lookupL(locale);
        expect(find.text(l.homeCreateRequest), findsOneWidget);
        expect(find.text(l.homeTravelAction), findsOneWidget);
        expect(find.widgetWithText(AppButton, l.actionConfirm), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('guest Home fits in $language', (tester) async {
        final backend = _backend(
          trips: [tripCardFixture(11, name: 'Samira')],
          parcels: [
            requestCardFixture(31, title: 'Passport photos', sender: 'Yacine'),
          ],
        );
        await _pumpGuest(tester, backend, locale: locale, device: large);
        final l = lookupL(locale);
        expect(find.text(l.homeCreateRequest), findsOneWidget);
        expect(find.text(l.homeTravelAction), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('screenshots', () {
    testWidgets('home-member-dark', (tester) async {
      final boundary = GlobalKey();
      await _pumpMember(
        tester,
        _backend(deals: _twoPerspectives()),
        captureBoundary: boundary,
        brightness: Brightness.dark,
      );
      expect(tester.takeException(), isNull);
      await saveUxScreenshot(tester, boundary, 'home-member-dark');
    });

    for (final language in const ['en', 'ar']) {
      final locale = Locale(language);
      testWidgets('home-member-$language', (tester) async {
        final boundary = GlobalKey();
        await _pumpMember(
          tester,
          _backend(deals: _twoPerspectives()),
          locale: locale,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'home-member-$language');
      });

      testWidgets('home-guest-$language', (tester) async {
        final boundary = GlobalKey();
        final backend = _backend(
          trips: [tripCardFixture(11, name: 'Samira')],
          parcels: [
            requestCardFixture(31, title: 'Passport photos', sender: 'Yacine'),
          ],
        );
        await _pumpGuest(
          tester,
          backend,
          locale: locale,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'home-guest-$language');
      });

      testWidgets('home-one-trip-$language', (tester) async {
        await _captureHomeState(
          tester,
          _oneTripBackend(locale),
          'home-one-trip-$language',
          locale: locale,
        );
      });

      testWidgets('home-two-trips-$language', (tester) async {
        await _captureHomeState(
          tester,
          _twoTripsBackend(locale),
          'home-two-trips-$language',
          locale: locale,
        );
      });

      testWidgets('home-one-parcel-$language', (tester) async {
        await _captureHomeState(
          tester,
          _oneParcelBackend(locale),
          'home-one-parcel-$language',
          locale: locale,
        );
      });

      testWidgets('home-three-parcels-$language', (tester) async {
        await _captureHomeState(
          tester,
          _threeParcelsBackend(locale),
          'home-three-parcels-$language',
          locale: locale,
        );
      });
    }

    testWidgets('home-two-trips-dark', (tester) async {
      await _captureHomeState(
        tester,
        _twoTripsBackend(const Locale('en')),
        'home-two-trips-dark',
        brightness: Brightness.dark,
      );
    });

    testWidgets('home-three-parcels-dark', (tester) async {
      await _captureHomeState(
        tester,
        _threeParcelsBackend(const Locale('en')),
        'home-three-parcels-dark',
        brightness: Brightness.dark,
        swipeOnce: true,
      );
    });
  });
}

final _shotNow = DateTime.utc(2026, 12, 20, 12);

Map<String, dynamic> _shotPlace(int id, String name, String cc, String zone) =>
    {
      'id': id,
      'country_code': cc,
      'place_type': 'locality',
      'name': name,
      'display_label': name,
      'time_zone': zone,
      'matching_locality': {'id': id, 'name': name},
    };

Map<String, dynamic> _shotTrip({
  required int id,
  required String from,
  required String fromCc,
  required String fromZone,
  required String to,
  required String toCc,
  required String toZone,
  required DateTime depart,
}) => {
  'id': id,
  'traveler_id': 42,
  'status': 'active',
  'start_place': _shotPlace(id * 10 + 1, from, fromCc, fromZone),
  'destination_place': _shotPlace(id * 10 + 2, to, toCc, toZone),
  'legs': [
    {
      'id': id * 100,
      'position': 0,
      'mode': 'FLIGHT',
      'depart_at': depart.toIso8601String(),
      'arrive_at': depart.add(const Duration(hours: 8)).toIso8601String(),
    },
  ],
};

Map<String, dynamic> _shotRequest({
  required int id,
  required String title,
  required String category,
  required String from,
  required String fromCc,
  required String to,
  required String toCc,
  required DateTime deadline,
}) => {
  'id': id,
  'sender_id': 42,
  'status': 'open',
  'schema_version': 3,
  'title': title,
  'handling_notes': '',
  'category': category,
  'fragile': false,
  'media': const <Object>[],
  'pickup_place': _shotPlace(id * 10 + 1, from, fromCc, 'America/Toronto'),
  'delivery_place': _shotPlace(id * 10 + 2, to, toCc, 'Africa/Algiers'),
  'deadline_at': deadline.toIso8601String(),
  'deadline_passed': false,
};

({
  String montreal,
  String algiers,
  String paris,
  String jijel,
  String med,
  String shirts,
  String ismail,
  String traveler,
})
_shotWords(Locale locale) => locale.languageCode == 'ar'
    ? (
        montreal: 'مونتريال',
        algiers: 'الجزائر',
        paris: 'باريس',
        jijel: 'جيجل',
        med: 'أدوية',
        shirts: 'قمصان',
        ismail: 'إسماعيل',
        traveler: 'كريم',
      )
    : (
        montreal: 'Montréal',
        algiers: 'Algiers',
        paris: 'Paris',
        jijel: 'Jijel',
        med: 'Medicine',
        shirts: 'T-shirts',
        ismail: 'Ismail',
        traveler: 'Test',
      );

FakeBackend _oneTripBackend(Locale locale) {
  final w = _shotWords(locale);
  return _backend(
    journeys: [
      _shotTrip(
        id: 1,
        from: w.montreal,
        fromCc: 'CA',
        fromZone: 'America/Toronto',
        to: w.algiers,
        toCc: 'DZ',
        toZone: 'Africa/Algiers',
        depart: DateTime.utc(2026, 12, 25, 15, 37),
      ),
    ],
  );
}

FakeBackend _twoTripsBackend(Locale locale) {
  final w = _shotWords(locale);
  return _backend(
    journeys: [
      _shotTrip(
        id: 1,
        from: w.montreal,
        fromCc: 'CA',
        fromZone: 'America/Toronto',
        to: w.algiers,
        toCc: 'DZ',
        toZone: 'Africa/Algiers',
        depart: DateTime.utc(2026, 12, 25, 15, 37),
      ),
      _shotTrip(
        id: 2,
        from: w.algiers,
        fromCc: 'DZ',
        fromZone: 'Africa/Algiers',
        to: w.paris,
        toCc: 'FR',
        toZone: 'Europe/Paris',
        depart: DateTime.utc(2027, 1, 4, 7, 15),
      ),
    ],
    deals: [
      {
        ..._deal(
          id: 11,
          status: 'pickup_ready',
          senderId: 90,
          travelerId: 42,
          pickup: w.montreal,
          delivery: w.algiers,
          title: w.med,
          category: 'medicine',
          counterparty: w.ismail,
        ),
        'journey_id': 1,
      },
    ],
  );
}

FakeBackend _oneParcelBackend(Locale locale) {
  final w = _shotWords(locale);
  return _backend(
    requests: [
      _shotRequest(
        id: 20,
        title: w.med,
        category: 'medicine',
        from: w.montreal,
        fromCc: 'CA',
        to: w.jijel,
        toCc: 'DZ',
        deadline: DateTime.utc(2026, 12, 28, 12),
      ),
    ],
  );
}

FakeBackend _threeParcelsBackend(Locale locale) {
  final w = _shotWords(locale);
  final depart = DateTime.utc(2026, 12, 25, 15, 37);
  return _backend(
    deals: [
      {
        ..._deal(
          id: 30,
          status: 'pickup_ready',
          senderId: 42,
          travelerId: 99,
          pickup: w.montreal,
          delivery: w.algiers,
          title: w.med,
          category: 'medicine',
          counterparty: w.traveler,
        ),
        'match_id': 701,
        'pickup_country_code': 'CA',
        'delivery_country_code': 'DZ',
        'legs': [
          {
            'leg_id': 1,
            'position': 0,
            'mode': 'FLIGHT',
            'depart_at': depart.toIso8601String(),
            'arrive_at': depart.add(const Duration(hours: 8)).toIso8601String(),
            'origin': {
              'kind': 'place',
              'name': w.montreal,
              'display_label': w.montreal,
              'country_code': 'CA',
              'time_zone': 'America/Toronto',
            },
            'destination': {
              'kind': 'place',
              'name': w.algiers,
              'display_label': w.algiers,
              'country_code': 'DZ',
              'time_zone': 'Africa/Algiers',
            },
          },
        ],
      },
    ],
    requests: [
      _shotRequest(
        id: 31,
        title: w.shirts,
        category: 'clothing',
        from: w.jijel,
        fromCc: 'DZ',
        to: w.paris,
        toCc: 'FR',
        deadline: DateTime.utc(2027, 1, 6, 12),
      ),
      _shotRequest(
        id: 32,
        title: w.med,
        category: 'medicine',
        from: w.montreal,
        fromCc: 'CA',
        to: w.jijel,
        toCc: 'DZ',
        deadline: DateTime.utc(2027, 1, 8, 12),
      ),
    ],
  )..matchCounts(requests: {31: 2, 32: 0});
}

Future<void> _captureHomeState(
  WidgetTester tester,
  FakeBackend backend,
  String name, {
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  bool swipeOnce = false,
}) async {
  final boundary = GlobalKey();
  await pumpDiscovery(
    tester,
    const MatrixShell(currentIndex: 0, child: HomeScreen()),
    backend,
    locale: locale,
    device: _phone,
    now: () => _shotNow,
    extraRoutes: [marker(Routes.profile, '/profile')],
    captureBoundary: boundary,
    brightness: brightness,
  );
  if (swipeOnce) {
    await tester.drag(
      find.byKey(const ValueKey('home-card-row')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
  }
  expect(tester.takeException(), isNull);
  await saveUxScreenshot(tester, boundary, name);
}

/// Home, member and guest, as the matrix pumps them.
List<UxMatrixScreen> uxHomeMatrixScreens() => [
  UxMatrixScreen(
    name: 'Home member',
    pump: (tester, device, locale) => pumpDiscovery(
      tester,
      const MatrixShell(currentIndex: 0, child: HomeScreen()),
      _backend(deals: _twoPerspectives()),
      locale: locale,
      device: device,
      extraRoutes: [marker(Routes.profile, '/profile')],
    ),
    primary: (_, _, _) => find.byKey(const ValueKey('home-send-action')),
  ),
  UxMatrixScreen(
    name: 'Home guest',
    pump: (tester, device, locale) async {
      final backend = _backend(
        trips: [tripCardFixture(11, name: 'Samira')],
        parcels: [
          requestCardFixture(31, title: 'Passport photos', sender: 'Yacine'),
        ],
      );
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          tokenStoreProvider.overrideWithValue(FakeTokenStore()),
          sessionCoreProvider.overrideWithValue(
            coreFor(backend, signedIn: false),
          ),
          fakeApiClient(backend),
        ],
      );
      addTearDown(container.dispose);
      await launchPumped(tester, container);
      await pumpApp(
        tester,
        const MatrixShell(currentIndex: 0, child: HomeScreen()),
        container: container,
        locale: locale,
        device: device,
        routed: true,
        extraRoutes: discoveryMarkers(),
      );
      await tester.pumpAndSettle();
    },
    primary: (_, _, _) => find.byKey(const ValueKey('home-send-action')),
  ),
];
