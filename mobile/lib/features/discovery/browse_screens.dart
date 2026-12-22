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

import '../../app/app_state.dart';
import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/canonical_place.dart';
import '../../domain/public_discovery.dart';
import '../journeys/journey_route_steps.dart';
import '../journeys/trip_requests_page.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../home/setup_prompt.dart';
import 'alerts_screen.dart';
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
      noneHere: l.browseNoTripsHere,
      mine: const _MyParcelsMatches(),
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

  /// "Find parcels" on a trip looks between the trip's own two cities. A trip
  /// that stops on the way carries on parts of it too, so it looks at every
  /// parcel.
  BrowseFilter? _tripFilter(WidgetRef ref) {
    if (carryJourneyId == null ||
        corridor != null ||
        alertId != null ||
        focusRequestId != null) {
      return null;
    }
    final journey = ref
        .read(myJourneysProvider)
        .value
        ?.where((journey) => journey.id == carryJourneyId)
        .firstOrNull;
    if (journey == null || journey.legs.length != 1) return null;
    final filter = BrowseFilter(
      origin: PlaceRef.forAlert(journey.startPlace),
      destination: PlaceRef.forAlert(journey.destinationPlace),
    );
    return hasCityPair(filter) ? filter : null;
  }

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
        onTap: () =>
            showRequestPreview(context, card, carryJourneyId: carryJourneyId),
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
      noneHere: l.browseNoParcelsHere,
      onTheWay: l.browseParcelsOnWay,
      carryFilter: _tripFilter(ref),
      mine: const _MyTripsMatches(),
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
    required this.noneHere,
    this.onTheWay,
    this.carryFilter,
    this.mine,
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

  /// Said when nothing is posted between the two cities of the filter.
  final String noneHere;

  /// Names a whole list that was read between two cities, with its count.
  final String Function(int count)? onTheWay;

  /// The cities of the traveler's own trip, when the page was opened from it.
  final BrowseFilter? carryFilter;

  /// What fits the member's own parcels or trips, above the whole list.
  final Widget? mine;

  @override
  ConsumerState<_BrowseView<T>> createState() => _BrowseViewState<T>();
}

class _BrowseViewState<T> extends ConsumerState<_BrowseView<T>> {
  late BrowseFilter _filter =
      widget.corridor?.filter ?? widget.carryFilter ?? const BrowseFilter();

  /// The filter row is one press away. It stays open on a route the person
  /// did not choose here, so that what narrows the list is on the page.
  late bool _filtering = widget.alertId != null;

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

  /// The country route the list shows, or null.
  Corridor? get _corridor => Corridor.launchCorridors
      .where(
        (corridor) =>
            corridor.originCountry == _filter.originCountry &&
            corridor.destinationCountry == _filter.destinationCountry,
      )
      .firstOrNull;

  /// The country routes are offered while no city, and no single country,
  /// already says more.
  bool get _offersCorridors =>
      _filter.origin == null &&
      _filter.destination == null &&
      (_corridor != null ||
          (_filter.originCountry == null &&
              _filter.destinationCountry == null));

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
    final current = feed.ofCurrentAccount.value;
    final empty = current != null && !current.disabled && current.items.isEmpty;
    final cities = hasCityPair(_filter);
    final active = [
      _filter.origin ?? _filter.originCountry,
      _filter.destination ?? _filter.destinationCountry,
      _filter.departingAfter,
      _filter.category,
    ].nonNulls.length;
    final counted =
        cities &&
            current != null &&
            !current.hasMore &&
            current.items.isNotEmpty
        ? widget.onTheWay?.call(current.items.length)
        : null;

    return AppScaffold(
      topBar: AppTopBar(
        title: counted ?? widget.title,
        showBack: true,
        // An empty page says its own words in the middle.
        showTitle: !empty,
        actions: [
          AppButton(
            label: active == 0 ? l.browseFilter : l.browseFilterCount(active),
            icon: _filtering ? Icons.expand_less_rounded : Icons.tune_rounded,
            variant: AppButtonVariant.tertiary,
            expand: false,
            onPressed: () => setState(() => _filtering = !_filtering),
          ),
        ],
      ),
      footer: empty && cities ? _emptyActions(context, l) : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_filtering) ...[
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
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: RequestCategoryChips(
                  selected: _filter.category,
                  onSelected: _selectCategory,
                ),
              ),
          ] else if (_offersCorridors)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: CorridorChips(
                selected: _corridor,
                onSelected: (corridor) => setState(
                  () => _filter = BrowseFilter(
                    originCountry: corridor?.originCountry,
                    destinationCountry: corridor?.destinationCountry,
                    departingAfter: _filter.departingAfter,
                    category: _filter.category,
                  ),
                ),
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

  void _lookEverywhere() => setState(() => _filter = const BrowseFilter());

  /// Nothing between these two cities yet: be told, or look at everything.
  Widget _emptyActions(BuildContext context, L l) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (routeAlertOffer(ref, _filter, widget.alertWatches) ==
          RouteAlertOffer.open)
        AppButton(
          label: l.browseTellMe,
          icon: Icons.notifications_none_rounded,
          onPressed: () async {
            if (!await ensureAccount(context, AccountReason.alert) ||
                !context.mounted) {
              return;
            }
            await showRouteAlertForm(
              context,
              ref,
              watches: widget.alertWatches,
              origin: _filter.origin,
              destination: _filter.destination,
            );
          },
        ),
      AppButton(
        label: l.browseLookEverywhere,
        variant: AppButtonVariant.tertiary,
        onPressed: _lookEverywhere,
      ),
    ],
  );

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
    if (feed.items.isEmpty) {
      if (_filter.isEmpty) {
        return AppEmptyState(
          title: widget.emptyTitle,
          body: widget.emptyBody,
          icon: widget.emptyIcon,
          actionLabel: widget.emptyAction,
          onAction: widget.onEmptyAction,
        );
      }
      if (hasCityPair(_filter)) {
        return _NoneHere(
          filter: _filter,
          title: widget.noneHere,
          alert: routeAlertOffer(ref, _filter, widget.alertWatches),
        );
      }
      return AppEmptyState(
        title: l.browseNoMatchTitle,
        body: l.browseNoMatchBody,
        icon: Icons.search_off_rounded,
        actionLabel: l.browseClearFilters,
        onAction: _lookEverywhere,
      );
    }
    // A notification-opened list stays clean: the prompt is for browsing.
    final prompt = feedReady && widget.focusId == null && widget.alertId == null
        ? BrowseSetupPrompt(filter: _filter, watches: widget.alertWatches)
        : null;
    return PagedFeedList<T>(
      feed: feed,
      header: _filter.isEmpty && widget.focusId == null ? widget.mine : null,
      tail: prompt,
      itemBuilder: (context, item) =>
          widget.itemBuilder(context, item, _filter),
      onLoadMore: () => widget.loadMore(ref, _filter),
    );
  }
}

