/// My trips — the journeys this account has posted and what it is carrying on
/// each of them.
///
/// A trip is a container for its deliveries: the counts on each card come from
/// the member's carrying deals whose `journeyId` is this journey, and the asks
/// waiting for the member come from the matches on it that await them.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../core/time/clock.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart' show TransportMode;
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/journey.dart';
import '../../domain/offer.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../auth/guest_states.dart';
import '../common/delivery_card.dart';
import '../common/trip_card.dart';
import '../common/next_step.dart';
import '../shell/app_shell.dart';
import '../shell/profile_button.dart';

enum _Tab { active, history }

class MyTripsScreen extends ConsumerStatefulWidget {
  const MyTripsScreen({super.key});

  @override
  ConsumerState<MyTripsScreen> createState() => _MyTripsScreenState();
}

class _MyTripsScreenState extends ConsumerState<MyTripsScreen> {
  _Tab _tab = _Tab.active;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (ref.watch(isGuestProvider)) {
      return GuestTabScreen(
        title: l.navTrips,
        headline: l.guestTripsTitle,
        body: l.guestTripsBody,
        icon: Icons.flight_takeoff_outlined,
        reason: AccountReason.postTrip,
      );
    }
    final accountId = ref.watch(
      accountProvider.select((account) => account?.id),
    );
    final kycVerified = ref.watch(
      accountProvider.select((account) => account?.isKycVerified ?? false),
    );
    if (accountId == null) {
      return const AppScaffold(body: SkeletonCardList());
    }

    final journeys = ref.watch(myJourneysProvider);
    final deals = ref.watch(currentDealsProvider);
    final matches = ref.watch(matchesProvider).value ?? const <Match>[];

