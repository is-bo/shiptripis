/// Tests and screenshots for the approved travelers, chat-after-yes,
/// recipient, code-entry, and code-accepted screens.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/design/components/codes.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/features/deals/arrived_page.dart';
import 'package:shiptrip/features/deals/deal_parts.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/delivery_screen.dart';
import 'package:shiptrip/features/deals/recipient_screen.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/requests/discovery_screen.dart';
import 'package:shiptrip/features/requests/request_dates_sheet.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x780', size: Size(360, 780));
const _narrowAr = DeviceProfile(
  name: '320x640 @1.6',
  size: Size(320, 640),
  textScale: 1.6,
);
const _shortKeyboard = DeviceProfile(name: '360x640', size: Size(360, 640));

Map<String, dynamic> _place(int id, String name, String code) => {
  'id': id,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'country_code': code,
  'iata_code': null,
  'matching_locality_id': id,
};

Map<String, dynamic> _summary({
  Object? travelerAlerts = false,
  String pickup = 'Montréal',
  String pickupCode = 'CA',
  String delivery = 'Jijel',
  String deliveryCode = 'DZ',
}) => {
  'id': 5,
  'title': 'Medicine',
  'category': 'medicine',
  'chosen_reward_eur_cents': 2750,
  'boost_eur_cents': 0,
  'total_offered_reward_eur_cents': 2750,
  'actual_weight_kg': 0.5,
  'chargeable_weight_kg': 0.5,
  'pickup_place': _place(1, pickup, pickupCode),
  'delivery_place': _place(2, delivery, deliveryCode),
  'ready_window_start': '2026-12-25T08:00:00Z',
  'ready_window_end': '2026-12-25T12:00:00Z',
  'deadline_at': '2026-12-28T18:00:00Z',
  if (travelerAlerts != _omit) 'traveler_alerts': travelerAlerts,
};

const _omit = Object();

Map<String, dynamic> _traveler(int id, String name, {bool rated = true}) => {
  'id': 200 + id,
  'display_name': name,
  'identity_verified': true,
  'rating': rated
      ? {'state': 'rated', 'count': 12, 'average': 4.8}
      : {'state': 'new', 'count': 0, 'average': null},
  'completed_deliveries': rated ? 12 : 0,
};

Map<String, dynamic> _candidate({
  required int journeyId,
  required String name,
  bool rated = true,
  String from = 'Montréal',
  String fromCode = 'CA',
  String to = 'Jijel',
  String toCode = 'DZ',
  List<String> differences = const [],
  Map<String, dynamic>? routeDifference,
  Map<String, dynamic>? parcelUpdate,
  List<Map<String, dynamic>>? actions,
  Map<String, dynamic>? negotiation,
}) => {
  'journey_id': journeyId,
  'traveler': _traveler(journeyId, name, rated: rated),
  'route': {
    'stops': [
      {'place_id': 1, 'label': from, 'country_code': fromCode},
      {'place_id': 2, 'label': to, 'country_code': toCode},
    ],
    'segments': [
      {'journey_leg_id': journeyId, 'mode': 'FLIGHT'},
    ],
    'continues_before': false,
    'continues_after': false,
  },
  'route_fit': 'excellent',
  'timing_fit': 'comfortable',
  'differences': differences,
  'route_difference': routeDifference,
  'parcel_update': parcelUpdate,
  'departs_at': '2026-12-25T10:37:00Z',
  'arrives_at': '2026-12-25T23:50:00Z',
  'transfers': 0,
  'primary_mode': 'FLIGHT',
  'match_reasons': differences.isEmpty
      ? [
          {
            'code': 'has_room_for',
            'params': {'weight_kg': '0.5'},
          },
        ]
      : <Map<String, dynamic>>[],
  'caveats': <String>[],
  'proposal': differences.isEmpty
      ? {
          'journey_id': journeyId,
          'start_leg_id': journeyId,
          'end_leg_id': journeyId,
        }
      : null,
  'negotiation': negotiation,
  'actions':
      actions ??
      [
        {'code': 'view_journey', 'available': true},
        if (differences.isEmpty)
          {'code': 'propose_offer', 'available': true}
        else ...[
          {'code': 'propose_offer', 'available': false},
          {'code': 'update_parcel', 'available': parcelUpdate != null},
        ],
      ],
};

