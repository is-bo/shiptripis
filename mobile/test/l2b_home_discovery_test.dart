/// L2B: what others posted, one section and one state at a time. Home keeps
/// one quiet row to it; the sections themselves are on Explore.
///
/// Every section reads on its own, so each test breaks or switches off one and
/// proves the others carry on. The server's cards are rendered as they come;
/// nothing here asks the client to rank, filter or match.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/features/home/explore_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

/// Tall enough that every Home section is on screen, so a test is about what a
/// section shows and not about how far down it is.
const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

Future<void> _pumpHome(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
}) async {
  await pumpDiscovery(
    tester,
    const HomeScreen(),
    backend,
    locale: locale,
    device: device,
  );
}

Future<void> _pumpExplore(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
}) async {
  await pumpDiscovery(
    tester,
    const ExploreScreen(),
    backend,
    locale: locale,
    device: device,
  );
}

Future<void> _pumpGuestExplore(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  DeviceProfile device = _tall,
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
    const ExploreScreen(),
    container: container,
    locale: locale,
    device: device,
    routed: true,
    extraRoutes: discoveryMarkers(),
  );
  await tester.pumpAndSettle();
}

FakeResponse _travelerMatches(List<Map<String, dynamic>> groups) =>
    FakeResponse(200, {
      'state': groups.isEmpty ? 'none' : 'results',
      'groups': groups,
    });

/// Answers both sides of the matches read from one backend.
FakeBackend _matchesBackend({
  List<Map<String, dynamic>>? sender,
  List<Map<String, dynamic>>? traveler,
  String? senderState,
  String? travelerState,
}) => discoveryBackend()
  ..handle('GET', '/api/discovery/matches', (r) {
    if (r.query['role'] == 'traveler') {
      if (travelerState != null) {
        return FakeResponse(200, {
          'state': travelerState,
          'groups': traveler ?? const <Object>[],
        });
      }
      return _travelerMatches(traveler ?? const []);
    }
    if (senderState != null) {
      return FakeResponse(200, {
        'state': senderState,
        'groups': sender ?? const <Object>[],
      });
    }
    return senderMatches(sender ?? const []);
  });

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