    return AppScaffold(
      topBar: AppTopBar(
        title: l.navTrips,
        actions: const [NotificationBell(), ProfileAvatarButton()],
      ),
      body: RefreshIndicator(
        onRefresh: () async => refreshVolatileState(ref),
        child: _body(
          context,
          l,
          viewerId: accountId,
          kycVerified: kycVerified,
          journeys: journeys,
          deals: deals,
          matches: matches,
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    L l, {
    required int viewerId,
    required bool kycVerified,
    required AsyncValue<List<Journey>> journeys,
    required AsyncValue<List<Deal>> deals,
    required List<Match> matches,
  }) {
    if ((!journeys.hasValue && journeys.hasError) ||
        (!deals.hasValue && deals.hasError)) {
      final error = !journeys.hasValue ? journeys.error! : deals.error!;
      return ListView(
        padding: AppScrollPadding.page(context),
        children: [
          InlineFailure(
            error: error,
            onRetry: () {
              ref.invalidate(myJourneysProvider);
              ref.invalidate(currentDealsProvider);
            },
          ),
        ],
      );
    }
    if (!journeys.hasValue || !deals.hasValue) {
      return ListView(
        padding: AppScrollPadding.page(context),
        children: const [SkeletonCardList()],
      );
    }

    final allJourneys = journeys.requireValue;
    final allDeals = deals.requireValue;
    final now = ref.read(clockProvider)();
    final visible = [
      for (final journey in allJourneys)
        if (journey.status.isFinished == (_tab == _Tab.history)) journey,
    ];
    // The trip that needs the traveler today comes first; the list keeps the
    // server's order otherwise.
    if (_tab == _Tab.active) {
      visible.sort(
        (a, b) =>
            (tripIsNow(a, now) ? 0 : 1).compareTo(tripIsNow(b, now) ? 0 : 1),
      );
    }
    final unlinked = _tab == _Tab.active
        ? allDeals
              .where(
                (deal) =>
                    deal.travelerId == viewerId &&
                    deal.journeyId == null &&
                    !deal.status.isFinished,
              )
              .toList(growable: false)
        : const <Deal>[];

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: AppScrollPadding.page(context),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: AppSegmentedChoice<_Tab>(
                  selected: _tab,
                  onSelect: (value) => setState(() => _tab = value),
                  options: [
                    AppChoice(value: _Tab.active, label: l.parcelsNow),
                    AppChoice(value: _Tab.history, label: l.parcelsFinished),
                  ],
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.lg)),
              if (visible.isEmpty)
                SliverToBoxAdapter(
                  child: _tab == _Tab.active
                      ? AppEmptyState(
                          title: l.tripsEmptyTitle,
                          body: l.tripsEmptyBody,
                          icon: Icons.flight_takeoff_outlined,
                          actionLabel: l.journeyPostNew,
                          onAction: () => context.openJourneyCreate(),
                          secondaryLabel: l.tripFindParcels,
                          onSecondary: () => context.openBrowseRequests(),
                        )
                      : AppEmptyState(
                          title: l.listHistoryEmptyTitle,
                          body: l.tripsHistoryEmptyBody,
                          icon: Icons.history_rounded,
                        ),
                )
              else
                SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final journey = visible[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                      child: _tripCard(
                        context,
                        l,
                        viewerId: viewerId,
                        kycVerified: kycVerified,
                        journey: journey,
                        deals: allDeals,
                        matches: matches,
                      ),
                    );
                  },
                ),
              if (unlinked.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: SectionHeader(title: l.tripsUnlinkedParcelsTitle),
                ),
                SliverList.builder(
                  itemCount: unlinked.length,
                  itemBuilder: (context, index) {
                    final deal = unlinked[index];
                    final step = dealNextStep(deal, viewerId);
                    final action = step.action;
                    final senderName = deal.counterparty?.name
                        .trim()
                        .split(RegExp(r'\s+'))
                        .first;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                      child: ParcelCard(
                        key: ValueKey('carried-deal-${deal.id}'),
                        title: dealParcelName(l, deal),
                        category: deal.parcel?.category ?? ItemCategory.unknown,
                        requestId: deal.deliveryRequestId,
                        photoMediaId: deal.parcel?.itemPhotoMediaId,
                        fromLabel: deal.pickupCity,
                        toLabel: deal.deliveryCity,
                        fromCountry: deal.pickupCountryCode,
                        toCountry: deal.deliveryCountryCode,
                        weightKg: deal.parcel?.weightKg,
                        legTime: dealLegTimeLabel(context, deal),
                        person: (senderName ?? '').isEmpty
                            ? null
                            : l.homeCounterparty(senderName!),
                        personRating: deal.counterparty?.rating,
                        personDeliveries:
                            deal.counterparty?.completedDeliveries,
                        personVerified: deal.counterparty?.identityVerified,
                        situation: dealSituationCopy(l, deal, step),
                        progress: ParcelProgress.ofDeal(step),
                        actionLabel: action == null
                            ? null
                            : nextActionLabel(l, action),
                        onAction: action == null
                            ? null
                            : () => openNextAction(context, deal, action),
                        onTap: () => context.openDeal(deal.id),
                      ),
                    );
                  },
                ),
              ],
              // A person can look at what is waiting before choosing a trip.
              if (_tab == _Tab.active && visible.isNotEmpty)
                SliverToBoxAdapter(
                  child: AppButton(
                    label: l.tripsSeeAllParcels,
                    variant: AppButtonVariant.tertiary,
                    onPressed: () => context.openBrowseRequests(),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tripCard(
    BuildContext context,
    L l, {
    required int viewerId,
    required bool kycVerified,
    required Journey journey,
    required List<Deal> deals,
    required List<Match> matches,
  }) {
    return TripCard(
      key: ValueKey('trip-${journey.id}'),
      journey: journey,
      parcels: [
        for (final deal in deals)
          if (deal.travelerId == viewerId && deal.journeyId == journey.id)
            if (dealNextStep(deal, viewerId) case final step
                when step.stage != DeliveryStage.closed)
              (deal: deal, step: step),
      ],
      asksCount: matches
          .where(
            (match) =>
                match.journeyId == journey.id && match.awaitsViewer(viewerId),
          )
          .length,
      missing: _missing(l, journey, kycVerified),
    );
  }

  /// What a draft still needs before it can go live.
  static List<String> _missing(L l, Journey journey, bool kycVerified) {
    if (!journey.status.isEditable) return const [];
    final needProof = journey.legsNeedingProof;
    final other = needProof
        .where(
          (leg) =>
              leg.mode != TransportMode.flight && leg.mode != TransportMode.sea,
        )
        .length;
    return [
      if (!kycVerified) l.tripNeedsIdentityCheck,
      if (needProof.any((leg) => leg.mode == TransportMode.flight))
        l.tripNeedsFlightTicket,
      if (needProof.any((leg) => leg.mode == TransportMode.sea))
        l.tripNeedsFerryTicket,
      if (other > 0) l.journeyProofNeeded(other),
    ];
  }
}
