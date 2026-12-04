/// Trip progress: what a traveler says about each leg of a journey.
///
/// A report is a statement, never a status. "Departed" does not move a deal,
/// release money or open a payout gate; it is shown to the sender as
/// "confirmed by the traveler" and nothing more. Which button is offered, and
/// when, is the server's call (`next_actions` / `current_question`): this file
/// parses those answers and decides nothing about ordering or time.
///
/// Routes (L5A / R3): `GET /api/journeys/<id>/progress`,
/// `POST /api/journeys/<id>/legs/<leg>/progress`,
/// `POST /api/journeys/<id>/legs/<leg>/estimate`,
/// `POST /api/journeys/<id>/legs/<leg>/progress/snooze`,
/// `POST /api/journeys/<id>/progress/<report>/retract` and
/// `GET /api/journeys/progress/pending`.
library;

import 'json.dart';
import 'transport_mode.dart';

enum ProgressKind {
  atPort,
  departed,
  arrived;

  static ProgressKind? parse(Object? raw) => switch (readString(raw)) {
    'at_port' => atPort,
    'departed' => departed,
    'arrived' => arrived,
    _ => null,
  };

  String get wire => switch (this) {
    atPort => 'at_port',
    departed => 'departed',
    arrived => 'arrived',
  };
}

/// What the server says about one step of a leg: confirmed, still waiting, or
/// skipped because a later step was confirmed first (never a problem).
enum ProgressEventState {
  confirmed,
  notReported,
  pending;

  static ProgressEventState? parse(Object? raw) => switch (readString(raw)) {
    'confirmed' => confirmed,
    'not_reported' => notReported,
    'pending' => pending,
    _ => null,
  };
}

/// One step on a leg, as the server publishes it. `expectedAt` is non-null only
/// when the traveler gave an estimate; `scheduledAt` is the planned instant.
class TrackingEvent {
  const TrackingEvent({
    required this.kind,
    required this.state,
    this.scheduledAt,
    this.expectedAt,
    this.confirmedAt,
  });

  static TrackingEvent? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final kind = ProgressKind.parse(json['kind']);
    final state = ProgressEventState.parse(json['state']);
    if (kind == null || state == null) return null;
    return TrackingEvent(
      kind: kind,
      state: state,
      scheduledAt: readDate(json['scheduled_at']),
      expectedAt: readDate(json['expected_at']),
      confirmedAt: readDate(json['confirmed_at']),
    );
  }

  final ProgressKind kind;
  final ProgressEventState state;
  final DateTime? scheduledAt;
  final DateTime? expectedAt;
  final DateTime? confirmedAt;

  bool get isConfirmed => state == ProgressEventState.confirmed;
}

/// One leg of a funded delivery, with the steps the server reports for it.
class TrackingLeg {
  const TrackingLeg({
    required this.legId,
    required this.position,
    required this.mode,
    required this.events,
  });

  factory TrackingLeg.fromJson(Map<String, dynamic> json) => TrackingLeg(
    legId: readInt(json['leg_id']) ?? 0,
    position: readInt(json['position']) ?? 0,
    mode: TransportMode.parse(json['mode']),
    events: readObjectList(
      json['events'],
    ).map(TrackingEvent.maybe).nonNulls.toList(growable: false),
  );

  final int legId;
  final int position;
  final TransportMode mode;
  final List<TrackingEvent> events;

  TrackingEvent? event(ProgressKind kind) {
    for (final event in events) {
      if (event.kind == kind) return event;
    }
    return null;
  }
}

/// One report on a leg. A retracted one stays in the list so the history is
/// honest, but it is never shown as a live fact.
class ProgressReport {
  const ProgressReport({
    required this.id,
    required this.kind,
    required this.reportedAt,
    required this.canRetract,
    this.retractedAt,
    this.retractableUntil,
  });

