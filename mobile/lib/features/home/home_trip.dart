/// Home's cards: every live trip and parcel of the member, one swipe apart,
/// each over the edge of the Earth.
///
/// Where the plane stands is worked out from the times and the steps the
/// traveler confirmed, so the words around it never say it is followed or
/// live.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../core/time/clock.dart';
import '../../core/time/place_clock.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/earth.dart';
import '../../design/icons.dart';
import '../../design/tokens.dart';
import '../../domain/canonical_place.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart';
import '../../domain/journey.dart';
import '../../domain/location.dart';
import '../../domain/offer.dart';
import '../../domain/progress.dart';
import '../../domain/public_discovery.dart' show MatchGroup;
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/next_step.dart';
import '../journeys/progress_actions.dart';
import '../journeys/progress_widgets.dart';
import '../journeys/trip_requests_page.dart';
import '../requests/request_labels.dart';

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
  String? name, {
  bool preferFlies = false,
}) {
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
    if (preferFlies && trip.mode == TransportMode.flight) {
      return personSentence(
        day == null
            ? l.homeTripFlies(who, time)
            : l.homeTripFliesOn(who, day, time),
      );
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

class _CardStrip extends StatelessWidget {
  const _CardStrip({
    this.icon,
    this.glyph,
    this.title,
    this.subtitle,
    this.body,
    this.color,
    this.pillLabel,
    this.onPill,
    this.pillIcon,
    this.pillFilled = false,
    this.chevron = false,
  });

  final IconData? icon;

  /// Wassla's own icon, drawn in place of [icon].
  final WasslaGlyph? glyph;
  final String? title;
  final String? subtitle;
  final Widget? body;
  final Color? color;
  final String? pillLabel;
  final VoidCallback? onPill;
  final IconData? pillIcon;
  final bool pillFilled;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final pill = pillLabel == null || onPill == null
        ? null
        : FilledButton(
            onPressed: onPill,
            style: FilledButton.styleFrom(
              backgroundColor: pillFilled ? c.surfaceInverse : c.infoSoft,
              foregroundColor: pillFilled ? c.textOnInverse : c.info,
              minimumSize: const Size(AppSpace.minTapTarget, 38),
              tapTargetSize: MaterialTapTargetSize.padded,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadius.button,
              ),
              textStyle: text.labelLarge?.copyWith(fontSize: 15),
              elevation: 0,
            ),
            child: pillIcon == null
                ? Text(pillLabel!)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(pillIcon, size: 17),
                      const SizedBox(width: 6),
                      Flexible(child: Text(pillLabel!)),
                    ],
                  ),
          );
    final row = Row(
      children: [
        if (icon != null) ...[
          if (glyph case final glyph?)
            WasslaIcon(glyph, color: color ?? c.textSecondary)
          else
            Icon(
              icon,
              size: AppIconSize.large,
              color: color ?? c.textSecondary,
            ),
          const SizedBox(width: AppSpace.md),
        ],
        Expanded(
          child:
              body ??
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null)
                    Text(
                      title!,
                      style: text.titleSmall?.copyWith(
                        color: color ?? c.textPrimary,
                      ),
                    ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                ],
              ),
        ),
        if (!large && pill != null) ...[
          const SizedBox(width: AppSpace.sm),
          pill,
        ] else if (chevron) ...[
          const SizedBox(width: AppSpace.xs),
          Icon(
            Icons.chevron_right_rounded,
            size: AppIconSize.large,
            color: c.textSecondary,
          ),
        ],
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.sm,
        ),
        child: large && pill != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  row,
                  const SizedBox(height: AppSpace.xs),
                  Align(alignment: AlignmentDirectional.centerEnd, child: pill),
                ],
              )
            : row,
      ),
    );
  }
}

