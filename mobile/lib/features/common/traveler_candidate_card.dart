/// The traveler row shared by Find Travelers and Home.
library;

import 'package:flutter/material.dart';

import '../../core/format/locale_formats.dart';
import '../../core/money/money.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/find_travelers.dart';
import '../../l10n/app_localizations.dart';
import 'partial_match.dart';
import 'status_copy.dart';

/// The initial shown in a traveler's avatar. A traveler with no name still gets
/// a disc, and a name in any script is cut on a grapheme, never mid-character.
String travelerInitial(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return 'T';
  return trimmed.characters.first.toUpperCase();
}

/// The accent for a transport mode's icon.
Color modeAccentColor(BuildContext context, TransportMode mode) {
  final c = context.colors;
  return switch (mode) {
    TransportMode.flight => c.modeFlight,
    TransportMode.drive => c.modeDrive,
    TransportMode.sea => c.modeSea,
    TransportMode.unknown => c.textTertiary,
  };
}

/// One traveler on Find Travelers, and in Home's "Matches for you".
///
/// A server verdict rendered: route first, person second. The same card on both
/// screens, so a traveler recognised on Home is the row Find Travelers opens
/// onto. ~155dp tall, so three fit under a Home section heading.
class TravelerCandidateCard extends StatelessWidget {
  const TravelerCandidateCard({
    required this.candidate,
    required this.onTap,
    this.travelerReceives,
    super.key,
  });

  final TravelerCandidate candidate;
  final VoidCallback? onTap;

  /// What the traveler receives for this parcel, from the server's request
  /// summary. Null when the screen does not know it.
  final Money? travelerReceives;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    final traveler = candidate.traveler;
    final canView = candidate.can(CandidateAction.viewJourney);
    final partial = !candidate.isDirect;
    final routeFixed =
        partial && parcelUpdateMovesRoute(candidate.parcelUpdate);
    final partialTitle = partial
        ? partialMatchTitle(l, candidate.differences)
        : null;
    final partialLines = partial
        ? partialMatchLines(
            l,
            differences: candidate.differences,
            routeDifference: candidate.routeDifference,
          )
        : const <String>[];

    // The server's capacity explanation, when it gave one. Documents carry no
    // weight, so the reason is absent and the line is simply not shown.
    String? capacity;
    for (final reason in candidate.matchReasons) {
      if (reason.code == 'has_room_for' && reason.weightKg != null) {
        capacity = l.findTravelersHasRoomFor(reason.weightKg!);
        break;
      }
    }

    // Stops for InlineRoute
    final stops = candidate.route.stops
        .map((s) => InlineRouteStop(label: s.label, airportIata: s.airportIata))
        .toList(growable: false);

    // Travel meta: Mode · Date. A departure reads on the clock of where the
    // carrying route starts.
    final modeLabel = _modeSummary(context, candidate);
    final departureZone = candidate.route.stops.isEmpty
        ? null
        : candidate.route.stops.first.timeZone;
    final departureText = candidate.departsAt != null
        ? LocaleFormats.dayMonth(
            locale,
            candidate.departsAt!,
            zone: departureZone,
          )
        : null;
    final travelMeta = departureText != null
        ? '$modeLabel · $departureText'
        : modeLabel;

    // A Traveler with no display name used to be labelled "View trip", which
    // read as a person called View trip. The row keeps its shape without
    // inventing one.
    final displayName = traveler.displayName.trim();
    final hasName = displayName.isNotEmpty;

    // Was `discoveryTravelersTitle`, so a screen reader read "Travelers for
    // this parcel" once per card and never said who or where.
    final routeLabel = candidate.route.stops
        .map((s) => s.label)
        .where((label) => label.isNotEmpty)
        .join(' — ');

