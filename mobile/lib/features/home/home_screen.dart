/// Home.
///
/// One question, asked well: **is anything waiting on me?**
///
/// Top to bottom: the parcel on its way or the trip being made, the two things
/// anyone can always do (send a parcel, travel with one), what needs the
/// person now and what is moving without them. Sending and carrying are two
/// activities of one account; each parcel, trip or delivery decides which side
/// the viewer is on. There is no global role to switch.
///
/// "Needs your attention" is assembled from server booleans — `awaiting_user_id`,
/// `can_submit_*`, `can_rate`, a deal status that needs funding, a request's
/// `deadline_passed`. This screen does not decide that something needs you; it
/// reports that the server said so.
///
/// The page is not a lazy list: every section stays mounted while Home is
/// open, so scrolling back to one never rebuilds it and never re-reads its
/// provider. Pull to refresh re-reads discovery. Someone new, with an account
/// or without one, gets the two actions and How Wassla works. What other
/// people posted is one quiet row away: the travelers, and the parcels.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../core/time/clock.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/icons.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/account.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart';
import '../../domain/journey.dart';
import '../../domain/offer.dart';
import '../../domain/progress.dart';
import '../../domain/public_discovery.dart' show MatchGroup, MatchesForYou;
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../auth/account_name_screen.dart';
import '../auth/guest_states.dart';
import '../common/next_step.dart';
import '../journeys/progress_widgets.dart';
import '../requests/request_labels.dart';
import '../shell/app_shell.dart';
import '../shell/profile_button.dart';
import 'discovery_sections.dart';
import 'home_trip.dart';
import 'setup_prompt.dart';

/// The member's own trip currently under way, if any.
final _underWayTripProvider = Provider.autoDispose<Journey?>((ref) {
  final now = ref.watch(clockProvider)();
  final journeys = ref.watch(myJourneysProvider).value ?? const <Journey>[];
  return journeys.where((j) => isUnderWay(j, now)).firstOrNull;
});