/// What the server counted for one trip or parcel. It counts for a member's
/// first few only, so without a [group] the strip says nothing about matches.
_CardStrip _matchStrip(
  BuildContext context,
  MatchGroup? group, {
  required String uncountedTitle,
  required String noneTitle,
  required String noneAction,
  required String Function(int) fitsTitle,
  required String manyTitle,
  required VoidCallback onNone,
  required VoidCallback onFits,
}) {
  final fits = group != null && group.fits > 0;
  return _CardStrip(
    icon: fits ? Icons.check_circle_outline_rounded : Icons.search_rounded,
    color: fits ? context.colors.success : null,
    title: fits
        ? (group.moreAvailable ? manyTitle : fitsTitle(group.fits))
        : (group == null ? uncountedTitle : noneTitle),
    pillLabel: fits
        ? L.of(context).homeSeeAction
        : (group == null ? L.of(context).homeLookAction : noneAction),
    onPill: fits ? onFits : onNone,
  );
}

/// The card itself: words, the two ends over the Earth's edge, and a bottom
/// strip saying where matching or collection stands.
class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.title,
    required this.trip,
    required this.now,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.strip,
    this.loading = false,
    this.underWay = true,
    this.animate = false,
    this.name,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? strip;
  final _Trip trip;
  final DateTime now;
  final VoidCallback onTap;
  final bool loading;
  final bool underWay;

  /// The plane flies in to where it is. On the first card only.
  final bool animate;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final hasRoute = trip.from.label.isNotEmpty && trip.to.label.isNotEmpty;
    final progress = underWay
        ? tripProgress(trip.legs, now)
        : (hasRoute ? 0.0 : null);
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.lg, 14, AppSpace.lg, 0),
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
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (progress == null && !loading)
                hasRoute
                    ? Padding(padding: AppSpace.cardPadding, child: ends)
                    : const SizedBox(height: AppSpace.md)
              else ...[
                if (large && hasRoute)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.lg,
                      AppSpace.md,
                      AppSpace.lg,
                      0,
                    ),
                    child: ends,
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: Stack(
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
                          animate: animate,
                        ),
                      if (!large && hasRoute)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpace.lg,
                            AppSpace.sm,
                            AppSpace.lg,
                            0,
                          ),
                          child: ends,
                        ),
                    ],
                  ),
                ),
              ],
              ?strip,
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The sender's parcel
// ---------------------------------------------------------------------------

/// One live parcel on Home: an open/unpaid/pending request, an accepted deal,
/// or a parcel on its way. Only the single parcel with [fetchDetail] reads
/// `dealDetailProvider` for tracking steps.
class HomeParcelTrip extends ConsumerWidget {
  const HomeParcelTrip({
    this.deal,
    this.request,
    this.alone = true,
    this.fetchDetail = false,
    this.waitingMatch,
    this.animate = false,
    super.key,
  }) : assert(deal != null || request != null);

  final Deal? deal;
  final DeliveryRequest? request;
  final bool alone;
  final bool fetchDetail;
  final Match? waitingMatch;
  final bool animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final now = ref.watch(clockProvider)();
    final accountId = ref.watch(accountProvider.select((a) => a?.id)) ?? 0;
    final deal = this.deal;
    final req = request;

    String? arriveBy(DeliveryRequest? r) => r?.deadlineAt == null
        ? null
        : l.homeMustArriveBy(
            LocaleFormats.dayMonth(
              locale,
              r!.deadlineAt!,
              zone: r.deliveryPlace?.timeZone,
            ),
          );
    String parcelTo(String name, String city) =>
        city.isEmpty ? name : placeSentence(l.homeParcelTo(name, city));
    Widget card({
      required String name,
      required _Trip trip,
      required String title,
      required String? subtitle,
      required Widget? strip,
      required VoidCallback onTap,
      bool onItsWay = false,
      bool loading = false,
    }) => _TripCard(
      title: title,
      subtitle: subtitle,
      name: onItsWay ? name : null,
      leading: ParcelThumb(
        category:
            req?.category ?? deal?.parcel?.category ?? ItemCategory.unknown,
        requestId: req?.id ?? deal?.deliveryRequestId,
        mediaId: req?.itemPhotoMediaId ?? deal?.parcel?.itemPhotoMediaId,
        size: 46,
      ),
      trip: trip,
      now: now,
      strip: strip,
      underWay: onItsWay,
      animate: animate,
      loading: loading,
      onTap: onTap,
    );

