/// L5B: trip progress, from the traveler's button to the sender's timeline.
///
/// A report is a statement. The tests assert what is sent (only `{kind}`),
/// what the screens offer (exactly what the server lists), and that no
/// failure is turned into a fake success or queued for later.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/design/components/sheets.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/domain/progress.dart';
import 'package:shiptrip/domain/transport_mode.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/trip_page.dart';

const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

Map<String, dynamic> _report(
  int id,
  String kind, {
  bool canRetract = false,
  String reportedAt = '2026-12-02T10:05:00Z',
  String? retractedAt,
}) => {
  'id': id,
  'kind': kind,
  'source': 'traveler',
  'reported_at': reportedAt,
  'retracted_at': retractedAt,
  'can_retract': canRetract,
  'retractable_until': '2026-12-02T10:15:00Z',
};

Map<String, dynamic> _action(
  String kind, {
  bool now = true,
  String at = '2026-12-01T10:00:00Z',
}) => {'kind': kind, 'available_at': at, 'can_report_now': now};

Map<String, dynamic> _leg(
  int id,
  int position,
  String from,
  String to, {
  List<Map<String, dynamic>> reports = const [],
  List<Map<String, dynamic>> actions = const [],
}) => {
  'leg_id': id,
  'position': position,
  'mode': 'DRIVE',
  'origin_name': from,
  'destination_name': to,
  'depart_at': '2026-12-02T10:00:00Z',
  'arrive_at': '2026-12-02T13:00:00Z',
  'reports': reports,
  'next_actions': actions,
};

Map<String, dynamic> _progress(List<Map<String, dynamic>> legs) => {
  'journey_id': 9,
  'status': 'active',
  'legs': legs,
};

Map<String, dynamic> _journey() {
  final base = liveJourneyFixture(9);
  return {
    ...base,
    'legs': [
      {
        'id': 100,
        'position': 0,
        'mode': 'DRIVE',
        'origin_place': base['start_place'],
        'destination_place': base['destination_place'],
        'depart_at': '2026-12-02T10:00:00Z',
        'arrive_at': '2026-12-02T13:00:00Z',
        'capacity_kg': '10.00',
        'flight_number': '',
        'proof_required': false,
        'proof_state': 'not_required',
        'proofs': const <Object>[],
        'distance_meters': 1500000,
      },
    ],
  };
}

FakeBackend _journeyBackend(Map<String, dynamic> progress) => discoveryBackend()
  ..on('GET', '/api/journeys/9', FakeResponse(200, _journey()))
  ..on('GET', '/api/journeys/9/progress', FakeResponse(200, progress))
  ..on(
    'GET',
    '/api/matches/compatible-requests',
    FakeResponse(200, {'candidates': <Object>[]}),
  );

L _l(WidgetTester tester) => L.of(tester.element(find.byType(Scaffold).first));

Future<void> _pumpJourney(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = const Locale('en'),
  int? askLegId,
  ProgressKind? askKind,
}) => pumpDiscovery(
  tester,
  JourneyDetailScreen(journeyId: 9, askLegId: askLegId, askKind: askKind),
  backend,
  locale: locale,
  device: _tall,
);

