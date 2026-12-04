/// The traveler's trip reminder, answerable from the notification itself.
///
/// The server sends `journey.leg_reminder` as an ordinary visible push, so
/// Android shows a plain reminder even when the app cannot run in the
/// background. Its data carries an [ReminderPush]: a title, a body, a tag and
/// the token its answers go back with. The background handler redraws the
/// notification with three buttons under the same tag and id 0, replacing the
/// plain one. "Yes" and "Ask me later" answer in the plugin's background
/// isolate; "I'm running late" opens the app on the delay sheet. If the app
/// cannot draw the buttons, the plain reminder stays and a tap opens the
/// question.
///
/// iPhones get the same three answers on the server-rendered alert: the app
/// registers them as native notification categories, and the native side
/// posts the answer itself. Every drawing and background path here is
/// Android only; the iPhone's is in `AppDelegate.swift`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, immutable;
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../domain/progress.dart';
import '../../domain/transport_mode.dart';
import '../../features/journeys/progress_actions.dart' show progressYesLabel;
import '../../l10n/app_localizations.dart';
import '../env/app_config.dart';
import '../format/locale_formats.dart';

const _channel = 'journey.leg_reminder';
const _answerPath = '/api/journeys/reminder-answer';

/// Created by the app itself (MainActivity), so the plugin only has to name it.
const _notificationChannelId = 'deliveries';
const _notificationChannelName = 'Deliveries';
const _androidIcon = '@mipmap/ic_launcher';

/// One reminder push, parsed. The `data` map is what the notification carries
/// as its payload, so a tap can rebuild the same route the push itself opens.
@immutable
class ReminderPush {
  const ReminderPush({
    required this.data,
    required this.tag,
    required this.journeyId,
    required this.legId,
    required this.kind,
    required this.mode,
    required this.answerToken,
    required this.title,
    required this.body,
    required this.language,
  });

  final Map<String, String> data;

  /// The Android notification tag the system-drawn reminder carries; drawing
  /// under it and id 0 replaces that notification in place.
  final String tag;
  final int journeyId;
  final int legId;
  final ProgressKind kind;
  final TransportMode mode;
  final String answerToken;
  final String title;
  final String body;

  /// The language the server localized [title] and [body] in.
  final String language;

  /// The language of the buttons and of the answer's replacement line.
  Locale get locale => switch (language) {
    'fr' => const Locale('fr'),
    'ar' => const Locale('ar'),
    _ => const Locale('en'),
  };
}

/// A reminder the app can answer, or null for any other push: another channel,
/// an answer token, title or tag missing, an id that cannot open a journey or
/// leg, a step that is not leaving or arriving, or a mode the app does not
/// know.
ReminderPush? reminderPush(Map<String, String> data) {
  if (data['channel'] != _channel) return null;
  int? positive(String key) {
    final value = int.tryParse(data[key] ?? '');
    return value != null && value > 0 ? value : null;
  }

  final answerToken = data['answer_token'] ?? '';
  final title = data['title'] ?? '';
  final tag = data['notification_tag'] ?? '';
  final journeyId = positive('journey_id');
  final legId = positive('leg_id');
  final kind = switch (ProgressKind.parse(data['progress_kind'])) {
    ProgressKind.departed => ProgressKind.departed,
    ProgressKind.arrived => ProgressKind.arrived,
    _ => null,
  };
  final mode = TransportMode.parse(data['mode']);
  if (answerToken.isEmpty ||
      title.isEmpty ||
      tag.isEmpty ||
      journeyId == null ||
      legId == null ||
      kind == null ||
      mode == TransportMode.unknown) {
    return null;
  }
  return ReminderPush(
    data: Map.unmodifiable(data),
    tag: tag,
    journeyId: journeyId,
    legId: legId,
    kind: kind,
    mode: mode,
    answerToken: answerToken,
    title: title,
    body: data['body'] ?? '',
    language: data['language'] ?? 'en',
  );
}

/// The three answers, as the notification shows them. "Running late" is the
/// one that opens the app, onto the delay sheet.
List<AndroidNotificationAction> reminderActions(
  L l,
  TransportMode mode,
  ProgressKind kind,
) => [
  // "Yes" and "Ask me later" leave the reminder up until the server's answer
  // replaces it, so a failed answer never makes the question disappear.
  AndroidNotificationAction(
    'yes',
    progressYesLabel(l, mode, kind),
    cancelNotification: false,
  ),
  AndroidNotificationAction(
    'late',
    l.progressRunningLate,
    showsUserInterface: true,
    cancelNotification: true,
  ),
  AndroidNotificationAction(
    'later',
    l.progressAskLater,
    cancelNotification: false,
  ),
];

