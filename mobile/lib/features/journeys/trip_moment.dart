/// Where a trip stands for the traveler right now, and the one thing that
/// needs them.
///
/// It only reads: the server names the question to ask and the steps it will
/// accept (`progress.dart`), and each delivery's next step comes from the
/// shared reading in `next_step.dart`. The trip page and the tall card of My
/// trips both read this, so they say the same thing.
library;

import 'package:flutter/material.dart';

import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/journey.dart';
import '../../domain/progress.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart';
import '../common/status_copy.dart';

/// One parcel this trip carries, with what it means to the traveler.
typedef CarriedParcel = ({Deal deal, DealNextStep step});

enum TripStage {
  /// Not published yet.
  draft,

  /// Published, and nothing for the traveler to do.
  quiet,

  /// Parcels are ready to be taken from their senders.
  collecting,

  /// The server asks whether the leg has left.
  leaving,

  /// Between the departure and the arrival of a leg.
  moving,

  /// The server asks whether the leg has arrived.
  arriving,

  /// Parcels are to be handed to their recipients here.
  giving,

  /// Every parcel was delivered.
  delivered,

  /// Completed, cancelled or expired.
  finished,
}

/// The progress step a button answers: the question the server asks now,
/// otherwise the first step it accepts now, otherwise the first it will accept
/// later, with when.
typedef ProgressStep = ({
  LegProgress leg,
  ProgressKind kind,
  bool canReport,
  DateTime? availableAt,
  CurrentProgressQuestion? question,
});

/// The leg under way: the first that has not arrived.
LegProgress? currentLeg(JourneyProgress progress) =>
    progress.legs.where((leg) => !leg.isFinished).firstOrNull;

ProgressStep? nextProgressStep(JourneyProgress progress) {
  final question = progress.currentQuestion;
  if (question != null) {
    final leg = progress.legs
        .where((leg) => leg.legId == question.legId)
        .firstOrNull;
    if (leg != null) {
      return (
        leg: leg,
        kind: question.kind,
        canReport: true,
        availableAt: null,
        question: question,
      );
    }
  }
  final current = currentLeg(progress);
  if (current == null) return null;
  final action =
      current.nextActions.where((a) => a.canReportNow).firstOrNull ??
      current.primaryAction;
  if (action == null) return null;
  return (
    leg: current,
    kind: action.kind,
    canReport: action.canReportNow,
    availableAt: action.availableAt,
    question: null,
  );
}

/// The leg whose expected time may be changed now: its departure before it
/// leaves, its arrival after. Null while the server allows neither.
LegProgress? delayableLeg(JourneyProgress progress) {
  final leg = currentLeg(progress);
  if (leg == null) return null;
  final allowed = leg.hasDeparted
      ? leg.canEstimateArrival
      : leg.canEstimateDeparture;
  return allowed ? leg : null;
}

/// The most recent update that can still be taken back, whichever leg it was
/// on.
({LegProgress leg, ProgressReport report})? undoableReport(
  JourneyProgress progress,
) {
  ({LegProgress leg, ProgressReport report})? latest;
  for (final leg in progress.legs) {
    for (final report in leg.liveReports) {
      if (report.canRetract &&
          (latest == null ||
              report.reportedAt.isAfter(latest.report.reportedAt))) {
        latest = (leg: leg, report: report);
      }
    }
  }
  return latest;
}

/// Whether [leg] is finished per [progress], else the row's [Journey.lastProgress].
bool _legFinished(JourneyLeg leg, Journey journey, JourneyProgress? progress) {
  final view = progress?.legs;
  if (view != null && view.isNotEmpty) {
    return view.any((item) => item.legId == leg.id && item.isFinished);
  }
  final last = progress == null ? journey.lastProgress : null;
  return last != null &&
      (last.kind == ProgressKind.arrived
          ? leg.position <= last.position
          : leg.position < last.position);
}

bool _allLegsFinished(Journey journey, JourneyProgress? progress) {
  final view = progress?.legs;
  if (view != null && view.isNotEmpty) return view.every((l) => l.isFinished);
  return journey.legs.isNotEmpty &&
      journey.legs.every((l) => _legFinished(l, journey, progress));
}

@immutable
class TripMoment {
  const TripMoment._({
    required this.journey,
    required this.stage,
    required this.parcels,
    required this.now,
    this.progress,
    this.step,
  });

