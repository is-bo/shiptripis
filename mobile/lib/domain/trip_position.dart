/// Where a parcel's trip stands, worked out from times and confirmed steps.
///
/// There is no GPS behind this. A leg has a planned (or newly estimated) start
/// and end, and the traveler confirms each step; the position is the share of
/// the time that has gone by. When a confirmation is due and has not come, the
/// answer is [TripMoment.waitingToLeave] or [TripMoment.waitingToArrive],
/// never a guess that the step happened.
library;

import 'deal.dart';
import 'progress.dart';
import 'transport_mode.dart';

enum TripMoment {
  /// Not left yet, and not due to have left.
  before,

  /// The traveler confirmed boarding; the flight leaves later.
  boarded,

  /// Left, and not due to have arrived.
  moving,

  /// The departure time has passed with no word from the traveler.
  waitingToLeave,

  /// The arrival time has passed with no word from the traveler.
  waitingToArrive,

  /// The traveler confirmed the arrival at the end of the last leg.
  arrived,
}

class TripPosition {
  const TripPosition({
    required this.moment,
    required this.legIndex,
    required this.progress,
    required this.departAt,
    required this.arriveAt,
    this.plannedDepartAt,
    this.plannedArriveAt,
  });

  final TripMoment moment;

  /// The leg this is about, as an index into the route's legs.
  final int legIndex;

  /// 0 at the start of the leg, 1 at its end.
  final double progress;

  /// The latest known times: confirmed, else the traveler's estimate, else
  /// planned.
  final DateTime departAt;
  final DateTime arriveAt;

  /// The planned times when the latest ones are later and not yet confirmed.
  final DateTime? plannedDepartAt;
  final DateTime? plannedArriveAt;

  bool get isLate =>
      (plannedArriveAt != null && moment != TripMoment.arrived) ||
      (plannedDepartAt != null &&
          (moment == TripMoment.before || moment == TripMoment.boarded));
}

/// The current planned or expected time for a step, falling back to the
/// funded route's frozen [planned] time.
DateTime? trackingEventTime(TrackingEvent? event, DateTime? planned) =>
    event?.expectedAt ?? event?.scheduledAt ?? planned;

/// The current departure or arrival time of [leg] from [tracking], falling
/// back to the funded route's frozen time.
DateTime? legTime(
  DealRouteLeg leg,
  List<TrackingLeg> tracking,
  ProgressKind kind,
) => trackingEventTime(
  tracking.where((t) => t.legId == leg.legId).firstOrNull?.event(kind),
  kind == ProgressKind.departed ? leg.departAt : leg.arriveAt,
);

/// The position on [route] at [now], or null when nothing honest can be said:
/// no steps to confirm, a missing time, or a way of traveling this app does
/// not know.
TripPosition? tripPosition(
  DealRoute? route,
  List<TrackingLeg> tracking,
  DateTime now,
) {
  final legs = route?.legs ?? const <DealRouteLeg>[];
  if (legs.isEmpty) return null;
  final byId = {for (final leg in tracking) leg.legId: leg};
  bool passed(DealRouteLeg leg) {
    final arrival = byId[leg.legId]?.event(ProgressKind.arrived);
    return arrival != null && arrival.state != ProgressEventState.pending;
  }

  // The leg being traveled: the first one that has not ended, else the last.
  final open = legs.indexWhere((leg) => !passed(leg));
  final index = open < 0 ? legs.length - 1 : open;
  final leg = legs[index];
  final events = byId[leg.legId];
  final left = events?.event(ProgressKind.departed);
  final arrived = events?.event(ProgressKind.arrived);
  if (leg.mode == TransportMode.unknown || left == null || arrived == null) {
    return null;
  }

  final plannedDepart = left.scheduledAt ?? leg.departAt;
  final plannedArrive = arrived.scheduledAt ?? leg.arriveAt;
  final expectedDepart = trackingEventTime(left, leg.departAt);
  final arriveAt =
      arrived.confirmedAt ?? trackingEventTime(arrived, leg.arriveAt);
  if (expectedDepart == null || arriveAt == null) return null;

  final confirmed = left.confirmedAt;
  // Boarding is confirmed before a plane leaves; a car or a ferry that is
  // confirmed gone has gone.
  final departAt = confirmed == null
      ? expectedDepart
      : leg.mode == TransportMode.flight && confirmed.isBefore(expectedDepart)
      ? expectedDepart
      : confirmed;

  TripPosition at(TripMoment moment, double progress) => TripPosition(
    moment: moment,
    legIndex: index,
    progress: progress,
    departAt: departAt,
    arriveAt: arriveAt,
    plannedDepartAt:
        confirmed == null &&
            plannedDepart != null &&
            expectedDepart.isAfter(plannedDepart)
        ? plannedDepart
        : null,
    plannedArriveAt:
        arrived.confirmedAt == null &&
            plannedArrive != null &&
            arriveAt.isAfter(plannedArrive)
        ? plannedArrive
        : null,
  );

  if (open < 0) return at(TripMoment.arrived, 1);
  if (!now.isBefore(arriveAt)) return at(TripMoment.waitingToArrive, 0.93);
  if (left.state == ProgressEventState.pending) {
    return at(
      now.isBefore(departAt) ? TripMoment.before : TripMoment.waitingToLeave,
      0,
    );
  }
  if (now.isBefore(departAt)) return at(TripMoment.boarded, 0);
  final whole = arriveAt.difference(departAt).inSeconds;
  final gone = now.difference(departAt).inSeconds;
  // Off both stops: only a confirmed step puts the vehicle on one.
  return at(TripMoment.moving, (gone / whole).clamp(0.05, 0.93));
}
