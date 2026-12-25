/// R3: tracking after pickup, read the same way by the sender and the
/// traveler.
///
/// The server publishes each step's state (`confirmed`, `pending`,
/// `not_reported`) with the times it owns. These tests pin the wording and the
/// tones both sides read, the question and the estimate flow, and that no
/// estimate is ever shown as a confirmation.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/api/error_codes.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/design/components/route.dart';
import 'package:shiptrip/design/components/status.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/progress.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/journeys/progress_actions.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/trip_page.dart';

const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));

const _compact = DeviceProfile(
  name: '360x800 @1.3',
  size: Size(360, 800),
  textScale: 1.3,
);

const _en = Locale('en');

L _l(WidgetTester tester) => L.of(tester.element(find.byType(Scaffold).first));

String _at(String iso, {String? zone}) =>
    LocaleFormats.dateTime(_en, DateTime.parse(iso).toLocal(), zone: zone);

String _time(String iso, {String? zone}) =>
    LocaleFormats.time(_en, DateTime.parse(iso).toLocal(), zone: zone);

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

Map<String, dynamic> _event(
  String kind,
  String state, {
  String? scheduled,
  String? expected,
  String? confirmed,
}) => {
  'kind': kind,
  'scheduled_at': scheduled,
  'expected_at': expected,
  'confirmed_at': confirmed,
  'state': state,
};

Map<String, dynamic> _leg(
  int id,
  int position,
  String from,
  String to, {
  String mode = 'DRIVE',
  String? fromZone,
  String? toZone,
  String? expectedDepartAt,
  String? expectedArriveAt,
  bool canEstimateDeparture = false,
  bool canEstimateArrival = false,
  List<Map<String, dynamic>> events = const [],
  List<Map<String, dynamic>> actions = const [],
}) => {
  'leg_id': id,
  'position': position,
  'mode': mode,
  'origin_name': from,
  'destination_name': to,
  'origin_time_zone': fromZone,
  'destination_time_zone': toZone,
  'depart_at': '2026-12-02T10:00:00Z',
  'arrive_at': '2026-12-02T13:00:00Z',
  'expected_depart_at': expectedDepartAt,
  'expected_arrive_at': expectedArriveAt,
  'can_estimate_departure': canEstimateDeparture,
  'can_estimate_arrival': canEstimateArrival,
  'reports': <Object>[],
  'next_actions': actions,
  'events': events,
};

Map<String, dynamic> _action(String kind, {bool now = true}) => {
  'kind': kind,
  'available_at': '2026-12-01T10:00:00Z',
  'can_report_now': now,
};

