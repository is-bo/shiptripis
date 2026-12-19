/// Home.
///
/// One question, asked well: **is anything waiting on me?**
///
/// Top to bottom: the two things anyone can always do (send a parcel, travel
/// with one), what needs the person now, what is moving without them, and the
/// way into discovery. Sending and carrying are two activities of one account;
/// each parcel, trip or delivery decides which side the viewer is on. There is
/// no global role to switch.
///
/// "Needs your attention" is assembled from server booleans — `awaiting_user_id`,
/// `can_submit_*`, `can_rate`, a deal status that needs funding, a request's
/// `deadline_passed`. This screen does not decide that something needs you; it
/// reports that the server said so.
///
/// The page is not a lazy list: every section stays mounted while Home is
/// open, so scrolling back to one never rebuilds it and never re-reads its
/// provider. Pull to refresh re-reads discovery. A member with an empty account
/// gets the two actions, How Wassla works and Explore, with no empty dashboard
/// sections.
///
/// Without an account Home is the front page: the same actions (which ask for
/// an account first), the public listings and How Wassla works.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/account.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart';
import '../../domain/journey.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../auth/account_name_screen.dart';
import '../auth/guest_states.dart';
import '../common/next_step.dart';
import '../common/parcel_context.dart';
import '../common/status_copy.dart';
import '../discovery/discovery_widgets.dart' show PageGutter;
import '../journeys/progress_widgets.dart';
import '../requests/request_labels.dart';
import '../shell/app_shell.dart';
import '../shell/profile_button.dart';
import 'discovery_sections.dart';
import 'setup_prompt.dart';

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
            // No side gutter here: a horizontal carousel spans the whole width
            // (its own content keeps the gutter), so the page can never clip
            // it at the gutter line. Every other child takes [PageGutter].
            padding: AppScrollPadding.page(context).copyWith(left: 0, right: 0),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageGutter(child: _PrimaryActions()),
                _EmptyAccountHint(),
                _AttentionSection(),
                _InProgressSection(),
                PageGutter(child: HomeSetupPrompt()),
                _ExploreSection(),
                PageGutter(child: ProfileOptInCard()),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
        final stack =
            constraints.maxWidth < 300 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.25;
        final send = _ActionTile(
          key: const ValueKey('home-send-action'),
          icon: Icons.outbox_rounded,
          title: l.homeCreateRequest,
          hint: l.homeSendParcelHint,
          sending: true,
          onTap: () => context.openRequestCreate(),
        );
        final travel = _ActionTile(
          key: const ValueKey('home-travel-action'),
          icon: Icons.luggage_rounded,
          title: l.homeTravelAction,
          hint: l.homeTravelHint,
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
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
    this.sending = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;

  /// Sending wears the sun, traveling the carrying navy: the two front doors
  /// of the app, told apart at a glance.
  final bool sending;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final fill = sending ? c.sending : c.carrying;
    final ink = sending ? c.onSending : c.onCarrying;
    return AppCard(
      onTap: onTap,
      color: fill,
      semanticLabel: '$title. $hint',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: ink.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: AppIconSize.large, color: ink),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            title,
            style: text.titleMedium?.copyWith(
              color: ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            hint,
            style: text.bodySmall?.copyWith(color: ink.withValues(alpha: 0.82)),
          ),
        ],
      ),
    );
  }
}

/// How Wassla works, shown when a member has nothing live yet.
class _EmptyAccountHint extends ConsumerWidget {
  const _EmptyAccountHint();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final deals = ref.watch(currentDealsProvider);
    final requests = ref.watch(myRequestsProvider);
    final journeys = ref.watch(myJourneysProvider);
    final loaded = deals.hasValue && requests.hasValue && journeys.hasValue;
    if (!loaded) return const SizedBox.shrink();
    final hasActivity =
        deals.requireValue.isNotEmpty ||
        requests.requireValue.any((r) => !r.status.isSettled) ||
        journeys.requireValue.any((j) => !j.status.isFinished);
    if (hasActivity) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: PageGutter(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppButton(
            label: l.guestHowItWorks,
            variant: AppButtonVariant.tertiary,
            expand: false,
            onPressed: () => context.openHowItWorks(),
          ),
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
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final items = ref.watch(attentionProvider);
    if (items.isEmpty) return const SizedBox.shrink();

    final account = ref.watch(accountProvider);
    final accountId = account?.id;
    final deals = {
      for (final deal in ref.watch(currentDealsProvider).value ?? const [])
        deal.id: deal,
    };
    final requests = {
      for (final request in ref.watch(myRequestsProvider).value ?? const [])
        request.id: request,
    };
    final visible = _expanded || items.length <= 3
        ? items
        : items.take(3).toList(growable: false);

    return PageGutter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: l.homeNeedsAttention),
          for (final (index, item) in visible.indexed) ...[
            _AttentionCard(
              item: item,
              lead: index == 0,
              account: account,
              accountId: accountId,
              deal: item.dealId == null ? null : deals[item.dealId],
              request: item.requestId == null ? null : requests[item.requestId],
            ),
            const SizedBox(height: AppSpace.md),
          ],
          if (items.length > 3 && !_expanded)
            AppButton(
              label: l.homeViewAllAttention(items.length),
              variant: AppButtonVariant.tertiary,
              onPressed: () => setState(() => _expanded = true),
            ),
        ],
      ),
    );
  }
}

