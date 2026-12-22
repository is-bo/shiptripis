/// The two route steps of the journey form.
///
/// **Step 1, where are you going?** The two ends, and the stops between them
/// when there are any: adding one, moving one, removing one.
///
/// **Step 2, when do you leave?** One card per leg: when it leaves, how long
/// it takes, when it arrives. A leg that must fly asks for its airports here,
/// and a single-airport city is chosen for it; the mode choice, the transfer
/// chips and the ferry refusals show only where they apply.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/canonical_place.dart';
import '../../domain/journey.dart';
import '../../domain/transport_rules.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart' show formatDuration;
import 'journey_form.dart';
import 'journey_route_draft.dart';

/// Builds the localised strings [JourneyRouteDraft] validates with.
RouteCopy routeCopyOf(BuildContext context) {
  final l = L.of(context);
  return (
    departRequired: l.journeyLegDepartRequired,
    departNotAfterPrevious: l.journeyLegDepartNotAfterPrevious,
    departBeforePreviousArrival: l.journeyLegDepartBeforePreviousArrival,
    arriveRequired: l.journeyLegArriveRequired,
    arriveBeforeDepart: l.journeyLegArriveBeforeDepart,
    capacityInvalid: l.journeyCapacityInvalid,
    parcelsInvalid: l.routeParcelsInvalid,
    windowIncomplete: l.routeWindowIncomplete,
    windowOrder: l.routeWindowOrder,
    windowOutside: l.routeWindowOutside,
    required: l.validationRequired,
  );
}

// ---------------------------------------------------------------------------
// Step 1: where are you going?
// ---------------------------------------------------------------------------

/// Opens the place search for one end of the route. The step's own rows and
/// the form's main button both end here.
Future<void> pickJourneyEndpoint(
  BuildContext context,
  JourneyRouteDraft draft, {
  required bool isOrigin,
}) async {
  final l = L.of(context);
  final picked = await context.pickCanonicalPlace(
    title: isOrigin ? l.journeyFrom : l.journeyTo,
  );
  if (picked == null || draft.isDisposed) return;
  if (isOrigin) {
    draft.setOrigin(picked);
  } else {
    draft.setDestination(picked);
  }
}

class JourneyRouteStep extends ConsumerWidget {
  const JourneyRouteStep({
    required this.draft,
    required this.enabled,
    required this.showErrors,
    required this.anchors,
    super.key,
  });

  final JourneyRouteDraft draft;
  final bool enabled;
  final bool showErrors;
  final JourneyAnchors anchors;

  Future<void> _changeStop(BuildContext context, int index) async {
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeChangeStopTitle,
      current: draft.stops[index].place,
    );
    if (picked == null || draft.isDisposed) return;
    draft.setStop(index, picked);
  }

  /// A new stop goes just before the destination; its arrows move it.
  Future<void> _addStop(BuildContext context) async {
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeAddStopTitle,
    );
    if (picked == null || draft.isDisposed) return;
    draft.insertStopAfter(draft.stops.length - 2, picked);
  }

  Future<void> _continueTrip(BuildContext context) async {
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeContinueTrip,
    );
    if (picked == null || draft.isDisposed) return;
    draft.appendStop(picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final stops = draft.stops;
        final from = stops.isEmpty ? null : stops.first.place;
        final to = stops.length < 2 ? null : stops.last.place;
        final between = stops.length > 2;

        final origin = KeyedSubtree(
          key: anchors.key('from'),
          child: _EndRow(
            place: from,
            role: l.journeyFrom,
            icon: Icons.flight_takeoff_rounded,
            errorText: showErrors && from == null ? l.validationRequired : null,
            onTap: enabled
                ? () => pickJourneyEndpoint(context, draft, isOrigin: true)
                : null,
          ),
        );
        final destination = KeyedSubtree(
          key: anchors.key('to'),
          child: _EndRow(
            place: to,
            role: l.journeyTo,
            icon: Icons.flight_land_rounded,
            errorText: showErrors && to == null ? l.validationRequired : null,
            onTap: enabled && from != null
                ? () => pickJourneyEndpoint(context, draft, isOrigin: false)
                : null,
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!between)
              AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [origin, const Divider(), destination],
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    RoundIconButton(
                      icon: Icons.swap_vert_rounded,
                      label: l.journeySwapEnds,
                      onPressed: enabled && to != null ? draft.swapEnds : null,
                    ),
                  ],
                ),
              )
            else
              AppRowCard(
                children: [
                  origin,
                  for (var i = 1; i < stops.length - 1; i++)
                    KeyedSubtree(
                      key: anchors.key('stop-$i'),
                      child: _WayStopRow(
                        stop: stops[i],
                        enabled: enabled,
                        showErrors:
                            showErrors &&
                            draft
                                .issuesFor(i - 1, routeCopyOf(context))
                                .stopsAreTheSamePlace,
                        canMoveEarlier: draft.isIntermediate(i - 1),
                        canMoveLater: draft.isIntermediate(i + 1),
                        onChange: () => _changeStop(context, i),
                        onMoveEarlier: () => draft.moveStop(i, earlier: true),
                        onMoveLater: () => draft.moveStop(i, earlier: false),
                        onRemove: () => draft.removeStop(i),
                      ),
                    ),
                  destination,
                ],
              ),
            const SizedBox(height: AppSpace.sm),
            if (!draft.canAddStop)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.sm),
                child: InfoNotice(
                  message: l.journeyMaxLegsReached,
                  tone: StatusTone.waiting,
                  icon: Icons.linear_scale_rounded,
                ),
              )
            else if (to != null) ...[
              AppButton(
                label: l.routeAddStop,
                icon: Icons.add_rounded,
                variant: AppButtonVariant.tertiary,
                onPressed: enabled ? () => _addStop(context) : null,
              ),
              if (between)
                AppButton(
                  label: l.routeContinueTrip,
                  variant: AppButtonVariant.tertiary,
                  onPressed: enabled ? () => _continueTrip(context) : null,
                ),
            ],
            if (to == null) _EarlierTrips(draft: draft, enabled: enabled),
          ],
        );
      },
    );
  }
}

