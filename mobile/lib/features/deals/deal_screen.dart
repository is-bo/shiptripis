/// The delivery.
///
/// This is the hub: one screen that answers "where is my parcel, what happens
/// next, and is it me who has to do something". Every other deal screen —
/// payment, recipient, pickup, delivery, dispute, cancel, rate — is reached
/// from here and returns to here.
///
/// ## One call
///
/// `GET /api/deals/<id>` returns the whole aggregate: terms, allocations,
/// recipient, handover, protection, dispute, cancellation availability and
/// ratings. This screen makes that one call and nothing else. Fanning out into
/// eight requests for a screen the user opens on a train would be a worse
/// product for no gain.
///
/// ## The timeline is built from timestamps, not from a status
///
/// Each step is `done` because the server returned an instant for it, and
/// `waitingOnYou` because the server returned a permission for it
/// (`can_submit_*`, `can_reveal_*`, `can_rate`, a status that needs funding).
/// Nothing here infers a stage from a status string, which is what keeps the
/// screen honest when a deal is in a state this build has never seen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../design/components/codes.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/components/timeline.dart';
import '../../domain/schedule_change.dart';
import '../problems/problem_widgets.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/money_perspective.dart';
import '../../domain/rating.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../common/parcel_context.dart';
import '../common/status_copy.dart';
import '../requests/request_labels.dart';
import 'tracking_card.dart';

class DealScreen extends ConsumerStatefulWidget {
  const DealScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<DealScreen> createState() => _DealScreenState();
}

class _DealScreenState extends ConsumerState<DealScreen> {
  final _problemsKey = GlobalKey();
  final _openIssueKey = GlobalKey();
  bool _problemsOpen = false;

