/// The stop editor.
///
/// One vertical line of stops, with the leg between each pair rendered on the
/// connector — the same motif the rest of the product uses for a route, made
/// editable. There is no separate "preview": the thing you edit *is* the
/// picture of your journey, because two renderings of one route on a phone is
/// one too many.
///
/// The affordance the old screen was missing sits between every pair of
/// stops: **Add a stop here**. Inserting Algiers between Jijel and Paris is
/// one tap on the gap it belongs in, and the destination is never taken apart
/// to reach the middle. See [JourneyRouteDraft] for why stops rather than
/// legs.
///
/// Three things this screen refuses to do quietly:
///
/// * It never offers a mode the geography cannot support. An Algeria ↔ Europe
///   segment offers a flight (and a ferry, where a line exists and the owner's
///   switch is on), and says why, rather than accepting a drive the server
///   will refuse.
/// * It never hides why Sea is missing when the only reason is the switch: one
///   line says ferry legs are off, so nobody hunts for a button that is not
///   there.
/// * It never turns a city into an airport behind the traveller's back. When
///   a segment has to fly, it asks which airport, and the stop then reads
///   "Algiers · ALG" — the city they chose, and how they leave it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class JourneyRouteEditor extends ConsumerWidget {
  const JourneyRouteEditor({
    required this.draft,
    required this.enabled,
    required this.showErrors,
    this.validateFutureDepartures = false,
    super.key,
  });

  final JourneyRouteDraft draft;
  final bool enabled;

  /// Errors stay hidden until the first submit. A form that turns red before
  /// it has been filled in teaches people to ignore red.
  final bool showErrors;
  final bool validateFutureDepartures;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);

    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final stops = draft.stops;

        if (stops.isEmpty) {
          return _EndpointField(
            label: l.journeyFrom,
            stop: null,
            enabled: enabled,
            isRequired: true,
            errorText: showErrors ? l.validationRequired : null,
            onTap: () => _pickEndpoint(context, ref, isOrigin: true),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < stops.length; i++) ...[
              _StopBlock(
                draft: draft,
                index: i,
                enabled: enabled,
                showErrors: showErrors,
              ),
              if (i < draft.segments.length)
                _SegmentBlock(
                  draft: draft,
                  index: i,
                  enabled: enabled,
                  showErrors: showErrors,
                  validateFutureDepartures: validateFutureDepartures,
                ),
            ],
            if (stops.length == 1) ...[
              const SizedBox(height: AppSpace.lg),
              _EndpointField(
                label: l.journeyTo,
                stop: null,
                enabled: enabled,
                isRequired: true,
                errorText: showErrors ? l.validationRequired : null,
                onTap: () => _pickEndpoint(context, ref, isOrigin: false),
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

  /// Asks for an endpoint the route does not have yet.
  ///
  /// Only reached before the route exists: once both ends are chosen, every
  /// stop — endpoints included — is changed from its own row on the line.
  Future<void> _pickEndpoint(
    BuildContext context,
    WidgetRef ref, {
    required bool isOrigin,
  }) async {
    final l = L.of(context);
    final picked = await context.pickCanonicalPlace(
      title: isOrigin ? l.journeyFrom : l.journeyTo,
    );
    if (picked == null) return;
    if (isOrigin) {
      draft.setOrigin(picked);
    } else {
      draft.setDestination(picked);
    }
    _preselectSingleAirports(ref, draft);
  }
}

/// Whether a flight touches stop [index] and the stop still needs an airport.
bool _stopNeedsAirport(JourneyRouteDraft draft, int index) {
  if (index < 0 || index >= draft.stops.length) return false;
  final flies = [index - 1, index]
      .where((i) => i >= 0 && i < draft.segments.length)
      .any((i) => draft.segments[i].mode.isFlight);
  if (!flies) return false;
  final stop = draft.stops[index];
  return !stop.resolvesToAirport && stop.airport == null;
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
      if (!_stopNeedsAirport(draft, index)) continue;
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
            !_stopNeedsAirport(draft, index)) {
          continue;
        }
        draft.setStopAirport(index, airports.single);
      } catch (_) {
        // The prompt still asks; a failed lookup never blocks the form.
      }
    }
  }());
}