  static ProgressReport? maybe(Map<String, dynamic> json) {
    final id = readInt(json['id']);
    final kind = ProgressKind.parse(json['kind']);
    final reportedAt = readDate(json['reported_at']);
    if (id == null || kind == null || reportedAt == null) return null;
    return ProgressReport(
      id: id,
      kind: kind,
      reportedAt: reportedAt,
      retractedAt: readDate(json['retracted_at']),
      retractableUntil: readDate(json['retractable_until']),
      canRetract: readBool(json['can_retract']),
    );
  }

  final int id;
  final ProgressKind kind;
  final DateTime reportedAt;
  final DateTime? retractedAt;

  /// The end of the undo window. Display only: the server refuses a late
  /// retraction whatever this says.
  final DateTime? retractableUntil;

  /// The server's answer, including "a later report depends on this one".
  final bool canRetract;

  bool get isLive => retractedAt == null;
}

/// A button the server offers for a leg.
class ProgressAction {
  const ProgressAction({
    required this.kind,
    required this.canReportNow,
    this.availableAt,
  });

  static ProgressAction? maybe(Map<String, dynamic> json) {
    final kind = ProgressKind.parse(json['kind']);
    if (kind == null) return null;
    return ProgressAction(
      kind: kind,
      availableAt: readDate(json['available_at']),
      canReportNow: readBool(json['can_report_now']),
    );
  }

  final ProgressKind kind;

  /// When the report opens (24 hours before the planned time).
  final DateTime? availableAt;
  final bool canReportNow;
}

class LegProgress {
  const LegProgress({
    required this.legId,
    required this.position,
    required this.mode,
    required this.originName,
    required this.destinationName,
    required this.reports,
    required this.nextActions,
    required this.events,
    this.originTimeZone,
    this.destinationTimeZone,
    this.expectedDepartAt,
    this.expectedArriveAt,
    this.canEstimateDeparture = false,
    this.canEstimateArrival = false,
  });

  factory LegProgress.fromJson(Map<String, dynamic> json) => LegProgress(
    legId: readInt(json['leg_id']) ?? 0,
    position: readInt(json['position']) ?? 0,
    mode: TransportMode.parse(json['mode']),
    originName: readText(json['origin_name']),
    destinationName: readText(json['destination_name']),
    originTimeZone: readString(json['origin_time_zone']),
    destinationTimeZone: readString(json['destination_time_zone']),
    expectedDepartAt: readDate(json['expected_depart_at']),
    expectedArriveAt: readDate(json['expected_arrive_at']),
    canEstimateDeparture: readBool(json['can_estimate_departure']),
    canEstimateArrival: readBool(json['can_estimate_arrival']),
    reports: readObjectList(
      json['reports'],
    ).map(ProgressReport.maybe).nonNulls.toList(growable: false),
    nextActions: readObjectList(
      json['next_actions'],
    ).map(ProgressAction.maybe).nonNulls.toList(growable: false),
    events: readObjectList(
      json['events'],
    ).map(TrackingEvent.maybe).nonNulls.toList(growable: false),
  );

  final int legId;
  final int position;
  final TransportMode mode;
  final String originName;
  final String destinationName;

  /// IANA zones of the two stops; null falls back to the phone's clock.
  final String? originTimeZone;
  final String? destinationTimeZone;

  /// The traveler's own estimates, when they gave one.
  final DateTime? expectedDepartAt;
  final DateTime? expectedArriveAt;

  /// The server's answer to "may this step's time be changed now?".
  final bool canEstimateDeparture;
  final bool canEstimateArrival;

  final List<ProgressReport> reports;
  final List<ProgressAction> nextActions;
  final List<TrackingEvent> events;

  Iterable<ProgressReport> get liveReports => reports.where((r) => r.isLive);

  ProgressReport? liveReport(ProgressKind kind) {
    for (final report in liveReports) {
      if (report.kind == kind) return report;
    }
    return null;
  }

  TrackingEvent? event(ProgressKind kind) {
    for (final event in events) {
      if (event.kind == kind) return event;
    }
    return null;
  }

