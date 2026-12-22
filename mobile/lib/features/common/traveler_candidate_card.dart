/// The travelers on Find Travelers: the best match, and the rest.
library;

import 'package:flutter/material.dart';

import '../../core/format/locale_formats.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/tokens.dart';
import '../../domain/find_travelers.dart';
import 'formatters.dart';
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

/// Everything a card says about one server verdict, worked out once for both
/// sizes of card. Nothing here ranks, scores or prices.
class _Verdict {
  _Verdict(BuildContext context, this.candidate)
    : l = L.of(context),
      locale = Localizations.localeOf(context),
      status = candidate.negotiation == null
          ? null
          : _negotiationStatus(context, candidate.negotiation!),
      mode = _modeSummary(context, candidate);

  final TravelerCandidate candidate;
  final L l;
  final Locale locale;

  /// What the sender already did with this trip for this parcel.
  final ({String label, StatusTone tone, IconData icon})? status;
  final String mode;

  /// A traveler with no display name keeps the card's shape without one being
  /// invented.
  String get name => candidate.traveler.displayName.trim();

  List<RouteStopNode> get stops => candidate.route.stops;

  String? day(DateTime? at, RouteStopNode? stop) => at == null
      ? null
      : LocaleFormats.dayMonth(locale, at, zone: stop?.timeZone);

  String? get departure => day(candidate.departsAt, stops.firstOrNull);

  /// The server's own word that the parcel fits the space, with the weight it
  /// checked. Documents carry no weight and get no line.
  String? get room => candidate.matchReasons
      .where((reason) => reason.code == 'has_room_for')
      .firstOrNull
      ?.weightKg;

  /// Null for a verdict this app has never heard of: naming it would be the
  /// client scoring the match.
  String? get fit => switch (candidate.routeFit) {
    RouteFit.excellent => l.findTravelersRouteFitExcellent,
    RouteFit.good => l.findTravelersRouteFitGood,
    RouteFit.compatible => l.findTravelersRouteFitCompatible,
    RouteFit.unknown => null,
  };

  List<String> get changes => partialMatchLines(
    l,
    differences: candidate.differences,
    routeDifference: candidate.routeDifference,
  );

  String get spoken => [
    if (name.isNotEmpty) name,
    if (candidate.traveler.identityVerified) l.findTravelersIdentityVerified,
    stops.map((s) => s.label).where((s) => s.isNotEmpty).join(' — '),
    mode,
    ?departure,
    if (room case final weight?) l.findTravelersHasRoomFor(weight),
    ?status?.label,
    ...changes.take(1),
  ].where((part) => part.isNotEmpty).join(' · ');

  Widget route(TextStyle? style) => InlineRoute(
    stops: [
      for (final stop in stops)
        InlineRouteStop(label: stop.label, airportIata: stop.airportIata),
    ],
    continuesBefore: candidate.route.continuesBefore,
    continuesAfter: candidate.route.continuesAfter,
    style: style,
  );
}

/// The stars, or "New" for someone nobody has rated yet; never a made-up
/// score.
class _Stars extends StatelessWidget {
  const _Stars({required this.traveler, this.withDeliveries = false});

  final CandidateTraveler traveler;
  final bool withDeliveries;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final quiet = text.bodyLarge?.copyWith(color: c.textSecondary);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpace.xs,
      children: [
        if (traveler.rating.hasScore) ...[
          Icon(Icons.star_rounded, size: AppIconSize.medium, color: c.star),
          Text(
            formatRating(context, traveler.rating.average!),
            style: text.titleSmall,
          ),
        ] else
          Text(l.findTravelersNewTraveller, style: quiet),
        if (withDeliveries && traveler.completedDeliveries > 0) ...[
          Text('·', style: quiet),
          Text(
            l.findTravelersDeliveries(traveler.completedDeliveries),
            style: quiet,
          ),
        ],
      ],
    );
  }
}

/// The first traveler who can take the parcel as it is: who, when, and the
/// server's word that there is room.
class BestMatchCard extends StatelessWidget {
  const BestMatchCard({
    required this.candidate,
    required this.onTap,
    super.key,
  });

  final TravelerCandidate candidate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final verdict = _Verdict(context, candidate);
    final stops = verdict.stops;
    final room = verdict.room;
    final fit = verdict.fit;

    TripEnd end(RouteStopNode stop, DateTime? at) => TripEnd(
      place: stop.label,
      countryCode: stop.countryCode,
      time: at == null
          ? null
          : LocaleFormats.time(verdict.locale, at, zone: stop.timeZone),
      note: verdict.day(at, stop),
    );

    return AppCard(
      onTap: onTap,
      semanticLabel: verdict.spoken,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: AppAvatar(
              initials: travelerInitial(verdict.name),
              name: verdict.name,
              photo: candidate.traveler.photo,
              size: 76,
              isVerified: candidate.traveler.identityVerified,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          if (verdict.name.isNotEmpty)
            Text(
              verdict.name,
              textAlign: TextAlign.center,
              style: text.headlineSmall,
            ),
          _Stars(traveler: candidate.traveler, withDeliveries: true),
          const SizedBox(height: AppSpace.md),
          const Divider(),
          const SizedBox(height: AppSpace.md),
          if (stops.isNotEmpty)
            TripTimes(
              mode: candidate.primaryMode,
              from: end(stops.first, candidate.departsAt),
              to: end(stops.last, candidate.arrivesAt),
            ),
          if (stops.length > 2) ...[
            const SizedBox(height: AppSpace.sm),
            verdict.route(text.bodyMedium?.copyWith(color: c.textSecondary)),
          ],
          if (room != null || fit != null) ...[
            const SizedBox(height: AppSpace.md),
            InfoNotice(
              title: room == null ? null : l.findTravelersRoomTitle,
              message: [
                if (room != null) l.findTravelersYouNeed(room),
                ?fit,
              ].join(' · '),
              tone: StatusTone.good,
              icon: Icons.check_circle_outline_rounded,
            ),
          ],
          if (verdict.status case final status?) ...[
            const SizedBox(height: AppSpace.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: StatusPill(
                label: status.label,
                tone: status.tone,
                icon: status.icon,
                compact: true,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Another traveler on Find Travelers: who, what differs or where they go,
/// and when.
class TravelerCandidateCard extends StatelessWidget {
  const TravelerCandidateCard({
    required this.candidate,
    required this.onTap,
    super.key,
  });

  final TravelerCandidate candidate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final verdict = _Verdict(context, candidate);
    final quiet = text.bodyMedium?.copyWith(color: c.textSecondary);
    final change = verdict.changes.firstOrNull;

    return AppCard(
      onTap: onTap,
      semanticLabel: verdict.spoken,
      child: Row(
        children: [
          AppAvatar(
            initials: travelerInitial(verdict.name),
            name: verdict.name,
            photo: candidate.traveler.photo,
            size: 48,
            isVerified: candidate.traveler.identityVerified,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        verdict.name,
                        style: text.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    _Stars(traveler: candidate.traveler),
                  ],
                ),
                if (change != null)
                  Text(change, style: quiet)
                else
                  verdict.route(quiet),
                Text(
                  [verdict.mode, ?verdict.departure].join(' · '),
                  style: quiet,
                ),
                if (verdict.status case final status?) ...[
                  const SizedBox(height: AppSpace.xs),
                  StatusPill(
                    label: status.label,
                    tone: status.tone,
                    icon: status.icon,
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpace.xs),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary),
          ],
        ],
      ),
    );
  }
}

String _modeSummary(BuildContext context, TravelerCandidate candidate) {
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