Map<String, dynamic> _page({
  String state = 'results',
  List<Map<String, dynamic>> results = const [],
  Object? travelerAlerts = false,
  int directTotal = 0,
}) => {
  'state': state,
  'sort': 'best_match',
  'request_status': 'open',
  'request': _summary(travelerAlerts: travelerAlerts),
  'page': {
    'limit': 10,
    'offset': 0,
    'total': results.length,
    'direct_total': directTotal,
    'has_more': false,
    'next_offset': null,
  },
  'results': results,
};

Map<String, dynamic> _partialDeliveryCandidate({
  String name = 'Test',
  String city = 'Algiers',
  int km = 238,
}) => _candidate(
  journeyId: 2,
  name: name,
  rated: false,
  to: city,
  differences: const ['delivery_city_differs'],
  routeDifference: {
    'pickup': null,
    'delivery': {'place': _place(20, city, 'DZ'), 'distance_km': km},
  },
  parcelUpdate: const {'delivery_place_id': 20},
);

Map<String, dynamic> _dealJson({
  required bool sender,
  String status = 'pickup_ready',
  bool withWindow = false,
  bool pickupConfirmed = false,
  bool deliveryConfirmed = false,
  bool canRevealPickup = false,
  bool canSubmitPickup = false,
  bool canSubmitDelivery = false,
  String? recipientName = 'Nadia B.',
  bool travelerCanViewCode = false,
}) {
  final senderId = sender ? 42 : 99;
  final travelerId = sender ? 99 : 42;
  return {
    'id': 7,
    'match_id': 55,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'journey_id': 30,
    'delivery_request_id': 5,
    'status': status,
    'activity_state': 'active',
    'is_legacy': false,
    'leg_allocations': <Object>[],
    'pickup_city': 'Montréal',
    'delivery_city': 'Algiers',
    'counterparty': {
      'id': sender ? travelerId : senderId,
      'name': sender ? 'Test' : 'Ismail',
      'photo': null,
      'public_profile_id': 'pub-1',
    },
    'parcel': {'title': 'Medicine', 'category': 'medicine', 'weight_kg': 0.5},
    'tracking_number': 'WSL-7K3M9QXD',
    'open_issue': false,
    'funded_at': '2026-12-20T09:00:00Z',
    'pickup_confirmed_at': pickupConfirmed ? '2026-12-25T11:00:00Z' : null,
    'delivery_confirmed_at': deliveryConfirmed ? '2026-12-25T23:55:00Z' : null,
    'protection_ends_at': deliveryConfirmed ? '2026-12-27T23:55:00Z' : null,
    'recipient': recipientName == null
        ? null
        : sender
        ? {
            'full_name': recipientName,
            'email': 'nadia@example.com',
            'communication_language': 'en',
            'revision': 1,
          }
        : pickupConfirmed
        ? {'full_name': recipientName, 'recorded': true}
        : {'recorded': true},
    'terms': {
      'currency': 'EUR',
      'sender_total_minor': 3355,
      'traveler_total_minor': 2750,
    },
    'route': {
      'journey_id': 30,
      'legs': [
        {
          'leg_id': 1,
          'position': 0,
          'mode': 'FLIGHT',
          'carries_parcel': true,
          'depart_at': '2026-12-25T10:37:00Z',
          'arrive_at': '2026-12-25T23:50:00Z',
          'origin': {
            'kind': 'place',
            'place_type': 'airport',
            'id': 1,
            'name': 'Montréal-Mirabel airport',
            'display_label': 'Montréal-Mirabel airport',
            'parent_name': 'Montréal',
            'country_code': 'CA',
          },
          'destination': {
            'kind': 'locality',
            'id': 2,
            'name': 'Algiers',
            'display_label': 'Algiers',
            'country_code': 'DZ',
          },
        },
      ],
      'handover_stops': [
        {
          'role': 'pickup',
          'position': 0,
          'window_start': withWindow ? '2026-12-25T08:00:00Z' : null,
          'window_end': withWindow ? '2026-12-25T09:00:00Z' : null,
          'handover_note': withWindow ? 'Meet at door 2' : '',
        },
      ],
    },
    'handover': {
      'deal_status': status,
      'pickup_confirmed_at': pickupConfirmed ? '2026-12-25T11:00:00Z' : null,
      'delivery_confirmed_at': deliveryConfirmed
          ? '2026-12-25T23:55:00Z'
          : null,
      'in_delivery_code_buffer': false,
      'can_reveal_pickup_code': canRevealPickup,
      'can_submit_pickup_code': canSubmitPickup,
      'can_reveal_delivery_code': false,
      'can_submit_delivery_code': canSubmitDelivery,
      'traveler_can_view_delivery_code': travelerCanViewCode,
    },
  };
}

