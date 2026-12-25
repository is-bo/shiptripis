/// Everything about one trip that is not needed right now: expected earnings,
/// legs and tickets, updates given on the way, time changes, what it takes,
/// and the ways to edit, pause or cancel it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/deal.dart';
import '../../domain/journey.dart';
import '../../domain/money_perspective.dart';
import '../../domain/money_totals.dart';
import '../../domain/progress.dart';
import '../../domain/schedule_change.dart' show ScheduleChangeStatus;
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../common/status_copy.dart';
import 'journey_create_screen.dart' show journeyRouteFailure;
import 'journey_form_steps.dart' show CarryRefusalLine, parcelSizeLine;
import 'journey_labels.dart';
import 'progress_actions.dart';
import 'progress_widgets.dart';
import 'schedule_change_widgets.dart';
import 'trip_moment.dart';

/// The writes on a trip that both its page and its details can make.
mixin JourneyActions<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  int get journeyId;

  bool busy = false;

  /// The trip went live on this visit.
  void onPublished() {}

  Future<void> publish() async {
    setState(() => busy = true);
    final l = L.of(context);
    try {
      await ref.read(journeyRepositoryProvider).publish(journeyId);
      if (!mounted) return;
      ref.invalidate(journeyDetailProvider(journeyId));
      refreshVolatileState(ref);
      onPublished();
      AppSnack.success(context, l.journeyPublished);
    } on ApiException catch (error) {
      if (!mounted) return;
      AppSnack.failure(context, error, fallback: _publishFailure(error));
    } finally {
      if (mounted) setState(() => busy = false);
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
  Future<void> pause() async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.journeyPauseConfirmTitle,
      body: l.journeyPauseConfirmBody,
      confirmLabel: l.journeyPauseAction,
    );
    if (!confirmed || !mounted) return;
    await _changePause(
      () => ref.read(journeyRepositoryProvider).pause(journeyId),
      l.journeyPaused,
    );
  }

  Future<void> resume() => _changePause(
    () => ref.read(journeyRepositoryProvider).resume(journeyId),
    L.of(context).journeyResumed,
  );

  Future<void> _changePause(
    Future<Journey> Function() change,
    String success,
  ) async {
    setState(() => busy = true);
    final l = L.of(context);
    try {
      await change();
      if (!mounted) return;
      ref.invalidate(journeyDetailProvider(journeyId));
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
        ref.invalidate(journeyDetailProvider(journeyId));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> cancel() async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.journeyCancelConfirmTitle,
      body: l.journeyCancelConfirmBody,
      confirmLabel: l.journeyCancel,
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => busy = true);
    try {
      final result = await ref
          .read(journeyRepositoryProvider)
          .cancel(journeyId);
      if (!mounted) return;
      ref.invalidate(journeyDetailProvider(journeyId));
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
      if (mounted) setState(() => busy = false);
    }
  }
}

/// The parcels this trip carries, from the two lists every other screen
/// already reads. [loading] and [error] only while neither has answered.
({List<CarriedParcel> parcels, bool loading, Object? error}) carriedParcels(
  WidgetRef ref, {
  required int journeyId,
  required int viewerId,
}) {
  final current = ref.watch(currentDealsProvider);
  final history = ref.watch(historyDealsProvider);
  final known = current.hasValue || history.hasValue;
  final error = known ? null : current.error ?? history.error;
  final byId = <int, Deal>{
    for (final deal in [
      ...?history.value,
      // The current list wins: it is the fresher of the two.
      ...?current.value,
    ])
      if (deal.travelerId == viewerId && deal.journeyId == journeyId)
        deal.id: deal,
  };
  return (
    parcels: [
      for (final deal in byId.values)
        if (dealNextStep(deal, viewerId) case final step
            when step.stage != DeliveryStage.closed)
          (deal: deal, step: step),
    ],
    loading: !known && error == null,
    error: error,
  );
}

