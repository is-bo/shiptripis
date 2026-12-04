/// The two route steps of the journey form.
///
/// **Step 1 — where are you going?** The two ends, then one question: direct,
/// or with stops on the way. Only a traveller who says "with stops" sees the
/// stop list, and the list holds the stops *between* the ends — adding one,
/// moving one, removing one. Choosing Direct with stops on the way asks first,
/// then removes them.
///
/// **Step 2 — transport and times.** The same rail the whole product uses for
/// a route: each stop read-only, each leg editable between them. A leg that
/// must fly asks for its airports here, and a single-airport city is chosen
/// for it; the mode chips, the departure and arrival with their duration and
/// transfer chips, the flight number and the ferry refusals are the ones the
/// old single-page editor had.
///
/// Capacity is not on this step. The owner said it should work with where the
/// traveller carries from and to, so it is asked once for the whole trip on
/// its own step.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/transport_rules.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart' show formatDuration;
import '../common/traveler_candidate_card.dart' show modeAccentColor;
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

class JourneyRouteStep extends ConsumerStatefulWidget {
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

  @override
  ConsumerState<JourneyRouteStep> createState() => _JourneyRouteStepState();
}

class _JourneyRouteStepState extends ConsumerState<JourneyRouteStep> {
  /// Whether the traveller asked for stops on the way while the route still
  /// has only its two ends. Once a stop exists the draft answers it; before
  /// that, this is what makes the add button appear.
  late bool _withStops = widget.draft.stops.length > 2;

  JourneyRouteDraft get _draft => widget.draft;

  Future<void> _pickEndpoint({required bool isOrigin}) async {
    final l = L.of(context);
    final picked = await context.pickCanonicalPlace(
      title: isOrigin ? l.journeyFrom : l.journeyTo,
    );
    if (picked == null || !mounted) return;
    if (isOrigin) {
      _draft.setOrigin(picked);
    } else {
      _draft.setDestination(picked);
    }
  }

  Future<void> _changeStop(int index) async {
    final l = L.of(context);
    final picked = await context.pickCanonicalPlace(
      title: l.routeChangeStopTitle,
      current: _draft.stops[index].place,
    );
    if (picked == null || !mounted) return;
    _draft.setStop(index, picked);
  }