  factory TripMoment.read({
    required Journey journey,
    required List<CarriedParcel> parcels,
    required DateTime now,
    JourneyProgress? progress,
  }) {
    final step = progress == null ? null : nextProgressStep(progress);
    final legs = progress?.legs ?? const <LegProgress>[];
    final last = progress == null ? journey.lastProgress : null;
    bool finished(JourneyLeg leg) => _legFinished(leg, journey, progress);
    final arrived = _allLegsFinished(journey, progress);
    final reached = {
      for (final leg in legs)
        if (leg.isFinished) leg.destinationName.trim().toLowerCase(),
      if (legs.isEmpty)
        for (final leg in journey.legs)
          if (finished(leg)) legCity(leg, origin: false).trim().toLowerCase(),
    };
    final listMoving =
        last?.kind == ProgressKind.departed &&
        journey.legs.where((l) => !finished(l)).firstOrNull?.id == last!.legId;
    // Without a progress view nothing says where the traveler is, so a parcel
    // whose code can be entered is the best answer there is.
    bool here(CarriedParcel parcel) =>
        arrived ||
        (legs.isEmpty && last == null) ||
        reached.contains(parcel.deal.deliveryCity?.trim().toLowerCase());

    TripStage stage() {
      if (journey.status.isEditable) return TripStage.draft;
      if (journey.status.isFinished) return TripStage.finished;
      if (step?.question case final question?) {
        return question.kind == ProgressKind.arrived
            ? TripStage.arriving
            : TripStage.leaving;
      }
      if ((progress != null && (currentLeg(progress)?.hasDeparted ?? false)) ||
          listMoving) {
        return TripStage.moving;
      }
      final care = parcels.where(
        (p) => p.step.stage == DeliveryStage.inPossession,
      );
      final collect = parcels.where(
        (p) => p.step.stage == DeliveryStage.toCollect,
      );
      if (collect.isNotEmpty && !arrived) return TripStage.collecting;
      if (care.any(
        (p) => here(p) && p.step.action == NextAction.confirmDelivery,
      )) {
        return TripStage.giving;
      }
      if (arrived && care.isNotEmpty) return TripStage.giving;
      if (parcels.isNotEmpty &&
          parcels.every((p) => p.step.stage == DeliveryStage.delivered)) {
        return TripStage.delivered;
      }
      return TripStage.quiet;
    }

    return TripMoment._(
      journey: journey,
      stage: stage(),
      parcels: parcels,
      progress: progress,
      step: step,
      now: now,
    );
  }

  final Journey journey;
  final TripStage stage;

  /// Every parcel of the trip that is not closed.
  final List<CarriedParcel> parcels;
  final JourneyProgress? progress;
  final ProgressStep? step;
  final DateTime now;

  Iterable<CarriedParcel> at(DeliveryStage stage) =>
      parcels.where((parcel) => parcel.step.stage == stage);

  /// The leg the page is about: the one under way, else the first.
  JourneyLeg? get leg {
    final legs = journey.legs;
    if (legs.isEmpty) return null;
    final id = step?.leg.legId;
    if (id != null) {
      return legs.where((leg) => leg.id == id).firstOrNull ?? legs.last;
    }
    return legs
            .where((leg) => !_legFinished(leg, journey, progress))
            .firstOrNull ??
        legs.last;
  }

  LegProgress? get legProgress => progress?.legs
      .where((candidate) => candidate.legId == leg?.id)
      .firstOrNull;

  /// The leg leaves today, on the clock of the city it leaves from.
  bool get isToday {
    final departs = leg?.departAt;
    if (departs == null || journey.status.isFinished) return false;
    final zone = leg?.originPlace?.timeZone;
    return PlaceClock.today(zone, departs) == PlaceClock.today(zone, now);
  }

  /// How far the leg is along its way by the clock; null before it leaves.
  double? get share {
    if (stage != TripStage.moving && stage != TripStage.arriving) {
      return _allLegsFinished(journey, progress) ? 1 : null;
    }
    final departs = legProgress?.expectedDepartAt ?? leg?.departAt;
    final arrives = legProgress?.expectedArriveAt ?? leg?.arriveAt;
    if (departs == null || arrives == null || !arrives.isAfter(departs)) {
      return 0.5;
    }
    return (now.difference(departs).inSeconds /
            arrives.difference(departs).inSeconds)
        .clamp(0.12, 0.92);
  }
}

/// The hours and cities of the leg the trip is on, its new hours when the
/// traveler said it runs late.
class TripMomentTimes extends StatelessWidget {
  const TripMomentTimes(this.moment, {super.key});

  final TripMoment moment;

  @override
  Widget build(BuildContext context) {
    final leg = moment.leg;
    if (leg == null) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context);
    final progress = moment.legProgress;

