/// One journey.
///
/// Three jobs, in the order a traveller needs them:
///
/// 1. **Show the route as a route.** The `RouteLine` motif, with each leg's
///    mode, times, capacity and — for a flight — its proof state.
/// 2. **Say precisely why it cannot go live yet.** Publishing is gated on
///    approved proof for every flight leg and on current KYC, and both of
///    those are actionable. A "Publish" button that fails with a shrug is
///    worse than no button.
/// 3. **Show what is out there**, without lying about what the traveller can
///    do with it. In V1 the **sender proposes first**: a traveller cannot
///    offer on a request. The traveler can signal interest, and the sender
///    decides whether to make an offer.
///
/// The leg projection differs by viewer: the owner gets `distance_meters`, a
/// counterparty gets a `distance_band` in its place. `JourneyLeg.isOwnerView`
/// records which arrived, and this screen branches rather than assuming.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/canonical_place.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/discovery.dart';
import '../../domain/journey.dart';
import '../../domain/location.dart';
import '../../domain/money_perspective.dart';
import '../../domain/money_totals.dart';
import '../../domain/offer.dart';
import '../../domain/progress.dart';
import '../../l10n/app_localizations.dart';
import '../common/contact_support.dart';
import '../common/delivery_card.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../common/status_copy.dart';
import '../common/traveler_candidate_card.dart' show modeAccentColor;
import '../discovery/discovery_actions.dart' show CarryRequestButton;
import '../home/setup_prompt.dart';
import '../offers/offer_deadline.dart';
import '../requests/request_labels.dart'
    show itemCategoryLabel, requestWeightLabel;
import 'journey_create_screen.dart' show journeyRouteFailure;
import 'journey_labels.dart';
import 'journey_route_draft.dart' show refusedCategoryLabels;
import 'progress_widgets.dart';
import 'schedule_change_widgets.dart';

final _compatibleRequestsProvider = FutureProvider.autoDispose
    .family<DiscoveryResults, int>((ref, journeyId) async {
      final repo = ref.watch(matchingRepositoryProvider);
      return repo.compatibleRequests(
        journeyId: journeyId,
        cancelToken: cancelOnDispose(ref),
      );
    });

class JourneyDetailScreen extends ConsumerStatefulWidget {
  const JourneyDetailScreen({
    required this.journeyId,
    this.askLegId,
    this.askKind,
    this.askLate = false,
    super.key,
  });

  final int journeyId;

  /// Set by a reminder: open the question for this leg as a sheet.
  final int? askLegId;
  final ProgressKind? askKind;

  /// Set by the reminder's "I'm running late" button: the delay sheet opens
  /// instead of the question, when the server allows a new time.
  final bool askLate;

  @override
  ConsumerState<JourneyDetailScreen> createState() =>
      _JourneyDetailScreenState();
}

class _JourneyDetailScreenState extends ConsumerState<JourneyDetailScreen> {
  bool _busy = false;
  bool _askHandled = false;

  /// This visit published the journey, rather than opening one already live.
  bool _justPublished = false;