  void _scrollTo(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: AppMotion.respecting(context, AppMotion.fast),
    );
  }

  void _showIssue(bool openIssue) {
    if (openIssue) {
      _scrollTo(_openIssueKey);
      return;
    }
    setState(() => _problemsOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollTo(_problemsKey);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final dealId = widget.dealId;
    // Only the id: a profile refresh must not rebuild the whole Deal (K5).
    final accountId = ref.watch(
      accountProvider.select((account) => account?.id),
    );
    final deal = ref.watch(dealDetailProvider(dealId));
    final loadedDeal = deal.value;
    final hasDealAccess =
        accountId != null &&
        loadedDeal != null &&
        loadedDeal.moneyPerspectiveFor(accountId) != null;

    return AppScaffold(
      topBar: AppTopBar(
        title: hasDealAccess
            ? dealParcelName(l, loadedDeal)
            : l.deliveriesTitle,
        showBack: true,
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref
          ..invalidate(dealDetailProvider(dealId))
          ..invalidate(dealProblemsProvider(dealId))
          ..invalidate(dealScheduleChangeProvider(dealId)),
        child: AsyncView<Deal>(
          value: deal,
          onRetry: () => ref.invalidate(dealDetailProvider(dealId)),
          error: (error) => _isUnavailableDealError(error)
              ? const _DealUnavailable()
              : AppErrorState(
                  error: error,
                  onRetry: () => ref.invalidate(dealDetailProvider(dealId)),
                ),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonDetail()],
          ),
          data: (data) {
            if (accountId == null) return const SkeletonDetail();
            final perspective = data.moneyPerspectiveFor(accountId);
            if (perspective == null) return const _DealUnavailable();
            final isSender = perspective.isSender;
            final step = dealNextStep(data, accountId);
            final handover = data.handover;
            final inBuffer =
                data.pickupConfirmedAt != null &&
                data.deliveryConfirmedAt == null &&
                (handover?.inDeliveryCodeBuffer ?? false);
            final route = data.route;
            final liveTracking = route != null && data.tracking.isNotEmpty;
            final ratings = data.ratings;

            return ListView(
              padding: AppScrollPadding.page(context),
              children: [
                _DealHeader(deal: data, step: step),
                const SizedBox(height: AppSpace.lg),

                _DealStatusCard(
                  deal: data,
                  step: step,
                  isSender: isSender,
                  inBuffer: inBuffer,
                  onViewIssue: () =>
                      _showIssue(data.openIssue && !data.hasActiveDispute),
                ),

                if (data.hasActiveDispute) ...[
                  const SizedBox(height: AppSpace.md),
                  InfoNotice(
                    title: disputeStatusCopy(
                      context,
                      data.dispute!.status,
                    ).label,
                    message: l.payoutFrozenBody,
                    tone: StatusTone.bad,
                    icon: Icons.gavel_rounded,
                  ),
                ] else if (data.openIssue) ...[
                  const SizedBox(height: AppSpace.md),
                  Container(
                    key: _openIssueKey,
                    child: ProblemsSection(
                      dealId: data.id,
                      trackingNumber: data.trackingNumber,
                    ),
                  ),
                ],

                const SizedBox(height: AppSpace.lg),
                _Urgent(deal: data, isSender: isSender),

                if (isSender) _ScheduleChangeNotice(deal: data),

                // "The other person did not come", above the code area.
                NoShowBlock(deal: data),
                if (!isSender) RefuseParcelAction(dealId: data.id),

                _PostPickupWaiting(deal: data, isSender: isSender),

                _CounterpartyRow(deal: data),

                _TripSection(deal: data, isSender: isSender),

                if (liveTracking)
                  _TrackingSection(deal: data, isSender: isSender),

                SectionHeader(title: l.timelineTitle),
                LifecycleTimeline(
                  steps: _buildSteps(context, data, isSender: isSender),
                ),
                const SizedBox(height: AppSpace.lg),

                ParcelCollapsibleSection(
                  title: l.dealParcelDetails,
                  child: _ParcelDetailsSection(deal: data),
                ),
                ParcelCollapsibleSection(
                  title: l.dealMoneySection,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _MoneySection(deal: data, perspective: perspective),
                      const SizedBox(height: AppSpace.lg),
                      _ProtectionSection(deal: data, isSender: isSender),
                    ],
                  ),
                ),
                if (data.isFunded)
                  ParcelCollapsibleSection(
                    title: l.recipientSectionTitle,
                    child: _RecipientSection(deal: data, isSender: isSender),
                  ),
                ParcelCollapsibleSection(
                  key: ValueKey('deal-problems-$_problemsOpen'),
                  title: l.dealHavingProblem,
                  initiallyExpanded: _problemsOpen,
                  child: Container(
                    key: _problemsKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DisputeSection(deal: data, isSender: isSender),
                        if (!data.openIssue && !data.hasActiveDispute)
                          ProblemsSection(
                            dealId: data.id,
                            trackingNumber: data.trackingNumber,
                          ),
                        _SecondaryActions(deal: data, isSender: isSender),
                      ],
                    ),
                  ),
                ),
                if (ratings != null && !ratings.isUnavailable)
                  ParcelCollapsibleSection(
                    title: _ratingTitle(l, ratings),
                    child: _RatingSection(deal: data, isSender: isSender),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  static bool _isUnavailableDealError(Object error) =>
      error is ApiException &&
      (error.kind == ApiFailureKind.forbidden ||
          error.kind == ApiFailureKind.notFound ||
          error.kind == ApiFailureKind.gone);

  /// The lifecycle, assembled from server instants and server permissions.
  List<LifecycleStep> _buildSteps(
    BuildContext context,
    Deal deal, {
    required bool isSender,
  }) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final handover = deal.handover;

    String? at(DateTime? when) =>
        when == null ? null : LocaleFormats.dayMonth(locale, when);

    LifecycleState stateFor({
      required bool done,
      required bool mine,
      required bool reached,
    }) {
      if (done) return LifecycleState.done;
      if (!reached) return LifecycleState.upcoming;
      return mine ? LifecycleState.waitingOnYou : LifecycleState.waitingOnThem;
    }

    final isFunded = deal.isFunded;
    final recipientRecorded = deal.recipient?.recorded ?? false;
    final pickedUp = deal.pickupConfirmedAt != null;
    final delivered = deal.deliveryConfirmedAt != null;
    final completed = deal.status == DealStatus.completed;
    final deliveryActionAvailable =
        (handover?.canSubmitDeliveryCode ?? false) ||
        (handover?.canRevealDeliveryCode ?? false);

    return [
      LifecycleStep(
        label: l.dealStepAgreed,
        state: LifecycleState.done,
        timeLabel: at(deal.createdAt),
      ),

      LifecycleStep(
        label: l.dealStepPaid,
        state: deal.status == DealStatus.paymentFailed
            ? LifecycleState.failed
            : stateFor(done: isFunded, mine: isSender, reached: true),
        timeLabel: at(deal.fundedAt),
        detail: isFunded ? null : (isSender ? l.dealActionPay : null),
        actionLabel: !isFunded && isSender ? l.dealActionPay : null,
        onAction: !isFunded && isSender
            ? () => context.openDealPayment(deal.id)
            : null,
      ),

      LifecycleStep(
        label: l.dealStepRecipient,
        state: stateFor(
          done: recipientRecorded,
          mine: isSender,
          reached: isFunded,
        ),
        timeLabel: at(deal.recipient?.updatedAt),
        actionLabel: isFunded && !recipientRecorded && isSender
            ? l.dealActionRecipient
            : null,
        onAction: isFunded && !recipientRecorded && isSender
            ? () => context.openRecipient(deal.id)
            : null,
      ),

      LifecycleStep(
        label: l.dealStepPickedUp,
        state: stateFor(
          done: pickedUp,
          // Whoever the server says can act on the code right now.
          mine:
              (handover?.canSubmitPickupCode ?? false) ||
              (handover?.canRevealPickupCode ?? false),
          reached: isFunded && recipientRecorded,
        ),
        timeLabel: at(deal.pickupConfirmedAt),
        actionLabel:
            !pickedUp &&
                ((handover?.canSubmitPickupCode ?? false) ||
                    (handover?.canRevealPickupCode ?? false))
            ? l.dealActionPickup
            : null,
        onAction:
            !pickedUp &&
                ((handover?.canSubmitPickupCode ?? false) ||
                    (handover?.canRevealPickupCode ?? false))
            ? () => context.openPickup(deal.id)
            : null,
      ),

      LifecycleStep(
        label: l.dealStepDelivered,
        state: stateFor(
          done: delivered,
          mine: deliveryActionAvailable,
          reached: pickedUp && !(handover?.inDeliveryCodeBuffer ?? false),
        ),
        timeLabel: at(deal.deliveryConfirmedAt),
        // The buffer is a real, explainable wait rather than a silence.
        detail: !delivered && (handover?.inDeliveryCodeBuffer ?? false)
            ? l.deliveryCodeLockedBody
            : null,
        actionLabel: !delivered && deliveryActionAvailable
            ? l.dealActionDelivery
            : null,
        onAction: !delivered && deliveryActionAvailable
            ? () => context.openDelivery(deal.id)
            : null,
      ),

      LifecycleStep(
        label: l.dealStepProtection,
        state: completed
            ? LifecycleState.done
            : stateFor(done: false, mine: false, reached: delivered),
        timeLabel: at(deal.protectionEndsAt),
      ),

      LifecycleStep(
        label: l.dealStepCompleted,
        state: completed ? LifecycleState.done : LifecycleState.upcoming,
        timeLabel: at(deal.completedAt),
      ),
    ];
  }
}

String _endpointLabel(DealRouteEndpoint? endpoint) {
  if (endpoint == null) return '';
  if (endpoint.isAirport && (endpoint.parentName ?? '').isNotEmpty) {
    return endpoint.parentName!;
  }
  return endpoint.displayLabel.isNotEmpty
      ? endpoint.displayLabel
      : endpoint.name;
}

String _ratingTitle(L l, RatingState ratings) => switch (ratings) {
  _ when ratings.isActionable => l.ratingTitle,
  _ when ratings.isExpired => l.ratingClosedTitle,
  _ => l.ratingSubmittedTitle,
};

class _DealUnavailable extends StatelessWidget {
  const _DealUnavailable();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: ListView(
        padding: AppScrollPadding.page(context),
        children: [
          AppEmptyState(
            title: l.dealUnavailableTitle,
            body: l.dealUnavailableBody,
            icon: Icons.lock_outline_rounded,
            actionLabel: l.navHome,
            onAction: () => context.goNamed(Routes.home),
            secondaryLabel: context.canPop() ? l.actionBack : null,
            onSecondary: context.canPop() ? () => context.pop() : null,
          ),
        ],
      ),
    );
  }
}