/// The routes this person already traveled with Wassla, newest first: one
/// press fills both ends.
class _EarlierTrips extends ConsumerWidget {
  const _EarlierTrips({required this.draft, required this.enabled});

  final JourneyRouteDraft draft;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journeys = [
      for (final journey
          in ref.watch(myJourneysProvider).value ?? const <Journey>[])
        if (!journey.status.isEditable &&
            journey.status != JourneyStatus.cancelled)
          journey,
    ]..sort((a, b) => b.id.compareTo(a.id));
    final seen = <(int, int)>{};
    final routes = [
      for (final journey in journeys)
        if ((journey.startPlace, journey.destinationPlace) case (
          final from?,
          final to?,
        ))
          if (seen.add((from.id, to.id))) (from: from, to: to),
    ].take(2);
    if (routes.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.lg),
        QuietHeading(L.of(context).journeyEarlierRoutes),
        for (final route in routes)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: AppCard(
              onTap: enabled
                  ? () => draft
                      ..setOrigin(route.from)
                      ..setDestination(route.to)
                  : null,
              child: Row(
                children: [
                  Expanded(
                    child: RouteSummary(
                      from: route.from.name,
                      to: route.to.name,
                      fromCountry: route.from.countryCode,
                      toCountry: route.to.countryCode,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: AppIconSize.large,
                    color: context.colors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One end of the route: the flag, the place, and which end it is.
class _EndRow extends StatelessWidget {
  const _EndRow({
    required this.place,
    required this.role,
    required this.icon,
    required this.errorText,
    required this.onTap,
  });

  final CanonicalPlace? place;
  final String role;
  final IconData icon;
  final String? errorText;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final place = this.place;
    final name = place == null
        ? L.of(context).journeyChooseCity
        : placeLabel(place);
    return _PlaceRow(
      countryCode: place?.countryCode,
      icon: icon,
      title: name,
      subtitle: role,
      spoken: place == null ? name : placeSemanticLabel(context, place),
      errorText: errorText,
      onTap: onTap,
    );
  }
}

/// A row about a place whose first line is the answer: a city, or a time.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.countryCode,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.spoken,
    this.errorText,
    this.editable = false,
  });

  final String? countryCode;
  final IconData icon;
  final String title;
  final String subtitle;

  /// Replaces [title] for a screen reader.
  final String? spoken;
  final String? errorText;
  final VoidCallback? onTap;

  /// Shows the pencil.
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: [subtitle, spoken ?? title, ?errorText].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.rSm,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
          child: Row(
            children: [
              LeadFlag(countryCode, icon: icon),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.money(
                        context,
                        size: AppTypography.section,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                    if (errorText != null)
                      Text(
                        errorText!,
                        style: text.bodySmall?.copyWith(color: c.danger),
                      ),
                  ],
                ),
              ),
              if (editable)
                Icon(
                  Icons.edit_outlined,
                  size: AppIconSize.medium,
                  color: c.info,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The flag that leads a row about a place, or [icon] while there is none.
class LeadFlag extends StatelessWidget {
  const LeadFlag(this.countryCode, {required this.icon, super.key});

  final String? countryCode;
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 40,
    child: Center(
      child: CountryMark.has(countryCode)
          ? CountryMark(countryCode, width: 28)
          : Icon(
              icon,
              size: AppIconSize.large,
              color: context.colors.textPrimary,
            ),
    ),
  );
}

/// A round button with an edge: swap the ends, one less, one more.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.surface,
      shape: BoxShape.circle,
      border: Border.all(color: context.colors.hairlineStrong),
    ),
    child: AppIconButton(
      icon: icon,
      label: label,
      onPressed: onPressed,
      tone: onPressed == null ? context.colors.textTertiary : null,
    ),
  );
}