  /// A reminder opens its question as a sheet, once, and only while the server
  /// still offers that step: an answered or out-of-date reminder lands on the
  /// stepper and shows what is true now.
  void _maybeAsk(JourneyProgress progress) {
    final legId = widget.askLegId;
    final kind = widget.askKind;
    if (_askHandled || legId == null || kind == null) return;
    _askHandled = true;
    LegProgress? leg;
    for (final candidate in progress.legs) {
      if (candidate.legId == legId) leg = candidate;
    }
    if (leg == null) return;
    // "I'm running late" asks for a new time, not for the question. A reminder
    // that outlived its estimate leaves the question as it always was.
    if (widget.askLate &&
        (leg.canEstimateDeparture || leg.canEstimateArrival)) {
      final delayLeg = leg;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDelaySheet(
          context,
          journeyId: widget.journeyId,
          leg: delayLeg,
          serverTime: progress.serverTime,
        );
      });
      return;
    }
    final questionLeg = leg;
    final offered = questionLeg.nextActions.any(
      (a) => a.kind == kind && a.canReportNow,
    );
    if (!offered) return;
    final event = questionLeg.event(kind);
    final (zone, place) = kind == ProgressKind.arrived
        ? (questionLeg.destinationTimeZone, questionLeg.destinationName)
        : (questionLeg.originTimeZone, questionLeg.originName);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showProgressQuestionSheet(
        context,
        journeyId: widget.journeyId,
        legId: legId,
        kind: kind,
        mode: questionLeg.mode,
        place: place,
        zone: zone,
        scheduledAt: event?.scheduledAt,
        expectedAt: event?.expectedAt,
        leg: questionLeg,
        serverTime: progress.serverTime,
      );
    });
  }

  Future<void> _publish() async {
    setState(() => _busy = true);
    final l = L.of(context);
    try {
      await ref.read(journeyRepositoryProvider).publish(widget.journeyId);
      if (!mounted) return;
      ref.invalidate(journeyDetailProvider(widget.journeyId));
      refreshVolatileState(ref);
      setState(() => _justPublished = true);
      AppSnack.success(context, l.journeyPublished);
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(context, error, fallback: _publishFailure(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Every publish refusal is a specific, fixable thing. Mapping them one by
  /// one is what turns a 409 into an instruction.
  String? _publishFailure(ApiException error) {
    final l = L.of(context);
    return switch (error.code.raw) {
      'journey_status_not_publishable' => l.journeyErrorNotPublishable,
      'journey_has_no_legs' => l.journeyErrorNoLegs,
      'journey_leg_positions_invalid' => l.journeyErrorLegPositions,
      'journey_endpoints_mismatch' => l.journeyErrorEndpointsMismatch,
      'journey_leg_endpoints_invalid' => l.journeyErrorLegEndpoints,
      'journey_leg_time_invalid' => l.journeyErrorLegTime,
      'journey_leg_arrival_required' => l.journeyErrorLegArrivalRequired,
      'journey_legs_disconnected' => l.journeyErrorLegsDisconnected,
      'journey_leg_time_order_invalid' => l.journeyErrorLegTimeOrder,
      'journey_leg_mode_unavailable' ||
      'journey_stop_invalid' => journeyRouteFailure(context, error),
      'traveler_kyc_not_approved' => l.kycRequiredForJourney,
      'flight_proof_not_approved' ||
      'sea_proof_not_approved' => l.journeyPublishBlockedProof,
      'journey_not_owned' => l.journeyErrorNotOwned,
      _ => null,
    };
  }

  /// Takes the journey out of discovery. Reversible, so it asks once and says
  /// what stays as it is: deals already paid for are untouched.
  Future<void> _pause() async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.journeyPauseConfirmTitle,
      body: l.journeyPauseConfirmBody,
      confirmLabel: l.journeyPauseAction,
    );
    if (!confirmed || !mounted) return;
    await _changePause(
      () => ref.read(journeyRepositoryProvider).pause(widget.journeyId),
      l.journeyPaused,
    );
  }

  Future<void> _resume() => _changePause(
    () => ref.read(journeyRepositoryProvider).resume(widget.journeyId),
    L.of(context).journeyResumed,
  );

  Future<void> _changePause(
    Future<Journey> Function() change,
    String success,
  ) async {
    setState(() => _busy = true);
    final l = L.of(context);
    try {
      await change();
      if (!mounted) return;
      ref.invalidate(journeyDetailProvider(widget.journeyId));
      refreshVolatileState(ref);
      AppSnack.success(context, success);
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(
        context,
        error,
        fallback: switch (error.code.raw) {
          'journey_not_pausable' => l.journeyErrorNotPausable,
          'journey_paused_by_staff' => l.journeyErrorPausedByStaff,
          'journey_not_owned' => l.journeyErrorNotOwned,
          _ => null,
        },
      );
      // A pause that is already someone else's, or a journey that moved on:
      // show what is true now.
      if (error.isStale || error.code.raw == 'journey_paused_by_staff') {
        ref.invalidate(journeyDetailProvider(widget.journeyId));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.journeyCancelConfirmTitle,
      body: l.journeyCancelConfirmBody,
      confirmLabel: l.journeyCancel,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      final result = await ref
          .read(journeyRepositoryProvider)
          .cancel(widget.journeyId);
      if (!mounted) return;
      ref.invalidate(journeyDetailProvider(widget.journeyId));
      refreshVolatileState(ref);
      // The released reservations are a real consequence for other people's
      // deliveries, so they are reported rather than swallowed.
      AppSnack.success(
        context,
        result.releasedAllocations > 0
            ? l.journeyReleasedAllocations(result.releasedAllocations)
            : l.journeyCancelled,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(
        context,
        error,
        fallback: switch (error.code.raw) {
          'journey_not_cancellable' => l.journeyErrorNotCancellable,
          'journey_has_funded_deal' => l.journeyErrorHasFundedDeal,
          'journey_not_owned' => l.journeyErrorNotOwned,
          _ => null,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final journey = ref.watch(journeyDetailProvider(widget.journeyId));
    if (widget.askLegId != null && !_askHandled) {
      ref.listen(journeyProgressProvider(widget.journeyId), (_, next) {
        final value = next.value;
        if (value != null) _maybeAsk(value);
      });
      final already = ref.read(journeyProgressProvider(widget.journeyId)).value;
      if (already != null) _maybeAsk(already);
    }

    return AppScaffold(
      topBar: AppTopBar(title: l.journeyTitle, showBack: true),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(journeyDetailProvider(widget.journeyId))
            ..invalidate(currentDealsProvider)
            ..invalidate(dealHistoryProvider)
            ..invalidate(matchesProvider)
            ..invalidate(journeyProgressProvider(widget.journeyId))
            ..invalidate(_compatibleRequestsProvider(widget.journeyId));
        },
        child: AsyncView<Journey>(
          value: journey,
          onRetry: () =>
              ref.invalidate(journeyDetailProvider(widget.journeyId)),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonDetail()],
          ),
          data: (data) {
            final isOwner = account != null && data.travelerId == account.id;
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: AppScrollPadding.pageWithFooter(context),
                  sliver: isOwner
                      ? _OwnerTrip(
                          journey: data,
                          viewerId: account.id,
                          kycVerified: account.isKycVerified,
                          busy: _busy,
                          justPublished: _justPublished,
                          onPause: _pause,
                          onResume: _resume,
                          onCancel: _cancel,
                        )
                      : SliverMainAxisGroup(
                          slivers: [
                            SliverList.list(
                              children: _publicContent(context, l, data),
                            ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
      footer: _publishFooter(journey.value, account?.isKycVerified ?? false),
    );
  }

  /// The public view, unchanged: route and notes for anyone but the owner.
  List<Widget> _publicContent(BuildContext context, L l, Journey data) => [
    _Header(journey: data),
    const SizedBox(height: AppSpace.lg),
    SectionHeader(title: l.journeyRouteShape),
    _Route(journey: data),
    if (data.notes.isNotEmpty) ...[
      const SizedBox(height: AppSpace.lg),
      SectionHeader(title: l.journeyNotesLabel),
      AppInsetGroup(
        child: Text(data.notes, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  ];

  Widget? _publishFooter(Journey? journey, bool kycVerified) {
    if (journey == null || !journey.status.isEditable) return null;
    final l = L.of(context);
    final blocked = journey.legsNeedingProof.isNotEmpty || !kycVerified;

    return AppButton(
      label: l.journeyPublish,
      isLoading: _busy,
      // Disabled rather than hidden: the traveller should see that publishing
      // is the goal, and the blockers above say what stands in the way.
      onPressed: blocked ? null : _publish,
    );
  }
}

enum _TripTab { deliveries, offers, details }

/// The owner's operational dashboard: summary, travel progress when live, and
/// the Deliveries · Offers · Trip details tabs for a published trip.
class _OwnerTrip extends ConsumerStatefulWidget {
  const _OwnerTrip({
    required this.journey,
    required this.viewerId,
    required this.kycVerified,
    required this.busy,
    required this.justPublished,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
  });

  final Journey journey;
  final int viewerId;
  final bool kycVerified;
  final bool busy;
  final bool justPublished;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;

  @override
  ConsumerState<_OwnerTrip> createState() => _OwnerTripState();
}

class _OwnerTripState extends ConsumerState<_OwnerTrip> {
  _TripTab _tab = _TripTab.deliveries;
  String? _stopFilter;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final journey = widget.journey;
    final viewerId = widget.viewerId;
    final live = journey.status.isLive;
    final published = live || journey.status.isFinished;

    final currentDeals = published ? ref.watch(currentDealsProvider) : null;
    final historyDeals = published ? ref.watch(historyDealsProvider) : null;
    final matchesAsync = published ? ref.watch(matchesProvider) : null;
    final dealsHaveValue =
        (currentDeals?.hasValue ?? false) || (historyDeals?.hasValue ?? false);
    final Object? dealsError = !dealsHaveValue && published
        ? (currentDeals!.hasError
              ? currentDeals.error
              : historyDeals!.hasError
              ? historyDeals.error
              : null)
        : null;
    final dealsLoading = !dealsHaveValue && dealsError == null;

    // Each carrying deal once, from the two already-loaded providers.
    final dealsById = <int, Deal>{};
    if (published) {
      for (final source in [
        currentDeals?.value ?? const <Deal>[],
        historyDeals?.value ?? const <Deal>[],
      ]) {
        for (final deal in source) {
          if (deal.travelerId != viewerId || deal.journeyId != journey.id) {
            continue;
          }
          dealsById.putIfAbsent(deal.id, () => deal);
        }
      }
    }
    final activeDeliveries = [
      for (final deal in dealsById.values)
        if (dealNextStep(deal, viewerId).stage != DeliveryStage.closed)
          (deal: deal, step: dealNextStep(deal, viewerId)),
    ];
    final collected = activeDeliveries
        .where(
          (item) =>
              item.deal.pickupConfirmedAt != null ||
              item.step.stage == DeliveryStage.inPossession ||
              item.step.stage == DeliveryStage.delivered,
        )
        .length;
    final delivered = activeDeliveries
        .where(
          (item) =>
              item.deal.deliveryConfirmedAt != null ||
              item.step.stage == DeliveryStage.delivered,
        )
        .length;
    final inCare = activeDeliveries
        .where((item) => item.step.stage == DeliveryStage.inPossession)
        .length;
    final needsAction = activeDeliveries
        .where((item) => item.step.action != null)
        .length;

    // Every figure is a server-published traveler total, summed only within
    // its own currency: EUR and DZD are never added together.
    final amounts = <Money>[];
    for (final item in activeDeliveries) {
      final amount = item.deal.terms?.totalFor(MoneyPerspective.traveler);
      if (amount != null) amounts.add(amount);
    }
    final earnings = sumMoneyByCurrency(amounts).values.toList(growable: false)
      ..sort((a, b) {
        if (a.currency == b.currency) return 0;
        if (a.currency == 'EUR') return -1;
        if (b.currency == 'EUR') return 1;
        return a.currency.compareTo(b.currency);
      });

    final matches = matchesAsync?.value ?? const <Match>[];
    final asks =
        [
          for (final match in matches)
            if (match.journeyId == journey.id &&
                match.travelerId == viewerId &&
                (match.latestOffer?.status.isOpen ?? false))
              match,
        ]..sort((a, b) {
          final waitingA = a.awaitsViewer(viewerId) ? 0 : 1;
          final waitingB = b.awaitsViewer(viewerId) ? 0 : 1;
          if (waitingA != waitingB) return waitingA.compareTo(waitingB);
          final endA = a.latestOffer?.expiresAt;
          final endB = b.latestOffer?.expiresAt;
          if (endA != null && endB != null) return endA.compareTo(endB);
          return 0;
        });
    final asksWaiting = asks.where((m) => m.awaitsViewer(viewerId)).length;

    final slivers = <Widget>[];
    if (journey.status.isEditable &&
        (journey.legsNeedingProof.isNotEmpty || !widget.kycVerified)) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.lg),
            child: _Blockers(
              legsNeedingProof: journey.legsNeedingProof,
              kycVerified: widget.kycVerified,
              journeyId: journey.id,
            ),
          ),
        ),
      );
    }
    slivers.add(
      SliverToBoxAdapter(
        child: _Summary(
          journey: journey,
          booked: activeDeliveries.length,
          collected: collected,
          delivered: delivered,
          earnings: earnings,
        ),
      ),
    );
    if (widget.justPublished) {
      slivers.add(
        SliverToBoxAdapter(
          child: PublishedRoutePrompt.journey(journey: journey),
        ),
      );
    }
    if (live) {
      slivers.add(
        SliverToBoxAdapter(
          child: JourneyProgressSection(
            journeyId: journey.id,
            inCareCount: dealsHaveValue ? inCare : null,
          ),
        ),
      );
    }
    if (journey.isPaused) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: _PausedBanner(
              journey: journey,
              busy: widget.busy,
              onResume: widget.onResume,
            ),
          ),
        ),
      );
    }
    if (published) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: AppSegmentedChoice<_TripTab>(
              key: const ValueKey('trip-tabs'),
              selected: _tab,
              onSelect: (value) => setState(() => _tab = value),
              options: [
                AppChoice(
                  value: _TripTab.deliveries,
                  label: l.tripTabDeliveries,
                  badgeCount: needsAction,
                ),
                AppChoice(
                  value: _TripTab.offers,
                  label: l.tripTabOffers,
                  badgeCount: asksWaiting,
                ),
                AppChoice(value: _TripTab.details, label: l.tripTabDetails),
              ],
            ),
          ),
        ),
      );
      switch (_tab) {
        case _TripTab.deliveries:
          slivers.addAll(
            _deliveriesSlivers(
              context,
              l,
              activeDeliveries,
              dealsLoading: dealsLoading,
              dealsError: dealsError,
            ),
          );
        case _TripTab.offers:
          slivers.addAll(
            _offersSlivers(context, l, matchesAsync, asks, live: live),
          );
        case _TripTab.details:
          slivers.addAll(_detailsSlivers(context, l, journey));
      }
    } else {
      slivers.addAll(_detailsSlivers(context, l, journey));
    }
    return SliverMainAxisGroup(slivers: slivers);
  }

  List<Widget> _deliveriesSlivers(
    BuildContext context,
    L l,
    List<({Deal deal, DealNextStep step})> activeDeliveries, {
    required bool dealsLoading,
    required Object? dealsError,
  }) {
    if (dealsError != null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: InlineFailure(
              error: dealsError,
              onRetry: () {
                ref.invalidate(currentDealsProvider);
                ref.invalidate(dealHistoryProvider);
              },
            ),
          ),
        ),
      ];
    }
    if (dealsLoading) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: AppSpace.lg),
            child: SkeletonCardList(count: 2),
          ),
        ),
      ];
    }

    final journey = widget.journey;
    final stops = journey.legs.length > 1
        ? _stopCities(journey)
        : const <String>[];
    final showFilter = stops.length > 1;
    final activeStop =
        showFilter && _stopFilter != null && stops.contains(_stopFilter)
        ? _stopFilter
        : null;
    final visible = activeStop == null
        ? activeDeliveries
        : activeDeliveries
              .where((item) => _dealAtStop(item.deal, activeStop))
              .toList(growable: false);

    final slivers = <Widget>[];
    if (showFilter) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.xs,
              children: [
                ChoiceChip(
                  key: const ValueKey('trip-stop-all'),
                  label: Text(l.tripStopAll),
                  selected: activeStop == null,
                  onSelected: (_) => setState(() => _stopFilter = null),
                ),
                for (final city in stops)
                  ChoiceChip(
                    key: ValueKey('trip-stop-$city'),
                    label: Text(city),
                    selected: activeStop == city,
                    onSelected: (_) => setState(() => _stopFilter = city),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    if (activeDeliveries.isEmpty) {
      return [
        ...slivers,
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: AppEmptyState(
              title: l.tripDeliveriesEmptyTitle,
              body: l.tripDeliveriesEmptyBody,
              icon: Icons.inventory_2_outlined,
              compact: true,
              actionLabel: l.tripViewOffersAction,
              onAction: () => setState(() => _tab = _TripTab.offers),
              secondaryLabel: journey.status.isLive ? l.homeFindParcels : null,
              onSecondary: journey.status.isLive
                  ? () => context.openBrowseRequests(carryJourneyId: journey.id)
                  : null,
            ),
          ),
        ),
      ];
    }
    if (visible.isEmpty) {
      return [
        ...slivers,
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: InfoNotice(
              message: l.tripDeliveriesStopEmpty,
              tone: StatusTone.neutral,
              icon: Icons.inbox_outlined,
            ),
          ),
        ),
      ];
    }

    final groups = [
      (l.tripGroupIssues, DeliveryStage.issue),
      (l.tripGroupToCollect, DeliveryStage.toCollect),
      (l.tripGroupInCare, DeliveryStage.inPossession),
      (l.tripGroupAwaitingConfirmation, DeliveryStage.awaitingConfirmation),
      (l.tripGroupDelivered, DeliveryStage.delivered),
    ];
    final children = <Widget>[];
    for (final (label, stage) in groups) {
      final items = visible
          .where((item) => item.step.stage == stage)
          .toList(growable: false);
      if (items.isEmpty) continue;
      children.add(_GroupHeader(label: label, count: items.length));
      for (final item in items) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: _DeliveryCard(deal: item.deal, step: item.step),
          ),
        );
      }
    }
    slivers.add(SliverList.list(children: children));
    return slivers;
  }

  List<Widget> _offersSlivers(
    BuildContext context,
    L l,
    AsyncValue<List<Match>>? matchesAsync,
    List<Match> asks, {
    required bool live,
  }) {
    final slivers = <Widget>[];
    if (matchesAsync != null) {
      if (!matchesAsync.hasValue && matchesAsync.hasError) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpace.lg),
              child: InlineFailure(
                error: matchesAsync.error!,
                onRetry: () => ref.invalidate(matchesProvider),
              ),
            ),
          ),
        );
      } else if (!matchesAsync.hasValue) {
        slivers.add(
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: AppSpace.lg),
              child: SkeletonCardList(count: 2),
            ),
          ),
        );
      } else if (asks.isNotEmpty) {
        slivers.add(
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(title: l.tripOffersSection),
                for (final match in asks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.md),
                    child: _AskCard(
                      match: match,
                      viewerId: widget.viewerId,
                      onElapsed: () => ref.invalidate(matchesProvider),
                    ),
                  ),
              ],
            ),
          ),
        );
      } else if (!live) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpace.lg),
              child: AppEmptyState(
                title: l.offerEmptyTitle,
                body: l.offerEmptyBody,
                icon: Icons.handshake_outlined,
                compact: true,
              ),
            ),
          ),
        );
      }
    }
    if (live) {
      slivers.add(_CompatibleRequests(journeyId: widget.journey.id));
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: AppButton(
              label: l.homeFindParcels,
              icon: Icons.search_rounded,
              variant: AppButtonVariant.secondary,
              onPressed: () =>
                  context.openBrowseRequests(carryJourneyId: widget.journey.id),
            ),
          ),
        ),
      );
    }
    return slivers;
  }

  List<Widget> _detailsSlivers(BuildContext context, L l, Journey journey) {
    final text = Theme.of(context).textTheme;
    final proofLegs = [
      for (final leg in journey.legs)
        if (leg.proofRequired) leg,
    ];
    return [
      SliverList.list(
        children: [
          SectionHeader(title: l.journeyRouteShape),
          _Route(journey: journey),
          if (proofLegs.isNotEmpty) ...[
            SectionHeader(title: l.tripDetailsTicketsTitle),
            for (final leg in proofLegs) ...[
              _ProofLegCard(journeyId: journey.id, leg: leg),
              const SizedBox(height: AppSpace.md),
            ],
          ],
          _CarrySummary(journey: journey),
          _HandoverSummary(journey: journey),
          if (journey.status.isLive)
            ScheduleChangeSection(journeyId: journey.id),
          if (journey.notes.isNotEmpty) ...[
            const SizedBox(height: AppSpace.lg),
            SectionHeader(title: l.journeyNotesLabel),
            AppInsetGroup(child: Text(journey.notes, style: text.bodyMedium)),
          ],
          const SizedBox(height: AppSpace.xxl),
          if (journey.editable != null) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton(
                label: l.journeyEditAction,
                icon: Icons.edit_outlined,
                variant: AppButtonVariant.tertiary,
                expand: false,
                onPressed: journey.canEdit && !widget.busy
                    ? () => context.openJourneyEdit(journey.id)
                    : null,
              ),
            ),
            if (journey.editable == false) ...[
              const SizedBox(height: AppSpace.md),
              InfoNotice(
                message: _editBlockedReason(context, journey),
                tone: StatusTone.neutral,
                icon: Icons.lock_outline_rounded,
              ),
            ],
            const SizedBox(height: AppSpace.lg),
          ],
          if (!journey.status.isFinished) ...[
            if (journey.status.isLive && !journey.isPaused) ...[
              AppButton(
                label: l.journeyPauseAction,
                icon: Icons.pause_circle_outline_rounded,
                variant: AppButtonVariant.secondary,
                onPressed: widget.busy ? null : widget.onPause,
              ),
              const SizedBox(height: AppSpace.md),
            ],
            AppButton(
              label: l.journeyCancel,
              variant: AppButtonVariant.destructive,
              onPressed: widget.busy ? null : widget.onCancel,
            ),
          ],
        ],
      ),
    ];
  }
}

