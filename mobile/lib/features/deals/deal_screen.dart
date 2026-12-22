/// The delivery.
///
/// One screen that answers "where is my parcel, what happens next, and is it
/// me who has to do something". It says one thing in words, shows the few rows
/// that matter now and keeps everything else one tap away behind "Details"
/// (`deal_details_screen.dart`). Every other page of a delivery is reached
/// from here and returns to here.
///
/// While the parcel is on its way, and when it has arrived, the page stands on
/// the Earth with the trip on it. The position is worked out from the times
/// and the steps the traveler confirmed (`trip_position.dart`), never from
/// GPS, and the words say so when a confirmation is missing.
///
/// `GET /api/deals/<id>` returns the whole aggregate, so this screen makes
/// that one call. What stage the delivery is in comes from the shared reading
/// in `next_step.dart`: server instants and permissions, not guesses.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../core/time/clock.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/earth.dart';
import '../../design/icons.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/money_perspective.dart';
import '../../domain/schedule_change.dart';
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart';
import '../common/status_copy.dart';
import '../problems/problem_widgets.dart';
import 'arrived_page.dart';
import 'deal_details_screen.dart';
import 'deal_parts.dart';

class DealScreen extends ConsumerStatefulWidget {
  const DealScreen({required this.dealId, super.key});

  final int dealId;

  @override
  ConsumerState<DealScreen> createState() => _DealScreenState();
}

class _DealScreenState extends ConsumerState<DealScreen> {
  Timer? _tick;
  Deal? _read;
  DateTime? _readAt;

  @override
  void initState() {
    super.initState();
    // The plane moves and the locked code opens while the page is open.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _onTick());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _onTick() {
    final deal = _read;
    if (!mounted || deal == null) return;
    setState(() {});
    final opens = _codeOpensAt(deal);
    if (opens != null && !_now(deal).isBefore(opens)) {
      // The timer opens nothing: only the server's next answer does.
      ref.invalidate(dealDetailProvider(widget.dealId));
    }
  }

  /// The server's clock, carried forward from the last read.
  DateTime _now(Deal deal) {
    final clock = ref.read(clockProvider)();
    if (!identical(deal, _read)) {
      _read = deal;
      _readAt = clock;
    }
    return deal.serverTime?.add(clock.difference(_readAt!)) ?? clock;
  }

  void _openDetails() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DealDetailsScreen(dealId: widget.dealId),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final data = ref.watch(dealDetailProvider(widget.dealId)).value;

    if (!DealGate.canOpen(ref, data)) {
      return AppScaffold(
        topBar: AppTopBar(title: l.deliveriesTitle, showBack: true),
        body: _refreshing((context, _, _) => const SizedBox.shrink()),
      );
    }

    final deal = data!;
    final isSender = deal.isSender(accountId!);
    final step = dealNextStep(deal, accountId);
    if (step.stage == DeliveryStage.delivered) {
      return AppScaffold(
        fullBleed: true,
        body: _refreshing(
          (context, deal, isSender) => ArrivedPage(
            deal: deal,
            isSender: isSender,
            onDone: () =>
                isSender ? _leave() : context.returnToJourney(deal.journeyId),
            onDetails: _openDetails,
          ),
        ),
      );
    }

