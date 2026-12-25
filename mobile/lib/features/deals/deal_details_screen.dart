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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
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
import '../../design/components/tracking.dart';
import '../../design/components/trip.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/dispute.dart' show DisputeStatus, DisputeSummary;
import '../../domain/money_perspective.dart';
import '../../domain/payment.dart' show PayoutStatus;
import '../../domain/payout.dart';
import '../../domain/progress.dart';
import '../../domain/rating.dart';
import '../../domain/trip_position.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../common/parcel_photo.dart';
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
        title: open ? dealParcelName(l, deal!) : l.dealDetails,
        subtitle: open ? _headerSubtitle(context, deal!) : null,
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

  static String? _headerSubtitle(BuildContext context, Deal deal) {
    final (from, to) = dealRouteLabels(deal);
    final parcel = deal.parcel;
    final weight = parcel == null || parcel.category == ItemCategory.documents
        ? ''
        : formatWeight(context, parcel.weightKg);
    final parts = [
      if ((from ?? '').isNotEmpty && (to ?? '').isNotEmpty)
        routeWords(Localizations.localeOf(context), from!, to!),
      if (weight.isNotEmpty) weight,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  List<Widget> _sections(
    BuildContext context,
    Deal deal, {
    required bool isSender,
  }) {
    final l = L.of(context);
    final step = dealNextStep(deal, isSender ? deal.senderId : deal.travelerId);
    final copy = dealStatusCopy(context, deal.status, viewerIsSender: isSender);
    final dispute = deal.dispute;
    final recipient = deal.recipient;
    final route = deal.route;
    final now = deal.serverTime ?? DateTime.now();
    final overdue =
        isSender &&
        deal.tracking.isNotEmpty &&
        trackingHasDueStep(deal.tracking, now);
    final ratings = deal.ratings;
    final closedState =
        deal.status == DealStatus.cancelled ||
        deal.status == DealStatus.expired ||
        deal.status == DealStatus.refunded ||
        deal.status == DealStatus.partiallyRefunded;
    final showRail = deal.isFunded && !closedState;
    final showStatusNotice =
        !showRail || deal.status == DealStatus.paymentFailed;

    final peopleCard = _peopleCard(context, deal, isSender: isSender);
    final moneyHero = isSender
        ? _SenderMoneyHero(deal: deal)
        : _TravelerMoneyHero(deal: deal);

    return [
      if (dispute != null && dispute.isActive) ...[
        InfoNotice(
          title: dispute.status == DisputeStatus.awaitingEvidence
              ? l.disputeWaitingProofTitle
              : l.disputeCheckingTitle,
          message: l.payoutFrozenBody,
          tone: StatusTone.progress,
          icon: Icons.pause_circle_outline_rounded,
          actionLabel: l.disputeViewAction,
          onAction: () => context.openDispute(dispute.id),
        ),
        const SizedBox(height: AppSpace.md),
      ],
      ProblemsSection(dealId: deal.id),
      if (overdue) ...[
        InfoNotice(
          message: l.dealAwaitingTravelerUpdate,
          tone: StatusTone.waiting,
          icon: Icons.hourglass_top_rounded,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (showStatusNotice) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: StatusPill(
            label: copy.label,
            tone: copy.tone,
            icon: copy.icon,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          _explanation(l, deal, step, isSender: isSender),
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: context.colors.textSecondary),
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (deal.isFunded && (recipient == null || !recipient.recorded)) ...[
        InfoNotice(
          message: isSender
              ? l.recipientRequiredBody
              : l.recipientRequiredTravelerBody,
          tone: isSender ? StatusTone.action : StatusTone.waiting,
          icon: Icons.person_add_alt_rounded,
          actionLabel: isSender ? l.dealActionRecipient : null,
          onAction: isSender ? () => context.openRecipient(deal.id) : null,
        ),
        const SizedBox(height: AppSpace.md),
      ],
      if (route == null || route.legs.isEmpty) ...[
        InfoNotice(
          message: deal.isFunded
              ? l.routeUnavailableFunded
              : l.routeUnavailableBeforeFunding,
          icon: Icons.alt_route_rounded,
        ),
        const SizedBox(height: AppSpace.md),
      ] else ...[
        _TripCard(deal: deal, route: route),
        const SizedBox(height: AppSpace.md),
      ],
      if (showRail) ...[
        _RailCard(deal: deal, isSender: isSender),
        const SizedBox(height: AppSpace.md),
      ],
      if (isSender) ...[
        if (peopleCard != null) ...[
          peopleCard,
          const SizedBox(height: AppSpace.md),
        ],
        moneyHero,
      ] else ...[
        moneyHero,
        if (peopleCard != null) ...[
          const SizedBox(height: AppSpace.md),
          peopleCard,
        ],
      ],
      if (deal.handover?.difference?.isConfirmed ?? false) ...[
        const SizedBox(height: AppSpace.md),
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
      if (ratings != null && ratings.isActionable) ...[
        const SizedBox(height: AppSpace.md),
        AppRowCard(
          children: [
            AppRow(
              icon: ratings.counterpartySubmitted
                  ? Icons.visibility_off_outlined
                  : Icons.star_outline_rounded,
              title: l.ratingTitle,
              subtitle: ratings.counterpartySubmitted
                  ? l.ratingHiddenUntilBoth
                  : (isSender ? l.ratingSenderPrompt : l.ratingTravelerPrompt),
              onTap: () => context.openRate(deal.id),
            ),
          ],
        ),
      ],
      if (ratings != null &&
          !ratings.isUnavailable &&
          !ratings.isActionable) ...[
        const SizedBox(height: AppSpace.md),
        _RatingSection(deal: deal, isSender: isSender),
      ],
      if (dispute != null && !dispute.isActive) ...[
        const SizedBox(height: AppSpace.md),
        _ClosedDisputeRow(dispute: dispute, isSender: isSender),
      ],
      const SizedBox(height: AppSpace.md),
      _DetailsCard(deal: deal, isSender: isSender),
    ];
  }

  Widget? _peopleCard(
    BuildContext context,
    Deal deal, {
    required bool isSender,
  }) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final recipient = deal.recipient;
    final route = deal.route;
    final journeyId = route?.journeyId;
    final first = route?.legs.firstOrNull;
    final last = route?.legs.lastOrNull;
    final departedAt = first == null
        ? null
        : legTime(first, deal.tracking, ProgressKind.departed);
    final from = endpointCity(first?.origin);
    final to = endpointCity(last?.destination);
    final rows = <Widget>[
      if (PersonRow.shows(deal))
        _CounterpartyRow(deal: deal, isSender: isSender),
      if (isSender && deal.isFunded && recipient != null && recipient.recorded)
        AppRow(
          icon: Icons.person_outline_rounded,
          title: (recipient.fullName ?? '').trim().isNotEmpty
              ? l.dealRecipientReceives(recipient.fullName!.trim())
              : l.recipientSectionTitle,
          subtitle: (recipient.email ?? '').trim().isNotEmpty
              ? recipient.email!.trim()
              : (recipient.phone ?? '').trim().isNotEmpty
              ? recipient.phone!.trim()
              : null,
          onTap: deal.pickupConfirmedAt == null
              ? () => context.openRecipient(deal.id)
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _RecipientDetailsPage(deal: deal),
                  ),
                ),
        ),
      if (!isSender && journeyId != null)
        AppRow(
          icon: first?.mode.icon ?? Icons.flight_takeoff_rounded,
          title: l.dealYourTrip,
          subtitle: [
            if (from.isNotEmpty && to.isNotEmpty) routeWords(locale, from, to),
            if (departedAt != null)
              LocaleFormats.dayMonth(
                locale,
                departedAt,
                zone: first?.origin?.timeZone,
              ),
          ].join(', '),
          onTap: () => context.openJourney(journeyId),
        ),
      // The traveler only learns that a recipient exists (and after pickup
      // their name), never their email or phone.
      if (!isSender && deal.isFunded && recipient != null && recipient.recorded)
        AppRow(
          icon: Icons.person_outline_rounded,
          title: (recipient.fullName ?? '').trim().isEmpty
              ? l.recipientRecordedForTraveler
              : l.dealRecipientReceives(recipient.fullName!.trim()),
        ),
    ];
    if (rows.isEmpty) return null;
    return AppRowCard(children: rows);
  }
}

/// The route card: first leg's origin/departure to last leg's
/// destination/arrival, each on its own city's clock.
class _TripCard extends StatelessWidget {
  const _TripCard({required this.deal, required this.route});

  final Deal deal;
  final DealRoute route;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final first = route.legs.first;
    final last = route.legs.last;
    final departedAt =
        legTime(first, deal.tracking, ProgressKind.departed) ?? first.departAt;
    final arrivedAt =
        legTime(last, deal.tracking, ProgressKind.arrived) ?? last.arriveAt;
    TripEnd end(DealRouteEndpoint? place, DateTime? at) => TripEnd(
      place: endpointCity(place),
      countryCode: place?.countryCode,
      time: at == null
          ? null
          : LocaleFormats.time(locale, at, zone: place?.timeZone),
      note: at == null
          ? null
          : LocaleFormats.dayMonth(locale, at, zone: place?.timeZone),
    );
    return AppCard(
      child: TripTimes(
        mode: first.mode,
        from: end(first.origin, departedAt),
        to: end(last.destination, arrivedAt),
      ),
    );
  }
}