class _AttentionCard extends StatelessWidget {
  const _AttentionCard({
    required this.item,
    required this.lead,
    required this.account,
    required this.accountId,
    required this.deal,
    required this.request,
  });

  final AttentionItem item;

  /// The most urgent card keeps the one ink button on the page.
  final bool lead;
  final Account? account;
  final int? accountId;
  final Deal? deal;
  final DeliveryRequest? request;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (item.reason == AttentionReason.progressQuestion) {
      final question = item.question;
      if (question == null) return const SizedBox.shrink();
      return ProgressQuestionCard(
        key: ValueKey('progress-${question.legId}-${question.kind.name}'),
        question: question,
      );
    }
    if (item.reason == AttentionReason.offerAwaitingYou) {
      return _OfferAttentionCard(item: item, lead: lead);
    }
    if (item.reason == AttentionReason.kycRequired) {
      final current = account;
      if (current == null) return const SizedBox.shrink();
      return _KycAttentionCard(account: current, lead: lead);
    }
    if (item.reason == AttentionReason.postingPayment ||
        item.reason == AttentionReason.deadlinePassed) {
      final parcel = request;
      if (parcel == null) return const SizedBox.shrink();
      return _RequestAttentionCard(
        request: parcel,
        lead: lead,
        situation: item.reason == AttentionReason.postingPayment
            ? l.situationPaymentNeeded
            : l.homeDeadlinePassedSituation,
        actionLabel: item.reason == AttentionReason.postingPayment
            ? l.homePayToPublish
            : l.homeDeadlinePassedAction,
        onOpen: () => item.reason == AttentionReason.postingPayment
            ? context.openPostingPayment(parcel.id)
            : context.openRequest(parcel.id),
      );
    }
    final currentDeal = deal;
    if (currentDeal == null || accountId == null) {
      return const SizedBox.shrink();
    }
    return _DealAttentionCard(
      deal: currentDeal,
      viewerId: accountId!,
      lead: lead,
    );
  }
}

/// The route of a deal or request, with the arrow mirroring in Arabic.
Widget? _inlineRoute(
  BuildContext context,
  String from,
  String to, {
  TextStyle? style,
}) {
  final stops = [
    if (from.trim().isNotEmpty) InlineRouteStop(label: from.trim()),
    if (to.trim().isNotEmpty) InlineRouteStop(label: to.trim()),
  ];
  if (stops.length < 2) return null;
  return InlineRoute(
    stops: stops,
    style:
        style ??
        Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.colors.textSecondary),
  );
}

class _DealAttentionCard extends StatelessWidget {
  const _DealAttentionCard({
    required this.deal,
    required this.viewerId,
    required this.lead,
  });

  final Deal deal;
  final int viewerId;
  final bool lead;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final step = dealNextStep(deal, viewerId);
    final route = _inlineRoute(
      context,
      deal.pickupCity ?? '',
      deal.deliveryCity ?? '',
    );
    final counterparty = deal.counterparty?.name.trim() ?? '';

    final situation = dealSituationCopy(l, deal, step);
    return AppCard(
      rail: step.isSending ? c.sending : c.carrying,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PerspectiveTag(sending: step.isSending),
          const SizedBox(height: AppSpace.sm),
          Text(
            dealParcelName(l, deal),
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (route != null) ...[const SizedBox(height: AppSpace.xs), route],
          if (counterparty.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              l.homeCounterparty(counterparty),
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: StatusPill(
              label: situation.label,
              tone: situation.tone,
              icon: situation.icon,
              compact: true,
            ),
          ),
          if (step.action != null) ...[
            const SizedBox(height: AppSpace.md),
            AppButton(
              label: nextActionLabel(l, step.action!),
              variant: lead
                  ? AppButtonVariant.primary
                  : AppButtonVariant.secondary,
              onPressed: () => openNextAction(context, deal, step.action!),
            ),
          ],
        ],
      ),
    );
  }
}