// ---------------------------------------------------------------------------
// One stop
// ---------------------------------------------------------------------------

class _StopBlock extends ConsumerWidget {
  const _StopBlock({
    required this.draft,
    required this.index,
    required this.enabled,
    required this.showErrors,
  });

  final JourneyRouteDraft draft;
  final int index;
  final bool enabled;
  final bool showErrors;

  bool get _isFirst => index == 0;
  bool get _isLast => index == draft.stops.length - 1;

  Future<void> _change(BuildContext context, WidgetRef ref) async {
    final l = L.of(context);
    final stop = draft.stops[index];
    final picked = await context.pickCanonicalPlace(
      title: _isFirst
          ? l.journeyFrom
          : (_isLast ? l.journeyTo : l.routeChangeStopTitle),
      current: stop.place,
    );
    if (picked == null) return;
    draft.setStop(index, picked);
    _preselectSingleAirports(ref, draft);
  }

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

  Future<void> _insertAfter(BuildContext context, WidgetRef ref) async {
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeAddStopTitle,
    );
    if (picked == null) return;
    draft.insertStopAfter(index, picked);
    _preselectSingleAirports(ref, draft);
  }

  Future<void> _continueTrip(BuildContext context, WidgetRef ref) async {
    final picked = await context.pickCanonicalPlace(
      title: L.of(context).routeContinueTrip,
    );
    if (picked == null) return;
    draft.appendStop(picked);
    _preselectSingleAirports(ref, draft);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final stop = draft.stops[index];
    final isIntermediate = draft.isIntermediate(index);

    // A stop is a duplicate when it resolves to the same city as its
    // neighbour, which is not a leg — it is the same place twice.
    final duplicatesPrevious =
        showErrors &&
        index > 0 &&
        draft.issuesFor(index - 1, routeCopyOf(context)).stopsAreTheSamePlace;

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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  // The label goes on the Semantics node and so does the tap
                  // action: `excludeSemantics` discards the InkWell's action
                  // on the way up, which produces a row TalkBack announces as
                  // a button and cannot activate. Same shape as the location
                  // picker's rows.
                  child: Semantics(
                    button: true,
                    label: [
                      _roleLabel(l),
                      placeSemanticLabel(context, stop.place),
                      if (stop.airport != null)
                        placeSemanticLabel(context, stop.airport!),
                    ].join(', '),
                    onTap: enabled ? () => _change(context, ref) : null,
                    child: ExcludeSemantics(
                      child: InkWell(
                        onTap: enabled ? () => _change(context, ref) : null,
                        borderRadius: AppRadius.rSm,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpace.xs,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _roleLabel(l),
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
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (isIntermediate) ...[
                  AppIconButton(
                    icon: Icons.arrow_upward_rounded,
                    label: l.routeMoveStopEarlier,
                    onPressed: enabled && draft.isIntermediate(index - 1)
                        ? () => draft.moveStop(index, earlier: true)
                        : null,
                  ),
                  AppIconButton(
                    icon: Icons.arrow_downward_rounded,
                    label: l.routeMoveStopLater,
                    onPressed: enabled && draft.isIntermediate(index + 1)
                        ? () => draft.moveStop(index, earlier: false)
                        : null,
                  ),
                  AppIconButton(
                    icon: Icons.close_rounded,
                    label: l.routeRemoveStop,
                    onPressed: enabled ? () => draft.removeStop(index) : null,
                  ),
                ] else
                  AppIconButton(
                    icon: Icons.edit_outlined,
                    label: l.routeChangeStopTitle,
                    onPressed: enabled ? () => _change(context, ref) : null,
                  ),
              ],
            ),
            if (duplicatesPrevious)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Text(
                  l.routeStopSameAsPrevious,
                  style: text.bodySmall?.copyWith(color: c.danger),
                ),
              ),
            if (_needsAirport) ...[
              const SizedBox(height: AppSpace.sm),
              _AirportPrompt(
                stop: stop,
                enabled: enabled,
                onChoose: () => _chooseAirport(context),
              ),
            ],
            if (draft.segments.isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              _HandoverRow(
                draft: draft,
                index: index,
                enabled: enabled,
                showErrors: showErrors,
              ),
            ],
            if (isIntermediate) _TimeHereLine(draft: draft, index: index),
            if (!_isLast) ...[
              const SizedBox(height: AppSpace.sm),
              _AddStopButton(
                enabled: enabled && draft.canAddStop,
                onPressed: () => _insertAfter(context, ref),
              ),
            ],
            if (_isLast && !_isFirst && draft.canAddStop) ...[
              const SizedBox(height: AppSpace.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppButton(
                  label: l.routeContinueTrip,
                  icon: Icons.add_rounded,
                  variant: AppButtonVariant.tertiary,
                  expand: false,
                  onPressed: enabled ? () => _continueTrip(context, ref) : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Whether this stop should show the airport question, or the answer.
  ///
  /// Shown when a segment touching the stop flies and the stop is still a
  /// city; kept visible afterwards so the chosen airport can be changed. A
  /// stop that is itself an airport needs neither.
  bool get _needsAirport {
    final flies = [index - 1, index]
        .where((i) => i >= 0 && i < draft.segments.length)
        .any((i) => draft.segments[i].mode.isFlight);
    if (!flies) return false;
    final stop = draft.stops[index];
    return !stop.resolvesToAirport || stop.airport != null;
  }

  String _roleLabel(L l) {
    if (_isFirst) return l.journeyFrom;
    if (_isLast) return l.journeyTo;
    return l.routeStopLabel;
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
}

/// How long the traveller waits at an intermediate stop, once both legs
/// around it have times.
class _TimeHereLine extends StatelessWidget {
  const _TimeHereLine({required this.draft, required this.index});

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

/// The handover detail of this stop, in a line, and the way into changing it.
class _HandoverRow extends StatelessWidget {
  const _HandoverRow({
    required this.draft,
    required this.index,
    required this.enabled,
    required this.showErrors,
  });

  final JourneyRouteDraft draft;
  final int index;
  final bool enabled;
  final bool showErrors;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final stop = draft.stops[index];
    final window = draft.effectiveWindow(index);
    final windowError = showErrors
        ? draft.stopIssuesFor(index, routeCopyOf(context)).window
        : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.routeHandoverOptional,
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
                if (window != null)
                  Text(
                    l.journeyHandoverWindow(
                      LocaleFormats.preciseDateTime(
                        locale,
                        window.start,
                        zone: stop.timeZone,
                      ),
                      LocaleFormats.preciseDateTime(
                        locale,
                        window.end,
                        zone: stop.timeZone,
                      ),
                    ),
                    style: text.bodySmall?.copyWith(color: c.textTertiary),
                  ),
                if (windowError != null)
                  Text(
                    windowError,
                    style: text.bodySmall?.copyWith(color: c.danger),
                  ),
              ],
            ),
          ),
        ),
        AppButton(
          label: l.routeHandoverAction,
          variant: AppButtonVariant.tertiary,
          expand: false,
          onPressed: enabled
              ? () => showAppSheet<void>(
                  context,
                  builder: (_) => _HandoverSheet(draft: draft, index: index),
                )
              : null,
        ),
      ],
    );
  }
}

