/// The last steps of the journey form: how much you can take, the kinds of
/// parcel, when senders can meet you, and the review before saving.
///
/// The owner's phone test said capacity and "from where to where I carry" have
/// to work together: someone who carries from the first leg to the last should
/// not fill the capacity in twice. So capacity is asked **once** for the whole
/// trip, and a parcel only uses space on the legs it travels. The per-leg
/// switch exists for the traveller whose legs really differ, and starts from
/// the shared number.
///
/// Meeting times are optional: without a time the sender and the traveller
/// agree on one in the chat. A quick choice computes the real window from the
/// stop's own times, so a departure moved later moves the window with it.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../core/format/locale_formats.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart' show parcelCategoriesProvider;
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/journey.dart' show ParcelSizeLimit;
import '../../domain/parcel_catalogue.dart';
import '../../domain/transport_rules.dart' show LegMode;
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart' show routeWords, formatCapacity;
import '../requests/request_labels.dart' show itemCategoryLabel;
import 'journey_form.dart';
import 'journey_route_draft.dart';
import 'journey_route_steps.dart'
    show
        LeadFlag,
        QuietHeading,
        RoundIconButton,
        legModeLabel,
        pickJourneyDateTime,
        routeCopyOf;

// ---------------------------------------------------------------------------
// Step 3: how much you can take
// ---------------------------------------------------------------------------

class JourneySpaceStep extends StatelessWidget {
  const JourneySpaceStep({
    required this.draft,
    required this.enabled,
    required this.showErrors,
    required this.anchors,
    required this.onOpenKinds,
    super.key,
  });

  final JourneyRouteDraft draft;
  final bool enabled;
  final bool showErrors;
  final JourneyAnchors anchors;
  final VoidCallback onOpenKinds;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final shared = draft.sharedCapacityIssues(routeCopyOf(context));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!draft.perLegCapacity)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppSpace.x3l + AppSpace.lg,
                ),
                child: _WeightPicker(
                  key: anchors.key('shared-capacity'),
                  controller: draft.sharedCapacity,
                  focusNode: anchors.focusNode('shared-capacity'),
                  enabled: enabled,
                  errorText: showErrors ? shared.capacity : null,
                  onChanged: draft.touch,
                ),
              )
            else
              for (var i = 0; i < draft.segments.length; i++)
                _LegCapacityRow(
                  key: ObjectKey(draft.segments[i]),
                  draft: draft,
                  index: i,
                  enabled: enabled,
                  showErrors: showErrors,
                  anchors: anchors,
                ),
            KeyedSubtree(
              key: anchors.key('carry'),
              child: AppRowCard(
                children: [
                  Consumer(
                    builder: (context, ref, _) {
                      final any = draft.carriesEverything;
                      return AppRow(
                        icon: Icons.category_outlined,
                        title: any ? l.journeyTakeAnything : l.routeCarryTitle,
                        subtitle: carrySummary(
                          context,
                          ref,
                          refusedKeys: draft.refusedCategories,
                          exceptions: draft.categoryExceptions,
                          maxParcelSize: draft.maxParcelSize,
                        ),
                        onTap: enabled ? onOpenKinds : null,
                      );
                    },
                  ),
                  MergeSemantics(
                    child: AppRow(
                      icon: Icons.wine_bar_outlined,
                      title: l.journeyFragileToo,
                      trailing: Switch(
                        value: draft.acceptsFragile,
                        onChanged: enabled ? draft.setAcceptsFragile : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!draft.perLegCapacity) ...[
              const SizedBox(height: AppSpace.sm),
              _MoreCapacity(
                key: const ValueKey('shared-more-capacity'),
                controller: draft.sharedParcels,
                anchorKey: anchors.key('shared-parcels'),
                focusNode: anchors.focusNode('shared-parcels'),
                enabled: enabled,
                parcelsError: showErrors ? shared.parcels : null,
                onChanged: draft.touch,
              ),
            ],
            if (draft.segments.length >= 2) ...[
              const SizedBox(height: AppSpace.md),
              AppCheckTile(
                value: draft.perLegCapacity,
                title: l.journeyCapacityPerLeg,
                subtitle: l.journeyCapacityHelp,
                onChanged: enabled ? draft.setPerLegCapacity : (_) {},
              ),
            ],
            // With two stops there is one pickup and drop-off route and
            // nothing to decide.
            if (draft.stops.length >= 3) ...[
              const SizedBox(height: AppSpace.xxl),
              _RoutesSection(draft: draft, enabled: enabled),
            ],
          ],
        );
      },
    );
  }
}

