/// What senders ask of one trip, and the parcels it could still carry.
///
/// In V1 the **sender proposes first**: a traveler cannot offer on a parcel.
/// They answer the asks here, and may signal interest in the others.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/local_prices.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/discovery.dart';
import '../../domain/money_perspective.dart';
import '../../domain/offer.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../discovery/discovery_actions.dart' show CarryRequestButton;
import '../offers/offer_deadline.dart';
import '../requests/request_labels.dart'
    show itemCategoryLabel, requestWeightLabel;

final _compatibleRequestsProvider = FutureProvider.autoDispose
    .family<DiscoveryResults, int>((ref, journeyId) async {
      final repo = ref.watch(matchingRepositoryProvider);
      return repo.compatibleRequests(
        journeyId: journeyId,
        cancelToken: cancelOnDispose(ref),
      );
    });

/// The asks on [journeyId] whose answer is still open, the ones waiting for
/// [viewerId] first and then the ones that end soonest.
List<Match> openAsks(List<Match> matches, int journeyId, int viewerId) =>
    [
      for (final match in matches)
        if (match.journeyId == journeyId &&
            match.travelerId == viewerId &&
            (match.latestOffer?.status.isOpen ?? false))
          match,
    ]..sort((a, b) {
      final waitingA = a.awaitsViewer(viewerId) ? 0 : 1;
      final waitingB = b.awaitsViewer(viewerId) ? 0 : 1;
      if (waitingA != waitingB) return waitingA.compareTo(waitingB);
      final endA = a.latestOffer?.expiresAt;
      final endB = b.latestOffer?.expiresAt;
      if (endA != null && endB != null) return endA.compareTo(endB);
      return 0;
    });

class TripRequestsPage extends ConsumerWidget {
  const TripRequestsPage({
    required this.journeyId,
    required this.live,
    super.key,
  });

  final int journeyId;

  /// Whether the trip still takes parcels.
  final bool live;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final viewerId = ref.watch(accountProvider.select((a) => a?.id)) ?? 0;
    final matches = ref.watch(matchesProvider);
    final asks = openAsks(
      matches.value ?? const <Match>[],
      journeyId,
      viewerId,
    );

    return AppScaffold(
      topBar: AppTopBar(title: l.tripTabOffers, showBack: true),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(matchesProvider)
            ..invalidate(_compatibleRequestsProvider(journeyId));
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: AppScrollPadding.page(context),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (!matches.hasValue)
                    SliverToBoxAdapter(
                      child: matches.hasError
                          ? InlineFailure(
                              error: matches.error!,
                              onRetry: () => ref.invalidate(matchesProvider),
                            )
                          : const SkeletonCardList(count: 2),
                    )
                  else if (asks.isNotEmpty)
                    SliverList.list(
                      children: [
                        for (final match in asks)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpace.md),
                            child: _AskCard(
                              match: match,
                              viewerId: viewerId,
                              onElapsed: () => ref.invalidate(matchesProvider),
                            ),
                          ),
                      ],
                    )
                  else if (!live)
                    SliverToBoxAdapter(
                      child: AppEmptyState(
                        title: l.offerEmptyTitle,
                        body: l.offerEmptyBody,
                        icon: Icons.handshake_outlined,
                        compact: true,
                      ),
                    ),
                  if (live) ...[
                    _CompatibleRequests(journeyId: journeyId),
                    SliverToBoxAdapter(
                      child: AppButton(
                        label: l.tripFindParcels,
                        icon: Icons.search_rounded,
                        variant: AppButtonVariant.secondary,
                        onPressed: () => context.openBrowseRequests(
                          carryJourneyId: journeyId,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AskCard extends StatelessWidget {
  const _AskCard({
    required this.match,
    required this.viewerId,
    required this.onElapsed,
  });

  final Match match;
  final int viewerId;
  final VoidCallback onElapsed;

  @override
  Widget build(BuildContext context) {
    final offer = match.latestOffer;
    if (offer == null) return const SizedBox.shrink();
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final awaits = match.awaitsViewer(viewerId);
    final senderName = match.counterpartyName(viewerId).trim();
    final parcelTitle = _matchParcelName(l, match);
    final from = match.parcel?.origin?.coarseLabel ?? '';
    final to = match.parcel?.destination?.coarseLabel ?? '';
    final amount = offer.amountFor(MoneyPerspective.traveler);

    return AppCard(
      key: ValueKey('trip-ask-${match.id}'),
      accent: awaits ? StatusTone.action : null,
      onTap: () => context.openNegotiation(match.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              Text(l.offerTravelerHeading(senderName), style: text.titleSmall),
              if (awaits)
                StatusPill(
                  label: l.offerAwaitingYou,
                  tone: StatusTone.action,
                  icon: Icons.reply_rounded,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            parcelTitle,
            style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (from.isNotEmpty && to.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            RouteSummary(
              from: from,
              to: to,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          if (amount != null) ...[
            const SizedBox(height: AppSpace.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.moneyYouReceive,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                MoneyText(
                  amount,
                  side: MoneySide.earns,
                  showEuros: true,
                  semanticPrefix: l.moneyYouReceive,
                  color: c.textPrimary,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          OfferDeadline(
            offer: offer,
            viewerId: viewerId,
            dense: true,
            onElapsed: onElapsed,
          ),
        ],
      ),
    );
  }
}

String _matchParcelName(L l, Match match) {
  final parcel = match.parcel;
  if (parcel == null) return l.parcelFallbackName;
  final title = parcel.title.trim();
  if (title.isNotEmpty) return title;
  return itemCategoryLabel(l, parcel.category);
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
              SectionHeader(title: l.tripOffersCompatibleTitle),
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
              '${pricing!.minimumReward!.textFor(context, MoneySide.earns)}',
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