/// The quiet line that names the group of cards under it.
class QuietHeading extends StatelessWidget {
  const QuietHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.md),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: context.colors.textSecondary),
      ),
    ),
  );
}

/// One stop between the two ends: what it is, and the three things that can
/// be done to it.
class _WayStopRow extends StatelessWidget {
  const _WayStopRow({
    required this.stop,
    required this.enabled,
    required this.showErrors,
    required this.canMoveEarlier,
    required this.canMoveLater,
    required this.onChange,
    required this.onMoveEarlier,
    required this.onMoveLater,
    required this.onRemove,
  });

  final RouteStopDraft stop;
  final bool enabled;
  final bool showErrors;
  final bool canMoveEarlier;
  final bool canMoveLater;
  final VoidCallback onChange;
  final VoidCallback onMoveEarlier;
  final VoidCallback onMoveLater;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return Row(
      children: [
        Expanded(
          child: _EndRow(
            place: stop.place,
            role: l.routeStopLabel,
            icon: Icons.place_outlined,
            errorText: showErrors ? l.routeStopSameAsPrevious : null,
            onTap: enabled ? onChange : null,
          ),
        ),
        // Only a trip with two stops or more has an order to change.
        if (canMoveEarlier)
          AppIconButton(
            icon: Icons.arrow_upward_rounded,
            label: l.routeMoveStopEarlier,
            onPressed: enabled ? onMoveEarlier : null,
          ),
        if (canMoveLater)
          AppIconButton(
            icon: Icons.arrow_downward_rounded,
            label: l.routeMoveStopLater,
            onPressed: enabled ? onMoveLater : null,
          ),
        AppIconButton(
          icon: Icons.close_rounded,
          label: l.routeRemoveStop,
          onPressed: enabled ? onRemove : null,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Step 2: transport and times
// ---------------------------------------------------------------------------

class JourneyLegsStep extends ConsumerStatefulWidget {
  const JourneyLegsStep({
    required this.draft,
    required this.enabled,
    required this.showErrors,
    required this.anchors,
    this.validateFutureDepartures = false,
    this.now,
    super.key,
  });

  final JourneyRouteDraft draft;
  final bool enabled;
  final bool showErrors;
  final bool validateFutureDepartures;

  /// The clock the future-departure rule reads, when a test fixes it, so the
  /// error shown on a leg is the one its validation decided.
  final DateTime Function()? now;

  final JourneyAnchors anchors;

  @override
  ConsumerState<JourneyLegsStep> createState() => _JourneyLegsStepState();
}

class _JourneyLegsStepState extends ConsumerState<JourneyLegsStep> {
  @override
  void initState() {
    super.initState();
    // A flight needs airports, and a city with exactly one gets it chosen
    // here rather than making the traveller answer a question with one answer.
    _preselectSingleAirports(ref, widget.draft);
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < draft.segments.length; i++) ...[
              if (i > 0) _TimeHereLine(draft, i),
              _SegmentBlock(
                draft: draft,
                index: i,
                enabled: widget.enabled,
                showErrors: widget.showErrors,
                validateFutureDepartures: widget.validateFutureDepartures,
                now: widget.now,
                anchors: widget.anchors,
              ),
            ],
            HintLine(
              text: L.of(context).journeyLocalTimes,
              icon: Icons.public_rounded,
            ),
          ],
        );
      },
    );
  }
}

