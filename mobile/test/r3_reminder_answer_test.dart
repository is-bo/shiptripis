/// R3: the trip reminder answered from the notification.
///
/// The server sends the reminder as a visible push whose data carries a tag
/// and a token. Android shows the plain reminder; the app redraws it under
/// that tag with the buttons, posts the answer itself, and never reads "sent"
/// into anything the server did not report. "I'm running late" opens the app
/// on the delay sheet. These tests pin the parse, the three answers, the
/// request and its reading, and the two places the push opens.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/env/app_config.dart';
import 'package:shiptrip/core/format/locale_formats.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/push/push_messaging.dart';
import 'package:shiptrip/core/push/reminder_notifications.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/domain/progress.dart';
import 'package:shiptrip/domain/transport_mode.dart';
import 'package:shiptrip/features/journeys/journey_detail_screen.dart';
import 'package:shiptrip/features/journeys/progress_actions.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _tall = DeviceProfile(name: 'tall (412x3000)', size: Size(412, 3000));
const _en = Locale('en');
const _actionsChannel = MethodChannel('wassla/reminder_actions');

Map<String, String> _data({
  String channel = 'journey.leg_reminder',
  String? answerToken = 'token-1',
  String? title = 'Have you boarded your flight from Paris?',
  String body = 'Tap an answer.',
  String? journeyId = '9',
  String? legId = '100',
  String? kind = 'departed',
  String? mode = 'FLIGHT',
  String? tag = 'wassla.reminder.41',
  String? eventId = 'event-1',
  String? language = 'en',
}) => {
  'channel': channel,
  'answer_token': ?answerToken,
  'title': ?title,
  'body': body,
  'journey_id': ?journeyId,
  'leg_id': ?legId,
  'progress_kind': ?kind,
  'mode': ?mode,
  'notification_tag': ?tag,
  'event_id': ?eventId,
  'language': ?language,
};

// ---------------------------------------------------------------------------
// A server answer, as the injected client receives it
// ---------------------------------------------------------------------------

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions options) respond;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    if (requestStream != null) await requestStream.drain<void>();
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Dio _client(_RecordingAdapter adapter) => Dio()..httpClientAdapter = adapter;

// ---------------------------------------------------------------------------
// A traveler's live journey, as the reminder opens it
// ---------------------------------------------------------------------------