Map<String, dynamic> _progress(
  List<Map<String, dynamic>> legs, {
  Map<String, dynamic>? currentQuestion,
  String? serverTime,
}) => {
  'journey_id': 9,
  'status': 'active',
  'server_time': serverTime,
  'current_question': currentQuestion,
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

Future<void> _pumpJourney(
  WidgetTester tester,
  FakeBackend backend, {
  Locale locale = _en,
  DeviceProfile device = _tall,
  int? askLegId,
  ProgressKind? askKind,
  double? keyboardInset,
}) => pumpDiscovery(
  tester,
  JourneyDetailScreen(journeyId: 9, askLegId: askLegId, askKind: askKind),
  backend,
  locale: locale,
  device: device,
  keyboardInset: keyboardInset,
);

Map<String, dynamic> _endpoint(String name, String zone) => {
  'kind': 'locality',
  'id': name.hashCode & 0x7fffffff,
  'name': name,
  'display_label': name,
  'place_type': 'locality',
  'time_zone': zone,
};

Map<String, dynamic> _routeLeg(
  int legId,
  int position,
  String mode,
  String from,
  String to,
  String fromZone,
  String toZone,
) => {
  'leg_id': legId,
  'position': position,
  'mode': mode,
  'depart_at': '2026-12-02T10:00:00Z',
  'arrive_at': '2026-12-02T13:00:00Z',
  'origin': _endpoint(from, fromZone),
  'destination': _endpoint(to, toZone),
};

Map<String, dynamic> _trackingLeg(
  int legId,
  int position,
  String mode,
  List<Map<String, dynamic>> events,
) => {'leg_id': legId, 'position': position, 'mode': mode, 'events': events};

Map<String, dynamic> _dealJson({
  List<Map<String, dynamic>> legs = const [],
  List<Map<String, dynamic>>? tracking,
  String serverTime = '2026-12-02T10:06:00Z',
  bool travelerView = false,
}) => {
  ...dealFixture(),
  if (travelerView) 'sender_id': 99,
  if (travelerView) 'traveler_id': 42,
  'route': {
    'basis': 'funded_snapshot',
    'journey_id': 9,
    'legs': legs.isNotEmpty
        ? legs
        : [
            _routeLeg(
              100,
              0,
              'FLIGHT',
              'Paris',
              'Algiers',
              'Europe/Paris',
              'Africa/Algiers',
            ),
          ],
    'handover_stops': <Object>[],
  },
  'tracking': ?tracking,
  'server_time': serverTime,
};

Future<void> _pumpDeal(
  WidgetTester tester,
  Map<String, dynamic> deal, {
  Locale locale = _en,
  DeviceProfile device = _tall,
}) async {
  final backend = FakeBackend()
    ..on('GET', '/api/me', FakeResponse(200, meFixture()))
    ..on('GET', '/api/deals/7', FakeResponse(200, deal));
  await pumpApp(
    tester,
    const DealDetailsScreen(dealId: 7),
    container: containerFor(backend),
    locale: locale,
    device: device,
  );
  await tester.pumpAndSettle();
  final allSteps = find.byKey(const ValueKey('deal-all-steps'));
  if (allSteps.evaluate().isNotEmpty ||
      find.byType(Scrollable).evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(
      allSteps,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(allSteps);
    await tester.pumpAndSettle();
    await tester.tap(allSteps);
    await tester.pumpAndSettle();
  }
}

Future<void> _openProgress(WidgetTester tester) async {
  await openTripDetails(tester);
  final row = find.byKey(const ValueKey('trip-progress-row'));
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

L _dealL(WidgetTester tester) =>
    L.of(tester.element(find.byType(DealDetailsScreen)));

Color _colourOf(WidgetTester tester, String text) {
  final widget = tester.widget<Text>(find.text(text));
  return widget.style!.color!;
}

void main() {
  // -------------------------------------------------------------------------
  group('the contract', () {
    test('a progress read carries the question, the zones and the events', () {
      final progress = JourneyProgress.fromJson(
        _progress(
          [
            _leg(
              100,
              0,
              'Paris',
              'Algiers',
              mode: 'FLIGHT',
              fromZone: 'Europe/Paris',
              toZone: 'Africa/Algiers',
              expectedDepartAt: '2026-12-02T10:20:00Z',
              canEstimateArrival: true,
              events: [
                _event(
                  'departed',
                  'confirmed',
                  scheduled: '2026-12-02T10:00:00Z',
                  confirmed: '2026-12-02T10:05:00Z',
                ),
                _event(
                  'arrived',
                  'pending',
                  scheduled: '2026-12-02T13:00:00Z',
                  expected: '2026-12-02T14:00:00Z',
                ),
              ],
            ),
          ],
          currentQuestion: {
            'leg_id': 100,
            'kind': 'arrived',
            'mode': 'FLIGHT',
            'expected_at': '2026-12-02T14:00:00Z',
            'snoozed_until': null,
          },
          serverTime: '2026-12-02T10:06:00Z',
        ),
      );

      final question = progress.currentQuestion!;
      expect(question.legId, 100);
      expect(question.kind, ProgressKind.arrived);
      expect(question.mode, TransportMode.flight);
      expect(question.expectedAt, isNotNull);
      expect(question.isSnoozed, isFalse);
      expect(progress.serverTime, isNotNull);

      final leg = progress.legs.single;
      expect(leg.mode, TransportMode.flight);
      expect(leg.originTimeZone, 'Europe/Paris');
      expect(leg.destinationTimeZone, 'Africa/Algiers');
      expect(leg.expectedDepartAt, isNotNull);
      expect(leg.canEstimateDeparture, isFalse);
      expect(leg.canEstimateArrival, isTrue);
      expect(leg.events.map((e) => e.kind), [
        ProgressKind.departed,
        ProgressKind.arrived,
      ]);
      expect(leg.events.first.state, ProgressEventState.confirmed);
      expect(leg.events.last.state, ProgressEventState.pending);
      expect(leg.hasDeparted, isTrue);
      expect(leg.scheduledDepartAt, isNotNull);
    });

    test('unknown values are dropped, never guessed', () {
      final progress = JourneyProgress.fromJson(
        _progress(
          [
            _leg(
              100,
              0,
              'A',
              'B',
              mode: 'HOVER',
              events: [
                _event(
                  'teleported',
                  'confirmed',
                  scheduled: '2026-12-02T10:00:00Z',
                ),
                _event(
                  'departed',
                  'whenever',
                  scheduled: '2026-12-02T10:00:00Z',
                ),
                _event(
                  'departed',
                  'pending',
                  scheduled: '2026-12-02T10:00:00Z',
                ),
              ],
            ),
          ],
          currentQuestion: {
            'leg_id': 100,
            'kind': 'teleported',
            'mode': 'FLIGHT',
          },
        ),
      );

      expect(progress.currentQuestion, isNull);
      final leg = progress.legs.single;
      expect(leg.mode, TransportMode.unknown);
      expect(leg.events, hasLength(1));
      expect(leg.events.single.kind, ProgressKind.departed);

      final pending = PendingProgressQuestion.maybe({
        'journey_id': 9,
        'leg_id': 100,
        'kind': 'arrived',
        'mode': 'SEA',
        'expected_at': '2026-12-02T14:00:00Z',
      });
      expect(pending!.mode, TransportMode.sea);
      expect(pending.expectedAt, isNotNull);
    });

    test(
      'a deal parses its tracking legs, in order, unknown steps dropped',
      () {
        final deal = Deal.fromJson({
          ...dealFixture(),
          'tracking': [
            _trackingLeg(200, 1, 'SEA', [
              _event('arrived', 'confirmed', scheduled: '2026-12-02T13:00:00Z'),
              _event('arrived', 'whenever', scheduled: '2026-12-02T13:00:00Z'),
            ]),
            _trackingLeg(100, 0, 'FLIGHT', [
              _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
            ]),
          ],
        });

        expect(deal.tracking.map((l) => l.legId), [100, 200]);
        expect(deal.tracking.first.mode, TransportMode.flight);
        expect(deal.tracking.last.mode, TransportMode.sea);
        expect(deal.tracking.last.events, hasLength(1));
        expect(
          Deal.fromJson({...dealFixture(), 'tracking': null}).tracking,
          isEmpty,
        );
      },
    );
  });

  // -------------------------------------------------------------------------
  group("the sender's card", () {
    testWidgets('a confirmed step says what happened and who confirmed it', (
      tester,
    ) async {
      await _pumpDeal(
        tester,
        _dealJson(
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event(
                'departed',
                'confirmed',
                scheduled: '2026-12-02T10:00:00Z',
                confirmed: '2026-12-02T10:05:00Z',
              ),
              _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
            ]),
          ],
        ),
      );
      final l = _dealL(tester);
      final text = l.progressEventConfirmed(
        l.progressStepFlightDeparted,
        _at('2026-12-02T10:05:00Z', zone: 'Europe/Paris'),
      );

      expect(find.text(l.trackingTitle), findsOneWidget);
      expect(find.text(l.trackingSubtitle), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      expect(find.text(l.progressEventConfirmedBy), findsOneWidget);
      expect(
        _colourOf(tester, text),
        StatusStyle.of(
          tester.element(find.byType(DealDetailsScreen)),
          StatusTone.good,
        ).foreground,
      );
    });

    testWidgets('an estimate is attention-toned and never looks confirmed', (
      tester,
    ) async {
      await _pumpDeal(
        tester,
        _dealJson(
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event(
                'departed',
                'not_reported',
                scheduled: '2026-12-02T10:00:00Z',
              ),
              _event(
                'arrived',
                'pending',
                scheduled: '2026-12-02T13:00:00Z',
                expected: '2026-12-02T14:00:00Z',
              ),
            ]),
          ],
        ),
      );
      final l = _dealL(tester);
      final estimate = l.progressEventEstimate(
        _at('2026-12-02T14:00:00Z', zone: 'Africa/Algiers'),
      );
      final note = l.progressEventEstimateNote(
        _at('2026-12-02T13:00:00Z', zone: 'Africa/Algiers'),
      );

      expect(find.text(estimate), findsOneWidget);
      expect(find.text(note), findsOneWidget);
      expect(find.text(l.progressEventConfirmedBy), findsNothing);
      expect(
        _colourOf(tester, estimate),
        StatusStyle.of(
          tester.element(find.byType(DealDetailsScreen)),
          StatusTone.action,
        ).foreground,
      );
    });

    testWidgets('a step past its time says it is due and who it waits on', (
      tester,
    ) async {
      await _pumpDeal(
        tester,
        _dealJson(
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
              _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
            ]),
          ],
        ),
      );
      final l = _dealL(tester);
      final due = l.progressEventDue(
        _at('2026-12-02T10:00:00Z', zone: 'Europe/Paris'),
      );

      expect(find.text(due), findsOneWidget);
      expect(find.text(l.progressEventDueNote), findsOneWidget);
      expect(
        _colourOf(tester, due),
        StatusStyle.of(
          tester.element(find.byType(DealDetailsScreen)),
          StatusTone.action,
        ).foreground,
      );
    });

    testWidgets('a future step is simply scheduled, in a neutral tone', (
      tester,
    ) async {
      await _pumpDeal(
        tester,
        _dealJson(
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
              _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
            ]),
          ],
          serverTime: '2026-12-02T09:00:00Z',
        ),
      );
      final l = _dealL(tester);
      final scheduled = l.progressEventScheduled(
        _at('2026-12-02T10:00:00Z', zone: 'Europe/Paris'),
      );

      expect(find.text(scheduled), findsOneWidget);
      expect(
        _colourOf(tester, scheduled),
        StatusStyle.of(
          tester.element(find.byType(DealDetailsScreen)),
          StatusTone.neutral,
        ).foreground,
      );
    });

    testWidgets('a step never reported is muted, not a warning', (
      tester,
    ) async {
      await _pumpDeal(
        tester,
        _dealJson(
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event(
                'departed',
                'not_reported',
                scheduled: '2026-12-02T10:00:00Z',
              ),
              _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
            ]),
          ],
        ),
      );
      final l = _dealL(tester);
      final text = l.progressEventNotReported(l.progressStepFlightDeparted);

      expect(find.text(text), findsOneWidget);
      expect(find.text(l.progressEventConfirmedBy), findsNothing);
      expect(
        _colourOf(tester, text),
        StatusStyle.of(
          tester.element(find.byType(DealDetailsScreen)),
          StatusTone.neutral,
        ).foreground,
      );
    });

    testWidgets('the traveler reads their own card and can update the trip', (
      tester,
    ) async {
      await _pumpDeal(
        tester,
        _dealJson(
          travelerView: true,
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
              _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
            ]),
          ],
        ),
      );
      final l = _dealL(tester);

      expect(find.text(l.trackingTitleTraveler), findsOneWidget);
      expect(find.text(l.trackingSubtitleTraveler), findsOneWidget);
      expect(find.text(l.trackingTitle), findsNothing);
      expect(find.text(l.trackingSubtitle), findsNothing);
      expect(find.text(l.dealYourTrip), findsOneWidget);
    });

    // Two legs: the first flown and landed, the second's departure overdue.
    Map<String, dynamic> twoLegDeal({bool travelerView = false}) => _dealJson(
      travelerView: travelerView,
      legs: [
        _routeLeg(
          100,
          0,
          'FLIGHT',
          'Paris',
          'Algiers',
          'Europe/Paris',
          'Africa/Algiers',
        ),
        _routeLeg(
          200,
          1,
          'DRIVE',
          'Algiers',
          'Oran',
          'Africa/Algiers',
          'Africa/Algiers',
        ),
      ],
      tracking: [
        _trackingLeg(100, 0, 'FLIGHT', [
          _event(
            'departed',
            'confirmed',
            scheduled: '2026-12-02T07:00:00Z',
            confirmed: '2026-12-02T07:05:00Z',
          ),
          _event(
            'arrived',
            'confirmed',
            scheduled: '2026-12-02T09:00:00Z',
            confirmed: '2026-12-02T09:10:00Z',
          ),
        ]),
        _trackingLeg(200, 1, 'DRIVE', [
          _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
          _event(
            'arrived',
            'pending',
            scheduled: '2026-12-02T14:00:00Z',
            expected: '2026-12-02T15:00:00Z',
          ),
        ]),
      ],
    );
    String estimateAt(String iso) => _at(iso, zone: 'Africa/Algiers');

    testWidgets('the traveler reads their own steps as "you"', (tester) async {
      await _pumpDeal(tester, twoLegDeal(travelerView: true));
      final l = _dealL(tester);

      expect(find.text(l.progressEventConfirmedByYou), findsNWidgets(2));
      expect(find.text(l.progressEventDueNoteYou), findsOneWidget);
      expect(
        find.text(
          l.progressEventEstimateNoteYou(estimateAt('2026-12-02T14:00:00Z')),
        ),
        findsOneWidget,
      );
      expect(find.text(l.progressEventConfirmedBy), findsNothing);
      expect(find.text(l.progressEventDueNote), findsNothing);
      expect(
        find.text(
          l.progressEventEstimateNote(estimateAt('2026-12-02T14:00:00Z')),
        ),
        findsNothing,
      );
    });

    testWidgets('the sender reads the same steps about the traveler', (
      tester,
    ) async {
      await _pumpDeal(tester, twoLegDeal());
      final l = _dealL(tester);

      expect(find.text(l.progressEventConfirmedBy), findsNWidgets(2));
      expect(find.text(l.progressEventDueNote), findsOneWidget);
      expect(
        find.text(
          l.progressEventEstimateNote(estimateAt('2026-12-02T14:00:00Z')),
        ),
        findsOneWidget,
      );
      expect(find.text(l.progressEventConfirmedByYou), findsNothing);
      expect(find.text(l.progressEventDueNoteYou), findsNothing);
    });

    testWidgets('the parcel sits at the last stop reached until it leaves', (
      tester,
    ) async {
      await _pumpDeal(tester, twoLegDeal());
      final line = tester.widget<RouteLine>(find.byType(RouteLine));

      expect(
        [for (final stop in line.stops) stop.isReached],
        [true, true, false],
      );
      expect(
        [for (final stop in line.stops) stop.isCurrent],
        [false, true, false],
      );
      expect(
        [for (final segment in line.segments) segment.isTraversed],
        [true, false],
      );
    });

    testWidgets('in the air, no stop is current', (tester) async {
      await _pumpDeal(
        tester,
        _dealJson(
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event(
                'departed',
                'confirmed',
                scheduled: '2026-12-02T10:00:00Z',
                confirmed: '2026-12-02T10:05:00Z',
              ),
              _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
            ]),
          ],
        ),
      );
      final line = tester.widget<RouteLine>(find.byType(RouteLine));

      expect([for (final stop in line.stops) stop.isReached], [true, false]);
      expect([for (final stop in line.stops) stop.isCurrent], [false, false]);
      expect(line.segments.single.isTraversed, isFalse);
    });

    testWidgets('the sender has no trip to update', (tester) async {
      await _pumpDeal(
        tester,
        _dealJson(
          tracking: [
            _trackingLeg(100, 0, 'FLIGHT', [
              _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
            ]),
          ],
        ),
      );
      expect(find.text(_dealL(tester).dealViewTrip), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  group('the journey section', () {
    testWidgets('the primary button follows the server\'s question', (
      tester,
    ) async {
      final backend =
          _journeyBackend(
            _progress(
              [
                _leg(
                  100,
                  0,
                  'Paris',
                  'Algiers',
                  events: [
                    _event(
                      'departed',
                      'pending',
                      scheduled: '2026-12-02T10:00:00Z',
                    ),
                  ],
                  actions: [_action('departed')],
                ),
                _leg(
                  200,
                  1,
                  'Algiers',
                  'Paris',
                  mode: 'FLIGHT',
                  toZone: 'Europe/Paris',
                  fromZone: 'Africa/Algiers',
                  events: [
                    _event(
                      'departed',
                      'confirmed',
                      scheduled: '2026-12-02T10:00:00Z',
                      confirmed: '2026-12-02T10:05:00Z',
                    ),
                    _event(
                      'arrived',
                      'pending',
                      scheduled: '2026-12-02T13:00:00Z',
                    ),
                  ],
                  actions: [_action('arrived')],
                ),
              ],
              currentQuestion: {
                'leg_id': 200,
                'kind': 'arrived',
                'mode': 'FLIGHT',
                'expected_at': '2026-12-02T13:00:00Z',
                'snoozed_until': null,
              },
              serverTime: '2026-12-02T12:00:00Z',
            ),
          )..on(
            'POST',
            '/api/journeys/9/legs/200/progress',
            const FakeResponse(201, {
              'id': 5,
              'leg_id': 200,
              'kind': 'arrived',
            }),
          );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      expect(find.text(l.progressYesFlightArrived), findsOneWidget);
      expect(find.text(l.progressYesDriveDeparted), findsNothing);
      await tester.tap(find.text(l.progressYesFlightArrived));
      await tester.pumpAndSettle();
      expect(
        backend.lastTo('POST', '/api/journeys/9/legs/200/progress')?.body,
        {'kind': 'arrived'},
      );

      // The steps themselves, in the traveler's own words.
      await _openProgress(tester);
      expect(find.text(l.progressEventConfirmedByYou), findsOneWidget);
      expect(find.text(l.progressEventDueNoteYou), findsOneWidget);
      expect(find.text(l.progressEventConfirmedBy), findsNothing);
      expect(find.text(l.progressEventDueNote), findsNothing);
    });

    testWidgets('without a question it answers the first step it may', (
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
                events: [
                  _event(
                    'departed',
                    'pending',
                    scheduled: '2026-12-02T10:00:00Z',
                  ),
                ],
                actions: [_action('departed')],
              ),
            ], serverTime: '2026-12-02T10:00:00Z'),
          )..on(
            'POST',
            '/api/journeys/9/legs/100/progress',
            const FakeResponse(201, {
              'id': 5,
              'leg_id': 100,
              'kind': 'departed',
            }),
          );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      expect(find.text(l.progressYesDriveDeparted), findsOneWidget);
      await tester.tap(find.text(l.progressYesDriveDeparted));
      await tester.pumpAndSettle();
      expect(
        backend.lastTo('POST', '/api/journeys/9/legs/100/progress')?.body,
        {'kind': 'departed'},
      );
    });

    testWidgets('a snoozed question says when the server asks again', (
      tester,
    ) async {
      final backend = _journeyBackend(
        _progress(
          [
            _leg(
              100,
              0,
              'Algiers',
              'Jijel',
              fromZone: 'Africa/Algiers',
              events: [
                _event(
                  'departed',
                  'pending',
                  scheduled: '2026-12-02T10:00:00Z',
                ),
              ],
              actions: [_action('departed')],
            ),
          ],
          currentQuestion: {
            'leg_id': 100,
            'kind': 'departed',
            'mode': 'DRIVE',
            'expected_at': '2026-12-02T10:00:00Z',
            'snoozed_until': '2026-12-02T10:30:00Z',
          },
          serverTime: '2026-12-02T10:06:00Z',
        ),
      );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      final when = l.progressCityTime(
        _time('2026-12-02T10:30:00Z', zone: 'Africa/Algiers'),
        'Algiers',
      );
      expect(find.text(l.progressSnoozedUntil(when)), findsOneWidget);
      // The step is still offered while the reminder is paused.
      expect(find.text(l.progressYesDriveDeparted), findsOneWidget);
    });

    testWidgets('the reminder sheet asks per mode, and snooze says when', (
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
                mode: 'FLIGHT',
                fromZone: 'Europe/Paris',
                toZone: 'Africa/Algiers',
                events: [
                  _event(
                    'departed',
                    'pending',
                    scheduled: '2026-12-02T10:00:00Z',
                  ),
                ],
                actions: [_action('departed')],
              ),
            ], serverTime: '2026-12-02T10:06:00Z'),
          )..on(
            'POST',
            '/api/journeys/9/legs/100/progress/snooze',
            const FakeResponse(200, {
              'journey_id': 9,
              'legs': <Object>[],
              'current_question': {
                'leg_id': 100,
                'kind': 'departed',
                'mode': 'FLIGHT',
                'expected_at': '2026-12-02T10:00:00Z',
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

      expect(
        find.text(l.progressQuestionFlightDeparted('Paris')),
        findsOneWidget,
      );
      expect(
        find.text(
          l.progressTimeScheduled(
            l.progressCityTime(
              _time('2026-12-02T10:00:00Z', zone: 'Europe/Paris'),
              'Paris',
            ),
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(l.progressQuestionNote), findsOneWidget);

      await tester.tap(find.text(l.progressAskLater));
      await tester.pumpAndSettle();

      expect(
        backend
            .lastTo('POST', '/api/journeys/9/legs/100/progress/snooze')
            ?.body,
        {'kind': 'departed'},
      );
      final when = l.progressCityTime(
        _time('2026-12-02T10:30:00Z', zone: 'Europe/Paris'),
        'Paris',
      );
      expect(find.text(l.progressSnoozedUntil(when)), findsOneWidget);
      expect(
        find.text(l.progressQuestionFlightDeparted('Paris')),
        findsNothing,
      );
    });
  });

  // -------------------------------------------------------------------------
  group('Home per mode', () {
    Future<void> pumpHome(
      WidgetTester tester, {
      required Map<String, dynamic> question,
    }) => pumpDiscovery(
      tester,
      const HomeScreen(),
      discoveryBackend()
        ..on('GET', '/api/journeys', FakeResponse(200, [liveJourneyFixture(9)]))
        ..on(
          'GET',
          '/api/journeys/progress/pending',
          FakeResponse(200, {
            'results': [question],
          }),
        ),
      device: _tall,
    );

    testWidgets('a flight asks about boarding and landing', (tester) async {
      await pumpHome(
        tester,
        question: {
          'journey_id': 9,
          'leg_id': 100,
          'kind': 'arrived',
          'mode': 'FLIGHT',
          'place_name': 'Algiers',
          'planned_at': '2026-12-02T13:00:00Z',
        },
      );
      final l = _l(tester);
      expect(
        find.text(l.progressQuestionFlightArrived('Algiers')),
        findsOneWidget,
      );
      expect(find.text(l.progressYesFlightArrived), findsOneWidget);
      expect(find.byIcon(Icons.flight_land_rounded), findsWidgets);
    });

    testWidgets('the time reads on the city clock', (tester) async {
      await pumpHome(
        tester,
        question: {
          'journey_id': 9,
          'leg_id': 100,
          'kind': 'arrived',
          'mode': 'FLIGHT',
          'place_name': 'Algiers',
          'time_zone': 'Africa/Algiers',
          'planned_at': '2026-12-02T13:00:00Z',
        },
      );
      final l = _l(tester);
      expect(
        find.text(
          l.progressTimeScheduled(
            l.progressCityTime(
              _time('2026-12-02T13:00:00Z', zone: 'Africa/Algiers'),
              'Algiers',
            ),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a drive asks about setting off', (tester) async {
      await pumpHome(
        tester,
        question: {
          'journey_id': 9,
          'leg_id': 100,
          'kind': 'departed',
          'mode': 'DRIVE',
          'place_name': 'Paris',
          'planned_at': '2026-12-02T10:00:00Z',
        },
      );
      final l = _l(tester);
      expect(
        find.text(l.progressQuestionDriveDeparted('Paris')),
        findsOneWidget,
      );
      expect(find.text(l.progressYesDriveDeparted), findsOneWidget);
    });

    testWidgets('a ferry asks about leaving and answers "Yes"', (tester) async {
      await pumpHome(
        tester,
        question: {
          'journey_id': 9,
          'leg_id': 100,
          'kind': 'departed',
          'mode': 'SEA',
          'place_name': 'Oran',
          'planned_at': '2026-12-02T10:00:00Z',
        },
      );
      final l = _l(tester);
      expect(find.text(l.progressQuestionSeaDeparted('Oran')), findsOneWidget);
      expect(find.text(l.progressYesSea), findsOneWidget);
      expect(find.byIcon(Icons.directions_boat_filled_rounded), findsWidgets);
    });
  });

  // -------------------------------------------------------------------------
  group('the inbox', () {
    testWidgets('names the step per mode and the traveler\'s estimate', (
      tester,
    ) async {
      final rows = <Map<String, dynamic>>[
        {
          'id': 1,
          'channel': 'journey.leg_reminder',
          'title': 'Have you boarded your flight?',
          'about': 'Paris → Algiers',
          'next_step': 'Confirm it so senders can follow their parcel.',
          'payload': {
            'journey_id': 9,
            'leg_id': 100,
            'progress_kind': 'departed',
            'mode': 'FLIGHT',
          },
          'read_at': null,
          'created_at': '2026-12-02T09:00:00Z',
        },
        {
          'id': 2,
          'channel': 'journey.leg_reminder',
          'title': 'Has your ferry arrived?',
          'about': 'Marseille → Algiers',
          'next_step': 'Confirm it so senders can follow their parcel.',
          'payload': {
            'journey_id': 9,
            'leg_id': 100,
            'progress_kind': 'arrived',
            'mode': 'SEA',
          },
          'read_at': null,
          'created_at': '2026-12-02T09:00:00Z',
        },
        {
          'id': 3,
          'channel': 'journey.leg_reminder',
          'title': 'Have you set off?',
          'about': 'Lyon → Marseille',
          'next_step': 'Confirm it so senders can follow their parcel.',
          'payload': {
            'journey_id': 9,
            'leg_id': 100,
            'progress_kind': 'departed',
            'mode': 'DRIVE',
          },
          'read_at': null,
          'created_at': '2026-12-02T09:00:00Z',
        },
        {
          'id': 4,
          'channel': 'deal.progress_reported',
          'title': 'Karim gave a new time for the trip',
          'about': 'Winter shoes · Paris → Algiers',
          'next_step': 'See the new time.',
          'payload': {'deal_id': 7, 'progress_kind': 'estimate'},
          'read_at': null,
          'created_at': '2026-12-02T09:00:00Z',
        },
      ];
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/notifications',
          FakeResponse(200, {
            'count': rows.length,
            'next': null,
            'results': rows,
          }),
        );
      await pumpDiscovery(
        tester,
        const NotificationsScreen(),
        backend,
        device: _tall,
      );

      expect(find.text('Have you boarded your flight?'), findsOneWidget);
      expect(find.text('Has your ferry arrived?'), findsOneWidget);
      expect(find.text('Have you set off?'), findsOneWidget);
      expect(find.text('Karim gave a new time for the trip'), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  group('the delay sheet', () {
    Map<String, dynamic> beforeDeparture({
      String? expectedDepartAt,
      String? expectedArriveAt,
    }) => _progress([
      _leg(
        100,
        0,
        'Paris',
        'Algiers',
        mode: 'FLIGHT',
        fromZone: 'Europe/Paris',
        toZone: 'Africa/Algiers',
        expectedDepartAt: expectedDepartAt,
        expectedArriveAt: expectedArriveAt,
        canEstimateDeparture: true,
        events: [
          _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
          _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
        ],
      ),
    ], serverTime: '2026-12-02T09:00:00Z');

    testWidgets('before departure sends both times, the arrival shifted', (
      tester,
    ) async {
      final backend = _journeyBackend(beforeDeparture())
        ..on(
          'POST',
          '/api/journeys/9/legs/100/estimate',
          const FakeResponse(200, {'journey_id': 9, 'legs': <Object>[]}),
        );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await _openProgress(tester);
      await tester.tap(find.text(l.progressRunningLate));
      await tester.pumpAndSettle();
      expect(find.text(l.progressDelayTitle), findsOneWidget);
      expect(find.text(l.progressDelayQuestionBoard), findsOneWidget);

      await tester.tap(find.text(l.progressDelayLate30));
      await tester.pumpAndSettle();
      expect(
        find.text(
          l.progressDelayNewTime(
            l.progressCityTime(
              _time('2026-12-02T10:30:00Z', zone: 'Europe/Paris'),
              'Paris',
            ),
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text(l.progressDelaySubmit));
      await tester.pumpAndSettle();

      final sent = backend.lastTo('POST', '/api/journeys/9/legs/100/estimate')!;
      expect(
        DateTime.parse(
          sent.body['expected_depart_at'] as String,
        ).isAtSameMomentAs(DateTime.parse('2026-12-02T10:30:00Z')),
        isTrue,
      );
      expect(
        DateTime.parse(
          sent.body['expected_arrive_at'] as String,
        ).isAtSameMomentAs(DateTime.parse('2026-12-02T13:30:00Z')),
        isTrue,
      );
    });

    testWidgets('after departure sends only the arrival', (tester) async {
      final backend =
          _journeyBackend(
            _progress([
              _leg(
                100,
                0,
                'Paris',
                'Algiers',
                mode: 'FLIGHT',
                fromZone: 'Europe/Paris',
                toZone: 'Africa/Algiers',
                canEstimateArrival: true,
                events: [
                  _event(
                    'departed',
                    'confirmed',
                    scheduled: '2026-12-02T10:00:00Z',
                    confirmed: '2026-12-02T10:05:00Z',
                  ),
                  _event(
                    'arrived',
                    'pending',
                    scheduled: '2026-12-02T13:00:00Z',
                  ),
                ],
              ),
            ], serverTime: '2026-12-02T10:06:00Z'),
          )..on(
            'POST',
            '/api/journeys/9/legs/100/estimate',
            const FakeResponse(200, {'journey_id': 9, 'legs': <Object>[]}),
          );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await tester.tap(find.text(l.progressRunningLate));
      await tester.pumpAndSettle();
      expect(find.text(l.progressDelayQuestionLand), findsOneWidget);

      await tester.tap(find.text(l.progressDelayLate1Hour));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.progressDelaySubmit));
      await tester.pumpAndSettle();

      final sent = backend.lastTo('POST', '/api/journeys/9/legs/100/estimate')!;
      expect(sent.body.containsKey('expected_depart_at'), isFalse);
      expect(
        DateTime.parse(
          sent.body['expected_arrive_at'] as String,
        ).isAtSameMomentAs(DateTime.parse('2026-12-02T14:00:00Z')),
        isTrue,
      );
    });

    testWidgets('each quick choice shows its own city time', (tester) async {
      final backend = _journeyBackend(beforeDeparture());
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await _openProgress(tester);
      await tester.tap(find.text(l.progressRunningLate));
      await tester.pumpAndSettle();

      for (final (label, iso) in [
        (l.progressDelayLate30, '2026-12-02T10:30:00Z'),
        (l.progressDelayLate1Hour, '2026-12-02T11:00:00Z'),
        (l.progressDelayLate2Hours, '2026-12-02T12:00:00Z'),
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(
          find.text(
            l.progressDelayNewTime(
              l.progressCityTime(_time(iso, zone: 'Europe/Paris'), 'Paris'),
            ),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('once the planned time has passed, choices count from now', (
      tester,
    ) async {
      final backend = _journeyBackend(
        _progress([
          _leg(
            100,
            0,
            'Paris',
            'Algiers',
            mode: 'FLIGHT',
            fromZone: 'Europe/Paris',
            toZone: 'Africa/Algiers',
            canEstimateDeparture: true,
            events: [
              _event('departed', 'pending', scheduled: '2026-12-02T10:00:00Z'),
              _event('arrived', 'pending', scheduled: '2026-12-02T13:00:00Z'),
            ],
          ),
        ], serverTime: '2026-12-02T10:17:00Z'),
      );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await _openProgress(tester);
      await tester.tap(find.text(l.progressRunningLate));
      await tester.pumpAndSettle();
      expect(find.text(l.progressDelayLate30), findsNothing);

      // 10:17 rounds up to 10:20; "in 30 minutes" is 10:50.
      await tester.tap(find.text(l.progressDelayIn30));
      await tester.pumpAndSettle();
      expect(
        find.text(
          l.progressDelayNewTime(
            l.progressCityTime(
              _time('2026-12-02T10:50:00Z', zone: 'Europe/Paris'),
              'Paris',
            ),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('"Other time" uses the app\'s date and time pickers', (
      tester,
    ) async {
      final backend = _journeyBackend(beforeDeparture())
        ..on(
          'POST',
          '/api/journeys/9/legs/100/estimate',
          const FakeResponse(200, {'journey_id': 9, 'legs': <Object>[]}),
        );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await _openProgress(tester);
      await tester.tap(find.text(l.progressRunningLate));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.progressDelayOther));
      await tester.pumpAndSettle();

      // The date picker, then the time picker: both confirm with "OK".
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      // The base is the planned departure, on Paris' clock.
      expect(
        find.text(
          l.progressDelayNewTime(
            l.progressCityTime(
              _time('2026-12-02T10:00:00Z', zone: 'Europe/Paris'),
              'Paris',
            ),
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text(l.progressDelaySubmit));
      await tester.pumpAndSettle();
      final sent = backend.lastTo('POST', '/api/journeys/9/legs/100/estimate')!;
      expect(
        DateTime.parse(
          sent.body['expected_depart_at'] as String,
        ).isAtSameMomentAs(DateTime.parse('2026-12-02T10:00:00Z')),
        isTrue,
      );
    });

    testWidgets('too late reads as a sentence, with a way to change times', (
      tester,
    ) async {
      final backend = _journeyBackend(beforeDeparture())
        ..on(
          'POST',
          '/api/journeys/9/legs/100/estimate',
          const FakeResponse(409, {
            'code': 'progress_estimate_too_late',
            'detail': 'Too late.',
          }),
        );
      await _pumpJourney(tester, backend);
      final l = _l(tester);

      await _openProgress(tester);
      await tester.tap(find.text(l.progressRunningLate));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.progressDelayLate30));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.progressDelaySubmit));
      await tester.pumpAndSettle();

      expect(find.text(l.progressErrorEstimateTooLate), findsOneWidget);
      expect(find.text(l.progressDelayChangeTimes), findsOneWidget);
    });

    testWidgets('the other estimate refusals have their own sentences', (
      tester,
    ) async {
      await _pumpJourney(
        tester,
        _journeyBackend(
          _progress([
            _leg(
              100,
              0,
              'Paris',
              'Algiers',
              canEstimateDeparture: true,
              events: [
                _event(
                  'departed',
                  'pending',
                  scheduled: '2026-12-02T10:00:00Z',
                ),
              ],
            ),
          ], serverTime: '2026-12-02T09:00:00Z'),
        ),
      );
      final l = _l(tester);
      String? message(String code) => progressFailureMessage(
        l,
        ApiException(kind: ApiFailureKind.conflict, code: ApiErrorCode(code)),
      );

      expect(
        message('progress_estimate_closed'),
        l.progressErrorEstimateClosed,
      );
      expect(
        message('progress_estimate_in_past'),
        l.progressErrorEstimateInPast,
      );
      expect(message('progress_estimate_order'), l.progressErrorEstimateOrder);
      expect(
        message('progress_estimate_too_late'),
        l.progressErrorEstimateTooLate,
      );
    });
  });

  // -------------------------------------------------------------------------
  group('small phones, large text', () {
    Map<String, dynamic> threeLegDeal() => _dealJson(
      serverTime: '2026-12-02T10:06:00Z',
      legs: [
        _routeLeg(
          100,
          0,
          'FLIGHT',
          'Paris',
          'Algiers',
          'Europe/Paris',
          'Africa/Algiers',
        ),
        _routeLeg(
          200,
          1,
          'DRIVE',
          'Algiers',
          'Jijel',
          'Africa/Algiers',
          'Africa/Algiers',
        ),
        _routeLeg(
          300,
          2,
          'SEA',
          'Jijel',
          'Marseille',
          'Africa/Algiers',
          'Europe/Paris',
        ),
      ],
      tracking: [
        _trackingLeg(100, 0, 'FLIGHT', [
          _event(
            'departed',
            'confirmed',
            scheduled: '2026-12-02T10:00:00Z',
            confirmed: '2026-12-02T10:05:00Z',
          ),
          _event(
            'arrived',
            'pending',
            scheduled: '2026-12-02T13:00:00Z',
            expected: '2026-12-02T14:00:00Z',
          ),
        ]),
        _trackingLeg(200, 1, 'DRIVE', [
          _event('departed', 'not_reported', scheduled: '2026-12-02T09:00:00Z'),
          _event('arrived', 'pending', scheduled: '2026-12-02T09:30:00Z'),
        ]),
        _trackingLeg(300, 2, 'SEA', [
          _event('at_port', 'not_reported', scheduled: '2026-12-02T19:00:00Z'),
          _event('departed', 'pending', scheduled: '2026-12-02T20:00:00Z'),
          _event('arrived', 'pending', scheduled: '2026-12-03T06:00:00Z'),
        ]),
      ],
    );

    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets(
        'the sender card fits 360x800 at 1.3 (${locale.languageCode})',
        (tester) async {
          await _pumpDeal(
            tester,
            threeLegDeal(),
            locale: locale,
            device: _compact,
          );
          final l = L.of(tester.element(find.byType(DealDetailsScreen)));
          await tester.scrollUntilVisible(find.text(l.trackingTitle), 300);
          await tester.pumpAndSettle();
          expect(find.text(l.trackingTitle), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'the journey section fits 360x800 at 1.3 (${locale.languageCode})',
        (tester) async {
          await _pumpJourney(
            tester,
            _journeyBackend(
              _progress(
                [
                  _leg(
                    100,
                    0,
                    'Paris',
                    'Algiers',
                    mode: 'FLIGHT',
                    fromZone: 'Europe/Paris',
                    toZone: 'Africa/Algiers',
                    canEstimateDeparture: true,
                    events: [
                      _event(
                        'departed',
                        'pending',
                        scheduled: '2026-12-02T10:00:00Z',
                      ),
                      _event(
                        'arrived',
                        'pending',
                        scheduled: '2026-12-02T13:00:00Z',
                      ),
                    ],
                    actions: [_action('departed')],
                  ),
                ],
                currentQuestion: {
                  'leg_id': 100,
                  'kind': 'departed',
                  'mode': 'FLIGHT',
                  'expected_at': null,
                  'snoozed_until': null,
                },
                serverTime: '2026-12-02T09:00:00Z',
              ),
            ),
            locale: locale,
            device: _compact,
          );
          final l = L.of(tester.element(find.byType(Scaffold).first));
          expect(find.text(l.progressRunningLate), findsOneWidget);
          await _openProgress(tester);
          await tester.scrollUntilVisible(find.text(l.progressTitle), 300);
          await tester.pumpAndSettle();
          expect(find.text(l.progressRunningLate), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'the delay sheet fits 360x800 at 1.3 (${locale.languageCode})',
        (tester) async {
          await _pumpJourney(
            tester,
            _journeyBackend(
              _progress([
                _leg(
                  100,
                  0,
                  'Paris',
                  'Algiers',
                  mode: 'FLIGHT',
                  fromZone: 'Europe/Paris',
                  toZone: 'Africa/Algiers',
                  canEstimateDeparture: true,
                  events: [
                    _event(
                      'departed',
                      'pending',
                      scheduled: '2026-12-02T10:00:00Z',
                    ),
                    _event(
                      'arrived',
                      'pending',
                      scheduled: '2026-12-02T13:00:00Z',
                    ),
                  ],
                ),
              ], serverTime: '2026-12-02T09:00:00Z'),
            ),
            locale: locale,
            device: _compact,
            keyboardInset: 260,
          );
          final l = L.of(tester.element(find.byType(Scaffold).first));
          await _openProgress(tester);
          await tester.scrollUntilVisible(
            find.text(l.progressRunningLate),
            300,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(l.progressRunningLate));
          await tester.pumpAndSettle();
          expect(find.text(l.progressDelayTitle), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