/// Four-stage summary built solely from server instants.
class _RailCard extends StatelessWidget {
  const _RailCard({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final pickedUp = deal.pickupConfirmedAt != null;
    final delivered = deal.deliveryConfirmedAt != null;
    final payoutPaid =
        deal.payoutSummary?.displayState == PayoutDisplayState.paid ||
        deal.protection?.payout?.status == PayoutStatus.paid;
    final mode = deal.route?.legs.firstOrNull?.mode;
    final transitIcon = switch (mode) {
      TransportMode.drive => Icons.directions_car_filled_rounded,
      TransportMode.sea => Icons.directions_boat_filled_rounded,
      _ => Icons.flight_rounded,
    };
    final senderName = firstNameOf(deal.counterparty?.name);
    final paidBy = senderName.isEmpty
        ? l.dealRailPaid
        : l.dealRailPaidBy(senderName);

    final (done, moving, steps) = isSender
        ? (
            delivered ? 4 : (pickedUp ? 2 : 1),
            !delivered && pickedUp && !deal.hasActiveDispute,
            [
              RailStep(label: l.dealRailPaid),
              RailStep(label: l.dealRailPickedUp),
              RailStep(label: l.parcelRailOnTheWay, activeIcon: transitIcon),
              RailStep(label: l.parcelRailDelivered),
            ],
          )
        : (
            payoutPaid ? 4 : (delivered ? 3 : (pickedUp ? 2 : 1)),
            !payoutPaid && delivered && !deal.hasActiveDispute,
            [
              RailStep(label: paidBy),
              RailStep(label: l.dealRailPickedUp),
              RailStep(label: l.parcelRailDelivered),
              RailStep(
                label: l.dealRailMoneyToYou,
                activeIcon: Icons.schedule_rounded,
              ),
            ],
          );

    return AppCard(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: StepRail(steps: steps, done: done, moving: moving),
      ),
    );
  }
}

