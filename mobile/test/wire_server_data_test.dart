/// Regression tests for the server data wired into the mobile screens:
/// W1 (deal list summaries & Home), W2 (public parcel card photos & laziness),
/// W3 (match parcel window, deadline & photo), W4 (trip list last_progress).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/route.dart';
import 'package:shiptrip/design/earth.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/find_travelers.dart';
import 'package:shiptrip/domain/journey.dart';
import 'package:shiptrip/domain/offer.dart';
import 'package:shiptrip/domain/progress.dart';
import 'package:shiptrip/domain/public_discovery.dart';
import 'package:shiptrip/features/common/parcel_photo.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/discovery/discovery_actions.dart';
import 'package:shiptrip/features/discovery/person_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/offers/negotiation_screen.dart';
import 'package:shiptrip/features/parcels/my_parcels_screen.dart';
import 'package:shiptrip/features/trips/my_trips_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _phone = DeviceProfile(name: '360x760', size: Size(360, 760));
final _depart = DateTime.utc(2026, 12, 22, 10);
final _arrive = DateTime.utc(2026, 12, 22, 13);

Map<String, dynamic> _end(String name, String country, String zone) => {
  'kind': 'place',
  'id': country == 'FR' ? 1 : 2,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'country_code': country,
  'time_zone': zone,
};

Map<String, dynamic> _richDeal({
  int id = 1,
  int senderId = 42,
  int travelerId = 99,
  int? requestId = 12,
  int? journeyId,
  int? photoId = 501,
  bool withSummary = true,
  String status = 'in_transit',
}) => {
  'id': id,
  'sender_id': senderId,
  'traveler_id': travelerId,
  'status': status,
  'activity_state': 'active',
  'is_legacy': false,
  'leg_allocations': <Object>[],
  'delivery_request_id': ?requestId,
  'journey_id': ?journeyId,
  'pickup_city': 'Paris',
  'delivery_city': 'Algiers',
  if (withSummary) 'pickup_country_code': 'FR',
  if (withSummary) 'delivery_country_code': 'DZ',
  if (withSummary)
    'legs': [
      {
        'leg_id': 1,
        'position': 0,
        'mode': 'FLIGHT',
        'depart_at': _depart.toIso8601String(),
        'arrive_at': _arrive.toIso8601String(),
        'origin': _end('Paris', 'FR', 'Europe/Paris'),
        'destination': _end('Algiers', 'DZ', 'Africa/Algiers'),
        'carries_parcel': true,
      },
    ],
  'counterparty': {
    'id': senderId == 42 ? travelerId : senderId,
    'name': senderId == 42 ? 'Karim' : 'Amina',
    if (withSummary) 'rating': {'state': 'rated', 'count': 4, 'average': 4.8},
    if (withSummary) 'completed_deliveries': 12,
    if (withSummary) 'identity_verified': true,
  },
  'parcel': {
    'title': 'Winter clothes',
    'category': 'clothing',
    'weight_kg': 2.5,
    if (withSummary) 'item_photo_media_id': photoId,
  },
  'attention': {
    'can_reveal_pickup_code': false,
    'can_submit_pickup_code': false,
    'can_reveal_delivery_code': false,
    'can_submit_delivery_code': false,
    'can_rate': false,
  },
};

Map<String, dynamic> _place(int id, String name, String cc, String zone) => {
  'id': id,
  'country_code': cc,
  'place_type': 'locality',
  'name': name,
  'display_label': name,
  'time_zone': zone,
  'matching_locality': {'id': id, 'name': name},
};

