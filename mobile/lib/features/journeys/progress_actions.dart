/// The words and the one write behind every trip-progress control.
///
/// Three places ask the traveler the same question: the stepper on the
/// journey, the "needs attention" row on Home and the sheet a reminder opens.
/// They share this file so a report is made the same way, and refused with the
/// same words, wherever it starts. The sender's tracking card and the
/// traveler's stepper also read their event lines here, so both sides read the
/// same sentence.
///
/// A report needs the network. There is no queue: if the request cannot reach
/// the server nothing is saved, and the message says so.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart' show describeFailure;
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../domain/progress.dart';
import '../../l10n/app_localizations.dart';

// ---------------------------------------------------------------------------
// Step names, questions and answers, per mode
// ---------------------------------------------------------------------------

/// "Boarded", "Set off", "Arrived": what a step is called as a fact.
/// An unrecognised mode falls back to the bare step name.
String progressStepLabel(
  L l,
  TransportMode mode,
  ProgressKind kind,
) => switch ((mode, kind)) {
  (TransportMode.flight, ProgressKind.departed) => l.progressStepFlightDeparted,
  (TransportMode.flight, ProgressKind.arrived) => l.progressStepFlightArrived,
  (TransportMode.drive, ProgressKind.departed) => l.progressStepDriveDeparted,
  (TransportMode.drive, ProgressKind.arrived) => l.progressStepDriveArrived,
  (TransportMode.sea, ProgressKind.departed) => l.progressStepSeaDeparted,
  (TransportMode.sea, ProgressKind.arrived) => l.progressStepSeaArrived,
  (_, ProgressKind.atPort) => l.progressReportedAtPort,
  (_, ProgressKind.departed) => l.progressReportedDeparted,
  (_, ProgressKind.arrived) => l.progressReportedArrived,
};

/// "Have you boarded your flight from Marseille?". Falls back to the bare
/// question when the server sent no place name rather than printing an empty
/// hole.
String progressQuestionLabel(
  L l,
  TransportMode mode,
  ProgressKind kind,
  String place,
) {
  final named = place.trim();
  return switch ((mode, kind)) {
    (TransportMode.flight, ProgressKind.departed) =>
      named.isEmpty
          ? l.progressQuestionFlightDepartedBare
          : placeSentence(l.progressQuestionFlightDeparted(named)),
    (TransportMode.flight, ProgressKind.arrived) =>
      named.isEmpty
          ? l.progressQuestionFlightArrivedBare
          : placeSentence(l.progressQuestionFlightArrived(named)),
    (TransportMode.drive, ProgressKind.departed) =>
      named.isEmpty
          ? l.progressQuestionDriveDepartedBare
          : placeSentence(l.progressQuestionDriveDeparted(named)),
    (TransportMode.drive, ProgressKind.arrived) =>
      named.isEmpty
          ? l.progressQuestionDriveArrivedBare
          : placeSentence(l.progressQuestionDriveArrived(named)),
    (TransportMode.sea, ProgressKind.departed) =>
      named.isEmpty
          ? l.progressQuestionSeaDepartedBare
          : placeSentence(l.progressQuestionSeaDeparted(named)),
    (TransportMode.sea, ProgressKind.arrived) =>
      named.isEmpty
          ? l.progressQuestionSeaArrivedBare
          : placeSentence(l.progressQuestionSeaArrived(named)),
    (_, ProgressKind.atPort) =>
      named.isEmpty
          ? l.progressQuestionAtPortBare
          : placeSentence(l.progressQuestionAtPort(named)),
    (_, ProgressKind.departed) =>
      named.isEmpty
          ? l.progressQuestionDepartedBare
          : placeSentence(l.progressQuestionDeparted(named)),
    (_, ProgressKind.arrived) =>
      named.isEmpty
          ? l.progressQuestionArrivedBare
          : placeSentence(l.progressQuestionArrived(named)),
  };
}

/// "Yes, boarded", "Yes, I've set off", "Yes" for a ferry.
String progressYesLabel(L l, TransportMode mode, ProgressKind kind) => switch ((
  mode,
  kind,
)) {
  (TransportMode.flight, ProgressKind.departed) => l.progressYesFlightDeparted,
  (TransportMode.flight, ProgressKind.arrived) => l.progressYesFlightArrived,
  (TransportMode.drive, ProgressKind.departed) => l.progressYesDriveDeparted,
  (TransportMode.drive, ProgressKind.arrived) => l.progressYesDriveArrived,
  (TransportMode.sea, ProgressKind.atPort) => l.progressYesAtPort,
  (TransportMode.sea, _) => l.progressYesSea,
  (_, ProgressKind.atPort) => l.progressYesAtPort,
  (_, ProgressKind.departed) => l.progressYesDeparted,
  (_, ProgressKind.arrived) => l.progressYesArrived,
};

