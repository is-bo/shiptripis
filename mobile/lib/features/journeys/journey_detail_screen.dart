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
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/discovery.dart';
import '../../domain/journey.dart';
import '../../l10n/app_localizations.dart';
import '../common/contact_support.dart';
import '../common/formatters.dart';
import '../common/status_copy.dart';
import '../common/traveler_candidate_card.dart' show modeAccentColor;
import '../discovery/discovery_actions.dart' show CarryRequestButton;
import '../requests/request_labels.dart'
    show itemCategoryLabel, requestWeightLabel;
import 'journey_create_screen.dart' show journeyRouteFailure;
import 'journey_labels.dart';
import 'journey_price_card.dart';
import 'journey_route_draft.dart' show carryableCategories;
import 'progress_widgets.dart';
import 'schedule_change_widgets.dart';
import '../../domain/progress.dart';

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

  /// Why the edit button is inert, in the traveller's terms.
  String _editBlockedReason(Journey journey) {
    final l = L.of(context);
    return switch (journey.editBlockedCode) {
      'journey_has_dependent_state' => l.journeyEditBlockedDependent,
      'journey_not_owned' => l.journeyErrorNotOwned,
      _ => l.journeyEditBlockedStatus,
    };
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
        onRefresh: () async =>
            ref.invalidate(journeyDetailProvider(widget.journeyId)),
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
            final needProof = data.legsNeedingProof;
            final kycOk = account?.isKycVerified ?? false;

            // Slivers rather than one ListView: the compatible requests can
            // run to the server's result limit, and are built as they scroll
            // into view.
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: AppScrollPadding.pageWithFooter(context),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverList.list(
                        children: [
                          _Header(journey: data),
                          const SizedBox(height: AppSpace.lg),

                          if (isOwner && data.isPaused) ...[
                            _PausedBanner(
                              journey: data,
                              busy: _busy,
                              onResume: _resume,
                            ),
                            const SizedBox(height: AppSpace.lg),
                          ],

                          if (isOwner && data.status.isEditable) ...[
                            _Blockers(
                              legsNeedingProof: needProof,
                              kycVerified: kycOk,
                              journeyId: data.id,
                            ),
                            const SizedBox(height: AppSpace.lg),
                          ],

                          Row(
                            children: [
                              Expanded(
                                child: SectionHeader(
                                  title: l.journeyRouteShape,
                                ),
                              ),
                              if (isOwner && data.editable != null)
                                AppButton(
                                  label: l.journeyEditAction,
                                  icon: Icons.edit_outlined,
                                  variant: AppButtonVariant.tertiary,
                                  expand: false,
                                  // Present but inert when the server says
                                  // no, with the reason underneath. A button
                                  // that vanishes explains nothing to the
                                  // traveller looking for it.
                                  onPressed: data.canEdit && !_busy
                                      ? () => context.openJourneyEdit(data.id)
                                      : null,
                                ),
                            ],
                          ),
                          if (isOwner && data.editable == false) ...[
                            InfoNotice(
                              message: _editBlockedReason(data),
                              tone: StatusTone.neutral,
                              icon: Icons.lock_outline_rounded,
                            ),
                            const SizedBox(height: AppSpace.md),
                          ],
                          _Route(journey: data),

                          // What only the owner set: where parcels change
                          // hands and what they will not take.
                          // Only a traveler whose journey is live has anything
                          // to report.
                          if (isOwner && data.status.isLive)
                            JourneyProgressSection(journeyId: data.id),

                          // New times on a live journey, and the change that
                          // is waiting for its senders.
                          if (isOwner && data.status.isLive)
                            ScheduleChangeSection(journeyId: data.id),

                          if (isOwner) ...[
                            _HandoverSummary(journey: data),
                            _CarrySummary(journey: data),
                            JourneyPriceCard(journey: data),
                          ],

                          if (data.notes.isNotEmpty) ...[
                            const SizedBox(height: AppSpace.lg),
                            SectionHeader(title: l.journeyNotesLabel),
                            AppInsetGroup(
                              child: Text(
                                data.notes,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ],
                      ),

                      if (isOwner && data.status.isLive) ...[
                        const SliverToBoxAdapter(
                          child: SizedBox(height: AppSpace.lg),
                        ),
                        _CompatibleRequests(journeyId: data.id),
                      ],

                      if (isOwner && !data.status.isFinished)
                        SliverList.list(
                          children: [
                            const SizedBox(height: AppSpace.xxl),
                            if (data.status.isLive && !data.isPaused) ...[
                              AppButton(
                                label: l.journeyPauseAction,
                                icon: Icons.pause_circle_outline_rounded,
                                variant: AppButtonVariant.secondary,
                                onPressed: _busy ? null : _pause,
                              ),
                              const SizedBox(height: AppSpace.md),
                            ],
                            AppButton(
                              label: l.journeyCancel,
                              variant: AppButtonVariant.destructive,
                              onPressed: _busy ? null : _cancel,
                            ),
                          ],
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
class _CarrySummary extends StatelessWidget {
  const _CarrySummary({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final refused = [
      for (final category in carryableCategories)
        if (journey.refusedCategories.contains(
          category == ItemCategory.smallBox ? 'small_box' : category.name,
        ))
          itemCategoryLabel(l, category),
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
              SectionHeader(title: l.discoveryRequestsTitle),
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