  Future<void> _insertAfter(int index) async {
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeAddStopTitle,
    );
    if (picked == null || !mounted) return;
    _draft.insertStopAfter(index, picked);
  }

  Future<void> _continueTrip() async {
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeContinueTrip,
    );
    if (picked == null || !mounted) return;
    _draft.appendStop(picked);
  }

  /// Direct means two stops. With stops in between it asks first — removing
  /// them discards times and airports the traveller already set.
  Future<void> _chooseDirect() async {
    final l = L.of(context);
    final count = _draft.stops.length - 2;
    if (count > 0) {
      final confirmed = await confirmAction(
        context,
        title: l.journeyRouteDirectTitle,
        body: l.journeyRouteRemoveStops(count),
        confirmLabel: l.journeyRouteRemoveStopsAction,
        isDestructive: true,
      );
      if (!confirmed || !mounted) return;
      while (_draft.stops.length > 2) {
        _draft.removeStop(1);
      }
    }
    if (mounted) setState(() => _withStops = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListenableBuilder(
      listenable: _draft,
      builder: (context, _) {
        final stops = _draft.stops;
        final withStops = _withStops || stops.length > 2;
        final from = stops.isEmpty ? null : stops.first.place;
        final to = stops.length < 2 ? null : stops.last.place;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: l.journeyRouteWhere,
              subtitle: l.routeStopsHelp,
            ),
            KeyedSubtree(
              key: widget.anchors.key('from'),
              child: AppSelectField(
                label: l.journeyFrom,
                placeholder: l.locationSearchTitle,
                icon: Icons.trip_origin_rounded,
                isRequired: true,
                enabled: widget.enabled,
                value: from == null ? null : placeLabel(from),
                secondary: from == null ? null : placeContext(context, from),
                errorText: widget.showErrors && from == null
                    ? l.validationRequired
                    : null,
                onTap: () => _pickEndpoint(isOrigin: true),
              ),
            ),
            const SizedBox(height: AppSpace.md),
            KeyedSubtree(
              key: widget.anchors.key('to'),
              child: AppSelectField(
                label: l.journeyTo,
                placeholder: l.locationSearchTitle,
                icon: Icons.place_outlined,
                isRequired: true,
                enabled: widget.enabled && stops.isNotEmpty,
                value: to == null ? null : placeLabel(to),
                secondary: to == null ? null : placeContext(context, to),
                errorText: widget.showErrors && to == null
                    ? l.validationRequired
                    : null,
                onTap: () => _pickEndpoint(isOrigin: false),
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            AppSegmentedChoice<bool>(
              label: l.journeyRouteQuestion,
              selected: withStops,
              enabled: widget.enabled,
              onSelect: (value) =>
                  value ? setState(() => _withStops = true) : _chooseDirect(),
              options: [
                AppChoice(
                  value: false,
                  label: l.journeyRouteDirect,
                  icon: Icons.arrow_forward_rounded,
                ),
                AppChoice(
                  value: true,
                  label: l.journeyRouteWithStops,
                  icon: Icons.alt_route_rounded,
                ),
              ],
            ),
            if (withStops && stops.length >= 2) ...[
              const SizedBox(height: AppSpace.lg),
              if (_draft.canAddStop)
                _AddStopButton(
                  label: l.routeAddStopHere,
                  onPressed: () => _insertAfter(0),
                ),
              for (var i = 1; i < stops.length - 1; i++) ...[
                KeyedSubtree(
                  key: widget.anchors.key('stop-$i'),
                  child: _WayStopRow(
                    stop: stops[i],
                    enabled: widget.enabled,
                    showErrors:
                        widget.showErrors &&
                        _draft
                            .issuesFor(i - 1, routeCopyOf(context))
                            .stopsAreTheSamePlace,
                    canMoveEarlier: _draft.isIntermediate(i - 1),
                    canMoveLater: _draft.isIntermediate(i + 1),
                    onChange: () => _changeStop(i),
                    onMoveEarlier: () =>
                        _draft.moveStop(i, earlier: true),
                    onMoveLater: () => _draft.moveStop(i, earlier: false),
                    onRemove: () => _draft.removeStop(i),
                  ),
                ),
                if (_draft.canAddStop)
                  _AddStopButton(
                    label: l.routeAddStopHere,
                    onPressed: () => _insertAfter(i),
                  ),
              ],
              if (!_draft.canAddStop) ...[
                const SizedBox(height: AppSpace.md),
                InfoNotice(
                  message: l.journeyMaxLegsReached,
                  tone: StatusTone.waiting,
                  icon: Icons.linear_scale_rounded,
                ),
              ] else
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppButton(
                    label: l.routeContinueTrip,
                    icon: Icons.add_rounded,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
                    onPressed: widget.enabled ? _continueTrip : null,
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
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
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: [
                l.routeStopLabel,
                placeSemanticLabel(context, stop.place),
                if (stop.airport != null)
                  placeSemanticLabel(context, stop.airport!),
              ].join(', '),
              onTap: enabled ? onChange : null,
              child: ExcludeSemantics(
                child: InkWell(
                  onTap: enabled ? onChange : null,
                  borderRadius: AppRadius.rSm,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpace.xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.routeStopLabel,
                          style: text.labelSmall?.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                        const SizedBox(height: AppSpace.xxs),
                        Text(_stopTitle(stop), style: text.titleSmall),
                        const SizedBox(height: AppSpace.xxs),
                        Text(
                          placeContext(context, stop.place),
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        if (showErrors)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.xs),
                            child: Text(
                              l.routeStopSameAsPrevious,
                              style: text.bodySmall?.copyWith(color: c.danger),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          AppIconButton(
            icon: Icons.arrow_upward_rounded,
            label: l.routeMoveStopEarlier,
            onPressed: enabled && canMoveEarlier ? onMoveEarlier : null,
          ),
          AppIconButton(
            icon: Icons.arrow_downward_rounded,
            label: l.routeMoveStopLater,
            onPressed: enabled && canMoveLater ? onMoveLater : null,
          ),
          AppIconButton(
            icon: Icons.close_rounded,
            label: l.routeRemoveStop,
            onPressed: enabled ? onRemove : null,
          ),
        ],
      ),
    );
  }
}

class _AddStopButton extends StatelessWidget {
  const _AddStopButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: AppButton(
      label: label,
      icon: Icons.add_rounded,
      variant: AppButtonVariant.tertiary,
      expand: false,
      onPressed: onPressed,
    ),
  );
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
    final l = L.of(context);
    final draft = widget.draft;
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < draft.stops.length; i++) ...[
              _LegStopRow(
                draft: draft,
                index: i,
                enabled: widget.enabled,
                anchors: widget.anchors,
              ),
              if (i < draft.segments.length)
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
            if (!draft.canAddStop) ...[
              const SizedBox(height: AppSpace.md),
              InfoNotice(
                message: l.journeyMaxLegsReached,
                tone: StatusTone.waiting,
                icon: Icons.linear_scale_rounded,
              ),
            ],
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

/// One stop on the rail, read-only: its name, how it is reached, and how long
/// the traveller waits there.
class _LegStopRow extends StatelessWidget {
  const _LegStopRow({
    required this.draft,
    required this.index,
    required this.enabled,
    required this.anchors,
  });

  final JourneyRouteDraft draft;
  final int index;
  final bool enabled;
  final JourneyAnchors anchors;

  bool get _isFirst => index == 0;
  bool get _isLast => index == draft.stops.length - 1;

  Future<void> _chooseAirport(BuildContext context) async {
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
    if (picked == null) return;
    draft.setStopAirport(index, picked);
  }

  String _roleLabel(L l) {
    if (_isFirst) return l.journeyFrom;
    if (_isLast) return l.journeyTo;
    return l.routeStopLabel;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final stop = draft.stops[index];

    return _RailRow(
      isFirst: _isFirst,
      isLast: _isLast && draft.segments.length == index,
      node: _StopNode(
        colour: _isFirst || _isLast ? c.brandInk : c.textTertiary,
        isEndpoint: _isFirst || _isLast,
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _roleLabel(l),
              style: text.labelSmall?.copyWith(color: c.textTertiary),
            ),
            const SizedBox(height: AppSpace.xxs),
            Text(_stopTitle(stop), style: text.titleSmall),
            const SizedBox(height: AppSpace.xxs),
            Text(
              placeContext(context, stop.place),
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
            if (_showsAirport(draft, index)) ...[
              const SizedBox(height: AppSpace.sm),
              KeyedSubtree(
                key: anchors.key('stop-$index-airport'),
                child: _AirportPrompt(
                  stop: stop,
                  enabled: enabled,
                  onChoose: () => _chooseAirport(context),
                ),
              ),
            ],
            if (draft.isIntermediate(index)) _TimeHereLine(draft, index),
          ],
        ),
      ),
    );
  }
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
      padding: const EdgeInsets.only(top: AppSpace.xs),
      child: Text(
        L.of(context).routeTimeHere(formatDuration(context, gap)),
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.colors.textSecondary),
      ),
    );
  }
}