class _PostPickupWaiting extends ConsumerWidget {
  const _PostPickupWaiting({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handover = deal.handover;
    if (deal.pickupConfirmedAt == null ||
        deal.deliveryConfirmedAt != null ||
        !(handover?.inDeliveryCodeBuffer ?? false)) {
      return const SizedBox.shrink();
    }

    final l = L.of(context);
    final availableAt =
        handover?.deliveryCodeAvailableAt ?? deal.deliveryCodeAvailableAt;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: LockedCodePanel(
        title: l.pickupConfirmedTitle,
        body: isSender
            ? l.deliverySafetyWaitingSenderBody
            : l.deliverySafetyWaitingTravelerBody,
        availableAt: availableAt,
        onAvailable: availableAt == null
            ? null
            : () => ref.invalidate(dealDetailProvider(deal.id)),
      ),
    );
  }
}

class _DealHeader extends StatelessWidget {
  const _DealHeader({required this.deal, required this.step});

  final Deal deal;
  final DealNextStep step;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final route = deal.route;
    String? from;
    String? to;
    if (route != null && route.legs.isNotEmpty) {
      from = _endpointLabel(route.legs.first.origin);
      to = _endpointLabel(route.legs.last.destination);
    }
    if ((from ?? '').trim().isEmpty) from = deal.pickupCity;
    if ((to ?? '').trim().isEmpty) to = deal.deliveryCity;

    final parcel = deal.parcel;
    return ParcelContextHeader(
      perspective: step.perspective,
      title: dealParcelName(l, deal),
      category: parcel?.category ?? ItemCategory.unknown,
      fromLabel: from,
      toLabel: to,
      weightKg: parcel?.weightKg,
      counterpartyName: deal.counterparty?.name,
      trackingNumber: deal.trackingNumber,
    );
  }
}

class _DealStatusCard extends StatelessWidget {
  const _DealStatusCard({
    required this.deal,
    required this.step,
    required this.isSender,
    required this.inBuffer,
    required this.onViewIssue,
  });

