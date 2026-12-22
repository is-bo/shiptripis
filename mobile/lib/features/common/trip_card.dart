/// The card of one trip in My trips.
///
/// A trip that needs the traveler today is the tall card: the yellow word, the
/// hours, what to do. Any other trip is one quiet line about when and where,
/// with what it carries under it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/time/clock.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/identity.dart';
import '../../design/tokens.dart';
import '../../domain/journey.dart';
import '../../l10n/app_localizations.dart';
import '../journeys/journey_labels.dart';
import '../journeys/trip_moment.dart';
import 'next_step.dart';
import 'status_copy.dart';

/// Whether [journey] is the kind of trip the tall card is for: live, and
/// under way or leaving today.
bool tripIsNow(Journey journey, DateTime now) =>
    journey.status.isLive &&
    !journey.isPaused &&
    journey.legs.isNotEmpty &&
    (journey.status == JourneyStatus.inProgress ||
        TripMoment.read(journey: journey, parcels: const [], now: now).isToday);

class TripCard extends ConsumerWidget {
  const TripCard({
    required this.journey,
    required this.parcels,
    required this.asksCount,
    required this.missing,
    super.key,
  });

  final Journey journey;

  /// What it carries, closed deliveries left out.
  final List<CarriedParcel> parcels;

  /// Senders waiting for this traveler's answer.
  final int asksCount;

  /// What stands between a draft and being published.
  final List<String> missing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final now = ref.read(clockProvider)();
    void open() => context.openJourney(journey.id);

    final tall = tripIsNow(journey, now);
    final progress = tall
        ? ref.watch(journeyProgressProvider(journey.id)).value
        : null;
    final moment = TripMoment.read(
      journey: journey,
      parcels: parcels,
      progress: progress,
      now: progress?.serverTime ?? now,
    );

    final search =
        journey.status.isLive && !journey.isPaused && parcels.isEmpty;
    final foot = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpace.md,
      runSpacing: AppSpace.sm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in missing)
              Text(line, style: text.titleSmall?.copyWith(color: c.attention)),
            if (missing.isEmpty)
              if (_carrying(l) case final line?)
                Text(line, style: text.titleSmall)
              // The parcels of a finished trip are on its own page.
              else if (!journey.status.isFinished)
                Text(
                  l.tripCardEmpty,
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
            if (asksCount > 0)
              Text(
                l.tripCardAsksWaiting(asksCount),
                style: text.bodyMedium?.copyWith(
                  color: c.attention,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        AppButton(
          label: search && asksCount == 0
              ? l.tripCardFindParcels
              : l.actionOpen,
          variant: AppButtonVariant.secondary,
          expand: false,
          onPressed: search && asksCount == 0
              ? () => context.openBrowseRequests(carryJourneyId: journey.id)
              : open,
        ),
      ],
    );

    return TicketCard(
      onTap: open,
      top: tall ? _TallTop(moment) : _QuietTop(moment),
      bottom: foot,
    );
  }

  /// The count that matters first: what to collect, else what is held, else
  /// what is booked. Null when the trip carries nothing.
  String? _carrying(L l) {
    int at(DeliveryStage stage) =>
        parcels.where((parcel) => parcel.step.stage == stage).length;
    if (at(DeliveryStage.toCollect) case final count when count > 0) {
      return l.tripToCollectTitle(count);
    }
    if (at(DeliveryStage.inPossession) case final count when count > 0) {
      return l.tripCardInCare(count);
    }
    return parcels.isEmpty ? null : l.tripCardBooked(parcels.length);
  }
}

class _TallTop extends StatelessWidget {
  const _TallTop(this.moment);

