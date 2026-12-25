/// UX redesign phase 1, part B: the four tabs, My parcels and My trips.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/navigation.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/common/delivery_card.dart';
import 'package:shiptrip/features/parcels/my_parcels_screen.dart';
import 'package:shiptrip/features/profile/profile_screen.dart';
import 'package:shiptrip/features/shell/app_shell.dart';
import 'package:shiptrip/features/shell/profile_button.dart';
import 'package:shiptrip/features/trips/my_trips_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
const _rtlPhone = DeviceProfile(
  name: '360x760 @1.3',
  size: Size(360, 760),
  textScale: 1.3,
);

String _future() =>
    DateTime.now().toUtc().add(const Duration(days: 10)).toIso8601String();
String _past() =>
    DateTime.now().toUtc().subtract(const Duration(days: 1)).toIso8601String();

String _deadlineDay() =>
    LocaleFormats.dayMonth(const Locale('en'), DateTime.parse(_future()));

Map<String, dynamic> _place(int id, String name, String country) => {
  'id': id,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'iata_code': null,
  'country_code': country,
  'parent_name': '',
  'matching_locality_id': id,
  'matching_locality_name': name,
};

Map<String, dynamic> _request({
  required int id,
  required String status,
  required String title,
  String category = 'documents',
  double? weightKg = 2,
  String? deadline,
  String pickup = 'Paris',
  String delivery = 'Algiers',
}) => {
  'id': id,
  'sender_id': 42,
  'target_traveler_id': null,
  'kind': 'delivery',
  'status': status,
  'schema_version': 3,
  'title': title,
  'description': '',
  'category': category,
  'fragile': false,
  'handling_notes': '',
  'actual_weight_kg': weightKg,
  'deadline_at': deadline,
  'pickup_place': _place(1, pickup, 'FR'),
  'delivery_place': _place(2, delivery, 'DZ'),
  'pickup_location': null,
  'delivery_location': null,
  'media': <Object>[],
  'item_photo_media_id': null,
  'created_at': '2026-12-01T08:00:00Z',
  'updated_at': '2026-12-01T08:00:00Z',
};

