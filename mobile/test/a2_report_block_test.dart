/// A2: report and block on public profiles, trips and parcel requests.
///
/// The server contract is exercised through the real repositories and screens:
/// what the app sends for each kind, who may see the menu, what a guest meets,
/// and what the server's refusals read like.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/identity.dart';
import 'package:shiptrip/features/auth/account_gate.dart';
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/discovery/person_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

final L _en = lookupL(const Locale('en'));
final L _ar = lookupL(const Locale('ar'));

/// The title of the page that Nadia's trip opens.
final String _nadiaPage = _en.tripPersonGoing('Nadia', 'Algiers');

Map<String, dynamic> _personPage({String id = 'p-1', String name = 'Samira'}) =>
    {
      'state': 'results',
      'profile': profileCardFixture(id: id, name: name),
      'trips': <Object>[],
      'requests': <Object>[],
    };

/// A server that lists one profile, one trip and one request, and records the
/// reports and blocks the app files.
class _Server {
  _Server({
    String profileId = 'p-1',
    Map<String, dynamic>? person,
    List<Map<String, dynamic>> trips = const [],
    List<Map<String, dynamic>> requests = const [],
  }) {
    backend
      ..emptyDiscovery()
      ..on(
        'GET',
        '/api/discovery/people/$profileId',
        FakeResponse(200, person ?? _personPage(id: profileId)),
      )
      ..on('GET', '/api/discovery/trips', discoveryPage(trips))
      ..on('GET', '/api/discovery/requests', discoveryPage(requests))
      ..handle('POST', reportsPath, (_) {
        reports++;
        return reportsError ?? const FakeResponse(201, {'reported': true});
      })
      ..handle('POST', blocksPath, (_) {
        blocks++;
        return blocksError ?? const FakeResponse(204, <String, dynamic>{});
      });
  }

  static const reportsPath = '/api/discovery/reports';
  static const blocksPath = '/api/discovery/blocks';

  final FakeBackend backend = FakeBackend();
  int reports = 0;
  int blocks = 0;
  FakeResponse? reportsError;
  FakeResponse? blocksError;
}

