/// The route part of the journey form: the stops and legs, the ferry lines
/// they depend on, and what the traveller carries.
///
/// Shared by the create and edit screens so the two can never drift apart. This
/// widget owns the one thing neither screen should: getting the server's ferry
/// lines into the [JourneyRouteDraft] and telling the traveller, plainly, when
/// they could not be had.
///
/// The ferry lines are deliberately a separate read. When it fails the editor
/// keeps working for flight and road legs and a notice says Sea is not
/// available right now, with a button to try again; a failed list never
/// blocks the form and never turns a ferry leg the traveller already has into
/// something else.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../design/components/forms.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/journey.dart' show ParcelSizeLimit;
import '../../domain/transport_rules.dart';
import '../../l10n/app_localizations.dart';
import '../requests/request_labels.dart' show itemCategoryLabel;
import 'journey_route_draft.dart';
import 'journey_route_editor.dart';

class JourneyRouteSection extends ConsumerStatefulWidget {
  const JourneyRouteSection({
    required this.draft,
    required this.enabled,
    required this.showErrors,
    this.validateFutureDepartures = false,
    super.key,
  });

  final JourneyRouteDraft draft;
  final bool enabled;
  final bool showErrors;
  final bool validateFutureDepartures;

  @override
  ConsumerState<JourneyRouteSection> createState() =>
      _JourneyRouteSectionState();
}

class _JourneyRouteSectionState extends ConsumerState<JourneyRouteSection> {
  @override
  void initState() {
    super.initState();
    // Fires now with whatever is cached and again when the answer changes. The
    // draft only records the list; it never rewrites a leg because of it.
    ref.listenManual(
      seaCrossingsProvider,
      (_, next) => widget.draft.setSeaCrossings(next.value),
      fireImmediately: true,
    );
  }