// ---------------------------------------------------------------------------
// Times on the city's clock
// ---------------------------------------------------------------------------

/// "12:30, Algiers time". Without a zone the instant is read on the phone's
/// clock and the city is left out rather than claimed.
String progressClockTime(
  L l,
  Locale locale,
  DateTime when, {
  String? zone,
  String? city,
}) {
  final time = LocaleFormats.time(locale, when, zone: zone);
  final named = (city ?? '').trim();
  return zone == null || named.isEmpty ? time : l.progressCityTime(time, named);
}

/// The line under a question saying which time it is about: the traveler's
/// estimate when there is one, the planned time otherwise. Empty when the
/// server sent neither.
String progressQuestionTimeLine(
  L l,
  Locale locale, {
  DateTime? scheduledAt,
  DateTime? expectedAt,
  String? zone,
  String? city,
}) {
  if (expectedAt != null) {
    return l.progressTimeEstimate(
      progressClockTime(l, locale, expectedAt, zone: zone, city: city),
    );
  }
  if (scheduledAt != null) {
    return l.progressTimeScheduled(
      progressClockTime(l, locale, scheduledAt, zone: zone, city: city),
    );
  }
  return '';
}

// ---------------------------------------------------------------------------
// Event lines, shared by the sender's card and the traveler's stepper
// ---------------------------------------------------------------------------

/// The event lines of one leg, for that leg's two stops.
///
/// [now] is the server's clock when the payload carries one, so "due" is never
/// decided by the phone alone. A never-reported step is muted: it is history,
/// not a problem. [byYou] is the traveler reading their own trip: "Confirmed
/// by you", not "by the traveler".
List<RouteStopNote> trackingEventNotes(
  L l,
  Locale locale,
  Iterable<TrackingEvent> events, {
  required TransportMode mode,
  required DateTime now,
  required bool byYou,
  String? originTimeZone,
  String? destinationTimeZone,
}) => [
  for (final event in events)
    ?_eventNote(
      l,
      locale,
      event,
      mode: mode,
      now: now,
      byYou: byYou,
      originTimeZone: originTimeZone,
      destinationTimeZone: destinationTimeZone,
    ),
];

RouteStopNote? _eventNote(
  L l,
  Locale locale,
  TrackingEvent event, {
  required TransportMode mode,
  required DateTime now,
  required bool byYou,
  String? originTimeZone,
  String? destinationTimeZone,
}) {
  final step = progressStepLabel(l, mode, event.kind);
  final zone = event.kind == ProgressKind.arrived
      ? destinationTimeZone
      : originTimeZone;
  String at(DateTime when) => LocaleFormats.dateTime(locale, when, zone: zone);

  final scheduled = event.scheduledAt;
  final expected = event.expectedAt;

  switch (event.state) {
    case ProgressEventState.confirmed:
      final when = event.confirmedAt ?? expected ?? scheduled;
      return RouteStopNote(
        text: when == null ? step : l.progressEventConfirmed(step, at(when)),
        secondary: byYou
            ? l.progressEventConfirmedByYou
            : l.progressEventConfirmedBy,
        tone: StatusTone.good,
        icon: Icons.check_circle_outline_rounded,
      );
    case ProgressEventState.notReported:
      return RouteStopNote(
        text: l.progressEventNotReported(step),
        icon: Icons.radio_button_unchecked_rounded,
      );
    case ProgressEventState.pending:
      final due = expected ?? scheduled;
      if (expected != null && expected.isAfter(now)) {
        return RouteStopNote(
          text: l.progressEventEstimate(at(expected)),
          secondary: scheduled == null
              ? null
              : byYou
              ? l.progressEventEstimateNoteYou(at(scheduled))
              : l.progressEventEstimateNote(at(scheduled)),
          tone: StatusTone.action,
          icon: Icons.schedule_rounded,
        );
      }
      if (due != null && !due.isAfter(now)) {
        return RouteStopNote(
          text: l.progressEventDue(at(due)),
          secondary: byYou ? l.progressEventDueNoteYou : l.progressEventDueNote,
          tone: StatusTone.action,
          icon: Icons.hourglass_top_rounded,
        );
      }
      if (scheduled != null) {
        return RouteStopNote(
          text: l.progressEventScheduled(at(scheduled)),
          icon: Icons.schedule_rounded,
        );
      }
      return RouteStopNote(text: step, icon: Icons.schedule_rounded);
  }
}

// ---------------------------------------------------------------------------
// Refusals
// ---------------------------------------------------------------------------

