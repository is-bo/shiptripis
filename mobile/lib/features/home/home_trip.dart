/// Home's trip card: the one parcel on its way to its sender's recipient, or
/// the trip its traveler is on, over the edge of the Earth.
///
/// Where the plane stands is worked out from the times and the steps the
/// traveler confirmed, so the words around it never say it is followed or
/// live.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../core/time/clock.dart';
import '../../core/time/place_clock.dart';
import '../../design/components/primitives.dart';
import '../../design/components/trip.dart';
import '../../design/earth.dart';
import '../../design/tokens.dart';
import '../../domain/canonical_place.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/find_travelers.dart' show TravelerRating;
import '../../domain/journey.dart';
import '../../domain/location.dart';
import '../../domain/progress.dart';
import '../../domain/transport_mode.dart';
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/next_step.dart';
import '../journeys/progress_actions.dart';
import '../journeys/progress_widgets.dart';

/// One leg's hours: what the traveler said when they said something, the plan
/// otherwise.
@immutable
class LegHours {
  const LegHours({
    required this.mode,
    this.depart,
    this.arrive,
    this.left,
    this.arrived,
  });

  final TransportMode mode;
  final DateTime? depart;
  final DateTime? arrive;

  /// The traveler said they left. Null when this trip reports no steps.
  final bool? left;

  /// The traveler confirmed the arrival.
  final bool? arrived;

  LegHours reported(Iterable<TrackingEvent> events) {
    TrackingEvent? of(ProgressKind kind) =>
        events.where((event) => event.kind == kind).firstOrNull;
    final left = of(ProgressKind.departed);
    final landed = of(ProgressKind.arrived);
    final said = left?.confirmedAt;
    final planned = trackingEventTime(left, depart);
    // On board is not in the air: the plane still leaves at its hour.
    final onBoard =
        mode == TransportMode.flight &&
        said != null &&
        planned != null &&
        said.isBefore(planned);
    return LegHours(
      mode: mode,
      depart: onBoard ? planned : said ?? planned,
      arrive: trackingEventTime(landed, arrive),
      left: left == null ? null : left.state != ProgressEventState.pending,
      arrived: landed?.isConfirmed ?? false,
    );
  }
}

/// How far a trip is, from its hours: 0 before it leaves, 1 at the end. Each
/// leg counts the same, so a stopover stands still, and so does a leg whose
/// traveler has not said they left. Only a confirmed arrival ends a leg. Null
/// when an hour is missing.
double? tripProgress(List<LegHours> legs, DateTime now) {
  if (legs.isEmpty) return null;
  var done = 0.0;
  for (final leg in legs) {
    if (leg.arrived ?? false) {
      done++;
      continue;
    }
    final depart = leg.depart;
    final arrive = leg.arrive;
    if (depart == null || arrive == null || !arrive.isAfter(depart)) {
      return null;
    }
    final gone = now.difference(depart).inSeconds;
    final whole = arrive.difference(depart).inSeconds;
    if (leg.left == false) break;
    done += (gone / whole).clamp(0, leg.left == null ? 1 : 0.93);
    if (leg.left ?? false) break;
  }
  return done / legs.length;
}

typedef _End = ({String label, String? country, String? zone});

/// The trip as both cards draw it.
@immutable
class _Trip {
  const _Trip({required this.from, required this.to, required this.legs});

  final _End from;
  final _End to;
  final List<LegHours> legs;

  LegHours? get _current =>
      legs.where((leg) => !(leg.arrived ?? false)).firstOrNull;
  TransportMode get mode =>
      (_current ?? legs.lastOrNull)?.mode ?? TransportMode.unknown;
  bool get arrived => legs.isNotEmpty && _current == null;

  /// The hour to leave has passed and the traveler has not said they left.
  bool waitsToLeave(DateTime now) {
    final leg = _current;
    return leg != null &&
        leg.left == false &&
        leg.depart != null &&
        !now.isBefore(leg.depart!);
  }

  DateTime? get depart => legs.firstOrNull?.depart;
  DateTime? get arrive => legs.lastOrNull?.arrive;
  String get lastMode =>
      legs.lastOrNull?.mode == TransportMode.flight ? 'flight' : 'other';
}

/// The hour on the place's clock, with its day when that day is not today
/// there.
({String? day, String time}) _when(
  BuildContext context,
  DateTime at,
  DateTime now,
  String? zone,
) {
  final locale = Localizations.localeOf(context);
  final there = PlaceClock.wall(zone, at);
  final today = PlaceClock.wall(zone, now);
  return (
    day: DateUtils.isSameDay(there, today)
        ? null
        : LocaleFormats.dayMonth(locale, at, zone: zone),
    time: LocaleFormats.time(locale, at, zone: zone),
  );
}