  /// Whether the leg has left: a confirmed departure, or a live report on a
  /// server that does not publish events yet.
  bool get hasDeparted =>
      (event(ProgressKind.departed)?.isConfirmed ?? false) ||
      liveReport(ProgressKind.departed) != null;

  /// The planned departure instant, from the step itself.
  DateTime? get scheduledDepartAt => event(ProgressKind.departed)?.scheduledAt;

  DateTime? get scheduledArriveAt => event(ProgressKind.arrived)?.scheduledAt;

  /// The single action to put in front of the traveler: the first one the
  /// server offers, in the order it lists them (port, departed, arrived).
  ProgressAction? get primaryAction =>
      nextActions.isEmpty ? null : nextActions.first;

  bool get isFinished => liveReport(ProgressKind.arrived) != null;
}

/// The one question the traveler should answer now, as the progress view
/// names it. A question the traveler snoozed keeps `snoozedUntil`.
class CurrentProgressQuestion {
  const CurrentProgressQuestion({
    required this.legId,
    required this.kind,
    required this.mode,
    this.expectedAt,
    this.snoozedUntil,
  });

  static CurrentProgressQuestion? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final legId = readInt(json['leg_id']);
    final kind = ProgressKind.parse(json['kind']);
    if (legId == null || kind == null) return null;
    return CurrentProgressQuestion(
      legId: legId,
      kind: kind,
      mode: TransportMode.parse(json['mode']),
      expectedAt: readDate(json['expected_at']),
      snoozedUntil: readDate(json['snoozed_until']),
    );
  }

  final int legId;
  final ProgressKind kind;
  final TransportMode mode;
  final DateTime? expectedAt;
  final DateTime? snoozedUntil;

  bool get isSnoozed => snoozedUntil != null;
}

class JourneyProgress {
  const JourneyProgress({
    required this.journeyId,
    required this.legs,
    this.currentQuestion,
    this.serverTime,
  });

  factory JourneyProgress.fromJson(Map<String, dynamic> json) =>
      JourneyProgress(
        journeyId: readInt(json['journey_id']) ?? 0,
        currentQuestion: CurrentProgressQuestion.maybe(
          json['current_question'],
        ),
        serverTime: readDate(json['server_time']),
        legs:
            readObjectList(
                json['legs'],
              ).map(LegProgress.fromJson).toList(growable: false)
              ..sort((a, b) => a.position.compareTo(b.position)),
      );

  final int journeyId;
  final List<LegProgress> legs;

  /// The one question to ask now; null when nothing is due.
  final CurrentProgressQuestion? currentQuestion;

  /// The server's clock, for "is this due yet". Null falls back to the phone.
  final DateTime? serverTime;
}

/// A question that is due now: "did you depart from {place}?".
class PendingProgressQuestion {
  const PendingProgressQuestion({
    required this.journeyId,
    required this.legId,
    required this.kind,
    required this.mode,
    required this.placeName,
    this.timeZone,
    this.plannedAt,
    this.expectedAt,
  });

  static PendingProgressQuestion? maybe(Map<String, dynamic> json) {
    final journeyId = readInt(json['journey_id']);
    final legId = readInt(json['leg_id']);
    final kind = ProgressKind.parse(json['kind']);
    if (journeyId == null || legId == null || kind == null) return null;
    return PendingProgressQuestion(
      journeyId: journeyId,
      legId: legId,
      kind: kind,
      mode: TransportMode.parse(json['mode']),
      placeName: readText(json['place_name']),
      timeZone: readString(json['time_zone']),
      plannedAt: readDate(json['planned_at']),
      expectedAt: readDate(json['expected_at']),
    );
  }

  final int journeyId;
  final int legId;
  final ProgressKind kind;
  final TransportMode mode;
  final String placeName;

  /// The IANA zone of [placeName], so the time reads on that city's clock.
  final String? timeZone;
  final DateTime? plannedAt;
  final DateTime? expectedAt;
}
