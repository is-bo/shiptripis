/// Everything a delivery holds, behind the one "Details" row of its page.
///
/// ## The timeline is built from timestamps, not from a status
///
/// Each step is `done` because the server returned an instant for it, and
/// `waitingOnYou` because the server returned a permission for it
/// (`can_submit_*`, `can_reveal_*`, a status that needs funding). Nothing here
/// infers a stage from a status string, which is what keeps the page honest
/// when a deal is in a state this build has never seen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../design/components/codes.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/components/timeline.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/money_perspective.dart';
import '../../domain/payout.dart';
import '../../domain/rating.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../common/parcel_context.dart';
import '../common/status_copy.dart';
import '../problems/problem_widgets.dart';
import '../requests/product_lines.dart';
import '../requests/request_labels.dart';
import 'deal_parts.dart';
import 'pickup_difference.dart';
import 'tracking_card.dart';

class DealDetailsScreen extends ConsumerWidget {
  const DealDetailsScreen({required this.dealId, super.key});

  final int dealId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final deal = ref.watch(dealDetailProvider(dealId)).value;
    final open = DealGate.canOpen(ref, deal);
    return AppScaffold(
      topBar: AppTopBar(
        title: l.dealDetails,
        showBack: true,
        actions: [if (open) DeliveryHelpLink(deal: deal!)],
      ),
      body: RefreshIndicator(
        onRefresh: () => refreshDeal(ref, dealId),
        child: DealGate(
          dealId: dealId,
          builder: (context, deal, isSender) => LocalMoney.paid(
            rate: isSender ? deal.paidRate : null,
            child: Builder(
              builder: (context) => ListView(
                padding: AppScrollPadding.page(context, top: AppSpace.xs),
                children: _sections(context, deal, isSender: isSender),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    Deal deal, {
    required bool isSender,
  }) {
    final l = L.of(context);
    final step = dealNextStep(deal, isSender ? deal.senderId : deal.travelerId);
    final copy = dealStatusCopy(context, deal.status, viewerIsSender: isSender);
    final (from, to) = dealRouteLabels(deal);
    final ratings = deal.ratings;
    return [
      ParcelContextHeader(
        perspective: step.perspective,
        title: dealParcelName(l, deal),
        category: deal.parcel?.category ?? ItemCategory.unknown,
        fromLabel: from,
        toLabel: to,
        weightKg: deal.parcel?.weightKg,
        counterpartyName: deal.counterparty?.name,
        trackingNumber: deal.trackingNumber,
      ),
      const SizedBox(height: AppSpace.lg),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: StatusPill(label: copy.label, tone: copy.tone, icon: copy.icon),
      ),
      const SizedBox(height: AppSpace.sm),
      Text(
        _explanation(l, deal, step, isSender: isSender),
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: context.colors.textSecondary),
      ),
      if (step.stage != DeliveryStage.issue) ProblemsSection(dealId: deal.id),
      if (deal.handover?.difference?.isConfirmed ?? false) ...[
        const SizedBox(height: AppSpace.lg),
        AppRowCard(
          children: [
            AppRow(
              title: l.takenAsDifferentTitle,
              subtitle: l.takenAsDifferentRowSubtitle,
              icon: Icons.compare_arrows_rounded,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TakenAsDifferentScreen(dealId: deal.id),
                ),
              ),
            ),
          ],
        ),
      ],
      if (deal.route != null && deal.tracking.isNotEmpty)
        _TrackingSection(deal: deal, isSender: isSender),
      _TripSection(deal: deal, isSender: isSender),
      SectionHeader(title: l.timelineTitle),
      LifecycleTimeline(steps: _buildSteps(context, deal, isSender: isSender)),
      const SizedBox(height: AppSpace.lg),
      ParcelCollapsibleSection(
        title: l.dealParcelDetails,
        child: _ParcelDetailsSection(deal: deal),
      ),
      ParcelCollapsibleSection(
        title: l.dealMoneySection,
        initiallyExpanded: deal.deliveryConfirmedAt != null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MoneySection(
              deal: deal,
              perspective: isSender
                  ? MoneyPerspective.sender
                  : MoneyPerspective.traveler,
            ),
            const SizedBox(height: AppSpace.lg),
            _ProtectionSection(deal: deal, isSender: isSender),
          ],
        ),
      ),
      if (deal.isFunded)
        ParcelCollapsibleSection(
          title: l.recipientSectionTitle,
          child: _RecipientSection(deal: deal, isSender: isSender),
        ),
      _DisputeSection(deal: deal, isSender: isSender),
      if (ratings != null && !ratings.isUnavailable)
        ParcelCollapsibleSection(
          title: _ratingTitle(l, ratings),
          child: _RatingSection(deal: deal, isSender: isSender),
        ),
    ];
  }
}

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
        // Whoever the server says can act on the pickup right now.
        mine:
            (handover?.canSubmitPickupCode ?? false) ||
            (handover?.canRevealPickupCode ?? false) ||
            (handover?.canAnswerDifference ?? false),
        reached: isFunded && recipientRecorded,
      ),
      timeLabel: at(deal.pickupConfirmedAt),
      actionLabel: !pickedUp && (handover?.canActOnPickup ?? false)
          ? ((handover?.canAnswerDifference ?? false)
                ? l.nextActionCheckNewPhoto
                : l.dealActionPickup)
          : null,
      onAction: !pickedUp && (handover?.canActOnPickup ?? false)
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