Map<String, dynamic> _acceptedMatchJson({required bool sender}) => {
  'id': 55,
  'parcel_id': 5,
  'journey_id': 30,
  'sender_id': sender ? 42 : 99,
  'traveler_id': sender ? 99 : 42,
  'status': 'accepted',
  'deal_id': 7,
  'sender_name': sender ? 'Ismail' : 'Ismail',
  'traveler_name': 'Test',
  'parcel': {
    'id': 5,
    'title': 'Medicine',
    'category': 'medicine',
    'actual_weight_kg': 0.5,
    'origin': {'city': 'Montréal', 'country_code': 'CA'},
    'destination': {'city': 'Algiers', 'country_code': 'DZ'},
  },
  'latest_offer': {
    'id': 10,
    'status': 'accepted',
    'proposed_by_id': sender ? 42 : 99,
    'awaiting_party': null,
    'allowed_actions': <String>[],
    'traveler_reward_eur_cents': 2750,
    'platform_fee_eur_cents': 605,
    'sender_total_eur_cents': 3355,
    'traveler_total_eur_cents': 2750,
    'sender_total_with_boost_eur_cents': 3355,
    'boost_eur_cents': 0,
    'boost_traveler_bonus_eur_cents': 0,
    'boost_platform_fee_eur_cents': 0,
    'boost_terms_status': 'frozen',
    'created_at': '2026-12-24T10:00:00Z',
    'responded_at': '2026-12-24T10:05:00Z',
  },
};

FakeBackend _base(Map<String, dynamic> deal) => discoveryBackend()
  ..on('GET', '/api/me', FakeResponse(200, meFixture()))
  ..on('GET', '/api/deals/7', FakeResponse(200, deal))
  ..on(
    'GET',
    '/api/deals/7/problems',
    const FakeResponse(200, {
      'reports': <Object>[],
      'available_kinds': <Object>[],
    }),
  )
  ..on(
    'GET',
    '/api/deals/7/schedule-changes/active',
    const FakeResponse(200, <String, dynamic>{}),
  );

GoRoute _marker(String name, String path) => GoRoute(
  name: name,
  path: path,
  builder: (_, state) => Scaffold(
    body: Text(
      'route:$name:${state.pathParameters}:${state.uri.queryParameters}',
    ),
  ),
);

