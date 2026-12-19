/// The last four steps of the journey form: what you carry, how much, when
/// senders can meet you, and the review before saving.
///
/// The owner's phone test said capacity and "from where to where I carry" have
/// to work together: someone who carries from the first leg to the last should
/// not fill the capacity in twice. So capacity is asked **once** for the whole
/// trip, and a parcel only uses space on the legs it travels. The per-leg
/// switch exists for the traveller whose legs really differ, and starts from
/// the shared number.
///
/// Pickup times are optional, and say so: without a time the sender and the
/// traveller agree on one in the chat. A quick choice computes the real
/// window from the stop's own times, so a departure moved later moves the
/// window with it — and the old handover sheet's window is now always
/// removable.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart' show parcelCategoriesProvider;
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../domain/journey.dart' show ParcelSizeLimit;
import '../../domain/parcel_catalogue.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart' show formatCapacity;
import '../requests/request_labels.dart' show itemCategoryLabel;
import 'journey_form.dart';
import 'journey_route_draft.dart';
import 'journey_route_steps.dart'
    show legModeLabel, pickJourneyDateTime, routeCopyOf;

// ---------------------------------------------------------------------------
// Step 3: what you carry
// ---------------------------------------------------------------------------

class JourneyCarryStep extends ConsumerWidget {
  const JourneyCarryStep({
    required this.draft,
    required this.enabled,
    super.key,
  });

  final JourneyRouteDraft draft;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(parcelCategoriesProvider(null));
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // With two stops there is one pickup → drop-off route and nothing to
          // decide.
          if (draft.stops.length >= 3) ...[
            _RoutesSection(draft: draft, enabled: enabled),
            const SizedBox(height: AppSpace.lg),
          ],
          if (draft.stops.length >= 2)
            _CarrySection(
              draft: draft,
              enabled: enabled,
              categories: categories,
              onRetry: () => ref.invalidate(parcelCategoriesProvider(null)),
            ),
        ],
      ),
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
    final text = Theme.of(context).textTheme;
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
      if (draft.finalDestinationPairCount < total) RoutePreset.finalDestination,
      RoutePreset.custom,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.routeOfferedTitle, subtitle: l.routeOfferedHelp),
        Text(
          _itinerary(l, draft),
          style: text.bodySmall?.copyWith(color: context.colors.textSecondary),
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
                // Custom is where the form lands; choosing it again is not an
                // instruction to change anything.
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
                  ? null
                  : (value) => draft.setRouteEnabled(i, j, enabled: value),
            ),
        if (lastPairLocked)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Text(
              l.routeLastPairLocked,
              style: text.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
        const SizedBox(height: AppSpace.xs),
        Text(
          l.routeSummaryOn(on, total),
          style: text.bodySmall?.copyWith(color: context.colors.textSecondary),
        ),
      ],
    );
  }
}

/// What the traveller will and will not take.
///
/// Everything is on by default, so the section only asks for a decision when
/// someone wants to refuse something. The parent categories come from the
/// server's active catalogue: staff can add or retire one without a new build.
/// A group with children opens to its selectable items — the group tile
/// switches them all together, and a partial group reads how many stay on.
/// The last accepted item cannot be switched off: a journey that takes
/// nothing is not a journey.
class _CarrySection extends StatefulWidget {
  const _CarrySection({
    required this.draft,
    required this.enabled,
    required this.categories,
    required this.onRetry,
  });

  final JourneyRouteDraft draft;
  final bool enabled;
  final AsyncValue<List<ParcelCategory>> categories;
  final VoidCallback onRetry;

  @override
  State<_CarrySection> createState() => _CarrySectionState();
}

class _CarrySectionState extends State<_CarrySection> {
  /// Open groups, by root key, so a state change never folds what is being
  /// edited.
  final Set<String> _expanded = {};

  void _toggleGroup(String key) {
    setState(() {
      if (!_expanded.add(key)) _expanded.remove(key);
    });
  }