Map<String, dynamic> _deal({
  required int id,
  required String status,
  int? requestId,
  int senderId = 42,
  int travelerId = 99,
  String travelerName = 'Karim Benali',
  String senderName = 'Amina Bouzid',
  String parcelTitle = 'Winter clothes',
  String parcelCategory = 'clothing',
  double? weightKg = 2.5,
  String pickupCity = 'Paris',
  String deliveryCity = 'Algiers',
  int? journeyId,
  Map<String, dynamic>? attention,
  String? pickupConfirmedAt,
  String? deliveryConfirmedAt,
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'status': status,
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'delivery_request_id': ?requestId,
  'journey_id': ?journeyId,
  'pickup_city': pickupCity,
  'delivery_city': deliveryCity,
  'counterparty': {
    'id': senderId == 42 ? travelerId : senderId,
    'name': senderId == 42 ? travelerName : senderName,
  },
  'parcel': {
    'title': parcelTitle,
    'category': parcelCategory,
    'weight_kg': weightKg,
  },
  'attention': ?attention,
  'funded_at': '2026-12-01T09:00:00Z',
  'pickup_confirmed_at': pickupConfirmedAt,
  'delivery_confirmed_at': deliveryConfirmedAt,
  'activity_state': status == 'completed' ? 'completed' : 'active',
};

Map<String, dynamic> _match({
  required int id,
  required int parcelId,
  required int journeyId,
  int senderId = 42,
  int travelerId = 99,
  String senderName = 'Amina Bouzid',
  String travelerName = 'Karim',
  int? awaitingUserId,
}) => {
  'id': id,
  'parcel_id': parcelId,
  'journey_id': journeyId,
  'deal_id': null,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'sender_name': senderName,
  'traveler_name': travelerName,
  'status': 'pending',
  'latest_offer': awaitingUserId == null
      ? null
      : {
          'id': id * 10,
          'match': id,
          'status': 'pending',
          'awaiting_party': awaitingUserId == travelerId
              ? 'traveler'
              : 'sender',
          'awaiting_user_id': awaitingUserId,
          'allowed_actions': const ['accept', 'decline'],
          'expires_at': _future(),
          'currency': 'EUR',
          if (awaitingUserId == travelerId) ...{
            'traveler_reward_minor': 3000,
            'traveler_total_minor': 3000,
          } else ...{
            'sender_total_minor': 3500,
            'sender_total_with_boost_minor': 3500,
          },
        },
};

Map<String, dynamic> _leg({
  required int id,
  required int position,
  required String mode,
  required String fromName,
  required String toName,
  String depart = '2026-12-22T10:00:00Z',
  String arrive = '2026-12-22T13:00:00Z',
  required bool proofApproved,
}) {
  final proofRequired = mode == 'FLIGHT' || mode == 'SEA';
  return {
    'id': id,
    'position': position,
    'mode': mode,
    'origin_place': _place(10 + id, fromName, 'FR'),
    'destination_place': _place(20 + id, toName, 'DZ'),
    'depart_at': depart,
    'arrive_at': arrive,
    'capacity_kg': '12.00',
    'flight_number': mode == 'FLIGHT' ? 'AH1006' : '',
    'has_approved_proof': proofRequired && proofApproved,
    'proof_required': proofRequired,
    'proof_state': proofRequired
        ? (proofApproved ? 'approved' : 'missing')
        : 'not_required',
    'distance_meters': 1200000,
    'proofs': <Object>[],
  };
}

Map<String, dynamic> _journey({
  required int id,
  required String status,
  required List<Map<String, dynamic>> legs,
  String startName = 'Paris',
  String endName = 'Algiers',
}) => {
  'id': id,
  'traveler_id': 42,
  'traveler_name': 'Amina Bouzid',
  'status': status,
  'notes': '',
  'editable': false,
  'published_at': status == 'draft' ? null : '2026-12-01T08:00:00Z',
  'start_place': _place(501, startName, 'FR'),
  'destination_place': _place(502, endName, 'DZ'),
  'start_location': null,
  'destination_location': null,
  'legs': legs,
};

// ---------------------------------------------------------------------------
// My parcels fixtures
// ---------------------------------------------------------------------------

final _unpaid = _request(
  id: 101,
  status: 'awaiting_deposit',
  title: 'Unpaid parcel',
  deadline: _future(),
);
final _open = _request(
  id: 102,
  status: 'open',
  title: 'Open parcel',
  category: 'small_box',
  weightKg: 3,
  deadline: _future(),
);
final _bookedRequest = _request(
  id: 103,
  status: 'matched',
  title: 'Winter clothes',
  category: 'clothing',
  weightKg: 2.5,
  deadline: _future(),
);
final _completedRequest = _request(
  id: 104,
  status: 'completed',
  title: 'Old parcel',
  deadline: _past(),
);
final _askRequest = _request(
  id: 105,
  status: 'open',
  title: 'Asked parcel',
  deadline: _future(),
);
final _expiredRequest = _request(
  id: 106,
  status: 'open',
  title: 'Expired parcel',
  deadline: _past(),
);

final _bookedDeal = _deal(
  id: 201,
  requestId: 103,
  status: 'pickup_ready',
  attention: const {'can_reveal_pickup_code': true},
);
final _completedDeal = _deal(id: 202, requestId: 104, status: 'completed');
final _waitingAsk = _match(
  id: 701,
  parcelId: 105,
  journeyId: 3,
  awaitingUserId: 99,
);

FakeBackend _parcelsBackend({
  List<Map<String, dynamic>>? requests,
  List<Map<String, dynamic>>? currentDeals,
  List<Map<String, dynamic>>? historyDeals,
  List<Map<String, dynamic>>? matches,
}) => FakeBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..handle(
    'GET',
    '/api/deals',
    (r) => FakeResponse(
      200,
      r.query['scope'] == 'history'
          ? (historyDeals ?? [_completedDeal])
          : (currentDeals ?? [_bookedDeal]),
    ),
  )
  ..on('GET', '/api/matches', FakeResponse(200, matches ?? [_waitingAsk]))
  ..on('GET', '/api/journeys', FakeResponse(200, <Object>[]))
  ..on(
    'GET',
    '/api/parcels',
    FakeResponse(
      200,
      requests ??
          [
            _unpaid,
            _open,
            _bookedRequest,
            _completedRequest,
            _askRequest,
            _expiredRequest,
          ],
    ),
  )
  ..on(
    'GET',
    '/api/notifications/unread-count',
    FakeResponse(200, {'unread': 0}),
  );

// ---------------------------------------------------------------------------
// My trips fixtures
// ---------------------------------------------------------------------------

final _activeJourney = _journey(
  id: 501,
  status: 'active',
  legs: [
    _leg(
      id: 1,
      position: 0,
      mode: 'FLIGHT',
      fromName: 'Paris',
      toName: 'Algiers',
      proofApproved: true,
    ),
  ],
);
final _draftJourney = _journey(
  id: 502,
  status: 'draft',
  startName: 'Lyon',
  legs: [
    _leg(
      id: 2,
      position: 0,
      mode: 'FLIGHT',
      fromName: 'Lyon',
      toName: 'Algiers',
      proofApproved: false,
    ),
  ],
);
final _tripDeals = [
  _deal(
    id: 301,
    status: 'pickup_ready',
    senderId: 7,
    travelerId: 42,
    senderName: 'Samir',
    journeyId: 501,
    pickupCity: 'Paris',
    attention: const {'can_submit_pickup_code': true},
  ),
  _deal(
    id: 302,
    status: 'picked_up',
    senderId: 7,
    travelerId: 42,
    senderName: 'Nadia',
    journeyId: 501,
    pickupCity: 'Paris',
    pickupConfirmedAt: '2026-12-20T10:00:00Z',
    attention: const {'can_submit_delivery_code': true},
  ),
  _deal(
    id: 303,
    status: 'protection_window',
    senderId: 7,
    travelerId: 42,
    senderName: 'Leila',
    journeyId: 501,
    pickupCity: 'Paris',
    pickupConfirmedAt: '2026-12-20T10:00:00Z',
    deliveryConfirmedAt: '2026-12-21T10:00:00Z',
  ),
];
final _tripAsk = _match(
  id: 601,
  parcelId: 900,
  journeyId: 501,
  senderId: 7,
  travelerId: 42,
  senderName: 'Samir',
  travelerName: 'Amina Bouzid',
  awaitingUserId: 42,
);

FakeBackend _tripsBackend({bool kycVerified = false}) => FakeBackend()
  ..on(
    'GET',
    '/api/me',
    FakeResponse(200, {
      ...meFixture(),
      'is_kyc_verified': kycVerified,
      'kyc_status': kycVerified ? 'verified' : 'unverified',
    }),
  )
  ..on(
    'GET',
    '/api/journeys',
    FakeResponse(200, [_activeJourney, _draftJourney]),
  )
  ..handle(
    'GET',
    '/api/deals',
    (r) => FakeResponse(
      200,
      r.query['scope'] == 'history' ? const <Object>[] : _tripDeals,
    ),
  )
  ..on('GET', '/api/matches', FakeResponse(200, [_tripAsk]))
  ..on('GET', '/api/parcels', FakeResponse(200, <Object>[]))
  ..on(
    'GET',
    '/api/notifications/unread-count',
    FakeResponse(200, {'unread': 0}),
  );

/// Pumps one screen over [backend], signed in as the test member.
Future<L> _pumpScreen(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _phone,
  GlobalKey? captureBoundary,
  List<RouteBase> extraRoutes = const [],
}) async {
  final container = discoveryContainer(backend);
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    screen,
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: [...discoveryMarkers(), ...extraRoutes],
    captureBoundary: captureBoundary,
  );
  await tester.pumpAndSettle();
  return lookupL(locale);
}