/// What the traveler gets for these parcels. Every figure is a
/// server-published total, summed only within its own currency: EUR and DZD
/// are never added together.
List<Money> expectedEarnings(List<CarriedParcel> parcels) =>
    sumMoneyByCurrency([
      for (final parcel in parcels)
        ?parcel.deal.terms?.totalFor(MoneyPerspective.traveler),
    ]).values.toList(growable: false)..sort((a, b) {
      if (a.currency == b.currency) return 0;
      if (a.currency == 'EUR') return -1;
      if (b.currency == 'EUR') return 1;
      return a.currency.compareTo(b.currency);
    });

class TripDetailsPage extends ConsumerStatefulWidget {
  const TripDetailsPage({required this.journeyId, super.key});

  final int journeyId;

  @override
  ConsumerState<TripDetailsPage> createState() => _TripDetailsPageState();
}

class _TripDetailsPageState extends ConsumerState<TripDetailsPage>
    with JourneyActions {
  @override
  int get journeyId => widget.journeyId;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final journey = ref.watch(journeyDetailProvider(journeyId)).value;
    return AppScaffold(
      topBar: AppTopBar(
        title: l.tripTabDetails,
        subtitle: journey == null ? null : _headerSubtitle(context, journey),
        showBack: true,
      ),
      body: RefreshIndicator(
        onRefresh: () async => refreshJourney(ref, journeyId),
        child: AsyncView<Journey>(
          value: ref.watch(journeyDetailProvider(journeyId)),
          onRetry: () => ref.invalidate(journeyDetailProvider(journeyId)),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonDetail()],
          ),
          data: (journey) => ListView(
            padding: AppScrollPadding.page(context, top: AppSpace.xs),
            children: _content(context, l, journey),
          ),
        ),
      ),
    );
  }

  static String? _headerSubtitle(BuildContext context, Journey journey) {
    final locale = Localizations.localeOf(context);
    final from = journeyStartLabel(journey);
    final to = journeyDestinationLabel(journey);
    final depart = journey.firstDeparture;
    final zone = journey.legs.firstOrNull?.originPlace?.timeZone;
    final parts = [
      if (journey.legs.isNotEmpty) routeWords(locale, from, to),
      if (depart != null) LocaleFormats.dayMonth(locale, depart, zone: zone),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  List<Widget> _content(BuildContext context, L l, Journey journey) {
    final live = journey.status.isLive;
    final viewerId = ref.watch(accountProvider.select((a) => a?.id)) ?? 0;
    final carried = journey.status.isEditable
        ? null
        : carriedParcels(ref, journeyId: journeyId, viewerId: viewerId);
    final inCareCount = carried == null || carried.loading
        ? null
        : carried.parcels
              .where((p) => p.step.stage == DeliveryStage.inPossession)
              .length;
    final scheduleChanges = live
        ? ref.watch(journeyScheduleChangesProvider(journey.id)).value
        : null;
    final hasWaitingChange = scheduleChanges?.any((c) => c.isWaiting) ?? false;
    final hasScheduleNotice =
        hasWaitingChange ||
        (scheduleChanges?.firstOrNull?.status ==
            ScheduleChangeStatus.withdrawn);
    final progress = live
        ? ref.watch(journeyProgressProvider(journey.id)).value
        : null;
    final lastUpdate = _lastUpdateLine(context, l, journey, progress);
    final rulesRows = _rulesRows(context, l, journey);
    final pauseRows = _actionRows(context, l, journey);

    return [
      if (carried != null) ...[
        _EarningsHero(parcels: carried.parcels, loading: carried.loading),
        const SizedBox(height: AppSpace.md),
      ] else ...[
        HintLine(
          text: journey.autoPublish
              ? l.journeyDraftNextStepsAuto
              : l.journeyDraftNextSteps,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      _LegsCard(journey: journey),
      if (live) ...[
        const SizedBox(height: AppSpace.md),
        AppRowCard(
          children: [
            AppRow(
              key: const ValueKey('trip-progress-row'),
              icon: Icons.campaign_outlined,
              title: l.tripTellSendersTitle,
              subtitle: lastUpdate,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _TripProgressPage(
                    journeyId: journeyId,
                    inCareCount: inCareCount,
                  ),
                ),
              ),
            ),
            if (!hasWaitingChange)
              AppRow(
                key: const ValueKey('trip-change-times-row'),
                icon: Icons.schedule_rounded,
                title: l.tripChangeTimesTitle,
                subtitle: l.tripChangeTimesSubtitle,
                onTap: () => context.openChangeTimes(journey.id),
              ),
          ],
        ),
        if (hasScheduleNotice) ...[
          const SizedBox(height: AppSpace.md),
          ScheduleChangeSection(journeyId: journey.id),
        ],
      ],
      if (rulesRows.isNotEmpty) ...[
        const SizedBox(height: AppSpace.md),
        AppRowCard(children: rulesRows),
      ],
      if (pauseRows.isNotEmpty) ...[
        const SizedBox(height: AppSpace.md),
        if (live && journey.isPausedByStaff) ...[
          InfoNotice(
            message: l.journeyPausedStaffBody,
            tone: StatusTone.waiting,
            icon: Icons.pause_circle_outline_rounded,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        AppRowCard(children: pauseRows),
      ],
    ];
  }

  List<Widget> _rulesRows(BuildContext context, L l, Journey journey) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final handoverLines = _handoverLines(l, locale, journey);
    final maxSize = parcelSizeLine(l, journey.maxParcelSize);
    final hasCarryExtras = !journey.acceptsFragile || maxSize != null;

    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Row(
          crossAxisAlignment: hasCarryExtras
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 40),
              child: Center(
                widthFactor: 1,
                child: Icon(
                  Icons.inventory_2_outlined,
                  size: AppIconSize.large,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: text.titleSmall,
                    child: CarryRefusalLine(
                      refusedKeys: journey.refusedCategories,
                      exceptions: journey.categoryExceptions,
                    ),
                  ),
                  if (!journey.acceptsFragile)
                    Text(
                      l.journeyCarryNoFragile,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  if (maxSize != null)
                    Text(
                      maxSize,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      if (handoverLines.isNotEmpty)
        AppRow(
          icon: Icons.place_outlined,
          title: l.journeyHandoverTitle,
          subtitle: handoverLines.join('\n'),
        ),
      if (journey.notes.isNotEmpty)
        AppRow(
          icon: Icons.notes_rounded,
          title: l.journeyNotesLabel,
          subtitle: journey.notes,
        ),
      if (journey.editable != null)
        AppRow(
          key: const ValueKey('trip-edit-row'),
          icon: journey.canEdit
              ? Icons.edit_outlined
              : Icons.lock_outline_rounded,
          title: l.journeyEditTitle,
          subtitle: journey.editable == false
              ? _editBlockedReason(context, journey)
              : null,
          onTap: journey.canEdit && !busy
              ? () => context.openJourneyEdit(journey.id)
              : null,
        ),
    ];
  }

  List<Widget> _actionRows(BuildContext context, L l, Journey journey) {
    if (journey.status.isFinished) return const [];
    final live = journey.status.isLive;
    return [
      if (live && !journey.isPaused)
        AppRow(
          key: const ValueKey('trip-pause-row'),
          icon: Icons.pause_circle_outline_rounded,
          title: l.journeyPauseAction,
          subtitle: l.tripPauseRowSubtitle,
          onTap: busy ? null : pause,
        ),
      if (live && journey.isPaused && !journey.isPausedByStaff)
        AppRow(
          key: const ValueKey('trip-resume-row'),
          icon: Icons.play_circle_outline_rounded,
          title: l.journeyResumeAction,
          subtitle: l.journeyPausedBannerTitle,
          onTap: busy ? null : resume,
        ),
      _DangerRow(
        key: const ValueKey('trip-cancel-row'),
        icon: Icons.cancel_outlined,
        title: l.journeyCancel,
        onTap: busy ? null : cancel,
      ),
    ];
  }
}

/// Reads one trip and everything on it again.
void refreshJourney(WidgetRef ref, int journeyId) => ref
  ..invalidate(journeyDetailProvider(journeyId))
  ..invalidate(currentDealsProvider)
  ..invalidate(dealHistoryProvider)
  ..invalidate(matchesProvider)
  ..invalidate(journeyProgressProvider(journeyId))
  ..invalidate(journeyScheduleChangesProvider(journeyId));

/// Navy earnings summary: one hero figure per currency (never added), or a
/// plain "No parcels yet" card instead of a zero amount.
class _EarningsHero extends StatelessWidget {
  const _EarningsHero({required this.parcels, required this.loading});

  final List<CarriedParcel> parcels;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final quiet = c.onBrand.withValues(alpha: 0.86);

    if (loading) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpace.gutter),
        decoration: BoxDecoration(
          color: c.moneyCard,
          borderRadius: AppRadius.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.tripYouWillEarn,
              style: text.bodyLarge?.copyWith(color: quiet),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              '—',
              style: AppTypography.heroMoney(context, color: c.onBrand),
            ),
          ],
        ),
      );
    }

    final collected = parcels
        .where(
          (item) =>
              item.deal.pickupConfirmedAt != null ||
              item.step.stage == DeliveryStage.inPossession ||
              item.step.stage == DeliveryStage.delivered,
        )
        .length;
    final delivered = parcels
        .where(
          (item) =>
              item.deal.deliveryConfirmedAt != null ||
              item.step.stage == DeliveryStage.delivered,
        )
        .length;
    final earnings = expectedEarnings(parcels);
    final countsLine = parcels.isEmpty
        ? l.tripParcelsCount(0)
        : [
            l.tripParcelsCount(parcels.length),
            '${l.tripCollectedCount(collected)}, ${l.tripDeliveredCount(delivered)}',
          ].join(' · ');

    if (earnings.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpace.gutter),
        decoration: BoxDecoration(
          color: c.moneyCard,
          borderRadius: AppRadius.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l.tripYouWillEarn,
              style: text.bodyLarge?.copyWith(color: quiet),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              parcels.isEmpty ? l.tripParcelsCount(0) : '—',
              style: parcels.isEmpty
                  ? text.headlineSmall?.copyWith(color: c.onBrand)
                  : AppTypography.heroMoney(context, color: c.onBrand),
            ),
            if (parcels.isNotEmpty) ...[
              const SizedBox(height: AppSpace.xs),
              Text(countsLine, style: text.bodyMedium?.copyWith(color: quiet)),
            ],
          ],
        ),
      );
    }

    if (earnings.length == 1) {
      return MoneyHero(
        amount: earnings.single,
        label: l.tripYouWillEarn,
        side: MoneySide.earns,
        caption: countsLine,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, amount) in earnings.indexed) ...[
          if (i > 0) const SizedBox(height: AppSpace.sm),
          MoneyHero(
            amount: amount,
            label: l.tripYouWillEarn,
            side: MoneySide.earns,
            caption: i == earnings.length - 1 ? countsLine : null,
          ),
        ],
      ],
    );
  }
}