/// The iPhone's action-button sets, in the app's language: one notification
/// category per mode and step, plus the answer lines and the origin the
/// answer is posted to. iOS shows the set the push's `apns_category` names.
Map<String, Object> reminderActionsConfiguration(L l) => {
  'apiBaseUrl': AppConfig.apiBaseUrl,
  'categories': [
    for (final mode in const [
      TransportMode.flight,
      TransportMode.drive,
      TransportMode.sea,
    ])
      for (final kind in const [ProgressKind.departed, ProgressKind.arrived])
        {
          'id': 'wassla.reminder.${mode.wire}.${kind.wire}',
          'yes': progressYesLabel(l, mode, kind),
          'late': l.progressRunningLate,
          'later': l.progressAskLater,
        },
  ],
  'sent': l.reminderAnswerSent,
  'snoozed': l.reminderAnswerSnoozed('{time}'),
  'already': l.reminderAnswerAlready,
  'failed': l.reminderAnswerFailed,
};

const _actionsChannel = MethodChannel('wassla/reminder_actions');

/// Registers those categories natively, once per language. The buttons are an
/// extra: a build without the channel, or one that refuses the arguments,
/// loses them and nothing else.
Future<void> configureReminderActions(Locale locale) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return;
  try {
    await _actionsChannel.invokeMethod<void>(
      'configure',
      reminderActionsConfiguration(lookupL(locale)),
    );
  } on MissingPluginException {
    // No native handler: the reminder still opens the app.
  } on PlatformException {
    // A refused configuration changes nothing the member can see.
  }
}

/// Draws the reminder. Called from the Firebase background handler, so the app
/// is not on screen; the foreground is left to the Home card.
Future<void> showReminderPush(ReminderPush push) => _show(
  tag: push.tag,
  title: push.title,
  body: push.body,
  payload: jsonEncode(push.data),
  actions: reminderActions(lookupL(push.locale), push.mode, push.kind),
);

Future<void> _show({
  required String tag,
  required String title,
  required String body,
  required String payload,
  List<AndroidNotificationAction> actions = const [],
}) async {
  final plugin = FlutterLocalNotificationsPlugin();
  await _ensureInitialized();
  await plugin.show(
    // Android identifies a notification by (tag, id): id 0 under the push's
    // tag is the one Firebase showed, so this drawing replaces it.
    id: 0,
    title: title,
    body: body,
    payload: payload,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _notificationChannelId,
        _notificationChannelName,
        actions: actions,
        tag: tag,
        // This always replaces a visible notification (the plain reminder,
        // then the app's own answer line); it must not alert a second time.
        onlyAlertOnce: true,
      ),
    ),
  );
}

Future<bool?>? _initialization;

Future<bool?> _ensureInitialized() =>
    _initialization ??= initializeReminderNotifications();

/// Registers the plugin in this isolate: the notification icon, the taps that
/// open the app, and the background entry point the buttons answer through.
Future<bool?> initializeReminderNotifications() =>
    FlutterLocalNotificationsPlugin().initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_androidIcon),
      ),
      onDidReceiveNotificationResponse: _opened,
      onDidReceiveBackgroundNotificationResponse:
          reminderNotificationBackgroundResponse,
    );

final StreamController<Map<String, String>> _taps =
    StreamController<Map<String, String>>.broadcast();

/// Reminder notifications tapped while the app runs: the body (open the
/// question) and the "running late" button, whose data says `action: late`.
Stream<Map<String, String>> get reminderOpenedMessages => _taps.stream;

void _opened(NotificationResponse response) {
  final data = _messageData(response);
  if (data != null) _taps.add(data);
}

/// The notification that launched the app, if one did, as message data.
Future<Map<String, String>?> reminderLaunchMessage() async {
  if (defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    final details = await FlutterLocalNotificationsPlugin()
        .getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details?.didNotificationLaunchApp != true || response == null) {
      return null;
    }
    return _messageData(response);
  } on Object {
    return null;
  }
}

Map<String, String>? _messageData(NotificationResponse response) {
  if (response.notificationResponseType ==
      NotificationResponseType.notificationDismissed) {
    return null;
  }
  final payload = response.payload;
  final data = payload == null ? null : _decodeData(payload);
  if (data == null) return null;
  if (response.actionId == 'late') data['action'] = 'late';
  return data;
}

