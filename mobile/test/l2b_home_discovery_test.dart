/// L2B: what others posted, from Home's two rows to the lists behind them.
///
/// Home says only that there are travelers and parcels to look at, and that
/// some of them fit. Find travelers and Find parcels carry the member's own
/// matches above the whole list, and a trip's own page carries the parcels it
/// could take.
///
/// Every read stands on its own, so each test breaks or switches off one and
/// proves the others carry on. The server's cards are rendered as they come;
/// nothing here asks the client to rank, filter or match.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/domain/public_discovery.dart' show Corridor;
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/journeys/trip_requests_page.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

/// Tall enough that every Home section is on screen, so a test is about what a
/// section shows and not about how far down it is.
const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

/// The narrowest phone, with the text enlarged.
const _narrow = DeviceProfile(
  name: 'narrowest (320x3000 @1.6)',
  size: Size(320, 3000),
  textScale: 1.6,
);

final _en = lookupL(const Locale('en'));

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
  bool guest = false,
}) async {
  await pumpDiscovery(
    tester,
    screen,
    backend,
    locale: locale,
    device: device,
    guest: guest,
  );
}

Future<void> _pumpHome(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
  bool guest = false,
}) => _pump(
  tester,
  const HomeScreen(),
  backend,
  locale: locale,
  device: device,
  guest: guest,
);

/// Answers both sides of the matches read from one backend.
FakeBackend _matchesBackend({FakeResponse? sender, FakeResponse? traveler}) =>
    discoveryBackend()..handle('GET', '/api/discovery/matches', (r) {
      const none = FakeResponse(200, {
        'state': 'no_active_items',
        'groups': <Object>[],
      });
      return (r.query['role'] == 'traveler' ? traveler : sender) ?? none;
    });

FakeResponse _travelerMatches(List<Map<String, dynamic>> groups) =>
    FakeResponse(200, {'state': 'results', 'groups': groups});

/// Parcel 5 has two travelers; trip 3 has one parcel.
FakeBackend _bothSides() =>
    _matchesBackend(
        sender: senderMatches([
          senderMatchGroup(5, [
            travelerCandidateFixture(101, name: 'Karim'),
            travelerCandidateFixture(102, name: 'Lina'),
          ]),
        ]),
        traveler: _travelerMatches([
          travelerMatchGroup(3, [compatibleRequestFixture(21)]),
        ]),
      )
      ..on(
        'GET',
        '/api/parcels',
        FakeResponse(200, [ownRequestFixture(5, title: 'Wedding dress')]),
      )
      ..on('GET', '/api/discovery/trips', _oneTrip)
      ..on('GET', '/api/discovery/requests', _oneParcel);

final _oneTrip = discoveryPage([tripCardFixture(11, name: 'Nadia')]);
final _oneParcel = discoveryPage([
  requestCardFixture(31, title: 'Passport photos'),
]);

const _boom = FakeResponse(500, {'detail': 'boom'});

/// Drags Home down past the refresh threshold and lets the reads finish. The
/// threshold is a quarter of the viewport, felt at half speed, so a window
/// this tall needs a long pull.
Future<void> _pullToRefresh(WidgetTester tester) async {
  await tester.drag(
    find.byType(SingleChildScrollView).first,
    const Offset(0, 2400),
  );
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Finder _chip(String label, {bool? selected}) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      w.properties.label == label &&
      (selected == null || w.properties.selected == selected),
  description: 'corridor chip "$label"',
);

Color? _colorOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