class _RequestAttentionCard extends StatelessWidget {
  const _RequestAttentionCard({
    required this.request,
    required this.lead,
    required this.situation,
    required this.actionLabel,
    required this.onOpen,
  });

  final DeliveryRequest request;
  final bool lead;
  final String situation;
  final String actionLabel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final title = request.title.trim().isNotEmpty
        ? request.title.trim()
        : itemCategoryLabel(l, request.category);
    final route = requestHasRoute(request)
        ? _inlineRoute(
            context,
            requestPickupLabel(l, request),
            requestDeliveryLabel(l, request),
          )
        : null;

    return AppCard(
      rail: c.sending,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PerspectiveTag(sending: true),
          const SizedBox(height: AppSpace.sm),
          Text(
            title,
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (route != null) ...[
            const SizedBox(height: AppSpace.xs),
            route,
          ] else ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              l.requestRouteNotRecorded,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: StatusPill(
              label: situation,
              tone: StatusTone.action,
              icon: Icons.priority_high_rounded,
              compact: true,
            ),
          ),
          const SizedBox(height: AppSpace.md),
          AppButton(
            label: actionLabel,
            variant: lead
                ? AppButtonVariant.primary
                : AppButtonVariant.secondary,
            onPressed: onOpen,
          ),
        ],
      ),
    );
  }
}

class _OfferAttentionCard extends StatelessWidget {
  const _OfferAttentionCard({required this.item, required this.lead});

  final AttentionItem item;
  final bool lead;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    void open() {
      final matchId = item.matchId;
      final dealId = item.dealId;
      if (matchId != null) {
        context.openNegotiation(matchId);
        return;
      }
      if (dealId != null) {
        context.openDeal(dealId);
      }
    }

    return AppCard(
      accent: StatusTone.action,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.swap_horiz_rounded,
                size: AppIconSize.medium,
                color: c.attention,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: Text(l.homeAttentionOfferAwaiting)),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          AppButton(
            label: l.discoveryViewOffer,
            variant: lead
                ? AppButtonVariant.primary
                : AppButtonVariant.secondary,
            onPressed: (item.matchId != null || item.dealId != null)
                ? open
                : null,
          ),
        ],
      ),
    );
  }
}

class _KycAttentionCard extends StatelessWidget {
  const _KycAttentionCard({required this.account, required this.lead});

  final Account account;
  final bool lead;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final pending = account.kycStatus == KycStatus.pending;