/// One stop's handover detail: an optional meeting window and an optional
/// note for the senders who will meet the traveller there.
///
/// It edits the draft directly, like every other control on this screen, so
/// closing the sheet is "Done" rather than "Save" and nothing can be half
/// applied.
class _HandoverSheet extends StatelessWidget {
  const _HandoverSheet({required this.draft, required this.index});

  final JourneyRouteDraft draft;
  final int index;

  Future<void> _pick(BuildContext context, {required bool end}) async {
    final stop = draft.stops[index];
    final window = draft.effectiveWindow(index);
    final start = stop.windowStart ?? window?.start;
    final endValue = stop.windowEnd ?? window?.end;
    final picked = await pickJourneyDateTime(
      context,
      (end ? endValue : start) ?? _suggestedTime(),
      zone: stop.timeZone,
    );
    if (picked == null) return;
    // Picking a time makes this a custom window; a quick choice's other end
    // becomes the absolute time that was on screen.
    draft.setStopWindowCustom(
      index,
      start: end ? start : picked,
      end: end ? picked : endValue,
    );
  }

  /// Where the picker opens: when the traveller gets to this stop.
  DateTime? _suggestedTime() => index > 0
      ? draft.segments[index - 1].arriveAt
      : draft.segments.first.departAt;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final stop = draft.stops[index];
    final window = draft.effectiveWindow(index);