Map<String, String>? _decodeData(String payload) {
  try {
    final decoded = jsonDecode(payload);
    return decoded is Map ? Map<String, String>.from(decoded) : null;
  } on Object {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Answering in the background
// ---------------------------------------------------------------------------

/// "Yes" and "Ask me later", in the plugin's background isolate: the answer
/// goes to the server, and the notification is replaced by what happened.
@pragma('vm:entry-point')
void reminderNotificationBackgroundResponse(NotificationResponse response) {
  final action = response.actionId;
  if (action != 'yes' && action != 'later') return;
  final payload = response.payload;
  if (payload == null) return;
  unawaited(_answer(action == 'yes' ? 'yes' : 'later', payload));
}

Future<void> _answer(String answer, String payload) async {
  try {
    final data = _decodeData(payload);
    final push = data == null ? null : reminderPush(data);
    if (push == null) return;
    final outcome = await ReminderAnswerSender().answer(
      token: push.answerToken,
      answer: answer,
    );
    // The line is formatted for the notification's language, and this isolate
    // has never formatted a date.
    await LocaleFormats.ensureInitialized();
    final locale = push.locale;
    final text = reminderOutcomeText(lookupL(locale), locale, outcome);
    await _show(tag: push.tag, title: push.title, body: text, payload: payload);
  } on Object {
    // A background answer has no screen to report to. Leaving the reminder as
    // it was is the honest outcome; tapping it still answers in the app.
  }
}

// ---------------------------------------------------------------------------
// The answer request and its reading
// ---------------------------------------------------------------------------

/// What the server said about an answer. Only [ReminderReported] and
/// [ReminderSnoozed] may ever read as sent.
sealed class ReminderOutcome {
  const ReminderOutcome();
}

final class ReminderReported extends ReminderOutcome {
  const ReminderReported();
}

final class ReminderSnoozed extends ReminderOutcome {
  const ReminderSnoozed(this.until);

  final DateTime until;
}

final class ReminderAlreadyAnswered extends ReminderOutcome {
  const ReminderAlreadyAnswered();
}

final class ReminderFailed extends ReminderOutcome {
  const ReminderFailed();
}

/// Reads the endpoint's answer. Anything but a 200 with a known `result` — a
/// 4xx code, a server fault, an undecodable body — is a failure, never a
/// success.
ReminderOutcome parseReminderAnswer(int? status, Object? body) {
  if (status != 200 || body is! Map) return const ReminderFailed();
  return switch (body['result']) {
    'reported' => const ReminderReported(),
    'already_answered' => const ReminderAlreadyAnswered(),
    'snoozed' => _snoozed(body['snoozed_until']),
    _ => const ReminderFailed(),
  };
}

/// A snooze without a readable instant cannot be worded to the traveler, so it
/// never claims one.
ReminderOutcome _snoozed(Object? raw) {
  final until = raw is String ? DateTime.tryParse(raw) : null;
  return until == null ? const ReminderFailed() : ReminderSnoozed(until);
}

/// The replacement line for one answer, in the traveler's language.
String reminderOutcomeText(L l, Locale locale, ReminderOutcome outcome) =>
    switch (outcome) {
      ReminderReported() => l.reminderAnswerSent,
      ReminderSnoozed(:final until) => l.reminderAnswerSnoozed(
        LocaleFormats.time(locale, until),
      ),
      ReminderAlreadyAnswered() => l.reminderAnswerAlready,
      ReminderFailed() => l.reminderAnswerFailed,
    };

/// Posts one answer. No sign-in: the token is the authority. A fresh client
/// with no interceptors and no stored bearer, so nothing about the member's
/// session can leak into a request a notification started.
class ReminderAnswerSender {
  ReminderAnswerSender({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 15),
            ),
          );

  final Dio _dio;

  Future<ReminderOutcome> answer({
    required String token,
    required String answer,
  }) async {
    try {
      final response = await _dio.post<Object?>(
        '${AppConfig.apiBaseUrl}$_answerPath',
        data: {'token': token, 'answer': answer},
        // The refusals are read, not thrown: a 4xx may still say which one.
        options: Options(
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      return parseReminderAnswer(response.statusCode, response.data);
    } on Object {
      return const ReminderFailed();
    }
  }
}