Map<String, dynamic> _journeyJson({
  int id = 5,
  String status = 'in_progress',
  Map<String, dynamic>? lastProgress,
  bool multiLeg = false,
}) => {
  'id': id,
  'traveler_id': 42,
  'status': status,
  'start_place': _place(1, 'Paris', 'FR', 'Europe/Paris'),
  'destination_place': _place(
    multiLeg ? 3 : 2,
    multiLeg ? 'Jijel' : 'Algiers',
    'DZ',
    'Africa/Algiers',
  ),
  'legs': [
    {
      'id': 1,
      'position': 0,
      'mode': 'FLIGHT',
      'depart_at': _depart.toIso8601String(),
      'arrive_at': _arrive.toIso8601String(),
      'origin_place': _place(1, 'Paris', 'FR', 'Europe/Paris'),
      'destination_place': _place(2, 'Algiers', 'DZ', 'Africa/Algiers'),
    },
    if (multiLeg)
      {
        'id': 2,
        'position': 1,
        'mode': 'DRIVE',
        'depart_at': _arrive.add(const Duration(hours: 2)).toIso8601String(),
        'arrive_at': _arrive.add(const Duration(hours: 6)).toIso8601String(),
        'origin_place': _place(2, 'Algiers', 'DZ', 'Africa/Algiers'),
        'destination_place': _place(3, 'Jijel', 'DZ', 'Africa/Algiers'),
      },
  ],
  'last_progress': lastProgress,
};

Map<String, dynamic> _matchJson({
  bool withParcelData = true,
  int? photoId = 501,
}) => {
  'id': 77,
  'parcel_id': 12,
  'journey_id': 21,
  'start_leg_id': 31,
  'end_leg_id': 32,
  'deal_id': null,
  'sender_id': 99,
  'traveler_id': 42,
  'sender_name': 'Sarah',
  'traveler_name': 'Amina',
  'status': 'pending',
  'tracking_number': 'WSL-7K3M9QXD',
  'latest_offer': {
    'id': 10,
    'match': 77,
    'status': 'pending',
    'proposed_by_id': 99,
    'awaiting_user_id': 42,
    'traveler_reward_eur_cents': 2000,
    'traveler_total_eur_cents': 2000,
    'sender_total_eur_cents': 2300,
    'sender_total_with_boost_eur_cents': 2300,
    'expires_at': DateTime.utc(2026, 12, 23, 10).toIso8601String(),
    'allowed_actions': {
      'can_accept': true,
      'can_decline': true,
      'can_withdraw': false,
      'can_confirm_total': false,
    },
  },
  'parcel': {
    'id': 12,
    'kind': 'delivery',
    'title': 'Winter clothes',
    'category': 'clothing',
    'actual_weight_kg': '2.50',
    if (withParcelData) 'ready_window_start': '2026-12-23T08:00:00Z',
    if (withParcelData) 'ready_window_end': '2026-12-23T12:00:00Z',
    if (withParcelData) 'deadline_at': '2026-12-28T18:00:00Z',
    if (withParcelData) 'item_photo_media_id': photoId,
    'origin': {
      'id': 1,
      'name': 'Paris',
      'display_label': 'Paris',
      'place_type': 'locality',
      'country_code': 'FR',
      'iata_code': null,
      if (withParcelData) 'time_zone': 'Europe/Paris',
    },
    'destination': {
      'id': 2,
      'name': 'Algiers',
      'display_label': 'Algiers',
      'place_type': 'locality',
      'country_code': 'DZ',
      'iata_code': null,
      if (withParcelData) 'time_zone': 'Africa/Algiers',
    },
  },
};

Map<String, dynamic> _signedUrl(String url) => {'url': url, 'expires_in': 300};