    return AppCard(
      accent: pending ? StatusTone.waiting : StatusTone.action,
      onTap: pending ? () => context.openKyc() : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: AppIconSize.medium,
                color: pending ? c.waiting : c.attention,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  l.homeVerifyIdentityTitle,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            pending ? l.kycPendingBody : l.homeVerifyIdentityBody,
            style: text.bodyMedium,
          ),
          if (!pending) ...[
            const SizedBox(height: AppSpace.md),
            AppButton(
              label: l.kycStartAction,
              variant: lead
                  ? AppButtonVariant.primary
                  : AppButtonVariant.secondary,
              onPressed: () => context.openKyc(),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// In progress
// ---------------------------------------------------------------------------

class _InProgressSection extends ConsumerWidget {
  const _InProgressSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    // Only the id: a profile refresh must not rebuild these rows (K5).
    final accountId = ref.watch(
      accountProvider.select((account) => account?.id),
    );
    if (accountId == null) return const SizedBox.shrink();

    final dealsAsync = ref.watch(activeDealsProvider);
    final journeysAsync = ref.watch(myJourneysProvider);
    final attention = ref.watch(attentionProvider);
    final allDeals = {
      for (final deal in ref.watch(currentDealsProvider).value ?? const [])
        deal.id: deal,
    };
    final attentionDealIds = attention
        .map((item) => item.dealId)
        .whereType<int>()
        .toSet();
    final attentionJourneyIds = {
      for (final item in attention)
        if (item.question != null) item.question!.journeyId,
      for (final dealId in attentionDealIds)
        if (allDeals[dealId]?.journeyId != null) allDeals[dealId]!.journeyId!,
    };

    final deals = dealsAsync.value ?? const <Deal>[];
    final rows = <Widget>[];
    for (final deal in deals) {
      if (attentionDealIds.contains(deal.id)) continue;
      final step = dealNextStep(deal, accountId);
      if (step.action != null ||
          step.stage == DeliveryStage.issue ||
          step.stage == DeliveryStage.closed) {
        continue;
      }
      rows.add(_InProgressDealRow(deal: deal, step: step));
    }
    final journeys = journeysAsync.value ?? const <Journey>[];
    for (final journey in journeys) {
      if (!journey.status.isLive) continue;
      if (attentionJourneyIds.contains(journey.id)) continue;
      final toCollect = deals
          .where(
            (deal) =>
                deal.journeyId == journey.id &&
                dealNextStep(deal, accountId).stage == DeliveryStage.toCollect,
          )
          .length;
      rows.add(
        _InProgressJourneyRow(journey: journey, parcelsToCollect: toCollect),
      );
    }

    if (rows.isEmpty) {
      if (dealsAsync.hasError && !dealsAsync.hasValue) {
        return PageGutter(
          child: InlineFailure(
            error: dealsAsync.error!,
            onRetry: () => ref.invalidate(activeDealsProvider),
          ),
        );
      }
      if (journeysAsync.hasError && !journeysAsync.hasValue) {
        return PageGutter(
          child: InlineFailure(
            error: journeysAsync.error!,
            onRetry: () => ref.invalidate(myJourneysProvider),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    return PageGutter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: l.homeInProgress),
          for (final row in rows.take(3)) ...[
            row,
            const SizedBox(height: AppSpace.md),
          ],
        ],
      ),
    );
  }
}

class _InProgressDealRow extends StatelessWidget {
  const _InProgressDealRow({required this.deal, required this.step});

  final Deal deal;
  final DealNextStep step;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final route = _inlineRoute(
      context,
      deal.pickupCity ?? '',
      deal.deliveryCity ?? '',
    );
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => context.openDeal(deal.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PerspectiveTag(sending: step.isSending),
          const SizedBox(height: AppSpace.xs),
          Text(
            dealParcelName(l, deal),
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (route != null) ...[const SizedBox(height: AppSpace.xs), route],
          const SizedBox(height: AppSpace.xs),
          Text(
            dealSituation(l, deal, step),
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _InProgressJourneyRow extends StatelessWidget {
  const _InProgressJourneyRow({
    required this.journey,
    required this.parcelsToCollect,
  });

  final Journey journey;
  final int parcelsToCollect;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final fromPlace = journey.startPlace?.matchingLocalityName ?? '';
    final from = fromPlace.isNotEmpty
        ? fromPlace
        : journey.startLocation?.coarseLabel ?? '';
    final toPlace = journey.destinationPlace?.matchingLocalityName ?? '';
    final to = toPlace.isNotEmpty
        ? toPlace
        : journey.destinationLocation?.coarseLabel ?? '';
    final route = _inlineRoute(
      context,
      from,
      to,
      style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    );
    final situation = parcelsToCollect > 0
        ? l.homeTripParcelsToCollect(parcelsToCollect)
        : journeyStatusCopy(context, journey.status).label;

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => context.openJourney(journey.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PerspectiveTag(sending: false),
          const SizedBox(height: AppSpace.xs),
          if (route != null)
            route
          else
            Text(
              l.deliveriesJourneysSection,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          const SizedBox(height: AppSpace.xs),
          Text(
            situation,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Explore
// ---------------------------------------------------------------------------

class _ExploreSection extends StatelessWidget {
  const _ExploreSection();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return PageGutter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: l.homeExploreTitle),
          _ExploreRow(
            icon: Icons.flight_takeoff_rounded,
            title: l.requestFindTravelers,
            onTap: () => context.openBrowseTrips(),
          ),
          const SizedBox(height: AppSpace.md),
          _ExploreRow(
            icon: Icons.inventory_2_outlined,
            title: l.homeFindParcels,
            onTap: () => context.openBrowseRequests(),
          ),
          const MatchesSection(),
        ],
      ),
    );
  }
}

class _ExploreRow extends StatelessWidget {
  const _ExploreRow({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpace.minTapTarget),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.md,
        ),
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, size: AppIconSize.medium, color: c.brandStrong),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Text(
                title,
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Icon(
              Icons.chevron_right_rounded,
              size: AppIconSize.medium,
              color: c.textTertiary,
            ),
          ],
        ),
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
      body: RefreshIndicator(
        onRefresh: () async => refreshDiscovery(ref),
        // As on the member's Home: every section stays mounted, so scrolling
        // back to one never reloads it.
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppScrollPadding.page(context).copyWith(left: 0, right: 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageGutter(child: SignedOutNotice()),
              const PageGutter(child: _PrimaryActions()),
              PageGutter(
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppButton(
                      label: l.guestHowItWorks,
                      variant: AppButtonVariant.tertiary,
                      expand: false,
                      onPressed: () => context.openHowItWorks(),
                    ),
                  ),
                ),
              ),
              const _GuestExploreSection(),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuestExploreSection extends StatelessWidget {
  const _GuestExploreSection();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageGutter(child: SectionHeader(title: l.homeExploreTitle)),
        const ListingsSection(isSender: true),
        const ListingsSection(isSender: false),
      ],
    );
  }
}