class _AirportPrompt extends StatelessWidget {
  const _AirportPrompt({
    required this.stop,
    required this.enabled,
    required this.onChoose,
  });

  final RouteStopDraft stop;
  final bool enabled;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final chosen = stop.airport;

    if (chosen != null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              l.routeAirportChosen(placeLabel(chosen)),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
          AppButton(
            label: l.routeChangeAirport,
            variant: AppButtonVariant.tertiary,
            expand: false,
            onPressed: enabled ? onChoose : null,
          ),
        ],
      );
    }

    return InfoNotice(
      title: l.routeAirportNeededTitle,
      message: l.routeAirportNeededBody(placeLabel(stop.place)),
      tone: StatusTone.action,
      icon: Icons.flight_takeoff_rounded,
      actionLabel: l.routeChooseAirport,
      onAction: enabled ? onChoose : null,
    );
  }
}

String _stopTitle(RouteStopDraft stop) {
  final airport = stop.airport;
  if (airport == null) return placeLabel(stop.place);
  final code = airport.iataCode;
  // IATA codes stay left-to-right inside an Arabic line; the design system
  // already isolates them in `placeLabel`.
  return code == null || code.isEmpty
      ? '${stop.place.name} · ${airport.name}'
      : '${stop.place.name} · $code';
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final segment = draft.segments[index];
    final copy = routeCopyOf(context);
    final issues = draft.issuesFor(
      index,
      copy,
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
    final mustFly = draft.segmentMustFly(index);
    final isFlight = segment.mode.isFlight;
    final isSea = segment.mode.isSea;
    final seaProblem = draft.seaProblemFor(index);
    final seaOff = draft.seaSwitchedOffFor(index);
    final duration = segment.duration;
    final arriveAt = segment.arriveAt;
    final departAt = segment.departAt;
    final String? modeLine;
    if (duration != null) {
      modeLine = l.routeCalculatedFrom(formatDuration(context, duration));
    } else if (departAt != null &&
        arriveAt != null &&
        arriveAt.isAfter(departAt)) {
      modeLine = l.routeEnteredByYou(
        formatDuration(context, arriveAt.difference(departAt)),
      );
    } else {
      modeLine = null;
    }
    bool differs(RouteStopDraft stop, DateTime? value) =>
        PlaceClock.differsFromDevice(stop.timeZone, value ?? DateTime.now());
    // A ferry joins cities, so its heading names the cities even when the same
    // stops carry airports for a flight on the other side.
    String end(int stop) => placeLabel(
      isSea ? draft.stops[stop].place : draft.stops[stop].endpoint,
    );

    return _RailRow(
      isFirst: false,
      isLast: false,
      node: const SizedBox(height: 0),
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.md),
        child: AppCard(
          accent: seaProblem != null ? StatusTone.bad : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    segment.displayMode.icon,
                    size: 18,
                    color: modeAccentColor(context, segment.displayMode),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      l.routeSegmentBetween(end(index), end(index + 1)),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.lg),

              if (mustFly)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.lg),
                  child: InfoNotice(
                    message: l.routeFlightOnlyExplainer,
                    icon: Icons.info_outline_rounded,
                  ),
                )
              else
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

              // The one reason worth a line: Sea is missing only because the
              // owner's switch is off.
              if (seaOff) ...[
                const SizedBox(height: AppSpace.sm),
                Text(
                  l.routeSeaSwitchedOff,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: AppSpace.lg),
              ],

              if (seaProblem != null) ...[
                KeyedSubtree(
                  key: anchors.key('leg-$index-sea'),
                  child: InfoNotice(
                    message: seaRefusalCopy(l, seaProblem),
                    tone: StatusTone.bad,
                    icon: Icons.directions_boat_filled_rounded,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
              ],

              if (gated?.stopsAreTheSamePlace ?? false) ...[
                InfoNotice(
                  message: l.routeStopSameAsPrevious,
                  tone: StatusTone.bad,
                  icon: Icons.error_outline_rounded,
                ),
                const SizedBox(height: AppSpace.lg),
              ],

              if (gated?.needsAirports ?? false) ...[
                InfoNotice(
                  message: l.routeFlightAirportsRequired,
                  tone: StatusTone.bad,
                  icon: Icons.flight_takeoff_rounded,
                ),
                const SizedBox(height: AppSpace.lg),
              ],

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
                )
              else ...[
                InfoNotice(
                  message: isSea
                      ? l.routeSeaTicketNote
                      : l.proofDriveNotRequired,
                  icon: isSea
                      ? Icons.directions_boat_outlined
                      : Icons.directions_car_outlined,
                ),
                const SizedBox(height: AppSpace.lg),
              ],

              if (index > 0 && _previousArrival != null) ...[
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
                const SizedBox(height: AppSpace.sm),
              ],

              KeyedSubtree(
                key: anchors.key('leg-$index-depart'),
                child: AppSelectField(
                  label: l.journeyDeparts,
                  placeholder: l.journeyChooseDateTime,
                  icon: Icons.schedule_rounded,
                  isRequired: true,
                  enabled: enabled,
                  value: departAt == null
                      ? null
                      : LocaleFormats.preciseDateTime(
                          locale,
                          departAt,
                          zone: _departureZone,
                        ),
                  helper: differs(_departureStop, departAt)
                      ? l.journeyLocalTime(placeLabel(_departureStop.place))
                      : null,
                  errorText: departError,
                  onTap: () => _pickTime(context, arrival: false),
                ),
              ),

              // The red departure error says what is wrong; this is the fix.
              if (draft.departsBeforePreviousArrival(index))
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppButton(
                    label: l.routeRecalculateAction,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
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
                ),

              if (departAt != null) ...[
                _ChipRow(
                  label: l.routeJourneyTime,
                  enabled: enabled,
                  chips: [
                    for (final length in journeyDurationChips[segment.mode]!)
                      _ChipChoice(
                        label: formatDuration(context, length),
                        selected: duration == length,
                        onTap: () => draft.setSegmentDuration(index, length),
                      ),
                  ],
                  otherSelected:
                      duration != null &&
                      !journeyDurationChips[segment.mode]!.contains(duration),
                  onOther: () => _pickOtherDuration(context, transfer: false),
                ),
                const SizedBox(height: AppSpace.sm),
              ],

              KeyedSubtree(
                key: anchors.key('leg-$index-arrive'),
                child: AppSelectField(
                  label: l.journeyArrives,
                  placeholder: l.journeyChooseDateTime,
                  icon: Icons.flag_outlined,
                  isRequired: true,
                  enabled: enabled,
                  helper: differs(_arrivalStop, arriveAt)
                      ? l.journeyLocalTime(placeLabel(_arrivalStop.place))
                      : l.journeyArriveHelp,
                  value: arriveAt == null
                      ? null
                      : LocaleFormats.preciseDateTime(
                          locale,
                          arriveAt,
                          zone: _arrivalZone,
                        ),
                  errorText: arriveError,
                  onTap: () => _pickTime(context, arrival: true),
                ),
              ),

              if (modeLine != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Text(
                    modeLine,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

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
// The rail
// ---------------------------------------------------------------------------

const double _railWidth = 26;

/// One row against the vertical route rail, so stops and segments read as one
/// continuous line rather than as a stack of cards.
class _RailRow extends StatelessWidget {
  const _RailRow({
    required this.isFirst,
    required this.isLast,
    required this.node,
    required this.child,
  });

  final bool isFirst;
  final bool isLast;
  final Widget node;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _railWidth,
            child: Column(
              children: [
                SizedBox(
                  height: 10,
                  child: isFirst
                      ? null
                      : Center(child: _Rail(colour: c.hairlineStrong)),
                ),
                node,
                Expanded(
                  child: isLast
                      ? const SizedBox.shrink()
                      : Center(child: _Rail(colour: c.hairlineStrong)),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.colour});

  final Color colour;

  @override
  Widget build(BuildContext context) => Container(width: 2, color: colour);
}

class _StopNode extends StatelessWidget {
  const _StopNode({required this.colour, required this.isEndpoint});

  final Color colour;
  final bool isEndpoint;

  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(
      color: isEndpoint ? colour : context.colors.surface,
      shape: BoxShape.circle,
      border: Border.all(color: colour, width: 2),
    ),
  );
}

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