/// Whether a flight touches stop [index] and the stop still needs an airport.
bool journeyStopNeedsAirport(JourneyRouteDraft draft, int index) {
  if (index < 0 || index >= draft.stops.length) return false;
  final flies = [index - 1, index]
      .where((i) => i >= 0 && i < draft.segments.length)
      .any((i) => draft.segments[i].mode.isFlight);
  if (!flies) return false;
  final stop = draft.stops[index];
  return !stop.resolvesToAirport && stop.airport == null;
}

/// Whether this stop should show the airport question, or the answer.
///
/// Shown when a segment touching the stop flies and the stop is still a
/// city; kept visible afterwards so the chosen airport can be changed. A
/// stop that is itself an airport needs neither.
bool _showsAirport(JourneyRouteDraft draft, int index) {
  final flies = [index - 1, index]
      .where((i) => i >= 0 && i < draft.segments.length)
      .any((i) => draft.segments[i].mode.isFlight);
  if (!flies) return false;
  final stop = draft.stops[index];
  return !stop.resolvesToAirport || stop.airport != null;
}

/// Chooses the airport itself when a city has exactly one.
///
/// Best effort and silent: a catalogue failure leaves the existing prompt in
/// place, and a stop is only touched while it is still the same stop with the
/// same city, so a slow answer for a city the traveller already left cannot
/// put an airport on the wrong place.
void _preselectSingleAirports(WidgetRef ref, JourneyRouteDraft draft) {
  final repository = ref.read(geographyRepositoryProvider);
  unawaited(() async {
    for (var index = 0; index < draft.stops.length; index++) {
      if (!journeyStopNeedsAirport(draft, index)) continue;
      final stop = draft.stops[index];
      final city = stop.place;
      if (city.isAirport) continue;
      try {
        final rows = await repository.searchPlaces(
          countryCode: city.countryCode,
          query: city.name,
          airportOnly: true,
        );
        final airports = rows
            .where((place) => place.servesCity(city))
            .toList(growable: false);
        if (airports.length != 1) continue;
        // The form may have moved on while the catalogue answered.
        if (draft.isDisposed ||
            !identical(draft.stops[index], stop) ||
            stop.place.id != city.id ||
            !journeyStopNeedsAirport(draft, index)) {
          continue;
        }
        draft.setStopAirport(index, airports.single);
      } catch (_) {
        // The prompt still asks; a failed lookup never blocks the form.
      }
    }
  }());
}

/// How long the traveller waits at an intermediate stop, once both legs
/// around it have times.
class _TimeHereLine extends StatelessWidget {
  const _TimeHereLine(this.draft, this.index);

  final JourneyRouteDraft draft;
  final int index;

  @override
  Widget build(BuildContext context) {
    final arrives = draft.segments[index - 1].arriveAt;
    final leaves = draft.segments[index].departAt;
    if (arrives == null || leaves == null) return const SizedBox.shrink();
    final gap = leaves.difference(arrives);
    if (gap.isNegative) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: HintLine(
        icon: Icons.schedule_rounded,
        text:
            '${placeLabel(draft.stops[index].place)}. '
            '${L.of(context).routeTimeHere(formatDuration(context, gap))}',
      ),
    );
  }
}

/// Asks which airport stop [index] is reached by, or shows the answer with a
/// way to change it. A stop that is itself an airport needs neither.
class _AirportPrompt extends StatelessWidget {
  const _AirportPrompt({
    required this.draft,
    required this.index,
    required this.enabled,
  });

  final JourneyRouteDraft draft;
  final int index;
  final bool enabled;