/// One row per leg with mode icon, route, times, flight/distance, room left,
/// and the ticket status pill where a ticket is required.
class _LegsCard extends StatelessWidget {
  const _LegsCard({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final legs = journey.legs;
    if (legs.isEmpty) {
      return AppCard(
        child: AppEmptyState(
          title: l.journeyEmptyLegsTitle,
          body: l.journeyEmptyLegsBody,
          icon: Icons.route_rounded,
          compact: true,
        ),
      );
    }
    final beside = hasRoomBeside(context);

    return AppRowCard(
      children: [
        for (final leg in legs)
          _legRow(context, l, locale, journey.id, leg, beside: beside),
      ],
    );
  }

  Widget _legRow(
    BuildContext context,
    L l,
    Locale locale,
    int journeyId,
    JourneyLeg leg, {
    required bool beside,
  }) {
    final proof = leg.proofRequired
        ? legProofStateStyle(l, leg.proofState)
        : null;
    final pill = proof == null
        ? null
        : StatusPill(
            label: proof.label,
            tone: proof.tone,
            icon: proof.icon,
            compact: true,
          );
    final subtitleParts = [
      ?_legTimes(l, locale, leg),
      ?_legDetail(context, leg),
      if (_capacityLabel(context, leg) case final room when room.isNotEmpty)
        room,
    ];
    return AppRow(
      key: leg.proofRequired ? ValueKey('trip-proof-${leg.id}') : null,
      icon: leg.mode.icon,
      title: _legRoute(locale, legOriginLabel(leg), legDestinationLabel(leg)),
      subtitle: subtitleParts.isEmpty ? null : subtitleParts.join(' · '),
      detail: pill != null && !beside
          ? Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: pill,
              ),
            )
          : null,
      trailing: pill != null && beside ? pill : null,
      onTap: leg.proofRequired
          ? () => context.openLegProof(journeyId, leg.id)
          : null,
    );
  }
}

