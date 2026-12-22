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
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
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
import '../common/status_copy.dart';
import '../journeys/journey_labels.dart';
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
    final visible = allJourneys
        .where((journey) => journey.status.isFinished == (_tab == _Tab.history))
        .toList(growable: false);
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
                    AppChoice(
                      value: _Tab.active,
                      label: l.deliveriesFilterActive,
                    ),
                    AppChoice(
                      value: _Tab.history,
                      label: l.deliveriesFilterHistory,
                    ),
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
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                      child: ParcelCard(
                        key: ValueKey('carried-deal-${deal.id}'),
                        title: dealParcelName(l, deal),
                        category: deal.parcel?.category ?? ItemCategory.unknown,
                        fromLabel: deal.pickupCity,
                        toLabel: deal.deliveryCity,
                        weightKg: deal.parcel?.weightKg,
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
    final locale = Localizations.localeOf(context);
    final departure = journey.firstDeparture;
    final zone = journey.legs.isEmpty
        ? null
        : journey.legs.first.originPlace?.timeZone;

    var booked = 0;
    var toCollect = 0;
    var inCare = 0;
    for (final deal in deals) {
      if (deal.travelerId != viewerId || deal.journeyId != journey.id) continue;
      final step = dealNextStep(deal, viewerId);
      if (step.stage == DeliveryStage.closed) continue;
      booked++;
      if (step.stage == DeliveryStage.toCollect) toCollect++;
      if (step.stage == DeliveryStage.inPossession) inCare++;
    }
    final asks = matches
        .where(
          (match) =>
              match.journeyId == journey.id && match.awaitsViewer(viewerId),
        )
        .length;

    return TripCard(
      key: ValueKey('trip-${journey.id}'),
      stops: _stops(journey),
      departureLabel: departure == null
          ? null
          : LocaleFormats.dayMonth(locale, departure, zone: zone),
      modes: _modes(journey),
      status: journeyStatusCopy(context, journey.status),
      missing: _missing(l, journey, kycVerified),
      bookedCount: booked,
      toCollectCount: toCollect,
      inCareCount: inCare,
      asksCount: asks,
      actionLabel: l.tripManageAction,
      onAction: () => context.openJourney(journey.id),
      onTap: () => context.openJourney(journey.id),
    );
  }

  /// Every stop of the journey, compact, in travel order.
  static List<InlineRouteStop> _stops(Journey journey) {
    if (journey.legs.isEmpty) {
      return [
        InlineRouteStop(label: journeyStartLabel(journey)),
        InlineRouteStop(label: journeyDestinationLabel(journey)),
      ];
    }
    final stops = <InlineRouteStop>[
      InlineRouteStop(label: legOriginLabel(journey.legs.first)),
    ];
    for (final leg in journey.legs) {
      final origin = legOriginLabel(leg);
      final destination = legDestinationLabel(leg);
      if (stops.last.label != origin) stops.add(InlineRouteStop(label: origin));
      if (stops.last.label != destination) {
        stops.add(InlineRouteStop(label: destination));
      }
    }
    return stops;
  }

  static List<TransportMode> _modes(Journey journey) {
    final present = journey.legs
        .map((leg) => leg.mode)
        .where((mode) => mode != TransportMode.unknown)
        .toSet();
    return [
      for (final mode in const [
        TransportMode.flight,
        TransportMode.sea,
        TransportMode.drive,
      ])
        if (present.contains(mode)) mode,
    ];
  }

  /// What a draft still needs before it can go live.
  static List<({IconData icon, String label})> _missing(
    L l,
    Journey journey,
    bool kycVerified,
  ) {
    if (!journey.status.isEditable) return const [];
    final missing = <({IconData icon, String label})>[];
    if (!kycVerified) {
      missing.add((
        icon: Icons.verified_user_outlined,
        label: l.tripNeedsIdentityCheck,
      ));
    }
    final needProof = journey.legsNeedingProof;
    if (needProof.any((leg) => leg.mode == TransportMode.flight)) {
      missing.add((
        icon: Icons.upload_file_outlined,
        label: l.tripNeedsFlightTicket,
      ));
    }
    if (needProof.any((leg) => leg.mode == TransportMode.sea)) {
      missing.add((
        icon: Icons.upload_file_outlined,
        label: l.tripNeedsFerryTicket,
      ));
    }
    final other = needProof
        .where(
          (leg) =>
              leg.mode != TransportMode.flight && leg.mode != TransportMode.sea,
        )
        .length;
    if (other > 0) {
      missing.add((
        icon: Icons.upload_file_outlined,
        label: l.journeyProofNeeded(other),
      ));
    }
    return missing;
  }
}