  final Deal deal;
  final DealNextStep step;
  final bool isSender;
  final bool inBuffer;
  final VoidCallback onViewIssue;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final copy = dealStatusCopy(context, deal.status, viewerIsSender: isSender);
    final availableAt =
        deal.handover?.deliveryCodeAvailableAt ?? deal.deliveryCodeAvailableAt;
    final title = !isSender && inBuffer && availableAt != null
        ? l.dealDeliveryConfirmationOpensAt(
            LocaleFormats.time(locale, availableAt),
          )
        : dealSituation(l, deal, step);
    final action = step.action;

    return AppCard(
      accent: copy.tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusPill(label: copy.label, tone: copy.tone, icon: copy.icon),
          const SizedBox(height: AppSpace.md),
          Text(
            title,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            _explanation(l, deal, step, isSender: isSender, inBuffer: inBuffer),
            style: text.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: AppSpace.lg),
            AppButton(
              label: nextActionLabel(l, action),
              icon: _actionIcon(action),
              onPressed: () {
                if (action == NextAction.viewIssue &&
                    !(deal.dispute?.isActive ?? false)) {
                  onViewIssue();
                } else {
                  openNextAction(context, deal, action);
                }
              },
            ),
          ],
        ],
      ),
    );
  }

  static IconData _actionIcon(NextAction action) => switch (action) {
    NextAction.pay => Icons.account_balance_wallet_rounded,
    NextAction.addRecipient => Icons.person_add_alt_rounded,
    NextAction.showPickupCode => Icons.qr_code_2_rounded,
    NextAction.confirmCollection => Icons.inventory_2_outlined,
    NextAction.showDeliveryCode => Icons.password_rounded,
    NextAction.confirmDelivery => Icons.how_to_reg_rounded,
    NextAction.viewIssue => Icons.report_problem_outlined,
    NextAction.rate => Icons.star_outline_rounded,
  };

  static String _explanation(
    L l,
    Deal deal,
    DealNextStep step, {
    required bool isSender,
    required bool inBuffer,
  }) => switch (step.stage) {
    DeliveryStage.awaitingConfirmation =>
      step.action == NextAction.pay
          ? l.dealExplainPay
          : step.action == NextAction.addRecipient
          ? l.recipientRequiredBody
          : deal.status.needsFunding
          ? l.dealTravelerAwaitingPayment
          : l.recipientRequiredTravelerBody,
    DeliveryStage.toCollect =>
      isSender ? l.dealExplainMeetTraveler : l.pickupTravelerExplainer,
    DeliveryStage.inPossession =>
      inBuffer
          ? l.dealExplainLocked
          : isSender
          ? l.dealExplainInTransit
          : step.action == NextAction.confirmDelivery
          ? l.deliveryTravelerExplainer
          : l.dealExplainCarrying,
    DeliveryStage.delivered =>
      deal.status == DealStatus.completed
          ? l.dealExplainCompleted
          : isSender
          ? l.deliveryConfirmedSenderBody
          : l.deliveryConfirmedTravelerBody,
    DeliveryStage.issue =>
      deal.hasActiveDispute ? l.payoutFrozenBody : l.dealExplainOpenProblem,
    DeliveryStage.closed => l.dealExplainClosed,
  };
}