/// Whether the member has nothing going on. Null while that is being read.
final _isNewProvider = Provider.autoDispose<bool?>((ref) {
  final deals = ref.watch(currentDealsProvider).value;
  final requests = ref.watch(myRequestsProvider).value;
  final journeys = ref.watch(myJourneysProvider).value;
  if (deals == null || requests == null || journeys == null) return null;
  return deals.isEmpty &&
      requests.every((r) => r.status.isSettled) &&
      journeys.every((j) => j.status.isFinished);
});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);

    if (account == null) {
      if (ref.watch(isGuestProvider)) return const _GuestHome();
      // Still restoring: the router holds the splash, so this is only a race,
      // and a skeleton keeps it harmless.
      return const AppScaffold(body: SkeletonDetail());
    }

    return AskForNameOnce(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.appName,
          showMark: true,
          actions: const [NotificationBell(), ProfileAvatarButton()],
        ),
        body: RefreshIndicator(
          onRefresh: () async {
            refreshVolatileState(ref);
            refreshDiscovery(ref);
          },
          // Not a lazy list: every section stays mounted while Home is open,
          // so scrolling back to one never rebuilds it and never re-reads its
          // provider. A section that was disposed used to come back as a
          // skeleton of a different height, and the page jumped under the
          // finger. Short on a quiet day, and still pull-to-refresh: the
          // refresh also re-reads every discovery section.
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(
              top: AppSpace.lg,
              bottom: AppScrollPadding.bottomOf(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (account.deletionConfirmedAt != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.gutter,
                      0,
                      AppSpace.gutter,
                      AppSpace.lg,
                    ),
                    child: InfoNotice(
                      title: l.deleteAccountBeingDeletedTitle,
                      message: l.deleteAccountHomeNoticeBody,
                      tone: StatusTone.action,
                      icon: Icons.pending_actions_rounded,
                      actionLabel: l.deleteAccountViewDetails,
                      onAction: () =>
                          context.pushNamed(Routes.profileDeleteAccount),
                    ),
                  ),
                const _HomeCardsSection(),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: AppSpace.gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _PrimaryActions(),
                      _AttentionSection(),
                      _LookAround(),
                      _NewHereSection(),
                      HomeSetupPrompt(),
                      ProfileOptInCard(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Live trips and parcels
// ---------------------------------------------------------------------------

typedef _CardSlot = ({
  int tier,
  bool underWayTrip,
  DateTime? date,
  int order,
  bool readsDetail,
  Widget Function({required bool first, required bool detail}) build,
});

class _HomeCardsSection extends ConsumerWidget {
  const _HomeCardsSection();

  static const _maxCards = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    if (accountId == null) return const SizedBox.shrink();

    final now = ref.watch(clockProvider)();
    final dealsAsync = ref.watch(activeDealsProvider);
    final requests =
        ref.watch(myRequestsProvider).value ?? const <DeliveryRequest>[];
    final journeysAsync = ref.watch(myJourneysProvider);
    final matches = ref.watch(matchesProvider).value ?? const <Match>[];
    final pending = ref.watch(pendingProgressProvider);
    final underWayTrip = ref.watch(_underWayTripProvider);

    final deals = dealsAsync.value ?? const <Deal>[];
    final liveJourneys = [
      for (final j in journeysAsync.value ?? const <Journey>[])
        if (j.status.isLive) j,
    ];
    final liveJourneyIds = {for (final j in liveJourneys) j.id};
    final pendingIds = {for (final q in pending) q.journeyId};
    final senderDealByRequest = <int, Deal>{};
    final dealsByJourney = <int, List<Deal>>{};
    var inPossessionSent = 0;
    for (final deal in deals) {
      final step = dealNextStep(deal, accountId);
      if (step.isSending) {
        if (deal.deliveryRequestId case final id?) {
          senderDealByRequest[id] = deal;
        }
        if (step.stage == DeliveryStage.inPossession) inPossessionSent++;
      } else if (deal.journeyId case final jid?) {
        (dealsByJourney[jid] ??= []).add(deal);
      }
    }

    final slots = <_CardSlot>[];
    var order = 0;
    void addDeal(Deal deal, DeliveryRequest? request, DealNextStep step) {
      final moving = step.stage == DeliveryStage.inPossession;
      final waits =
          step.action != null ||
          (step.isSending && step.stage == DeliveryStage.toCollect);
      slots.add((
        tier: moving ? 0 : (waits ? 1 : 2),
        underWayTrip: false,
        date:
            deal.legs?.firstOrNull?.departAt ??
            request?.deadlineAt ??
            deal.agreedPickupAt,
        order: order++,
        readsDetail: step.isSending && moving,
        build: ({required first, required detail}) => HomeParcelTrip(
          key: ValueKey('home-parcel-${deal.id}'),
          deal: deal,
          request: request,
          alone: inPossessionSent < 2,
          fetchDetail: detail,
          animate: first,
        ),
      ));
    }

    for (final j in liveJourneys) {
      final underWay = isUnderWay(j, now);
      final tripDeals = dealsByJourney[j.id] ?? const <Deal>[];
      final waits =
          pendingIds.contains(j.id) ||
          matches.any(
            (m) => m.journeyId == j.id && m.awaitsViewer(accountId),
          ) ||
          tripDeals.any((d) {
            final s = dealNextStep(d, accountId).stage;
            return s == DeliveryStage.toCollect ||
                s == DeliveryStage.inPossession;
          });
      slots.add((
        tier: underWay ? 0 : (waits ? 1 : 2),
        underWayTrip: underWay,
        date: j.firstDeparture,
        order: order++,
        readsDetail: false,
        build: ({required first, required detail}) => HomeJourneyTrip(
          key: ValueKey('home-trip-${j.id}'),
          journey: j,
          deals: tripDeals,
          underWay: underWay,
          animate: first,
        ),
      ));
    }

    final shownDeals = <int>{};
    for (final r in requests) {
      if (senderDealByRequest[r.id] case final deal?) {
        shownDeals.add(deal.id);
        final step = dealNextStep(deal, accountId);
        if (step.stage != DeliveryStage.issue &&
            step.stage != DeliveryStage.closed) {
          addDeal(deal, r, step);
        }
        continue;
      }
      if (r.status != RequestStatus.awaitingDeposit &&
          r.status != RequestStatus.pendingApproval &&
          r.status != RequestStatus.open) {
        continue;
      }
      final waiting = r.status == RequestStatus.open
          ? _openMatchForRequest(r.id, accountId, matches)
          : null;
      final waits =
          r.status == RequestStatus.awaitingDeposit ||
          r.deadlinePassed ||
          (waiting?.awaitsViewer(accountId) ?? false);
      slots.add((
        tier: waits ? 1 : 2,
        underWayTrip: false,
        date: r.deadlineAt,
        order: order++,
        readsDetail: false,
        build: ({required first, required detail}) => HomeParcelTrip(
          key: ValueKey('home-request-${r.id}'),
          request: r,
          waitingMatch: waiting,
          animate: first,
        ),
      ));
    }

    for (final deal in deals) {
      if (shownDeals.contains(deal.id)) continue;
      final step = dealNextStep(deal, accountId);
      if (step.stage == DeliveryStage.issue ||
          step.stage == DeliveryStage.closed) {
        continue;
      }
      if (!step.isSending &&
          (liveJourneyIds.contains(deal.journeyId) || step.action != null)) {
        continue;
      }
      addDeal(deal, null, step);
    }

    if (slots.isEmpty) {
      final failure = dealsAsync.hasError && !dealsAsync.hasValue
          ? (dealsAsync.error!, () => ref.invalidate(activeDealsProvider))
          : journeysAsync.hasError && !journeysAsync.hasValue
          ? (journeysAsync.error!, () => ref.invalidate(myJourneysProvider))
          : null;
      if (failure != null) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.gutter,
            0,
            AppSpace.gutter,
            AppSpace.gutter,
          ),
          child: InlineFailure(error: failure.$1, onRetry: failure.$2),
        );
      }
      return ref.watch(_isNewProvider) ?? false
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpace.gutter),
              child: _Question(),
            )
          : const SizedBox.shrink();
    }

    slots.sort((a, b) {
      if (a.tier != b.tier) return a.tier.compareTo(b.tier);
      if (a.tier == 0 && a.underWayTrip != b.underWayTrip) {
        return a.underWayTrip ? -1 : 1;
      }
      if (a.date != null && b.date != null) {
        final cmp = a.date!.compareTo(b.date!);
        if (cmp != 0) return cmp;
      } else if (a.date != null || b.date != null) {
        return a.date != null ? -1 : 1;
      }
      return a.order.compareTo(b.order);
    });
    final cards = slots.take(_maxCards).toList(growable: false);
    final detailIndex = cards.indexWhere((card) => card.readsDetail);
    final question = underWayTrip == null
        ? null
        : pending.where((q) => q.journeyId == underWayTrip.id).firstOrNull;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeCardRow(
            children: [
              for (final (i, card) in cards.indexed)
                card.build(first: i == 0, detail: i == detailIndex),
            ],
          ),
          if (underWayTrip != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.gutter),
              child: HomeJourneyWhatsNext(
                journey: underWayTrip,
                deals: dealsByJourney[underWayTrip.id] ?? const <Deal>[],
                question: question,
              ),
            ),
        ],
      ),
    );
  }

  static Match? _openMatchForRequest(
    int requestId,
    int viewerId,
    List<Match> matches,
  ) {
    Match? found;
    for (final m in matches) {
      if (m.parcelId != requestId || m.hasDeal || !m.isSender(viewerId)) {
        continue;
      }
      final offer = m.latestOffer;
      if (offer == null || !offer.status.isOpen) continue;
      if (offer.isAwaiting(viewerId)) return m;
      if (!offer.isAwaiting(m.travelerId)) continue;
      final t = m.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      if (found == null ||
          t.isAfter(
            found.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
          )) {
        found = m;
      }
    }
    return found;
  }
}

