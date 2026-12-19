/// R3F: the app asks the server for names in the language it is showing.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/app/discovery_state.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/domain/journey.dart';
import 'package:shiptrip/domain/public_discovery.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';

/// The traveller's own journey, its stops named in the server's answer.
Map<String, dynamic> _journey(int id, String start, String end) => {
  'id': id,
  'traveler_id': 3,
  'traveler_name': 'Samira',
  'status': 'active',
  'start_place': {
    'id': 101,
    'name': start,
    'display_label': start,
    'place_type': 'locality',
    'country_code': 'DZ',
  },
  'destination_place': {
    'id': 102,
    'name': end,
    'display_label': end,
    'place_type': 'locality',
    'country_code': 'FR',
  },
  'legs': <Object>[],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every request states the shown language, and a switch applies',
    () async {
      final backend = FakeBackend()
        ..on('GET', '/api/language', const FakeResponse(200, {}));
      final container = containerFor(backend);
      addTearDown(container.dispose);

      Future<String?> ask() async {
        await container.read(apiClientProvider).getObject('/api/language');
        return backend
                .lastTo('GET', '/api/language')!
                .headers['Accept-Language']
            as String?;
      }

      expect(await ask(), 'en');

      container.read(localeProvider.notifier).set(const Locale('ar'));
      expect(await ask(), 'ar');

      container.read(localeProvider.notifier).set(const Locale('fr'));
      expect(await ask(), 'fr');

      // Following the device again falls back to its language.
      container.read(localeProvider.notifier).set(null);
      expect(await ask(), 'en');
    },
  );

  test(
    'a switch to Arabic refreshes active signed-in and discovery reads',
    () async {
      String language(RecordedRequest request) =>
          (request.headers['Accept-Language'] as String?) ?? '';

      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..handle('GET', '/api/journeys', (request) {
          final arabic = language(request) == 'ar';
          return FakeResponse(200, [
            _journey(
              7,
              arabic ? 'الجزائر' : 'Algiers',
              arabic ? 'باريس' : 'Paris',
            ),
          ]);
        })
        ..handle('GET', '/api/discovery/trips', (request) {
          final arabic = language(request) == 'ar';
          return discoveryPage([
            tripCardFixture(
              42,
              from: arabic ? 'باريس' : 'Paris',
              to: arabic ? 'الجزائر' : 'Algiers',
            ),
          ]);
        });
      final container = containerFor(backend);
      addTearDown(container.dispose);
      container.read(localeProvider.notifier).set(const Locale('en'));
      await launch(container);

      final filter = BrowseFilter(
        origin: const PlaceRef(placeId: 1, label: 'Paris', countryCode: 'FR'),
        destination: const PlaceRef(
          placeId: 2,
          label: 'Algiers',
          countryCode: 'DZ',
        ),
        departingAfter: DateTime(2026, 12, 2),
      );
      final journeysSub = container.listen(myJourneysProvider, (_, _) {});
      addTearDown(journeysSub.close);
      final feedSub = container.listen(tripFeedProvider(filter), (_, _) {});
      addTearDown(feedSub.close);

      bool journeysInPlace(AsyncValue<List<Journey>> value, String start) {
        final rows = value.value;
        return !value.isLoading &&
            rows != null &&
            rows.isNotEmpty &&
            rows.first.startPlace?.name == start;
      }

      Future<void> settled({
        required String journeyStart,
        required String tripOrigin,
      }) async {
        final journeysReady = Completer<void>();
        final waitSub = container.listen(myJourneysProvider, (_, next) {
          if (!journeysReady.isCompleted &&
              journeysInPlace(next, journeyStart)) {
            journeysReady.complete();
          }
        });
        if (journeysInPlace(container.read(myJourneysProvider), journeyStart)) {
          journeysReady.complete();
        }
        try {
          final feed = await container.read(tripFeedProvider(filter).future);
          await journeysReady.future;
          expect(feed.items, isNotEmpty);
          expect(feed.items.first.stops, isNotEmpty);
          expect(feed.items.first.stops.first.label, tripOrigin);
        } finally {
          waitSub.close();
        }
        await container.pump();
      }

      await settled(journeyStart: 'Algiers', tripOrigin: 'Paris');

      final journeysEn = container.read(myJourneysProvider).requireValue;
      final feedEn = container.read(tripFeedProvider(filter)).requireValue;
      expect(journeysEn.single.id, 7);
      expect(journeysEn.single.startPlace?.id, 101);
      expect(journeysEn.single.startPlace?.name, 'Algiers');
      expect(feedEn.items.single.journeyId, 42);
      expect(feedEn.items.single.stops.map((stop) => stop.placeId), [1, 2]);
      expect(feedEn.items.single.stops.map((stop) => stop.label), [
        'Paris',
        'Algiers',
      ]);

      final journeysFirst = backend.lastTo('GET', '/api/journeys')!;
      final tripsFirst = backend.lastTo('GET', '/api/discovery/trips')!;
      expect(language(journeysFirst), 'en');
      expect(language(tripsFirst), 'en');
      expect(tripsFirst.query['origin_place_id'], 1);
      expect(tripsFirst.query['destination_place_id'], 2);
      expect(tripsFirst.query['departing_after'], isNotNull);
      expect(tripsFirst.query['limit'], 20);
      expect(backend.to('GET', '/api/journeys'), hasLength(1));
      expect(backend.to('GET', '/api/discovery/trips'), hasLength(1));

      // A language already in force re-reads nothing.
      container.read(localeProvider.notifier).set(const Locale('en', 'GB'));
      await container.pump();
      expect(container.read(myJourneysProvider).isLoading, isFalse);
      expect(container.read(tripFeedProvider(filter)).isLoading, isFalse);
      expect(backend.to('GET', '/api/journeys'), hasLength(1));
      expect(backend.to('GET', '/api/discovery/trips'), hasLength(1));

      // The switch alone refreshes both live reads: nothing asks again.
      container.read(localeProvider.notifier).set(const Locale('ar'));
      await settled(journeyStart: 'الجزائر', tripOrigin: 'باريس');

      final journeysAr = container.read(myJourneysProvider).requireValue;
      final feedAr = container.read(tripFeedProvider(filter)).requireValue;
      expect(journeysAr.single.id, 7);
      expect(journeysAr.single.startPlace?.id, 101);
      expect(journeysAr.single.startPlace?.name, 'الجزائر');
      expect(journeysAr.single.destinationPlace?.id, 102);
      expect(journeysAr.single.destinationPlace?.name, 'باريس');
      expect(feedAr.items.single.journeyId, 42);
      expect(feedAr.items.single.stops.map((stop) => stop.placeId), [1, 2]);
      expect(feedAr.items.single.stops.map((stop) => stop.label), [
        'باريس',
        'الجزائر',
      ]);

      final journeysAll = backend.to('GET', '/api/journeys');
      final tripsAll = backend.to('GET', '/api/discovery/trips');
      expect(journeysAll, hasLength(2));
      expect(tripsAll, hasLength(2));
      expect(language(journeysAll.last), 'ar');
      expect(language(tripsAll.last), 'ar');
      // Stable identity and route filters: only the language changed.
      expect(journeysAll.last.query, journeysAll.first.query);
      expect(tripsAll.last.query, tripsAll.first.query);
      expect(tripsAll.last.query['origin_place_id'], 1);
      expect(tripsAll.last.query['destination_place_id'], 2);
      expect(tripsAll.last.query['departing_after'], isNotNull);
      expect(
        backend.requests.where((request) => request.method != 'GET'),
        isEmpty,
      );
    },
  );

  test('the English tier label names a wilaya as a province', () async {
    final en = await L.delegate.load(const Locale('en'));

    expect(en.placeTierWilaya('Jijel'), 'Jijel Province');
  });
}