/// The one line that says when: it leaves, it lands, or it should be there.
/// [name] is the traveler's, for their sender; null for the traveler.
String? _whenLine(
  BuildContext context,
  _Trip trip,
  DateTime now,
  String? name,
) {
  final l = L.of(context);
  final who = (name ?? '').trim();
  if (trip.arrived) {
    return who.isEmpty
        ? null
        : placeSentence(l.homeTripThere(who, trip.to.label));
  }
  final depart = trip.depart;
  final arrive = trip.arrive;
  if (depart != null && now.isBefore(depart)) {
    final (:day, :time) = _when(context, depart, now, trip.from.zone);
    if (who.isEmpty) {
      return day == null ? l.homeYouLeave(time) : l.homeYouLeaveOn(day, time);
    }
    return day == null
        ? l.homeTripLeaves(who, time)
        : l.homeTripLeavesOn(who, day, time);
  }
  if (trip.waitsToLeave(now)) {
    return who.isEmpty ? l.wayYouAskLeft : l.wayAskLeft(trip.mode.name, who);
  }
  if (arrive == null) return null;
  final (:day, :time) = _when(context, arrive, now, trip.to.zone);
  if (!now.isBefore(arrive)) return l.homeTripDue(time);
  final mode = trip.lastMode;
  if (who.isEmpty) {
    return day == null
        ? l.homeYouArrive(mode, time)
        : l.homeYouArriveOn(mode, day, time);
  }
  return day == null
      ? l.homeTripArrives(mode, who, time)
      : l.homeTripArrivesOn(mode, who, day, time);
}