void main() {
  setUpAll(LocaleFormats.ensureInitialized);
  loadUxScreenshotFonts();

  group('Find Travelers', () {
    testWidgets('direct lead shows new card, no fit words, no alerts row', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/find-travelers',
          FakeResponse(
            200,
            _page(
              directTotal: 2,
              travelerAlerts: false,
              results: [
                _candidate(journeyId: 1, name: 'Karim'),
                _candidate(journeyId: 2, name: 'Sami'),
                _partialDeliveryCandidate(),
              ],
            ),
          ),
        );
      await pumpApp(
        tester,
        const DiscoveryScreen(requestId: 5),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.findTravelersCanTakeIt('Karim')), findsOneWidget);
      expect(
        find.text(l.findTravelersAsAsked('Montréal → Jijel')),
        findsOneWidget,
      );
      expect(find.text(l.findTravelersYouNeed('0.5')), findsOneWidget);
      expect(
        find.textContaining(l.findTravelersRouteFitExcellent),
        findsNothing,
      );
      expect(find.text(l.findTravelersAlso), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(l.findTravelersToAnotherCity),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(l.findTravelersToAnotherCity), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('delivery, pickup, dates, mixed, and non-update footers', (
      tester,
    ) async {
      final l = lookupL(const Locale('en'));
      var calls = 0;
      final backend = discoveryBackend()
        ..handle('GET', '/api/matches/find-travelers', (_) {
          calls++;
          return FakeResponse(
            200,
            calls == 1
                ? _page(results: [_partialDeliveryCandidate()])
                : _page(
                    directTotal: 1,
                    results: [
                      _candidate(journeyId: 2, name: 'Test', to: 'Algiers'),
                    ],
                  ),
          );
        })
        ..on(
          'PATCH',
          '/api/parcels/5',
          const FakeResponse(200, {'id': 5, 'status': 'open'}),
        );

      // Delivery-city difference: footer opens _UpdateParcelSheet directly.
      await pumpApp(
        tester,
        const DiscoveryScreen(requestId: 5),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l.findTravelersCanTakeItTo('Test', 'Algiers')),
        findsOneWidget,
      );
      expect(find.text(l.findTravelersNoOneToYet('Jijel')), findsOneWidget);
      expect(find.text(l.findTravelersNewOnWassla), findsOneWidget);
      expect(find.text(l.partialNotTitle('Algiers', 'Jijel')), findsOneWidget);
      expect(find.text(l.partialDeliveryApart(238, 'Algiers')), findsOneWidget);
      expect(find.text(l.findTravelersUpdateCaption('Test')), findsOneWidget);
      expect(find.text(l.findTravelersOrWait('Jijel')), findsOneWidget);

      await tester.tap(find.text(l.updateParcelDeliveryTo('Algiers')));
      await tester.pumpAndSettle();
      expect(find.text(l.updateParcelTitle), findsOneWidget);
      await tester.tap(find.text(l.updateParcelConfirm));
      await tester.pumpAndSettle();
      expect(backend.lastTo('PATCH', '/api/parcels/5')?.body, {
        'delivery_place_id': 20,
      });
      await tester.pumpWidget(const SizedBox.shrink());

      // Pickup-city difference.
      final pickupBackend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/find-travelers',
          FakeResponse(
            200,
            _page(
              results: [
                _candidate(
                  journeyId: 3,
                  name: 'Nadia',
                  from: 'Quebec',
                  differences: const ['pickup_city_differs'],
                  routeDifference: {
                    'pickup': {
                      'place': _place(10, 'Quebec', 'CA'),
                      'distance_km': 250,
                    },
                    'delivery': null,
                  },
                  parcelUpdate: const {'pickup_place_id': 10},
                ),
              ],
            ),
          ),
        );
      await pumpApp(
        tester,
        const DiscoveryScreen(requestId: 5),
        container: containerFor(pickupBackend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l.findTravelersCanTakeItFrom('Nadia', 'Quebec')),
        findsOneWidget,
      );
      expect(find.text(l.findTravelersNoOneFitsYet), findsOneWidget);
      expect(
        find.text(l.partialNotTitle('Quebec', 'Montréal')),
        findsOneWidget,
      );
      expect(find.text(l.partialPickupApart(250, 'Quebec')), findsOneWidget);
      expect(find.text(l.updateParcelPickupTo('Quebec')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      // Dates-only difference.
      final datesBackend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/find-travelers',
          FakeResponse(
            200,
            _page(
              results: [
                _candidate(
                  journeyId: 4,
                  name: 'Omar',
                  differences: const ['delivery_before_deadline'],
                  parcelUpdate: const {'deadline_at': '2026-12-30T18:00:00Z'},
                ),
              ],
            ),
          ),
        );
      await pumpApp(
        tester,
        const DiscoveryScreen(requestId: 5),
        container: containerFor(datesBackend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l.findTravelersCanTakeItOtherDates('Omar')),
        findsOneWidget,
      );
      expect(find.text(l.partialDeadline), findsOneWidget);
      expect(find.text(l.updateParcelDates), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      // Mixed differences with no update_parcel and no other action -> no footer button.
      final mixedBackend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/find-travelers',
          FakeResponse(
            200,
            _page(
              results: [
                _candidate(
                  journeyId: 5,
                  name: 'Lina',
                  differences: const [
                    'pickup_city_differs',
                    'delivery_city_differs',
                  ],
                  actions: const [
                    {'code': 'view_journey', 'available': true},
                  ],
                ),
              ],
            ),
          ),
        );
      await pumpApp(
        tester,
        const DiscoveryScreen(requestId: 5),
        container: containerFor(mixedBackend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l.findTravelersCanTakeItChanges('Lina')),
        findsOneWidget,
      );
      expect(find.byType(AppButton), findsNothing);
    });

    testWidgets('nobody yet opens RequestDatesSheet and supports refresh', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/find-travelers',
          FakeResponse(200, _page(state: 'no_candidates')),
        );
      await pumpApp(
        tester,
        const DiscoveryScreen(requestId: 5),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.findTravelersNobodyTitle), findsOneWidget);
      expect(find.text(l.findTravelersNobodySubtitle), findsOneWidget);
      expect(find.text('Medicine'), findsOneWidget);
      expect(find.text(l.findTravelersAlertTitle), findsOneWidget);
      expect(find.text(l.findTravelersMoreTimeTitle), findsOneWidget);
      expect(find.byType(RefreshIndicator), findsOneWidget);

      await tester.tap(find.text(l.findTravelersMoreTimeTitle));
      await tester.pumpAndSettle();
      expect(find.byType(RequestDatesSheet), findsOneWidget);
    });

    testWidgets(
      'alert switch turns on, off, reverts on failure, hides on null',
      (tester) async {
        var fail = false;
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(
              200,
              _page(state: 'no_candidates', travelerAlerts: false),
            ),
          )
          ..handle('PUT', '/api/parcels/5/traveler-alerts', (req) {
            if (fail) {
              return const FakeResponse(500, {'code': 'server_error'});
            }
            final on = req.body['on'] as bool;
            return FakeResponse(200, {'traveler_alerts': on});
          });
        await pumpApp(
          tester,
          const DiscoveryScreen(requestId: 5),
          container: containerFor(backend),
          device: _phone,
        );
        await tester.pumpAndSettle();

        bool sw() =>
            tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;
        expect(sw(), isFalse);
        await tester.tap(find.byType(SwitchListTile));
        await tester.pumpAndSettle();
        expect(sw(), isTrue);
        await tester.tap(find.byType(SwitchListTile));
        await tester.pumpAndSettle();
        expect(sw(), isFalse);

        fail = true;
        await tester.tap(find.byType(SwitchListTile));
        await tester.pumpAndSettle();
        expect(sw(), isFalse);

        // null hides the row.
        final nullBackend = discoveryBackend()
          ..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(
              200,
              _page(state: 'no_candidates', travelerAlerts: null),
            ),
          );
        await pumpApp(
          tester,
          const DiscoveryScreen(requestId: 5),
          container: containerFor(nullBackend),
          device: _phone,
        );
        await tester.pumpAndSettle();
        expect(find.byType(SwitchListTile), findsNothing);
      },
    );

    testWidgets('discovery.trip_fits_request wires inbox, push, and live', (
      tester,
    ) async {
      expect(
        NotificationChannel.parse('discovery.trip_fits_request'),
        NotificationChannel.discoveryTripFitsRequest,
      );
      final dest = AppNotification.fromJson({
        'id': 1,
        'channel': 'discovery.trip_fits_request',
        'payload': {'request_id': 5, 'journey_id': 9},
      }).destination;
      expect(dest, isA<OpenTravelerInterest>());
      final open = dest! as OpenTravelerInterest;
      expect(open.requestId, 5);
      expect(open.journeyId, 9);
      expect(
        pushLocation({
          'channel': 'discovery.trip_fits_request',
          'request_id': '5',
          'journey_id': '9',
        }),
        '/requests/5/discovery?journey=9',
      );
      expect(
        resourcesForLiveEvent('discovery.trip_fits_request', {
          'request_id': 5,
          'journey_id': 9,
        }),
        contains(const LiveResource.notifications()),
      );

      final backend = discoveryBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/notifications',
          const FakeResponse(200, {
            'count': 1,
            'next': null,
            'results': [
              {
                'id': 11,
                'channel': 'discovery.trip_fits_request',
                'title': 'A new trip fits your parcel',
                'payload': {'request_id': 5, 'journey_id': 9},
                'created_at': '2026-12-24T12:00:00Z',
              },
            ],
          }),
        )
        ..on(
          'GET',
          '/api/notifications/unread-count',
          const FakeResponse(200, {'count': 1}),
        );
      await pumpApp(
        tester,
        const NotificationsScreen(),
        container: containerFor(backend),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(find.text('A new trip fits your parcel'), findsOneWidget);
    });

    testWidgets('parcels waiting for a new trip open the parcels that fit it', (
      tester,
    ) async {
      const channel = 'discovery.requests_waiting';
      final row = {
        'id': 12,
        'channel': channel,
        'title': '3 parcels fit your trip',
        'payload': {'journey_id': 9, 'count': 3},
        'created_at': '2026-12-25T12:00:00Z',
      };
      expect(
        NotificationChannel.parse(channel),
        NotificationChannel.discoveryRequestsWaiting,
      );
      final open = AppNotification.fromJson(row).destination;
      expect((open! as OpenTripRequests).journeyId, 9);
      expect(
        pushLocation({'channel': channel, 'journey_id': '9'}),
        '/journeys/9/requests',
      );
      expect(pushLocation({'channel': channel}), '/notifications');
      expect(
        resourcesForLiveEvent(channel, {'journey_id': 9}),
        contains(const LiveResource.notifications()),
      );
    });
  });

  group('Chat after yes', () {
    testWidgets('accepted offer opens chat first with delivery link below', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/matches/55',
          FakeResponse(200, _acceptedMatchJson(sender: true)),
        )
        ..on('GET', '/api/deals/7', FakeResponse(200, _dealJson(sender: true)));
      await pumpApp(
        tester,
        const NegotiationScreen(matchId: 55),
        container: containerFor(backend),
        device: _phone,
        routed: true,
        extraRoutes: [
          _marker(Routes.chatThread, '/chat/thread/:matchId'),
          _marker(Routes.deal, '/deals/:id'),
        ],
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));

      expect(find.text(l.offerSaidYes('Test')), findsOneWidget);
      expect(find.text(l.offerAgreeWhereWhen), findsOneWidget);
      await tester.tap(find.widgetWithText(AppButton, l.chatWith('Test')));
      await tester.pumpAndSettle();
      expect(find.textContaining('route:${Routes.chatThread}'), findsOneWidget);
      expect(find.textContaining('dealId: 7'), findsOneWidget);
    });

    testWidgets('collecting flips primary button on time and hides row chat', (
      tester,
    ) async {
      final l = lookupL(const Locale('en'));
      for (final sender in [true, false]) {
        final name = sender ? 'Test' : 'Ismail';
        final meetLabel = sender
            ? l.readyWithSender(name)
            : l.readyWithTraveler(name);
        for (final withWindow in [false, true]) {
          await pumpApp(
            tester,
            const DealScreen(dealId: 7),
            container: containerFor(
              _base(
                _dealJson(
                  sender: sender,
                  withWindow: withWindow,
                  canRevealPickup: sender,
                  canSubmitPickup: !sender,
                ),
              ),
            ),
            device: _phone,
            routed: true,
            extraRoutes: [_marker(Routes.chatThread, '/chat/thread/:matchId')],
          );
          await tester.pumpAndSettle();

          final chatFinder = find.widgetWithText(AppButton, l.chatWith(name));
          final meetFinder = find.widgetWithText(AppButton, meetLabel);
          expect(chatFinder, findsOneWidget);
          expect(meetFinder, findsOneWidget);
          expect(find.widgetWithText(AppButton, l.dealChatPill), findsNothing);
          if (!withWindow) {
            expect(find.text(l.readyAgreeTime), findsOneWidget);
            expect(find.text(l.readyAgreePlace), findsOneWidget);
            expect(
              tester.getTopLeft(chatFinder).dy,
              lessThan(tester.getTopLeft(meetFinder).dy),
            );
          } else {
            expect(
              tester.getTopLeft(meetFinder).dy,
              lessThan(tester.getTopLeft(chatFinder).dy),
            );
          }
          await tester.tap(chatFinder);
          await tester.pumpAndSettle();
          expect(
            find.textContaining('route:${Routes.chatThread}'),
            findsOneWidget,
          );
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }

      // No server action -> chat button alone.
      await pumpApp(
        tester,
        const DealScreen(dealId: 7),
        container: containerFor(_base(_dealJson(sender: true))),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppButton, l.chatWith('Test')),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(AppButton, l.readyWithSender('Test')),
        findsNothing,
      );
    });

    testWidgets('PersonRow shows 48 px pill outside collecting', (
      tester,
    ) async {
      final deal = Deal.fromJson(_dealJson(sender: true));
      await pumpApp(
        tester,
        Scaffold(
          body: AppRowCard(children: [PersonRow(deal: deal, isSender: true)]),
        ),
        device: _phone,
      );
      await tester.pumpAndSettle();
      final pill = find.widgetWithText(
        AppButton,
        lookupL(const Locale('en')).dealChatPill,
      );
      expect(pill, findsOneWidget);
      expect(tester.getSize(pill).height, greaterThanOrEqualTo(48));

      await pumpApp(
        tester,
        Scaffold(
          body: AppRowCard(
            children: [PersonRow(deal: deal, isSender: true, showChat: false)],
          ),
        ),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(pill, findsNothing);
    });
  });

  group('Recipient and code', () {
    testWidgets('locked keeps steps and hides shield hint', (tester) async {
      final l = lookupL(const Locale('en'));
      await pumpApp(
        tester,
        const RecipientScreen(dealId: 7),
        container: containerFor(
          _base(_dealJson(sender: true, pickupConfirmed: true)),
        ),
        device: _phone,
      );
      await tester.pumpAndSettle();
      expect(find.text(l.recipientStepEmailTitle), findsOneWidget);
      expect(find.text(l.recipientStepTypeTitle('Test')), findsOneWidget);
      expect(find.text(l.recipientNeverGiveToTraveler('Test')), findsNothing);
    });

    testWidgets('keyboard open on 360x640 keeps tiles and button visible', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const DeliveryScreen(dealId: 7),
        container: containerFor(
          _base(
            _dealJson(
              sender: false,
              status: 'delivery_ready',
              pickupConfirmed: true,
              canSubmitDelivery: true,
            ),
          ),
        ),
        device: _shortKeyboard,
        keyboardInset: 260,
      );
      await tester.pumpAndSettle();
      final l = lookupL(const Locale('en'));
      await tester.ensureVisible(find.byType(CodeTiles));
      await tester.pumpAndSettle();
      final visibleBottom = 640.0 - 260.0;
      expect(
        tester.getBottomLeft(find.byType(CodeTiles)).dy,
        lessThanOrEqualTo(visibleBottom),
      );
      expect(
        tester
            .getBottomLeft(find.widgetWithText(AppButton, l.codeMoreToType(8)))
            .dy,
        lessThanOrEqualTo(visibleBottom),
      );
    });
  });

  group('320 px Arabic @1.6 overflow checks', () {
    final pages = <(String, Widget Function(), FakeBackend Function())>[
      (
        'direct',
        () => const DiscoveryScreen(requestId: 5),
        () => discoveryBackend()
          ..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(
              200,
              _page(
                directTotal: 1,
                results: [_candidate(journeyId: 1, name: 'Karim')],
              ),
            ),
          ),
      ),
      (
        'partial',
        () => const DiscoveryScreen(requestId: 5),
        () => discoveryBackend()
          ..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(200, _page(results: [_partialDeliveryCandidate()])),
          ),
      ),
      (
        'nobody',
        () => const DiscoveryScreen(requestId: 5),
        () => discoveryBackend()
          ..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(200, _page(state: 'no_candidates')),
          ),
      ),
      (
        'accepted',
        () => const NegotiationScreen(matchId: 55),
        () => discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/matches/55',
            FakeResponse(200, _acceptedMatchJson(sender: true)),
          )
          ..on(
            'GET',
            '/api/deals/7',
            FakeResponse(200, _dealJson(sender: true)),
          ),
      ),
      (
        'collecting',
        () => const DealScreen(dealId: 7),
        () => _base(_dealJson(sender: true, canRevealPickup: true)),
      ),
      (
        'PersonRow',
        () => Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppRowCard(
                children: [
                  PersonRow(
                    deal: Deal.fromJson(_dealJson(sender: true)),
                    isSender: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        discoveryBackend,
      ),
      (
        'recipient',
        () => const RecipientScreen(dealId: 7),
        () => _base(_dealJson(sender: true)),
      ),
      (
        'code entry',
        () => const DeliveryScreen(dealId: 7),
        () => _base(
          _dealJson(
            sender: false,
            status: 'delivery_ready',
            pickupConfirmed: true,
            canSubmitDelivery: true,
          ),
        ),
      ),
      (
        'accepted',
        () => CodeAcceptedPage(
          deal: Deal.fromJson(
            _dealJson(
              sender: false,
              status: 'protection_window',
              pickupConfirmed: true,
              deliveryConfirmed: true,
            ),
          ),
          code: '7KQP93FM',
          onDone: () {},
        ),
        () => _base(_dealJson(sender: false)),
      ),
    ];

    for (final (name, build, makeBackend) in pages) {
      testWidgets('$name holds at 320 px Arabic 1.6', (tester) async {
        await pumpApp(
          tester,
          build(),
          container: containerFor(makeBackend()),
          locale: const Locale('ar'),
          device: _narrowAr,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group('screenshots', () {
    for (final lang in const ['en', 'ar']) {
      final locale = Locale(lang);
      Future<void> shot(
        WidgetTester tester,
        String name,
        Widget screen,
        FakeBackend backend, {
        Future<void> Function(WidgetTester)? afterPump,
      }) async {
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          screen,
          container: containerFor(backend),
          locale: locale,
          device: _phone,
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        if (afterPump != null) {
          await afterPump(tester);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: name);
        await saveUxScreenshot(tester, boundary, '$name-$lang');
        await tester.pumpWidget(const SizedBox.shrink());
      }

      testWidgets('new screens $lang', (tester) async {
        await shot(
          tester,
          'travelers-partial',
          const DiscoveryScreen(requestId: 5),
          discoveryBackend()..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(200, _page(results: [_partialDeliveryCandidate()])),
          ),
        );
        await shot(
          tester,
          'travelers-direct',
          const DiscoveryScreen(requestId: 5),
          discoveryBackend()..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(
              200,
              _page(
                directTotal: 1,
                results: [
                  _candidate(journeyId: 1, name: 'Karim'),
                  _partialDeliveryCandidate(),
                ],
              ),
            ),
          ),
        );
        await shot(
          tester,
          'travelers-nobody',
          const DiscoveryScreen(requestId: 5),
          discoveryBackend()..on(
            'GET',
            '/api/matches/find-travelers',
            FakeResponse(200, _page(state: 'no_candidates')),
          ),
        );
        await shot(
          tester,
          'after-yes',
          const NegotiationScreen(matchId: 55),
          discoveryBackend()
            ..on('GET', '/api/me', FakeResponse(200, meFixture()))
            ..on(
              'GET',
              '/api/matches/55',
              FakeResponse(200, _acceptedMatchJson(sender: true)),
            )
            ..on(
              'GET',
              '/api/deals/7',
              FakeResponse(200, _dealJson(sender: true)),
            ),
        );
        await shot(
          tester,
          'collecting-sender',
          const DealScreen(dealId: 7),
          _base(_dealJson(sender: true, canRevealPickup: true)),
        );
        await shot(
          tester,
          'collecting-traveler',
          const DealScreen(dealId: 7),
          _base(_dealJson(sender: false, canSubmitPickup: true)),
        );
        await shot(
          tester,
          'recipient-steps',
          const RecipientScreen(dealId: 7),
          _base(_dealJson(sender: true)),
        );
        await shot(
          tester,
          'delivery-code',
          const DeliveryScreen(dealId: 7),
          _base(
            _dealJson(
              sender: false,
              status: 'delivery_ready',
              pickupConfirmed: true,
              canSubmitDelivery: true,
            ),
          ),
          afterPump: (t) => t.enterText(find.byType(TextField), '7KQ'),
        );

        var confirmed = false;
        final acceptBackend = discoveryBackend()
          ..on('GET', '/api/me', FakeResponse(200, meFixture()))
          ..on(
            'GET',
            '/api/deals/7/problems',
            const FakeResponse(200, {
              'reports': <Object>[],
              'available_kinds': <Object>[],
            }),
          )
          ..handle(
            'GET',
            '/api/deals/7',
            (_) => FakeResponse(
              200,
              _dealJson(
                sender: false,
                status: confirmed ? 'protection_window' : 'delivery_ready',
                pickupConfirmed: true,
                deliveryConfirmed: confirmed,
                canSubmitDelivery: !confirmed,
              ),
            ),
          )
          ..handle('POST', '/api/deals/7/handover/delivery', (_) {
            confirmed = true;
            return const FakeResponse(200, {
              'deal_id': 7,
              'kind': 'delivery',
              'status': 'protection_window',
              'changed': true,
            });
          });
        await shot(
          tester,
          'code-accepted',
          const DeliveryScreen(dealId: 7),
          acceptBackend,
          afterPump: (t) async {
            await t.enterText(find.byType(TextField), '7KQP93FM');
            await t.pumpAndSettle();
            await t.tap(
              find.widgetWithText(
                AppButton,
                lookupL(locale).deliveryConfirmAction,
              ),
            );
          },
        );
      });
    }
  });
}
