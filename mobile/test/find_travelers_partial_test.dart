import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/find_travelers.dart';
import 'package:shiptrip/features/common/partial_match.dart';
import 'package:shiptrip/features/requests/discovery_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/fp_screenshots.dart';
import 'support/harness.dart';

/// Package 3b, over the real client and the real decoder: partial matches
/// under their own heading, and the sender's own parcel update in one tap.

const _requestId = 5;

Map<String, dynamic> _place(int id, String name) => {
  'id': id,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'country_code': 'DZ',
  'iata_code': null,
  'matching_locality_id': id,
};

Map<String, dynamic> _traveler(int journeyId, String name) => {
  'id': 200 + journeyId,
  'display_name': name,
  'identity_verified': true,
  'rating': {'state': 'rated', 'count': 3, 'average': 4.5},
  'completed_deliveries': 3,
};

Map<String, dynamic> _route(int journeyId) => {
  'stops': [
    {
      'place_id': 1,
      'label': 'Paris',
      'country_code': 'FR',
      'airport_iata': 'CDG',
    },
    {
      'place_id': 2,
      'label': 'Algiers',
      'country_code': 'DZ',
      'airport_iata': 'ALG',
    },
  ],
  'segments': [
    {'journey_leg_id': journeyId, 'mode': 'FLIGHT'},
  ],
  'continues_before': false,
  'continues_after': false,
};

Map<String, dynamic> _direct({required int journeyId, required String name}) =>
    {
      'journey_id': journeyId,
      'traveler': _traveler(journeyId, name),
      'route': _route(journeyId),
      'route_fit': 'excellent',
      'timing_fit': 'comfortable',
      'differences': <String>[],
      'route_difference': null,
      'parcel_update': null,
      'departs_at': '2026-12-02T10:00:00Z',
      'arrives_at': '2026-12-02T14:00:00Z',
      'transfers': 0,
      'primary_mode': 'FLIGHT',
      'match_reasons': [
        {
          'code': 'picks_up_in',
          'params': {'place': 'Paris'},
        },
      ],
      'caveats': <String>[],
      'economics': {'currency': 'EUR', 'minimum_reward_eur_cents': 2000},
      'proposal': {
        'journey_id': journeyId,
        'start_leg_id': journeyId,
        'end_leg_id': journeyId,
      },
      'actions': [
        {'code': 'view_journey', 'available': true},
        {'code': 'propose_offer', 'available': true},
      ],
    };

/// A trip that fits only after the sender changes their own parcel. `newCity`
/// names the delivery city the trip asks for; null means the differences are
/// dates only.
Map<String, dynamic> _partial({
  required int journeyId,
  required String name,
  required Map<String, dynamic> parcelUpdate,
  List<String> differences = const ['delivery_city_differs'],
  String? newCity = 'Constantine',
}) => {
  'journey_id': journeyId,
  'traveler': _traveler(journeyId, name),
  'route': _route(journeyId),
  'route_fit': 'good',
  'timing_fit': 'comfortable',
  'differences': differences,
  'route_difference': newCity == null
      ? null
      : {
          'pickup': null,
          'delivery': {'place': _place(77, newCity), 'distance_km': 95},
        },
  'parcel_update': parcelUpdate,
  'departs_at': '2026-12-02T10:00:00Z',
  'arrives_at': '2026-12-02T14:00:00Z',
  'transfers': 0,
  'primary_mode': 'FLIGHT',
  'match_reasons': <Map<String, dynamic>>[],
  'caveats': <String>[],
  'economics': {'currency': 'EUR', 'minimum_reward_eur_cents': 2000},
  'proposal': null,
  'actions': [
    {'code': 'view_journey', 'available': true},
    {'code': 'propose_offer', 'available': false},
    {'code': 'update_parcel', 'available': true},
  ],
};

Map<String, dynamic> _summary() => {
  'id': _requestId,
  'chosen_reward_eur_cents': 3000,
  'boost_eur_cents': 0,
  'total_offered_reward_eur_cents': 3000,
  'pickup_place': _place(11, 'Jijel'),
  'delivery_place': _place(11, 'Jijel'),
  'ready_window_start': '2026-12-02T08:00:00Z',
  'ready_window_end': '2026-12-02T12:00:00Z',
  'deadline_at': '2026-12-04T18:00:00Z',
};

