/// Everything about one trip that is not needed right now: its figures, the
/// updates given on the way, the route leg by leg, the tickets, what it takes,
/// and the ways to change, pause or cancel it.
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
import '../../domain/deal.dart';
import '../../domain/journey.dart';
import '../../domain/money_perspective.dart';
import '../../domain/money_totals.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../common/status_copy.dart';
import 'journey_create_screen.dart' show journeyRouteFailure;
import 'journey_form_steps.dart' show CarryRefusalLine, parcelSizeLine;
import 'journey_labels.dart';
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
    return AppScaffold(
      topBar: AppTopBar(title: l.tripTabDetails, showBack: true),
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
            padding: AppScrollPadding.page(context),
            children: _content(context, l, journey),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, L l, Journey journey) {
    final text = Theme.of(context).textTheme;
    final live = journey.status.isLive;
    final viewerId = ref.watch(accountProvider.select((a) => a?.id)) ?? 0;
    final carried = journey.status.isEditable
        ? null
        : carriedParcels(ref, journeyId: journeyId, viewerId: viewerId);
    final proofLegs = [
      for (final leg in journey.legs)
        if (leg.proofRequired) leg,
    ];
    return [
      if (carried != null)
        _Figures(parcels: carried.parcels)
      else
        HintLine(
          text: journey.autoPublish
              ? l.journeyDraftNextStepsAuto
              : l.journeyDraftNextSteps,
        ),
      if (live)
        JourneyProgressSection(
          journeyId: journeyId,
          inCareCount: carried == null || carried.loading
              ? null
              : carried.parcels
                    .where((p) => p.step.stage == DeliveryStage.inPossession)
                    .length,
        ),
      SectionHeader(title: l.journeyRouteShape),
      AppCard(child: JourneyRouteLine(journey: journey)),
      if (proofLegs.isNotEmpty) ...[
        SectionHeader(title: l.tripDetailsTicketsTitle),
        AppRowCard(
          children: [
            for (final leg in proofLegs)
              _ProofLegRow(
                key: ValueKey('trip-proof-${leg.id}'),
                journeyId: journey.id,
                leg: leg,
              ),
          ],
        ),
      ],
      _CarrySummary(journey: journey),
      _HandoverSummary(journey: journey),
      if (live) ScheduleChangeSection(journeyId: journey.id),
      if (journey.notes.isNotEmpty) ...[
        SectionHeader(title: l.journeyNotesLabel),
        AppCard(child: Text(journey.notes, style: text.bodyMedium)),
      ],
      const SizedBox(height: AppSpace.xxl),
      if (journey.editable != null) ...[
        AppButton(
          label: l.journeyEditAction,
          icon: Icons.edit_outlined,
          variant: AppButtonVariant.secondary,
          onPressed: journey.canEdit && !busy
              ? () => context.openJourneyEdit(journey.id)
              : null,
        ),
        if (journey.editable == false) ...[
          const SizedBox(height: AppSpace.md),
          HintLine(
            text: _editBlockedReason(context, journey),
            icon: Icons.lock_outline_rounded,
          ),
        ],
        const SizedBox(height: AppSpace.lg),
      ],
      if (!journey.status.isFinished) ...[
        if (live && !journey.isPaused) ...[
          AppButton(
            label: l.journeyPauseAction,
            icon: Icons.pause_circle_outline_rounded,
            variant: AppButtonVariant.secondary,
            onPressed: busy ? null : pause,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        AppButton(
          label: l.journeyCancel,
          variant: AppButtonVariant.destructive,
          onPressed: busy ? null : cancel,
        ),
      ],
    ];
  }
}

/// Reads one trip and everything on it again.
void refreshJourney(WidgetRef ref, int journeyId) => ref
  ..invalidate(journeyDetailProvider(journeyId))
  ..invalidate(currentDealsProvider)
  ..invalidate(dealHistoryProvider)
  ..invalidate(matchesProvider)
  ..invalidate(journeyProgressProvider(journeyId));

/// How many parcels, how far they are, and what they will bring. Earnings are
/// labelled expected rather than paid.
class _Figures extends StatelessWidget {
  const _Figures({required this.parcels});

  final List<CarriedParcel> parcels;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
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
    Widget count(String key, String label, int value) => DetailRow(
      key: ValueKey('trip-figure-$key'),
      label: label,
      value: Text('$value'),
      emphasise: true,
    );
    return AppRowCard(
      children: [
        count('booked', l.tripFigureBooked, parcels.length),
        count('collected', l.tripFigureCollected, collected),
        count('delivered', l.tripFigureDelivered, delivered),
        DetailRow(
          key: const ValueKey('trip-figure-expected'),
          label: l.tripFigureExpected,
          emphasise: true,
          value: earnings.isEmpty
              ? const Text('—')
              : Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xs,
                  children: [
                    for (final amount in earnings)
                      MoneyText(
                        amount,
                        side: MoneySide.earns,
                        showEuros: true,
                        alignment: CrossAxisAlignment.start,
                        weight: 700,
                        semanticPrefix: l.tripFigureExpected,
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _ProofLegRow extends StatelessWidget {
  const _ProofLegRow({required this.journeyId, required this.leg, super.key});

  final int journeyId;
  final JourneyLeg leg;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final style = legProofStateStyle(l, leg.proofState);
    return AppRow(
      icon: leg.mode.icon,
      title: l.proofLegLabel(
        leg.position + 1,
        legOriginLabel(leg),
        legDestinationLabel(leg),
      ),
      subtitle: style.label,
      subtitleColor: StatusStyle.of(context, style.tone).accent,
      onTap: () => context.openLegProof(journeyId, leg.id),
    );
  }
}

String _editBlockedReason(BuildContext context, Journey journey) {
  final l = L.of(context);
  return switch (journey.editBlockedCode) {
    'journey_has_dependent_state' => l.journeyEditBlockedDependent,
    'journey_not_owned' => l.journeyErrorNotOwned,
    _ => l.journeyEditBlockedStatus,
  };
}

/// The route leg by leg, with each stop's time and each leg's mode, space and
/// ticket.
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
        if (route.enabled)
          routeWords(locale, name(route.pickup), name(route.dropoff)),
    ];
    if (rows.isEmpty && !partial) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.journeyHandoverTitle),
        AppCard(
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
class _CarrySummary extends StatelessWidget {
  const _CarrySummary({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.journeyCarryTitle),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CarryRefusalLine(
                refusedKeys: journey.refusedCategories,
                exceptions: journey.categoryExceptions,
              ),
              if (!journey.acceptsFragile)
                Text(l.journeyCarryNoFragile, style: text.bodyMedium),
              if (parcelSizeLine(l, journey.maxParcelSize) case final size?)
                Text(size, style: text.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}