void main() {
  // -------------------------------------------------------------------------
  group('the contract', () {
    test('a journey progress read keeps reports, actions and order', () {
      final progress = JourneyProgress.fromJson(
        _progress([
          _leg(2, 1, 'Marseille', 'Algiers', actions: [_action('departed')]),
          _leg(
            1,
            0,
            'Paris',
            'Marseille',
            reports: [
              _report(5, 'departed'),
              _report(6, 'arrived', retractedAt: '2026-12-02T11:00:00Z'),
            ],
            actions: [_action('arrived')],
          ),
        ]),
      );

      expect(progress.legs.map((l) => l.legId), [1, 2]);
      final first = progress.legs.first;
      expect(first.liveReports.map((r) => r.kind), [ProgressKind.departed]);
      expect(first.primaryAction?.kind, ProgressKind.arrived);
      expect(first.isFinished, isFalse);
    });

    test('an unknown kind is dropped, not guessed', () {
      expect(ProgressKind.parse('teleported'), isNull);
      final progress = JourneyProgress.fromJson(
        _progress([
          _leg(
            1,
            0,
            'A',
            'B',
            reports: [_report(5, 'teleported')],
            actions: [_action('teleported')],
          ),
        ]),
      );
      expect(progress.legs.single.reports, isEmpty);
      expect(progress.legs.single.nextActions, isEmpty);
    });

    test('a funded deal carries its tracking legs, unknown steps dropped', () {
      final deal = Deal.fromJson({
        ...dealFixture(),
        'tracking': [
          {
            'leg_id': 100,
            'position': 0,
            'mode': 'FLIGHT',
            'events': [
              {
                'kind': 'departed',
                'scheduled_at': '2026-12-02T10:00:00Z',
                'expected_at': null,
                'confirmed_at': '2026-12-02T10:05:00Z',
                'state': 'confirmed',
              },
              {
                'kind': 'teleported',
                'scheduled_at': '2026-12-02T12:00:00Z',
                'state': 'confirmed',
              },
              {
                'kind': 'arrived',
                'scheduled_at': '2026-12-02T13:00:00Z',
                'state': 'whenever',
              },
            ],
          },
        ],
      });

      final leg = deal.tracking.single;
      expect(leg.legId, 100);
      expect(leg.mode, TransportMode.flight);
      expect(leg.events.map((e) => e.kind), [ProgressKind.departed]);
      expect(leg.events.single.isConfirmed, isTrue);
      // A deal without a tracking block has nothing to draw.
      expect(Deal.fromJson(dealFixture()).tracking, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('where a reminder goes', () {
    const reminder = {
      'journey_id': '9',
      'leg_id': '100',
      'progress_kind': 'departed',
      'channel': 'journey.leg_reminder',
    };

    test('a push opens the journey with the question for that leg', () {
      final uri = Uri.parse(pushLocation(reminder)!);
      expect(uri.path, '/journeys/9');
      expect(uri.queryParameters, {'leg': '100', 'ask': 'departed'});
    });

    test('a push missing the leg still opens the journey', () {
      expect(
        pushLocation({'channel': 'journey.leg_reminder', 'journey_id': '9'}),
        '/journeys/9',
      );
      expect(
        pushLocation({'channel': 'journey.leg_reminder'}),
        '/notifications',
      );
    });

    test('the inbox row resolves to the same question', () {
      final row = AppNotification.fromJson({
        'id': 1,
        'channel': 'journey.leg_reminder',
        'payload': {'journey_id': 9, 'leg_id': 100, 'progress_kind': 'arrived'},
      });
      final destination = row.destination;
      expect(destination, isA<OpenProgressQuestion>());
      destination as OpenProgressQuestion;
      expect(
        (destination.journeyId, destination.legId, destination.kind),
        (9, 100, ProgressKind.arrived),
      );
    });

    test('a sender row opens the deal', () {
      final row = AppNotification.fromJson({
        'id': 2,
        'channel': 'deal.progress_reported',
        'payload': {'deal_id': 7, 'progress_kind': 'departed'},
      });
      expect(row.destination, isA<OpenDeal>());
    });

    test('both channels reach the live layer', () {
      final reminderResources = resourcesForLiveEvent('journey.leg_reminder', {
        'journey_id': 9,
        'leg_id': 100,
      });
      expect(
        reminderResources,
        containsAll([
          const LiveResource.journey(9),
          const LiveResource.progress(),
          const LiveResource.notifications(),
        ]),
      );
      expect(
        resourcesForLiveEvent('deal.progress_reported', {'deal_id': 7}),
        contains(const LiveResource.deal(7)),
      );
    });
  });

  // -------------------------------------------------------------------------
  group('the stepper on the journey', () {
    testWidgets('one button for the next step, and it sends only the kind', (
      tester,
    ) async {
      final backend =
          _journeyBackend(
            _progress([
              _leg(100, 0, 'Paris', 'Algiers', actions: [_action('departed')]),
            ]),
          )..handle(
            'POST',
            '/api/journeys/9/legs/100/progress',
            (_) => FakeResponse(201, {
              'id': 5,
              'leg_id': 100,
              'kind': 'departed',
              'source': 'traveler',
              'reported_at': '2026-12-02T10:05:00Z',
              'retracted_at': null,
            }),
          );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      // The same step is under the trip details, with the others.
      expect(find.text(l.progressYesDriveDeparted), findsOneWidget);
      await openTripDetails(tester);
      await tester.tap(find.byKey(const ValueKey('trip-progress-row')));
      await tester.pumpAndSettle();
      expect(find.text(l.progressTitle), findsOneWidget);
      await tester.tap(find.text(l.progressYesDriveDeparted));
      await tester.pumpAndSettle();

      final sent = backend.lastTo('POST', '/api/journeys/9/legs/100/progress');
      expect(sent?.body, {'kind': 'departed'});
    });

    testWidgets('before the window opens the button is off and says when', (
      tester,
    ) async {
      final backend = _journeyBackend(
        _progress([
          _leg(
            100,
            0,
            'Paris',
            'Algiers',
            actions: [_action('departed', now: false)],
          ),
        ]),
      );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await openTripDetails(tester);
      await tester.tap(find.byKey(const ValueKey('trip-progress-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.progressYesDriveDeparted));
      await tester.pumpAndSettle();

      expect(backend.to('POST', '/api/journeys/9/legs/100/progress'), isEmpty);
      expect(
        find.textContaining(
          l.progressAvailableFrom(
            LocaleFormats.time(
              const Locale('en'),
              DateTime.parse('2026-12-01T10:00:00Z'),
            ),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a recent report can be undone, and a late one cannot', (
      tester,
    ) async {
      final backend =
          _journeyBackend(
            _progress([
              _leg(
                100,
                0,
                'Paris',
                'Algiers',
                reports: [_report(5, 'departed', canRetract: true)],
                actions: [_action('arrived')],
              ),
            ]),
          )..handle(
            'POST',
            '/api/journeys/9/progress/5/retract',
            (_) => const FakeResponse(200, {}),
          );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await tester.tap(find.text(l.progressUndo));
      await tester.pumpAndSettle();
      expect(
        backend.to('POST', '/api/journeys/9/progress/5/retract'),
        hasLength(1),
      );
    });

    testWidgets('no undo once the server says the window has closed', (
      tester,
    ) async {
      final backend = _journeyBackend(
        _progress([
          _leg(
            100,
            0,
            'Paris',
            'Algiers',
            reports: [_report(5, 'departed')],
            actions: [_action('arrived')],
          ),
        ]),
      );
      await _pumpJourney(tester, backend);
      expect(find.text(_l(tester).progressUndo), findsNothing);
    });

    testWidgets('offline: nothing is queued and the traveler is told', (
      tester,
    ) async {
      final backend =
          _journeyBackend(
            _progress([
              _leg(100, 0, 'Paris', 'Algiers', actions: [_action('departed')]),
            ]),
          )..handle(
            'POST',
            '/api/journeys/9/legs/100/progress',
            (_) => throw DioException(
              requestOptions: RequestOptions(path: '/'),
              type: DioExceptionType.connectionError,
            ),
          );
      await _pumpJourney(tester, backend);
      final l = _l(tester);
      await tester.tap(find.text(l.progressYesDriveDeparted));
      await tester.pumpAndSettle();

      // The button is back, ready for another honest attempt.
      expect(find.text(l.progressYesDriveDeparted), findsOneWidget);
      expect(find.text(l.progressErrorOffline), findsOneWidget);
      await openTripDetails(tester);
      await tester.tap(find.byKey(const ValueKey('trip-progress-row')));
      await tester.pumpAndSettle();
      expect(find.text(l.progressNeedsNetwork), findsOneWidget);
    });

    testWidgets('a refusal reads as an instruction, not a code', (
      tester,
    ) async {
      final backend =
          _journeyBackend(
            _progress([
              _leg(100, 0, 'Paris', 'Algiers', actions: [_action('departed')]),
            ]),
          )..on(
            'POST',
            '/api/journeys/9/legs/100/progress',
            const FakeResponse(409, {
              'code': 'progress_too_early',
              'detail': 'Too early.',
            }),
          );
      await _pumpJourney(tester, backend);
      final l = _l(tester);
      await tester.tap(find.text(l.progressYesDriveDeparted));
      await tester.pumpAndSettle();
      expect(find.text(l.progressErrorTooEarly), findsOneWidget);
    });

    testWidgets('renders in Arabic, right to left', (tester) async {
      final backend = _journeyBackend(
        _progress([
          _leg(100, 0, 'Paris', 'Algiers', actions: [_action('departed')]),
        ]),
      );
      await _pumpJourney(tester, backend, locale: const Locale('ar'));
      final l = _l(tester);
      expect(find.text(l.progressYesDriveDeparted), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(Scaffold).first)),
        TextDirection.rtl,
      );
    });

    testWidgets('a draft has no stepper', (tester) async {
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/journeys/9',
          FakeResponse(200, {..._journey(), 'status': 'draft'}),
        );
      await _pumpJourney(tester, backend);
      expect(find.text(_l(tester).progressTitle), findsNothing);
      expect(backend.to('GET', '/api/journeys/9/progress'), isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('the reminder sheet', () {
    testWidgets('opens the question for that leg while it is still offered', (
      tester,
    ) async {
      final backend = _journeyBackend(
        _progress([
          _leg(100, 0, 'Paris', 'Algiers', actions: [_action('departed')]),
        ]),
      );
      await _pumpJourney(
        tester,
        backend,
        askLegId: 100,
        askKind: ProgressKind.departed,
      );
      final l = _l(tester);
      expect(
        find.text(l.progressQuestionDriveDeparted('Paris')),
        findsOneWidget,
      );
      // The sheet's answer; the stepper behind it offers the same step too.
      expect(
        find.descendant(
          of: find.byType(AppSheet),
          matching: find.text(l.progressYesDriveDeparted),
        ),
        findsOneWidget,
      );
    });

    testWidgets('an answered reminder shows the stepper and no sheet', (
      tester,
    ) async {
      final backend = _journeyBackend(
        _progress([
          _leg(
            100,
            0,
            'Paris',
            'Algiers',
            reports: [_report(5, 'departed')],
            actions: [_action('arrived')],
          ),
        ]),
      );
      await _pumpJourney(
        tester,
        backend,
        askLegId: 100,
        askKind: ProgressKind.departed,
      );
      expect(
        find.text(_l(tester).progressQuestionDriveDeparted('Paris')),
        findsNothing,
      );
    });

    testWidgets('"Ask me later" asks the server to snooze', (tester) async {
      final backend =
          _journeyBackend(
              _progress([
                _leg(
                  100,
                  0,
                  'Paris',
                  'Algiers',
                  actions: [_action('departed')],
                ),
              ]),
            )
            ..on(
              'POST',
              '/api/journeys/9/legs/100/progress',
              const FakeResponse(201, {
                'id': 5,
                'leg_id': 100,
                'kind': 'departed',
              }),
            )
            ..on(
              'POST',
              '/api/journeys/9/legs/100/progress/snooze',
              const FakeResponse(200, {
                'journey_id': 9,
                'legs': <Object>[],
                'current_question': {
                  'leg_id': 100,
                  'kind': 'departed',
                  'mode': 'DRIVE',
                  'expected_at': null,
                  'snoozed_until': '2026-12-02T10:30:00Z',
                },
              }),
            );
      await _pumpJourney(
        tester,
        backend,
        askLegId: 100,
        askKind: ProgressKind.departed,
      );
      final l = _l(tester);

      await tester.tap(find.text(l.progressAskLater));
      await tester.pumpAndSettle();
      expect(
        backend
            .lastTo('POST', '/api/journeys/9/legs/100/progress/snooze')
            ?.body,
        {'kind': 'departed'},
      );
      expect(backend.to('POST', '/api/journeys/9/legs/100/progress'), isEmpty);
      expect(find.text(l.progressQuestionDriveDeparted('Paris')), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  group('Home', () {
    FakeBackend home({List<Map<String, dynamic>> questions = const []}) =>
        discoveryBackend()
          ..on(
            'GET',
            '/api/journeys',
            FakeResponse(200, [liveJourneyFixture(9)]),
          )
          ..on(
            'GET',
            '/api/journeys/progress/pending',
            FakeResponse(200, {'results': questions}),
          );

    const question = {
      'journey_id': 9,
      'leg_id': 100,
      'kind': 'departed',
      'mode': 'DRIVE',
      'place_name': 'Paris',
      'planned_at': '2026-12-02T10:00:00Z',
    };

    Future<void> pumpHome(
      WidgetTester tester,
      FakeBackend backend, {
      Locale locale = const Locale('en'),
    }) => pumpDiscovery(
      tester,
      const HomeScreen(),
      backend,
      locale: locale,
      device: _tall,
    );

    testWidgets('asks "Have you set off from Paris?"', (tester) async {
      await pumpHome(tester, home(questions: [question]));
      final l = _l(tester);
      expect(
        find.text(l.progressQuestionDriveDeparted('Paris')),
        findsOneWidget,
      );
      expect(find.text(l.progressYesDriveDeparted), findsOneWidget);
      expect(find.text(l.progressAskLater), findsOneWidget);
      // The time the question is about, on the phone's clock: the payload
      // carries no city zone.
      expect(
        find.text(
          l.progressTimeScheduled(
            LocaleFormats.time(
              const Locale('en'),
              DateTime.parse('2026-12-02T10:00:00Z').toLocal(),
            ),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('"Yes, I\'ve set off" reports it, and the question goes away', (
      tester,
    ) async {
      var answered = false;
      final backend = home(questions: [question])
        ..handle('POST', '/api/journeys/9/legs/100/progress', (_) {
          answered = true;
          return const FakeResponse(201, {
            'id': 5,
            'leg_id': 100,
            'kind': 'departed',
          });
        })
        ..handle(
          'GET',
          '/api/journeys/progress/pending',
          (_) => FakeResponse(200, {
            'results': answered ? <Object>[] : [question],
          }),
        );
      await pumpHome(tester, backend);
      final l = _l(tester);
      final tripReads = backend.to('GET', '/api/journeys').length;
      await tester.tap(find.text(l.progressYesDriveDeparted));
      await tester.pumpAndSettle();
      // The trip list carries the last step, so a report reads it again.
      expect(backend.to('GET', '/api/journeys').length, greaterThan(tripReads));
      expect(
        backend.lastTo('POST', '/api/journeys/9/legs/100/progress')?.body,
        {'kind': 'departed'},
      );
      expect(find.text(l.progressQuestionDriveDeparted('Paris')), findsNothing);
    });

    testWidgets('"Ask me later" snoozes on the server and shows the time', (
      tester,
    ) async {
      var snoozed = false;
      final backend = home(questions: [question])
        ..handle('POST', '/api/journeys/9/legs/100/progress/snooze', (_) {
          snoozed = true;
          return const FakeResponse(200, {
            'journey_id': 9,
            'legs': <Object>[],
            'current_question': {
              'leg_id': 100,
              'kind': 'departed',
              'mode': 'DRIVE',
              'expected_at': null,
              'snoozed_until': '2026-12-02T10:30:00Z',
            },
          });
        })
        ..handle(
          'GET',
          '/api/journeys/progress/pending',
          (_) => FakeResponse(200, {
            'results': snoozed ? <Object>[] : [question],
          }),
        );
      await pumpHome(tester, backend);
      final l = _l(tester);
      await tester.tap(find.text(l.progressAskLater));
      await tester.pumpAndSettle();

      expect(
        backend
            .lastTo('POST', '/api/journeys/9/legs/100/progress/snooze')
            ?.body,
        {'kind': 'departed'},
      );
      expect(find.text(l.progressQuestionDriveDeparted('Paris')), findsNothing);
      expect(
        find.text(
          l.progressSnoozedUntil(
            LocaleFormats.time(
              const Locale('en'),
              DateTime.parse('2026-12-02T10:30:00Z').toLocal(),
            ),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('no question, no row', (tester) async {
      await pumpHome(tester, home());
      expect(
        find.text(_l(tester).progressQuestionDriveDeparted('Paris')),
        findsNothing,
      );
    });

    testWidgets('a sender with no live trip never asks for questions', (
      tester,
    ) async {
      final backend = discoveryBackend();
      await pumpDiscovery(tester, const HomeScreen(), backend, device: _tall);
      expect(backend.to('GET', '/api/journeys/progress/pending'), isEmpty);
    });

    testWidgets('a failed read leaves Home calm', (tester) async {
      final backend = home()
        ..on(
          'GET',
          '/api/journeys/progress/pending',
          const FakeResponse(500, {'detail': 'boom'}),
        );
      await pumpHome(tester, backend);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('renders in Arabic', (tester) async {
      await pumpHome(
        tester,
        home(questions: [question]),
        locale: const Locale('ar'),
      );
      final l = _l(tester);
      expect(
        find.text(l.progressQuestionDriveDeparted('Paris')),
        findsOneWidget,
      );
    });
  });

  // -------------------------------------------------------------------------
  group("the sender's deal", () {
    Map<String, dynamic> step(
      String kind,
      String state, {
      String scheduled = '2026-12-02T13:00:00Z',
      String? confirmed,
      String? expected,
    }) => {
      'kind': kind,
      'scheduled_at': scheduled,
      'expected_at': expected,
      'confirmed_at': confirmed,
      'state': state,
    };

    Map<String, dynamic> route() => {
      'basis': 'funded_snapshot',
      'journey_id': 9,
      'legs': [
        {
          'leg_id': 100,
          'position': 0,
          'mode': 'FLIGHT',
          'depart_at': '2026-12-02T10:00:00Z',
          'arrive_at': '2026-12-02T13:00:00Z',
          'origin': {
            'kind': 'locality',
            'name': 'Paris',
            'display_label': 'Paris',
            'time_zone': 'Europe/Paris',
          },
          'destination': {
            'kind': 'locality',
            'name': 'Algiers',
            'display_label': 'Algiers',
            'time_zone': 'Africa/Algiers',
          },
        },
      ],
      'handover_stops': <Object>[],
    };

    Future<void> pumpDeal(
      WidgetTester tester, {
      List<Map<String, dynamic>>? tracking,
      bool withRoute = true,
    }) async {
      final backend = FakeBackend()
        ..on('GET', '/api/me', FakeResponse(200, meFixture()))
        ..on(
          'GET',
          '/api/deals/7',
          FakeResponse(200, {
            ...dealFixture(),
            if (withRoute) 'route': route(),
            'tracking': ?tracking,
            'server_time': '2026-12-02T10:06:00Z',
          }),
        );
      await pumpApp(
        tester,
        const DealDetailsScreen(dealId: 7),
        container: containerFor(backend),
        device: _tall,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('deal-all-steps')));
      await tester.pumpAndSettle();
    }

    String at(String iso, {String zone = 'Europe/Paris'}) =>
        LocaleFormats.dateTime(
          const Locale('en'),
          DateTime.parse(iso).toLocal(),
          zone: zone,
        );

    testWidgets('shows the traveler\'s steps, marked as theirs', (
      tester,
    ) async {
      await pumpDeal(
        tester,
        tracking: [
          {
            'leg_id': 100,
            'position': 0,
            'mode': 'FLIGHT',
            'events': [
              step(
                'departed',
                'confirmed',
                scheduled: '2026-12-02T10:00:00Z',
                confirmed: '2026-12-02T10:05:00Z',
              ),
              step('arrived', 'pending'),
            ],
          },
        ],
      );
      final l = L.of(tester.element(find.byType(DealDetailsScreen)));
      expect(
        find.text(
          l.progressEventConfirmed(
            l.progressStepFlightDeparted,
            at('2026-12-02T10:05:00Z'),
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(l.progressEventConfirmedBy), findsOneWidget);
      // The planned arrival is on Algiers' clock, not Paris'.
      expect(
        find.text(
          l.progressEventScheduled(
            at('2026-12-02T13:00:00Z', zone: 'Africa/Algiers'),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a step never reported is not shown as confirmed', (
      tester,
    ) async {
      await pumpDeal(
        tester,
        tracking: [
          {
            'leg_id': 100,
            'position': 0,
            'mode': 'FLIGHT',
            'events': [
              step(
                'departed',
                'not_reported',
                scheduled: '2026-12-02T10:00:00Z',
              ),
              step('arrived', 'pending'),
            ],
          },
        ],
      );
      final l = L.of(tester.element(find.byType(DealDetailsScreen)));
      expect(
        find.text(l.progressEventNotReported(l.progressStepFlightDeparted)),
        findsOneWidget,
      );
      expect(find.text(l.progressEventConfirmedBy), findsNothing);
    });

    testWidgets('no tracking, no event lines', (tester) async {
      await pumpDeal(tester);
      final l = L.of(tester.element(find.byType(DealDetailsScreen)));
      expect(find.text(l.progressEventConfirmedBy), findsNothing);
      expect(
        find.text(l.progressEventNotReported(l.progressStepFlightDeparted)),
        findsNothing,
      );
    });
  });
}