class _CounterpartyRow extends StatelessWidget {
  const _CounterpartyRow({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final counterparty = deal.counterparty;
    final matchId = deal.matchId;
    final profileId = counterparty?.publicProfileId;
    if (counterparty == null && matchId == null && (profileId ?? '').isEmpty) {
      return const SizedBox.shrink();
    }

    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final name = counterparty?.name.trim() ?? '';
    final hasButtons = matchId != null || (profileId ?? '').isNotEmpty;
    if (name.isEmpty && !hasButtons) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (name.isNotEmpty)
              Row(
                children: [
                  AppAvatar(
                    initials: initialsFor(name),
                    name: name,
                    photo: counterparty?.photo,
                    size: 40,
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(
                      name,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            if (name.isNotEmpty && hasButtons)
              const SizedBox(height: AppSpace.md),
            if (hasButtons)
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  if (matchId != null)
                    AppButton(
                      label: l.dealOpenChat,
                      icon: Icons.forum_outlined,
                      variant: AppButtonVariant.secondary,
                      expand: false,
                      onPressed: () =>
                          context.openChatThread(matchId, dealId: deal.id),
                    ),
                  if ((profileId ?? '').isNotEmpty)
                    AppButton(
                      label: l.dealViewProfile,
                      icon: Icons.person_outline_rounded,
                      variant: AppButtonVariant.tertiary,
                      expand: false,
                      onPressed: () => context.openPerson(profileId!),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _TripSection extends StatelessWidget {
  const _TripSection({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final route = deal.route;
    final l = L.of(context);

    // An absent route used to render nothing at all, which is indistinguishable
    // from the app failing to draw a route the server did send. Deliveries
    // funded before route snapshots existed legitimately have none, and they
    // now say so rather than leaving a silent gap in the screen.
    if (route == null || route.legs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: l.routeTitle),
            InfoNotice(
              message: deal.isFunded
                  ? l.routeUnavailableFunded
                  : l.routeUnavailableBeforeFunding,
              icon: Icons.alt_route_rounded,
            ),
          ],
        ),
      );
    }

    final live = deal.tracking.isNotEmpty;
    final journeyId = route.journeyId;
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    String label(DealRouteEndpoint? endpoint) => _endpointLabel(endpoint);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: l.routeTitle,
            actionLabel: !isSender && journeyId != null ? l.dealViewTrip : null,
            onAction: !isSender && journeyId != null
                ? () => context.openJourney(journeyId)
                : null,
          ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (route.basis == DealRouteBasis.fundedSnapshot) ...[
                  StatusPill(
                    label: l.routeBasisSnapshot,
                    tone: StatusTone.neutral,
                    icon: Icons.lock_outline_rounded,
                    compact: true,
                  ),
                  const SizedBox(height: AppSpace.md),
                ] else if (route.basis == DealRouteBasis.liveJourney) ...[
                  StatusPill(
                    label: l.routeBasisLive,
                    tone: StatusTone.neutral,
                    icon: Icons.alt_route_rounded,
                    compact: true,
                  ),
                  const SizedBox(height: AppSpace.md),
                ],
                if (!live)
                  _PlannedRouteLine(route: route)
                else
                  RouteSummary(
                    from: label(route.legs.first.origin),
                    to: label(route.legs.last.destination),
                    style: text.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
          _HandoverDetails(route: route),
        ],
      ),
    );
  }
}

class _TrackingSection extends StatelessWidget {
  const _TrackingSection({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final route = deal.route;
    if (route == null || deal.tracking.isEmpty) return const SizedBox.shrink();
    final l = L.of(context);
    final now = deal.serverTime ?? DateTime.now();
    final overdue = isSender && trackingHasDueStep(deal.tracking, now);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: isSender ? l.trackingTitle : l.trackingTitleTraveler,
            subtitle: isSender
                ? l.trackingSubtitle
                : l.trackingSubtitleTraveler,
          ),
          if (overdue) ...[
            InfoNotice(
              message: l.dealAwaitingTravelerUpdate,
              tone: StatusTone.waiting,
              icon: Icons.hourglass_top_rounded,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          AppCard(
            child: TrackingCard(
              route: route,
              tracking: deal.tracking,
              byYou: !isSender,
              serverTime: deal.serverTime,
            ),
          ),
        ],
      ),
    );
  }
}

/// The route as planned, before the server reports any step: the one route
/// motif with each stop's planned time.
class _PlannedRouteLine extends StatelessWidget {
  const _PlannedRouteLine({required this.route});

  final DealRoute route;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final legs = route.legs;

    final stops = <RouteStop>[];
    final segments = <RouteSegment>[];

    final firstOrigin = legs.first.origin;
    stops.add(
      RouteStop(
        label: (firstOrigin?.displayLabel.isNotEmpty ?? false)
            ? firstOrigin!.displayLabel
            : (firstOrigin?.name ?? '—'),
        detail:
            (firstOrigin?.isAirport ?? false) && firstOrigin?.iataCode != null
            ? firstOrigin!.iataCode
            : firstOrigin?.parentName,
        timeLabel: legs.first.departAt != null
            ? LocaleFormats.dateTime(
                locale,
                legs.first.departAt!,
                zone: legs.first.origin?.timeZone,
              )
            : null,
      ),
    );

    for (var i = 0; i < legs.length; i++) {
      final leg = legs[i];
      segments.add(
        RouteSegment(mode: leg.mode, modeLabel: trackingModeLabel(l, leg.mode)),
      );

      final dest = leg.destination;
      stops.add(
        RouteStop(
          label: (dest?.displayLabel.isNotEmpty ?? false)
              ? dest!.displayLabel
              : (dest?.name ?? '—'),
          detail: (dest?.isAirport ?? false) && dest?.iataCode != null
              ? dest!.iataCode
              : dest?.parentName,
          timeLabel: leg.arriveAt != null
              ? LocaleFormats.dateTime(
                  locale,
                  leg.arriveAt!,
                  zone: leg.destination?.timeZone,
                )
              : null,
        ),
      );
    }

    return RouteLine(stops: stops, segments: segments);
  }
}

/// Where and when to meet, as the traveller set it for the two stops this
/// parcel uses. Shown only once the deal is funded: the route this sits under
/// is itself withheld until then, and the server sends the note to no one else.
class _HandoverDetails extends StatelessWidget {
  const _HandoverDetails({required this.route});

  final DealRoute route;