/// The travelers who can take the member's own parcels, one row a parcel.
class _MyParcelsMatches extends ConsumerWidget {
  const _MyParcelsMatches();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    if (ref.watch(isGuestProvider)) return const SizedBox.shrink();
    final groups = ref.watch(senderMatchesProvider).ofCurrentAccount.value;
    final requests = ref.watch(myRequestsProvider).value ?? const [];
    return _Mine(
      title: l.browseForParcels,
      all: l.browseAllTravelers,
      rows: [
        for (final group in groups?.withResults ?? const <SenderMatchGroup>[])
          (
            name: requests
                .where((request) => request.id == group.requestId)
                .firstOrNull
                ?.title,
            stops: placeStops([group.pickup, group.delivery]),
            fits: group.moreAvailable
                ? l.browseTravelersFitMany
                : l.browseTravelersFit(group.results.length),
            onTap: () => context.openDiscovery(group.requestId),
          ),
      ],
    );
  }
}

/// The parcels that fit the member's own trips, one row a trip.
class _MyTripsMatches extends ConsumerWidget {
  const _MyTripsMatches();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    if (ref.watch(isGuestProvider)) return const SizedBox.shrink();
    final groups = ref.watch(travelerMatchesProvider).ofCurrentAccount.value;
    return _Mine(
      title: l.browseForTrips,
      all: l.browseAllParcels,
      rows: [
        for (final group in groups?.withResults ?? const <TravelerMatchGroup>[])
          (
            name: null,
            stops: placeStops([group.origin, group.destination]),
            fits: group.moreAvailable
                ? l.browseParcelsFitMany
                : l.browseParcelsFit(group.results.length),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    TripRequestsPage(journeyId: group.journeyId, live: true),
              ),
            ),
          ),
      ],
    );
  }
}

typedef _MineRow = ({
  String? name,
  List<InlineRouteStop> stops,
  String fits,
  VoidCallback onTap,
});

class _Mine extends StatelessWidget {
  const _Mine({required this.title, required this.all, required this.rows});

  final String title;
  final String all;
  final List<_MineRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QuietHeading(title),
        AppRowCard(
          children: [
            for (final row in rows)
              AppRow(
                icon: Icons.check_circle_outline_rounded,
                title: row.name ?? row.fits,
                subtitle: row.name == null ? null : row.fits,
                detail: row.name != null
                    ? null
                    : InlineRoute(
                        stops: row.stops,
                        style: text.bodyMedium?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                onTap: row.onTap,
              ),
          ],
        ),
        const SizedBox(height: AppSpace.xxl),
        QuietHeading(all),
      ],
    );
  }
}

/// The two cities that were asked for, with nothing between them yet.
class _NoneHere extends StatelessWidget {
  const _NoneHere({
    required this.filter,
    required this.title,
    required this.alert,
  });

  final BrowseFilter filter;
  final String title;

  final RouteAlertOffer alert;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    Widget city(PlaceRef place, double room) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: room * 0.4),
      child: PlaceName(
        label: place.label,
        countryCode: place.countryCode,
        style: text.titleSmall,
      ),
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.x3l),
      children: [
        AppCard(
          child: LayoutBuilder(
            builder: (context, room) => Row(
              children: [
                city(filter.origin!, room.maxWidth),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: AppSpace.md),
                    child: JourneyLine(),
                  ),
                ),
                city(filter.destination!, room.maxWidth),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpace.x3l),
        Text(title, style: text.headlineLarge, textAlign: TextAlign.center),
        const SizedBox(height: AppSpace.sm),
        Text(
          switch (alert) {
            RouteAlertOffer.open => l.browseCanTell,
            RouteAlertOffer.covered => l.browseWillTell,
            RouteAlertOffer.no => l.browseNoMatchBody,
          },
          style: text.bodyLarge?.copyWith(color: context.colors.textSecondary),
          textAlign: TextAlign.center,
        ),
      ],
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
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.gutter,
        vertical: AppSpace.sm,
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