void main() {
  group('from Home', () {
    for (final guest in [false, true]) {
      testWidgets(
        'each row opens its own list, for a ${guest ? 'guest' : 'member'}',
        (tester) async {
          for (final (row, hint, place) in [
            (
              _en.homeLookTravelers,
              _en.homeLookTravelersHint,
              'at browse-trips {} {}',
            ),
            (
              _en.homeLookParcels,
              _en.homeLookParcelsHint,
              'at browse-requests {} {}',
            ),
          ]) {
            await _pumpHome(tester, discoveryBackend(), guest: guest);
            expect(find.text(hint), findsOneWidget);
            await tester.tap(find.text(row));
            await tester.pumpAndSettle();
            expect(find.text(place), findsOneWidget);
          }
        },
      );
    }

    testWidgets('a guest\'s Home reads no matches', (tester) async {
      final backend = _bothSides();
      await _pumpHome(tester, backend, guest: true);

      expect(backend.to('GET', '/api/discovery/matches'), isEmpty);
      expect(find.text(_en.homeLookTravelersFits), findsNothing);
      expect(find.text(_en.homeLookParcelsFits), findsNothing);
    });

    testWidgets('only the row with something that fits says so, in green', (
      tester,
    ) async {
      final success = AppColorScheme.light.success;

      await _pumpHome(
        tester,
        _matchesBackend(
          sender: senderMatches([
            senderMatchGroup(5, [travelerCandidateFixture(101)]),
          ]),
        ),
      );
      expect(_colorOf(tester, _en.homeLookTravelersFits), success);
      expect(_colorOf(tester, _en.homeLookParcelsHint), isNot(success));

      await _pumpHome(
        tester,
        _matchesBackend(
          traveler: _travelerMatches([
            travelerMatchGroup(3, [compatibleRequestFixture(21)]),
          ]),
        ),
      );
      expect(_colorOf(tester, _en.homeLookParcelsFits), success);
      expect(_colorOf(tester, _en.homeLookTravelersHint), isNot(success));
    });

    testWidgets('a group with nothing in it is not something that fits', (
      tester,
    ) async {
      await _pumpHome(
        tester,
        _matchesBackend(sender: senderMatches([senderMatchGroup(5, const [])])),
      );

      expect(find.text(_en.homeLookTravelersHint), findsOneWidget);
      expect(find.text(_en.homeLookTravelersFits), findsNothing);
    });

    testWidgets('one failing side keeps its plain row and leaves the other', (
      tester,
    ) async {
      await _pumpHome(
        tester,
        _matchesBackend(
          sender: _boom,
          traveler: _travelerMatches([
            travelerMatchGroup(3, [compatibleRequestFixture(21)]),
          ]),
        ),
      );

      expect(find.text(_en.homeLookTravelersHint), findsOneWidget);
      expect(find.text(_en.homeLookParcelsFits), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);
    });
  });

  group('the member\'s matches', () {
    testWidgets('Find travelers starts with the member\'s parcels, and one '
        'opens Find Travelers on it', (tester) async {
      await _pump(tester, const BrowseTripsScreen(), _bothSides());

      expect(find.text(_en.browseForParcels), findsOneWidget);
      expect(find.text(_en.browseTravelersFit(2)), findsOneWidget);
      expect(find.text(_en.browseForTrips), findsNothing);
      expect(
        tester.getTopLeft(find.text('Wedding dress')).dy,
        lessThan(tester.getTopLeft(find.text(_en.browseAllTravelers)).dy),
      );
      expect(
        tester.getTopLeft(find.text(_en.browseAllTravelers)).dy,
        lessThan(tester.getTopLeft(find.text('Nadia')).dy),
        reason: 'the whole list comes after',
      );

      await tester.tap(find.text('Wedding dress'));
      await tester.pumpAndSettle();
      expect(find.text('at request-discovery {id: 5} {}'), findsOneWidget);
    });

    testWidgets('Find parcels starts with the member\'s trips, and one opens '
        'the parcels of that trip', (tester) async {
      final backend = _bothSides()
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          FakeResponse(200, {
            'results': [compatibleRequestFixture(21)],
          }),
        );
      await _pump(tester, const BrowseRequestsScreen(), backend);

      expect(find.text(_en.browseForTrips), findsOneWidget);
      expect(find.text(_en.browseForParcels), findsNothing);
      expect(
        tester.getTopLeft(find.text(_en.browseAllParcels)).dy,
        lessThan(tester.getTopLeft(find.text('Passport photos')).dy),
        reason: 'the whole list comes after',
      );

      await tester.tap(find.text(_en.browseParcelsFit(1)));
      await tester.pumpAndSettle();

      expect(find.byType(TripRequestsPage), findsOneWidget);
      expect(
        backend
            .lastTo('GET', '/api/matches/compatible-requests')!
            .query['journey_id'],
        3,
      );
      expect(find.text(_en.requestCarryAction), findsOneWidget);
    });

    testWidgets('with nothing that fits, the list stands alone', (
      tester,
    ) async {
      for (final backend in [
        discoveryBackend(),
        _matchesBackend(sender: senderMatches(const [])),
      ]) {
        backend.on('GET', '/api/discovery/trips', _oneTrip);
        await _pump(tester, const BrowseTripsScreen(), backend);

        expect(find.text('Nadia'), findsOneWidget);
        expect(find.text(_en.browseForParcels), findsNothing);
        expect(find.text(_en.browseAllTravelers), findsNothing);
      }
    });

    testWidgets('they step aside once the list is narrowed', (tester) async {
      await _pump(tester, const BrowseTripsScreen(), _bothSides());
      expect(find.text(_en.browseForParcels), findsOneWidget);

      await tester.tap(_chip('From France to Algeria'));
      await tester.pumpAndSettle();

      expect(find.text('Nadia'), findsOneWidget);
      expect(find.text(_en.browseForParcels), findsNothing);
      expect(find.text(_en.browseAllTravelers), findsNothing);
    });

    testWidgets('a failed matches read leaves the list whole', (tester) async {
      final backend = _matchesBackend(sender: _boom)
        ..on('GET', '/api/discovery/trips', _oneTrip);
      await _pump(tester, const BrowseTripsScreen(), backend);

      expect(find.text('Nadia'), findsOneWidget);
      expect(find.text(_en.browseForParcels), findsNothing);
      expect(find.text(_en.actionRetry), findsNothing);
    });

    testWidgets('a guest\'s lists read no matches', (tester) async {
      final backend = _bothSides();
      await _pump(tester, const BrowseTripsScreen(), backend, guest: true);
      expect(find.text('Nadia'), findsOneWidget);
      await _pump(tester, const BrowseRequestsScreen(), backend, guest: true);
      expect(find.text('Passport photos'), findsOneWidget);

      expect(
        backend.to('GET', '/api/discovery/matches'),
        isEmpty,
        reason: 'matches are the member\'s own',
      );
      expect(find.text(_en.browseForTrips), findsNothing);
    });
  });

  group('"I can carry this" on a parcel that fits the trip', () {
    const interest = '/api/discovery/requests/21/interest';

    /// The parcels trip 3 could carry, with [parcel] the only one.
    Future<FakeBackend> pumpTrip(
      WidgetTester tester, {
      required Map<String, dynamic> parcel,
      FakeResponse? answer,
    }) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/matches/compatible-requests',
          FakeResponse(200, {
            'results': [parcel],
          }),
        )
        ..on(
          'POST',
          interest,
          answer ??
              const FakeResponse(201, {
                'request_id': 21,
                'journey_id': 3,
                'created': true,
              }),
        );
      await _pump(
        tester,
        const TripRequestsPage(journeyId: 3, live: true),
        backend,
      );
      return backend;
    }

    testWidgets('sends the signal for that pair and says so', (tester) async {
      final backend = await pumpTrip(
        tester,
        parcel: compatibleRequestFixture(21),
      );

      await tester.tap(find.text(_en.requestCarryAction));
      await tester.pumpAndSettle();

      expect(backend.lastTo('POST', interest)!.body, {'journey_id': 3});
      expect(find.text(_en.carrySentTitle), findsOneWidget);
      expect(
        find.text(_en.requestCarryAction),
        findsNothing,
        reason: 'the same signal is not offered twice',
      );
    });

    testWidgets('a partial match shows its lines and the sent signal says the '
        'parcel can change', (tester) async {
      await pumpTrip(
        tester,
        parcel: {
          ...compatibleRequestFixture(21),
          'compatibility': {
            'compatible': false,
            'rejection_codes': ['delivery_city_differs'],
            'start_leg_id': 1,
            'end_leg_id': 1,
          },
          'route_difference': {
            'pickup': null,
            'delivery': {
              'place': {
                'id': 7,
                'name': 'Constantine',
                'display_label': 'Constantine',
                'place_type': 'locality',
                'country_code': 'DZ',
                'iata_code': null,
                'matching_locality_id': 7,
              },
              'distance_km': 95,
            },
          },
        },
        answer: const FakeResponse(201, {
          'request_id': 21,
          'journey_id': 3,
          'created': true,
          'differences': ['delivery_city_differs'],
        }),
      );

      expect(find.text(_en.partialLabelNearbyDelivery), findsOneWidget);
      expect(
        find.text(
          'This trip arrives in Constantine, 95 km from your delivery city.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text(_en.requestCarryAction));
      await tester.pumpAndSettle();

      expect(find.text(_en.carrySentTitle), findsOneWidget);
      expect(find.text(_en.carrySentPartialBody), findsOneWidget);
      expect(find.text(_en.requestCarryAction), findsNothing);
    });

    testWidgets('a parcel whose pickup time passed is labelled and can still '
        'be signalled', (tester) async {
      final backend = await pumpTrip(
        tester,
        parcel: compatibleRequestFixture(21, pickupWindowPassed: true),
      );

      expect(find.text(_en.discoveryPickupTimePassed), findsOneWidget);
      await tester.tap(find.text(_en.requestCarryAction));
      await tester.pumpAndSettle();

      expect(backend.lastTo('POST', interest), isNotNull);
      expect(find.text(_en.carrySentTitle), findsOneWidget);
    });

    testWidgets('a refusal from the server is shown as the server\'s reasons', (
      tester,
    ) async {
      await pumpTrip(
        tester,
        parcel: compatibleRequestFixture(21),
        answer: const FakeResponse(409, {
          'code': 'incompatible_candidate',
          'rejection_codes': [
            'delivery_before_deadline',
            'pickup_within_ready_window',
            'a_code_from_the_future',
          ],
        }),
      );

      await tester.tap(find.text(_en.requestCarryAction));
      await tester.pumpAndSettle();

      for (final (line, reason) in [
        (_en.carryIncompatible, 'the refusal'),
        (_en.rejectDeadline, 'its first reason'),
        (_en.rejectPickupWindow, 'its second reason'),
        (
          _en.rejectGeneric,
          'an unknown code becomes the generic line, never raw text',
        ),
      ]) {
        expect(find.textContaining(line), findsOneWidget, reason: reason);
      }
      expect(find.textContaining('a_code_from_the_future'), findsNothing);
      expect(
        find.text(_en.requestCarryAction),
        findsOneWidget,
        reason: 'can be tried again',
      );
    });

    testWidgets('a failed read of the trip\'s parcels has its own retry', (
      tester,
    ) async {
      var failing = true;
      final backend = discoveryBackend()
        ..handle('GET', '/api/matches/compatible-requests', (_) {
          return failing
              ? _boom
              : FakeResponse(200, {
                  'results': [compatibleRequestFixture(21)],
                });
        });
      await _pump(
        tester,
        const TripRequestsPage(journeyId: 3, live: true),
        backend,
      );
      expect(find.text(_en.actionRetry), findsOneWidget);
      expect(find.text(_en.tripFindParcels), findsOneWidget);

      failing = false;
      await tester.tap(find.text(_en.actionRetry));
      await tester.pumpAndSettle();

      expect(find.text(_en.requestCarryAction), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(backend.to('GET', '/api/matches'), hasLength(1));
    });
  });

  group('the lists, for a guest', () {
    testWidgets('loading is its own state, not an empty one', (tester) async {
      final answer = Completer<FakeResponse>();
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/trips', (_) => answer.future);
      await pumpDiscovery(
        tester,
        const BrowseTripsScreen(),
        backend,
        device: _tall,
        settle: false,
        guest: true,
      );
      await tester.pump();

      // Before any answer: neither "nothing here" copy nor a failure.
      expect(find.text(_en.browseTripsEmptyTitle), findsNothing);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(find.byType(SkeletonBox), findsWidgets);

      answer.complete(_oneTrip);
      await tester.pumpAndSettle();
      expect(find.text('Nadia'), findsOneWidget);
      expect(find.byType(SkeletonBox), findsNothing);
    });

    testWidgets('a refresh that fails keeps what was loaded and says so', (
      tester,
    ) async {
      var calls = 0;
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/trips', (_) {
          calls++;
          return calls == 1 ? _oneTrip : _boom;
        });
      await _pump(tester, const BrowseTripsScreen(), backend, guest: true);
      expect(find.text('Nadia'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, 2400));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(tester.takeException(), isNull);
      expect(find.text('Nadia'), findsOneWidget, reason: 'content stays');
      expect(find.text(_en.discoveryShowingEarlier), findsOneWidget);
    });

    testWidgets('the corridor chips narrow the list by country pair', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/trips', (r) {
          return r.query['origin_country'] == 'FR'
              ? discoveryPage([tripCardFixture(12, name: 'Lina')])
              : _oneTrip;
        });
      await _pump(tester, const BrowseTripsScreen(), backend, guest: true);
      expect(find.text('Nadia'), findsOneWidget);

      await tester.tap(_chip('From France to Algeria'));
      await tester.pumpAndSettle();

      final sent = backend.lastTo('GET', '/api/discovery/trips')!;
      expect(sent.query['origin_country'], 'FR');
      expect(sent.query['destination_country'], 'DZ');
      expect(find.text('Lina'), findsOneWidget);
      expect(find.text('Nadia'), findsNothing);

      await tester.tap(_chip(_en.corridorAll));
      await tester.pumpAndSettle();
      expect(find.text('Nadia'), findsOneWidget);
    });

    testWidgets('the chips are the six launch corridors, nothing else', (
      tester,
    ) async {
      await _pump(
        tester,
        const BrowseRequestsScreen(),
        discoveryBackend(),
        guest: true,
      );

      for (final label in [
        'From France to Algeria',
        'From Algeria to France',
        'From Spain to Algeria',
        'From Algeria to Spain',
        'From Germany to Algeria',
        'From Algeria to Germany',
      ]) {
        expect(_chip(label), findsOneWidget, reason: label);
      }
      expect(Corridor.launchCorridors, hasLength(6));
      expect(_chip(_en.corridorAll, selected: true), findsOneWidget);
    });

    testWidgets('one switched-off or failing list says nothing of the other', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/trips',
          const FakeResponse(200, {'state': 'disabled', 'results': <Object>[]}),
        )
        ..on('GET', '/api/discovery/requests', _boom);

      await _pump(tester, const BrowseTripsScreen(), backend, guest: true);
      expect(find.text(_en.discoveryListingsOffTitle), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(backend.to('GET', '/api/discovery/requests'), isEmpty);

      await _pump(tester, const BrowseRequestsScreen(), backend, guest: true);
      expect(find.text(_en.actionRetry), findsOneWidget);
      expect(find.text(_en.discoveryListingsOffTitle), findsNothing);

      backend.on('GET', '/api/discovery/requests', _oneParcel);
      await tester.tap(find.text(_en.actionRetry));
      await tester.pumpAndSettle();
      expect(find.text('Passport photos'), findsOneWidget);
      expect(find.text(_en.actionRetry), findsNothing);
      expect(backend.to('GET', '/api/discovery/requests'), hasLength(2));
    });

    testWidgets('an empty list says what to do next, and an empty route goes '
        'back to every route', (tester) async {
      await _pump(
        tester,
        const BrowseRequestsScreen(),
        discoveryBackend(),
        guest: true,
      );
      expect(find.text(_en.browseRequestsEmptyTitle), findsOneWidget);
      expect(find.text(_en.browseRequestsEmptyBody), findsOneWidget);
      expect(find.text(_en.browseRequestsEmptyAction), findsOneWidget);

      await tester.tap(_chip('From France to Algeria'));
      await tester.pumpAndSettle();
      expect(find.text(_en.browseNoMatchTitle), findsOneWidget);

      await tester.tap(find.text(_en.browseClearFilters));
      await tester.pumpAndSettle();
      expect(find.text(_en.browseNoMatchTitle), findsNothing);
      expect(find.text(_en.browseRequestsEmptyTitle), findsOneWidget);
    });
  });

  group('the opt-in card', () {
    testWidgets('previews the card, and "Show my profile" turns it on', (
      tester,
    ) async {
      var shown = true;
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/profile/me', (_) {
          return FakeResponse(200, ownProfileFixture(showPrompt: shown));
        })
        ..handle('PUT', '/api/discovery/profile/me', (_) {
          shown = false;
          return FakeResponse(
            200,
            ownProfileFixture(state: 'visible', discoverable: true),
          );
        });
      await _pumpHome(tester, backend);

      expect(find.text('Be found on Wassla'), findsOneWidget);
      expect(find.text('This is what others would see'), findsOneWidget);
      expect(
        find.text('Amina'),
        findsOneWidget,
        reason: 'the server\'s own card',
      );

      await tester.tap(find.text('Show my profile'));
      await tester.pumpAndSettle();

      expect(backend.lastTo('PUT', '/api/discovery/profile/me')!.body, {
        'is_discoverable': true,
      });
      expect(find.text('Be found on Wassla'), findsNothing);
    });

    testWidgets('"Not now" only dismisses it', (tester) async {
      var shown = true;
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/profile/me', (_) {
          return FakeResponse(200, ownProfileFixture(showPrompt: shown));
        })
        ..handle('PUT', '/api/discovery/profile/me', (_) {
          shown = false;
          return FakeResponse(200, ownProfileFixture());
        });
      await _pumpHome(tester, backend);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(backend.lastTo('PUT', '/api/discovery/profile/me')!.body, {
        'prompt_dismissed': true,
      });
      expect(find.text('Be found on Wassla'), findsNothing);
    });

    testWidgets('is absent when the server does not ask for it', (
      tester,
    ) async {
      await _pumpHome(tester, discoveryBackend());

      expect(find.text('Be found on Wassla'), findsNothing);
    });

    testWidgets('a failed read leaves it out instead of an error', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/profile/me',
          const FakeResponse(500, {'detail': 'boom'}),
        );

      await _pumpHome(tester, backend);

      expect(find.text('Be found on Wassla'), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });
  });

  group('pull to refresh', () {
    testWidgets('re-reads every section once, and only those', (tester) async {
      final backend = discoveryBackend();
      await _pumpHome(tester, backend);
      final before = backend.requests.length;

      await _pullToRefresh(tester);

      final after = backend.requests.skip(before).toList();
      final matches = after
          .where((r) => r.path == '/api/discovery/matches')
          .toList();
      expect(matches, hasLength(2));
      expect(matches.map((r) => r.query['role']).toSet(), {
        'sender',
        'traveler',
      });
      expect(
        after.where((r) => r.path == '/api/discovery/profile/me'),
        hasLength(1),
      );
      expect(after.where((r) => r.path == '/api/discovery/alerts'), isEmpty);
    });
  });

  group('the request budget', () {
    testWidgets('a cold Home reads each discovery section exactly once', (
      tester,
    ) async {
      final backend = discoveryBackend();
      await _pumpHome(tester, backend);

      final discovery = backend.requests
          .where((r) => r.path.startsWith('/api/discovery'))
          .toList();
      final matches = discovery
          .where((r) => r.path == '/api/discovery/matches')
          .toList();
      expect(matches, hasLength(2));
      expect(matches.map((r) => r.query['role']).toSet(), {
        'sender',
        'traveler',
      });
      expect(
        discovery.where((r) => r.path == '/api/discovery/profile/me'),
        hasLength(1),
      );
      expect(
        discovery
            .where((r) => r.path != '/api/discovery/matches')
            .map((r) => r.path)
            .toSet(),
        {'/api/discovery/profile/me'},
      );
    });

    testWidgets('every section is read once, near the fold or far below it', (
      tester,
    ) async {
      // A phone, not a tall window: Home's own sections fill the screen, so
      // the matches and opt-in card lie a long way down. They are built with
      // the first frame all the same, and scrolling to them and back never
      // reads them again.
      final backend = discoveryBackend();
      await _pumpHome(
        tester,
        backend,
        device: const DeviceProfile(name: 'short', size: Size(360, 480)),
      );

      for (final role in ['sender', 'traveler']) {
        expect(
          backend
              .to('GET', '/api/discovery/matches')
              .where((r) => r.query['role'] == role),
          hasLength(1),
          reason: role,
        );
      }
      expect(backend.to('GET', '/api/discovery/profile/me'), hasLength(1));

      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -3000),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 3000),
      );
      await tester.pumpAndSettle();

      expect(backend.to('GET', '/api/discovery/matches'), hasLength(2));
      expect(backend.to('GET', '/api/discovery/profile/me'), hasLength(1));
    });
  });

  group('narrow, enlarged and right to left', () {
    testWidgets('Home in Arabic lays out every section without overflow', (
      tester,
    ) async {
      final ar = lookupL(const Locale('ar'));
      final backend = _bothSides()
        ..on(
          'GET',
          '/api/discovery/profile/me',
          FakeResponse(200, ownProfileFixture(showPrompt: true)),
        );

      for (final device in [_tall, _narrow]) {
        await _pumpHome(
          tester,
          backend,
          locale: const Locale('ar'),
          device: device,
        );
        expect(find.text(ar.homeLookTravelersFits), findsOneWidget);
        expect(find.text(ar.homeLookParcelsFits), findsOneWidget);
        expect(find.text(ar.optInTitle), findsOneWidget);
        expect(tester.takeException(), isNull, reason: device.name);
        expect(
          tester.getTopRight(find.text(ar.homeLookTravelers)).dx,
          tester.getTopRight(find.text(ar.homeLookTravelersFits)).dx,
          reason: 'both lines start on the reading side',
        );
      }
    });

    for (final language in ['fr', 'ar']) {
      testWidgets('both lists fit with matches above them, in $language', (
        tester,
      ) async {
        final l = lookupL(Locale(language));
        for (final (screen, title, fits) in [
          (
            const BrowseTripsScreen(),
            l.browseForParcels,
            l.browseTravelersFit(2),
          ),
          (
            const BrowseRequestsScreen(),
            l.browseForTrips,
            l.browseParcelsFit(1),
          ),
        ]) {
          await _pump(
            tester,
            screen,
            _bothSides(),
            locale: Locale(language),
            device: _narrow,
          );
          expect(find.text(title), findsOneWidget);
          expect(find.text(fits), findsOneWidget);
          expect(tester.takeException(), isNull, reason: title);
        }
      });
    }

    testWidgets('the chips start on the reading side in Arabic', (
      tester,
    ) async {
      final ar = lookupL(const Locale('ar'));
      final backend = discoveryBackend()
        ..on('GET', '/api/discovery/trips', _oneTrip);
      await _pump(
        tester,
        const BrowseTripsScreen(),
        backend,
        locale: const Locale('ar'),
        guest: true,
      );

      expect(tester.takeException(), isNull);
      // "All routes" is at the right edge.
      expect(
        tester.getTopRight(_chip(ar.corridorAll)).dx,
        greaterThan(tester.getTopRight(_chip('من فرنسا إلى الجزائر')).dx),
      );
    });
  });
}