/// The other person's row with optional rating and a trailing chat button.
class _CounterpartyRow extends StatelessWidget {
  const _CounterpartyRow({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final person = deal.counterparty;
    final name = person?.name.trim() ?? '';
    final role = isSender ? l.dealYourTraveler : l.dealYourSender;
    final profileId = person?.publicProfileId ?? '';
    final matchId = deal.matchId;
    final rating = person?.rating;
    final hasScore = rating != null && rating.hasScore;

    return AppRow(
      leading: AppAvatar(
        initials: initialsFor(name),
        name: name,
        photo: person?.photo,
        isVerified: person?.identityVerified ?? false,
      ),
      title: name.isEmpty ? role : name,
      subtitle: hasScore ? null : (name.isEmpty ? null : role),
      detail: hasScore
          ? Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpace.xs,
              children: [
                if (name.isNotEmpty)
                  Text(
                    '$role ·',
                    style: text.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                Icon(
                  Icons.star_rounded,
                  size: AppIconSize.small,
                  color: c.star,
                ),
                Text(
                  formatRating(context, rating.average!),
                  style: text.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ],
            )
          : null,
      trailing: matchId == null
          ? const SizedBox.shrink()
          : AppIconButton(
              icon: Icons.chat_bubble_outline_rounded,
              tone: c.info,
              label: l.dealOpenChat,
              onPressed: () => context.openChatThread(matchId, dealId: deal.id),
            ),
      onTap: profileId.isEmpty ? null : () => context.openPerson(profileId),
    );
  }
}

/// Whether money went back, so the agreed amounts are no longer what is paid.
bool _endedWithoutDelivery(Deal deal) =>
    deal.status == DealStatus.cancelled ||
    deal.status == DealStatus.expired ||
    deal.status == DealStatus.refunded ||
    deal.status == DealStatus.partiallyRefunded;

/// Sender's navy card: only what they pay/paid, never fees or traveler pay.
class _SenderMoneyHero extends StatelessWidget {
  const _SenderMoneyHero({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final total = deal.terms?.totalFor(MoneyPerspective.sender);
    if (total == null) return const SizedBox.shrink();

    final endsAt = deal.protection?.protectionEndsAt ?? deal.protectionEndsAt;
    final closed = _endedWithoutDelivery(deal);

    final dispute = deal.dispute;
    final String? caption;
    if (!deal.isFunded) {
      // The status notice right above already says what to pay.
      caption = null;
    } else if (deal.hasActiveDispute) {
      // Avoid repeating the dispute banner verbatim when it is shown above.
      caption = dispute != null && dispute.isActive ? null : l.payoutFrozenBody;
    } else if (closed) {
      caption = null;
    } else if (deal.status == DealStatus.completed) {
      caption = l.dealExplainCompleted;
    } else if (endsAt != null) {
      caption = l.protectionSenderBody(LocaleFormats.dateTime(locale, endsAt));
    } else {
      caption = l.dealSenderHeldCaption;
    }

    return MoneyHero(
      amount: total,
      label: deal.isFunded ? l.offerYouPaid : l.moneyYouPay,
      side: MoneySide.pays,
      caption: caption,
    );
  }
}

/// Traveler's navy card: only what they get, in EUR (with local estimate) or
/// exact DZD when settled in dinars, plus a true state caption and Boost note.
class _TravelerMoneyHero extends StatelessWidget {
  const _TravelerMoneyHero({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final summary = deal.payoutSummary;
    final legacy = deal.protection?.payout;
    final closed = _endedWithoutDelivery(deal);
    final amount =
        (closed ? null : deal.terms?.totalFor(MoneyPerspective.traveler)) ??
        summary?.canonicalEurAmount ??
        legacy?.amount;
    if (amount == null) return const SizedBox.shrink();

    final dzdAmount = summary?.dzdAmount;
    final isDzd = dzdAmount != null && dzdAmount > 0;
    final boost = closed ? null : deal.terms?.boostTravelerBonus;
    final frozen =
        deal.hasActiveDispute ||
        legacy?.status == PayoutStatus.frozen ||
        summary?.blockingReason == 'dispute_active';
    final releaseDate =
        deal.protection?.payoutFloor?.payoutEligibleFrom ??
        deal.protection?.protectionEndsAt ??
        deal.protectionEndsAt ??
        summary?.eligibleAt ??
        legacy?.eligibleAt;
    final paidAt = summary?.paidAt ?? legacy?.paidAt;

    final String stateLine;
    if (!deal.isFunded && !closed) {
      stateLine = l.dealTravelerAwaitingPayment;
    } else if (frozen) {
      stateLine = l.payoutFrozenBody;
    } else if (summary?.displayState == PayoutDisplayState.paid ||
        legacy?.status == PayoutStatus.paid) {
      stateLine = paidAt != null
          ? l.dealPayoutPaidOn(LocaleFormats.dateTime(locale, paidAt))
          : l.payoutStatusPaid;
    } else if (summary?.displayState == PayoutDisplayState.sent) {
      stateLine = l.payoutStatusSent;
    } else if (summary?.displayState == PayoutDisplayState.processing ||
        legacy?.status == PayoutStatus.processing) {
      stateLine = l.payoutStatusProcessing;
    } else if (summary?.displayState == PayoutDisplayState.cancelled ||
        legacy?.status == PayoutStatus.cancelled) {
      stateLine = l.payoutStatusCancelled;
    } else if (summary?.displayState == PayoutDisplayState.needsAttention ||
        legacy?.status == PayoutStatus.failed) {
      stateLine =
          payoutBlockingReasonLabel(context, summary?.blockingReason) ??
          l.payoutStatusNeedsAttention;
    } else if (summary?.displayState == PayoutDisplayState.ready ||
        legacy?.status == PayoutStatus.eligible) {
      stateLine = l.payoutStatusReady;
    } else if (summary?.displayState == PayoutDisplayState.releasePending) {
      stateLine = l.payoutStatusReleasePending;
    } else if (releaseDate != null) {
      stateLine = l.dealYouGetOn(LocaleFormats.dateTime(locale, releaseDate));
    } else {
      stateLine = l.deliveryPayoutAfterProtectionPending;
    }

    final caption = [
      stateLine,
      if (boost != null && boost.isPositive)
        l.offerBoostLine(boost.textFor(context, MoneySide.earns)),
    ].join('\n');

    if (isDzd) {
      return MoneyHero.exact(
        amount: Money.minor(dzdAmount, 'DZD', 0),
        label: l.dealYouGet,
        subline: amount.format(locale),
        caption: caption,
      );
    }

    return MoneyHero(
      amount: amount,
      label: l.dealYouGet,
      side: MoneySide.earns,
      caption: caption,
    );
  }
}

class _ClosedDisputeRow extends StatelessWidget {
  const _ClosedDisputeRow({required this.dispute, required this.isSender});

  final DisputeSummary dispute;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final copy = disputeStatusCopy(context, dispute.status);
    final pill = StatusPill(
      label: copy.label,
      tone: copy.tone,
      icon: copy.icon,
      compact: true,
    );
    final beside = hasRoomBeside(context);
    return AppRowCard(
      children: [
        AppRow(
          icon: copy.icon,
          title: l.disputeResolutionTitle,
          subtitle: disputeCategoryLabel(
            context,
            dispute.category,
            viewerIsSender: isSender,
          ),
          detail: beside
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: pill,
                ),
          trailing: beside ? pill : null,
          onTap: () => context.openDispute(dispute.id),
        ),
      ],
    );
  }
}

/// The bottom card: "The parcel", expandable "All the steps", and the tracking
/// number row with copy.
class _DetailsCard extends StatefulWidget {
  const _DetailsCard({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  State<_DetailsCard> createState() => _DetailsCardState();
}

class _DetailsCardState extends State<_DetailsCard> {
  bool _stepsOpen = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final deal = widget.deal;
    final isSender = widget.isSender;
    final route = deal.route;
    final trackingNumber = (deal.trackingNumber ?? '').trim();

    return AppRowCard(
      children: [
        AppRow(
          key: const ValueKey('deal-the-parcel'),
          icon: Icons.inventory_2_outlined,
          title: l.dealTheParcel,
          subtitle: l.dealTheParcelSubtitle,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _DealParcelPage(deal: deal, isSender: isSender),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppRow(
              key: const ValueKey('deal-all-steps'),
              icon: Icons.format_list_bulleted_rounded,
              title: l.dealAllSteps,
              subtitle: l.dealAllStepsSubtitle,
              trailing: Icon(
                _stepsOpen
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                color: context.colors.textTertiary,
              ),
              onTap: () => setState(() => _stepsOpen = !_stepsOpen),
            ),
            if (_stepsOpen)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LifecycleTimeline(
                      steps: _buildSteps(context, deal, isSender: isSender),
                    ),
                    if (route != null && route.legs.isNotEmpty)
                      _TrackingSection(
                        deal: deal,
                        route: route,
                        isSender: isSender,
                      ),
                    if (!isSender) ...[
                      const SizedBox(height: AppSpace.md),
                      _MoneySection(
                        deal: deal,
                        perspective: MoneyPerspective.traveler,
                      ),
                    ],
                    const SizedBox(height: AppSpace.md),
                    _ProtectionSection(deal: deal, isSender: isSender),
                  ],
                ),
              ),
          ],
        ),
        if (trackingNumber.isNotEmpty) CopyRow.trackingNumber(trackingNumber),
      ],
    );
  }
}

