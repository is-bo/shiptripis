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
    ..on('GET', '/api/journeys', FakeResponse(200, journeys));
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
          expect(find.text(l.homeInProgress), findsNothing);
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
          expect(find.text('Winter clothes'), findsOneWidget);
          expect(find.text('Documents'), findsOneWidget);
          expect(find.text(l.situationRecipientNeeded), findsOneWidget);
          expect(find.text(l.situationCollectFrom('Sarah')), findsOneWidget);
          expect(find.text(l.nextActionAddRecipient), findsOneWidget);
          expect(
            find.widgetWithText(AppButton, l.actionConfirm),
            findsOneWidget,
          );
          expect(find.text('Paris'), findsOneWidget);
          expect(find.text('Algiers'), findsOneWidget);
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
    }
  });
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
