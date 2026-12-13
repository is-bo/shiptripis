/// The inside of a trip's detail sheet: its itinerary, its traveler and its
/// spare capacity.
///
/// Two sheets show a trip — a listing from Browse or Home, and a matching
/// result from Find Travelers — and both are the same trip. The itinerary is
/// therefore one widget, drawn as a vertical line of stops with the times
/// read on each stop's own clock, so an arrival in Algiers is not shown as
/// though it happened in Paris.
library;

import 'package:flutter/material.dart';

import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/find_travelers.dart' show TravelerRating;
import '../../domain/person_photo.dart';
import '../../l10n/app_localizations.dart';
import '../discovery/discovery_widgets.dart' show countryName;
import '../reviews/review_widgets.dart';
import 'formatters.dart';
import 'status_copy.dart';
import 'traveler_candidate_card.dart';

/// One city on a trip, and what a clock there reads.
class ItineraryStop {
  const ItineraryStop({
    required this.label,
    this.countryCode,
    this.airportIata,
    this.timeZone,
  });

  final String label;
  final String? countryCode;
  final String? airportIata;

  /// The city's IANA zone; null falls back to the phone's own clock.
  final String? timeZone;
}

/// The travel between two stops. N legs join N+1 stops.
class ItineraryLeg {
  const ItineraryLeg({required this.mode, this.departAt, this.arriveAt});

  final TransportMode mode;
  final DateTime? departAt;
  final DateTime? arriveAt;
}

/// A stop's time as one line, with the pieces the rendering needs.
typedef _TimeEntry = ({String text, String time, IconData icon, DateTime at});

/// The vertical itinerary: a dot per stop, a mode pill per leg, the times and
/// dates on each city's clock.
class ItineraryTimeline extends StatelessWidget {
  const ItineraryTimeline({
    required this.stops,
    required this.legs,
    this.continuesBefore = false,
    this.continuesAfter = false,
    this.parcelPart,
    super.key,
  });

  final List<ItineraryStop> stops;
  final List<ItineraryLeg> legs;

  /// The trip starts before the first drawn stop, or carries on after the
  /// last one. Says that it continues, not where.
  final bool continuesBefore;
  final bool continuesAfter;

  /// The stops the sender's parcel rides, when that is only part of the drawn
  /// trip. Null when nothing is highlighted.
  final ({int first, int last})? parcelPart;

  static const double _railWidth = 24;
  static const double _dotSize = 12;
  static const double _dotTop = 7;