  /// One root: a plain tile without children, or the group tile with its
  /// disclosure and, when open, one indented tile per selectable node.
  Widget _groupTile(
    BuildContext context,
    ParcelCategory root,
    List<ParcelCategory> roots,
    int totalAccepted,
  ) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final draft = widget.draft;
    final selectable = <ParcelCategory>[
      if (root.selectable) root,
      for (final child in root.children)
        if (child.selectable) child,
    ];
    final accepted = selectable
        .where((node) => draft.carriesNode(root, node))
        .length;
    final checked = accepted > 0;
    final acceptedOutside = totalAccepted - accepted;
    final title = root.localizedLabel(locale);
    final tile = AppCheckTile(
      value: checked,
      title: title,
      subtitle: accepted > 0 && accepted < selectable.length
          ? l.routeCarryAcceptedCount(accepted, selectable.length)
          : null,
      // The group switches off only while an accepted item stays outside it;
      // it remains expandable either way.
      onChanged: !widget.enabled || (checked && acceptedOutside == 0)
          ? null
          : (value) => draft.setCarryGroup(root, value, roots),
    );
    if (root.children.isEmpty) return tile;
    final expanded = _expanded.contains(root.key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: tile),
            Semantics(
              expanded: expanded,
              child: SizedBox(
                width: AppSpace.minTapTarget,
                height: AppSpace.minTapTarget,
                child: AppIconButton(
                  icon: expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  label:
                      '${expanded ? l.a11yCollapseSection : l.a11yExpandSection}'
                      ' · $title',
                  onPressed: () => _toggleGroup(root.key),
                ),
              ),
            ),
          ],
        ),
        if (expanded)
          for (final node in selectable)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpace.xxl),
              child: AppCheckTile(
                value: draft.carriesNode(root, node),
                title: node.localizedLabel(locale),
                // The last accepted item of the whole trip stays on.
                onChanged:
                    !widget.enabled ||
                        (draft.carriesNode(root, node) && totalAccepted <= 1)
                    ? null
                    : (value) => draft.setCarryNode(root, node, value, roots),
              ),
            ),
      ],
    );
  }

  /// Without the catalogue the helper names the raw refusals only; accepted
  /// exceptions inside a refused group are shown on their own line.
  List<Widget> _unavailableRefusals(
    BuildContext context,
    List<ParcelCategory> roots,
  ) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final draft = widget.draft;
    final refused = refusedCategoryLabels(
      refusedKeys: draft.refusedCategories,
      roots: roots,
      locale: locale,
      legacyLabel: (category) => itemCategoryLabel(l, category),
      exceptions: draft.categoryExceptions,
    );
    final accepted = [
      for (final entry in draft.categoryExceptions.entries)
        if (entry.value) entry.key,
    ];
    final style = Theme.of(context).textTheme.bodyMedium;
    return [
      if (refused.isNotEmpty) ...[
        const SizedBox(height: AppSpace.sm),
        Text(l.journeyCarryRefuses(refused.join(', ')), style: style),
      ],
      if (accepted.isNotEmpty) ...[
        const SizedBox(height: AppSpace.xs),
        Text(
          l.journeyCarryAcceptedExceptions(accepted.join(', ')),
          style: style,
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final draft = widget.draft;
    final categories = widget.categories;
    final roots = categories.value ?? const <ParcelCategory>[];
    final hasCatalogue = roots.isNotEmpty;
    final totalAccepted = draft.acceptedCount(roots);
    final last = hasCatalogue && totalAccepted <= 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.routeCarryTitle, subtitle: l.routeCarryHelp),
        if (hasCatalogue) ...[
          if (categories.hasError) ...[
            InlineFailure(error: categories.error, onRetry: widget.onRetry),
            const SizedBox(height: AppSpace.md),
          ],
          for (final root in roots)
            _groupTile(context, root, roots, totalAccepted),
        ] else ...[
          _CategoriesUnavailable(
            categories: categories,
            onRetry: widget.onRetry,
          ),
          // A saved refusal is never hidden, even while the catalogue is
          // missing: it stays in the draft and will still be sent.
          ..._unavailableRefusals(context, roots),
        ],
        AppCheckTile(
          value: draft.acceptsFragile,
          title: l.routeCarryFragile,
          onChanged: widget.enabled ? draft.setAcceptsFragile : null,
        ),
        const SizedBox(height: AppSpace.md),
        AppSegmentedChoice<ParcelSizeLimit>(
          label: l.routeMaxParcelLabel,
          selected: draft.maxParcelSize,
          enabled: widget.enabled,
          onSelect: draft.setMaxParcelSize,
          options: [
            AppChoice(value: ParcelSizeLimit.small, label: l.requestSizeSmall),
            AppChoice(
              value: ParcelSizeLimit.medium,
              label: l.requestSizeMedium,
            ),
            AppChoice(value: ParcelSizeLimit.any, label: l.routeMaxParcelAny),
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
  }
}

/// The loading, failed and empty states of the parent-category read. None of
/// them blocks the rest of "what I carry" or clears a saved refusal.
class _CategoriesUnavailable extends StatelessWidget {
  const _CategoriesUnavailable({
    required this.categories,
    required this.onRetry,
  });

  final AsyncValue<List<ParcelCategory>> categories;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (categories.hasError) {
      final copy = describeFailure(context, categories.error);
      return InfoNotice(
        title: copy.title,
        message: copy.body,
        tone: copy.tone,
        icon: copy.icon,
        actionLabel: l.actionRetry,
        onAction: onRetry,
      );
    }
    if (categories.hasValue) {
      // A successful but empty catalogue has nothing to switch on or off.
      return AppEmptyState(
        title: l.stateUnexpectedTitle,
        body: l.stateUnexpectedBody,
        icon: Icons.error_outline_rounded,
        actionLabel: l.actionRetry,
        onAction: onRetry,
        compact: true,
      );
    }
    return const SkeletonCardList(count: 2);
  }
}

// ---------------------------------------------------------------------------
// Step 4: capacity
// ---------------------------------------------------------------------------

class JourneyCapacityStep extends StatelessWidget {
  const JourneyCapacityStep({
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
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final copy = routeCopyOf(context);
        final shared = draft.sharedCapacityIssues(copy);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: l.journeyCapacityTitle,
              subtitle: l.journeyCapacityHelp,
            ),
            if (!draft.perLegCapacity) ...[
              KeyedSubtree(
                key: anchors.key('shared-capacity'),
                child: AppTextField(
                  label: l.journeyCapacity,
                  controller: draft.sharedCapacity,
                  focusNode: anchors.focusNode('shared-capacity'),
                  isRequired: true,
                  enabled: enabled,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  errorText: showErrors ? shared.capacity : null,
                  onChanged: (_) => draft.touch(),
                  unit: l.requestWeightUnit,
                ),
              ),
              _MoreCapacity(
                key: const ValueKey('shared-more-capacity'),
                controller: draft.sharedParcels,
                anchorKey: anchors.key('shared-parcels'),
                focusNode: anchors.focusNode('shared-parcels'),
                enabled: enabled,
                parcelsError: showErrors ? shared.parcels : null,
                onChanged: draft.touch,
              ),
            ] else
              for (var i = 0; i < draft.segments.length; i++)
                _LegCapacityRow(
                  key: ObjectKey(draft.segments[i]),
                  draft: draft,
                  index: i,
                  enabled: enabled,
                  showErrors: showErrors,
                  anchors: anchors,
                ),
            if (draft.segments.length >= 2) ...[
              const SizedBox(height: AppSpace.lg),
              AppCheckTile(
                value: draft.perLegCapacity,
                title: l.journeyCapacityPerLeg,
                subtitle: l.journeyCapacityPerLegHelp,
                onChanged: enabled ? draft.setPerLegCapacity : (_) {},
              ),
            ],
          ],
        );
      },
    );
  }
}