    return AppSheet(
      title: l.routeHandoverSheetTitle(placeLabel(stop.place)),
      footer: AppButton(
        label: l.actionDone,
        onPressed: () => Navigator.of(context).pop(),
      ),
      child: ListenableBuilder(
        listenable: draft,
        builder: (context, _) {
          final issue = draft.stopIssuesFor(index, routeCopyOf(context)).window;
          final start = stop.windowStart ?? window?.start;
          final end = stop.windowEnd ?? window?.end;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.routeHandoverWindowTitle,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpace.xxs),
              Text(
                l.routeHandoverWindowHelp,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              AppSelectField(
                label: l.routeHandoverWindowFrom,
                placeholder: l.journeyChooseDateTime,
                icon: Icons.schedule_rounded,
                value: start == null
                    ? null
                    : LocaleFormats.preciseDateTime(
                        locale,
                        start,
                        zone: stop.timeZone,
                      ),
                onTap: () => _pick(context, end: false),
              ),
              AppSelectField(
                label: l.routeHandoverWindowTo,
                placeholder: l.journeyChooseDateTime,
                icon: Icons.schedule_rounded,
                value: end == null
                    ? null
                    : LocaleFormats.preciseDateTime(
                        locale,
                        end,
                        zone: stop.timeZone,
                      ),
                errorText: issue,
                onTap: () => _pick(context, end: true),
              ),
              if (stop.windowHours != null ||
                  stop.windowStart != null ||
                  stop.windowEnd != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppButton(
                    label: l.routeHandoverWindowClear,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
                    onPressed: () => draft.clearStopWindow(index),
                  ),
                ),
              const SizedBox(height: AppSpace.lg),
              AppTextField(
                label: l.routeHandoverNoteLabel,
                controller: stop.note,
                hint: l.routeHandoverNoteHint,
                helper: l.routeHandoverNoteSeen,
                maxLines: 3,
                minLines: 2,
                maxLength: maxStopNoteLength,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => draft.touch(),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AddStopButton extends StatelessWidget {
  const _AddStopButton({required this.enabled, required this.onPressed});

  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: AppButton(
      label: L.of(context).routeAddStopHere,
      icon: Icons.add_rounded,
      variant: AppButtonVariant.tertiary,
      expand: false,
      onPressed: enabled ? onPressed : null,
    ),
  );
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
  });

  final JourneyRouteDraft draft;
  final int index;
  final bool enabled;
  final bool showErrors;
  final bool validateFutureDepartures;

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
      now: validateFutureDepartures ? DateTime.now() : null,
      pastDepartureError: l.validationDateInPast,
    );
    // One capacity answers for every leg unless the traveller said the legs
    // differ, so each leg's field edits the value that will really be sent.
    final sharedIssues = draft.sharedCapacityIssues(copy);
    final capacityError = !showErrors
        ? null
        : draft.perLegCapacity
        ? issues.capacity
        : sharedIssues.capacity;
    final parcelsError = !showErrors
        ? null
        : draft.perLegCapacity
        ? issues.parcels
        : sharedIssues.parcels;
    // A time that already has a value can only still be wrong for chronology
    // or the past, so that error shows at once; a missing one waits for the
    // first submit, like every other required field.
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
          accent:
              seaProblem != null ||
                  (gated != null &&
                      (gated.needsAirports || gated.stopsAreTheSamePlace))
              ? StatusTone.bad
              : null,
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
                InfoNotice(
                  message: seaRefusalCopy(l, seaProblem),
                  tone: StatusTone.bad,
                  icon: Icons.directions_boat_filled_rounded,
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
                AppTextField(
                  label: l.journeyFlightNumber,
                  controller: segment.flightNumber,
                  hint: l.journeyFlightNumberHint,
                  isRequired: true,
                  enabled: enabled,
                  textCapitalization: TextCapitalization.characters,
                  errorText: gated?.flightNumber,
                  onChanged: (_) => draft.touch(),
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

              AppSelectField(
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

              AppSelectField(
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

              if (modeLine != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.sm),
                  child: Text(
                    modeLine,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ),

              // The shared capacity is asked once, on the first leg: one
              // controller must not drive several fields at the same time.
              if (draft.perLegCapacity || index == 0) ...[
                AppTextField(
                  label: l.journeyCapacity,
                  controller: draft.perLegCapacity
                      ? segment.capacity
                      : draft.sharedCapacity,
                  isRequired: true,
                  enabled: enabled,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  errorText: capacityError,
                  onChanged: (_) => draft.touch(),
                  unit: l.requestWeightUnit,
                ),

                _MoreCapacity(
                  // Keyed on the leg so a reorder never hands one leg's open
                  // disclosure to another.
                  key: ObjectKey(segment),
                  controller: draft.perLegCapacity
                      ? segment.parcels
                      : draft.sharedParcels,
                  enabled: enabled,
                  parcelsError: parcelsError,
                  onChanged: draft.touch,
                ),
              ],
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

/// The optional parcel limit behind a disclosure: most people only ever type
/// a weight, so it stays out of the way until asked for.
class _MoreCapacity extends StatefulWidget {
  const _MoreCapacity({
    required this.controller,
    required this.enabled,
    required this.onChanged,
    this.parcelsError,
    super.key,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? parcelsError;
  final VoidCallback onChanged;

  @override
  State<_MoreCapacity> createState() => _MoreCapacityState();
}

class _MoreCapacityState extends State<_MoreCapacity> {
  late bool _open = widget.controller.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    // An error is never left behind a closed disclosure.
    final open = _open || widget.parcelsError != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            expanded: open,
            child: AppButton(
              label: l.routeCapacityMore,
              icon: open
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              variant: AppButtonVariant.tertiary,
              expand: false,
              onPressed: () => setState(() => _open = !open),
            ),
          ),
        ),
        if (open) ...[
          Text(
            l.routeCapacityMoreHelp,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.md),
          AppTextField(
            label: l.routeParcelsLabel,
            controller: widget.controller,
            enabled: widget.enabled,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            errorText: widget.parcelsError,
            onChanged: (_) => widget.onChanged(),
          ),
        ],
      ],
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

class _EndpointField extends StatelessWidget {
  const _EndpointField({
    required this.label,
    required this.stop,
    required this.enabled,
    required this.isRequired,
    required this.errorText,
    required this.onTap,
  });

  final String label;
  final RouteStopDraft? stop;
  final bool enabled;
  final bool isRequired;
  final String? errorText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final place = stop?.place;
    return AppSelectField(
      label: label,
      placeholder: l.locationSearchTitle,
      icon: label == l.journeyFrom
          ? Icons.trip_origin_rounded
          : Icons.place_outlined,
      isRequired: isRequired,
      enabled: enabled,
      value: place == null ? null : placeLabel(place),
      secondary: place == null ? null : placeContext(context, place),
      errorText: errorText,
      onTap: onTap,
    );
  }
}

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