  @override
  Widget build(BuildContext context) {
    if (stops.isEmpty) return const SizedBox.shrink();

    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final zones = {
      for (final stop in stops)
        if (stop.timeZone != null && stop.timeZone!.isNotEmpty) stop.timeZone!,
    };
    final instants = [
      for (final leg in legs) ...[
        if (leg.departAt != null) leg.departAt!,
        if (leg.arriveAt != null) leg.arriveAt!,
      ],
    ];
    final showsLocalTimes =
        zones.length > 1 ||
        stops.any(
          (stop) => instants.any(
            (time) => PlaceClock.differsFromDevice(stop.timeZone, time),
          ),
        );

    // The last local date printed, so a date line appears only where the day
    // changes and every time still says which day it belongs to.
    DateTime? lastDate;

    DateTime wallOf(ItineraryStop stop, DateTime at) =>
        PlaceClock.wall(stop.timeZone, at);

    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;

    Widget dateLine(ItineraryStop stop, DateTime at) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.calendar_today_outlined,
          size: AppIconSize.small,
          color: c.textTertiary,
        ),
        const SizedBox(width: AppSpace.xs),
        Flexible(
          child: Text(
            LocaleFormats.weekdayDayMonth(locale, at, zone: stop.timeZone),
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ),
      ],
    );

    Widget timeLine(_TimeEntry entry) {
      final style = text.bodyMedium?.copyWith(color: c.textSecondary);
      final at = entry.text.indexOf(entry.time);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(entry.icon, size: AppIconSize.small, color: c.textTertiary),
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Text.rich(
              at < 0
                  ? TextSpan(text: entry.text)
                  : TextSpan(
                      children: [
                        TextSpan(text: entry.text.substring(0, at)),
                        TextSpan(
                          text: entry.time,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        TextSpan(
                          text: entry.text.substring(at + entry.time.length),
                        ),
                      ],
                    ),
              style: style,
            ),
          ),
        ],
      );
    }

    // A stop's times, with a date line wherever the local day changes. Entries
    // on one local day share a Wrap, so an arrival and a departure fit on one
    // line but still wrap on a narrow screen.
    List<Widget> timeSection(ItineraryStop stop, List<_TimeEntry> entries) {
      if (entries.isEmpty) return const [];
      final walls = [for (final entry in entries) wallOf(stop, entry.at)];
      final widgets = <Widget>[];
      if (lastDate == null || !sameDay(lastDate!, walls.first)) {
        widgets.add(dateLine(stop, entries.first.at));
      }
      lastDate = walls.first;
      var start = 0;
      for (var i = 1; i <= entries.length; i++) {
        if (i == entries.length || !sameDay(walls[start], walls[i])) {
          final run = entries.sublist(start, i);
          widgets.add(
            run.length == 1
                ? timeLine(run.single)
                : Wrap(
                    spacing: AppSpace.md,
                    runSpacing: AppSpace.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [for (final entry in run) timeLine(entry)],
                  ),
          );
          if (i < entries.length) {
            widgets.add(dateLine(stop, entries[i].at));
            lastDate = walls[i];
            start = i;
          }
        }
      }
      return widgets;
    }

    Widget transferPill(Duration duration) => Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: AppRadius.rPill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: AppIconSize.small,
            color: c.textPrimary,
          ),
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Text(
              l.itineraryTransferTime(formatDuration(context, duration)),
              style: text.labelSmall?.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    Widget parcelPill(String label) => Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: c.brandSoft,
        borderRadius: AppRadius.rPill,
      ),
      child: Text(
        label,
        style: text.labelSmall?.copyWith(
          color: c.brandStrong,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    // A line is faded where the parcel is not aboard.
    Color legLineColor(int index) {
      if (parcelPart == null) return c.brandInk;
      return index >= parcelPart!.first && index < parcelPart!.last
          ? c.brandInk
          : c.hairlineStrong;
    }

    Widget railLine(Color color) =>
        Container(width: 2, height: double.infinity, color: color);

    Widget legPill(int index) {
      final leg = legs[index];
      final muted =
          parcelPart != null &&
          (index < parcelPart!.first || index >= parcelPart!.last);
      final details = [
        transportModeLabel(context, leg.mode),
        if (leg.departAt != null &&
            leg.arriveAt != null &&
            leg.arriveAt!.isAfter(leg.departAt!))
          formatDuration(context, leg.arriveAt!.difference(leg.departAt!)),
      ];
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.sm,
        ),
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: AppRadius.rMd,
        ),
        child: Row(
          children: [
            Icon(
              leg.mode.icon,
              size: AppIconSize.small,
              color: muted
                  ? c.textTertiary
                  : modeAccentColor(context, leg.mode),
            ),
            const SizedBox(width: AppSpace.sm),
            Flexible(
              child: Text(
                details.join(' · '),
                style: text.bodySmall?.copyWith(
                  color: muted ? c.textTertiary : c.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget stopRow(int index) {
      final stop = stops[index];
      final isFirst = index == 0;
      final isLast = index == stops.length - 1;
      final hasLineAbove = index > 0 || continuesBefore;
      final hasLineBelow = index < stops.length - 1 || continuesAfter;

      final countryCode = stop.countryCode;
      final showCountry =
          countryCode != null &&
          (isFirst || stops[index - 1].countryCode != countryCode) &&
          countryName(l, countryCode) != countryCode;

      final entries = <_TimeEntry>[];
      DateTime? arrival;
      DateTime? departure;
      if (isFirst) {
        departure = legs.isNotEmpty ? legs.first.departAt : null;
        if (departure != null) {
          final time = LocaleFormats.time(
            locale,
            departure,
            zone: stop.timeZone,
          );
          entries.add((
            text: l.itineraryDepartureAt(time),
            time: time,
            icon: Icons.logout_rounded,
            at: departure,
          ));
        }
      } else if (isLast) {
        arrival = legs.length > index - 1 ? legs[index - 1].arriveAt : null;
        if (arrival != null) {
          final time = LocaleFormats.time(locale, arrival, zone: stop.timeZone);
          entries.add((
            text: continuesAfter
                ? l.itineraryArrivalAt(time)
                : l.itineraryFinalArrivalAt(time),
            time: time,
            icon: Icons.flag_outlined,
            at: arrival,
          ));
        }
      } else {
        arrival = legs.length > index - 1 ? legs[index - 1].arriveAt : null;
        departure = legs.length > index ? legs[index].departAt : null;
        if (arrival != null) {
          final time = LocaleFormats.time(locale, arrival, zone: stop.timeZone);
          entries.add((
            text: l.itineraryArrivalAt(time),
            time: time,
            icon: Icons.login_rounded,
            at: arrival,
          ));
        }
        if (departure != null) {
          final time = LocaleFormats.time(
            locale,
            departure,
            zone: stop.timeZone,
          );
          entries.add((
            text: l.itineraryDepartureAt(time),
            time: time,
            icon: Icons.logout_rounded,
            at: departure,
          ));
        }
      }

      final content = <Widget>[
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: stop.label),
              if (showCountry)
                TextSpan(
                  // Arabic writes its own comma.
                  text:
                      '${locale.languageCode == 'ar' ? '، ' : ', '}'
                      '${countryName(l, countryCode)}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              if (stop.airportIata != null && stop.airportIata!.isNotEmpty)
                TextSpan(
                  text: ' · ${stop.airportIata}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: c.textTertiary,
                    fontWeight: FontWeight.w400,
                  ),
                ),
            ],
          ),
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ];

      final times = timeSection(stop, entries);
      if (times.isNotEmpty) {
        content.add(const SizedBox(height: AppSpace.xs));
        content.addAll([
          for (final widget in times)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: widget,
            ),
        ]);
      }

      if (!isFirst &&
          !isLast &&
          arrival != null &&
          departure != null &&
          departure.isAfter(arrival)) {
        content.add(
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: transferPill(departure.difference(arrival)),
          ),
        );
      }

      if (parcelPart != null) {
        if (index == parcelPart!.first) {
          content.add(
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: parcelPill(l.itineraryParcelPickup),
            ),
          );
        }
        if (index == parcelPart!.last) {
          content.add(
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: parcelPill(l.itineraryParcelDropoff),
            ),
          );
        }
      }

      if (index < legs.length && index < stops.length - 1) {
        content.add(
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpace.sm,
              bottom: AppSpace.lg,
            ),
            child: legPill(index),
          ),
        );
      }

      return MergeSemantics(
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _railWidth,
                child: Column(
                  children: [
                    SizedBox(
                      height: _dotTop,
                      child: hasLineAbove
                          ? Center(
                              child: railLine(
                                index > 0
                                    ? legLineColor(index - 1)
                                    : c.hairlineStrong,
                              ),
                            )
                          : null,
                    ),
                    Container(
                      width: _dotSize,
                      height: _dotSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isFirst || isLast ? c.accent : c.surface,
                        border: Border.all(color: c.brandInk, width: 2),
                      ),
                    ),
                    Expanded(
                      child: hasLineBelow
                          ? Center(
                              child: railLine(
                                index < legs.length
                                    ? legLineColor(index)
                                    : c.hairlineStrong,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: content,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final faded = text.bodySmall?.copyWith(color: c.textTertiary);
    final children = <Widget>[
      if (showsLocalTimes)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Icon(
                  Icons.schedule_rounded,
                  size: AppIconSize.small,
                  color: c.textTertiary,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: Text(l.itineraryLocalTimes, style: faded)),
            ],
          ),
        ),
      if (continuesBefore)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _railWidth,
              child: Column(
                children: [
                  Text('…', style: faded),
                  const SizedBox(height: AppSpace.xs),
                  Center(
                    child: Container(
                      width: 2,
                      height: 8,
                      color: c.hairlineStrong,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(child: Text(l.itineraryStartsEarlier, style: faded)),
          ],
        ),
      for (var i = 0; i < stops.length; i++) stopRow(i),
      if (continuesAfter)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _railWidth,
              child: Column(
                children: [
                  Center(
                    child: Container(
                      width: 2,
                      height: _dotTop,
                      color: c.hairlineStrong,
                    ),
                  ),
                  Text('…', style: faded),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: _dotTop),
                child: Text(l.itineraryContinuesAfter, style: faded),
              ),
            ),
          ],
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

/// The traveler of a trip, compact: who they are, whether their identity is
/// verified, their rating and their completed deliveries.
class TravelerPanel extends StatelessWidget {
  const TravelerPanel({
    required this.name,
    required this.verified,
    required this.rating,
    required this.completedDeliveries,
    required this.onReviews,
    this.photo,
    super.key,
  });

  final String name;
  final bool verified;
  final TravelerRating rating;
  final int completedDeliveries;
  final VoidCallback onReviews;

  /// Null when they have none, and when Wassla removed it.
  final PersonPhoto? photo;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.rMd,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppAvatar(
            initials: travelerInitial(name),
            name: name,
            photo: photo,
            size: 44,
            isVerified: verified,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpace.xs),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpace.xs,
                  runSpacing: AppSpace.xs,
                  children: [
                    if (verified)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.sm,
                          vertical: AppSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          color: c.successSoft,
                          borderRadius: AppRadius.rPill,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              size: AppIconSize.small,
                              color: c.onSuccessSoft,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                l.findTravelersIdentityVerified,
                                style: text.labelSmall?.copyWith(
                                  color: c.onSuccessSoft,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (rating.hasScore)
                      ReviewsLink(rating: rating, onTap: onReviews)
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.sm,
                          vertical: AppSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          color: c.brandSoft,
                          borderRadius: AppRadius.rPill,
                        ),
                        child: Text(
                          l.findTravelersNewTraveller,
                          style: text.labelSmall?.copyWith(
                            color: c.brandStrong,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (completedDeliveries > 0)
                      Text(
                        l.findTravelersDeliveries(completedDeliveries),
                        style: text.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What the traveler still has room for, and what they charge.
class CapacityPanel extends StatelessWidget {
  const CapacityPanel({required this.value, this.second, super.key});

  /// The space left, already formatted. Empty when the server sent none.
  final String value;

  /// The price line, when the traveler listed one.
  final String? second;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final second = this.second;
    if (value.isEmpty && (second == null || second.isEmpty)) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.rMd,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: c.brandSoft,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.luggage_outlined,
              size: AppIconSize.medium,
              color: c.brandStrong,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.tripSpace,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (value.isNotEmpty)
                  Text(
                    value,
                    style: text.bodyMedium?.copyWith(color: c.textPrimary),
                  ),
                if (second != null && second.isNotEmpty)
                  Text(
                    second,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