void main() {
  group('matches for you', () {
    testWidgets('both sides show when the member has both', (tester) async {
      final backend = _matchesBackend(
        sender: [
          senderMatchGroup(5, [travelerCandidateFixture(101, name: 'Karim')]),
        ],
        traveler: [
          travelerMatchGroup(3, [compatibleRequestFixture(21)]),
        ],
      );
      await _pumpExplore(tester, backend);

      expect(find.text('Matches for you'), findsOneWidget);
      expect(find.text('Karim'), findsOneWidget);
      expect(find.text('I can carry this'), findsOneWidget);
      final roles = backend
          .to('GET', '/api/discovery/matches')
          .map((r) => r.query['role'])
          .toSet();
      expect(roles, {'sender', 'traveler'});
      expect(find.text('Travelers on Wassla'), findsNothing);
    });

    testWidgets('a partial match is labeled and can open the trip', (
      tester,
    ) async {
      final backend = _matchesBackend(
        sender: [
          senderMatchGroup(5, [
            {
              ...travelerCandidateFixture(101, name: 'Karim'),
              'differences': ['delivery_city_differs'],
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
          ]),
        ],
      );
      await _pumpExplore(tester, backend);

      expect(find.text('Other delivery city'), findsOneWidget);
      expect(
        find.text(
          'This trip arrives in Constantine, 95 km from your delivery city.',
        ),
        findsOneWidget,
      );
      expect(find.text('Excellent route match'), findsNothing);
      await tester.tap(find.text('Karim'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('at request-discovery {id: 5}'),
        findsOneWidget,
      );
    });

    testWidgets('a tapped match opens Find Travelers with that trip in focus', (
      tester,
    ) async {
      final backend = _matchesBackend(
        sender: [
          senderMatchGroup(5, [travelerCandidateFixture(101, name: 'Karim')]),
        ],
      );
      await _pumpExplore(tester, backend);

      await tester.tap(find.text('Karim'));
      await tester.pumpAndSettle();

      expect(
        find.text('at request-discovery {id: 5} {journey: 101}'),
        findsOneWidget,
      );
    });

    testWidgets('more matches than shown offers See all on that item', (
      tester,
    ) async {
      final backend = _matchesBackend(
        sender: [
          senderMatchGroup(5, [travelerCandidateFixture(101)], more: true),
        ],
      );
      await _pumpExplore(tester, backend);

      await tester.tap(find.text('See all').first);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('at request-discovery {id: 5}'),
        findsOneWidget,
      );
    });

    testWidgets('with nothing posted, Matches is absent rather than empty', (
      tester,
    ) async {
      await _pumpExplore(tester, discoveryBackend());

      expect(find.text('Matches for you'), findsNothing);
      expect(find.text('No matches yet'), findsNothing);
    });

    testWidgets(
      'while nothing fits yet, Matches says so and asks for nothing',
      (tester) async {
        final backend = _matchesBackend(senderState: 'none');
        await _pumpExplore(tester, backend);

        expect(
          find.textContaining('No traveler fits your open parcels yet'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '"I can carry this" sends the signal for that pair and says so',
      (tester) async {
        final backend =
            _matchesBackend(
              travelerState: 'results',
              traveler: [
                travelerMatchGroup(3, [compatibleRequestFixture(21)]),
              ],
            )..on(
              'POST',
              '/api/discovery/requests/21/interest',
              const FakeResponse(201, {
                'request_id': 21,
                'journey_id': 3,
                'created': true,
              }),
            );
        await _pumpExplore(tester, backend);

        await tester.tap(find.text('I can carry this'));
        await tester.pumpAndSettle();

        expect(
          backend.lastTo('POST', '/api/discovery/requests/21/interest')!.body,
          {'journey_id': 3},
        );
        expect(find.text('Sender notified'), findsOneWidget);
        expect(
          find.text('I can carry this'),
          findsNothing,
          reason: 'the same signal is not offered twice',
        );
      },
    );

    testWidgets(
      'a partial match shows its lines and the sent signal says the parcel '
      'can change',
      (tester) async {
        final backend =
            _matchesBackend(
              travelerState: 'results',
              traveler: [
                travelerMatchGroup(3, [
                  {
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
                ]),
              ],
            )..on(
              'POST',
              '/api/discovery/requests/21/interest',
              const FakeResponse(201, {
                'request_id': 21,
                'journey_id': 3,
                'created': true,
                'differences': ['delivery_city_differs'],
              }),
            );
        await _pumpExplore(tester, backend);

        expect(find.text('Other delivery city'), findsOneWidget);
        expect(
          find.text(
            'This trip arrives in Constantine, 95 km from your delivery city.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('I can carry this'));
        await tester.pumpAndSettle();

        expect(find.text('Sender notified'), findsOneWidget);
        expect(
          find.text(
            'We let the sender know. They can change their parcel to fit your '
            'trip, then ask you to carry it.',
          ),
          findsOneWidget,
        );
        expect(find.text('I can carry this'), findsNothing);
      },
    );

    testWidgets(
      'a parcel whose pickup time passed is labelled and can still be signalled',
      (tester) async {
        final backend =
            _matchesBackend(
              travelerState: 'results',
              traveler: [
                travelerMatchGroup(3, [
                  compatibleRequestFixture(21, pickupWindowPassed: true),
                ]),
              ],
            )..on(
              'POST',
              '/api/discovery/requests/21/interest',
              const FakeResponse(201, {
                'request_id': 21,
                'journey_id': 3,
                'created': true,
              }),
            );
        await _pumpExplore(tester, backend);

        expect(find.text('Pickup time passed'), findsOneWidget);
        await tester.tap(find.text('I can carry this'));
        await tester.pumpAndSettle();

        expect(
          backend.lastTo('POST', '/api/discovery/requests/21/interest'),
          isNotNull,
        );
        expect(find.text('Sender notified'), findsOneWidget);
      },
    );

    testWidgets('a refusal from the server is shown as the server\'s reasons', (
      tester,
    ) async {
      final backend =
          _matchesBackend(
            travelerState: 'results',
            traveler: [
              travelerMatchGroup(3, [compatibleRequestFixture(21)]),
            ],
          )..on(
            'POST',
            '/api/discovery/requests/21/interest',
            const FakeResponse(409, {
              'code': 'incompatible_candidate',
              'rejection_codes': [
                'delivery_before_deadline',
                'pickup_within_ready_window',
                'a_code_from_the_future',
              ],
            }),
          );
      await _pumpExplore(tester, backend);

      await tester.tap(find.text('I can carry this'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining("This parcel doesn't fit that trip"),
        findsOneWidget,
      );
      expect(
        find.textContaining('It would arrive after the deadline.'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'The traveler can’t collect the parcel during its pickup window.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining("The trip and the parcel don't match."),
        findsOneWidget,
        reason: 'an unknown code becomes the generic line, never raw text',
      );
      expect(find.textContaining('a_code_from_the_future'), findsNothing);
      expect(
        find.text('I can carry this'),
        findsOneWidget,
        reason: 'can be tried again',
      );
    });
  });

  group('from Home', () {
    testWidgets('one row opens what others posted', (tester) async {
      await _pumpHome(tester, discoveryBackend());
      expect(find.text('Some fit what you posted'), findsNothing);
      await tester.tap(find.text('Look at trips and parcels'));
      await tester.pumpAndSettle();
      expect(find.textContaining('at explore'), findsOneWidget);
    });

    testWidgets('the row says so when something fits', (tester) async {
      await _pumpHome(
        tester,
        _matchesBackend(
          traveler: [
            travelerMatchGroup(3, [compatibleRequestFixture(21)]),
          ],
        ),
      );
      expect(find.text('Some fit what you posted'), findsOneWidget);
    });

    testWidgets('each listing opens its whole list', (tester) async {
      await _pumpExplore(tester, discoveryBackend());
      await tester.tap(find.text('See all').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('at browse-trips'), findsOneWidget);

      await _pumpExplore(tester, discoveryBackend());
      await tester.tap(find.text('See all').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('at browse-requests'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('one failing side shows its own retry and leaves the rest', (
      tester,
    ) async {
      var failing = true;
      final backend = _matchesBackend()
        ..handle('GET', '/api/discovery/matches', (r) {
          if (r.query['role'] == 'traveler') {
            return _travelerMatches([
              travelerMatchGroup(3, [compatibleRequestFixture(21)]),
            ]);
          }
          return failing
              ? const FakeResponse(500, {'detail': 'boom'})
              : senderMatches([
                  senderMatchGroup(5, [
                    travelerCandidateFixture(101, name: 'Karim'),
                  ]),
                ]);
        });
      await _pumpExplore(tester, backend);

      expect(
        find.text('I can carry this'),
        findsOneWidget,
        reason: 'the other side is unaffected',
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Karim'), findsNothing);

      failing = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.text('Karim'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('loading is its own state, not an empty one', (tester) async {
      final backend = discoveryBackend();
      await pumpDiscovery(
        tester,
        const ExploreScreen(),
        backend,
        device: _tall,
        settle: false,
      );
      await tester.pump();

      // Before any answer: neither "nothing here" copy nor a failure.
      expect(find.text('Nothing listed yet'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      expect(find.byType(SkeletonBox), findsWidgets);
      await tester.pumpAndSettle();
    });

    testWidgets('a refresh that fails keeps what was loaded and says so', (
      tester,
    ) async {
      var calls = 0;
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/trips', (_) {
          calls++;
          return calls == 1
              ? discoveryPage([tripCardFixture(11, name: 'Nadia')])
              : const FakeResponse(500, {'detail': 'boom'});
        });
      await _pumpGuestExplore(tester, backend);
      expect(find.text('Nadia'), findsOneWidget);

      await _pullToRefresh(tester);

      expect(find.text('Nadia'), findsOneWidget, reason: 'content stays');
      expect(find.text('Showing what we loaded earlier'), findsOneWidget);
    });
  });

  group('guest Explore', () {
    testWidgets('shows one carousel each for trips and parcels', (
      tester,
    ) async {
      final backend = discoveryBackend()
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
      await _pumpGuestExplore(tester, backend);

      expect(find.text('Explore Wassla'), findsOneWidget);
      expect(find.text('Trips leaving soon'), findsOneWidget);
      expect(find.text('Nadia'), findsOneWidget);
      expect(find.text('Parcels looking for a traveler'), findsOneWidget);
      expect(find.text('Passport photos'), findsOneWidget);
      expect(
        backend.to('GET', '/api/discovery/matches'),
        isEmpty,
        reason: 'matches are the member\'s own',
      );
    });

    testWidgets('the corridor chips narrow the section by country pair', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/trips', (r) {
          return r.query['origin_country'] == 'FR'
              ? discoveryPage([tripCardFixture(12, name: 'Lina')])
              : discoveryPage([tripCardFixture(11, name: 'Nadia')]);
        });
      await _pumpGuestExplore(tester, backend);
      expect(find.text('Nadia'), findsOneWidget);

      await tester.tap(_chip('From France to Algeria').first);
      await tester.pumpAndSettle();

      final sent = backend.lastTo('GET', '/api/discovery/trips')!;
      expect(sent.query['origin_country'], 'FR');
      expect(sent.query['destination_country'], 'DZ');
      expect(find.text('Lina'), findsOneWidget);
      expect(find.text('Nadia'), findsNothing);
    });

    testWidgets('are the six launch corridors, nothing else', (tester) async {
      await _pumpGuestExplore(tester, discoveryBackend());

      for (final label in [
        'From France to Algeria',
        'From Algeria to France',
        'From Spain to Algeria',
        'From Algeria to Spain',
        'From Germany to Algeria',
        'From Algeria to Germany',
      ]) {
        expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
      }
    });

    testWidgets('a tier staff switched off is absent, not an error', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/trips',
          const FakeResponse(200, {'state': 'disabled', 'results': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/discovery/requests',
          discoveryPage([requestCardFixture(31, title: 'Passport photos')]),
        );
      await _pumpGuestExplore(tester, backend);

      expect(find.text('Trips leaving soon'), findsNothing);
      expect(find.text('Parcels looking for a traveler'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('one failing listing shows its own retry and leaves the rest', (
      tester,
    ) async {
      var failing = true;
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/requests',
          discoveryPage([requestCardFixture(31, title: 'Passport photos')]),
        )
        ..handle('GET', '/api/discovery/trips', (_) {
          return failing
              ? const FakeResponse(500, {'detail': 'boom'})
              : discoveryPage([tripCardFixture(11, name: 'Nadia')]);
        });
      await _pumpGuestExplore(tester, backend);

      expect(find.text('Passport photos'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Nadia'), findsNothing);

      failing = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.text('Nadia'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(backend.to('GET', '/api/discovery/trips'), hasLength(2));
    });

    testWidgets(
      'an empty list says what to do next, and an empty route offers all routes',
      (tester) async {
        await _pumpGuestExplore(tester, discoveryBackend());

        expect(find.text('Nothing listed yet'), findsNWidgets(2));
        expect(
          find.text('Trips that are about to leave will show up here.'),
          findsOneWidget,
        );
        expect(
          find.text('Parcels that need a traveler will show up here.'),
          findsOneWidget,
        );

        await tester.tap(_chip('From France to Algeria').first);
        await tester.pumpAndSettle();

        expect(find.text('Nothing on this route yet'), findsOneWidget);
        final empty = find.byType(AppEmptyState).first;
        await tester.tap(
          find.descendant(of: empty, matching: find.text('All routes')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Nothing on this route yet'), findsNothing);
      },
    );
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

  group('right to left', () {
    testWidgets('Home in Arabic lays out every section without overflow', (
      tester,
    ) async {
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/matches', (r) {
          if (r.query['role'] == 'traveler') {
            return const FakeResponse(200, {
              'state': 'no_active_items',
              'groups': <Object>[],
            });
          }
          return senderMatches([
            senderMatchGroup(5, [travelerCandidateFixture(101, name: 'كريم')]),
          ]);
        })
        ..on(
          'GET',
          '/api/discovery/profile/me',
          FakeResponse(200, ownProfileFixture(showPrompt: true)),
        );

      await _pumpHome(tester, backend, locale: const Locale('ar'));
      expect(find.text('بعضها يناسب ما نشرته'), findsOneWidget);
      expect(find.text('كن ظاهرًا على Wassla'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _pumpExplore(tester, backend, locale: const Locale('ar'));
      expect(find.text('مطابقات لك'), findsOneWidget);
      expect(find.text('استكشف Wassla'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('and in French at the narrowest phone width', (tester) async {
      final backend = discoveryBackend()
        ..handle('GET', '/api/discovery/matches', (r) {
          if (r.query['role'] == 'traveler') {
            return const FakeResponse(200, {
              'state': 'no_active_items',
              'groups': <Object>[],
            });
          }
          return senderMatches([
            senderMatchGroup(5, [travelerCandidateFixture(101, name: 'Karim')]),
          ]);
        });

      await _pumpExplore(
        tester,
        backend,
        locale: const Locale('fr'),
        device: const DeviceProfile(name: 'narrowest', size: Size(320, 3000)),
      );

      expect(find.text('Correspondances pour vous'), findsOneWidget);
      expect(find.text('Explorer Wassla'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Guest Explore in Arabic reads right to left', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/trips',
          discoveryPage([tripCardFixture(11, name: 'نادية')]),
        )
        ..on(
          'GET',
          '/api/discovery/requests',
          discoveryPage([
            requestCardFixture(31, title: 'طرود', sender: 'ليلى'),
          ]),
        );
      await _pumpGuestExplore(tester, backend, locale: const Locale('ar'));

      expect(find.text('رحلات تنطلق قريبًا'), findsOneWidget);
      expect(find.text('طرود تبحث عن مسافر'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The chips start on the reading side: "All routes" is at the right edge.
      final all = tester.getTopRight(find.text('كل المسارات').first).dx;
      final first = tester
          .getTopRight(find.bySemanticsLabel('من فرنسا إلى الجزائر').first)
          .dx;
      expect(all, greaterThan(first));
    });
  });
}