String _explanation(
  L l,
  Deal deal,
  DealNextStep step, {
  required bool isSender,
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
    (deal.handover?.inDeliveryCodeBuffer ?? false)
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

String _ratingTitle(L l, RatingState ratings) => switch (ratings) {
  _ when ratings.isActionable => l.ratingTitle,
  _ when ratings.isExpired => l.ratingClosedTitle,
  _ => l.ratingSubmittedTitle,
};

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
                    from: endpointCity(route.legs.first.origin),
                    to: endpointCity(route.legs.last.destination),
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

class _ParcelDetailsSection extends StatelessWidget {
  const _ParcelDetailsSection({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final parcel = deal.parcel;
    final category = parcel?.category ?? ItemCategory.unknown;
    final weight = parcel?.weightKg;
    final products = parcel?.products ?? const [];
    return AppInsetGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (products.isEmpty)
            DetailRow(
              label: l.requestCategory,
              value: Text(itemCategoryLabel(l, category)),
            ),
          if (category != ItemCategory.documents && weight != null)
            DetailRow(
              label: l.requestWeight,
              value: Text(formatWeight(context, weight)),
            ),
          if (products.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            ProductLines(products: products),
          ],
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

    if (isSender) {
      final total = terms.totalFor(MoneyPerspective.sender);
      if (total == null) return const SizedBox.shrink();
      return MoneyBreakdown(
        side: MoneySide.pays,
        lines: [MoneyLine.total(label: l.moneyYouPay, amount: total)],
      );
    }

    final hasBoost = terms.boostTravelerBonus?.isPositive ?? false;
    final lines = <MoneyLine>[
      if (hasBoost) ...[
        if (terms.travelerReward != null)
          MoneyLine(label: l.moneyBaseReward, amount: terms.travelerReward!),
        MoneyLine(label: l.moneyBoostBonus, amount: terms.boostTravelerBonus!),
        if (terms.travelerTotal != null)
          MoneyLine.total(
            label: l.moneyTotalYouReceive,
            amount: terms.travelerTotal!,
          ),
      ] else if (terms.totalFor(MoneyPerspective.traveler) case final total?)
        MoneyLine.total(label: l.moneyTotalYouReceive, amount: total),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return MoneyBreakdown(side: MoneySide.earns, lines: lines);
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
              ],
            ),
          ),
          // The payout belongs to the traveler and is only shown to them.
          if (!isSender && (deal.payoutSummary != null || payout != null)) ...[
            SectionHeader(title: l.payoutTitle),
            _PayoutBlock(
              payoutSummary: deal.payoutSummary,
              legacyPayout: payout,
              frozen: deal.hasActiveDispute,
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          HintLine(text: l.protectionExplainerBody),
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

/// The payout as the server states it: amount, state, and what holds it up.
class _PayoutBlock extends StatelessWidget {
  const _PayoutBlock({
    this.payoutSummary,
    this.legacyPayout,
    required this.frozen,
  });

  final PayoutMobile? payoutSummary;
  final DealPayout? legacyPayout;
  final bool frozen;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    final c = context.colors;

    if (payoutSummary != null) {
      final summary = payoutSummary!;
      final stateCopy = payoutDisplayStateCopy(context, summary.displayState);
      final blockingCopy = payoutBlockingReasonLabel(
        context,
        summary.blockingReason,
      );
      final dzdAmount = summary.dzdAmount;
      final isDzd = dzdAmount != null && dzdAmount > 0;
      final fxRate = summary.formattedFxRate;

      return AppInsetGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: StatusPill(
                    label: stateCopy.label,
                    tone:
                        (frozen ||
                            summary.displayState ==
                                PayoutDisplayState.needsAttention)
                        ? StatusTone.bad
                        : (summary.displayState ==
                                  PayoutDisplayState.protectionActive
                              ? StatusTone.waiting
                              : stateCopy.tone),
                    icon: frozen ? Icons.ac_unit_rounded : stateCopy.icon,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => context.openPayoutDetail(summary.reference),
                  icon: const Icon(
                    Icons.open_in_new_rounded,
                    size: AppIconSize.small,
                  ),
                  label: Text(l.payoutViewAction),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            DetailRow(
              label: l.payoutAmountLabel,
              value: isDzd
                  ? MoneyText.exact(
                      summary.canonicalEurAmount,
                      semanticPrefix: l.a11yMoneyAmount,
                    )
                  : MoneyText(
                      summary.canonicalEurAmount,
                      side: MoneySide.earns,
                      showEuros: true,
                      alignment: CrossAxisAlignment.start,
                      semanticPrefix: l.a11yMoneyAmount,
                    ),
            ),
            if (isDzd) ...[
              const SizedBox(height: AppSpace.sm),
              DetailRow(
                label: l.payoutDzdTitle,
                value: MoneyText.exact(Money.minor(dzdAmount, 'DZD', 0)),
              ),
              if (fxRate != null) ...[
                const SizedBox(height: AppSpace.xs),
                DetailRow(
                  label: l.payoutRateLabel(fxRate),
                  value: const SizedBox.shrink(),
                ),
              ],
            ],
            if (blockingCopy != null && blockingCopy.isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              Text(
                blockingCopy,
                style: text.bodySmall?.copyWith(color: c.danger),
              ),
            ],
            if (summary.availableActions.contains(
              'configure_payout_method',
            )) ...[
              const SizedBox(height: AppSpace.md),
              AppButton(
                label: l.payoutMethodsTitle,
                variant: AppButtonVariant.secondary,
                icon: Icons.account_balance_rounded,
                onPressed: () => context.openPayoutMethods(),
              ),
            ],
          ],
        ),
      );
    }

    if (legacyPayout != null) {
      final payout = legacyPayout!;
      final status = payoutStatusCopy(context, payout.status);
      final amount = payout.amount;
      final eligibleAt = payout.eligibleAt;
      final paidAt = payout.paidAt;

      return AppInsetGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StatusPill(
              label: status.label,
              tone: frozen ? StatusTone.bad : status.tone,
              icon: frozen ? Icons.ac_unit_rounded : status.icon,
            ),
            if (amount != null) ...[
              const SizedBox(height: AppSpace.md),
              DetailRow(
                label: l.payoutAmountLabel,
                value: MoneyText(
                  amount,
                  side: MoneySide.earns,
                  showEuros: true,
                  alignment: CrossAxisAlignment.start,
                  semanticPrefix: l.a11yMoneyAmount,
                ),
              ),
            ],
            if (eligibleAt != null) ...[
              const SizedBox(height: AppSpace.sm),
              DetailRow(
                label: l.payoutEligibleLabel,
                value: Text(
                  LocaleFormats.dateTime(locale, eligibleAt),
                  style: text.bodyMedium,
                ),
              ),
            ],
            if (paidAt != null) ...[
              const SizedBox(height: AppSpace.sm),
              DetailRow(
                label: l.payoutStatusPaid,
                value: Text(
                  LocaleFormats.dateTime(locale, paidAt),
                  style: text.bodyMedium,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