/// The card itself: words, the two ends, and the Earth when the hours are
/// known. [loading] keeps the Earth's room while they are being read, so the
/// page below does not move when it comes.
class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.title,
    required this.trip,
    required this.now,
    required this.onTap,
    this.subtitle,
    this.trust,
    this.leading,
    this.loading = false,
    this.name,
  });

  final String title;
  final String? subtitle;
  final ({
    String name,
    TravelerRating? rating,
    int? deliveries,
    bool? verified,
  })?
  trust;
  final Widget? leading;
  final _Trip trip;
  final DateTime now;
  final VoidCallback onTap;
  final bool loading;

  /// What the parcel is called, for a screen reader.
  final String? name;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final progress = tripProgress(trip.legs, now);
    final ends = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: PlaceName(
            label: trip.from.label,
            countryCode: trip.from.country,
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Flexible(
          child: PlaceName(label: trip.to.label, countryCode: trip.to.country),
        ),
      ],
    );
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.lg,
              AppSpace.lg,
              0,
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: AppSpace.md),
                ],
                Expanded(
                  child: Semantics(
                    label: [?name, title, ?subtitle].join('. '),
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleSmall),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: text.bodyMedium?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        if (trust case final t?)
                          PersonTrustLine(
                            name: t.name,
                            rating: t.rating,
                            deliveries: t.deliveries,
                            verified: t.verified,
                            style: text.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (progress == null && !loading)
            Padding(padding: AppSpace.cardPadding, child: ends)
          else ...[
            // Enlarged names need lines of their own above the arc.
            if (large)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.md,
                  AppSpace.lg,
                  0,
                ),
                child: ends,
              ),
            Stack(
              children: [
                if (progress == null)
                  const SizedBox(height: 118)
                else
                  EarthEdge(
                    line: FlightLine(
                      progress: progress,
                      mode: trip.mode,
                      arrived: trip.arrived,
                    ),
                  ),
                if (!large)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.lg,
                      AppSpace.lg,
                      AppSpace.lg,
                      0,
                    ),
                    child: ends,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The sender's parcel
// ---------------------------------------------------------------------------

/// The sender's parcel that a traveler has with them. The summary row carries
/// the route countries, current leg times, photo id and counterparty trust;
/// the detail read stays only for the traveler's confirmed/pending tracking
/// steps.
class HomeParcelTrip extends ConsumerWidget {
  const HomeParcelTrip({required this.deal, required this.alone, super.key});

  final Deal deal;

  /// The only parcel on its way. With others, the card names this one.
  final bool alone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final detail = ref.watch(dealDetailProvider(deal.id));
    final now = ref.watch(clockProvider)();
    final full = detail.value;
    final trip = _tripOfDeal(full ?? deal, fallback: deal);
    final name = dealParcelName(l, deal);
    final counterparty = deal.counterparty ?? full?.counterparty;
    final person = counterparty?.name;
    final line = _whenLine(context, trip, now, person);
    final showTrust =
        person != null &&
        person.isNotEmpty &&
        (counterparty?.identityVerified == true ||
            (counterparty?.rating?.hasScore ?? false) ||
            (counterparty?.completedDeliveries ?? 0) > 0);
    return _TripCard(
      title: alone ? l.homeParcelOnItsWay : l.homeParcelNamedOnItsWay(name),
      subtitle: line ?? (person == null ? null : l.homeCounterparty(person)),
      trust: !showTrust
          ? null
          : (
              name: person,
              rating: counterparty?.rating,
              deliveries: counterparty?.completedDeliveries,
              verified: counterparty?.identityVerified,
            ),
      name: name,
      leading: ParcelThumb(
        category: deal.parcel?.category ?? ItemCategory.unknown,
        requestId: deal.deliveryRequestId,
        mediaId: deal.parcel?.itemPhotoMediaId,
        size: 46,
      ),
      trip: trip,
      now: now,
      loading: detail.isLoading && full == null && (deal.legs?.isEmpty ?? true),
      onTap: () => context.openDeal(deal.id),
    );
  }
}

_Trip _tripOfDeal(Deal deal, {Deal? fallback}) {
  final all = (deal.route?.legs.isNotEmpty ?? false)
      ? deal.route!.legs
      : deal.legs ?? const <DealRouteLeg>[];
  final carried = all.where((leg) => leg.carriesParcel).toList();
  final legs = carried.isEmpty ? all : carried;
  final reported = {for (final leg in deal.tracking) leg.legId: leg.events};
  final (from, to) = dealRouteLabels(deal);
  return _Trip(
    from: (
      label: from ?? '',
      country:
          legs.firstOrNull?.origin?.countryCode ??
          deal.pickupCountryCode ??
          fallback?.pickupCountryCode,
      zone: legs.firstOrNull?.origin?.timeZone,
    ),
    to: (
      label: to ?? '',
      country:
          legs.lastOrNull?.destination?.countryCode ??
          deal.deliveryCountryCode ??
          fallback?.deliveryCountryCode,
      zone: legs.lastOrNull?.destination?.timeZone,
    ),
    legs: [
      for (final leg in legs)
        LegHours(
          mode: leg.mode,
          depart: leg.departAt,
          arrive: leg.arriveAt,
        ).reported(reported[leg.legId] ?? const []),
    ],
  );
}

// ---------------------------------------------------------------------------
// The traveler's trip
// ---------------------------------------------------------------------------

/// Whether [journey] is being made now: a parcel was collected for it, or its
/// hours have begun.
bool isUnderWay(Journey journey, DateTime now) {
  if (journey.status == JourneyStatus.inProgress) return true;
  if (!journey.status.isLive) return false;
  final depart = journey.firstDeparture;
  final arrive = journey.legs.lastOrNull?.arriveAt;
  return depart != null &&
      arrive != null &&
      !now.isBefore(depart) &&
      now.isBefore(arrive);
}

/// The traveler's own trip and the one thing to press next.
class HomeJourneyTrip extends ConsumerWidget {
  const HomeJourneyTrip({
    required this.journey,
    required this.deals,
    required this.question,
    super.key,
  });

  final Journey journey;

  /// The deliveries of this trip that are still going.
  final List<Deal> deals;

  /// The step the server asks about now, when it is about this trip.
  final PendingProgressQuestion? question;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final accountId = ref.watch(
      accountProvider.select((account) => account?.id),
    );
    final now = ref.watch(clockProvider)();
    final progress = ref.watch(journeyProgressProvider(journey.id)).value;
    final trip = _tripOfJourney(journey, progress);
    int at(DeliveryStage stage) => deals
        .where((deal) => dealNextStep(deal, accountId ?? 0).stage == stage)
        .length;
    final toCollect = at(DeliveryStage.toCollect);
    final toGive = at(DeliveryStage.inPossession);
    final under =
        !trip.arrived &&
        !trip.waitsToLeave(now) &&
        trip.depart != null &&
        !now.isBefore(trip.depart!) &&
        trip.arrive != null &&
        now.isBefore(trip.arrive!);
    final city = trip.to.label;
    final step = question == null ? _nextStep(progress) : null;
    final rows = [
      if (toCollect > 0)
        AppRow(
          leading: const Icon(Icons.inventory_2_outlined),
          title: l.homeTripParcelsToCollect(toCollect),
          onTap: () => context.openJourney(journey.id),
        ),
      if (toGive > 0)
        AppRow(
          leading: const Icon(Icons.luggage_outlined),
          title: l.homeParcelsToGive(toGive),
          subtitle: city.isEmpty
              ? null
              : placeSentence(l.homeParcelsToGiveIn(city)),
          onTap: () => context.openJourney(journey.id),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TripCard(
          title: trip.arrived
              ? placeSentence(l.homeYouAreIn(city))
              : under
              ? l.homeYouTravel(
                  trip.mode == TransportMode.flight ? 'flight' : 'other',
                  city,
                )
              : l.homeYourTrip(city),
          subtitle: _whenLine(context, trip, now, null),
          trip: trip,
          now: now,
          onTap: () => context.openJourney(journey.id),
        ),
        if (question != null || step != null || rows.isNotEmpty) ...[
          SectionHeader(title: l.homeWhatsNext),
          if (question != null) ...[
            ProgressQuestionCard(question: question!),
            if (rows.isNotEmpty) const SizedBox(height: AppSpace.md),
          ],
          if (step != null || rows.isNotEmpty)
            AppRowCard(
              children: [
                if (step != null)
                  _PressWhen(
                    key: ValueKey((step.legId, step.kind)),
                    journeyId: journey.id,
                    step: step,
                    senders: toGive,
                  ),
                ...rows,
              ],
            ),
        ],
      ],
    );
  }
}

