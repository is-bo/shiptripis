/// Home.
///
/// One question, asked well: **is anything waiting on me?**
///
/// Everything above the fold answers it. A user who opens this app is almost
/// never browsing — they are checking whether their parcel moved, or whether
/// the person carrying it needs something. So the first section is what needs
/// them, the second is what is already moving, and the third is the standing
/// context (their open requests, or the journeys they have posted).
///
/// Role changes emphasis, not identity. The same account can send and carry;
/// switching the role context reorders this screen and re-points the primary
/// action, and nothing else. There is no second account, no second inbox, and
/// no state that only exists in one role.
///
/// "Needs you" is assembled from server booleans — `awaiting_user_id`,
/// `can_submit_*`, `can_rate`, a deal status that needs funding. This screen
/// does not decide that something needs you; it reports that the server said
/// so.
///
/// Without an account Home is the front page: the same listings and people,
/// a short welcome, and the way in. Posting asks for an account first.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/discovery_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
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
import '../../domain/journey.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../auth/account_name_screen.dart';
import '../auth/guest_states.dart';
import '../common/delivery_card.dart';
import '../common/status_copy.dart';
import '../discovery/discovery_widgets.dart';
import '../journeys/progress_widgets.dart';
import '../requests/request_labels.dart';
import '../shell/app_shell.dart';
import 'discovery_sections.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final role = ref.watch(roleContextProvider);
    final canSwitch = ref.watch(canSwitchRoleProvider);

    if (account == null) {
      if (ref.watch(isGuestProvider)) return _GuestHome(role: role);
      // Still restoring: the router holds the splash, so this is only a race,
      // and a skeleton keeps it harmless.
      return const AppScaffold(body: SkeletonDetail());
    }

    final isSender = role == RoleContext.sender;

    return AskForNameOnce(
      child: AppScaffold(
        topBar: AppTopBar(
          title: isSender ? l.homeSenderGreeting : l.homeTravelerGreeting,
          subtitle: account.fullName.isEmpty ? null : account.fullName,
          actions: const [NotificationBell()],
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
            // No side gutter here: a horizontal row spans the whole width (its
            // own content still keeps the gutter), so the page can never clip
            // it at the gutter line. Every other child is wrapped in
            // [PageGutter].
            padding: AppScrollPadding.pageWithFooter(
              context,
            ).copyWith(left: 0, right: 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (canSwitch) ...[
                  PageGutter(child: _RoleSwitcher(role: role)),
                  const SizedBox(height: AppSpace.lg),
                ],

                if (!isSender && !account.isKycVerified) ...[
                  PageGutter(child: _VerifyIdentityNotice(account: account)),
                  const SizedBox(height: AppSpace.lg),
                ],

                const PageGutter(child: _AttentionSection()),
                const PageGutter(child: _InProgressSection()),

                // Discovery first, then the member's own standing context.
                // Section headers carry their own top gap, so the sections add
                // no SizedBox.
                PageGutter(child: MatchesSection(isSender: isSender)),
                ListingsSection(isSender: isSender),
                PageGutter(
                  child: isSender
                      ? const _MyRequestsSection()
                      : const _MyJourneysSection(),
                ),
                const PageGutter(child: ProfileOptInCard()),
                PeopleSection(isSender: isSender),
              ],
            ),
          ),
        ),
        footer: _PostButton(isSender: isSender),
      ),
    );
  }
}

/// The sun button. Home is the one screen with a single unambiguous marquee
/// action, which is exactly the ration the accent was reserved for. For a
/// guest it is the account moment first, then the same form.
class _PostButton extends StatelessWidget {
  const _PostButton({required this.isSender});

  final bool isSender;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppButton(
      label: isSender ? l.homeCreateRequest : l.homeCreateJourney,
      variant: AppButtonVariant.hero,
      icon: isSender ? Icons.add_rounded : Icons.flight_takeoff_rounded,
      onPressed: () =>
          isSender ? context.openRequestCreate() : context.openJourneyCreate(),
    );
  }
}

// ---------------------------------------------------------------------------
// Guest
// ---------------------------------------------------------------------------