    if (deal != null) {
      final step = dealNextStep(deal, accountId);
      final onItsWay =
          step.isSending && step.stage == DeliveryStage.inPossession;
      final detail = fetchDetail
          ? ref.watch(dealDetailProvider(deal.id))
          : null;
      final full = detail?.value;
      final effective = full ?? deal;
      final trip = _tripOfDeal(effective, fallback: deal, request: req);
      final name = req != null
          ? requestTitleLabel(context, l, req)
          : dealParcelName(l, deal);
      final cp = deal.counterparty ?? full?.counterparty;
      final person = (cp?.name.trim() ?? '').isEmpty ? null : cp!.name.trim();
      final matchId = deal.matchId;
      final Widget strip;
      if (onItsWay) {
        final showTrust =
            person != null &&
            (cp?.identityVerified == true ||
                (cp?.rating?.hasScore ?? false) ||
                (cp?.completedDeliveries ?? 0) > 0);
        final nextWords = dealSituation(l, deal, step);
        strip = _CardStrip(
          icon: travelIcon(trip.mode),
          title: showTrust ? null : nextWords,
          body: !showTrust
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PersonTrustLine(
                      name: person,
                      rating: cp?.rating,
                      deliveries: cp?.completedDeliveries,
                      verified: cp?.identityVerified,
                      style: text.titleSmall,
                    ),
                    Text(
                      nextWords,
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
        );
      } else if (step.isSending &&
          step.stage == DeliveryStage.toCollect &&
          step.action != NextAction.checkNewPhoto) {
        strip = _CardStrip(
          icon: Icons.handshake_outlined,
          color: c.success,
          title: person == null
              ? l.situationReadyForPickup
              : personSentence(l.offerSaidYes(person)),
          subtitle:
              _knownMeeting(context, effective, trip.from.zone) ??
              l.homeAgreeATime,
          pillLabel: matchId == null ? null : l.dealChatPill,
          pillIcon: Icons.chat_bubble_outline_rounded,
          pillFilled: true,
          onPill: matchId == null
              ? null
              : () => context.openChatThread(matchId, dealId: deal.id),
          chevron: matchId == null,
        );
      } else {
        final copy = dealSituationCopy(l, deal, step);
        strip = _CardStrip(
          icon: copy.icon,
          glyph: copy.glyph,
          color: copy.tone == StatusTone.action
              ? c.attention
              : (copy.tone == StatusTone.good ? c.success : null),
          title: copy.label,
          chevron: true,
        );
      }
      return card(
        name: name,
        trip: trip,
        title: onItsWay
            ? (alone ? l.homeParcelOnItsWay : l.homeParcelNamedOnItsWay(name))
            : parcelTo(name, trip.to.label),
        subtitle:
            _whenLine(context, trip, now, person, preferFlies: !onItsWay) ??
            (!onItsWay ? arriveBy(req) : null) ??
            (person == null ? null : l.homeCounterparty(person)),
        strip: strip,
        onTap: () => context.openDeal(deal.id),
        onItsWay: onItsWay,
        loading:
            onItsWay &&
            (detail?.isLoading ?? false) &&
            full == null &&
            (deal.legs?.isEmpty ?? true),
      );
    }

    final r = req!;
    final trip = _Trip(
      from: _placeEnd(r.pickupPlace, r.pickupLocation),
      to: _placeEnd(r.deliveryPlace, r.deliveryLocation),
      legs: const [],
    );
    final name = requestTitleLabel(context, l, r);
    Widget? strip;
    var onTap = () => context.openRequest(r.id);
    if (r.status == RequestStatus.awaitingDeposit) {
      onTap = () => context.openPostingPayment(r.id);
      strip = _CardStrip(
        icon: Icons.credit_card_rounded,
        color: c.attention,
        title: l.parcelNotPaidYet,
        chevron: true,
      );
    } else if (r.status == RequestStatus.pendingApproval) {
      strip = _CardStrip(
        icon: Icons.fact_check_outlined,
        title: l.parcelApprovalTitle,
        chevron: true,
      );
    } else if (r.deadlinePassed) {
      strip = _CardStrip(
        icon: Icons.event_busy_rounded,
        color: c.attention,
        title: l.parcelStatusDeadlinePassed,
        chevron: true,
      );
    } else if (waitingMatch case final m?) {
      final awaitsMe = m.awaitsViewer(accountId);
      if (awaitsMe) onTap = () => context.openNegotiation(m.id);
      strip = _CardStrip(
        icon: Icons.hourglass_top_rounded,
        color: awaitsMe ? c.attention : null,
        title: awaitsMe
            ? l.homeAttentionOfferAwaiting
            : personSentence(
                l.parcelStatusWaitingForAnswer(m.counterpartyName(accountId)),
              ),
        chevron: true,
      );
    } else if (ref.watch(senderMatchesProvider).ofCurrentAccount.value
        case final matches?) {
      strip = _matchStrip(
        context,
        matches.groups.where((g) => g.requestId == r.id).firstOrNull,
        uncountedTitle: l.homeLookTravelers,
        noneTitle: l.parcelNoTravelerYet,
        noneAction: l.homeLookAction,
        fitsTitle: l.homeTravelersFit,
        manyTitle: l.homeTravelersFitMany,
        onNone: () => context.openDiscovery(r.id),
        onFits: () => context.openDiscovery(r.id),
      );
    }
    return card(
      name: name,
      trip: trip,
      title: parcelTo(name, trip.to.label),
      subtitle: arriveBy(r),
      strip: strip,
      onTap: onTap,
    );
  }
}