Map<String, dynamic> _page({
  required List<Map<String, dynamic>> results,
  required int total,
  int directTotal = 0,
  int offset = 0,
  bool hasMore = false,
  int? nextOffset,
}) => {
  'state': 'results',
  'sort': 'best_match',
  'request_status': 'open',
  'request': _summary(),
  'page': {
    'limit': 10,
    'offset': offset,
    'total': total,
    'direct_total': directTotal,
    'has_more': hasMore,
    'next_offset': nextOffset,
  },
  'results': results,
};

FakeBackend _backend() => FakeBackend();

Future<void> _open(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = DeviceProfile.android,
}) async {
  await pumpApp(
    tester,
    const DiscoveryScreen(requestId: _requestId),
    container: containerFor(backend),
    locale: locale,
    device: device,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('direct fits and other trips are separated once, across pages', (
    tester,
  ) async {
    var calls = 0;
    final backend = _backend();
    backend.handle('GET', '/api/matches/find-travelers', (_) {
      calls++;
      if (calls == 1) {
        return FakeResponse(
          200,
          _page(
            results: [
              _direct(journeyId: 201, name: 'Direct One'),
              _direct(journeyId: 202, name: 'Direct Two'),
              _partial(
                journeyId: 203,
                name: 'Partial One',
                parcelUpdate: const {'delivery_place_id': 77},
              ),
              _partial(
                journeyId: 204,
                name: 'Partial Two',
                parcelUpdate: const {'delivery_place_id': 77},
              ),
            ],
            total: 6,
            directTotal: 2,
            hasMore: true,
            nextOffset: 4,
          ),
        );
      }
      return FakeResponse(
        200,
        _page(
          results: [
            _partial(
              journeyId: 205,
              name: 'Partial Three',
              parcelUpdate: const {'delivery_place_id': 77},
            ),
            _partial(
              journeyId: 206,
              name: 'Partial Four',
              parcelUpdate: const {'delivery_place_id': 77},
            ),
          ],
          total: 6,
          directTotal: 2,
          offset: 4,
        ),
      );
    });

    final container = containerFor(backend);
    await pumpApp(
      tester,
      const DiscoveryScreen(requestId: _requestId),
      container: container,
    );
    await tester.pumpAndSettle();

    final header = find.text('To another city');
    expect(header, findsOneWidget);
    final headerY = tester.getTopLeft(header).dy;
    expect(headerY, greaterThan(tester.getTopLeft(find.text('Direct Two')).dy));
    expect(headerY, lessThan(tester.getTopLeft(find.text('Partial One')).dy));

    unawaited(
      container
          .read(findTravelersControllerProvider(_requestId).notifier)
          .loadMore(),
    );
    await tester.pumpAndSettle();

    expect(backend.to('GET', '/api/matches/find-travelers').length, 2);
    expect(find.text('To another city'), findsOneWidget);
  });

  testWidgets('no direct fit leads with the first partial candidate', (
    tester,
  ) async {
    final backend = _backend();
    backend.on(
      'GET',
      '/api/matches/find-travelers',
      FakeResponse(
        200,
        _page(
          results: [
            _partial(
              journeyId: 301,
              name: 'Partial One',
              parcelUpdate: const {'delivery_place_id': 77},
            ),
            _partial(
              journeyId: 302,
              name: 'Partial Two',
              parcelUpdate: const {'delivery_place_id': 77},
            ),
            _partial(
              journeyId: 303,
              name: 'Partial Three',
              parcelUpdate: const {'delivery_place_id': 77},
            ),
          ],
          total: 3,
        ),
      ),
    );

    await _open(tester, backend);

    final l = lookupL(const Locale('en'));
    expect(
      find.text(l.findTravelersCanTakeItTo('Partial One', 'Constantine')),
      findsOneWidget,
    );
    expect(find.text(l.findTravelersNoOneToYet('Jijel')), findsOneWidget);
    expect(
      find.text(l.partialNotTitle('Constantine', 'Jijel')),
      findsOneWidget,
    );
    expect(
      find.text(l.partialDeliveryApart(95, 'Constantine')),
      findsOneWidget,
    );
    expect(find.text(l.updateParcelDeliveryTo('Constantine')), findsOneWidget);
    expect(find.text(l.findTravelersToAnotherCity), findsOneWidget);
  });

  test('the update label names the changed side, the dates or the fit', () {
    final l = lookupL(const Locale('en'));
    String label(Map<String, dynamic> update, Map<String, dynamic>? diff) {
      final row = _partial(
        journeyId: 1,
        name: 'Karim',
        parcelUpdate: update,
        newCity: null,
      );
      row['route_difference'] = diff;
      return updateParcelButtonLabel(l, TravelerCandidate.fromJson(row));
    }

    Map<String, dynamic> side(int id, String city) => {
      'place': _place(id, city),
      'distance_km': 40,
    };

    expect(
      label(
        const {'delivery_place_id': 77},
        {'pickup': null, 'delivery': side(77, 'Constantine')},
      ),
      'Deliver to Constantine instead',
    );
    expect(
      label(
        const {'pickup_place_id': 78},
        {'pickup': side(78, 'Riyadh'), 'delivery': null},
      ),
      'Hand over in Riyadh instead',
    );
    expect(
      label(const {'ready_window_start': '2026-12-03T08:00:00Z'}, null),
      "Change my parcel's dates",
    );
    expect(
      label(const {'delivery_place_id': 77, 'ready_window_end': 'x'}, null),
      'Update my parcel to fit',
    );
  });

  testWidgets(
    'a city-change row offers the update, confirms the new cities and price, '
    'then offers the trip again',
    (tester) async {
      var reads = 0;
      final backend = _backend();
      backend.handle('GET', '/api/matches/find-travelers', (_) {
        reads++;
        return FakeResponse(
          200,
          reads == 1
              ? _page(
                  results: [
                    _partial(
                      journeyId: 401,
                      name: 'Karim',
                      parcelUpdate: const {'delivery_place_id': 77},
                    ),
                  ],
                  total: 1,
                )
              : _page(
                  results: [_direct(journeyId: 401, name: 'Karim')],
                  total: 1,
                  directTotal: 1,
                ),
        );
      });
      backend.on(
        'PATCH',
        '/api/parcels/$_requestId',
        const FakeResponse(200, {
          'id': _requestId,
          'status': 'open',
          'withdrawn_proposals': 1,
        }),
      );

      await _open(tester, backend);
      await tester.tap(find.text('Karim'));
      await tester.pumpAndSettle();

      final l = lookupL(const Locale('en'));
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(
          of: sheet,
          matching: find.text(l.updateParcelDeliveryTo('Constantine')),
        ),
        findsOneWidget,
      );
      expect(find.text(l.discoveryProposeBlocked), findsNothing);
      expect(find.textContaining('route is fixed'), findsNothing);
      expect(
        find.text(l.partialDeliveryMoves('Constantine', 95)),
        findsWidgets,
      );
      expect(find.text('Request to carry'), findsNothing);

      await tester.tap(
        find.descendant(
          of: sheet,
          matching: find.text(l.updateParcelDeliveryTo('Constantine')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(l.updateParcelTitle), findsOneWidget);
      expect(find.text(l.requestDeliveryLocation), findsOneWidget);
      expect(find.text('Constantine'), findsWidgets);
      expect(find.textContaining(l.updateParcelPriceStays), findsOneWidget);
      expect(
        find.textContaining(l.updateParcelHandOver('Jijel', 'Constantine')),
        findsOneWidget,
      );
      expect(find.textContaining(l.updateParcelOffersNote), findsOneWidget);

      await tester.tap(find.text(l.updateParcelConfirm));
      await tester.pumpAndSettle();

      final patch = backend.lastTo('PATCH', '/api/parcels/$_requestId');
      expect(patch, isNotNull);
      expect(patch!.body, {'delivery_place_id': 77});
      expect(backend.to('GET', '/api/matches/find-travelers').length, 2);
      expect(find.text(l.updateParcelDone), findsOneWidget);
      expect(find.text(l.discoveryAskToCarry('Karim')), findsOneWidget);
    },
  );

  testWidgets('a dates-only change reads "Change my parcel\'s dates"', (
    tester,
  ) async {
    final backend = _backend();
    backend.on(
      'GET',
      '/api/matches/find-travelers',
      FakeResponse(
        200,
        _page(
          results: [
            _partial(
              journeyId: 501,
              name: 'Amina',
              differences: const ['pickup_within_ready_window'],
              newCity: null,
              parcelUpdate: const {
                'ready_window_start': '2026-12-03T08:00:00Z',
                'ready_window_end': '2026-12-03T12:00:00Z',
              },
            ),
          ],
          total: 1,
        ),
      ),
    );

    await _open(tester, backend);
    await tester.tap(find.text('Amina'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text("Change my parcel's dates"),
      ),
      findsOneWidget,
    );
    expect(find.text('Request to carry'), findsNothing);
  });

  testWidgets(
    'the confirm sheet shows the new dates, sends exactly the update, then '
    'offers the trip again',
    (tester) async {
      var reads = 0;
      final backend = _backend();
      backend.handle('GET', '/api/matches/find-travelers', (_) {
        reads++;
        // After the update, the server sees a direct fit for the same trip.
        return FakeResponse(
          200,
          reads == 1
              ? _page(
                  results: [
                    _partial(
                      journeyId: 601,
                      name: 'Karim',
                      differences: const ['pickup_within_ready_window'],
                      newCity: null,
                      parcelUpdate: const {
                        'ready_window_start': '2026-12-03T08:00:00Z',
                        'ready_window_end': '2026-12-03T12:00:00Z',
                      },
                    ),
                  ],
                  total: 1,
                )
              : _page(
                  results: [_direct(journeyId: 601, name: 'Karim')],
                  total: 1,
                  directTotal: 1,
                ),
        );
      });
      backend.on(
        'PATCH',
        '/api/parcels/$_requestId',
        const FakeResponse(200, {
          'id': _requestId,
          'status': 'open',
          'withdrawn_proposals': 1,
        }),
      );

      await _open(tester, backend);
      await tester.tap(find.text('Karim'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text("Change my parcel's dates"),
        ),
      );
      await tester.pumpAndSettle();

      final l = lookupL(const Locale('en'));
      expect(find.text(l.updateParcelTitle), findsOneWidget);
      expect(find.text('Pickup window'), findsOneWidget);
      // A dates-only change shows no city rows and no hand-over line.
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Jijel')),
        findsNothing,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Constantine')),
        findsNothing,
      );
      expect(
        find.textContaining('Any offer you already sent for this parcel'),
        findsOneWidget,
      );
      expect(find.textContaining(l.updateParcelPriceStays), findsOneWidget);
      expect(
        find.textContaining(l.updateParcelHandOver('Jijel', 'Constantine')),
        findsNothing,
      );

      await tester.tap(find.text('Update parcel'));
      await tester.pumpAndSettle();

      final patch = backend.lastTo('PATCH', '/api/parcels/$_requestId');
      expect(patch, isNotNull);
      expect(patch!.body, {
        'ready_window_start': '2026-12-03T08:00:00Z',
        'ready_window_end': '2026-12-03T12:00:00Z',
      });
      expect(backend.to('GET', '/api/matches/find-travelers').length, 2);
      expect(find.text('Parcel updated.'), findsOneWidget);
      // The re-read row can propose, so the sender lands on the confirmation,
      // which names the traveler and the fixed €30 they receive.
      expect(find.text('Ask Karim to carry it'), findsOneWidget);
      expect(find.text('They receive €30'), findsWidgets);
    },
  );

  testWidgets('a parcel that cannot change stays open with the reason, once', (
    tester,
  ) async {
    final gate = Completer<void>();
    final backend = _backend();
    backend.on(
      'GET',
      '/api/matches/find-travelers',
      FakeResponse(
        200,
        _page(
          results: [
            _partial(
              journeyId: 701,
              name: 'Karim',
              differences: const ['pickup_within_ready_window'],
              newCity: null,
              parcelUpdate: const {
                'ready_window_start': '2026-12-03T08:00:00Z',
                'ready_window_end': '2026-12-03T12:00:00Z',
              },
            ),
          ],
          total: 1,
        ),
      ),
    );
    backend.handle('PATCH', '/api/parcels/$_requestId', (_) async {
      await gate.future;
      return const FakeResponse(409, {
        'code': 'parcel_not_updatable',
        'detail': 'Cannot update a parcel in this status.',
        'parcel_status': 'matched',
      });
    });

    await _open(tester, backend);
    await tester.tap(find.text('Karim'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text("Change my parcel's dates"),
      ),
    );
    await tester.pumpAndSettle();

    // The confirm button comes first; Cancel below it is a soft filled one.
    final sheetButtons = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(FilledButton),
    );
    await tester.tap(sheetButtons.first);
    await tester.pump();
    // The button is a spinner now; a second tap must not send a second PATCH.
    await tester.tap(sheetButtons.first, warnIfMissed: false);
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();

    expect(backend.to('PATCH', '/api/parcels/$_requestId').length, 1);
    expect(find.text("This parcel can't be changed any more."), findsOneWidget);
    expect(
      find.text(lookupL(const Locale('en')).updateParcelTitle),
      findsOneWidget,
    );
  });

  testWidgets('a city outside the parcel\'s country maps to the stale notice', (
    tester,
  ) async {
    final backend = _backend();
    backend.on(
      'GET',
      '/api/matches/find-travelers',
      FakeResponse(
        200,
        _page(
          results: [
            _partial(
              journeyId: 901,
              name: 'Karim',
              parcelUpdate: const {'delivery_place_id': 77},
            ),
          ],
          total: 1,
        ),
      ),
    );
    backend.on(
      'PATCH',
      '/api/parcels/$_requestId',
      const FakeResponse(400, {
        'code': 'route_country_changed',
        'detail': 'The new city is in another country.',
      }),
    );

    await _open(tester, backend);
    await tester.tap(find.text('Karim'));
    await tester.pumpAndSettle();
    final l = lookupL(const Locale('en'));
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(l.updateParcelDeliveryTo('Constantine')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.updateParcelConfirm));
    await tester.pumpAndSettle();

    expect(find.text(l.updateParcelStale), findsOneWidget);
  });

  testWidgets('the dates confirm sheet holds at 360 px in Arabic', (
    tester,
  ) async {
    final backend = _backend();
    backend.on(
      'GET',
      '/api/matches/find-travelers',
      FakeResponse(
        200,
        _page(
          results: [
            _partial(
              journeyId: 801,
              name: 'Karim',
              differences: const ['pickup_within_ready_window'],
              newCity: null,
              parcelUpdate: const {
                'ready_window_start': '2026-12-03T08:00:00Z',
                'ready_window_end': '2026-12-03T12:00:00Z',
              },
            ),
          ],
          total: 1,
        ),
      ),
    );

    await _open(
      tester,
      backend,
      locale: const Locale('ar'),
      device: const DeviceProfile(name: '360x740', size: Size(360, 740)),
    );
    await tester.tap(find.text('Karim'));
    await tester.pumpAndSettle();
    final l = lookupL(const Locale('ar'));
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(l.updateParcelDates),
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text(l.updateParcelTitle);
    expect(title, findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(Directionality.of(tester.element(title)), TextDirection.rtl);
  });

  testWidgets('the city confirm sheet holds at 360 px in Arabic', (
    tester,
  ) async {
    final backend = _backend();
    backend.on(
      'GET',
      '/api/matches/find-travelers',
      FakeResponse(
        200,
        _page(
          results: [
            _partial(
              journeyId: 802,
              name: 'Karim',
              parcelUpdate: const {'delivery_place_id': 77},
            ),
          ],
          total: 1,
        ),
      ),
    );

    await _open(
      tester,
      backend,
      locale: const Locale('ar'),
      device: const DeviceProfile(name: '360x740', size: Size(360, 740)),
    );
    await tester.tap(find.text('Karim'));
    await tester.pumpAndSettle();
    final l = lookupL(const Locale('ar'));
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(l.updateParcelDeliveryTo('Constantine')),
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text(l.updateParcelTitle);
    expect(title, findsOneWidget);
    expect(find.textContaining(l.updateParcelPriceStays), findsOneWidget);
    expect(
      find.textContaining(l.updateParcelHandOver('Jijel', 'Constantine')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    expect(Directionality.of(tester.element(title)), TextDirection.rtl);
  });

  loadFpScreenshotFonts();
  for (final language in const ['en', 'ar']) {
    testWidgets(
      'both cities differ: sheet and confirm fit 360 px in $language',
      (tester) async {
        final row = _partial(
          journeyId: 803,
          name: 'Karim',
          differences: const ['pickup_city_differs', 'delivery_city_differs'],
          parcelUpdate: const {'pickup_place_id': 66, 'delivery_place_id': 77},
        );
        row['route_difference'] = {
          'pickup': {'place': _place(66, 'Bejaia'), 'distance_km': 90},
          'delivery': {'place': _place(77, 'Constantine'), 'distance_km': 95},
        };
        final backend = _backend();
        backend.on(
          'GET',
          '/api/matches/find-travelers',
          FakeResponse(200, _page(results: [row], total: 1)),
        );
        final boundary = GlobalKey();
        await pumpApp(
          tester,
          const DiscoveryScreen(requestId: _requestId),
          container: containerFor(backend),
          locale: Locale(language),
          device: const DeviceProfile(name: '360x740', size: Size(360, 740)),
          captureBoundary: boundary,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Karim'));
        await tester.pumpAndSettle();

        final l = lookupL(Locale(language));
        final inSheet = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(l.updateParcelToFit),
        );
        expect(inSheet, findsOneWidget);
        expect(find.text(l.discoveryProposeBlocked), findsNothing);
        expect(tester.takeException(), isNull);
        await saveFpScreenshot(
          tester,
          boundary,
          'partial-trip-sheet-$language',
        );

        await tester.tap(inSheet);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(l.updateParcelHandOver('Bejaia', 'Constantine')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await saveFpScreenshot(tester, boundary, 'partial-confirm-$language');
      },
    );
  }
}