/// A refusal in the traveler's terms, or null to fall back to the generic
/// failure copy (a server fault, an expired session).
String? progressFailureMessage(L l, ApiException error) {
  if (error.kind == ApiFailureKind.offline ||
      error.kind == ApiFailureKind.timeout) {
    return l.progressErrorOffline;
  }
  return switch (error.code.raw) {
    'progress_too_early' => l.progressErrorTooEarly,
    'progress_out_of_order' ||
    'progress_kind_not_allowed' => l.progressErrorOutOfOrder,
    'journey_not_reportable' => l.progressErrorNotReportable,
    'progress_retract_window_closed' => l.progressErrorUndoClosed,
    'progress_has_followup' => l.progressErrorHasFollowup,
    'progress_estimate_closed' => l.progressErrorEstimateClosed,
    'progress_estimate_in_past' => l.progressErrorEstimateInPast,
    'progress_estimate_too_late' => l.progressErrorEstimateTooLate,
    'progress_estimate_order' => l.progressErrorEstimateOrder,
    'journey_not_owned' => l.journeyErrorNotOwned,
    _ => null,
  };
}

// ---------------------------------------------------------------------------
// The writes
// ---------------------------------------------------------------------------

/// Makes the report and reconciles what depends on it.
///
/// Returns null on success, otherwise the sentence to show. Never throws for
/// an API failure. The screen decides where the sentence goes (a snackbar on
/// the page, inline inside a sheet).
Future<String?> sendProgress(
  WidgetRef ref,
  BuildContext context, {
  required int journeyId,
  required int legId,
  required ProgressKind kind,
}) => _run(
  ref,
  context,
  journeyId,
  () => ref
      .read(journeyRepositoryProvider)
      .reportProgress(journeyId: journeyId, legId: legId, kind: kind),
);

Future<String?> undoProgress(
  WidgetRef ref,
  BuildContext context, {
  required int journeyId,
  required int progressId,
}) => _run(
  ref,
  context,
  journeyId,
  () => ref
      .read(journeyRepositoryProvider)
      .retractProgress(journeyId: journeyId, progressId: progressId),
);

/// Tells the senders a new expected time. Returns the refusal sentence and
/// its code, or the server's fresh progress view on success.
Future<({String? failure, JourneyProgress? progress, String? code})>
sendEstimate(
  WidgetRef ref,
  BuildContext context, {
  required int journeyId,
  required int legId,
  DateTime? expectedDepartAt,
  DateTime? expectedArriveAt,
}) async {
  try {
    final progress = await ref
        .read(journeyRepositoryProvider)
        .reportEstimate(
          journeyId: journeyId,
          legId: legId,
          expectedDepartAt: expectedDepartAt,
          expectedArriveAt: expectedArriveAt,
        );
    _invalidateProgress(ref, journeyId);
    return (failure: null, progress: progress, code: null);
  } on ApiException catch (error) {
    return (
      failure: context.mounted ? _failure(ref, context, journeyId, error) : '',
      progress: null,
      code: error.code.raw,
    );
  }
}

/// Asks the server to stop reminding about one step for now. Returns the
/// refusal sentence, or the server's fresh progress view on success.
Future<(String?, JourneyProgress?)> snoozeQuestion(
  WidgetRef ref,
  BuildContext context, {
  required int journeyId,
  required int legId,
  required ProgressKind kind,
}) async {
  try {
    final progress = await ref
        .read(journeyRepositoryProvider)
        .snoozeQuestion(journeyId: journeyId, legId: legId, kind: kind);
    _invalidateProgress(ref, journeyId);
    return (null, progress);
  } on ApiException catch (error) {
    return (
      context.mounted ? _failure(ref, context, journeyId, error) : '',
      null,
    );
  }
}

Future<String?> _run(
  WidgetRef ref,
  BuildContext context,
  int journeyId,
  Future<void> Function() write,
) async {
  try {
    await write();
  } on ApiException catch (error) {
    return context.mounted ? _failure(ref, context, journeyId, error) : '';
  }
  _invalidateProgress(ref, journeyId);
  return null;
}

String? _failure(
  WidgetRef ref,
  BuildContext context,
  int journeyId,
  ApiException error,
) {
  final l = L.of(context);
  // A refusal that says the picture is out of date is answered by showing
  // the current picture, not just a sentence.
  if (error.isStale || error.code.raw.startsWith('progress_')) {
    ref.invalidate(journeyProgressProvider(journeyId));
    ref.invalidate(pendingProgressProvider);
  }
  final specific = progressFailureMessage(l, error);
  if (specific != null) return specific;
  // The screen that asked may be gone by now; there is nobody to tell.
  return context.mounted ? describeFailure(context, error).body : '';
}

/// What every progress write refreshes, written once.
void _invalidateProgress(WidgetRef ref, int journeyId) {
  ref
    ..invalidate(journeyProgressProvider(journeyId))
    ..invalidate(myJourneysProvider)
    ..invalidate(pendingProgressProvider)
    ..invalidate(unreadNotificationsProvider)
    ..invalidate(unreadActiveNotificationsProvider);
}