/// The top of the owner's dashboard: route with every stop, dates, transport
/// chips, status and the compact figures. Earnings are server totals, per
/// currency, and labelled expected rather than paid.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.journey,
    required this.booked,
    required this.collected,
    required this.delivered,
    required this.earnings,
  });

  final Journey journey;
  final int booked;
  final int collected;
  final int delivered;
  final List<Money> earnings;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final copy = journey.isPaused
        ? StatusCopy(
            label: l.journeyStatusPaused,
            tone: StatusTone.waiting,
            icon: Icons.pause_circle_outline_rounded,
          )
        : journeyStatusCopy(context, journey.status);
    final modes = _journeyModes(journey);
    final stops = _routeStops(journey);
    final departure = journey.firstDeparture;
    final arrival = journey.legs.isEmpty ? null : journey.legs.last.arriveAt;
    final departureZone = journey.legs.isEmpty
        ? null
        : journey.legs.first.originPlace?.timeZone;
    final arrivalZone = journey.legs.isEmpty
        ? null
        : journey.legs.last.destinationPlace?.timeZone;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              if (modes.isNotEmpty)
                Wrap(
                  spacing: AppSpace.md,
                  runSpacing: AppSpace.xs,
                  children: [
                    for (final mode in modes)
                      ModeChip(
                        mode: mode,
                        label: transportModeLabel(context, mode),
                      ),
                  ],
                ),
              StatusPill(
                label: copy.label,
                tone: copy.tone,
                icon: copy.icon,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (stops.isNotEmpty)
            InlineRoute(
              stops: stops,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            )
          else
            RouteSummary(
              from: journeyStartLabel(journey),
              to: journeyDestinationLabel(journey),
            ),
          if (departure != null) ...[
            const SizedBox(height: AppSpace.md),
            _DateLine(
              icon: Icons.event_outlined,
              text:
                  '${l.journeyDeparts} '
                  '${LocaleFormats.dateTime(locale, departure, zone: departureZone)}',
            ),
          ],
          if (arrival != null) ...[
            const SizedBox(height: AppSpace.xs),
            _DateLine(
              icon: Icons.flag_outlined,
              text:
                  '${l.journeyArrives} '
                  '${LocaleFormats.dateTime(locale, arrival, zone: arrivalZone)}',
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Divider(height: 1, color: c.hairline),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: AppSpace.lg,
            runSpacing: AppSpace.sm,
            children: [
              _Figure(
                key: const ValueKey('trip-figure-booked'),
                label: l.tripFigureBooked,
                child: Text(
                  '$booked',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _Figure(
                key: const ValueKey('trip-figure-collected'),
                label: l.tripFigureCollected,
                child: Text(
                  '$collected',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _Figure(
                key: const ValueKey('trip-figure-delivered'),
                label: l.tripFigureDelivered,
                child: Text(
                  '$delivered',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _Figure(
                key: const ValueKey('trip-figure-expected'),
                label: l.tripFigureExpected,
                child: earnings.isEmpty
                    ? Text(
                        '—',
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : Wrap(
                        spacing: AppSpace.sm,
                        runSpacing: AppSpace.xs,
                        children: [
                          for (final amount in earnings)
                            MoneyText(
                              amount,
                              weight: 700,
                              semanticPrefix: l.tripFigureExpected,
                            ),
                        ],
                      ),
              ),
            ],
          ),
          if (journey.status.isEditable) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              l.journeyDraftNextSteps,
              style: text.bodySmall?.copyWith(color: c.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

class _DateLine extends StatelessWidget {
  const _DateLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Icon(icon, size: AppIconSize.small, color: c.textTertiary),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.child, super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: AppSpace.xs),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.colors.textSecondary),
        ),
      ],
    ),
  );
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.lg, bottom: AppSpace.sm),
    child: Semantics(
      header: true,
      child: Text(
        L.of(context).tripGroupHeader(label, count),
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// One carrying deal on the trip dashboard, in the shared parcel card.
class _DeliveryCard extends StatelessWidget {
  const _DeliveryCard({required this.deal, required this.step});

  final Deal deal;
  final DealNextStep step;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final sender = deal.counterparty?.name.trim() ?? '';
    final action = step.action;
    final matchId = deal.matchId;
    return ParcelCard(
      key: ValueKey('trip-delivery-${deal.id}'),
      title: dealParcelName(l, deal),
      category: deal.parcel?.category ?? ItemCategory.unknown,
      fromLabel: deal.pickupCity,
      toLabel: deal.deliveryCity,
      weightKg: deal.parcel?.weightKg,
      counterpartyLabel: sender.isEmpty ? null : l.tripDeliveryFrom(sender),
      situation: dealSituationCopy(l, deal, step),
      actionLabel: action == null ? null : nextActionLabel(l, action),
      onAction: action == null
          ? null
          : () => openNextAction(context, deal, action),
      onMessage: matchId == null
          ? null
          : () => context.openChatThread(matchId, dealId: deal.id),
      onTap: () => context.openDeal(deal.id),
    );
  }
}

class _AskCard extends StatelessWidget {
  const _AskCard({
    required this.match,
    required this.viewerId,
    required this.onElapsed,
  });

  final Match match;
  final int viewerId;
  final VoidCallback onElapsed;

  @override
  Widget build(BuildContext context) {
    final offer = match.latestOffer;
    if (offer == null) return const SizedBox.shrink();
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final awaits = match.awaitsViewer(viewerId);
    final senderName = match.counterpartyName(viewerId).trim();
    final parcelTitle = _matchParcelName(l, match);
    final from = match.parcel?.origin?.coarseLabel ?? '';
    final to = match.parcel?.destination?.coarseLabel ?? '';
    final amount = offer.amountFor(MoneyPerspective.traveler);

    return AppCard(
      key: ValueKey('trip-ask-${match.id}'),
      accent: awaits ? StatusTone.action : null,
      onTap: () => context.openNegotiation(match.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              Text(l.offerTravelerHeading(senderName), style: text.titleSmall),
              if (awaits)
                StatusPill(
                  label: l.offerAwaitingYou,
                  tone: StatusTone.action,
                  icon: Icons.reply_rounded,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            parcelTitle,
            style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (from.isNotEmpty && to.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            RouteSummary(
              from: from,
              to: to,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          if (amount != null) ...[
            const SizedBox(height: AppSpace.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.moneyYouReceive,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                MoneyText(
                  amount,
                  semanticPrefix: l.moneyYouReceive,
                  color: c.textPrimary,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          OfferDeadline(
            offer: offer,
            viewerId: viewerId,
            dense: true,
            onElapsed: onElapsed,
          ),
        ],
      ),
    );
  }
}

class _ProofLegCard extends StatelessWidget {
  const _ProofLegCard({required this.journeyId, required this.leg});

  final int journeyId;
  final JourneyLeg leg;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final style = legProofStateStyle(l, leg.proofState);
    return AppCard(
      key: ValueKey('trip-proof-${leg.id}'),
      onTap: () => context.openLegProof(journeyId, leg.id),
      child: Row(
        children: [
          Icon(
            leg.mode.icon,
            size: AppIconSize.medium,
            color: modeAccentColor(context, leg.mode),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(
              l.proofLegLabel(
                leg.position + 1,
                legOriginLabel(leg),
                legDestinationLabel(leg),
              ),
              style: text.titleSmall,
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          StatusPill(
            label: style.label,
            tone: style.tone,
            icon: style.icon,
            compact: true,
          ),
        ],
      ),
    );
  }
}

List<InlineRouteStop> _routeStops(Journey journey) {
  final stops = <InlineRouteStop>[];
  void add(String label) {
    if (label.trim().isEmpty) return;
    if (stops.isNotEmpty && stops.last.label == label) return;
    stops.add(InlineRouteStop(label: label));
  }

  if (journey.legs.isEmpty) {
    add(journeyStartLabel(journey));
    add(journeyDestinationLabel(journey));
    return stops;
  }
  for (final leg in journey.legs) {
    add(legOriginLabel(leg));
    add(legDestinationLabel(leg));
  }
  return stops;
}

List<TransportMode> _journeyModes(Journey journey) {
  final present = journey.legs
      .map((leg) => leg.mode)
      .where((mode) => mode != TransportMode.unknown)
      .toSet();
  return [
    for (final mode in const [
      TransportMode.flight,
      TransportMode.sea,
      TransportMode.drive,
    ])
      if (present.contains(mode)) mode,
  ];
}

List<String> _stopCities(Journey journey) {
  final cities = <String>[];
  final seen = <String>{};
  void add(String raw) {
    final city = raw.trim();
    if (city.isEmpty) return;
    if (seen.add(city.toLowerCase())) cities.add(city);
  }

  for (final leg in journey.legs) {
    add(_stopCity(leg.originPlace, leg.origin));
    add(_stopCity(leg.destinationPlace, leg.destination));
  }
  return cities;
}

String _stopCity(CanonicalPlace? place, AppLocation? location) {
  final locality = place?.matchingLocalityName?.trim() ?? '';
  if (locality.isNotEmpty) return locality;
  if (place != null) return place.name.trim();
  return location?.coarseLabel.trim() ?? '';
}

bool _dealAtStop(Deal deal, String stop) {
  String norm(String? value) => (value ?? '').trim().toLowerCase();
  final city = norm(stop);
  return city.isNotEmpty &&
      (norm(deal.pickupCity) == city || norm(deal.deliveryCity) == city);
}

String _matchParcelName(L l, Match match) {
  final parcel = match.parcel;
  if (parcel == null) return l.parcelFallbackName;
  final title = parcel.title.trim();
  if (title.isNotEmpty) return title;
  return itemCategoryLabel(l, parcel.category);
}

String _editBlockedReason(BuildContext context, Journey journey) {
  final l = L.of(context);
  return switch (journey.editBlockedCode) {
    'journey_has_dependent_state' => l.journeyEditBlockedDependent,
    'journey_not_owned' => l.journeyErrorNotOwned,
    _ => l.journeyEditBlockedStatus,
  };
}

class _Header extends StatelessWidget {
  const _Header({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final copy = journeyStatusCopy(context, journey.status);
    final locale = Localizations.localeOf(context);
    final departure = journey.firstDeparture;

    return AppCard(
      accent: copy.tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.journeyLegCount(journey.legs.length),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: context.colors.textTertiary,
                  ),
                ),
              ),
              StatusPill(
                label: copy.label,
                tone: copy.tone,
                icon: copy.icon,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          RouteSummary(
            from: journeyStartLabel(journey),
            to: journeyDestinationLabel(journey),
          ),
          if (departure != null) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              LocaleFormats.dateTime(
                locale,
                departure,
                zone: journey.legs.first.originPlace?.timeZone,
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (journey.status.isEditable) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              l.journeyDraftNextSteps,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Everything standing between this journey and being live.
class _Blockers extends StatelessWidget {
  const _Blockers({
    required this.legsNeedingProof,
    required this.kycVerified,
    required this.journeyId,
  });

  final List<JourneyLeg> legsNeedingProof;
  final bool kycVerified;
  final int journeyId;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (legsNeedingProof.isEmpty && kycVerified) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!kycVerified) ...[
          InfoNotice(
            message: l.kycRequiredForJourney,
            tone: StatusTone.action,
            icon: Icons.verified_user_outlined,
            actionLabel: l.kycStartAction,
            onAction: () => context.openKyc(),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        if (legsNeedingProof.isNotEmpty) ...[
          SectionHeader(
            title: l.journeyLegsNeedProofTitle,
            subtitle: l.journeyPublishBlockedProof,
          ),
          for (final leg in legsNeedingProof) ...[
            AppCard(
              accent: StatusTone.action,
              onTap: () => context.openLegProof(journeyId, leg.id),
              child: Row(
                children: [
                  Icon(
                    leg.mode.icon,
                    size: AppIconSize.medium,
                    color: modeAccentColor(context, leg.mode),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.proofLegLabel(
                            leg.position + 1,
                            legOriginLabel(leg),
                            legDestinationLabel(leg),
                          ),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          legProofStateStyle(l, leg.proofState).label,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: context.colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: AppIconSize.medium,
                    color: context.colors.textTertiary,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
          ],
        ],
      ],
    );
  }
}

class _Route extends StatelessWidget {
  const _Route({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final legs = journey.legs;
    if (legs.isEmpty) {
      return AppEmptyState(
        title: l.journeyEmptyLegsTitle,
        body: l.journeyEmptyLegsBody,
        icon: Icons.route_rounded,
        compact: true,
      );
    }

    // N legs join N+1 stops: every leg's origin, plus the final destination.
    // Each stop carries its own context line — "Jijel Wilaya", "Paris
    // department" — so a route of four unfamiliar names is readable without
    // decoding the cards underneath it.
    final stops = <RouteStop>[
      for (final leg in legs)
        RouteStop(
          label: legOriginLabel(leg),
          detail: endpointContext(context, leg.originPlace, leg.origin),
          timeLabel: leg.departAt == null
              ? null
              : '${l.journeyDeparts} '
                    '${LocaleFormats.dateTime(locale, leg.departAt!, zone: leg.originPlace?.timeZone)}',
        ),
      RouteStop(
        label: legDestinationLabel(legs.last),
        detail: endpointContext(
          context,
          legs.last.destinationPlace,
          legs.last.destination,
        ),
        timeLabel: legs.last.arriveAt == null
            ? null
            : '${l.journeyArrives} '
                  '${LocaleFormats.dateTime(locale, legs.last.arriveAt!, zone: legs.last.destinationPlace?.timeZone)}',
      ),
    ];

    final segments = [
      for (final leg in legs)
        RouteSegment(
          mode: leg.mode,
          modeLabel: transportModeLabel(context, leg.mode),
          detail: _legDetail(context, leg),
          capacityLabel: _capacityLabel(context, leg),
          // A leg whose ticket was refused carries a state of its own, and the
          // connector is where that belongs.
          tone: leg.proofState == LegProofState.rejected
              ? StatusTone.bad
              : (leg.needsProof ? StatusTone.action : null),
        ),
    ];

    return RouteLine(stops: stops, segments: segments);
  }

  /// Weight first, then the parcel limit when the traveller declared one.
  String _capacityLabel(BuildContext context, JourneyLeg leg) {
    final l = L.of(context);
    return [
      formatCapacity(context, leg.capacityKg),
      if (leg.capacityParcels != null)
        l.journeyCapacityParcelsValue(leg.capacityParcels!),
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  /// Flight number for a flight; the distance the viewer is entitled to for a
  /// drive — exact metres for the owner, a band for anyone else.
  String? _legDetail(BuildContext context, JourneyLeg leg) {
    if (leg.flightNumber.isNotEmpty) return leg.flightNumber;
    if (leg.isOwnerView && leg.distanceMeters != null) {
      return '${(leg.distanceMeters! / 1000).round()} km';
    }
    if (leg.distanceBand != null) {
      return formatDistanceBand(context, leg.distanceBand);
    }
    return null;
  }
}

/// The journey is out of discovery, and who can bring it back.
///
/// A traveller's own pause has a Resume button. A staff pause does not, and
/// never says why: the reason stays with staff, and the traveller is told to
/// contact support.
class _PausedBanner extends ConsumerWidget {
  const _PausedBanner({
    required this.journey,
    required this.busy,
    required this.onResume,
  });

  final Journey journey;
  final bool busy;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final byStaff = journey.isPausedByStaff;
    final supportEmail = supportEmailOf(ref);

    // Only support can resume a staff pause, so the banner offers the way to
    // reach support, or says nothing about it while the server has no address.
    return InfoNotice(
      title: l.journeyPausedBannerTitle,
      message: !byStaff
          ? l.journeyPausedBannerBody
          : supportEmail == null
          ? l.journeyPausedStaffBodyNoContact
          : l.journeyPausedStaffBody,
      tone: StatusTone.waiting,
      icon: Icons.pause_circle_outline_rounded,
      actionLabel: byStaff
          ? (supportEmail == null ? null : l.actionContactSupport)
          : l.journeyResumeAction,
      onAction: byStaff
          ? (supportEmail == null
                ? null
                : () => openSupportEmail(context, supportEmail))
          : busy
          ? null
          : onResume,
    );
  }
}

/// Where parcels can change hands on this route: the window and note of the
/// stops that have one, and — when the trip does not carry every route — the
/// pickup → drop-off pairs it does carry.
class _HandoverSummary extends StatelessWidget {
  const _HandoverSummary({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final legs = journey.legs;
    if (legs.isEmpty) return const SizedBox.shrink();

    String name(int position) => position < legs.length
        ? legOriginLabel(legs[position])
        : legDestinationLabel(legs.last);

    // A stop's own clock: the place where the leg at its position starts, or
    // the final destination for the last stop.
    String? zoneAt(int position) => position < legs.length
        ? legs[position].originPlace?.timeZone
        : legs.last.destinationPlace?.timeZone;

    final rows = [
      for (final stop in journey.stops)
        if (stop.hasHandoverDetail) stop,
    ];
    // Only a trip that leaves a route out says which ones it carries; when
    // every route is on there is nothing to explain.
    final partial = journey.routes.any((route) => !route.enabled);
    final carried = [
      for (final route in journey.routes)
        if (route.enabled) '${name(route.pickup)} → ${name(route.dropoff)}',
    ];
    if (rows.isEmpty && !partial) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.journeyHandoverTitle),
        AppInsetGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (partial) ...[
                Text(
                  l.journeyCarriesRoutes(carried.join(', ')),
                  style: text.bodyMedium,
                ),
                if (rows.isNotEmpty) const SizedBox(height: AppSpace.md),
              ],
              for (final stop in rows) ...[
                Text(name(stop.position), style: text.titleSmall),
                if (stop.windowStart != null && stop.windowEnd != null)
                  Text(
                    l.journeyHandoverWindow(
                      LocaleFormats.dateTime(
                        locale,
                        stop.windowStart!,
                        zone: zoneAt(stop.position),
                      ),
                      LocaleFormats.dateTime(
                        locale,
                        stop.windowEnd!,
                        zone: zoneAt(stop.position),
                      ),
                    ),
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                if (stop.handoverNote.isNotEmpty)
                  Text(stop.handoverNote, style: text.bodySmall),
                if (stop != rows.last) const SizedBox(height: AppSpace.md),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// What this traveller will not take, when that is anything.
class _CarrySummary extends ConsumerWidget {
  const _CarrySummary({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final categories = ref.watch(parcelCategoriesProvider(null));
    final roots = categories.value;
    final refused = refusedCategoryLabels(
      refusedKeys: journey.refusedCategories,
      roots: roots,
      locale: locale,
      legacyLabel: (category) => itemCategoryLabel(l, category),
      exceptions: journey.categoryExceptions,
    );
    final acceptedExceptions = [
      if (roots == null || roots.isEmpty)
        for (final entry in journey.categoryExceptions.entries)
          if (entry.value) entry.key,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.journeyCarryTitle),
        AppInsetGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                refused.isEmpty
                    ? l.journeyCarryAll
                    : l.journeyCarryRefuses(refused.join(', ')),
                style: text.bodyMedium,
              ),
              if (acceptedExceptions.isNotEmpty)
                Text(
                  l.journeyCarryAcceptedExceptions(
                    acceptedExceptions.join(', '),
                  ),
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
              if (!journey.acceptsFragile)
                Text(l.journeyCarryNoFragile, style: text.bodyMedium),
              if (journey.maxParcelSize != ParcelSizeLimit.any)
                Text(
                  l.journeyBiggestParcel(switch (journey.maxParcelSize) {
                    ParcelSizeLimit.small =>
                      '${l.requestSizeSmall} (${l.requestSizeSmallHelp})',
                    ParcelSizeLimit.medium =>
                      '${l.requestSizeMedium} (${l.requestSizeMediumHelp})',
                    ParcelSizeLimit.any => '',
                  }),
                  style: text.bodyMedium,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Parcels this journey could carry.
///
/// Read-only by design: in V1 the sender proposes first, so there is nothing
/// for the traveller to press here. Saying that plainly is better than an
/// affordance that does not exist.
///
/// Returns slivers, so a long result list is built lazily.
class _CompatibleRequests extends ConsumerWidget {
  const _CompatibleRequests({required this.journeyId});

  final int journeyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final results = ref.watch(_compatibleRequestsProvider(journeyId));

    // Every state but the result list keeps the section's start-aligned
    // column, exactly as it was laid out before the list went lazy.
    Widget inSection(Widget child) => SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [child],
      ),
    );

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(title: l.tripOffersCompatibleTitle),
              InfoNotice(
                title: l.journeyMatchesInfoTitle,
                message: l.journeyMatchesInfoBody,
                icon: Icons.info_outline_rounded,
              ),
              const SizedBox(height: AppSpace.md),
            ],
          ),
        ),
        AsyncView<DiscoveryResults>(
          value: results,
          onRetry: () => ref.invalidate(_compatibleRequestsProvider(journeyId)),
          loading: () => inSection(const SkeletonCardList(count: 2)),
          error: (error) => inSection(
            InlineFailure(
              error: error,
              onRetry: () =>
                  ref.invalidate(_compatibleRequestsProvider(journeyId)),
            ),
          ),
          data: (data) {
            if (data.candidates.isEmpty) {
              return inSection(
                AppEmptyState(
                  title: l.discoveryEmptyRequestsTitle,
                  body: l.discoveryEmptyRequestsBody,
                  icon: Icons.inventory_2_outlined,
                  compact: true,
                ),
              );
            }
            return SliverList.builder(
              itemCount: data.candidates.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                child: _CandidateCard(
                  candidate: data.candidates[index],
                  journeyId: journeyId,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({required this.candidate, required this.journeyId});

  final DiscoveryCandidate candidate;
  final int journeyId;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final request = candidate.request;
    final pricing = candidate.pricing;
    if (request == null) return const SizedBox.shrink();
    final weight = requestWeightLabel(
      context,
      request.actualWeightKg,
      request.category,
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RouteSummary(
            from: request.pickup?.coarseLabel ?? '',
            to: request.delivery?.coarseLabel ?? '',
          ),
          if (request.pickupWindowPassed) ...[
            const SizedBox(height: AppSpace.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: StatusPill(
                label: l.discoveryPickupTimePassed,
                tone: StatusTone.waiting,
                icon: Icons.schedule_rounded,
                compact: true,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: AppSpace.md,
            runSpacing: AppSpace.xs,
            children: [
              if (weight.isNotEmpty)
                Text(
                  weight,
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
              if (candidate.compatibility != null)
                Text(
                  formatDetour(
                    context,
                    candidate.compatibility!.totalAddedDistance,
                  ),
                  style: text.bodySmall?.copyWith(color: c.textSecondary),
                ),
            ],
          ),
          if (request.readyWindowStart != null &&
              request.readyWindowEnd != null)
            DetailRow(
              label: l.requestReadyWindow,
              value: Text(
                LocaleFormats.range(
                  locale,
                  request.readyWindowStart!,
                  request.readyWindowEnd!,
                  zone: request.pickupTimeZone,
                ),
              ),
            ),
          if (request.deadlineAt != null)
            DetailRow(
              label: l.requestDeadline,
              value: Text(
                LocaleFormats.dateTime(
                  locale,
                  request.deadlineAt!,
                  zone: request.deliveryTimeZone,
                ),
              ),
            ),
          // The traveller sees the enforced floor. The server deliberately
          // withholds the recommendation from this endpoint, so nothing here
          // shows or implies one.
          if (pricing?.minimumReward != null) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              '${l.moneyMinimumReward}: '
              '${pricing!.minimumReward!.format(locale)}',
              style: text.labelMedium?.copyWith(color: c.textSecondary),
            ),
          ],
          CarryRequestButton(
            key: ValueKey((request.id, journeyId)),
            requestId: request.id,
            journeyId: journeyId,
            differences: candidate.compatibility?.rejectionCodes ?? const [],
            routeDifference: candidate.routeDifference,
          ),
        ],
      ),
    );
  }
}