String? _knownMeeting(BuildContext context, Deal deal, String? zone) {
  final locale = Localizations.localeOf(context);
  final stop = deal.route?.handoverStops
      .where((s) => s.isPickup && s.hasWindow)
      .firstOrNull;
  if (stop != null) {
    return LocaleFormats.range(
      locale,
      stop.windowStart!,
      stop.windowEnd!,
      zone: zone,
    );
  }
  final agreed = deal.agreedPickupAt;
  return agreed == null
      ? null
      : L
            .of(context)
            .parcelMeetBy(LocaleFormats.dateTime(locale, agreed, zone: zone));
}

_Trip _tripOfDeal(Deal deal, {Deal? fallback, DeliveryRequest? request}) {
  final all = (deal.route?.legs.isNotEmpty ?? false)
      ? deal.route!.legs
      : deal.legs ?? const <DealRouteLeg>[];
  final carried = all.where((leg) => leg.carriesParcel).toList();
  final legs = carried.isEmpty ? all : carried;
  final reported = {for (final leg in deal.tracking) leg.legId: leg.events};
  final (from, to) = dealRouteLabels(deal);
  final reqFrom = request == null
      ? null
      : _placeEnd(request.pickupPlace, request.pickupLocation);
  final reqTo = request == null
      ? null
      : _placeEnd(request.deliveryPlace, request.deliveryLocation);
  return _Trip(
    from: (
      label: (from ?? '').isNotEmpty ? from! : (reqFrom?.label ?? ''),
      country:
          legs.firstOrNull?.origin?.countryCode ??
          deal.pickupCountryCode ??
          fallback?.pickupCountryCode ??
          reqFrom?.country,
      zone: legs.firstOrNull?.origin?.timeZone ?? reqFrom?.zone,
    ),
    to: (
      label: (to ?? '').isNotEmpty ? to! : (reqTo?.label ?? ''),
      country:
          legs.lastOrNull?.destination?.countryCode ??
          deal.deliveryCountryCode ??
          fallback?.deliveryCountryCode ??
          reqTo?.country,
      zone: legs.lastOrNull?.destination?.timeZone ?? reqTo?.zone,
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

/// One live trip of the member on top of Home. Reads `journeyProgressProvider`
/// only when [underWay] is true.
class HomeJourneyTrip extends ConsumerWidget {
  const HomeJourneyTrip({
    required this.journey,
    required this.deals,
    required this.underWay,
    this.animate = false,
    super.key,
  });

  final Journey journey;
  final List<Deal> deals;
  final bool underWay;
  final bool animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final accountId = ref.watch(accountProvider.select((a) => a?.id)) ?? 0;
    final now = ref.watch(clockProvider)();
    final progress = underWay
        ? ref.watch(journeyProgressProvider(journey.id)).value
        : null;
    final trip = _tripOfJourney(journey, progress);
    List<Deal> ofStage(DeliveryStage stage) => [
      for (final d in deals)
        if (dealNextStep(d, accountId).stage == stage) d,
    ];
    final toCollect = ofStage(DeliveryStage.toCollect);
    final toGive = ofStage(DeliveryStage.inPossession);
    final awaiting = ofStage(DeliveryStage.awaitingConfirmation);
    final under =
        !trip.arrived &&
        !trip.waitsToLeave(now) &&
        trip.depart != null &&
        !now.isBefore(trip.depart!) &&
        trip.arrive != null &&
        now.isBefore(trip.arrive!);
    final city = trip.to.label;
    Widget? strip;
    if (toCollect.isNotEmpty &&
        (toGive.isEmpty ||
            (!trip.arrived &&
                trip.depart != null &&
                now.isBefore(trip.depart!)))) {
      final sender = toCollect.length == 1
          ? (toCollect.single.counterparty?.name.trim() ?? '')
          : '';
      strip = _CardStrip(
        icon: Icons.inventory_2_outlined,
        color: c.success,
        title: l.homeTripParcelsToCollect(toCollect.length),
        subtitle: sender.isEmpty
            ? null
            : personSentence(l.tripDeliveryFrom(sender)),
        chevron: true,
      );
    } else if (toGive.isNotEmpty) {
      strip = _CardStrip(
        icon: Icons.luggage_outlined,
        color: c.success,
        title: l.homeParcelsToGive(toGive.length),
        subtitle: city.isEmpty
            ? null
            : placeSentence(l.homeParcelsToGiveIn(city)),
        chevron: true,
      );
    } else if (awaiting.isNotEmpty) {
      final first = awaiting.first;
      strip = _CardStrip(
        icon: Icons.hourglass_top_rounded,
        title: dealSituation(l, first, dealNextStep(first, accountId)),
        chevron: true,
      );
    } else if (journey.isPaused) {
      strip = _CardStrip(
        icon: Icons.pause_circle_outline_rounded,
        title: l.journeyStatusPaused,
        chevron: true,
      );
    } else if (ref.watch(travelerMatchesProvider).ofCurrentAccount.value
        case final matches?) {
      strip = _matchStrip(
        context,
        matches.groups.where((g) => g.journeyId == journey.id).firstOrNull,
        uncountedTitle: l.homeLookParcels,
        noneTitle: l.homeNoParcelYet,
        noneAction: l.homeFindOne,
        fitsTitle: l.browseParcelsFit,
        manyTitle: l.browseParcelsFitMany,
        onNone: () => context.openBrowseRequests(carryJourneyId: journey.id),
        onFits: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TripRequestsPage(journeyId: journey.id, live: true),
          ),
        ),
      );
    }
    return _TripCard(
      title: trip.arrived
          ? placeSentence(l.homeYouAreIn(city))
          : under
          ? placeSentence(
              l.homeYouTravel(
                trip.mode == TransportMode.flight ? 'flight' : 'other',
                city,
              ),
            )
          : city.isEmpty
          ? l.deliveriesJourneysSection
          : placeSentence(l.homeYourTrip(city)),
      subtitle: _whenLine(context, trip, now, null),
      trip: trip,
      now: now,
      strip: strip,
      underWay: underWay,
      animate: animate,
      onTap: () => context.openJourney(journey.id),
    );
  }
}

