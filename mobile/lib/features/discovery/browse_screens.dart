/// Browse trips, Browse requests and the People list.
///
/// Full lists behind Home's "Browse all" and "See all". They page lazily on the
/// server's own `next_offset`, filter by from, to and date with the canonical
/// place picker, and keep the filter bar on screen while a page loads.
///
/// The client never filters or sorts a row. A filter is sent to the server and
/// the answer is shown as it came; an empty answer is a designed state with a
/// way forward, not a blank list.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/canonical_place.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../home/setup_prompt.dart';
import 'discovery_actions.dart';
import 'discovery_widgets.dart';

// ---------------------------------------------------------------------------
// Trips
// ---------------------------------------------------------------------------

class BrowseTripsScreen extends ConsumerWidget {
  const BrowseTripsScreen({
    this.corridor,
    this.alertId,
    this.focusJourneyId,
    super.key,
  });

  final Corridor? corridor;

  /// The route alert that sent the member here: its route becomes the filter.
  final int? alertId;

  /// The trip that triggered the alert. Opened once the list holds it.
  final int? focusJourneyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    return _BrowseView<TripCard>(
      title: l.browseTripsTitle,
      dateFilterLabel: l.browseFilterDate,
      corridor: corridor,
      alertId: alertId,
      focusId: focusJourneyId,
      feed: (ref, filter) => ref.watch(tripFeedProvider(filter)),
      loadMore: (ref, filter) =>
          ref.read(tripFeedProvider(filter).notifier).loadMore(),
      reload: (ref, filter) => ref.invalidate(tripFeedProvider(filter)),
      idOf: (card) => card.journeyId,
      itemBuilder: (context, card, filter) => TripListingCard(
        card: card,
        // The filter the list is showing decides the part of the trip the
        // sender lands on when they post for this route.
        onTap: () => showTripPreview(context, card, filter: filter),
      ),
      openItem: (context, card, filter) =>
          showTripPreview(context, card, filter: filter),
      focusGoneTitle: l.discoveryFocusGoneTripTitle,
      focusGoneBody: l.discoveryFocusGoneTripBody,
      alertWatches: AlertWatch.trips,
      emptyTitle: l.browseTripsEmptyTitle,
      emptyBody: l.browseTripsEmptyBody,
      emptyAction: l.browseTripsEmptyAction,
      onEmptyAction: () => context.openRequestCreate(),
      emptyIcon: Icons.flight_takeoff_rounded,
    );
  }
}

// ---------------------------------------------------------------------------
// Requests
// ---------------------------------------------------------------------------

class BrowseRequestsScreen extends ConsumerWidget {
  const BrowseRequestsScreen({
    this.corridor,
    this.alertId,
    this.focusRequestId,
    this.carryJourneyId,
    super.key,
  });

  final Corridor? corridor;
  final int? alertId;
  final int? focusRequestId;

  /// The traveler's own trip a "a parcel fits your trip" alert named: the
  /// preview of [focusRequestId] offers to carry on that trip.
  final int? carryJourneyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    return _BrowseView<RequestCard>(
      title: l.browseRequestsTitle,
      dateFilterLabel: l.browseFilterPickupDate,
      corridor: corridor,
      alertId: alertId,
      focusId: focusRequestId,
      feed: (ref, filter) => ref.watch(requestFeedProvider(filter)),
      loadMore: (ref, filter) =>
          ref.read(requestFeedProvider(filter).notifier).loadMore(),
      reload: (ref, filter) => ref.invalidate(requestFeedProvider(filter)),
      idOf: (card) => card.requestId,
      itemBuilder: (context, card, _) => RequestListingCard(
        card: card,
        onTap: () => showRequestPreview(context, card),
      ),
      openItem: (context, card, _) =>
          showRequestPreview(context, card, carryJourneyId: carryJourneyId),
      showCategories: true,
      focusGoneTitle: l.discoveryFocusGoneRequestTitle,
      focusGoneBody: l.discoveryFocusGoneRequestBody,
      alertWatches: AlertWatch.requests,
      emptyTitle: l.browseRequestsEmptyTitle,
      emptyBody: l.browseRequestsEmptyBody,
      emptyAction: l.browseRequestsEmptyAction,
      onEmptyAction: () => context.openJourneyCreate(),
      emptyIcon: Icons.inventory_2_outlined,
    );
  }
}

// ---------------------------------------------------------------------------
// The shared list
// ---------------------------------------------------------------------------