typedef _Step = ({int legId, TransportMode mode, ProgressKind kind});

/// The first step the server would accept now.
_Step? _nextStep(JourneyProgress? progress) {
  final leg = progress?.legs.where((leg) => !leg.isFinished).firstOrNull;
  final action = leg?.nextActions
      .where((action) => action.canReportNow)
      .firstOrNull;
  if (leg == null || action == null) return null;
  return (legId: leg.legId, mode: leg.mode, kind: action.kind);
}

/// "Press when you land", with the one button that says so.
class _PressWhen extends ConsumerStatefulWidget {
  const _PressWhen({
    required this.journeyId,
    required this.step,
    required this.senders,
    super.key,
  });

  final int journeyId;
  final _Step step;
  final int senders;

  @override
  ConsumerState<_PressWhen> createState() => _PressWhenState();
}

class _PressWhenState extends ConsumerState<_PressWhen> {
  bool _busy = false;
  String? _error;

  Future<void> _press() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await sendProgress(
      ref,
      context,
      journeyId: widget.journeyId,
      legId: widget.step.legId,
      kind: widget.step.kind,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final (legId: _, :mode, :kind) = widget.step;
    final flight = mode == TransportMode.flight;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(switch (kind) {
            ProgressKind.arrived =>
              flight ? l.homePressWhenLanded : l.homePressWhenArrived,
            ProgressKind.departed =>
              flight ? l.homePressWhenBoarded : l.homePressWhenLeft,
            ProgressKind.atPort => l.homePressWhenAtPort,
          }, style: text.titleSmall),
          if (widget.senders > 0)
            Text(
              l.homeWeTellSenders(widget.senders),
              style: text.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          const SizedBox(height: AppSpace.md),
          AppButton(
            label: switch (kind) {
              ProgressKind.arrived =>
                flight ? l.homeIveLanded : l.homeIveArrived,
              ProgressKind.departed => flight ? l.homeImOnBoard : l.homeIveLeft,
              ProgressKind.atPort => l.homeImAtPort,
            },
            icon: switch ((mode, kind)) {
              (TransportMode.flight, ProgressKind.arrived) =>
                Icons.flight_land_rounded,
              (TransportMode.flight, _) => Icons.flight_takeoff_rounded,
              (TransportMode.drive, _) => Icons.directions_car_filled_outlined,
              (TransportMode.sea, _) => Icons.directions_boat_filled_outlined,
              _ => Icons.check_rounded,
            },
            isLoading: _busy,
            onPressed: _press,
          ),
          if (_error case final error?) ...[
            const SizedBox(height: AppSpace.sm),
            HintLine(
              text: error,
              icon: Icons.error_outline_rounded,
              color: c.danger,
            ),
          ],
        ],
      ),
    );
  }
}

_Trip _tripOfJourney(Journey journey, JourneyProgress? progress) {
  final legs = journey.legs;
  final reported = {
    for (final leg in progress?.legs ?? const <LegProgress>[])
      leg.legId: leg.events,
  };
  return _Trip(
    from: _placeEnd(
      journey.startPlace ?? legs.firstOrNull?.originPlace,
      journey.startLocation,
    ),
    to: _placeEnd(
      journey.destinationPlace ?? legs.lastOrNull?.destinationPlace,
      journey.destinationLocation,
    ),
    legs: [
      for (final leg in legs)
        LegHours(
          mode: leg.mode,
          depart: leg.departAt,
          arrive: leg.arriveAt,
        ).reported(reported[leg.id] ?? const []),
    ],
  );
}

_End _placeEnd(CanonicalPlace? place, AppLocation? location) {
  final city = place?.matchingLocalityName ?? '';
  return (
    label: city.isNotEmpty ? city : location?.coarseLabel ?? place?.name ?? '',
    country: place?.countryCode,
    zone: place?.timeZone,
  );
}

/// Where a trip ends, as a row names it.
String journeyDestination(Journey journey) =>
    _placeEnd(journey.destinationPlace, journey.destinationLocation).label;