/// "What's next" under the top row for the member's own trip under way.
class HomeJourneyWhatsNext extends ConsumerWidget {
  const HomeJourneyWhatsNext({
    required this.journey,
    required this.deals,
    required this.question,
    super.key,
  });

  final Journey journey;
  final List<Deal> deals;
  final PendingProgressQuestion? question;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final accountId = ref.watch(accountProvider.select((a) => a?.id)) ?? 0;
    final progress = ref.watch(journeyProgressProvider(journey.id)).value;
    final city = _placeEnd(
      journey.destinationPlace ?? journey.legs.lastOrNull?.destinationPlace,
      journey.destinationLocation,
    ).label;
    int at(DeliveryStage stage) => deals
        .where((deal) => dealNextStep(deal, accountId).stage == stage)
        .length;
    final toCollect = at(DeliveryStage.toCollect);
    final toGive = at(DeliveryStage.inPossession);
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
    if (question == null && step == null && rows.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
  final city = place?.matchingLocalityName?.trim() ?? '';
  final name = place?.name.trim() ?? '';
  final coarse = location?.coarseLabel.trim() ?? '';
  return (
    label: city.isNotEmpty ? city : (name.isNotEmpty ? name : coarse),
    country: place?.countryCode,
    zone: place?.timeZone,
  );
}

// ---------------------------------------------------------------------------
// Horizontal swipe row (full width for one, snapping cards + dots for several)
// ---------------------------------------------------------------------------

class HomeCardRow extends StatefulWidget {
  const HomeCardRow({required this.children, super.key});