  /// Sea matters only where a ferry could be chosen or already is, so the
  /// failure notice stays quiet for a route that is entirely European road.
  bool _seaCouldMatter(JourneyRouteDraft draft) {
    final stops = draft.stops;
    for (var i = 0; i < draft.segments.length; i++) {
      if (draft.segments[i].mode.isSea) return true;
      if (flightIsRequired(
        stops[i].place.countryCode,
        stops[i + 1].place.countryCode,
      )) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final crossings = ref.watch(seaCrossingsProvider);
    final failed = crossings.hasError && !crossings.hasValue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.routeStopsTitle, subtitle: l.routeStopsHelp),
        ListenableBuilder(
          listenable: widget.draft,
          builder: (context, _) => failed && _seaCouldMatter(widget.draft)
              ? Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.lg),
                  child: InfoNotice(
                    title: l.routeSeaLinesFailedTitle,
                    message: l.routeSeaLinesFailedBody,
                    tone: StatusTone.waiting,
                    icon: Icons.directions_boat_outlined,
                    actionLabel: l.actionRetry,
                    onAction: crossings.isLoading
                        ? null
                        : () => ref.invalidate(seaCrossingsProvider),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        JourneyRouteEditor(
          draft: widget.draft,
          enabled: widget.enabled,
          showErrors: widget.showErrors,
          validateFutureDepartures: widget.validateFutureDepartures,
        ),
        ListenableBuilder(
          listenable: widget.draft,
          builder: (context, _) => widget.draft.stops.length >= 3
              ? _RoutesSection(draft: widget.draft, enabled: widget.enabled)
              : const SizedBox.shrink(),
        ),
        ListenableBuilder(
          listenable: widget.draft,
          builder: (context, _) => widget.draft.stops.length >= 2
              ? _CarrySection(draft: widget.draft, enabled: widget.enabled)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// Which pickup → drop-off routes this trip offers.
///
/// Only asked of a trip with a stop in the middle: with two stops there is one
/// route and nothing to decide. Everything is on until a pair is switched off,
/// and the last pair on cannot be switched off — a trip that carries nothing
/// is not a trip.
class _RoutesSection extends StatelessWidget {
  const _RoutesSection({required this.draft, required this.enabled});

  final JourneyRouteDraft draft;
  final bool enabled;

  static String _presetLabel(L l, RoutePreset preset) => switch (preset) {
    RoutePreset.all => l.routePresetAll,
    RoutePreset.international => l.routePresetInternational,
    RoutePreset.finalDestination => l.routePresetFinalDestination,
    RoutePreset.custom => l.routePresetCustom,
  };

  /// "Jijel — Drive — Algiers — Flight — Paris", from the stops and the mode
  /// chosen for each leg between them.
  static String _itinerary(L l, JourneyRouteDraft draft) {
    final stops = draft.stops;
    final parts = <String>[];
    for (var i = 0; i < stops.length; i++) {
      if (i > 0) parts.add(legModeLabel(l, draft.segments[i - 1].mode));
      parts.add(placeLabel(stops[i].place));
    }
    return parts.join(' — ');
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final stops = draft.stops;
        final total = draft.routePairCount;
        final on = draft.enabledRouteCount;
        final preset = draft.routePreset;
        final lastPairLocked = enabled && on <= 1;
        final presets = [
          RoutePreset.all,
          // A preset that would change nothing is not offered.
          if (draft.hasInternationalPair && draft.internationalPairCount < total)
            RoutePreset.international,
          if (draft.finalDestinationPairCount < total)
            RoutePreset.finalDestination,
          RoutePreset.custom,
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: l.routeOfferedTitle,
              subtitle: l.routeOfferedHelp,
            ),
            Text(
              _itinerary(l, draft),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpace.md),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              children: [
                for (final choice in presets)
                  ChoiceChip(
                    label: Text(_presetLabel(l, choice)),
                    selected: preset == choice,
                    // Custom is where the form lands; choosing it again is
                    // not an instruction to change anything.
                    onSelected: !enabled
                        ? null
                        : choice == RoutePreset.custom
                        ? (_) {}
                        : (_) => draft.applyRoutePreset(choice),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            for (var i = 0; i < stops.length; i++)
              for (var j = i + 1; j < stops.length; j++)
                AppCheckTile(
                  value: draft.routeEnabled(i, j),
                  title:
                      '${placeLabel(stops[i].place)} → '
                      '${placeLabel(stops[j].place)}',
                  subtitle:
                      stops[i].place.countryCode.toUpperCase() ==
                          stops[j].place.countryCode.toUpperCase()
                      ? l.routePairDomestic
                      : l.routePairInternational,
                  onChanged:
                      !enabled || (lastPairLocked && draft.routeEnabled(i, j))
                      ? (_) {}
                      : (value) =>
                            draft.setRouteEnabled(i, j, enabled: value),
                ),
            if (lastPairLocked)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Text(
                  l.routeLastPairLocked,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            const SizedBox(height: AppSpace.xs),
            Text(
              l.routeSummaryOn(on, total),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What the traveller will and will not take.
///
/// Everything is on by default, so the section only asks for a decision when
/// someone wants to refuse something. The last remaining category cannot be
/// switched off: a journey that takes nothing is not a journey.
class _CarrySection extends StatelessWidget {
  const _CarrySection({required this.draft, required this.enabled});

  final JourneyRouteDraft draft;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final last =
            draft.refusedCategories.length >= carryableCategories.length - 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: l.routeCarryTitle, subtitle: l.routeCarryHelp),
            for (final category in carryableCategories)
              _CarryTile(
                category: category,
                carries: !draft.refusedCategories.contains(category),
                // The one category left on cannot be turned off.
                locked:
                    enabled &&
                    last &&
                    !draft.refusedCategories.contains(category),
                enabled: enabled,
                draft: draft,
                label: itemCategoryLabel(l, category),
              ),
            AppCheckTile(
              value: draft.acceptsFragile,
              title: l.routeCarryFragile,
              onChanged: enabled ? draft.setAcceptsFragile : (_) {},
            ),
            const SizedBox(height: AppSpace.md),
            AppSegmentedChoice<ParcelSizeLimit>(
              label: l.routeMaxParcelLabel,
              selected: draft.maxParcelSize,
              onSelect: enabled ? draft.setMaxParcelSize : (_) {},
              options: [
                AppChoice(
                  value: ParcelSizeLimit.small,
                  label: l.requestSizeSmall,
                ),
                AppChoice(
                  value: ParcelSizeLimit.medium,
                  label: l.requestSizeMedium,
                ),
                AppChoice(
                  value: ParcelSizeLimit.any,
                  label: l.routeMaxParcelAny,
                ),
              ],
              helper: switch (draft.maxParcelSize) {
                ParcelSizeLimit.small => l.requestSizeSmallHelp,
                ParcelSizeLimit.medium => l.requestSizeMediumHelp,
                ParcelSizeLimit.any => l.routeMaxParcelAnyHelp,
              },
            ),
            if (last)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Text(
                  l.routeCarryLastOne,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CarryTile extends StatelessWidget {
  const _CarryTile({
    required this.category,
    required this.carries,
    required this.locked,
    required this.enabled,
    required this.draft,
    required this.label,
  });

  final ItemCategory category;
  final bool carries;
  final bool locked;
  final bool enabled;
  final JourneyRouteDraft draft;
  final String label;

  @override
  Widget build(BuildContext context) => AppCheckTile(
    value: carries,
    title: label,
    onChanged: !enabled || locked
        ? (_) {}
        : (value) => draft.setCarries(category, carries: value),
  );
}