/// "Where is your parcel going?", for someone new.
class _Question extends StatelessWidget {
  const _Question();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: Semantics(
      header: true,
      child: Text(
        L.of(context).homeQuestion,
        style: Theme.of(context).textTheme.headlineLarge,
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Primary actions
// ---------------------------------------------------------------------------

class _PrimaryActions extends StatelessWidget {
  const _PrimaryActions();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = MediaQuery.textScalerOf(context).scale(1) > 1.25;
        final send = _ActionTile(
          key: const ValueKey('home-send-action'),
          glyph: WasslaGlyph.send,
          title: l.homeCreateRequest,
          hint: l.homeSendParcelHint,
          sending: true,
          wide: stack,
          onTap: () => context.openRequestCreate(),
        );
        final travel = _ActionTile(
          key: const ValueKey('home-travel-action'),
          glyph: WasslaGlyph.travel,
          title: l.homeTravelAction,
          hint: l.homeTravelHint,
          wide: stack,
          onTap: () => context.openJourneyCreate(),
        );
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              send,
              const SizedBox(height: AppSpace.md),
              travel,
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: send),
              const SizedBox(width: AppSpace.md),
              Expanded(child: travel),
            ],
          ),
        );
      },
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.glyph,
    required this.title,
    required this.hint,
    required this.onTap,
    required this.wide,
    this.sending = false,
    super.key,
  });

  final WasslaGlyph glyph;
  final String title;

  /// Said to a screen reader; the picture and the title say it to the eye.
  final String hint;
  final VoidCallback onTap;

  /// The whole width, icon beside the words, when the text is enlarged.
  final bool wide;

  /// Sending wears the sun, traveling the blue: the two front doors of the
  /// app, told apart at a glance.
  final bool sending;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = sending ? c.onSending : c.onBrand;
    final icon = WasslaIcon(
      glyph,
      size: 30,
      color: ink,
      corner: sending ? c.onBrand : c.accent,
    );
    final words = Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: ink,
        fontWeight: FontWeight.w700,
      ),
    );
    return AppCard(
      onTap: onTap,
      color: sending ? c.sending : c.ocean,
      semanticLabel: '$title. $hint',
      child: ExcludeSemantics(
        child: wide
            ? Row(
                children: [
                  icon,
                  const SizedBox(width: AppSpace.md),
                  Expanded(child: words),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  icon,
                  const SizedBox(height: AppSpace.md),
                  words,
                ],
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Needs your attention
// ---------------------------------------------------------------------------

class _AttentionSection extends ConsumerStatefulWidget {
  const _AttentionSection();

  @override
  ConsumerState<_AttentionSection> createState() => _AttentionSectionState();
}

class _AttentionSectionState extends ConsumerState<_AttentionSection> {
  static const _shown = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final trip = ref.watch(_underWayTripProvider.select((t) => t?.id));
    // The step of the trip on top is asked there.
    final items = [
      for (final item in ref.watch(attentionProvider))
        if (item.question == null || item.question!.journeyId != trip) item,
    ];
    if (items.isEmpty) return const SizedBox.shrink();

    final account = ref.watch(accountProvider);
    final deals = {
      for (final deal
          in ref.watch(currentDealsProvider).value ?? const <Deal>[])
        deal.id: deal,
    };
    final requests = {
      for (final request
          in ref.watch(myRequestsProvider).value ?? const <DeliveryRequest>[])
        request.id: request,
    };
    final visible = _expanded ? items : items.take(_shown);
    final questions = <PendingProgressQuestion>[];
    final rows = <Widget>[];
    for (final item in visible) {
      if (item.question case final question?) {
        questions.add(question);
      } else if (_row(context, l, item, account, deals, requests)
          case final row?) {
        rows.add(row);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: l.homeNeedsAttention),
        if (rows.isNotEmpty) AppRowCard(children: rows),
        for (final (index, question) in questions.indexed) ...[
          if (rows.isNotEmpty || index > 0) const SizedBox(height: AppSpace.md),
          ProgressQuestionCard(
            key: ValueKey('progress-${question.legId}-${question.kind.name}'),
            question: question,
          ),
        ],
        if (items.length > _shown && !_expanded)
          AppButton(
            label: l.homeViewAllAttention(items.length),
            variant: AppButtonVariant.tertiary,
            onPressed: () => setState(() => _expanded = true),
          ),
      ],
    );
  }

  Widget? _row(
    BuildContext context,
    L l,
    AttentionItem item,
    Account? account,
    Map<int, Deal> deals,
    Map<int, DeliveryRequest> requests,
  ) {
    switch (item.reason) {
      case AttentionReason.progressQuestion:
        return null;
      case AttentionReason.offerAwaitingYou:
        final matchId = item.matchId;
        final dealId = item.dealId;
        return _NeedRow(
          title: l.homeAttentionOfferAwaiting,
          actionLabel: l.discoveryViewOffer,
          onAction: matchId != null
              ? () => context.openNegotiation(matchId)
              : dealId != null
              ? () => context.openDeal(dealId)
              : null,
        );
      case AttentionReason.kycRequired:
        if (account == null) return null;
        final pending = account.kycStatus == KycStatus.pending;
        return _NeedRow(
          title: l.homeVerifyIdentityTitle,
          detail: pending ? l.kycPendingBody : l.homeVerifyIdentityBody,
          actionLabel: pending ? null : l.kycStartAction,
          onAction: () => context.openKyc(),
        );
      case AttentionReason.postingPayment || AttentionReason.deadlinePassed:
        final request = requests[item.requestId];
        if (request == null) return null;
        final unpaid = item.reason == AttentionReason.postingPayment;
        return _NeedRow(
          title: unpaid
              ? l.situationPaymentNeeded
              : l.homeDeadlinePassedSituation,
          detail: request.title.trim().isNotEmpty
              ? request.title.trim()
              : itemCategoryLabel(l, request.category),
          from: requestHasRoute(request)
              ? requestPickupLabel(l, request)
              : null,
          to: requestHasRoute(request)
              ? requestDeliveryLabel(l, request)
              : null,
          actionLabel: unpaid ? l.homePayToPublish : l.homeDeadlinePassedAction,
          onAction: () => unpaid
              ? context.openPostingPayment(request.id)
              : context.openRequest(request.id),
        );
      case _:
        final deal = deals[item.dealId];
        if (deal == null || account == null) return null;
        final step = dealNextStep(deal, account.id);
        final action = step.action;
        return _NeedRow(
          title: dealSituation(l, deal, step),
          detail: dealParcelName(l, deal),
          from: deal.pickupCity,
          to: deal.deliveryCity,
          // The title already says what: the button stays short, beside it.
          actionLabel: switch (action) {
            null => null,
            NextAction.confirmCollection ||
            NextAction.confirmDelivery => l.actionConfirm,
            _ => nextActionLabel(l, action),
          },
          onAction: action == null
              ? () => context.openDeal(deal.id)
              : () => openNextAction(context, deal, action),
        );
    }
  }
}

/// One thing to do: what, for which parcel, and its button. The button sits
/// beside the words when it is short enough, under them otherwise.
class _NeedRow extends StatelessWidget {
  const _NeedRow({
    required this.title,
    required this.onAction,
    this.detail,
    this.from,
    this.to,
    this.actionLabel,
  });

  final String title;
  final String? detail;
  final String? from;
  final String? to;

  /// Null opens the row itself.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final label = actionLabel;
    if (label == null) {
      return AppRow(title: title, subtitle: detail, onTap: onAction);
    }
    final from = this.from?.trim() ?? '';
    final to = this.to?.trim() ?? '';
    Widget row([Widget? trailing]) => AppRow(
      title: title,
      subtitle: detail,
      detail: from.isEmpty || to.isEmpty
          ? null
          : InlineRoute(
              stops: [
                InlineRouteStop(label: from),
                InlineRouteStop(label: to),
              ],
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
      trailing: trailing,
    );
    final style = Theme.of(
      context,
    ).filledButtonTheme.style?.textStyle?.resolve(const {});
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: style?.copyWith(fontSize: AppTypography.body),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width + AppSpace.x3l;
    painter.dispose();
    final button = AppButton(
      label: label,
      variant: AppButtonVariant.secondary,
      expand: false,
      onPressed: onAction,
    );
    return LayoutBuilder(
      builder: (context, constraints) => width <= constraints.maxWidth * 0.46
          ? row(button)
          : Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  row(),
                  AppButton(
                    label: label,
                    variant: AppButtonVariant.secondary,
                    onPressed: onAction,
                  ),
                ],
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Someone new, and what others posted
// ---------------------------------------------------------------------------

class _NewHereSection extends ConsumerWidget {
  const _NewHereSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(_isNewProvider) ?? false
      ? const _HowItWorks()
      : const SizedBox.shrink();
}

/// The three things to know, which open the whole story.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    Widget step(WasslaGlyph glyph, String title, String body) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: AppRow(
        leading: WasslaIcon(glyph, size: 29),
        title: title,
        subtitle: body,
      ),
    );
    return InkWell(
      onTap: () => context.openHowItWorks(),
      borderRadius: AppRadius.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: l.guestHowItWorks),
          AppRowCard(
            children: [
              step(WasslaGlyph.parcel, l.homeHowPostTitle, l.homeHowPostBody),
              step(
                WasslaGlyph.handover,
                l.homeHowCarryTitle,
                l.homeHowCarryBody,
              ),
              step(
                WasslaGlyph.delivered,
                l.homeHowCodeTitle,
                l.homeHowCodeBody,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What other people posted: the travelers, and the parcels. Each says so when
/// some of it fits the member's own parcels or trips.
class _LookAround extends ConsumerWidget {
  const _LookAround();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    // A guest has nothing for others to fit.
    final guest = ref.watch(isGuestProvider);
    bool fits(MatchesForYou<MatchGroup>? matches) =>
        matches?.withFits.isNotEmpty ?? false;
    final travelersFit =
        !guest && fits(ref.watch(senderMatchesProvider).ofCurrentAccount.value);
    final parcelsFit =
        !guest &&
        fits(ref.watch(travelerMatchesProvider).ofCurrentAccount.value);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.lg),
      child: AppRowCard(
        children: [
          AppRow(
            icon: Icons.flight_takeoff_rounded,
            title: l.homeLookTravelers,
            subtitle: travelersFit
                ? l.homeLookTravelersFits
                : l.homeLookTravelersHint,
            subtitleColor: travelersFit ? context.colors.success : null,
            onTap: () => context.openBrowseTrips(),
          ),
          AppRow(
            icon: Icons.inventory_2_outlined,
            title: l.homeLookParcels,
            subtitle: parcelsFit
                ? l.homeLookParcelsFits
                : l.homeLookParcelsHint,
            subtitleColor: parcelsFit ? context.colors.success : null,
            onTap: () => context.openBrowseRequests(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Guest
// ---------------------------------------------------------------------------

class _GuestHome extends ConsumerWidget {
  const _GuestHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    return AppScaffold(
      topBar: AppTopBar(
        title: l.appName,
        showMark: true,
        actions: [
          Flexible(
            child: TextButton(
              onPressed: () => openSignIn(context),
              child: Text(
                l.authSignIn,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const ProfileAvatarButton(),
        ],
      ),
      body: SingleChildScrollView(
        padding: AppScrollPadding.page(context),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SignedOutNotice(),
            _Question(),
            _PrimaryActions(),
            _LookAround(),
            _HowItWorks(),
          ],
        ),
      ),
    );
  }
}