  Future<void> _choose(BuildContext context) async {
    final stop = draft.stops[index];
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeChooseAirportTitle,
      airportOnly: true,
      // Seeds the picker's country from the city, so choosing the airport for
      // Algiers does not start from a blank country list.
      current: stop.airport ?? stop.place,
      // A city's own airports are listed before the traveller types.
      airportsFor: stop.place.isAirport ? null : stop.place,
    );
    if (picked == null || draft.isDisposed) return;
    draft.setStopAirport(index, picked);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final stop = draft.stops[index];
    final chosen = stop.airport;
    if (chosen == null) {
      return InfoNotice(
        title: l.routeAirportNeededTitle,
        message: placeSentence(
          l.routeAirportNeededBody(placeLabel(stop.place)),
        ),
        tone: StatusTone.action,
        icon: Icons.flight_takeoff_rounded,
        actionLabel: l.routeChooseAirport,
        onAction: enabled ? () => _choose(context) : null,
      );
    }
    return AppRowCard(
      children: [
        AppRow(
          title: placeLabel(chosen),
          subtitle: placeLabel(stop.place),
          leading: LeadFlag(chosen.countryCode, icon: Icons.flight_rounded),
          onTap: enabled ? () => _choose(context) : null,
          trailing: Text(
            l.routeChangeAirport,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(color: context.colors.info),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// One segment
// ---------------------------------------------------------------------------

class _SegmentBlock extends ConsumerWidget {
  const _SegmentBlock({
    required this.draft,
    required this.index,
    required this.enabled,
    required this.showErrors,
    required this.validateFutureDepartures,
    required this.now,
    required this.anchors,
  });

  final JourneyRouteDraft draft;
  final int index;
  final bool enabled;
  final bool showErrors;
  final bool validateFutureDepartures;
  final DateTime Function()? now;
  final JourneyAnchors anchors;

  RouteStopDraft get _departureStop => draft.stops[index];
  RouteStopDraft get _arrivalStop => draft.stops[index + 1];

  String? get _departureZone => _departureStop.timeZone;
  String? get _arrivalZone => _arrivalStop.timeZone;

  DateTime? get _previousArrival =>
      index > 0 ? draft.segments[index - 1].arriveAt : null;

  /// The gap from the previous leg's arrival to this one's departure, when
  /// both are known.
  Duration? get _transfer {
    final previousArrive = _previousArrival;
    final departAt = draft.segments[index].departAt;
    if (previousArrive == null || departAt == null) return null;
    return departAt.difference(previousArrive);
  }

  Future<void> _pickTime(BuildContext context, {required bool arrival}) async {
    final segment = draft.segments[index];
    final DateTime? seed;
    if (arrival) {
      final departAt = segment.departAt;
      // Opens where the arrival already is, else where the leg would land.
      seed =
          segment.arriveAt ?? departAt?.add(segment.duration ?? Duration.zero);
    } else {
      // An empty departure opens at the moment the previous leg lands.
      seed = segment.departAt ?? _previousArrival;
    }
    final picked = await pickJourneyDateTime(
      context,
      seed,
      zone: arrival ? _arrivalZone : _departureZone,
    );
    if (picked == null) return;
    if (arrival) {
      draft.setSegmentArrival(index, picked);
    } else {
      draft.setSegmentDeparture(index, picked);
    }
  }

  Future<void> _pickOtherDuration(
    BuildContext context, {
    required bool transfer,
  }) async {
    final l = L.of(context);
    final segment = draft.segments[index];
    final picked = await showAppSheet<Duration>(
      context,
      builder: (_) => _OtherDurationSheet(
        title: transfer ? l.routeLeavesAfterArriving : l.routeJourneyTime,
        maxHours: transfer ? 48 : 72,
        allowZero: transfer,
        initial: transfer ? segment.transfer : segment.duration,
      ),
    );
    if (picked == null) return;
    if (transfer) {
      draft.setSegmentTransfer(index, picked);
    } else {
      draft.setSegmentDuration(index, picked);
    }
  }

  /// Half an hour at a time, starting from a length that makes sense for the
  /// mode. Never shorter than half an hour: the sheet takes exact minutes.
  void _stepDuration(int direction) {
    final current = _length;
    const step = Duration(minutes: 30);
    draft.setSegmentDuration(
      index,
      current == null
          ? Duration(hours: draft.segments[index].mode.isSea ? 8 : 1)
          : current + step * direction,
    );
  }

  /// How long the leg takes: chosen, or read from the two times.
  Duration? get _length {
    final segment = draft.segments[index];
    final (departAt, arriveAt) = (segment.departAt, segment.arriveAt);
    if (segment.duration != null) return segment.duration;
    if (departAt == null || arriveAt == null) return null;
    final length = arriveAt.difference(departAt);
    return length > Duration.zero ? length : null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final segment = draft.segments[index];
    final issues = draft.issuesFor(
      index,
      routeCopyOf(context),
      now: validateFutureDepartures ? (now?.call() ?? DateTime.now()) : null,
      pastDepartureError: l.validationDateInPast,
    );
    // A time that already has a value can only still be wrong for chronology
    // or the past, so that error shows at once; a missing one waits for the
    // first refused Next, like every other required field.
    final departError = showErrors || segment.departAt != null
        ? issues.depart
        : null;
    final arriveError = showErrors || segment.arriveAt != null
        ? issues.arrive
        : null;
    final gated = showErrors ? issues : null;
    final modes = draft.modesFor(index);
    final isFlight = segment.mode.isFlight;
    final isSea = segment.mode.isSea;
    final seaProblem = draft.seaProblemFor(index);
    final length = _length;
    final (from, to) = (_departureStop.place, _arrivalStop.place);

    // The stop two flights share is asked once, by the one that lands there.
    final airports = [
      if (isFlight) ...[
        if (index == 0 || !draft.segments[index - 1].mode.isFlight)
          if (_showsAirport(draft, index)) index,
        if (_showsAirport(draft, index + 1)) index + 1,
      ],
    ];
    Widget airport(int stop) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: KeyedSubtree(
        key: anchors.key('stop-$stop-airport'),
        child: _AirportPrompt(draft: draft, index: stop, enabled: enabled),
      ),
    );
    Widget gap(Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: child,
    );
    String time(DateTime? value, String? zone) => value == null
        ? l.journeyChooseDateTime
        : LocaleFormats.dateTime(locale, value, zone: zone);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draft.segments.length > 1)
            gap(
              RouteSummary(
                from: placeLabel(from),
                to: placeLabel(to),
                fromCountry: from.countryCode,
                toCountry: to.countryCode,
              ),
            ),
          if (!draft.segmentMustFly(index)) ...[
            AppSegmentedChoice<LegMode>(
              label: l.journeyModeLabel,
              selected: segment.mode,
              onSelect: enabled
                  ? (value) {
                      draft.setSegmentMode(index, value);
                      if (value.isFlight) {
                        _preselectSingleAirports(ref, draft);
                      }
                    }
                  : (_) {},
              options: [
                for (final mode in LegMode.values)
                  if (modes.contains(mode))
                    AppChoice(
                      value: mode,
                      label: legModeLabel(l, mode),
                      icon: mode.transport.icon,
                    ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
          ],

          // The one reason worth a line: Sea is missing only because the
          // owner's switch is off.
          if (draft.seaSwitchedOffFor(index))
            gap(
              HintLine(
                text: l.routeSeaSwitchedOff,
                icon: Icons.directions_boat_outlined,
              ),
            ),
          if (seaProblem != null)
            gap(
              KeyedSubtree(
                key: anchors.key('leg-$index-sea'),
                child: InfoNotice(
                  message: seaRefusalCopy(l, seaProblem),
                  tone: StatusTone.bad,
                  icon: Icons.directions_boat_filled_rounded,
                ),
              ),
            ),
          if (gated?.stopsAreTheSamePlace ?? false)
            gap(
              InfoNotice(
                message: l.routeStopSameAsPrevious,
                tone: StatusTone.bad,
                icon: Icons.error_outline_rounded,
              ),
            ),
          if (gated?.needsAirports ?? false)
            gap(
              InfoNotice(
                message: l.routeFlightAirportsRequired,
                tone: StatusTone.bad,
                icon: Icons.flight_takeoff_rounded,
              ),
            ),
          for (final stop in airports)
            if (draft.stops[stop].airport == null) airport(stop),

          if (isFlight)
            KeyedSubtree(
              key: anchors.key('leg-$index-flight'),
              child: AppTextField(
                label: l.journeyFlightNumber,
                controller: segment.flightNumber,
                focusNode: anchors.focusNode('leg-$index-flight'),
                hint: l.journeyFlightNumberHint,
                isRequired: true,
                enabled: enabled,
                textCapitalization: TextCapitalization.characters,
                errorText: gated?.flightNumber,
                onChanged: (_) => draft.touch(),
              ),
            ),

          if (index > 0 && _previousArrival != null)
            gap(
              _ChipRow(
                label: l.routeLeavesAfterArriving,
                enabled: enabled,
                chips: [
                  for (final gap in journeyTransferChips)
                    _ChipChoice(
                      label: gap == Duration.zero
                          ? l.routeTransferOnArrival
                          : formatDuration(context, gap),
                      selected: _transfer == gap,
                      onTap: () => draft.setSegmentTransfer(index, gap),
                    ),
                ],
                otherSelected:
                    _transfer != null &&
                    !_transfer!.isNegative &&
                    !journeyTransferChips.contains(_transfer),
                onOther: () => _pickOtherDuration(context, transfer: true),
              ),
            ),

          AppRowCard(
            children: [
              KeyedSubtree(
                key: anchors.key('leg-$index-depart'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PlaceRow(
                      countryCode: from.countryCode,
                      icon: segment.displayMode.icon,
                      title: time(segment.departAt, _departureZone),
                      subtitle: l.journeyLeaves(from.name),
                      errorText: departError,
                      editable: true,
                      onTap: enabled
                          ? () => _pickTime(context, arrival: false)
                          : null,
                    ),
                    // The red departure error says what is wrong; this is
                    // the fix.
                    if (draft.departsBeforePreviousArrival(index))
                      AppButton(
                        label: l.routeRecalculateAction,
                        variant: AppButtonVariant.tertiary,
                        onPressed: enabled
                            ? () {
                                final moved = draft.rescheduleFrom(index);
                                AppSnack.info(
                                  context,
                                  l.routeRecalculateDone(moved),
                                );
                              }
                            : null,
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
                child: Column(
                  children: [
                    Text(
                      switch (segment.mode) {
                        LegMode.flight => l.journeyHowLongFlight,
                        LegMode.drive => l.journeyHowLongDrive,
                        LegMode.sea => l.journeyHowLongSea,
                      },
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Row(
                      children: [
                        RoundIconButton(
                          icon: Icons.remove_rounded,
                          label: l.journeyShorter,
                          onPressed:
                              enabled &&
                                  length != null &&
                                  length > const Duration(minutes: 30)
                              ? () => _stepDuration(-1)
                              : null,
                        ),
                        Expanded(
                          child: Semantics(
                            button: true,
                            child: InkWell(
                              onTap: enabled
                                  ? () => _pickOtherDuration(
                                      context,
                                      transfer: false,
                                    )
                                  : null,
                              borderRadius: AppRadius.rSm,
                              child: Container(
                                constraints: AppSpace.tapConstraints,
                                alignment: Alignment.center,
                                child: Text(
                                  length == null
                                      ? l.journeyChooseDuration
                                      : _durationWords(context, length),
                                  textAlign: TextAlign.center,
                                  style: length == null
                                      ? Theme.of(
                                          context,
                                        ).textTheme.titleSmall?.copyWith(
                                          color: context.colors.info,
                                        )
                                      : AppTypography.money(
                                          context,
                                          size: AppTypography.page,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        RoundIconButton(
                          icon: Icons.add_rounded,
                          label: l.journeyLonger,
                          onPressed: enabled ? () => _stepDuration(1) : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              KeyedSubtree(
                key: anchors.key('leg-$index-arrive'),
                child: _PlaceRow(
                  countryCode: to.countryCode,
                  icon: Icons.flag_outlined,
                  title: time(segment.arriveAt, _arrivalZone),
                  subtitle: isFlight
                      ? l.journeyLands(to.name)
                      : l.journeyArrivesIn(to.name),
                  errorText: arriveError,
                  editable: segment.arriveAt == null,
                  onTap: enabled
                      ? () => _pickTime(context, arrival: true)
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          for (final stop in airports)
            if (draft.stops[stop].airport != null) airport(stop),
          if (!isFlight)
            HintLine(
              text: isSea ? l.routeSeaTicketNote : l.proofDriveNotRequired,
              icon: isSea
                  ? Icons.directions_boat_outlined
                  : Icons.directions_car_outlined,
            ),
        ],
      ),
    );
  }
}

/// "3 hours", else the short form for the odd half hour.
String _durationWords(BuildContext context, Duration length) =>
    length.inMinutes % 60 == 0
    ? L.of(context).journeyHours(length.inHours)
    : formatDuration(context, length);

/// One row of tappable durations followed by "Other", under its own small
/// label. The chips wrap, so a 360 px phone in Arabic never overflows.
class _ChipRow extends StatelessWidget {
  const _ChipRow({
    required this.label,
    required this.chips,
    required this.otherSelected,
    required this.onOther,
    required this.enabled,
  });

  final String label;
  final List<_ChipChoice> chips;
  final bool otherSelected;
  final VoidCallback onOther;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.colors.textSecondary),
        ),
        const SizedBox(height: AppSpace.xs),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.xs,
          children: [
            for (final chip in chips)
              ChoiceChip(
                label: Text(chip.label),
                selected: chip.selected,
                onSelected: enabled ? (_) => chip.onTap() : null,
              ),
            ChoiceChip(
              label: Text(l.routeOther),
              selected: otherSelected,
              onSelected: enabled ? (_) => onOther() : null,
            ),
          ],
        ),
      ],
    );
  }
}

class _ChipChoice {
  const _ChipChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
}

/// Hours and minutes for a duration a chip list does not offer. Minutes move
/// in fives; a journey time of zero is not a journey, so it cannot be picked.
class _OtherDurationSheet extends StatefulWidget {
  const _OtherDurationSheet({
    required this.title,
    required this.maxHours,
    required this.allowZero,
    required this.initial,
  });

  final String title;
  final int maxHours;
  final bool allowZero;
  final Duration? initial;

  @override
  State<_OtherDurationSheet> createState() => _OtherDurationSheetState();
}

class _OtherDurationSheetState extends State<_OtherDurationSheet> {
  late int _hours = _bounded(widget.initial?.inHours ?? 0, widget.maxHours);
  late int _minutes = _stepped((widget.initial?.inMinutes ?? 0) % 60);

  static int _bounded(int value, int max) =>
      value < 0 ? 0 : (value > max ? max : value);

  /// The sheet offers fives; an arbitrary saved gap snaps down to one.
  static int _stepped(int minutes) => minutes - minutes % 5;

  Duration get _total => Duration(hours: _hours, minutes: _minutes);

  Future<void> _pickNumber({
    required String title,
    required int max,
    required int step,
    required int selected,
    required ValueChanged<int> onPicked,
  }) async {
    final picked = await showAppSheet<int>(
      context,
      builder: (_) => AppChoiceSheet<int>(
        title: title,
        selected: selected,
        options: [
          for (var value = 0; value <= max; value += step)
            AppSheetOption(value: value, label: '$value'),
        ],
      ),
    );
    if (picked != null) onPicked(picked);
  }

  Future<void> _pickHours() => _pickNumber(
    title: L.of(context).routeHoursLabel,
    max: widget.maxHours,
    step: 1,
    selected: _hours,
    onPicked: (value) => setState(() => _hours = value),
  );

  Future<void> _pickMinutes() => _pickNumber(
    title: L.of(context).routeMinutesLabel,
    max: 55,
    step: 5,
    selected: _minutes,
    onPicked: (value) => setState(() => _minutes = value),
  );

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppSheet(
      title: widget.title,
      footer: AppButton(
        label: l.actionDone,
        onPressed: _total == Duration.zero && !widget.allowZero
            ? null
            : () => Navigator.of(context).pop(_total),
      ),
      child: Row(
        children: [
          Expanded(
            child: AppSelectField(
              label: l.routeHoursLabel,
              placeholder: '0',
              value: '$_hours',
              onTap: _pickHours,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: AppSelectField(
              label: l.routeMinutesLabel,
              placeholder: '00',
              value: _minutes.toString().padLeft(2, '0'),
              onTap: _pickMinutes,
            ),
          ),
        ],
      ),
    );
  }
}

/// The traveller-facing name of a mode. Admin screens say "Sea"; travellers
/// say what they board.
String legModeLabel(L l, LegMode mode) => switch (mode) {
  LegMode.flight => l.journeyModeFlight,
  LegMode.drive => l.journeyModeDrive,
  LegMode.sea => l.journeyModeSea,
};

/// Why the server would refuse this ferry leg, in words a traveller can act on.
String seaRefusalCopy(L l, SeaRefusal refusal) => switch (refusal) {
  SeaRefusal.switchedOff => l.routeSeaRefusedSwitchedOff,
  SeaRefusal.noCrossing => l.routeSeaRefusedNoCrossing,
  SeaRefusal.notPortCity => l.routeSeaRefusedNotPort,
};

// ---------------------------------------------------------------------------
// Shared bits
// ---------------------------------------------------------------------------

/// Picks a journey time on the clock of [zone], and returns the instant that
/// wall time means there. Without a zone the phone's own clock stands in.
Future<DateTime?> pickJourneyDateTime(
  BuildContext context,
  DateTime? initial, {
  String? zone,
}) async {
  final now = DateTime.now();
  final seed = (initial == null || initial.isBefore(now)) ? now : initial;
  final wallSeed = PlaceClock.wall(zone, seed);
  final firstDate = PlaceClock.today(zone, now);

  final date = await showDatePicker(
    context: context,
    initialDate: wallSeed,
    firstDate: firstDate,
    lastDate: firstDate.add(const Duration(days: 365)),
  );
  if (date == null || !context.mounted) return null;

  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(wallSeed),
  );
  if (time == null) return null;

  return PlaceClock.instant(
    zone,
    DateTime(date.year, date.month, date.day, time.hour, time.minute),
  );
}