String? _legTimes(L l, Locale locale, JourneyLeg leg) {
  final depart = leg.departAt;
  final arrive = leg.arriveAt;
  final originZone = leg.originPlace?.timeZone;
  final destZone = leg.destinationPlace?.timeZone;
  if (depart == null && arrive == null) return null;
  if (depart != null && arrive != null) {
    final sameDay =
        PlaceClock.wall(originZone, depart).year ==
            PlaceClock.wall(destZone, arrive).year &&
        PlaceClock.wall(originZone, depart).month ==
            PlaceClock.wall(destZone, arrive).month &&
        PlaceClock.wall(originZone, depart).day ==
            PlaceClock.wall(destZone, arrive).day;
    if (sameDay) {
      return l.tripHours(
        LocaleFormats.time(locale, depart, zone: originZone),
        LocaleFormats.time(locale, arrive, zone: destZone),
      );
    }
    return l.tripHours(
      LocaleFormats.dateTime(locale, depart, zone: originZone),
      LocaleFormats.dateTime(locale, arrive, zone: destZone),
    );
  }
  if (depart != null) {
    return '${l.journeyDeparts} ${LocaleFormats.dateTime(locale, depart, zone: originZone)}';
  }
  return '${l.journeyArrives} ${LocaleFormats.dateTime(locale, arrive!, zone: destZone)}';
}