  /// The place a handover stop refers to: a pickup is the start of leg
  /// `position`, a drop-off the end of leg `position - 1`.
  DealRouteEndpoint? _place(DealHandoverStop stop) {
    final legPosition = stop.isPickup ? stop.position : stop.position - 1;
    final leg = route.legs.where((l) => l.position == legPosition).firstOrNull;
    return stop.isPickup ? leg?.origin : leg?.destination;
  }

  @override
  Widget build(BuildContext context) {
    final stops = route.handoverStops.where((s) => s.hasDetail).toList();
    if (stops.isEmpty) return const SizedBox.shrink();

    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.dealHandoverTitle),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final stop in stops) ...[
                if (stop != stops.first) const SizedBox(height: AppSpace.lg),
                Text(
                  [
                    stop.isPickup
                        ? l.dealHandoverPickup
                        : l.dealHandoverDropoff,
                    if (_place(stop) != null)
                      (_place(stop)!.displayLabel.isNotEmpty
                          ? _place(stop)!.displayLabel
                          : _place(stop)!.name),
                  ].join(' · '),
                  style: text.titleSmall,
                ),
                if (stop.hasWindow) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    l.journeyHandoverWindow(
                      LocaleFormats.dateTime(
                        locale,
                        stop.windowStart!,
                        zone: _place(stop)?.timeZone,
                      ),
                      LocaleFormats.dateTime(
                        locale,
                        stop.windowEnd!,
                        zone: _place(stop)?.timeZone,
                      ),
                    ),
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ],
                if (stop.note.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(stop.note, style: text.bodyMedium),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The one thing that is time-critical right now, if there is one.
class _Urgent extends StatelessWidget {
  const _Urgent({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);

    // An unfunded deal holds space on somebody's journey, and that hold
    // expires. Saying so is the difference between a lapsed reservation and a
    // user who thought they had time.
    final deadline = deal.fundingDeadline;
    if (deadline != null && isSender) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: InfoNotice(
          message: l.dealFundingDeadline(
            LocaleFormats.dateTime(locale, deadline),
          ),
          tone: StatusTone.action,
          icon: Icons.timer_outlined,
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

/// New times on the traveler's trip, from the sender's side of the delivery:
/// asked, answered, or told after pickup. Optional: it renders nothing while
/// loading or on failure, so the delivery never waits on it.
class _ScheduleChangeNotice extends ConsumerWidget {
  const _ScheduleChangeNotice({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final change = ref.watch(dealScheduleChangeProvider(deal.id)).value;
    if (change == null) return const SizedBox.shrink();

    final l = L.of(context);
    void open() => context.openScheduleChange(deal.id);

    final notice = switch (change) {
      _ when change.declinedAndWaiting => InfoNotice(
        title: l.scheduleYouDeclinedHeadline,
        message: l.scheduleDealDeclinedBody,
        tone: StatusTone.waiting,
        icon: Icons.event_busy_outlined,
        actionLabel: l.scheduleViewAction,
        onAction: open,
      ),
      _ when change.canAnswer => InfoNotice(
        title: l.scheduleAskedHeadline,
        message: l.scheduleDealAskedBody,
        tone: StatusTone.action,
        icon: Icons.schedule_rounded,
        actionLabel: l.scheduleReviewAction,
        onAction: open,
      ),
      _ when change.isWaiting && change.consent == ConsentState.accepted =>
        InfoNotice(
          message: l.scheduleDealAcceptedBody,
          tone: StatusTone.good,
          icon: Icons.check_circle_outline_rounded,
          actionLabel: l.scheduleViewAction,
          onAction: open,
        ),
      // Collected parcels are told, not asked, for as long as the delivery is
      // on its way.
      _
          when change.informed &&
              change.status == ScheduleChangeStatus.applied &&
              deal.deliveryConfirmedAt == null =>
        InfoNotice(
          title: l.scheduleInformedHeadline,
          message: l.scheduleDealInformedBody,
          icon: Icons.event_note_outlined,
          actionLabel: l.scheduleViewAction,
          onAction: open,
        ),
      _ => null,
    };
    if (notice == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: notice,
    );
  }
}

class _ParcelDetailsSection extends StatelessWidget {
  const _ParcelDetailsSection({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final parcel = deal.parcel;
    final category = parcel?.category ?? ItemCategory.unknown;
    final weight = parcel?.weightKg;
    return AppInsetGroup(
      child: Column(
        children: [
          DetailRow(
            label: l.requestCategory,
            value: Text(itemCategoryLabel(l, category)),
          ),
          if (category != ItemCategory.documents && weight != null)
            DetailRow(
              label: l.requestWeight,
              value: Text(formatWeight(context, weight)),
            ),
        ],
      ),
    );
  }
}

class _MoneySection extends StatelessWidget {
  const _MoneySection({required this.deal, required this.perspective});

  final Deal deal;
  final MoneyPerspective perspective;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final isSender = perspective.isSender;
    final terms = deal.terms;
    if (terms == null) return const SizedBox.shrink();

    return MoneyBreakdown(
      // The traveller is shown what they receive and nothing about the
      // sender's fee; the sender is shown the full build-up.
      explainer: isSender ? l.moneyRewardNotReduced : null,
      lines: [
        if (terms.travelerReward != null)
          MoneyLine(label: l.moneyBaseReward, amount: terms.travelerReward!),
        if (terms.boostTravelerBonus?.isPositive ?? false)
          MoneyLine(
            label: l.moneyBoostBonus,
            amount: terms.boostTravelerBonus!,
          ),
        if (terms.travelerTotal != null)
          MoneyLine.total(
            label: isSender ? l.moneyTravelerReceives : l.moneyTotalYouReceive,
            amount: terms.travelerTotal!,
          ),
        if (isSender && terms.platformFee != null)
          MoneyLine(label: l.moneyPlatformFee, amount: terms.platformFee!),
        if (isSender && (terms.boostPlatformFee?.isPositive ?? false))
          MoneyLine(label: l.moneyBoostFee, amount: terms.boostPlatformFee!),
        if (isSender && terms.senderTotalWithBoost != null)
          MoneyLine.total(
            label: l.moneyYouPay,
            amount: terms.senderTotalWithBoost!,
          ),
      ],
    );
  }
}

class _RecipientSection extends StatelessWidget {
  const _RecipientSection({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final recipient = deal.recipient;
    if (!deal.isFunded) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isSender && deal.pickupConfirmedAt == null) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton(
                label: l.actionEdit,
                icon: Icons.edit_outlined,
                variant: AppButtonVariant.tertiary,
                expand: false,
                onPressed: () => context.openRecipient(deal.id),
              ),
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          if (recipient == null || !recipient.recorded)
            InfoNotice(
              message: isSender
                  ? l.recipientRequiredBody
                  : l.recipientRequiredTravelerBody,
              tone: isSender ? StatusTone.action : StatusTone.waiting,
              icon: Icons.person_add_alt_rounded,
              actionLabel: isSender ? l.dealActionRecipient : null,
              onAction: isSender ? () => context.openRecipient(deal.id) : null,
            )
          else if (isSender)
            // The sender's own record, in full. This is the only place the
            // recipient's email is ever rendered, and it is never logged.
            AppInsetGroup(
              child: Column(
                children: [
                  DetailRow(
                    label: l.recipientName,
                    value: Text(recipient.fullName ?? ''),
                  ),
                  if (recipient.email != null)
                    DetailRow(
                      label: l.recipientEmail,
                      value: Text(recipient.email!),
                    ),
                  if (recipient.phone != null && recipient.phone!.isNotEmpty)
                    DetailRow(
                      label: l.recipientPhone,
                      value: Text(recipient.phone!),
                    ),
                ],
              ),
            )
          else
            // The traveller learns that a recipient exists, and after pickup
            // their name — never their email or phone. That asymmetry is the
            // server's, and this branch mirrors it rather than working round it.
            InfoNotice(
              message: recipient.fullName == null
                  ? l.recipientRecordedForTraveler
                  : recipient.fullName!,
              icon: Icons.person_outline_rounded,
            ),
        ],
      ),
    );
  }
}

class _ProtectionSection extends StatelessWidget {
  const _ProtectionSection({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final protection = deal.protection;
    final endsAt = protection?.protectionEndsAt ?? deal.protectionEndsAt;
    if (endsAt == null) return const SizedBox.shrink();

    final payout = protection?.payout;
    final payoutFloor = protection?.payoutFloor;
    final scheduledArrivalFloor =
        payoutFloor?.fundedScheduledArrivalFloorAt ??
        deal.fundedScheduledArrivalFloorAt;
    final payoutEligibleFrom = payoutFloor?.payoutEligibleFrom;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: l.protectionTitle),
          AppInsetGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSender
                      ? l.protectionSenderBody(
                          LocaleFormats.dateTime(locale, endsAt),
                        )
                      : l.protectionTravelerBody(
                          LocaleFormats.dateTime(locale, endsAt),
                        ),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                if (endsAt.isAfter(DateTime.now()))
                  CodeCountdown(target: endsAt, label: l.protectionEndsInLabel)
                else
                  Text(
                    l.protectionEnded,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                if (scheduledArrivalFloor != null) ...[
                  const SizedBox(height: AppSpace.md),
                  Text(
                    '${l.payoutFloorScheduledArrivalLabel}: ${LocaleFormats.dateTime(locale, scheduledArrivalFloor)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
                if (payoutEligibleFrom != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '${l.payoutFloorEligibleFromLabel}: ${LocaleFormats.dateTime(locale, payoutEligibleFrom)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
                if (scheduledArrivalFloor != null) ...[
                  const SizedBox(height: AppSpace.md),
                  InfoNotice(
                    message: l.payoutFloorExplanation,
                    tone: StatusTone.neutral,
                    icon: Icons.shield_outlined,
                  ),
                ],
                if (payout != null && !isSender) ...[
                  const SizedBox(height: AppSpace.lg),
                  Builder(
                    builder: (context) {
                      final copy = payoutStatusCopy(context, payout.status);
                      return StatusPill(
                        label: copy.label,
                        tone: copy.tone,
                        icon: copy.icon,
                        compact: true,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DisputeSection extends StatelessWidget {
  const _DisputeSection({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final dispute = deal.dispute;
    // An active dispute is already surfaced at the top; this is the closed
    // record, kept visible because a resolution moved money.
    if (dispute == null || dispute.isActive) return const SizedBox.shrink();

    final l = L.of(context);
    final copy = disputeStatusCopy(context, dispute.status);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: l.disputeResolutionTitle),
          AppCard(
            onTap: () => context.openDispute(dispute.id),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    disputeCategoryLabel(
                      context,
                      dispute.category,
                      viewerIsSender: isSender,
                    ),
                    style: Theme.of(context).textTheme.titleSmall,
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
          ),
        ],
      ),
    );
  }
}

class _RatingSection extends StatelessWidget {
  const _RatingSection({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final ratings = deal.ratings;
    if (ratings == null || ratings.isUnavailable) {
      return const SizedBox.shrink();
    }

    // Driven by the server's rating state, not by re-deriving one from the
    // booleans. Only `available` may offer the rate action: once the viewer has
    // rated, the section goes passive instead of continuing to ask. The
    // section also outlives `window_open` so a revealed rating stays readable.
    final revealed = ratings.revealedCounterpartRating;
    final body = switch (ratings) {
      _ when ratings.isActionable => InfoNotice(
        message: ratings.counterpartySubmitted
            ? l.ratingHiddenUntilBoth
            : (isSender ? l.ratingSenderPrompt : l.ratingTravelerPrompt),
        tone: StatusTone.action,
        icon: ratings.counterpartySubmitted
            ? Icons.visibility_off_outlined
            : Icons.star_outline_rounded,
        actionLabel: l.dealActionRate,
        onAction: () => context.openRate(deal.id),
      ),
      _ when ratings.isAwaitingCounterparty => InfoNotice(
        message: l.ratingWaitingForOther,
        icon: Icons.hourglass_top_rounded,
      ),
      _ when ratings.isRevealed => _RevealedRating(rating: revealed),
      _ when ratings.isExpired => InfoNotice(
        message: l.ratingWindowClosed,
        icon: Icons.schedule_rounded,
      ),
      _ => null,
    };
    if (body == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: body,
    );
  }
}

/// The counterpart's rating, shown only after the server reveals it.
///
/// [rating] is null when the reveal period passed without the counterpart
/// rating at all — there is genuinely nothing to show, and inventing an empty
/// score would read as a bad review.
class _RevealedRating extends StatelessWidget {
  const _RevealedRating({required this.rating});

  final Rating? rating;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final value = rating;

    if (value == null) {
      return InfoNotice(
        message: l.ratingWaitingForOther,
        icon: Icons.hourglass_top_rounded,
      );
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.star_rounded,
                size: AppIconSize.medium,
                color: c.brandInk,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  l.ratingTheirsTitle,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                l.ratingScoreLabel(value.score),
                style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          if (value.tags.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              children: [
                // Server-authored vocabulary, rendered as given — the same
                // treatment the ratings list uses.
                for (final tag in value.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      color: c.neutralSoft,
                      borderRadius: AppRadius.rPill,
                    ),
                    child: Text(
                      tag.replaceAll('_', ' '),
                      style: text.bodySmall,
                    ),
                  ),
              ],
            ),
          ],
          if ((value.comment ?? '').isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text(value.comment!, style: text.bodyMedium),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            l.ratingRevealedNote,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Destructive and rare actions, kept at the bottom where they cannot be hit
/// by accident.
class _SecondaryActions extends StatelessWidget {
  const _SecondaryActions({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final cancellation = deal.cancellation;

    // Disputes open at pickup and close with the protection window. The server
    // owns that window; this only asks whether we are inside it.
    final canDispute = deal.availableActions.contains('open_dispute');

    return Column(
      children: [
        if (canDispute)
          AppButton(
            label: l.dealActionDispute,
            variant: AppButtonVariant.tertiary,
            icon: Icons.gavel_rounded,
            onPressed: () => context.openDisputeForm(deal.id),
          ),
        if (cancellation?.allowed ?? false) ...[
          const SizedBox(height: AppSpace.sm),
          AppButton(
            label: l.dealActionCancel,
            variant: AppButtonVariant.destructive,
            onPressed: () => context.openCancel(deal.id),
          ),
        ] else if (cancellation?.isAfterPickup ?? false) ...[
          const SizedBox(height: AppSpace.sm),
          InfoNotice(message: l.cancelAfterPickupBody),
        ],
      ],
    );
  }
}