    final now = _now(deal);
    final position = step.stage == DeliveryStage.inPossession
        ? tripPosition(deal.route, deal.tracking, now)
        : null;
    if (position != null) {
      return _way(context, deal, step, position, now, isSender: isSender);
    }
    return _plain(context, deal, step, now, isSender: isSender);
  }

  void _leave() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.goHome();
    }
  }

  Widget _refreshing(
    Widget Function(BuildContext context, Deal deal, bool isSender) builder,
  ) => RefreshIndicator(
    onRefresh: () => refreshDeal(ref, widget.dealId),
    child: DealGate(dealId: widget.dealId, builder: builder),
  );

  // -------------------------------------------------------------------------
  // On its way
  // -------------------------------------------------------------------------

  Widget _way(
    BuildContext context,
    Deal deal,
    DealNextStep step,
    TripPosition position,
    DateTime now, {
    required bool isSender,
  }) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final legs = deal.route!.legs;
    final leg = legs[position.legIndex];
    final mode = leg.mode.name;
    final name = otherPerson(l, deal, isSender: isSender);
    final city = endpointCity(leg.destination);
    final leaves = l.wayLeaves(
      mode,
      whenPhrase(
        l,
        locale,
        position.departAt,
        now: now,
        zone: leg.origin?.timeZone,
      ),
    );
    final until = l.wayUntil(
      shortWhen(
        locale,
        position.arriveAt,
        now: now,
        zone: leg.destination?.timeZone,
      ),
    );
    StatusPill chip(String label, StatusTone tone, IconData icon) =>
        StatusPill(label: label, tone: tone, icon: icon, compact: true);
    final waiting = chip(
      l.wayChipWaiting,
      StatusTone.action,
      Icons.hourglass_top_rounded,
    );

    var (title, subtitle, pill) = switch (position.moment) {
      TripMoment.before => (
        isSender ? l.wayHasParcel(name) : l.wayYouHaveParcel,
        leaves,
        chip(l.wayChipPicked, StatusTone.good, Icons.check_rounded),
      ),
      TripMoment.boarded => (
        isSender ? l.wayBoarded(name) : l.wayYouBoarded,
        leaves,
        chip(l.wayChipBoarded, StatusTone.good, Icons.check_rounded),
      ),
      TripMoment.moving => (
        l.wayMoving(mode, city),
        until,
        chip(l.wayChipMoving(mode), StatusTone.good, switch (leg.mode) {
          TransportMode.drive => Icons.directions_car_filled_rounded,
          TransportMode.sea => Icons.directions_boat_filled_rounded,
          _ => Icons.flight_rounded,
        }),
      ),
      TripMoment.waitingToLeave => (
        isSender ? l.wayAskLeft(mode, name) : l.wayYouAskLeft,
        null,
        waiting,
      ),
      TripMoment.waitingToArrive => (
        isSender ? l.wayAskArrived(mode, name) : l.wayYouAskArrived(mode),
        null,
        waiting,
      ),
      TripMoment.arrived => (
        isSender
            ? placeSentence(l.wayArrived(name, city))
            : placeSentence(l.wayYouArrived(city)),
        null,
        chip(l.wayChipArrived(mode), StatusTone.good, Icons.check_rounded),
      ),
    };
    final late = position.isLate;
    if (late &&
        position.moment != TripMoment.waitingToLeave &&
        position.moment != TripMoment.waitingToArrive) {
      title = isSender ? l.wayLate(name) : l.wayYouLate;
      pill = chip(l.wayChipLate, StatusTone.action, Icons.schedule_rounded);
    }

    final journeyId = deal.route?.journeyId ?? deal.journeyId;
    final notice = switch (position.moment) {
      TripMoment.waitingToLeave || TripMoment.waitingToArrive => InfoNotice(
        title: isSender ? l.wayWaitingConfirm(name) : l.wayYouConfirm,
        tone: StatusTone.action,
        icon: Icons.hourglass_top_rounded,
        actionLabel: isSender || journeyId == null ? null : l.dealViewTrip,
        onAction: isSender || journeyId == null
            ? null
            : () => context.openJourney(journeyId),
      ),
      TripMoment.arrived => InfoNotice(
        title: isSender
            ? l.wayNext(name, recipientPerson(l, deal))
            : l.wayYouNext(recipientPerson(l, deal)),
        tone: StatusTone.good,
        icon: Icons.handshake_outlined,
      ),
      _ => null,
    };

    TripEnd end(
      DealRouteEndpoint? place,
      DateTime at,
      DateTime? before, {
      required bool last,
    }) {
      final zone = place?.timeZone;
      return TripEnd(
        place: endpointCity(place),
        countryCode: place?.countryCode,
        time: LocaleFormats.time(locale, at, zone: zone),
        previousTime: before == null
            ? null
            : LocaleFormats.time(locale, before, zone: zone),
        late: before != null,
      );
    }

    // Handing over is the traveler's one act of the trip, so it gets the
    // button once they are there.
    final action =
        !isSender &&
            position.moment == TripMoment.arrived &&
            step.action == NextAction.confirmDelivery
        ? AppButton(
            label: nextActionLabel(l, NextAction.confirmDelivery),
            variant: AppButtonVariant.hero,
            onPressed: () => context.openDelivery(deal.id),
          )
        : null;

    return AppScaffold(
      fullBleed: true,
      topBar: AppTopBar(
        title: asSentence(title),
        subtitle: subtitle,
        showBack: true,
        middle: pill,
      ),
      body: _refreshing(
        (context, _, _) => EarthPage(
          line: FlightLine(
            progress: position.progress,
            mode: leg.mode,
            boarded: position.moment == TripMoment.boarded,
            arrived: position.moment == TripMoment.arrived,
          ),
          action: action,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.gutter,
              AppSpace.xs,
              AppSpace.gutter,
              AppSpace.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isSender) _ScheduleChangeNotice(deal: deal),
                if (notice != null) ...[
                  notice,
                  const SizedBox(height: AppSpace.sm + 2),
                ],
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.md - 2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TripTimes(
                        from: end(
                          leg.origin,
                          position.departAt,
                          position.plannedDepartAt,
                          last: false,
                        ),
                        to: end(
                          leg.destination,
                          position.arriveAt,
                          position.plannedArriveAt,
                          last: true,
                        ),
                        mode: leg.mode,
                        showLine: false,
                      ),
                      if (position.legIndex < legs.length - 1)
                        Text(
                          l.wayLeg(
                            endpointCity(legs.last.destination),
                            position.legIndex + 1,
                            legs.length,
                          ),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: context.colors.textSecondary),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.sm + 2),
                AppRowCard(
                  children: [
                    if (PersonRow.shows(deal))
                      PersonRow(deal: deal, isSender: isSender),
                    _CodeRow(deal: deal, isSender: isSender),
                    _DetailsRow(onTap: _openDetails),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Every other moment
  // -------------------------------------------------------------------------

  Widget _plain(
    BuildContext context,
    Deal deal,
    DealNextStep step,
    DateTime now, {
    required bool isSender,
  }) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final name = otherPerson(l, deal, isSender: isSender);
    final copy = dealStatusCopy(context, deal.status, viewerIsSender: isSender);
    final collecting = step.stage == DeliveryStage.toCollect;
    final deadline = deal.fundingDeadline;
    final dispute = deal.dispute;

    final (title, subtitle) = switch (step.stage) {
      DeliveryStage.toCollect => (
        isSender
            ? personSentence(l.readyGive(name))
            : dealSituation(l, deal, step),
        null,
      ),
      DeliveryStage.inPossession =>
        isSender
            ? (l.wayHasParcel(name), l.dealExplainInTransit)
            : (
                l.wayYouHaveParcel,
                step.action == NextAction.confirmDelivery
                    ? l.situationHandToRecipient
                    : l.dealExplainCarrying,
              ),
      DeliveryStage.closed => (copy.label, l.dealExplainClosed),
      DeliveryStage.issue => (
        dealSituation(l, deal, step),
        deal.hasActiveDispute ? null : l.dealExplainOpenProblem,
      ),
      _ => (
        dealSituation(l, deal, step),
        switch (step.action) {
          NextAction.pay => l.dealExplainPay,
          NextAction.addRecipient => l.recipientRequiredBody,
          _ when deal.status.needsFunding => l.dealTravelerAwaitingPayment,
          _ => l.recipientRequiredTravelerBody,
        },
      ),
    };

    final action = step.stage == DeliveryStage.issue ? null : step.action;
    final total = deal.terms?.totalFor(
      isSender ? MoneyPerspective.sender : MoneyPerspective.traveler,
    );
    // The code stays in reach while a problem is open: a report never stops
    // the delivery by itself.
    final codeRow =
        (step.stage == DeliveryStage.inPossession && action == null) ||
        (step.stage == DeliveryStage.issue &&
            deal.pickupConfirmedAt != null &&
            deal.deliveryConfirmedAt == null);
    // A report just sent shows at once, before the delivery itself is read
    // again.
    final hasProblem =
        step.stage == DeliveryStage.issue ||
        (ref
                .watch(dealProblemsProvider(deal.id))
                .value
                ?.reports
                .any((report) => report.status.isLive) ??
            false);
    final handover = deal.handover;
    final pickupOpen =
        step.stage == DeliveryStage.issue &&
        deal.pickupConfirmedAt == null &&
        ((handover?.canRevealPickupCode ?? false) ||
            (handover?.canSubmitPickupCode ?? false));

    return AppScaffold(
      topBar: AppTopBar(
        title: asSentence(title),
        subtitle: subtitle,
        showBack: true,
        actions: [DeliveryHelpLink(deal: deal)],
      ),
      footer: action == null
          ? null
          : _Footer(
              label: collecting
                  ? l.readyWith(name)
                  : nextActionLabel(l, action),
              caption: !collecting
                  ? null
                  : isSender
                  ? l.readyCodeNext
                  : l.readyCheckNext,
              onPressed: () => openNextAction(context, deal, action),
            ),
      body: _refreshing(
        (context, _, _) => ListView(
          padding: action == null
              ? AppScrollPadding.page(context, top: AppSpace.xs)
              : AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
          children: [
            if (dispute != null && dispute.isActive) ...[
              InfoNotice(
                title: disputeStatusCopy(context, dispute.status).label,
                message: l.payoutFrozenBody,
                tone: StatusTone.progress,
                icon: Icons.pause_circle_outline_rounded,
                actionLabel: l.disputeViewAction,
                onAction: () => context.openDispute(dispute.id),
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            if (hasProblem) ProblemsSection(dealId: deal.id),
            if (isSender) _ScheduleChangeNotice(deal: deal),
            // "The other person did not come", above what they came for.
            NoShowBlock(deal: deal),
            if (deadline != null && isSender) ...[
              InfoNotice(
                message: l.dealFundingDeadline(
                  LocaleFormats.dateTime(locale, deadline),
                ),
                tone: StatusTone.action,
                icon: Icons.timer_outlined,
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            AppRowCard(
              children: [
                if (PersonRow.shows(deal))
                  PersonRow(deal: deal, isSender: isSender),
                if (collecting)
                  ..._meeting(context, deal, name, now, isSender: isSender),
                if (codeRow) _CodeRow(deal: deal, isSender: isSender),
                if (pickupOpen)
                  AppRow(
                    title: nextActionLabel(
                      l,
                      isSender
                          ? NextAction.showPickupCode
                          : NextAction.confirmCollection,
                    ),
                    leading: const WasslaIcon(WasslaGlyph.code),
                    onTap: () => context.openPickup(deal.id),
                  ),
                if (!collecting) _DetailsRow(onTap: _openDetails),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            AppRowCard(
              children: [
                ParcelRow(deal: deal, onTap: collecting ? _openDetails : null),
              ],
            ),
            if (collecting && total != null) ...[
              const SizedBox(height: AppSpace.lg),
              HintLine(
                text: isSender
                    ? l.readyMoney(total.format(locale))
                    : l.readyEarn(total.format(locale)),
                icon: Icons.verified_user_outlined,
                color: context.colors.success,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// When and where the two people meet, as the traveler set it for this
  /// parcel's pickup stop.
  List<Widget> _meeting(
    BuildContext context,
    Deal deal,
    String name,
    DateTime now, {
    required bool isSender,
  }) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final legs = deal.route?.legs ?? const <DealRouteLeg>[];
    final stop = deal.route?.handoverStops
        .where((stop) => stop.isPickup && stop.hasDetail)
        .firstOrNull;
    final leg = legs.isEmpty
        ? null
        : legs.where((leg) => leg.position == stop?.position).firstOrNull ??
              legs.first;
    final place = leg?.origin;
    final zone = place?.timeZone;
    final leavesAt = leg?.departAt;
    final when = leavesAt == null
        ? null
        : whenPhrase(l, locale, leavesAt, now: now, zone: zone);
    final where = place == null
        ? deal.pickupCity ?? ''
        : place.displayLabel.isNotEmpty
        ? place.displayLabel
        : place.name;
    return [
      AppRow(
        title: stop != null && stop.hasWindow
            ? l.readyWindow(
                dayPhrase(l, locale, stop.windowStart!, now: now, zone: zone),
                LocaleFormats.time(locale, stop.windowStart!, zone: zone),
                LocaleFormats.time(locale, stop.windowEnd!, zone: zone),
              )
            : l.readyAgreeTime,
        subtitle: when == null
            ? null
            : asSentence(
                isSender
                    ? l.readyLeaves(leg!.mode.name, name, when)
                    : l.readyYouLeave(leg!.mode.name, when),
              ),
        icon: Icons.schedule_rounded,
      ),
      if (where.isNotEmpty)
        AppRow(
          title: where,
          subtitle: (stop?.note ?? '').isEmpty ? l.readyAgreePlace : stop!.note,
          icon: Icons.place_outlined,
        ),
    ];
  }
}

/// When the locked delivery code opens, while it is locked.
DateTime? _codeOpensAt(Deal deal) {
  if (deal.pickupConfirmedAt == null ||
      deal.deliveryConfirmedAt != null ||
      !(deal.handover?.inDeliveryCodeBuffer ?? false)) {
    return null;
  }
  return deal.handover?.deliveryCodeAvailableAt ?? deal.deliveryCodeAvailableAt;
}

/// The recipient's code: locked for safety after pickup, then one tap away.
/// The page behind it says why and shows each person only their own half.
class _CodeRow extends StatelessWidget {
  const _CodeRow({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final opens = _codeOpensAt(deal);
    return AppRow(
      title: recipientCodeTitle(l, deal),
      subtitle: opens != null
          ? l.wayCodeOpens(LocaleFormats.time(locale, opens))
          : isSender
          ? l.wayCodeAtDelivery
          : l.wayCodeAsk,
      leading: opens != null
          ? Icon(
              Icons.lock_clock_outlined,
              size: AppIconSize.large,
              color: context.colors.textPrimary,
            )
          : const WasslaIcon(WasslaGlyph.code),
      onTap: () => context.openDelivery(deal.id),
    );
  }
}

class _DetailsRow extends StatelessWidget {
  const _DetailsRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppRow(
    title: L.of(context).dealDetails,
    icon: Icons.receipt_long_outlined,
    onTap: onTap,
  );
}

class _Footer extends StatelessWidget {
  const _Footer({required this.label, required this.onPressed, this.caption});

  final String label;
  final String? caption;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppButton(label: label, onPressed: onPressed),
      if (caption != null) ...[
        const SizedBox(height: AppSpace.md),
        Text(
          caption!,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: context.colors.textSecondary),
        ),
      ],
    ],
  );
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