String _capacityLabel(BuildContext context, JourneyLeg leg) {
  final l = L.of(context);
  return [
    formatCapacity(context, leg.capacityKg),
    if (leg.capacityParcels != null)
      l.journeyCapacityParcelsValue(leg.capacityParcels!),
  ].where((part) => part.isNotEmpty).join(' · ');
}

String _isolateAr(Locale locale, String value) =>
    locale.languageCode == 'ar' ? '\u2066$value\u2069' : value;

String _legRoute(Locale locale, String from, String to) =>
    locale.languageCode == 'ar'
    ? '\u2068$from\u2069 ← \u2068$to\u2069'
    : routeWords(locale, from, to);

String? _legDetail(BuildContext context, JourneyLeg leg) {
  final locale = Localizations.localeOf(context);
  if (leg.flightNumber.isNotEmpty) {
    return _isolateAr(locale, leg.flightNumber);
  }
  if (leg.isOwnerView && leg.distanceMeters != null) {
    return _isolateAr(locale, '${(leg.distanceMeters! / 1000).round()} km');
  }
  if (leg.distanceBand != null) {
    return formatDistanceBand(context, leg.distanceBand);
  }
  return null;
}

String _lastUpdateLine(
  BuildContext context,
  L l,
  Journey journey,
  JourneyProgress? progress,
) {
  final locale = Localizations.localeOf(context);
  if (progress != null) {
    ({LegProgress leg, TrackingEvent event, DateTime? at})? latest;
    for (final leg in progress.legs) {
      for (final event in leg.events) {
        if (event.state != ProgressEventState.confirmed) continue;
        final at = event.confirmedAt;
        if (latest == null ||
            (at != null && (latest.at == null || at.isAfter(latest.at!)))) {
          latest = (leg: leg, event: event, at: at);
        }
      }
    }
    if (latest != null) {
      final step = progressStepLabel(l, latest.leg.mode, latest.event.kind);
      final at = latest.at;
      if (at == null) return step;
      final zone = latest.event.kind == ProgressKind.arrived
          ? latest.leg.destinationTimeZone
          : latest.leg.originTimeZone;
      return l.tripLastUpdate(
        step,
        LocaleFormats.dateTime(locale, at, zone: zone),
      );
    }
  }
  final last = journey.lastProgress;
  if (last != null) {
    final leg = journey.legs.where((row) => row.id == last.legId).firstOrNull;
    final step = progressStepLabel(
      l,
      leg?.mode ?? TransportMode.unknown,
      last.kind,
    );
    final at = last.confirmedAt;
    if (at == null) return step;
    final zone = last.kind == ProgressKind.arrived
        ? leg?.destinationPlace?.timeZone
        : leg?.originPlace?.timeZone;
    return l.tripLastUpdate(
      step,
      LocaleFormats.dateTime(locale, at, zone: zone),
    );
  }
  return l.progressIntro;
}