  final List<Widget> children;

  @override
  State<HomeCardRow> createState() => _HomeCardRowState();
}

class _HomeCardRowState extends State<HomeCardRow> {
  final _controller = ScrollController();
  final _page = ValueNotifier<int>(0);
  double _step = 1;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant HomeCardRow old) {
    super.didUpdateWidget(old);
    _page.value = math.min(_page.value, widget.children.length - 1);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onScroll)
      ..dispose();
    _page.dispose();
    super.dispose();
  }

  void _onScroll() {
    final pos = _controller.position;
    final last = widget.children.length - 1;
    // The last card stops at the page's edge, short of its own step.
    _page.value = pos.pixels >= pos.maxScrollExtent - 1
        ? last
        : (pos.pixels / _step).round().clamp(0, last);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.children.length == 1) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.gutter),
        child: widget.children.single,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = math
            .min(300.0, constraints.maxWidth - 44.0)
            .clamp(200.0, 300.0);
        _step = cardWidth + AppSpace.md;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              key: const ValueKey('home-card-row'),
              controller: _controller,
              scrollDirection: Axis.horizontal,
              physics: _CardSnapPhysics(_step),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  AppSpace.xs,
                  AppSpace.gutter,
                  AppSpace.md,
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpace.md,
                    children: [
                      for (final card in widget.children)
                        SizedBox(
                          width: cardWidth,
                          child: RepaintBoundary(child: card),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<int>(
              valueListenable: _page,
              builder: (context, current, _) => Semantics(
                container: true,
                liveRegion: true,
                label: L
                    .of(context)
                    .homeCardOf(current + 1, widget.children.length),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: AppSpace.sm - 1,
                    children: [
                      for (var i = 0; i < widget.children.length; i++)
                        Container(
                          width: i == current ? 22 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == current
                                ? context.colors.textPrimary
                                : context.colors.hairlineStrong,
                            borderRadius: AppRadius.rPill,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Lets go of the row and it rests on a card, one further with a flick.
class _CardSnapPhysics extends ScrollPhysics {
  const _CardSnapPhysics(this.step, {super.parent});
  final double step;

  @override
  _CardSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _CardSnapPhysics(step, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics pos, double velocity) {
    if ((velocity <= 0 && pos.pixels <= pos.minScrollExtent) ||
        (velocity >= 0 && pos.pixels >= pos.maxScrollExtent)) {
      return super.createBallisticSimulation(pos, velocity);
    }
    final tol = toleranceFor(pos);
    var page = pos.pixels / step;
    if (velocity < -tol.velocity) page -= 0.5;
    if (velocity > tol.velocity) page += 0.5;
    final target = (page.roundToDouble() * step).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((target - pos.pixels).abs() < tol.distance) return null;
    return ScrollSpringSimulation(
      spring,
      pos.pixels,
      target,
      velocity,
      tolerance: tol,
    );
  }
}