/// haptic, RTL-isolation and screen-reader behaviour of `TrackingNumberView`.
class TrackingNumberRow extends StatefulWidget {
  const TrackingNumberRow({required this.number, super.key});

  final String? number;

  @override
  State<TrackingNumberRow> createState() => _TrackingNumberRowState();
}

class _TrackingNumberRowState extends State<TrackingNumberRow> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy(String number) async {
    final l = L.of(context);
    final view = View.maybeOf(context);
    final direction = Directionality.of(context);
    await Clipboard.setData(ClipboardData(text: number));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    if (view != null) {
      unawaited(
        SemanticsService.sendAnnouncement(
          view,
          l.trackingNumberCopied,
          direction,
        ),
      );
    }
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final number = widget.number?.trim();
    if (number == null || number.isEmpty) return const SizedBox.shrink();

    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final spoken = number.replaceAll('-', '').split('').join(' ');

    return ConstrainedBox(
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
                child: Icon(
                  Icons.tag_rounded,
                  size: AppIconSize.large,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Semantics(
                label: '${l.trackingNumberLabel}, $spoken',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            number,
                            maxLines: 1,
                            style: AppTypography.code(
                              color: c.textPrimary,
                              size: AppTypography.body,
                              weight: 600,
                            ).copyWith(letterSpacing: 0.8),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      l.trackingNumberLabel,
                      style: text.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            Semantics(
              button: true,
              label: _copied ? l.actionCopied : l.trackingNumberCopy,
              onTap: () => _copy(number),
              child: ExcludeSemantics(
                child: IconButton(
                  onPressed: () => _copy(number),
                  tooltip: l.trackingNumberCopy,
                  icon: Icon(
                    _copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: AppIconSize.medium,
                    color: _copied ? c.success : c.info,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pushed page for "The parcel": category, weight, products, photo (when the
/// payload provides one), and handover windows/notes.
class _DealParcelPage extends StatelessWidget {
  const _DealParcelPage({required this.deal, required this.isSender});

  final Deal deal;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final route = deal.route;
    final photoId = deal.parcel?.itemPhotoMediaId;
    final requestId = deal.deliveryRequestId;

    return LocalMoney.paid(
      rate: isSender ? deal.paidRate : null,
      child: AppScaffold(
        topBar: AppTopBar(title: l.dealTheParcel, showBack: true),
        body: ListView(
          padding: AppScrollPadding.page(context, top: AppSpace.xs),
          children: [
            if (photoId != null && requestId != null) ...[
              ClipRRect(
                borderRadius: AppRadius.card,
                child: ParcelPhotoHead(
                  requestId: requestId,
                  mediaId: photoId,
                  height: 200,
                  showFailure: true,
                ),
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            _ParcelDetailsSection(deal: deal),
            if (route != null && route.handoverStops.any((s) => s.hasDetail))
              _HandoverDetails(route: route),
          ],
        ),
      ),
    );
  }
}

/// Sender-only full record of the recipient, used once pickup is confirmed and
/// editing is closed. Never opened from the traveler branch.
class _RecipientDetailsPage extends StatelessWidget {
  const _RecipientDetailsPage({required this.deal});

  final Deal deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final recipient = deal.recipient;
    return AppScaffold(
      topBar: AppTopBar(title: l.recipientSectionTitle, showBack: true),
      body: ListView(
        padding: AppScrollPadding.page(context, top: AppSpace.xs),
        children: [
          if (recipient != null && recipient.recorded)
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
                  if (recipient.deliveryNote != null &&
                      recipient.deliveryNote!.isNotEmpty)
                    DetailRow(
                      label: l.requestNoteLabel,
                      value: Text(recipient.deliveryNote!),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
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

class _TrackingSection extends StatelessWidget {
  const _TrackingSection({
    required this.deal,
    required this.route,
    required this.isSender,
  });

  final Deal deal;
  final DealRoute route;
  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final live = deal.tracking.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: isSender ? l.trackingTitle : l.trackingTitleTraveler,
          subtitle: isSender ? l.trackingSubtitle : l.trackingSubtitleTraveler,
        ),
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
        if (live)
          TrackingCard(
            route: route,
            tracking: deal.tracking,
            byYou: !isSender,
            serverTime: deal.serverTime,
          )
        else
          _PlannedRouteLine(route: route),
      ],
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

/// Where and when to meet, as the traveler set it for the two stops this
/// parcel uses. Shown only once the deal is funded: the route this sits under
/// is itself withheld until then, and the server sends the note to no one else.
class _HandoverDetails extends StatelessWidget {
  const _HandoverDetails({required this.route});

  final DealRoute route;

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
    final terms = deal.terms;
    if (terms == null || perspective.isSender) return const SizedBox.shrink();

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

    return Column(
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

    final revealed = ratings.revealedCounterpartRating;
    final title = ratings.isExpired
        ? l.ratingClosedTitle
        : l.ratingSubmittedTitle;
    final body = switch (ratings) {
      _ when ratings.isAwaitingCounterparty => InfoNotice(
        title: title,
        message: l.ratingWaitingForOther,
        icon: Icons.hourglass_top_rounded,
      ),
      _ when ratings.isRevealed => _RevealedRating(rating: revealed),
      _ when ratings.isExpired => InfoNotice(
        title: title,
        message: l.ratingWindowClosed,
        icon: Icons.schedule_rounded,
      ),
      _ => null,
    };
    if (body == null) return const SizedBox.shrink();

    return body;
  }
}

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