List<String> _handoverLines(L l, Locale locale, Journey journey) {
  final legs = journey.legs;
  if (legs.isEmpty) return const [];

  String name(int position) => position < legs.length
      ? legOriginLabel(legs[position])
      : legDestinationLabel(legs.last);

  String? zoneAt(int position) => position < legs.length
      ? legs[position].originPlace?.timeZone
      : legs.last.destinationPlace?.timeZone;

  final lines = <String>[];
  final partial = journey.routes.any((route) => !route.enabled);
  if (partial) {
    final carried = [
      for (final route in journey.routes)
        if (route.enabled)
          routeWords(locale, name(route.pickup), name(route.dropoff)),
    ];
    lines.add(l.journeyCarriesRoutes(carried.join(', ')));
  }
  for (final stop in journey.stops) {
    if (!stop.hasHandoverDetail) continue;
    final parts = [
      name(stop.position),
      if (stop.windowStart != null && stop.windowEnd != null)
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
      if (stop.handoverNote.isNotEmpty) stop.handoverNote,
    ];
    lines.add(parts.join(' · '));
  }
  return lines;
}

String _editBlockedReason(BuildContext context, Journey journey) {
  final l = L.of(context);
  return switch (journey.editBlockedCode) {
    'journey_has_dependent_state' => l.journeyEditBlockedDependent,
    'journey_not_owned' => l.journeyErrorNotOwned,
    _ => l.journeyEditBlockedStatus,
  };
}

/// Pushed page holding the full trip-progress stepper and actions.
class _TripProgressPage extends StatelessWidget {
  const _TripProgressPage({required this.journeyId, this.inCareCount});

  final int journeyId;
  final int? inCareCount;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppScaffold(
      topBar: AppTopBar(title: l.tripTellSendersTitle, showBack: true),
      body: ListView(
        padding: AppScrollPadding.page(context, top: AppSpace.xs),
        children: [
          JourneyProgressSection(
            journeyId: journeyId,
            inCareCount: inCareCount,
          ),
        ],
      ),
    );
  }
}

/// A destructive row matching [AppRow]'s geometry and tap target.
class _DangerRow extends StatelessWidget {
  const _DangerRow({
    required this.icon,
    required this.title,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppSpace.minTapTarget + AppSpace.sm,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 40),
              child: Center(
                widthFactor: 1,
                child: Icon(icon, size: AppIconSize.large, color: c.danger),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Text(
                title,
                style: text.titleSmall?.copyWith(color: c.danger),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: AppSpace.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: AppIconSize.large,
                color: c.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(onTap: onTap, borderRadius: AppRadius.rSm, child: row),
      ),
    );
  }
}

/// The route leg by leg, with each stop's time and each leg's mode, space and
/// ticket. Kept for the public trip view in `journey_detail_screen.dart`.
class JourneyRouteLine extends StatelessWidget {
  const JourneyRouteLine({required this.journey, super.key});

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
          tone: leg.proofState == LegProofState.rejected
              ? StatusTone.bad
              : (leg.needsProof ? StatusTone.action : null),
        ),
    ];

    return RouteLine(stops: stops, segments: segments);
  }
}