void main() {
  group('Domain parsing', () {
    test('Deal parses summary fields and leaves missing fields null', () {
      final full = Deal.fromJson(_richDeal());
      expect(full.pickupCountryCode, 'FR');
      expect(full.deliveryCountryCode, 'DZ');
      expect(full.legs, hasLength(1));
      expect(full.legs!.first.departAt, _depart.toLocal());
      expect(full.parcel?.itemPhotoMediaId, 501);
      expect(full.counterparty?.rating?.state, TravelerRatingState.rated);
      expect(full.counterparty?.rating?.average, 4.8);
      expect(full.counterparty?.completedDeliveries, 12);
      expect(full.counterparty?.identityVerified, isTrue);

      final bare = Deal.fromJson(_richDeal(withSummary: false));
      expect(bare.pickupCountryCode, isNull);
      expect(bare.deliveryCountryCode, isNull);
      expect(bare.legs, isNull);
      expect(bare.parcel?.itemPhotoMediaId, isNull);
      expect(bare.counterparty?.rating, isNull);
      expect(bare.counterparty?.completedDeliveries, isNull);
      expect(bare.counterparty?.identityVerified, isNull);
    });

    test('RequestCard parses item_photo_media_id when present', () {
      final member = RequestCard.fromJson({
        ...requestCardFixture(1),
        'item_photo_media_id': 77,
      });
      final guest = RequestCard.fromJson(requestCardFixture(2));
      expect(member.itemPhotoMediaId, 77);
      expect(guest.itemPhotoMediaId, isNull);
    });

    test('MatchParcel parses window, deadline and photo id', () {
      final rich = Match.fromJson(_matchJson()).parcel!;
      expect(rich.readyWindowStart, DateTime.utc(2026, 12, 23, 8).toLocal());
      expect(rich.readyWindowEnd, DateTime.utc(2026, 12, 23, 12).toLocal());
      expect(rich.deadlineAt, DateTime.utc(2026, 12, 28, 18).toLocal());
      expect(rich.itemPhotoMediaId, 501);
      expect(rich.origin?.timeZone, 'Europe/Paris');
      expect(rich.destination?.timeZone, 'Africa/Algiers');

      final bare = Match.fromJson(_matchJson(withParcelData: false)).parcel!;
      expect(bare.readyWindowStart, isNull);
      expect(bare.readyWindowEnd, isNull);
      expect(bare.deadlineAt, isNull);
      expect(bare.itemPhotoMediaId, isNull);
      expect(bare.origin?.timeZone, isNull);
      expect(bare.destination?.timeZone, isNull);
    });

    test('Journey parses last_progress', () {
      final departed = Journey.fromJson(
        _journeyJson(
          lastProgress: {
            'leg_id': 1,
            'position': 0,
            'kind': 'departed',
            'confirmed_at': '2026-12-22T10:05:00Z',
          },
        ),
      );
      expect(departed.lastProgress?.legId, 1);
      expect(departed.lastProgress?.position, 0);
      expect(departed.lastProgress?.kind, ProgressKind.departed);
      expect(Journey.fromJson(_journeyJson()).lastProgress, isNull);
    });
  });

  group('W1: Delivery lists and Home', () {
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      testWidgets('My parcels shows summary data (${locale.languageCode})', (
        tester,
      ) async {
        final backend = discoveryBackend()
          ..on('GET', '/api/deals', FakeResponse(200, [_richDeal()]))
          ..on(
            'GET',
            '/api/parcels/12/media/501/url',
            FakeResponse(200, _signedUrl('https://storage.invalid/item.jpg')),
          );
        await pumpDiscovery(
          tester,
          const MyParcelsScreen(),
          backend,
          device: _phone,
          locale: locale,
        );
        expect(tester.takeException(), isNull);
        final route = tester.widget<RouteSummary>(find.byType(RouteSummary));
        expect(route.fromCountry, 'FR');
        expect(route.toCountry, 'DZ');
        expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
        expect(find.byIcon(Icons.star_rounded), findsOneWidget);
        expect(
          find.textContaining(locale.languageCode == 'ar' ? '4,8' : '4.8'),
          findsOneWidget,
        );
        expect(
          backend.to('GET', '/api/parcels/12/media/501/url'),
          hasLength(1),
        );
      });
    }

    testWidgets('My parcels without summary data leaves no holes', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [_richDeal(withSummary: false)]),
        );
      await pumpDiscovery(
        tester,
        const MyParcelsScreen(),
        backend,
        device: _phone,
      );
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.verified_rounded), findsNothing);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
      expect(backend.to('GET', '/api/parcels/12/media/501/url'), isEmpty);
    });

    testWidgets('My trips unlinked deal shows summary data', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/deals',
          FakeResponse(200, [_richDeal(senderId: 99, travelerId: 42)]),
        )
        ..on(
          'GET',
          '/api/parcels/12/media/501/url',
          FakeResponse(200, _signedUrl('https://storage.invalid/item.jpg')),
        );
      await pumpDiscovery(
        tester,
        const MyTripsScreen(),
        backend,
        device: _phone,
      );
      expect(tester.takeException(), isNull);
      final route = tester.widget<RouteSummary>(find.byType(RouteSummary));
      expect(route.fromCountry, 'FR');
      expect(route.toCountry, 'DZ');
      expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      expect(backend.to('GET', '/api/parcels/12/media/501/url'), hasLength(1));
    });

    for (final locale in [const Locale('en'), const Locale('ar')]) {
      testWidgets(
        'Home renders Earth, trust and photo from summary even if detail fails (${locale.languageCode})',
        (tester) async {
          final backend = discoveryBackend()
            ..on('GET', '/api/deals', FakeResponse(200, [_richDeal()]))
            ..on(
              'GET',
              '/api/deals/1',
              const FakeResponse(500, {'detail': 'boom'}),
            )
            ..on(
              'GET',
              '/api/parcels/12/media/501/url',
              FakeResponse(200, _signedUrl('https://storage.invalid/item.jpg')),
            );
          await pumpDiscovery(
            tester,
            const HomeScreen(),
            backend,
            device: _phone,
            locale: locale,
            now: () => _depart.add(const Duration(minutes: 90)),
          );
          expect(tester.takeException(), isNull);
          expect(find.byType(EarthEdge), findsOneWidget);
          expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
          expect(find.byIcon(Icons.star_rounded), findsOneWidget);
          expect(
            backend.to('GET', '/api/parcels/12/media/501/url'),
            hasLength(1),
          );
        },
      );
    }
  });

  group('W2: Public parcel cards', () {
    testWidgets(
      'member cards fetch photos only for visible rows; missing id fetches none',
      (tester) async {
        final cards = [
          for (var i = 1; i <= 15; i++)
            {
              ...requestCardFixture(i, title: 'Parcel $i'),
              if (i != 2) 'item_photo_media_id': 500 + i,
            },
        ];
        final backend = discoveryBackend()
          ..on('GET', '/api/discovery/requests', discoveryPage(cards))
          ..handle('GET', '/api/parcels/1/media/501/url', (_) {
            return FakeResponse(
              200,
              _signedUrl('https://storage.invalid/1.jpg'),
            );
          })
          ..handle('GET', '/api/parcels/15/media/515/url', (_) {
            return FakeResponse(
              200,
              _signedUrl('https://storage.invalid/15.jpg'),
            );
          });
        await pumpDiscovery(
          tester,
          const BrowseRequestsScreen(),
          backend,
          device: _phone,
        );
        expect(tester.takeException(), isNull);
        expect(backend.to('GET', '/api/parcels/1/media/501/url'), hasLength(1));
        expect(backend.to('GET', '/api/parcels/2/media/502/url'), isEmpty);
        expect(
          backend.to('GET', '/api/parcels/15/media/515/url'),
          isEmpty,
          reason: 'off-screen row must not request a signed photo URL',
        );
      },
    );

    testWidgets('guest cards never request photo URLs', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/requests',
          discoveryPage([
            {...requestCardFixture(1), 'item_photo_media_id': 501},
          ]),
        );
      await pumpDiscovery(
        tester,
        const BrowseRequestsScreen(),
        backend,
        guest: true,
        device: _phone,
      );
      expect(tester.takeException(), isNull);
      expect(backend.to('GET', '/api/parcels/1/media/501/url'), isEmpty);
    });

    testWidgets('PersonScreen loads request cards lazily', (tester) async {
      final requests = [
        for (var i = 1; i <= 15; i++)
          {
            ...requestCardFixture(i, title: 'Parcel $i'),
            'item_photo_media_id': 500 + i,
          },
      ];
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/people/pub-1',
          FakeResponse(200, {
            'profile': {
              'public_id': 'pub-1',
              'person': {
                'display_name': 'Yacine',
                'identity_verified': true,
                'rating': {'state': 'unrated', 'count': 0, 'average': null},
                'completed_deliveries': 0,
              },
              'usual_routes': <Object>[],
            },
            'trips': <Object>[],
            'requests': requests,
          }),
        );
      await pumpDiscovery(
        tester,
        const PersonScreen(profileId: 'pub-1'),
        backend,
        device: _phone,
      );
      expect(tester.takeException(), isNull);
      expect(
        backend.to('GET', '/api/parcels/15/media/515/url'),
        isEmpty,
        reason: 'off-screen row on person page must not request photo URL',
      );
    });

    testWidgets(
      'request preview shows photo head from card while detail fails',
      (tester) async {
        final card = RequestCard.fromJson({
          ...requestCardFixture(1),
          'item_photo_media_id': 501,
        });
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/parcels/1',
            const FakeResponse(500, {'detail': 'boom'}),
          )
          ..on(
            'GET',
            '/api/parcels/1/media/501/url',
            FakeResponse(200, _signedUrl('https://storage.invalid/1.jpg')),
          );
        await pumpDiscovery(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showRequestPreview(context, card),
              child: const Text('Open'),
            ),
          ),
          backend,
          device: _phone,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(ParcelPhotoHead), findsOneWidget);
        expect(backend.to('GET', '/api/parcels/1/media/501/url'), hasLength(1));
      },
    );
  });

  group('W3: Answering a request', () {
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      testWidgets(
        'shows window, deadline, city clocks and photo from match without reading request (${locale.languageCode})',
        (tester) async {
          final backend = discoveryBackend()
            ..on('GET', '/api/matches/77', FakeResponse(200, _matchJson()))
            ..on(
              'GET',
              '/api/parcels/12/media/501/url',
              FakeResponse(200, _signedUrl('https://storage.invalid/12.jpg')),
            );
          await pumpDiscovery(
            tester,
            const NegotiationScreen(matchId: 77),
            backend,
            device: _phone,
            locale: locale,
          );
          expect(tester.takeException(), isNull);
          expect(find.byType(ParcelPhotoHead), findsOneWidget);
          expect(backend.to('GET', '/api/parcels/12'), isEmpty);
          expect(
            backend.to('GET', '/api/parcels/12/media/501/url'),
            hasLength(1),
          );
          expect(
            find.textContaining(locale.languageCode == 'ar' ? '28' : 'Dec 28'),
            findsOneWidget,
          );
          expect(find.textContaining('19:00'), findsOneWidget);
        },
      );
    }

    testWidgets('without match parcel dates or photo, renders without holes', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/77',
          FakeResponse(200, _matchJson(withParcelData: false)),
        )
        ..on(
          'GET',
          '/api/parcels/12',
          const FakeResponse(500, {'detail': 'boom'}),
        );
      await pumpDiscovery(
        tester,
        const NegotiationScreen(matchId: 77),
        backend,
        device: _phone,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ParcelPhotoHead), findsNothing);
      expect(backend.to('GET', '/api/parcels/12/media/501/url'), isEmpty);
    });
  });

  group('W4: My trips', () {
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      testWidgets(
        'shows departed trip progress with zero extra progress reads (${locale.languageCode})',
        (tester) async {
          final backend = discoveryBackend()
            ..on(
              'GET',
              '/api/journeys',
              FakeResponse(200, [
                _journeyJson(
                  lastProgress: {
                    'leg_id': 1,
                    'position': 0,
                    'kind': 'departed',
                    'confirmed_at': '2026-12-22T10:05:00Z',
                  },
                ),
              ]),
            );
          await pumpDiscovery(
            tester,
            const MyTripsScreen(),
            backend,
            device: _phone,
            locale: locale,
            now: () => _depart.add(const Duration(minutes: 45)),
          );
          expect(tester.takeException(), isNull);
          expect(
            find.text(locale.languageCode == 'ar' ? 'في الجو' : 'In the air'),
            findsOneWidget,
          );
          expect(backend.to('GET', '/api/journeys/5/progress'), isEmpty);
        },
      );
    }

    testWidgets(
      'advances multi-leg trip past arrived leg without progress read',
      (tester) async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/journeys',
            FakeResponse(200, [
              _journeyJson(
                multiLeg: true,
                lastProgress: {
                  'leg_id': 1,
                  'position': 0,
                  'kind': 'arrived',
                  'confirmed_at': '2026-12-22T13:05:00Z',
                },
              ),
            ]),
          );
        await pumpDiscovery(
          tester,
          const MyTripsScreen(),
          backend,
          device: _phone,
          now: () => _arrive.add(const Duration(hours: 1)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Leg 2 of 2'), findsOneWidget);
        expect(backend.to('GET', '/api/journeys/5/progress'), isEmpty);
      },
    );
  });
}