/// Home for someone without an account: the listings and people a member
/// sees, for the side they choose, and the way in. Nothing here is the
/// member's own, so nothing private is read.
class _GuestHome extends ConsumerWidget {
  const _GuestHome({required this.role});

  final RoleContext role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final isSender = role == RoleContext.sender;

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
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => refreshDiscovery(ref),
        // As on the member's Home: every section stays mounted, so scrolling
        // back to one never reloads it.
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          // Rows span the full width, everything else takes the page gutter.
          padding: AppScrollPadding.pageWithFooter(
            context,
          ).copyWith(left: 0, right: 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageGutter(child: SignedOutNotice()),
              const PageGutter(child: _GuestWelcome()),
              const SizedBox(height: AppSpace.lg),
              PageGutter(child: _RoleSwitcher(role: role)),
              ListingsSection(isSender: isSender),
              PeopleSection(isSender: isSender),
            ],
          ),
        ),
      ),
      footer: _PostButton(isSender: isSender),
    );
  }
}

class _GuestWelcome extends StatelessWidget {
  const _GuestWelcome();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.guestWelcomeTitle,
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            l.guestWelcomeBody,
            style: text.bodySmall?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton(
            label: l.guestHowItWorks,
            variant: AppButtonVariant.tertiary,
            expand: false,
            onPressed: () => context.openHowItWorks(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Role
// ---------------------------------------------------------------------------

/// Switches which half of the product this account is looking at.
///
/// Presented as a two-up control rather than a hidden menu item: for an
/// account that does both, the current role changes what the primary button
/// does, and a control that changes the primary button should be visible next
/// to it.
class _RoleSwitcher extends ConsumerWidget {
  const _RoleSwitcher({required this.role});

  final RoleContext role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Semantics(
      label: l.roleSwitchLabel,
      child: Container(
        padding: const EdgeInsets.all(AppSpace.xs),
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: AppRadius.rPill,
          border: Border.all(color: c.hairline),
        ),
        child: Row(
          children: [
            for (final option in RoleContext.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: option == role,
                  label: option == RoleContext.sender
                      ? l.roleSender
                      : l.roleTraveler,
                  onTap: option == role
                      ? null
                      : () =>
                            ref.read(roleContextProvider.notifier).set(option),
                  child: ExcludeSemantics(
                    child: Material(
                      color: option == role
                          ? c.surfaceRaised
                          : Colors.transparent,
                      borderRadius: AppRadius.rPill,
                      child: InkWell(
                        borderRadius: AppRadius.rPill,
                        onTap: option == role
                            ? null
                            : () => ref
                                  .read(roleContextProvider.notifier)
                                  .set(option),
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: AppSpace.minTapTarget,
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                option == RoleContext.sender
                                    ? Icons.outbox_rounded
                                    : Icons.luggage_rounded,
                                size: AppIconSize.small,
                                color: option == role
                                    ? c.brandInk
                                    : c.textTertiary,
                              ),
                              const SizedBox(width: AppSpace.sm),
                              Flexible(
                                child: Text(
                                  option == RoleContext.sender
                                      ? l.roleSender
                                      : l.roleTraveler,
                                  style: text.labelLarge?.copyWith(
                                    color: option == role
                                        ? c.textPrimary
                                        : c.textSecondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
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

class _VerifyIdentityNotice extends StatelessWidget {
  const _VerifyIdentityNotice({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return InfoNotice(
      title: l.homeVerifyIdentityTitle,
      // `kyc_status` collapses "never submitted" and "expired" into one value,
      // so the copy says what to do rather than asserting which happened.
      message: account.kycStatus == KycStatus.pending
          ? l.kycPendingBody
          : l.homeVerifyIdentityBody,
      tone: account.kycStatus == KycStatus.pending
          ? StatusTone.waiting
          : StatusTone.action,
      icon: Icons.verified_user_outlined,
      actionLabel: account.kycStatus == KycStatus.pending
          ? null
          : l.kycStartAction,
      onAction: account.kycStatus == KycStatus.pending
          ? null
          : () => context.openKyc(),
    );
  }
}

// ---------------------------------------------------------------------------
// Needs you
// ---------------------------------------------------------------------------

class _AttentionSection extends ConsumerWidget {
  const _AttentionSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final items = ref.watch(attentionProvider);
    final questions = ref.watch(pendingProgressProvider);
    final deals = ref.watch(currentDealsProvider);

    // While the first load is in flight there is no honest answer to "does
    // anything need you", so the section shows its own shape rather than
    // claiming a calm inbox.
    if (deals.isLoading && !deals.hasValue) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: ''),
          SkeletonCardList(count: 1),
        ],
      );
    }

    if (items.isEmpty && questions.isEmpty) {
      return AppInsetGroup(
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: AppIconSize.medium,
              color: context.colors.success,
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Text(
                l.homeNothingNeedsYou,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: l.homeNeedsYourAction),
        // The traveler's own question comes first: a funded parcel is waiting
        // on the answer.
        for (final question in questions) ...[
          ProgressQuestionCard(
            key: ValueKey('progress-${question.legId}-${question.kind.name}'),
            question: question,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        for (final item in items) ...[
          _AttentionRow(item: item),
          const SizedBox(height: AppSpace.md),
        ],
      ],
    );
  }
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({required this.item});

  final AttentionItem item;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final label = switch (item.reason) {
      AttentionReason.offerAwaitingYou => l.homeAttentionOfferAwaiting,
      AttentionReason.fundingRequired => l.homeAttentionFunding,
      AttentionReason.recipientRequired => l.homeAttentionRecipient,
      AttentionReason.revealPickupCode => l.homeAttentionRevealPickup,
      AttentionReason.submitPickupCode => l.homeAttentionSubmitPickup,
      AttentionReason.revealDeliveryCode => l.homeAttentionRevealDelivery,
      AttentionReason.submitDeliveryCode => l.homeAttentionSubmitDelivery,
      AttentionReason.ratingOpen => l.homeAttentionRating,
    };

    final icon = switch (item.reason) {
      AttentionReason.offerAwaitingYou => Icons.swap_horiz_rounded,
      AttentionReason.fundingRequired => Icons.credit_card_rounded,
      AttentionReason.recipientRequired => Icons.person_add_alt_rounded,
      AttentionReason.revealPickupCode ||
      AttentionReason.revealDeliveryCode => Icons.visibility_rounded,
      AttentionReason.submitPickupCode ||
      AttentionReason.submitDeliveryCode => Icons.dialpad_rounded,
      AttentionReason.ratingOpen => Icons.star_outline_rounded,
    };

    void open() {
      final matchId = item.matchId;
      final dealId = item.dealId;
      if (item.reason == AttentionReason.offerAwaitingYou && matchId != null) {
        context.openNegotiation(matchId);
        return;
      }
      if (dealId != null) context.openDeal(dealId);
    }

    return AppCard(
      onTap: open,
      accent: StatusTone.action,
      semanticLabel: label,
      child: Row(
        children: [
          Icon(icon, size: AppIconSize.medium, color: c.attention),
          const SizedBox(width: AppSpace.md),
          Expanded(child: Text(label, style: text.titleSmall)),
          const SizedBox(width: AppSpace.sm),
          Icon(
            Icons.chevron_right_rounded,
            size: AppIconSize.medium,
            color: c.textTertiary,
          ),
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
    final deals = ref.watch(activeDealsProvider);

    if (accountId == null) return const SizedBox.shrink();

    return AsyncView<List<Deal>>(
      value: deals,
      onRetry: () => ref.invalidate(activeDealsProvider),
      loading: () => const SkeletonCardList(count: 2),
      error: (error) => InlineFailure(
        error: error,
        onRetry: () => ref.invalidate(activeDealsProvider),
      ),
      data: (all) {
        final active = all
            .where(
              (d) =>
                  d.activityState == ActivityState.unknown ||
                  d.activityState == ActivityState.active,
            )
            .toList(growable: false);
        if (active.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: l.homeInProgress,
              actionLabel: active.length > 3 ? l.actionSeeAll : null,
              onAction: active.length > 3 ? () => context.goDeliveries() : null,
            ),
            for (final deal in active.take(3)) ...[
              DeliveryCard(
                deal: deal,
                viewerId: accountId,
                fromLabel: deal.pickupCity,
                toLabel: deal.deliveryCity,
                onTap: () => context.openDeal(deal.id),
              ),
              const SizedBox(height: AppSpace.md),
            ],
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Standing context, per role
// ---------------------------------------------------------------------------

class _MyRequestsSection extends ConsumerWidget {
  const _MyRequestsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final requests = ref.watch(myRequestsProvider);

    return AsyncView(
      value: requests,
      onRetry: () => ref.invalidate(myRequestsProvider),
      loading: () => const SkeletonCardList(count: 2),
      error: (error) => InlineFailure(
        error: error,
        onRetry: () => ref.invalidate(myRequestsProvider),
      ),
      data: (all) {
        // The server projects a request's status from its latest Deal, so
        // "still running" is read from the request itself.
        final live = all
            .where((r) => !r.status.isSettled)
            .toList(growable: false);

        if (live.isEmpty) {
          return _NothingPosted(
            icon: Icons.outbox_rounded,
            title: l.deliveriesSenderSection,
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: l.deliveriesSenderSection,
              actionLabel: l.actionSeeAll,
              onAction: () => context.goDeliveries(),
            ),
            for (final request in live.take(3)) ...[
              _RequestRow(
                title: request.title,
                from: requestPickupLabel(l, request),
                to: requestDeliveryLabel(l, request),
                status: requestStatusCopy(context, request.status),
                onTap: () => context.openRequest(request.id),
              ),
              const SizedBox(height: AppSpace.md),
            ],
          ],
        );
      },
    );
  }
}

/// The member's own section with nothing live under it: the header, then one
/// quiet row saying so. The footer button is the way forward.
class _NothingPosted extends StatelessWidget {
  const _NothingPosted({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title),
        AppInsetGroup(
          child: Row(
            children: [
              Icon(icon, size: AppIconSize.medium, color: c.textTertiary),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  l.homeNoDeliveriesYet,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({
    required this.title,
    required this.from,
    required this.to,
    required this.status,
    required this.onTap,
  });

  final String title;
  final String from;
  final String to;
  final StatusCopy status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              StatusPill(
                label: status.label,
                tone: status.tone,
                icon: status.icon,
                compact: true,
              ),
            ],
          ),
          if (from.isNotEmpty && to.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            RouteSummary(
              from: from,
              to: to,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _MyJourneysSection extends ConsumerWidget {
  const _MyJourneysSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final journeys = ref.watch(myJourneysProvider);

    return AsyncView(
      value: journeys,
      onRetry: () => ref.invalidate(myJourneysProvider),
      loading: () => const SkeletonCardList(count: 2),
      error: (error) => InlineFailure(
        error: error,
        onRetry: () => ref.invalidate(myJourneysProvider),
      ),
      data: (all) {
        final live = all
            .where((j) => !j.status.isFinished)
            .toList(growable: false);

        if (live.isEmpty) {
          return _NothingPosted(
            icon: Icons.luggage_rounded,
            title: l.deliveriesJourneysSection,
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: l.deliveriesJourneysSection,
              actionLabel: l.actionSeeAll,
              onAction: () => context.goDeliveries(),
            ),
            for (final journey in live.take(3)) ...[
              _journeyCard(context, journey),
              const SizedBox(height: AppSpace.md),
            ],
          ],
        );
      },
    );
  }

  Widget _journeyCard(BuildContext context, Journey journey) {
    final locale = Localizations.localeOf(context);
    final departure = journey.firstDeparture;
    return JourneyCard(
      fromLabel: journey.startLocation?.coarseLabel ?? '',
      toLabel: journey.destinationLocation?.coarseLabel ?? '',
      status: journeyStatusCopy(context, journey.status),
      legCount: journey.legs.length,
      capacityKg: journey.narrowestCapacityKg,
      departureLabel: departure == null
          ? null
          : LocaleFormats.dateTime(locale, departure),
      legsNeedingProof: journey.legsNeedingProof.length,
      onTap: () => context.openJourney(journey.id),
    );
  }
}