/// The weight, as the one big number of the page: one kilo less, one kilo
/// more, or typed.
class _WeightPicker extends StatelessWidget {
  const _WeightPicker({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.errorText,
    required this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final String? errorText;
  final VoidCallback onChanged;

  void _step(double? from, int direction) {
    final value = from ?? 0;
    // 2.5 goes to 3 or 2: whole kilos, whatever was typed.
    final next = direction > 0 ? value.floor() + 1 : value.ceil() - 1;
    controller.text = '$next';
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final weight = parseDecimalInput(controller.text);
    final style = AppTypography.money(
      context,
      size: AppTypography.quantity,
      weight: 700,
    ).copyWith(height: 1.15);
    return Column(
      children: [
        Row(
          children: [
            RoundIconButton(
              icon: Icons.remove_rounded,
              label: l.journeyWeightLess,
              onPressed: enabled && weight != null && weight > 1
                  ? () => _step(weight, -1)
                  : null,
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 40),
                      child: IntrinsicWidth(
                        child: Semantics(
                          label: l.journeyCapacity,
                          child: TextField(
                            controller: controller,
                            focusNode: focusNode,
                            enabled: enabled,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: style,
                            decoration: InputDecoration(
                              hintText: '0',
                              hintStyle: style.copyWith(color: c.textTertiary),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              filled: false,
                              isCollapsed: true,
                            ),
                            onChanged: (_) => onChanged(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.xs),
                    ExcludeSemantics(
                      child: Text(l.requestWeightUnit, style: style),
                    ),
                  ],
                ),
              ),
            ),
            RoundIconButton(
              icon: Icons.add_rounded,
              label: l.journeyWeightMore,
              onPressed: enabled ? () => _step(weight, 1) : null,
            ),
          ],
        ),
        if (errorText != null) ...[
          const SizedBox(height: AppSpace.md),
          Text(
            errorText!,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: c.danger),
          ),
        ],
      ],
    );
  }
}

/// What a trip takes, in one line: "Any kind, any size", or what it refuses
/// and how big a parcel may be. Names come from the loaded catalogue, never
/// from a key: when they cannot be read the refusals are left out, and the
/// page that needs them offers the retry.
String? carrySummary(
  BuildContext context,
  WidgetRef ref, {
  required Iterable<String> refusedKeys,
  required Map<String, bool> exceptions,
  required ParcelSizeLimit maxParcelSize,
}) {
  final l = L.of(context);
  final size = parcelSizeLine(l, maxParcelSize);
  if (refusedKeys.isEmpty && !exceptions.containsValue(false)) {
    return size == null
        ? l.journeyAnyKindAnySize
        : '${l.journeyCarryAll}. $size';
  }
  final categories = ref.watch(parcelCategoriesProvider(null));
  if (carryNamesUnavailable(categories)) return size;
  final refused = refusedCategoryLabels(
    refusedKeys: refusedKeys,
    roots: categories.value ?? const <ParcelCategory>[],
    locale: Localizations.localeOf(context),
    legacyLabel: (category) => itemCategoryLabel(l, category),
    exceptions: exceptions,
  );
  return [
    refused.isEmpty
        ? l.a11yLoadingContent
        : l.journeyCarryRefuses(refused.join(', ')),
    ?size,
  ].join('. ');
}

/// The category names were asked for and did not come: the read failed, or the
/// catalogue is empty.
bool carryNamesUnavailable(AsyncValue<List<ParcelCategory>> categories) =>
    (categories.value ?? const <ParcelCategory>[]).isEmpty &&
    (categories.hasError || categories.hasValue);

/// "Biggest parcel: …", or null when any size is taken.
String? parcelSizeLine(L l, ParcelSizeLimit limit) => switch (limit) {
  ParcelSizeLimit.any => null,
  ParcelSizeLimit.small => l.journeyBiggestParcel(
    '${l.requestSizeSmall} (${l.requestSizeSmallHelp})',
  ),
  ParcelSizeLimit.medium => l.journeyBiggestParcel(
    '${l.requestSizeMedium} (${l.requestSizeMediumHelp})',
  ),
};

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
        QuietHeading(l.routeOfferedTitle),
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
              title: routeWords(
                Localizations.localeOf(context),
                placeLabel(stops[i].place),
                placeLabel(stops[j].place),
              ),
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
// The kinds page
// ---------------------------------------------------------------------------