/// One leg's own weight, and its parcel limit behind its own disclosure.
///
/// Keyed on the leg so a reorder never hands one leg's open disclosure, or one
/// leg's typed number, to another.
class _LegCapacityRow extends StatelessWidget {
  const _LegCapacityRow({
    required this.draft,
    required this.index,
    required this.enabled,
    required this.showErrors,
    required this.anchors,
    super.key,
  });

  final JourneyRouteDraft draft;
  final int index;
  final bool enabled;
  final bool showErrors;
  final JourneyAnchors anchors;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final segment = draft.segments[index];
    final issues = draft.issuesFor(index, routeCopyOf(context));
    String end(int stop) => placeLabel(
      segment.mode.isSea ? draft.stops[stop].place : draft.stops[stop].endpoint,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.routeSegmentBetween(end(index), end(index + 1)),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpace.sm),
          KeyedSubtree(
            key: anchors.key('leg-$index-capacity'),
            child: AppTextField(
              label: l.journeyCapacity,
              controller: segment.capacity,
              focusNode: anchors.focusNode('leg-$index-capacity'),
              isRequired: true,
              enabled: enabled,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              errorText: showErrors ? issues.capacity : null,
              onChanged: (_) => draft.touch(),
              unit: l.requestWeightUnit,
            ),
          ),
          _MoreCapacity(
            key: ObjectKey(segment.parcels),
            controller: segment.parcels,
            anchorKey: anchors.key('leg-$index-parcels'),
            focusNode: anchors.focusNode('leg-$index-parcels'),
            enabled: enabled,
            parcelsError: showErrors ? issues.parcels : null,
            onChanged: draft.touch,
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
    required this.anchorKey,
    required this.focusNode,
    required this.enabled,
    required this.onChanged,
    this.parcelsError,
    super.key,
  });

  final TextEditingController controller;
  final Key anchorKey;
  final FocusNode focusNode;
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
          KeyedSubtree(
            key: widget.anchorKey,
            child: AppTextField(
              label: l.routeParcelsLabel,
              controller: widget.controller,
              focusNode: widget.focusNode,
              enabled: widget.enabled,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              errorText: widget.parcelsError,
              onChanged: (_) => widget.onChanged(),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Step 5: pickup times
// ---------------------------------------------------------------------------

/// A stop where an enabled route starts is a pickup, where one ends a
/// drop-off; a stop can be both. A stop with neither has no handover to
/// describe, so the pickup step shows it no card and it keeps no window.
({bool pickup, bool dropoff}) journeyStopRoles(
  JourneyRouteDraft draft,
  int index,
) {
  var pickup = false;
  var dropoff = false;
  for (var j = 0; j < draft.stops.length; j++) {
    if (j == index) continue;
    if (j > index && draft.routeEnabled(index, j)) pickup = true;
    if (j < index && draft.routeEnabled(j, index)) dropoff = true;
  }
  return (pickup: pickup, dropoff: dropoff);
}

class JourneyPickupStep extends StatefulWidget {
  const JourneyPickupStep({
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
  State<JourneyPickupStep> createState() => _JourneyPickupStepState();
}

class _JourneyPickupStepState extends State<JourneyPickupStep> {
  /// Stops whose "Other times" the traveller opened, so the pickers are
  /// reachable before a time is actually chosen.
  final _otherTimes = <int>{};

  JourneyRouteDraft get _draft => widget.draft;

  Future<void> _pick(int index, {required bool end}) async {
    final stop = _draft.stops[index];
    final window = _draft.effectiveWindow(index);
    final start = stop.windowStart ?? window?.start;
    final endValue = stop.windowEnd ?? window?.end;
    final picked = await pickJourneyDateTime(
      context,
      (end ? endValue : start) ?? _suggestedTime(index),
      zone: stop.timeZone,
    );
    if (picked == null || !mounted) return;
    // Picking a time makes this a custom window; a quick choice's other end
    // becomes the absolute time that was on screen.
    _draft.setStopWindowCustom(
      index,
      start: end ? start : picked,
      end: end ? picked : endValue,
    );
  }

  /// Where the picker opens: when the traveller gets to this stop.
  DateTime? _suggestedTime(int index) => index > 0
      ? _draft.segments[index - 1].arriveAt
      : _draft.segments.first.departAt;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListenableBuilder(
      listenable: _draft,
      builder: (context, _) {
        final stops = _draft.stops;
        if (stops.isEmpty) return const SizedBox.shrink();
        final roles = [
          for (var i = 0; i < stops.length; i++) journeyStopRoles(_draft, i),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: l.journeyStepPickup,
              subtitle: l.journeyPickupIntro,
            ),
            for (var i = 0; i < stops.length; i++)
              if (roles[i].pickup || roles[i].dropoff)
                _StopPickupCard(
                  draft: _draft,
                  index: i,
                  roles: roles[i],
                  enabled: widget.enabled,
                  showErrors: widget.showErrors,
                  anchors: widget.anchors,
                  otherTimes: _otherTimes.contains(i),
                  onOtherTimes: () {
                    setState(() {
                      if (!_otherTimes.add(i)) _otherTimes.remove(i);
                    });
                  },
                  onQuickChoice: (hours) {
                    setState(() => _otherTimes.remove(i));
                    _draft.setStopWindowHours(i, hours);
                  },
                  onRemove: () {
                    setState(() => _otherTimes.remove(i));
                    _draft.clearStopWindow(i);
                  },
                  onPick: (end) => _pick(i, end: end),
                ),
          ],
        );
      },
    );
  }
}

class _StopPickupCard extends StatelessWidget {
  const _StopPickupCard({
    required this.draft,
    required this.index,
    required this.roles,
    required this.enabled,
    required this.showErrors,
    required this.anchors,
    required this.otherTimes,
    required this.onOtherTimes,
    required this.onQuickChoice,
    required this.onRemove,
    required this.onPick,
  });

  final JourneyRouteDraft draft;
  final int index;
  final ({bool pickup, bool dropoff}) roles;
  final bool enabled;
  final bool showErrors;
  final JourneyAnchors anchors;
  final bool otherTimes;
  final VoidCallback onOtherTimes;
  final ValueChanged<int> onQuickChoice;
  final VoidCallback onRemove;
  final ValueChanged<bool> onPick;

  bool get _isLast => index == draft.stops.length - 1;

  String? _roleLabel(L l) {
    if (roles.pickup && roles.dropoff) return l.journeyPickupRoleBoth;
    if (roles.pickup) return l.journeyPickupRolePickup;
    if (roles.dropoff) return l.journeyPickupRoleDropoff;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final stop = draft.stops[index];
    final window = draft.effectiveWindow(index);
    final custom =
        otherTimes ||
        (stop.windowHours == null &&
            (stop.windowStart != null || stop.windowEnd != null));
    final issue = showErrors
        ? draft.stopIssuesFor(index, routeCopyOf(context)).window
        : null;
    final start = stop.windowStart ?? window?.start;
    final end = stop.windowEnd ?? window?.end;
    final role = _roleLabel(l);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(placeLabel(stop.place), style: text.titleSmall),
            if (role != null)
              Text(
                role,
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            const SizedBox(height: AppSpace.md),
            KeyedSubtree(
              key: anchors.key('stop-$index-window'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.xs,
                    children: [
                      if (!_isLast) ...[
                        ChoiceChip(
                          label: Text(l.journeyPickupOneHourBefore),
                          selected: stop.windowHours == 1,
                          onSelected: enabled ? (_) => onQuickChoice(1) : null,
                        ),
                        ChoiceChip(
                          label: Text(l.journeyPickupTwoHoursBefore),
                          selected: stop.windowHours == 2,
                          onSelected: enabled ? (_) => onQuickChoice(2) : null,
                        ),
                      ] else if (index > 0) ...[
                        ChoiceChip(
                          label: Text(l.journeyPickupOneHourAfter),
                          selected: stop.windowHours == 1,
                          onSelected: enabled ? (_) => onQuickChoice(1) : null,
                        ),
                        ChoiceChip(
                          label: Text(l.journeyPickupTwoHoursAfter),
                          selected: stop.windowHours == 2,
                          onSelected: enabled ? (_) => onQuickChoice(2) : null,
                        ),
                      ],
                      ChoiceChip(
                        label: Text(l.journeyPickupOtherTimes),
                        selected: custom,
                        onSelected: enabled ? (_) => onOtherTimes() : null,
                      ),
                    ],
                  ),
                  if (custom) ...[
                    const SizedBox(height: AppSpace.md),
                    AppSelectField(
                      label: l.routeHandoverWindowFrom,
                      placeholder: l.journeyChooseDateTime,
                      icon: Icons.schedule_rounded,
                      enabled: enabled,
                      value: start == null
                          ? null
                          : LocaleFormats.preciseDateTime(
                              locale,
                              start,
                              zone: stop.timeZone,
                            ),
                      onTap: () => onPick(false),
                    ),
                    AppSelectField(
                      label: l.routeHandoverWindowTo,
                      placeholder: l.journeyChooseDateTime,
                      icon: Icons.schedule_rounded,
                      enabled: enabled,
                      value: end == null
                          ? null
                          : LocaleFormats.preciseDateTime(
                              locale,
                              end,
                              zone: stop.timeZone,
                            ),
                      errorText: issue,
                      onTap: () => onPick(true),
                    ),
                  ] else if (issue != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.xs),
                      child: Text(
                        issue,
                        style: text.bodySmall?.copyWith(color: c.danger),
                      ),
                    ),
                  const SizedBox(height: AppSpace.sm),
                  if (window != null)
                    Text(
                      _windowSentence(context, stop, window.start, window.end),
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    )
                  else
                    Text(
                      l.journeyPickupNoWindow,
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  if (window != null ||
                      stop.windowHours != null ||
                      stop.windowStart != null ||
                      stop.windowEnd != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AppButton(
                        label: l.journeyPickupWindowRemove,
                        variant: AppButtonVariant.tertiary,
                        expand: false,
                        onPressed: enabled ? onRemove : null,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            AppTextField(
              label: l.routeHandoverNoteLabel,
              controller: stop.note,
              hint: l.routeHandoverNoteHint,
              helper: l.routeHandoverNoteSeen,
              enabled: enabled,
              maxLines: 3,
              minLines: 2,
              maxLength: maxStopNoteLength,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => draft.touch(),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Senders can meet you in Algiers from 16:00 to 18:00, 12 Dec (Algiers
/// time)" — the real times on that city's clock, which is what the traveller
/// and the sender will both look at.
String _windowSentence(
  BuildContext context,
  RouteStopDraft stop,
  DateTime start,
  DateTime end,
) {
  final l = L.of(context);
  final locale = Localizations.localeOf(context);
  final city = placeLabel(stop.place);
  final a = PlaceClock.wall(stop.timeZone, start);
  final b = PlaceClock.wall(stop.timeZone, end);
  if (a.year == b.year && a.month == b.month && a.day == b.day) {
    return l.journeyPickupWindowSameDay(
      city,
      LocaleFormats.time(locale, start, zone: stop.timeZone),
      LocaleFormats.time(locale, end, zone: stop.timeZone),
      LocaleFormats.dayMonth(locale, start, zone: stop.timeZone),
    );
  }
  return l.journeyPickupWindow(
    city,
    LocaleFormats.dateTime(locale, start, zone: stop.timeZone),
    LocaleFormats.dateTime(locale, end, zone: stop.timeZone),
  );
}

// ---------------------------------------------------------------------------
// Step 6: review
// ---------------------------------------------------------------------------

class JourneyReviewStep extends ConsumerWidget {
  const JourneyReviewStep({
    required this.draft,
    required this.notes,
    required this.enabled,
    required this.showErrors,
    required this.fieldErrors,
    required this.anchors,
    super.key,
  });

  final JourneyRouteDraft draft;
  final TextEditingController notes;
  final bool enabled;
  final bool showErrors;
  final FieldErrorMap fieldErrors;
  final JourneyAnchors anchors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final categories = ref.watch(parcelCategoriesProvider(null));
    final roots = categories.value;

    String end(int i, {required bool arrival}) {
      final stop = arrival ? draft.stops[i + 1] : draft.stops[i];
      final sea = draft.segments[i].mode.isSea;
      return placeLabel(sea ? stop.place : stop.endpoint);
    }

    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final refused = refusedCategoryLabels(
          refusedKeys: draft.refusedCategories,
          roots: roots,
          locale: locale,
          legacyLabel: (category) => itemCategoryLabel(l, category),
          exceptions: draft.categoryExceptions,
        );
        final acceptedExceptions = [
          if (roots == null || roots.isEmpty)
            for (final entry in draft.categoryExceptions.entries)
              if (entry.value) entry.key,
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: l.journeyReviewTitle),

            // The route, leg by leg, with the mode and the times the
            // traveller chose.
            Text(l.journeyStepRoute, style: text.titleSmall),
            const SizedBox(height: AppSpace.xs),
            for (var i = 0; i < draft.segments.length; i++) ...[
              Text(
                '${l.routeSegmentBetween(end(i, arrival: false), end(i, arrival: true))}'
                ' · ${legModeLabel(l, draft.segments[i].mode)}',
                style: text.bodyMedium,
              ),
              if (draft.segments[i].departAt != null &&
                  draft.segments[i].arriveAt != null)
                Text(
                  l.journeyReviewLegTimes(
                    LocaleFormats.dateTime(
                      locale,
                      draft.segments[i].departAt!,
                      zone: draft.stops[i].timeZone,
                    ),
                    LocaleFormats.dateTime(
                      locale,
                      draft.segments[i].arriveAt!,
                      zone: draft.stops[i + 1].timeZone,
                    ),
                  ),
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
              if (i < draft.segments.length - 1)
                const SizedBox(height: AppSpace.sm),
            ],
            const SizedBox(height: AppSpace.lg),

            // What is carried.
            Text(l.routeCarryTitle, style: text.titleSmall),
            const SizedBox(height: AppSpace.xs),
            Text(
              refused.isEmpty
                  ? l.journeyCarryAll
                  : l.journeyCarryRefuses(refused.join(', ')),
              style: text.bodyMedium,
            ),
            if (acceptedExceptions.isNotEmpty)
              Text(
                l.journeyCarryAcceptedExceptions(acceptedExceptions.join(', ')),
                style: text.bodyMedium,
              ),
            if (refused.isNotEmpty &&
                categories.hasError &&
                !categories.hasValue) ...[
              const SizedBox(height: AppSpace.sm),
              InlineFailure(
                error: categories.error,
                onRetry: () => ref.invalidate(parcelCategoriesProvider(null)),
              ),
            ],
            if (!draft.acceptsFragile)
              Text(l.journeyCarryNoFragile, style: text.bodyMedium),
            if (draft.maxParcelSize != ParcelSizeLimit.any)
              Text(
                l.journeyBiggestParcel(switch (draft.maxParcelSize) {
                  ParcelSizeLimit.small =>
                    '${l.requestSizeSmall} (${l.requestSizeSmallHelp})',
                  ParcelSizeLimit.medium =>
                    '${l.requestSizeMedium} (${l.requestSizeMediumHelp})',
                  ParcelSizeLimit.any => '',
                }),
                style: text.bodyMedium,
              ),
            const SizedBox(height: AppSpace.lg),

            // Capacity.
            Text(l.journeyStepCapacity, style: text.titleSmall),
            const SizedBox(height: AppSpace.xs),
            if (!draft.perLegCapacity) ...[
              Text(
                [
                  formatCapacity(
                    context,
                    parseDecimalInput(draft.sharedCapacity.text),
                  ),
                  if (int.tryParse(draft.sharedParcels.text.trim())
                      case final parcels?)
                    l.journeyCapacityParcelsValue(parcels),
                ].where((part) => part.isNotEmpty).join(' · '),
                style: text.bodyMedium,
              ),
            ] else
              for (var i = 0; i < draft.segments.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.xs),
                  child: Text(
                    '${l.routeSegmentBetween(end(i, arrival: false), end(i, arrival: true))}: '
                    '${[formatCapacity(context, parseDecimalInput(draft.segments[i].capacity.text)), if (int.tryParse(draft.segments[i].parcels.text.trim()) case final parcels?) l.journeyCapacityParcelsValue(parcels)].where((part) => part.isNotEmpty).join(' · ')}',
                    style: text.bodyMedium,
                  ),
                ),
            const SizedBox(height: AppSpace.lg),

            // Pickup times.
            Text(l.journeyStepPickup, style: text.titleSmall),
            const SizedBox(height: AppSpace.xs),
            if (![
              for (var i = 0; i < draft.stops.length; i++)
                draft.effectiveWindow(i),
            ].any((window) => window != null))
              Text(
                l.journeyPickupNoWindow,
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              )
            else
              for (var i = 0; i < draft.stops.length; i++)
                if (draft.effectiveWindow(i) case final window?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.xs),
                    child: Text(
                      _windowSentence(
                        context,
                        draft.stops[i],
                        window.start,
                        window.end,
                      ),
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ),

            const SizedBox(height: AppSpace.lg),
            AppTextField(
              label: l.journeyNotesLabel,
              controller: notes,
              hint: l.journeyNotesHint,
              enabled: enabled,
              maxLines: 3,
              minLines: 2,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              errorText: fieldErrors['notes'],
            ),
          ],
        );
      },
    );
  }
}