Future<void> _openMenu(WidgetTester tester, L l) async {
  await tester.tap(find.byTooltip(l.listingSafetyMenu));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _sendReport(WidgetTester tester, L l, String reason) async {
  await _choose(tester, reason);
  await tester.tap(find.text(l.chatReportSend));
  await tester.pumpAndSettle();
}

void main() {
  group('reporting a public listing', () {
    testWidgets('a profile is reported by its public id, and blocked in the '
        'same step', (tester) async {
      final server = _Server();
      await pumpDiscovery(
        tester,
        const PersonScreen(profileId: 'p-1'),
        server.backend,
      );

      await _openMenu(tester, _en);
      expect(find.text(_en.reviewsReportAction), findsOneWidget);
      expect(find.text(_en.chatBlockAction), findsOneWidget);
      await _choose(tester, _en.reviewsReportAction);

      expect(find.text(_en.listingReportProfileTitle), findsOneWidget);
      expect(find.text(_en.listingReportReasonProhibited), findsOneWidget);
      expect(find.text(_en.listingReportReasonFake), findsOneWidget);

      await _choose(tester, _en.listingReportReasonFake);
      await tester.enterText(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(TextField),
        ),
        'Fake listing',
      );
      await tester.ensureVisible(find.text(_en.chatReportAlsoBlock));
      await tester.tap(find.text(_en.chatReportAlsoBlock));
      await tester.tap(find.text(_en.chatReportSend));
      await tester.pumpAndSettle();

      expect(server.backend.lastTo('POST', _Server.reportsPath)!.body, {
        'kind': 'profile',
        'public_id': 'p-1',
        'reason': 'fake',
        'note': 'Fake listing',
      });
      expect(server.backend.lastTo('POST', _Server.blocksPath)!.body, {
        'kind': 'profile',
        'public_id': 'p-1',
      });
      expect(find.text(_en.chatBlockDone), findsOneWidget);
      expect(
        find.byType(PersonScreen),
        findsNothing,
        reason: 'a blocked profile is gone, so its page closes',
      );
    });

    testWidgets('a trip is reported by its journey id', (tester) async {
      final server = _Server(trips: [tripCardFixture(11, name: 'Nadia')]);
      await pumpDiscovery(tester, const BrowseTripsScreen(), server.backend);

      await tester.tap(find.text('Nadia'));
      await tester.pumpAndSettle();
      await _openMenu(tester, _en);
      await _choose(tester, _en.reviewsReportAction);
      expect(find.text(_en.listingReportTripTitle), findsOneWidget);
      await _sendReport(tester, _en, _en.listingReportReasonProhibited);

      expect(server.backend.lastTo('POST', _Server.reportsPath)!.body, {
        'kind': 'trip',
        'id': 11,
        'reason': 'prohibited',
        'note': '',
      });
      expect(server.backend.to('POST', _Server.blocksPath), isEmpty);
      expect(find.text(_en.chatReportSent), findsOneWidget);
      expect(find.text(_nadiaPage), findsOneWidget);
    });

    testWidgets('a parcel request is reported by its request id', (
      tester,
    ) async {
      final server = _Server(
        requests: [
          requestCardFixture(31, title: 'Passport photos', sender: 'Yacine'),
        ],
      );
      await pumpDiscovery(tester, const BrowseRequestsScreen(), server.backend);

      await tester.tap(find.text('Passport photos'));
      await tester.pumpAndSettle();
      await _openMenu(tester, _en);
      await _choose(tester, _en.reviewsReportAction);
      expect(find.text(_en.listingReportRequestTitle), findsOneWidget);
      await _sendReport(tester, _en, _en.chatReportReasonSpam);

      expect(server.backend.lastTo('POST', _Server.reportsPath)!.body, {
        'kind': 'request',
        'id': 31,
        'reason': 'spam',
        'note': '',
      });
      expect(find.text(_en.chatReportSent), findsOneWidget);
    });
  });

  group('blocking a listing owner', () {
    testWidgets('asks first, calls the API, closes the detail and re-reads '
        'the list', (tester) async {
      final server = _Server(trips: [tripCardFixture(11, name: 'Nadia')]);
      await pumpDiscovery(tester, const BrowseTripsScreen(), server.backend);
      expect(server.backend.to('GET', '/api/discovery/trips'), hasLength(1));

      await tester.tap(find.text('Nadia'));
      await tester.pumpAndSettle();
      await _openMenu(tester, _en);
      await _choose(tester, _en.chatBlockAction);

      expect(find.text(_en.listingBlockConfirmTitle('Nadia')), findsOneWidget);
      expect(find.text(_en.listingBlockConfirmBody), findsOneWidget);

      // Backing out blocks nobody.
      await tester.tap(find.text(_en.actionCancel));
      await tester.pumpAndSettle();
      expect(server.backend.to('POST', _Server.blocksPath), isEmpty);

      await _openMenu(tester, _en);
      await _choose(tester, _en.chatBlockAction);
      await tester.tap(find.widgetWithText(TextButton, _en.chatBlockAction));
      await tester.pumpAndSettle();

      expect(server.backend.lastTo('POST', _Server.blocksPath)!.body, {
        'kind': 'trip',
        'id': 11,
      });
      expect(find.text(_nadiaPage), findsNothing);
      expect(
        server.backend.to('GET', '/api/discovery/trips'),
        hasLength(2),
        reason: 'the list that showed the traveler is read again',
      );
      expect(find.text(_en.chatBlockDone), findsOneWidget);
    });
  });

  group('the menu never offers your own content', () {
    testWidgets('not on your own profile', (tester) async {
      final server = _Server(
        profileId: 'me',
        person: _personPage(id: 'me', name: 'Amina'),
      );
      // emptyDiscovery's own profile card is the one with id 'me'.
      await pumpDiscovery(
        tester,
        const PersonScreen(profileId: 'me'),
        server.backend,
      );
      expect(find.byTooltip(_en.listingSafetyMenu), findsNothing);
    });

    testWidgets('not on your own trip', (tester) async {
      final server = _Server(trips: [tripCardFixture(11, name: 'Amina')])
        ..backend.on(
          'GET',
          '/api/journeys',
          FakeResponse(200, [liveJourneyFixture(11)]),
        );
      await pumpDiscovery(tester, const BrowseTripsScreen(), server.backend);

      await tester.tap(find.text('Amina'));
      await tester.pumpAndSettle();
      expect(
        find.text(_en.tripPersonGoing('Amina', 'Algiers')),
        findsOneWidget,
      );
      expect(find.byTooltip(_en.listingSafetyMenu), findsNothing);
    });

    testWidgets('not on your own parcel request', (tester) async {
      final server =
          _Server(requests: [requestCardFixture(31, title: 'Passport photos')])
            ..backend.on(
              'GET',
              '/api/parcels',
              FakeResponse(200, [
                ownRequestFixture(31, title: 'Passport photos'),
              ]),
            );
      await pumpDiscovery(tester, const BrowseRequestsScreen(), server.backend);

      await tester.tap(find.text('Passport photos'));
      await tester.pumpAndSettle();
      expect(find.text(_en.requestCarryAction), findsOneWidget);
      expect(find.byTooltip(_en.listingSafetyMenu), findsNothing);
    });
  });

  group('a guest', () {
    testWidgets('is asked for an account before reporting', (tester) async {
      final server = _Server();
      await _pumpGuest(
        tester,
        server.backend,
        const PersonScreen(profileId: 'p-1'),
      );

      await _openMenu(tester, _en);
      await _choose(tester, _en.reviewsReportAction);

      expect(find.byType(AccountGateScreen), findsOneWidget);
      expect(find.text(_en.accountReasonReportTitle), findsOneWidget);
      expect(server.backend.to('POST', _Server.reportsPath), isEmpty);

      await tester.tap(find.byType(PageCloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(AccountGateScreen), findsNothing);

      // Blocking asks for the same account, and sends nothing either.
      await _openMenu(tester, _en);
      await _choose(tester, _en.chatBlockAction);
      expect(find.byType(AccountGateScreen), findsOneWidget);
      expect(server.backend.to('POST', _Server.blocksPath), isEmpty);
      await tester.tap(find.byType(PageCloseButton));
      await tester.pumpAndSettle();
    });
  });

  group('designed refusal copy', () {
    testWidgets('a listing that just went away says so in the report sheet', (
      tester,
    ) async {
      final server = _Server(trips: [tripCardFixture(11, name: 'Nadia')])
        ..reportsError = const FakeResponse(404, {'code': 'not_found'});
      await pumpDiscovery(tester, const BrowseTripsScreen(), server.backend);

      await tester.tap(find.text('Nadia'));
      await tester.pumpAndSettle();
      await _openMenu(tester, _en);
      await _choose(tester, _en.reviewsReportAction);
      await _sendReport(tester, _en, _en.chatReportReasonSpam);

      expect(find.text(_en.listingGone), findsOneWidget);
      expect(
        find.text(_en.listingReportTripTitle),
        findsOneWidget,
        reason: 'the sheet stays open so the person can retry or leave',
      );
    });

    testWidgets('own content is refused with its own sentence', (tester) async {
      final server = _Server(trips: [tripCardFixture(11, name: 'Nadia')])
        ..blocksError = const FakeResponse(400, {'code': 'own_content'});
      await pumpDiscovery(tester, const BrowseTripsScreen(), server.backend);

      await tester.tap(find.text('Nadia'));
      await tester.pumpAndSettle();
      await _openMenu(tester, _en);
      await _choose(tester, _en.chatBlockAction);
      await tester.tap(find.widgetWithText(TextButton, _en.chatBlockAction));
      await tester.pumpAndSettle();

      expect(find.text(_en.listingOwnContent), findsOneWidget);
      expect(
        find.text(_nadiaPage),
        findsOneWidget,
        reason: 'nothing was blocked, so the detail stays',
      );
    });
  });

  testWidgets('the menu, report sheet and block dialog fit a small phone in '
      'Arabic at enlarged text', (tester) async {
    final server = _Server(trips: [tripCardFixture(11, name: 'Nadia')]);
    await pumpDiscovery(
      tester,
      const BrowseTripsScreen(),
      server.backend,
      locale: const Locale('ar'),
      device: const DeviceProfile(
        name: 'Arabic 320x640 at 1.3x',
        size: Size(320, 640),
        textScale: 1.3,
      ),
    );

    await tester.tap(find.text('Nadia'));
    await tester.pumpAndSettle();
    await _openMenu(tester, _ar);
    await _choose(tester, _ar.reviewsReportAction);

    expect(find.text(_ar.listingReportTripTitle), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text(_ar.listingReportTripTitle))),
      TextDirection.rtl,
    );
    await tester.ensureVisible(find.text(_ar.chatReportSend));
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip(_ar.a11yCloseSheet).last);
    await tester.pumpAndSettle();
    await _openMenu(tester, _ar);
    await _choose(tester, _ar.chatBlockAction);

    expect(find.text(_ar.listingBlockConfirmTitle('Nadia')), findsOneWidget);
    expect(find.text(_ar.listingBlockConfirmBody), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// Pumps [screen] for a guest: the real client and session, nobody signed in.
Future<ProviderContainer> _pumpGuest(
  WidgetTester tester,
  FakeBackend backend,
  Widget screen,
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
    extraRoutes: [
      ...discoveryMarkers(),
      GoRoute(
        path: '/auth/continue',
        name: Routes.accountGate,
        builder: (_, state) => AccountGateScreen(
          reason: AccountReason.parse(state.uri.queryParameters['reason']),
        ),
      ),
    ],
  );
  await tester.pumpAndSettle();
  return container;
}