Map<String, dynamic> _journeyJson() {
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

Map<String, dynamic> _progressJson({required bool canEstimate}) => {
  'journey_id': 9,
  'status': 'active',
  'server_time': '2026-12-02T09:00:00Z',
  'current_question': null,
  'legs': [
    {
      'leg_id': 100,
      'position': 0,
      'mode': 'DRIVE',
      'origin_name': 'Paris',
      'destination_name': 'Algiers',
      'origin_time_zone': 'Europe/Paris',
      'destination_time_zone': 'Africa/Algiers',
      'depart_at': '2026-12-02T10:00:00Z',
      'arrive_at': '2026-12-02T13:00:00Z',
      'expected_depart_at': null,
      'expected_arrive_at': null,
      'can_estimate_departure': canEstimate,
      'can_estimate_arrival': false,
      'reports': <Object>[],
      'next_actions': [
        {
          'kind': 'departed',
          'available_at': '2026-12-01T10:00:00Z',
          'can_report_now': true,
        },
      ],
      'events': [
        {
          'kind': 'departed',
          'scheduled_at': '2026-12-02T10:00:00Z',
          'expected_at': null,
          'confirmed_at': null,
          'state': 'pending',
        },
      ],
    },
  ],
};

FakeBackend _journeyBackend({required bool canEstimate}) => discoveryBackend()
  ..on('GET', '/api/journeys/9', FakeResponse(200, _journeyJson()))
  ..on(
    'GET',
    '/api/journeys/9/progress',
    FakeResponse(200, _progressJson(canEstimate: canEstimate)),
  )
  ..on(
    'GET',
    '/api/matches/compatible-requests',
    FakeResponse(200, {'candidates': <Object>[]}),
  );

Future<void> _pumpReminder(
  WidgetTester tester,
  FakeBackend backend, {
  required bool askLate,
}) => pumpDiscovery(
  tester,
  JourneyDetailScreen(
    journeyId: 9,
    askLegId: 100,
    askKind: ProgressKind.departed,
    askLate: askLate,
  ),
  backend,
  role: RoleContext.traveler,
  device: _tall,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(LocaleFormats.ensureInitialized);

  group('the reminder push', () {
    test('a full payload parses into the question it asks', () {
      final push = reminderPush(_data())!;

      expect(push.tag, 'wassla.reminder.41');
      expect(push.journeyId, 9);
      expect(push.legId, 100);
      expect(push.kind, ProgressKind.departed);
      expect(push.mode, TransportMode.flight);
      expect(push.answerToken, 'token-1');
      expect(push.title, 'Have you boarded your flight from Paris?');
      expect(push.body, 'Tap an answer.');
      expect(push.locale, _en);
    });

    test('the push language picks the buttons, an unknown one is English', () {
      expect(reminderPush(_data(language: 'fr'))!.locale, const Locale('fr'));
      expect(reminderPush(_data(language: 'ar'))!.locale, const Locale('ar'));
      expect(reminderPush(_data(language: 'de'))!.locale, _en);
      expect(reminderPush(_data(language: null))!.locale, _en);
    });

    test('anything incomplete is not a reminder the app can answer', () {
      expect(reminderPush(_data(channel: 'chat.message.new')), isNull);
      expect(reminderPush(_data(answerToken: null)), isNull);
      expect(reminderPush(_data(answerToken: '')), isNull);
      expect(reminderPush(_data(title: null)), isNull);
      expect(reminderPush(_data(title: '')), isNull);
      // Without a tag the app cannot replace the system-drawn notification.
      expect(reminderPush(_data(tag: null)), isNull);
      expect(reminderPush(_data(tag: '')), isNull);
      expect(reminderPush(_data(kind: 'at_port')), isNull);
      expect(reminderPush(_data(kind: 'teleported')), isNull);
      expect(reminderPush(_data(legId: null)), isNull);
      expect(reminderPush(_data(legId: '0')), isNull);
      expect(reminderPush(_data(journeyId: null)), isNull);
      expect(reminderPush(_data(mode: 'HOVER')), isNull);
    });
  });

  group('the answers on the notification', () {
    test('Yes, running late and ask later, in the push language', () {
      for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
        final l = lookupL(locale);
        for (final mode in const [
          TransportMode.flight,
          TransportMode.drive,
          TransportMode.sea,
        ]) {
          for (final kind in const [
            ProgressKind.departed,
            ProgressKind.arrived,
          ]) {
            final actions = reminderActions(l, mode, kind);

            expect(
              [for (final action in actions) action.id],
              ['yes', 'late', 'later'],
            );
            expect(actions[0].title, progressYesLabel(l, mode, kind));
            expect(actions[0].showsUserInterface, isFalse);
            expect(actions[0].cancelNotification, isFalse);
            expect(actions[1].title, l.progressRunningLate);
            expect(actions[1].showsUserInterface, isTrue);
            expect(actions[1].cancelNotification, isTrue);
            expect(actions[2].title, l.progressAskLater);
            expect(actions[2].showsUserInterface, isFalse);
            expect(actions[2].cancelNotification, isFalse);
          }
        }
      }
    });
  });

  group('the iPhone answer buttons', () {
    test('every mode and step has a category, worded in the app language', () {
      for (final locale in const [Locale('en'), Locale('fr'), Locale('ar')]) {
        final l = lookupL(locale);
        final configuration = reminderActionsConfiguration(l);

        expect(configuration['apiBaseUrl'], AppConfig.apiBaseUrl);
        expect(configuration['sent'], l.reminderAnswerSent);
        expect(configuration['snoozed'], l.reminderAnswerSnoozed('{time}'));
        // The placeholder is kept literally: iOS fills it with the time.
        expect('${configuration['snoozed']}', contains('{time}'));
        expect(configuration['already'], l.reminderAnswerAlready);
        expect(configuration['failed'], l.reminderAnswerFailed);

        final categories = (configuration['categories']! as List<Object>)
            .cast<Map<String, Object>>();
        expect(
          [for (final category in categories) category['id']],
          [
            'wassla.reminder.FLIGHT.departed',
            'wassla.reminder.FLIGHT.arrived',
            'wassla.reminder.DRIVE.departed',
            'wassla.reminder.DRIVE.arrived',
            'wassla.reminder.SEA.departed',
            'wassla.reminder.SEA.arrived',
          ],
        );
        for (final mode in const [
          TransportMode.flight,
          TransportMode.drive,
          TransportMode.sea,
        ]) {
          for (final kind in const [
            ProgressKind.departed,
            ProgressKind.arrived,
          ]) {
            final category = categories.firstWhere(
              (entry) =>
                  entry['id'] == 'wassla.reminder.${mode.wire}.${kind.wire}',
            );
            expect(category['yes'], progressYesLabel(l, mode, kind));
            expect(category['late'], l.progressRunningLate);
            expect(category['later'], l.progressAskLater);
          }
        }
      }
    });

    test('the iPhone reports its pressed button on the message', () {
      RemoteMessage message({String? action}) => RemoteMessage(
        data: const {'channel': 'journey.leg_reminder', 'journey_id': '9'},
        actionIdentifier: action,
      );

      expect(
        PushMessage.fromRemote(message(action: 'late')).data['action'],
        'late',
      );
      // A plain tap has no identifier, or the default one: it opens the
      // question, never the delay sheet.
      for (final action in const [
        null,
        'com.apple.UNNotificationDefaultActionIdentifier',
      ]) {
        expect(
          PushMessage.fromRemote(
            message(action: action),
          ).data.containsKey('action'),
          isFalse,
        );
      }
    });

    test('the configuration is sent to the iPhone channel only', () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_actionsChannel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(_actionsChannel, null);
        debugDefaultTargetPlatformOverride = null;
      });

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await configureReminderActions(const Locale('fr'));
      expect(calls, isEmpty);

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await configureReminderActions(const Locale('fr'));
      expect(calls, hasLength(1));
      expect(calls.single.method, 'configure');
      expect(
        calls.single.arguments,
        reminderActionsConfiguration(lookupL(const Locale('fr'))),
      );
    });

    test('a refused configuration is swallowed', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_actionsChannel, (call) async {
        throw PlatformException(code: 'bad_arguments');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(_actionsChannel, null);
        debugDefaultTargetPlatformOverride = null;
      });

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await expectLater(
        configureReminderActions(const Locale('en')),
        completes,
      );

      // A build without the channel answers nothing at all.
      messenger.setMockMethodCallHandler(_actionsChannel, null);
      await expectLater(
        configureReminderActions(const Locale('en')),
        completes,
      );
    });
  });

  group('the answer request', () {
    test('posts the token and the answer, with no sign-in', () async {
      final adapter = _RecordingAdapter(
        (_) => _json(200, {'result': 'reported'}),
      );
      final sender = ReminderAnswerSender(dio: _client(adapter));

      final outcome = await sender.answer(token: 'token-1', answer: 'yes');

      expect(outcome, isA<ReminderReported>());
      final request = adapter.last!;
      expect(request.method, 'POST');
      expect(
        request.uri.toString(),
        '${AppConfig.apiBaseUrl}/api/journeys/reminder-answer',
      );
      expect(request.data, {'token': 'token-1', 'answer': 'yes'});
      expect(request.headers.containsKey('authorization'), isFalse);
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(
        '${request.headers['content-type']}',
        startsWith('application/json'),
      );
    });

    test('a 409 is read, not sent', () async {
      final adapter = _RecordingAdapter(
        (_) => _json(409, {
          'code': 'reminder_answer_expired',
          'detail': 'This reminder has expired.',
        }),
      );
      final sender = ReminderAnswerSender(dio: _client(adapter));

      expect(
        await sender.answer(token: 'token-1', answer: 'later'),
        isA<ReminderFailed>(),
      );
    });
  });

  group('what an answer reads as', () {
    test('reported, snoozed and already answered say what happened', () {
      final l = lookupL(_en);

      final reported = parseReminderAnswer(200, {'result': 'reported'});
      expect(reported, isA<ReminderReported>());
      expect(reminderOutcomeText(l, _en, reported), l.reminderAnswerSent);

      final snoozed = parseReminderAnswer(200, {
        'result': 'snoozed',
        'snoozed_until': '2026-12-02T10:30:00Z',
      });
      expect(snoozed, isA<ReminderSnoozed>());
      expect(
        reminderOutcomeText(l, _en, snoozed),
        l.reminderAnswerSnoozed(
          LocaleFormats.time(_en, DateTime.parse('2026-12-02T10:30:00Z')),
        ),
      );

      final already = parseReminderAnswer(200, {'result': 'already_answered'});
      expect(already, isA<ReminderAlreadyAnswered>());
      expect(reminderOutcomeText(l, _en, already), l.reminderAnswerAlready);
    });

    test('a refusal, a fault and a dead network never read as sent', () async {
      final l = lookupL(_en);

      final refused = parseReminderAnswer(409, {
        'code': 'reminder_answer_closed',
        'detail': 'This reminder is closed.',
      });
      expect(refused, isA<ReminderFailed>());
      expect(reminderOutcomeText(l, _en, refused), l.reminderAnswerFailed);

      final fault = parseReminderAnswer(500, {'detail': 'boom'});
      expect(fault, isA<ReminderFailed>());
      expect(reminderOutcomeText(l, _en, fault), l.reminderAnswerFailed);

      final serverDown = ReminderAnswerSender(
        dio: _client(_RecordingAdapter((_) => _json(500, {'detail': 'boom'}))),
      );
      expect(
        reminderOutcomeText(
          l,
          _en,
          await serverDown.answer(token: 'token-1', answer: 'yes'),
        ),
        l.reminderAnswerFailed,
      );

      final offline = ReminderAnswerSender(
        dio: _client(
          _RecordingAdapter(
            (options) => throw DioException.connectionError(
              requestOptions: options,
              reason: 'offline',
            ),
          ),
        ),
      );
      expect(
        reminderOutcomeText(
          l,
          _en,
          await offline.answer(token: 'token-1', answer: 'later'),
        ),
        l.reminderAnswerFailed,
      );
    });
  });

  group('where the reminder opens', () {
    test('the late button opens the journey on the delay sheet', () {
      expect(
        pushLocation({
          'channel': 'journey.leg_reminder',
          'journey_id': '9',
          'leg_id': '100',
          'progress_kind': 'arrived',
          'action': 'late',
        }),
        '/journeys/9?leg=100&ask=arrived&late=1',
      );
    });

    test('without the button the destination is unchanged', () {
      expect(
        pushLocation({
          'channel': 'journey.leg_reminder',
          'journey_id': '9',
          'leg_id': '100',
          'progress_kind': 'arrived',
        }),
        '/journeys/9?leg=100&ask=arrived',
      );
    });

    test('a late button without a step still only opens the journey', () {
      expect(
        pushLocation({
          'channel': 'journey.leg_reminder',
          'journey_id': '9',
          'action': 'late',
        }),
        '/journeys/9',
      );
    });
  });

  group('the journey a late reminder opens', () {
    testWidgets('late opens the delay sheet when a new time is allowed', (
      tester,
    ) async {
      await _pumpReminder(
        tester,
        _journeyBackend(canEstimate: true),
        askLate: true,
      );
      final l = L.of(tester.element(find.byType(Scaffold).first));

      expect(find.text(l.progressDelayTitle), findsOneWidget);
      expect(find.text(l.progressQuestionDriveDeparted('Paris')), findsNothing);
    });

    testWidgets('late keeps the question when no new time is allowed', (
      tester,
    ) async {
      await _pumpReminder(
        tester,
        _journeyBackend(canEstimate: false),
        askLate: true,
      );
      final l = L.of(tester.element(find.byType(Scaffold).first));

      expect(find.text(l.progressDelayTitle), findsNothing);
      expect(
        find.text(l.progressQuestionDriveDeparted('Paris')),
        findsOneWidget,
      );
    });
  });
}