Finder get _verticalScroll => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

Future<void> _reveal(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(finder, 240, scrollable: _verticalScroll.first);

Future<void> _settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _IdleConnection implements NotificationSocketConnection {
  final _controller = StreamController<dynamic>();
  @override
  Stream<dynamic> get stream => _controller.stream;
  @override
  Future<void> close() async {
    if (!_controller.isClosed) await _controller.close();
  }
}

Future<void> _finishApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await _settle(tester, 5);
}

void main() {
  loadUxScreenshotFonts();

  group('My parcels', () {
    testWidgets(
      'shows payment, find travelers and pickup actions, and the completed '
      'parcel only in History',
      (tester) async {
        final backend = _parcelsBackend(
          requests: [_unpaid, _open, _bookedRequest, _completedRequest],
          matches: const [],
        );
        final l = await _pumpScreen(tester, const MyParcelsScreen(), backend);

        expect(find.text(l.parcelPayToPost), findsOneWidget);
        expect(find.text(l.parcelNotPaidYet), findsOneWidget);

        await _reveal(tester, find.text(l.parcelActionFindTravelers));
        expect(find.text(l.parcelActionFindTravelers), findsOneWidget);
        expect(find.text(l.parcelDeliverBy(_deadlineDay())), findsOneWidget);

        await _reveal(tester, find.text(l.nextActionShowPickupCode));
        expect(find.text(l.nextActionShowPickupCode), findsOneWidget);
        expect(find.text(l.homeCounterparty('Karim')), findsOneWidget);

        expect(find.text('Old parcel'), findsNothing);

        await tester.tap(find.text(l.parcelsFinished));
        await tester.pumpAndSettle();
        expect(find.text('Old parcel'), findsOneWidget);
        expect(find.text(l.situationCompleted), findsOneWidget);
        expect(find.text(l.parcelPayToPost), findsNothing);
        expect(find.text(l.parcelActionFindTravelers), findsNothing);
        expect(find.text(l.nextActionShowPickupCode), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(DealHistoryController.keptFor);
      },
    );

    testWidgets('a waiting ask names the traveler and offers no button; a '
        'passed deadline offers Extend or refund', (tester) async {
      final backend = _parcelsBackend(
        requests: [_askRequest, _expiredRequest],
        currentDeals: const [],
        historyDeals: const [],
      );
      final l = await _pumpScreen(tester, const MyParcelsScreen(), backend);

      final waiting = l.parcelStatusWaitingForAnswer('Karim');
      expect(find.text(waiting), findsOneWidget);
      final waitingCard = find.ancestor(
        of: find.text(waiting),
        matching: find.byType(ParcelCard),
      );
      expect(
        find.descendant(of: waitingCard, matching: find.byType(AppButton)),
        findsNothing,
      );

      await _reveal(tester, find.text(l.parcelActionExtendOrRefund));
      expect(find.text(l.parcelStatusDeadlinePassed), findsOneWidget);
      expect(find.text(l.parcelActionExtendOrRefund), findsOneWidget);
    });

    testWidgets('the primary button opens its action', (tester) async {
      final openBackend = _parcelsBackend(
        requests: [_open],
        currentDeals: const [],
        historyDeals: const [],
        matches: const [],
      );
      final l = await _pumpScreen(tester, const MyParcelsScreen(), openBackend);
      await tester.tap(find.text(l.parcelActionFindTravelers));
      await tester.pumpAndSettle();
      expect(find.textContaining('at request-discovery'), findsOneWidget);
    });

    testWidgets('tapping an open parcel opens the request', (tester) async {
      final backend = _parcelsBackend(
        requests: [_open],
        currentDeals: const [],
        historyDeals: const [],
        matches: const [],
      );
      await _pumpScreen(
        tester,
        const MyParcelsScreen(),
        backend,
        extraRoutes: [marker(Routes.requestDetail, '/requests/:id')],
      );
      await tester.tap(find.text('Open parcel'));
      await tester.pumpAndSettle();
      expect(find.textContaining('at request-detail'), findsOneWidget);
    });

    testWidgets('tapping a booked parcel opens the delivery', (tester) async {
      final backend = _parcelsBackend(
        requests: [_bookedRequest],
        currentDeals: [_bookedDeal],
        historyDeals: const [],
        matches: const [],
      );
      await _pumpScreen(
        tester,
        const MyParcelsScreen(),
        backend,
        extraRoutes: [marker(Routes.deal, '/deals/:id')],
      );
      await tester.tap(find.text('Winter clothes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('at deal'), findsOneWidget);
    });

    testWidgets('empty My parcels invites sending the first parcel', (
      tester,
    ) async {
      final backend = _parcelsBackend(
        requests: const [],
        currentDeals: const [],
        historyDeals: const [],
        matches: const [],
      );
      final l = await _pumpScreen(tester, const MyParcelsScreen(), backend);
      expect(find.text(l.parcelsEmptyTitle), findsOneWidget);
      expect(find.text(l.homeCreateRequest), findsOneWidget);
    });
  });

  group('My trips', () {
    testWidgets(
      'shows one trip with three carrying deals in different stages and one '
      'draft with what it needs',
      (tester) async {
        final l = await _pumpScreen(
          tester,
          const MyTripsScreen(),
          _tripsBackend(),
        );

        // One count, the one that asks for something; the trip has the rest.
        expect(find.text(l.tripToCollectTitle(1)), findsOneWidget);
        expect(find.text(l.tripCardInCare(1)), findsNothing);
        expect(find.text(l.tripCardAsksWaiting(1)), findsOneWidget);
        expect(find.text(l.actionOpen), findsNWidgets(2));
        expect(find.text(l.tripsUnlinkedParcelsTitle), findsNothing);

        await _reveal(tester, find.text(l.journeyStatusDraft));
        expect(find.text(l.journeyStatusDraft), findsOneWidget);
        expect(find.text(l.tripNeedsFlightTicket), findsOneWidget);
        expect(find.text(l.tripNeedsIdentityCheck), findsOneWidget);
      },
    );

    testWidgets('a carrying deal without a journey is listed as a fallback '
        'and Open opens the journey', (tester) async {
      final unlinked = _deal(
        id: 401,
        status: 'funded',
        senderId: 7,
        travelerId: 42,
        senderName: 'Samir',
        pickupCity: 'Paris',
      );
      final backend = _tripsBackend()
        ..on('GET', '/api/deals', FakeResponse(200, [unlinked]));
      final l = await _pumpScreen(tester, const MyTripsScreen(), backend);
      final fallback = find.byKey(const ValueKey('carried-deal-401'));
      await _reveal(tester, fallback);
      expect(find.text(l.tripsUnlinkedParcelsTitle), findsOneWidget);
      expect(fallback, findsOneWidget);

      await tester.drag(_verticalScroll.first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.actionOpen).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('at journey-detail'), findsOneWidget);
    });

    testWidgets('empty My trips invites posting the next trip', (tester) async {
      final backend = _tripsBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, <Object>[]))
        ..on('GET', '/api/deals', FakeResponse(200, <Object>[]))
        ..on('GET', '/api/matches', FakeResponse(200, <Object>[]));
      final l = await _pumpScreen(tester, const MyTripsScreen(), backend);
      expect(find.text(l.tripsEmptyTitle), findsOneWidget);
      expect(find.text(l.journeyPostNew), findsOneWidget);
      expect(find.text(l.tripFindParcels), findsOneWidget);
    });

    testWidgets('a trip that carries nothing offers parcels for this trip', (
      tester,
    ) async {
      final backend = _tripsBackend()
        ..on('GET', '/api/deals', FakeResponse(200, <Object>[]))
        ..on('GET', '/api/matches', FakeResponse(200, <Object>[]));
      final l = await _pumpScreen(tester, const MyTripsScreen(), backend);
      expect(find.text(l.tripCardEmpty), findsOneWidget);
      await tester.tap(find.text(l.tripCardFindParcels));
      await tester.pumpAndSettle();
      expect(find.textContaining('at browse-requests'), findsOneWidget);
      expect(find.textContaining('journey: '), findsOneWidget);
    });
  });

  group('navigation', () {
    testWidgets('four tabs, and Profile opens from the header avatar with a '
        'back arrow', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = _phone.size;
      addTearDown(tester.view.reset);

      final backend = discoveryBackend()
        ..handle('GET', '/api/deals', (r) {
          if (r.query['status'] != null) {
            return const FakeResponse(200, {'count': 0});
          }
          return FakeResponse(200, <Object>[]);
        });
      final store = FakeTokenStore();
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          tokenStoreProvider.overrideWithValue(store),
          sessionCoreProvider.overrideWithValue(backend.session),
          fakeApiClient(backend),
          notificationSocketProvider.overrideWithValue(
            NotificationSocket(connector: (_, _) async => _IdleConnection()),
          ),
        ],
      );
      addTearDown(container.dispose);
      await pumpMemberApp(tester, backend.session, () => container);
      await _settle(tester, 30);

      final l = lookupL(const Locale('en'));
      final bar = find.byType(AppNavigationBar);
      expect(bar, findsOneWidget);
      for (final label in [l.navHome, l.navParcels, l.navTrips, l.chatTitle]) {
        expect(
          find.descendant(of: bar, matching: find.text(label)),
          findsOneWidget,
          reason: label,
        );
      }
      expect(
        find.descendant(of: bar, matching: find.text(l.profileTitle)),
        findsNothing,
      );

      await tester.tap(
        find.descendant(of: bar, matching: find.text(l.navParcels)),
      );
      await _settle(tester);
      expect(find.byType(MyParcelsScreen), findsOneWidget);
      expect(find.byType(NotificationBell), findsOneWidget);
      expect(find.byType(ProfileAvatarButton), findsOneWidget);

      await tester.tap(find.byType(ProfileAvatarButton));
      await _settle(tester);
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await _settle(tester);
      expect(find.byType(ProfileScreen), findsNothing);
      expect(find.byType(MyParcelsScreen), findsOneWidget);

      await _finishApp(tester);
    });
  });

  group('Arabic right-to-left at 360 x 760, 1.3x text', () {
    testWidgets('My parcels has no overflow', (tester) async {
      final l = await _pumpScreen(
        tester,
        const MyParcelsScreen(),
        _parcelsBackend(),
        locale: const Locale('ar'),
        device: _rtlPhone,
      );
      expect(
        Directionality.of(tester.element(find.byType(MyParcelsScreen))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, -1600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, 1600));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.parcelsFinished));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(DealHistoryController.keptFor);
    });

    testWidgets('My trips has no overflow', (tester) async {
      await _pumpScreen(
        tester,
        const MyTripsScreen(),
        _tripsBackend(),
        locale: const Locale('ar'),
        device: _rtlPhone,
      );
      expect(
        Directionality.of(tester.element(find.byType(MyTripsScreen))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(_verticalScroll.first, const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('screenshots', () {
    for (final language in const ['en', 'ar']) {
      testWidgets('My parcels in $language', (tester) async {
        final boundary = GlobalKey();
        await _pumpScreen(
          tester,
          const MyParcelsScreen(),
          _parcelsBackend(),
          locale: Locale(language),
          device: _phone,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'parcels-$language');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(DealHistoryController.keptFor);
      });

      testWidgets('My trips in $language', (tester) async {
        final boundary = GlobalKey();
        await _pumpScreen(
          tester,
          const MyTripsScreen(),
          _tripsBackend(),
          locale: Locale(language),
          device: _phone,
          captureBoundary: boundary,
        );
        expect(tester.takeException(), isNull);
        await saveUxScreenshot(tester, boundary, 'trips-$language');
      });
    }
  });
}

/// My parcels and My trips, as the matrix pumps them.
List<UxMatrixScreen> uxListsMatrixScreens() => [
  UxMatrixScreen(
    name: 'My parcels',
    pump: (tester, device, locale) async {
      await _pumpScreen(
        tester,
        const MatrixShell(currentIndex: 1, child: MyParcelsScreen()),
        _parcelsBackend(),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.parcelPayToPost),
  ),
  UxMatrixScreen(
    name: 'My trips',
    pump: (tester, device, locale) async {
      await _pumpScreen(
        tester,
        const MatrixShell(currentIndex: 2, child: MyTripsScreen()),
        _tripsBackend(),
        locale: locale,
        device: device,
      );
    },
    primary: (_, l, _) => find.widgetWithText(AppButton, l.actionOpen),
  ),
];