    // What the sender already did with this trip for this parcel. One short
    // line, because the row is still first of all a trip.
    final negotiation = candidate.negotiation;
    final negotiationStatus = negotiation == null
        ? null
        : _negotiationStatus(context, negotiation);

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      semanticLabel: [
        if (hasName) displayName,
        if (routeLabel.isNotEmpty) routeLabel,
        travelMeta,
        ?capacity,
        if (negotiationStatus case final status?) status.label,
        if (travelerReceives case final amount?)
          l.discoveryTheyReceive(amount.format(locale)),
        if (partial) ...partialLines.take(1),
        if (routeFixed) l.findTravelersRouteFixedShort,
      ].join(' · '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Row 1 — Traveler: photo, first name, identity, rating.
          Row(
            children: [
              AppAvatar(
                initials: travelerInitial(traveler.displayName),
                name: hasName ? displayName : '',
                photo: traveler.photo,
                size: AppSpace.x3l,
                isVerified: traveler.identityVerified,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasName)
                      Text(
                        displayName,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (traveler.identityVerified)
                      Text(
                        l.findTravelersIdentityVerified,
                        style: text.bodySmall?.copyWith(
                          color: c.success,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              if (traveler.rating.hasScore)
                Semantics(
                  label: '${traveler.rating.average!.toStringAsFixed(1)} stars',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.star_rounded,
                        size: AppIconSize.small,
                        color: c.attention,
                      ),
                      const SizedBox(width: AppSpace.xs),
                      Text(
                        traveler.rating.average!.toStringAsFixed(1),
                        style: text.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ],
                  ),
                )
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
            ],
          ),

          const SizedBox(height: AppSpace.sm),

          // Row 2 — Route and dates.
          InlineRoute(
            stops: stops,
            continuesBefore: candidate.route.continuesBefore,
            continuesAfter: candidate.route.continuesAfter,
          ),
          const SizedBox(height: AppSpace.xs),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                candidate.primaryMode.icon,
                size: AppIconSize.small,
                color: modeAccentColor(context, candidate.primaryMode),
              ),
              const SizedBox(width: AppSpace.xs),
              Flexible(child: Text(travelMeta, style: text.titleMedium)),
            ],
          ),

          // Row 3 — Capacity the server confirmed for this parcel.
          if (capacity != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              capacity,
              style: text.bodySmall?.copyWith(
                color: c.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],

          // Row 4 — What the traveler receives, from the server's request.
          if (travelerReceives case final amount?) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              l.discoveryTheyReceive(amount.format(locale)),
              style: text.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: c.brandInk,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          // Row 5 — One-line compatibility explanation.
          if (!partial)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              child: _RouteFitBadge(routeFit: candidate.routeFit),
            )
          else ...[
            if (partialTitle != null) ...[
              const SizedBox(height: AppSpace.sm),
              StatusPill(
                label: partialTitle,
                tone: StatusTone.waiting,
                icon: Icons.alt_route_rounded,
                compact: true,
              ),
            ],
            PartialMatchNotice(lines: partialLines.take(1).toList()),
            if (routeFixed)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Text(
                  l.findTravelersRouteFixedShort,
                  style: text.bodySmall?.copyWith(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],

          // The sender's own request on this trip, when there is one.
          if (negotiationStatus case final status?) ...[
            const SizedBox(height: AppSpace.sm),
            StatusPill(
              label: status.label,
              tone: status.tone,
              icon: status.icon,
              compact: true,
            ),
          ],

          const SizedBox(height: AppSpace.xs),

          // Row 6 — Deliveries count and the way into the trip.
          Row(
            children: [
              Expanded(
                child: traveler.completedDeliveries > 0
                    ? Text(
                        l.findTravelersDeliveries(traveler.completedDeliveries),
                        style: text.bodySmall?.copyWith(
                          color: c.textTertiary,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              if (canView)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l.findTravelersViewTrip,
                      style: text.labelMedium?.copyWith(
                        color: c.brandInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: AppSpace.xs),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: AppIconSize.small,
                      color: c.brandInk,
                    ),
                  ],
                )
              else
                Text(
                  l.findTravelersViewTrip,
                  style: text.labelMedium?.copyWith(color: c.textTertiary),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _modeSummary(
    BuildContext context,
    TravelerCandidate candidate,
  ) {
    final modes = candidate.route.segments
        .map((s) => s.mode)
        .where((m) => m != TransportMode.unknown)
        .toSet();

    // Every mode the route uses, always in the same order, so two trips that
    // fly and sail read alike.
    final used = [
      for (final mode in const [
        TransportMode.flight,
        TransportMode.sea,
        TransportMode.drive,
      ])
        if (modes.contains(mode)) transportModeLabel(context, mode),
    ];
    return used.length > 1
        ? used.join(' + ')
        : transportModeLabel(context, candidate.primaryMode);
  }
}

/// The one line a row says about an offer already made to this trip.
({String label, StatusTone tone, IconData icon})? _negotiationStatus(
  BuildContext context,
  CandidateNegotiation negotiation,
) {
  final l = L.of(context);
  final amount = negotiation.amount;
  return switch (negotiation.state) {
    NegotiationState.offerSent => (
      label: amount == null
          ? l.offerStatusPending
          : l.findTravelersOfferSent(
              amount.format(Localizations.localeOf(context)),
            ),
      tone: StatusTone.waiting,
      icon: Icons.outbox_rounded,
    ),
    NegotiationState.declined => (
      label: l.offerStatusDeclined,
      tone: StatusTone.neutral,
      icon: Icons.do_not_disturb_on_rounded,
    ),
    NegotiationState.unknown => null,
  };
}

class _RouteFitBadge extends StatelessWidget {
  const _RouteFitBadge({required this.routeFit});

  final RouteFit routeFit;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;

    // A fit the client has never heard of is not a fit it may name. Claiming
    // "Compatible route" for an unknown verdict is the client scoring the match,
    // which is exactly what this screen does not do; the badge degrades away
    // instead and the rest of the card still reads.
    final (String label, StatusTone tone)? classified = switch (routeFit) {
      RouteFit.excellent => (l.findTravelersRouteFitExcellent, StatusTone.good),
      RouteFit.good => (l.findTravelersRouteFitGood, StatusTone.progress),
      RouteFit.compatible => (
        l.findTravelersRouteFitCompatible,
        StatusTone.neutral,
      ),
      RouteFit.unknown => null,
    };
    if (classified == null) return const SizedBox.shrink();
    final (label, tone) = classified;

    final style = StatusStyle.of(context, tone);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.width - 64,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: style.background,
          borderRadius: AppRadius.rPill,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusDot(tone: tone, size: 6),
            const SizedBox(width: AppSpace.xs),
            Flexible(
              child: Text(
                label,
                style: text.labelSmall?.copyWith(
                  color: style.foreground,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