  final TripMoment moment;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final leg = moment.leg!;
    final legs = moment.journey.legs;
    final moving =
        moment.stage == TripStage.moving || moment.stage == TripStage.arriving
        ? movingLabel(l, leg.mode)
        : null;
    final departs = leg.departAt;
    final day = departs == null
        ? null
        : LocaleFormats.dayMonth(
            Localizations.localeOf(context),
            departs,
            zone: leg.originPlace?.timeZone,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppSpace.sm,
          runSpacing: AppSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (moving != null)
                  TodayTag(label: moving.label, icon: moving.icon)
                else if (moment.isToday)
                  const TodayTag(),
                if (day != null) Text(day, style: text.titleSmall),
              ],
            ),
            if (legs.length > 1 || leg.flightNumber.isNotEmpty)
              Text(
                legs.length > 1
                    ? l.tripLegOf(legs.indexOf(leg) + 1, legs.length)
                    : leg.flightNumber,
                style: text.bodySmall?.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        TripMomentTimes(moment),
      ],
    );
  }
}

class _QuietTop extends StatelessWidget {
  const _QuietTop(this.moment);

  final TripMoment moment;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final journey = moment.journey;
    final legs = journey.legs;
    final (first, last) = (legs.firstOrNull, legs.lastOrNull);
    final status = journey.isPaused
        ? StatusCopy(
            label: l.journeyStatusPaused,
            tone: StatusTone.waiting,
            icon: Icons.pause_circle_outline_rounded,
          )
        : journey.status == JourneyStatus.active
        ? null
        : journeyStatusCopy(context, journey.status);
    final modes = {for (final leg in legs) leg.mode};

    String? hours;
    if ((first?.departAt, last?.arriveAt) case (
      final departs?,
      final arrives?,
    )) {
      final from = first!.originPlace?.timeZone;
      final to = last!.destinationPlace?.timeZone;
      final lands = LocaleFormats.dayMonth(locale, arrives, zone: to);
      final leaves = LocaleFormats.time(locale, departs, zone: from);
      hours = lands == LocaleFormats.dayMonth(locale, departs, zone: from)
          ? l.tripHours(leaves, LocaleFormats.time(locale, arrives, zone: to))
          : '$leaves – ${LocaleFormats.dateTime(locale, arrives, zone: to)}';
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.rMd,
          ),
          child: Icon(
            switch (modes.contains(TransportMode.flight)
                ? TransportMode.flight
                : first?.mode) {
              TransportMode.flight => Icons.flight_takeoff_rounded,
              TransportMode.sea => Icons.directions_boat_outlined,
              TransportMode.drive => Icons.directions_car_outlined,
              _ => Icons.route_outlined,
            },
            size: AppIconSize.large,
            color: c.textPrimary,
            semanticLabel: modes
                .map((mode) => transportModeLabel(context, mode))
                .join(', '),
          ),
        ),
        const SizedBox(width: AppSpace.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (journey.firstDeparture case final departs?)
                    Text(
                      LocaleFormats.dayMonth(
                        locale,
                        departs,
                        zone: first?.originPlace?.timeZone,
                      ),
                      style: text.titleSmall,
                    ),
                  if (status != null)
                    StatusPill(
                      label: status.label,
                      tone: status.tone,
                      icon: status.icon,
                      compact: true,
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              TripStops(journey: journey),
              if (hours != null) ...[
                const SizedBox(height: AppSpace.xs),
                Text(
                  hours,
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Every city of a trip in order: the two ends with their flags, or the whole
/// line when it stops on the way.
class TripStops extends StatelessWidget {
  const TripStops({required this.journey, super.key});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final legs = journey.legs;
    if (legs.length < 2) {
      final leg = legs.firstOrNull;
      return RouteSummary(
        from: leg == null
            ? journeyStartLabel(journey)
            : legCity(leg, origin: true),
        to: leg == null
            ? journeyDestinationLabel(journey)
            : legCity(leg, origin: false),
        fromCountry: (leg?.originPlace ?? journey.startPlace)?.countryCode,
        toCountry:
            (leg?.destinationPlace ?? journey.destinationPlace)?.countryCode,
        style: style,
      );
    }
    final cities = [
      legCity(legs.first, origin: true),
      for (final leg in legs) ...[
        legCity(leg, origin: true),
        legCity(leg, origin: false),
      ],
    ];
    return InlineRoute(
      style: style,
      stops: [
        for (final (i, city) in cities.indexed)
          if (i == 0 || city != cities[i - 1]) InlineRouteStop(label: city),
      ],
    );
  }
}