class _BrowseView<T> extends ConsumerStatefulWidget {
  const _BrowseView({
    required this.title,
    required this.dateFilterLabel,
    required this.corridor,
    required this.alertId,
    required this.focusId,
    required this.feed,
    required this.loadMore,
    required this.reload,
    required this.idOf,
    required this.itemBuilder,
    required this.openItem,
    required this.focusGoneTitle,
    required this.focusGoneBody,
    required this.alertWatches,
    required this.emptyTitle,
    required this.emptyBody,
    required this.emptyAction,
    required this.onEmptyAction,
    required this.emptyIcon,
    this.showCategories = false,
  });

  final String title;
  final String dateFilterLabel;
  final Corridor? corridor;
  final int? alertId;
  final int? focusId;

  /// Root category chips, for Browse requests only.
  final bool showCategories;
  final AsyncValue<DiscoveryFeed<T>> Function(WidgetRef, BrowseFilter) feed;
  final Future<void> Function(WidgetRef, BrowseFilter) loadMore;
  final void Function(WidgetRef, BrowseFilter) reload;
  final int Function(T) idOf;

  /// [BrowseFilter] is the one the list is showing — a trip preview carries
  /// it into the form so the sender lands on the part of the route they
  /// searched for.
  final Widget Function(BuildContext, T, BrowseFilter) itemBuilder;
  final Future<void> Function(BuildContext, T, BrowseFilter) openItem;

  /// Said when the listing a notification pointed at is not on the list any
  /// more (taken, withdrawn, past its time).
  final String focusGoneTitle;
  final String focusGoneBody;
  final AlertWatch alertWatches;
  final String emptyTitle;
  final String emptyBody;
  final String emptyAction;
  final VoidCallback onEmptyAction;
  final IconData emptyIcon;

  @override
  ConsumerState<_BrowseView<T>> createState() => _BrowseViewState<T>();
}

class _BrowseViewState<T> extends ConsumerState<_BrowseView<T>> {
  late BrowseFilter _filter = widget.corridor?.filter ?? const BrowseFilter();

  /// A route alert's own route is the filter. Until the alert is read, nothing
  /// is fetched: an unfiltered first page would be thrown away a moment later.
  late bool _alertResolved = widget.alertId == null;
  bool _focusDone = false;
  bool _focusGone = false;
  int _focusPagesRead = 0;

  /// Newest first, so a listing a notification names is almost always on the
  /// first page. Reading on is for the ones that are not, and it stops here.
  static const _focusPageLimit = 8;