    TripEnd end({
      required String place,
      required String? country,
      required String? zone,
      required DateTime? planned,
      required DateTime? expected,
    }) {
      String? clock(DateTime? at) =>
          at == null ? null : LocaleFormats.time(locale, at, zone: zone);
      final moved = expected != null && clock(expected) != clock(planned);
      return TripEnd(
        place: place,
        countryCode: country,
        time: clock(expected ?? planned),
        previousTime: moved ? clock(planned) : null,
        late: moved && planned != null && expected.isAfter(planned),
      );
    }

    return TripTimes(
      mode: leg.mode,
      progress: moment.share,
      from: end(
        place: legCity(leg, origin: true),
        country: leg.originPlace?.countryCode,
        zone: leg.originPlace?.timeZone,
        planned: leg.departAt,
        expected: progress?.expectedDepartAt,
      ),
      to: end(
        place: legCity(leg, origin: false),
        country: leg.destinationPlace?.countryCode,
        zone: leg.destinationPlace?.timeZone,
        planned: leg.arriveAt,
        expected: progress?.expectedArriveAt,
      ),
    );
  }
}

/// The city at one end of a leg: an airport reads as the city it serves.
String legCity(JourneyLeg leg, {required bool origin}) {
  final place = origin ? leg.originPlace : leg.destinationPlace;
  final location = origin ? leg.origin : leg.destination;
  final city = place != null && place.isAirport
      ? place.matchingLocalityName?.trim() ?? ''
      : '';
  if (city.isNotEmpty) return city;
  final name = place?.name.trim() ?? location?.coarseLabel.trim() ?? '';
  return name.isEmpty ? '—' : name;
}

/// The yellow word on the trip that needs the traveler today.
class TodayTag extends StatelessWidget {
  const TodayTag({this.label, this.icon, super.key});

  /// "Today" when null.
  final String? label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(
      context,
    ).textTheme.labelMedium?.copyWith(color: c.onAccent);
    return DecoratedBox(
      decoration: BoxDecoration(color: c.accent, borderRadius: AppRadius.rPill),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.xs + 1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: AppIconSize.small, color: c.onAccent),
              const SizedBox(width: AppSpace.xs),
            ],
            Flexible(
              child: Text(label ?? L.of(context).tripToday, style: style),
            ),
          ],
        ),
      ),
    );
  }
}

/// "In the air", "On the road", "At sea": where the traveler is between two
/// cities. Null for a mode this build does not know.
({String label, IconData icon})? movingLabel(L l, TransportMode mode) =>
    switch (mode) {
      TransportMode.flight => (
        label: l.tripInTheAir,
        icon: Icons.flight_rounded,
      ),
      TransportMode.drive => (
        label: l.tripOnTheRoad,
        icon: Icons.directions_car_filled_outlined,
      ),
      TransportMode.sea => (
        label: l.tripAtSea,
        icon: Icons.directions_boat_filled_outlined,
      ),
      TransportMode.unknown => null,
    };

/// The word at the top of the trip page: today, boarding, in the air, paused,
/// or the day it leaves.
class TripMomentTag extends StatelessWidget {
  const TripMomentTag(this.moment, {super.key});

  final TripMoment moment;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final journey = moment.journey;
    Widget pill(String label, StatusTone tone, IconData icon) =>
        StatusPill(label: label, tone: tone, icon: icon, compact: true);
    if (journey.isPaused) {
      return pill(
        l.journeyStatusPaused,
        StatusTone.waiting,
        Icons.pause_circle_outline_rounded,
      );
    }
    if (moment.stage == TripStage.draft || moment.stage == TripStage.finished) {
      final copy = journeyStatusCopy(context, journey.status);
      return pill(copy.label, copy.tone, copy.icon);
    }
    final mode = moment.leg?.mode ?? TransportMode.unknown;
    if (moment.stage == TripStage.leaving && mode == TransportMode.flight) {
      return pill(l.tripBoarding, StatusTone.good, Icons.login_rounded);
    }
    if (moment.stage == TripStage.moving ||
        moment.stage == TripStage.arriving) {
      if (movingLabel(l, mode) case final moving?) {
        return pill(moving.label, StatusTone.good, moving.icon);
      }
    }
    if (moment.isToday) return const TodayTag();
    final departs = moment.leg?.departAt;
    if (departs == null) return const SizedBox.shrink();
    return pill(
      LocaleFormats.dayMonth(
        Localizations.localeOf(context),
        departs,
        zone: moment.leg?.originPlace?.timeZone,
      ),
      StatusTone.neutral,
      Icons.event_outlined,
    );
  }
}