class JourneyKindsStep extends ConsumerWidget {
  const JourneyKindsStep({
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
      builder: (context, _) => _CarrySection(
        draft: draft,
        enabled: enabled,
        categories: categories,
        onRetry: () => ref.invalidate(parcelCategoriesProvider(null)),
      ),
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
        if (hasCatalogue) ...[
          if (categories.hasError) ...[
            InlineFailure(error: categories.error, onRetry: widget.onRetry),
            const SizedBox(height: AppSpace.md),
          ],
          for (final root in roots)
            _groupTile(context, root, roots, totalAccepted),
        ] else
          _CategoriesUnavailable(
            categories: categories,
            onRetry: widget.onRetry,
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

/// What the traveller refuses, in one sentence that names categories only from
/// the loaded catalogue, never by key.
class CarryRefusalLine extends ConsumerWidget {
  const CarryRefusalLine({
    required this.refusedKeys,
    required this.exceptions,
    this.style,
    super.key,
  });

  final Iterable<String> refusedKeys;
  final Map<String, bool> exceptions;

  /// The quiet body text when not given.
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final style = this.style ?? Theme.of(context).textTheme.bodyMedium;
    final everything = Text(l.journeyCarryAll, style: style);
    // Needs no names, so it never waits for the catalogue.
    if (refusedKeys.isEmpty && !exceptions.containsValue(false)) {
      return everything;
    }
    final categories = ref.watch(parcelCategoriesProvider(null));
    final roots = categories.value ?? const <ParcelCategory>[];
    if (roots.isEmpty) {
      if (carryNamesUnavailable(categories)) {
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: _CategoriesUnavailable(
            categories: categories,
            onRetry: () => ref.invalidate(parcelCategoriesProvider(null)),
          ),
        );
      }
      // Words, not a SkeletonBox: that is invisible on the summary card.
      return Semantics(
        liveRegion: true,
        child: Text(l.a11yLoadingContent, style: style),
      );
    }
    final refused = refusedCategoryLabels(
      refusedKeys: refusedKeys,
      roots: roots,
      locale: Localizations.localeOf(context),
      legacyLabel: (category) => itemCategoryLabel(l, category),
      exceptions: exceptions,
    );
    return refused.isEmpty
        ? everything
        : Text(l.journeyCarryRefuses(refused.join(', ')), style: style);
  }
}

// ---------------------------------------------------------------------------
// The meeting times page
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
    return ListenableBuilder(
      listenable: _draft,
      builder: (context, _) {
        final stops = _draft.stops;
        final roles = [
          for (var i = 0; i < stops.length; i++) journeyStopRoles(_draft, i),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < stops.length; i++)
              if (roles[i].pickup || roles[i].dropoff)
                _StopPickupCard(
                  // Its open fields belong to the stop, not to its position.
                  key: ObjectKey(stops[i]),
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

class _StopPickupCard extends StatefulWidget {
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
    super.key,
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

  @override
  State<_StopPickupCard> createState() => _StopPickupCardState();
}

class _StopPickupCardState extends State<_StopPickupCard> {
  late bool _noteOpen = _stop.note.text.trim().isNotEmpty;

  RouteStopDraft get _stop => widget.draft.stops[widget.index];

  String _title(L l) {
    final segments = widget.draft.segments;
    final city = placeLabel(_stop.place);
    if (widget.index == 0) {
      return segments.first.mode.isFlight
          ? l.journeyMeetBeforeFlight
          : l.journeyMeetBeforeLeaving(city);
    }
    if (widget.index == segments.length) {
      return segments.last.mode.isFlight
          ? l.journeyMeetAfterLanding
          : placeSentence(l.journeyMeetAfterArriving(city));
    }
    return city;
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final draft = widget.draft;
    final index = widget.index;
    final enabled = widget.enabled;
    final stop = _stop;
    final last = index == draft.stops.length - 1;
    final window = draft.effectiveWindow(index);
    final custom =
        widget.otherTimes ||
        (stop.windowHours == null &&
            (stop.windowStart != null || stop.windowEnd != null));
    final issue = widget.showErrors
        ? draft.stopIssuesFor(index, routeCopyOf(context)).window
        : null;
    final start = stop.windowStart ?? window?.start;
    final end = stop.windowEnd ?? window?.end;

    Widget field(String label, DateTime? value, {required bool isEnd}) =>
        AppSelectField(
          label: label,
          placeholder: l.journeyChooseDateTime,
          icon: Icons.schedule_rounded,
          enabled: enabled,
          value: value == null
              ? null
              : LocaleFormats.preciseDateTime(
                  locale,
                  value,
                  zone: stop.timeZone,
                ),
          errorText: isEnd ? issue : null,
          onTap: () => widget.onPick(isEnd),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                LeadFlag(stop.place.countryCode, icon: Icons.place_outlined),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: Text(_title(l), style: text.titleSmall)),
              ],
            ),
            if (index > 0 && !last)
              Text(
                widget.roles.pickup && widget.roles.dropoff
                    ? l.journeyPickupRoleBoth
                    : widget.roles.pickup
                    ? l.journeyPickupRolePickup
                    : l.journeyPickupRoleDropoff,
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            const SizedBox(height: AppSpace.sm),
            KeyedSubtree(
              key: widget.anchors.key('stop-$index-window'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _WindowBar(
                    before: !last,
                    chosen: window != null,
                    mode: last
                        ? draft.segments[index - 1].mode
                        : draft.segments[index].mode,
                  ),
                  const SizedBox(height: AppSpace.sm),
                  if (window != null)
                    _WindowLine(draft: draft, index: index, window: window)
                  else
                    Text(
                      l.journeyPickupNoWindow,
                      style: text.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  const SizedBox(height: AppSpace.md),
                  Row(
                    children: [
                      for (final (i, hours)
                          in draft.quickHoursFor(index).indexed) ...[
                        if (i > 0) const SizedBox(width: AppSpace.md),
                        Expanded(
                          child: _ChoiceButton(
                            label: last
                                ? l.journeyMeetForHours(hours)
                                : l.journeyMeetHoursBefore(hours),
                            selected: !custom && stop.windowHours == hours,
                            // Pressing the chosen one takes it back.
                            onPressed: !enabled
                                ? null
                                : !custom && stop.windowHours == hours
                                ? widget.onRemove
                                : () => widget.onQuickChoice(hours),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (custom) ...[
                    const SizedBox(height: AppSpace.md),
                    field(l.routeHandoverWindowFrom, start, isEnd: false),
                    field(l.routeHandoverWindowTo, end, isEnd: true),
                  ] else if (issue != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.sm),
                      child: Text(
                        issue,
                        style: text.bodySmall?.copyWith(color: c.danger),
                      ),
                    ),
                ],
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (!custom)
                  AppButton(
                    label: l.journeyPickupOtherTimes,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
                    onPressed: enabled ? widget.onOtherTimes : null,
                  )
                else
                  AppButton(
                    label: l.journeyPickupWindowRemove,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
                    onPressed: enabled ? widget.onRemove : null,
                  ),
                if (!_noteOpen)
                  AppButton(
                    label: l.journeyAddNote,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
                    onPressed: enabled
                        ? () => setState(() => _noteOpen = true)
                        : null,
                  ),
              ],
            ),
            if (_noteOpen)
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

/// The chosen window in words: the hours in green, then where they end.
class _WindowLine extends StatelessWidget {
  const _WindowLine({
    required this.draft,
    required this.index,
    required this.window,
  });

  final JourneyRouteDraft draft;
  final int index;
  final ({DateTime start, DateTime end}) window;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final stop = draft.stops[index];
    final zone = stop.timeZone;
    String day(DateTime when) =>
        LocaleFormats.dayMonth(locale, when, zone: zone);
    final leaves = index < draft.segments.length
        ? draft.segments[index].departAt
        : null;
    return Semantics(
      label: _windowSentence(context, stop, window.start, window.end),
      excludeSemantics: true,
      child: Wrap(
        spacing: AppSpace.sm,
        runSpacing: AppSpace.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: AppIconSize.medium,
            color: c.success,
          ),
          Text(
            _windowSpan(context, stop, window),
            style: text.titleSmall?.copyWith(color: c.success),
          ),
          Text(
            day(window.start) != day(window.end)
                ? l.journeyMeetEndsNextDay
                : leaves != null &&
                      draft.segments[index].mode.isFlight &&
                      leaves.difference(window.end) ==
                          JourneyRouteDraft.flightGate
                ? l.journeyMeetEndsHourBefore
                : day(window.start),
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

String _windowSpan(
  BuildContext context,
  RouteStopDraft stop,
  ({DateTime start, DateTime end}) window,
) {
  final locale = Localizations.localeOf(context);
  return L
      .of(context)
      .journeyMeetSpan(
        LocaleFormats.time(locale, window.start, zone: stop.timeZone),
        LocaleFormats.time(locale, window.end, zone: stop.timeZone),
      );
}

/// When people can meet the traveler, beside the moment the trip leaves or
/// lands. It repeats the line under it, so it says nothing to a screen reader.
class _WindowBar extends StatelessWidget {
  const _WindowBar({
    required this.before,
    required this.chosen,
    required this.mode,
  });

  final bool before;
  final bool chosen;
  final LegMode mode;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget track(double height, Color color) => Container(
      height: height,
      decoration: BoxDecoration(color: color, borderRadius: AppRadius.rPill),
    );
    final bar = Expanded(
      child: Stack(
        alignment: Alignment.center,
        children: [
          track(6, c.surfaceSunken),
          if (chosen)
            Align(
              alignment: AlignmentDirectional(before ? -0.6 : -0.9, 0),
              child: FractionallySizedBox(
                widthFactor: 0.62,
                child: track(10, c.success),
              ),
            ),
        ],
      ),
    );
    final icon = Transform.flip(
      flipX: context.isRtl && !mode.isFlight,
      child: Icon(
        switch (mode) {
          LegMode.flight =>
            before ? Icons.flight_takeoff_rounded : Icons.flight_land_rounded,
          LegMode.drive => Icons.directions_car_outlined,
          LegMode.sea => Icons.directions_boat_outlined,
        },
        size: AppIconSize.large,
        color: c.textPrimary,
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        height: AppIconSize.large + AppSpace.sm,
        child: Row(
          children: before
              ? [bar, const SizedBox(width: AppSpace.sm), icon]
              : [icon, const SizedBox(width: AppSpace.sm), bar],
        ),
      ),
    );
  }
}

/// One of two short answers side by side. The chosen one is filled and ticked.
class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: selected ? c.choice : c.surface,
          foregroundColor: selected ? c.onBrand : c.textPrimary,
          side: BorderSide(color: selected ? c.choice : c.hairlineStrong),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.rMd),
          minimumSize: const Size.square(AppSpace.minTapTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm,
            vertical: AppSpace.md,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (selected) ...[
              const Icon(Icons.check_rounded, size: AppIconSize.medium),
              const SizedBox(width: AppSpace.xs),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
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
    return placeSentence(
      l.journeyPickupWindowSameDay(
        city,
        LocaleFormats.time(locale, start, zone: stop.timeZone),
        LocaleFormats.time(locale, end, zone: stop.timeZone),
        LocaleFormats.dayMonth(locale, start, zone: stop.timeZone),
      ),
    );
  }
  return placeSentence(
    l.journeyPickupWindow(
      city,
      LocaleFormats.dateTime(locale, start, zone: stop.timeZone),
      LocaleFormats.dateTime(locale, end, zone: stop.timeZone),
    ),
  );
}

// ---------------------------------------------------------------------------
// Step 4: review
// ---------------------------------------------------------------------------

class JourneyReviewStep extends StatefulWidget {
  const JourneyReviewStep({
    required this.draft,
    required this.notes,
    required this.enabled,
    required this.fieldErrors,
    required this.onOpen,
    super.key,
  });

  final JourneyRouteDraft draft;
  final TextEditingController notes;
  final bool enabled;
  final FieldErrorMap fieldErrors;

  /// Goes to the step a row is about.
  final ValueChanged<JourneyFormStep> onOpen;

  @override
  State<JourneyReviewStep> createState() => _JourneyReviewStepState();
}

class _JourneyReviewStepState extends State<JourneyReviewStep> {
  late bool _noteOpen = widget.notes.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);
    final draft = widget.draft;
    final noteError = widget.fieldErrors['notes'];

    Widget edit(
      JourneyFormStep step, {
      required IconData icon,
      required String title,
      String? subtitle,
    }) => AppRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: Icon(
        Icons.edit_outlined,
        size: AppIconSize.medium,
        color: c.info,
      ),
      onTap: widget.enabled ? () => widget.onOpen(step) : null,
    );

    String capacity(String weight, String parcels) => [
      formatCapacity(context, parseDecimalInput(weight)),
      if (int.tryParse(parcels.trim()) case final count?)
        l.journeyCapacityParcelsValue(count),
    ].where((part) => part.isNotEmpty).join(' · ');

    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final windows = [
          for (final (i, stop) in draft.stops.indexed)
            if (draft.effectiveWindow(i) case final window?)
              '${stop.place.name}, ${_windowSpan(context, stop, window)}',
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, leg) in draft.segments.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                child: AppCard(
                  child: TripTimes(
                    mode: leg.displayMode,
                    from: _end(locale, i, leg.departAt),
                    to: _end(locale, i + 1, leg.arriveAt),
                  ),
                ),
              ),
            AppRowCard(
              children: [
                for (final leg in draft.segments)
                  edit(
                    JourneyFormStep.legs,
                    icon: leg.displayMode.icon,
                    title: [
                      if (leg.departAt case final at?)
                        LocaleFormats.dayMonth(
                          locale,
                          at,
                          zone:
                              draft.stops[draft.segments.indexOf(leg)].timeZone,
                        ),
                      leg.mode.isFlight
                          ? leg.flightNumber.text.trim()
                          : legModeLabel(l, leg.mode),
                    ].where((part) => part.isNotEmpty).join(' · '),
                  ),
                Consumer(
                  builder: (context, ref, _) => edit(
                    JourneyFormStep.space,
                    icon: Icons.luggage_outlined,
                    title: draft.perLegCapacity
                        ? [
                            for (final leg in draft.segments)
                              capacity(leg.capacity.text, leg.parcels.text),
                          ].join(' / ')
                        : capacity(
                            draft.sharedCapacity.text,
                            draft.sharedParcels.text,
                          ),
                    subtitle: [
                      ?carrySummary(
                        context,
                        ref,
                        refusedKeys: draft.refusedCategories,
                        exceptions: draft.categoryExceptions,
                        maxParcelSize: draft.maxParcelSize,
                      ),
                      if (!draft.acceptsFragile) l.journeyCarryNoFragile,
                    ].join('. '),
                  ),
                ),
                edit(
                  JourneyFormStep.pickup,
                  icon: Icons.chat_bubble_outline_rounded,
                  title: windows.isEmpty
                      ? l.journeyMeetInChat
                      : l.journeyMeetTimesSet,
                  subtitle: windows.isEmpty ? null : windows.join('\n'),
                ),
              ],
            ),
            if (!draft.carriesEverything)
              Consumer(
                builder: (context, ref, _) {
                  final categories = ref.watch(parcelCategoriesProvider(null));
                  if (!carryNamesUnavailable(categories)) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: AppSpace.md),
                    child: _CategoriesUnavailable(
                      categories: categories,
                      onRetry: () =>
                          ref.invalidate(parcelCategoriesProvider(null)),
                    ),
                  );
                },
              ),
            const SizedBox(height: AppSpace.sm),
            if (_noteOpen || noteError != null) ...[
              const SizedBox(height: AppSpace.sm),
              AppTextField(
                label: l.journeyNotesLabel,
                controller: widget.notes,
                hint: l.journeyNotesHint,
                enabled: widget.enabled,
                maxLines: 3,
                minLines: 2,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                errorText: noteError,
              ),
            ] else
              AppButton(
                label: l.journeyAddNote,
                icon: Icons.add_rounded,
                variant: AppButtonVariant.tertiary,
                onPressed: widget.enabled
                    ? () => setState(() => _noteOpen = true)
                    : null,
              ),
          ],
        );
      },
    );
  }

  TripEnd _end(Locale locale, int stop, DateTime? at) {
    final place = widget.draft.stops[stop];
    return TripEnd(
      place: place.place.name,
      countryCode: place.place.countryCode,
      time: at == null
          ? null
          : LocaleFormats.time(locale, at, zone: place.timeZone),
    );
  }
}