  void _resolveAlert(AsyncValue<List<RouteAlert>> alerts) {
    if (_alertResolved) return;
    if (!alerts.hasValue && !alerts.hasError) return;
    final alert = alerts.value
        ?.where((a) => a.id == widget.alertId)
        .firstOrNull;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _alertResolved = true;
        if (alert != null) {
          _filter = BrowseFilter(
            origin: alert.origin,
            destination: alert.destination,
          );
        }
      });
    });
  }

  void _openFocus(DiscoveryFeed<T> feed) {
    final focus = widget.focusId;
    if (focus == null || _focusDone || feed.disabled) return;
    final item = feed.items.where((i) => widget.idOf(i) == focus).firstOrNull;
    if (item == null) {
      if (feed.loadingMore || feed.loadMoreError != null) return;
      if (feed.hasMore) {
        if (_focusPagesRead >= _focusPageLimit) {
          _focusDone = true;
          return;
        }
        _focusPagesRead++;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(widget.loadMore(ref, _filter));
        });
        return;
      }
      // The whole list was read and it is not there: say so instead of
      // leaving the member on an unexplained list.
      _focusDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _focusGone = true);
      });
      return;
    }
    _focusDone = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.openItem(context, item, _filter));
    });
  }

  Future<void> _pickPlace({required bool origin}) async {
    final l = L.of(context);
    final current = origin ? _filter.origin : _filter.destination;
    final CanonicalPlace? chosen = await context.pickCanonicalPlace(
      title: origin ? l.browseFilterFrom : l.browseFilterTo,
      current: current?.toLocality(),
    );
    if (chosen == null || !mounted) return;
    final city = PlaceRef.forAlert(chosen);
    if (city == null) return;
    setState(() {
      // A city is narrower than a country: choosing one replaces the country
      // that the Home corridor chip set on the same side.
      _filter = BrowseFilter(
        originCountry: origin ? null : _filter.originCountry,
        destinationCountry: origin ? _filter.destinationCountry : null,
        origin: origin ? city : _filter.origin,
        destination: origin ? _filter.destination : city,
        departingAfter: _filter.departingAfter,
        category: _filter.category,
      );
    });
  }

  void _selectCategory(String? key) => setState(
    () => _filter = key == null
        ? _filter.copyWith(clearCategory: true)
        : _filter.copyWith(category: key),
  );

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final chosen = await showDatePicker(
      context: context,
      initialDate: _filter.departingAfter ?? today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (chosen == null || !mounted) return;
    setState(() => _filter = _filter.copyWith(departingAfter: chosen));
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    if (!_alertResolved) {
      _resolveAlert(ref.watch(routeAlertsProvider).ofCurrentAccount);
      return AppScaffold(
        topBar: AppTopBar(title: widget.title, showBack: true),
        body: ListView(
          padding: AppScrollPadding.page(context),
          children: const [SkeletonCardList(count: 3)],
        ),
      );
    }

    final feed = widget.feed(ref, _filter);
    final feedReady = !feed.isLoading && !feed.hasError;

    return AppScaffold(
      topBar: AppTopBar(title: widget.title, showBack: true),
      body: Column(
        children: [
          _FilterBar(
            filter: _filter,
            dateLabel: widget.dateFilterLabel,
            onFrom: () => _pickPlace(origin: true),
            onTo: () => _pickPlace(origin: false),
            onDate: _pickDate,
            onClearFrom: () => setState(
              () => _filter = BrowseFilter(
                destinationCountry: _filter.destinationCountry,
                destination: _filter.destination,
                departingAfter: _filter.departingAfter,
                category: _filter.category,
              ),
            ),
            onClearTo: () => setState(
              () => _filter = BrowseFilter(
                originCountry: _filter.originCountry,
                origin: _filter.origin,
                departingAfter: _filter.departingAfter,
                category: _filter.category,
              ),
            ),
            onClearDate: () =>
                setState(() => _filter = _filter.copyWith(clearDate: true)),
          ),
          if (widget.showCategories)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              child: RequestCategoryChips(
                selected: _filter.category,
                onSelected: _selectCategory,
              ),
            ),
          if (_focusGone)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                AppSpace.md,
                AppSpace.gutter,
                0,
              ),
              child: InfoNotice(
                title: widget.focusGoneTitle,
                message: widget.focusGoneBody,
                tone: StatusTone.waiting,
                icon: Icons.info_outline_rounded,
              ),
            ),
          Expanded(
            child: DiscoverySection<DiscoveryFeed<T>>(
              value: feed,
              onRetry: () => widget.reload(ref, _filter),
              skeleton: ListView(
                padding: AppScrollPadding.page(context),
                children: const [SkeletonCardList(count: 4)],
              ),
              data: (data) {
                _openFocus(data);
                return RefreshIndicator(
                  onRefresh: () async => widget.reload(ref, _filter),
                  child: _list(context, data, l, feedReady),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(
    BuildContext context,
    DiscoveryFeed<T> feed,
    L l,
    bool feedReady,
  ) {
    if (feed.disabled) {
      return AppEmptyState(
        title: l.discoveryListingsOffTitle,
        body: l.discoveryListingsOff,
        icon: Icons.pause_circle_outline_rounded,
      );
    }
    // A notification-opened list stays clean: the prompt is for browsing.
    final prompt = feedReady && widget.focusId == null && widget.alertId == null
        ? BrowseSetupPrompt(filter: _filter, watches: widget.alertWatches)
        : null;
    if (feed.items.isEmpty) {
      final noMatch = AppEmptyState(
        title: l.browseNoMatchTitle,
        body: l.browseNoMatchBody,
        icon: Icons.search_off_rounded,
        actionLabel: l.browseClearFilters,
        onAction: () => setState(() => _filter = const BrowseFilter()),
      );
      if (_filter.isEmpty) {
        return AppEmptyState(
          title: widget.emptyTitle,
          body: widget.emptyBody,
          icon: widget.emptyIcon,
          actionLabel: widget.emptyAction,
          onAction: widget.onEmptyAction,
        );
      }
      if (prompt == null || !hasCityPair(_filter)) return noMatch;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: AppScrollPadding.page(context).copyWith(left: 0, right: 0),
        children: [
          PageGutter(child: prompt),
          AppEmptyState(
            compact: true,
            title: l.browseNoMatchTitle,
            body: l.browseNoMatchBody,
            icon: Icons.search_off_rounded,
            actionLabel: l.browseClearFilters,
            onAction: () => setState(() => _filter = const BrowseFilter()),
          ),
        ],
      );
    }
    return PagedFeedList<T>(
      feed: feed,
      header: prompt,
      itemBuilder: (context, item) =>
          widget.itemBuilder(context, item, _filter),
      onLoadMore: () => widget.loadMore(ref, _filter),
    );
  }
}

// ---------------------------------------------------------------------------
// Filter bar
// ---------------------------------------------------------------------------

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.filter,
    required this.dateLabel,
    required this.onFrom,
    required this.onTo,
    required this.onDate,
    required this.onClearFrom,
    required this.onClearTo,
    required this.onClearDate,
  });

  final BrowseFilter filter;
  final String dateLabel;
  final VoidCallback onFrom;
  final VoidCallback onTo;
  final VoidCallback onDate;
  final VoidCallback onClearFrom;
  final VoidCallback onClearTo;
  final VoidCallback onClearDate;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);

    final from =
        filter.origin?.label ??
        (filter.originCountry == null
            ? null
            : countryDisplayName(l, filter.originCountry!));
    final to =
        filter.destination?.label ??
        (filter.destinationCountry == null
            ? null
            : countryDisplayName(l, filter.destinationCountry!));
    final date = filter.departingAfter;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.sm,
        AppSpace.gutter,
        0,
      ),
      child: Row(
        children: [
          _FilterPill(
            icon: Icons.trip_origin_rounded,
            label: l.browseFilterFrom,
            value: from,
            onTap: onFrom,
            onClear: onClearFrom,
          ),
          const SizedBox(width: AppSpace.sm),
          _FilterPill(
            icon: Icons.place_outlined,
            label: l.browseFilterTo,
            value: to,
            onTap: onTo,
            onClear: onClearTo,
          ),
          const SizedBox(width: AppSpace.sm),
          _FilterPill(
            icon: Icons.event_outlined,
            label: dateLabel,
            value: date == null ? null : LocaleFormats.dayMonth(locale, date),
            onTap: onDate,
            onClear: onClearDate,
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    required this.onClear,
  });

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final active = value != null;
    final spoken = active ? '$label: $value' : label;

    return Material(
      color: active ? c.brandSoft : c.surface,
      borderRadius: AppRadius.rPill,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpace.minTapTarget),
        decoration: BoxDecoration(
          borderRadius: AppRadius.rPill,
          border: Border.all(color: active ? c.brandInk : c.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: spoken,
              excludeSemantics: true,
              onTap: onTap,
              child: InkWell(
                onTap: onTap,
                borderRadius: AppRadius.rPill,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: AppSpace.lg,
                    end: active ? AppSpace.xs : AppSpace.lg,
                    top: AppSpace.sm,
                    bottom: AppSpace.sm,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: AppIconSize.small,
                        color: active ? c.brandInk : c.textTertiary,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Text(
                          value ?? label,
                          style: text.labelLarge?.copyWith(
                            color: active ? c.brandInk : c.textSecondary,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (active)
              AppIconButton(
                icon: Icons.close_rounded,
                label: l.browseClearFilter(label),
                onPressed: onClear,
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------

/// Everyone who opted in to a public profile. Travelers are listed by default.
class BrowsePeopleScreen extends ConsumerWidget {
  const BrowsePeopleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    const isSender = true;
    final feed = ref.watch(peopleFeedProvider(isSender));

    return AppScaffold(
      topBar: AppTopBar(title: l.homePeopleSenderTitle, showBack: true),
      body: DiscoverySection<DiscoveryFeed<ProfileCard>>(
        value: feed,
        onRetry: () => ref.invalidate(peopleFeedProvider(isSender)),
        skeleton: ListView(
          padding: AppScrollPadding.page(context),
          children: const [SkeletonCardList(count: 4)],
        ),
        data: (data) {
          if (data.disabled) {
            return AppEmptyState(
              title: l.discoveryProfilesOffTitle,
              body: l.discoveryProfilesOff,
              icon: Icons.pause_circle_outline_rounded,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(peopleFeedProvider(isSender)),
            child: data.items.isEmpty
                ? AppEmptyState(
                    title: l.homePeopleEmptyTitle,
                    body: l.homePeopleEmptyBody,
                    icon: Icons.groups_2_outlined,
                  )
                : PagedFeedList<ProfileCard>(
                    feed: data,
                    onLoadMore: () => ref
                        .read(peopleFeedProvider(isSender).notifier)
                        .loadMore(),
                    itemBuilder: (context, card) => ProfileTile(
                      card: card,
                      width: null,
                      onTap: card.id == null
                          ? null
                          : () => context.openPerson(card.id!),
                    ),
                  ),
          );
        },
      ),
    );
  }
}
