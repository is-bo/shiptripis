/// My parcels — everything this account is sending, in one place.
///
/// One card per parcel from posting to completion. Before a traveler is booked
/// the card is the request; after, it is the delivery, and its next step comes
/// from the shared reading in `next_step.dart`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart';
import '../../domain/offer.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import '../auth/guest_states.dart';
import '../common/delivery_card.dart';
import '../common/next_step.dart';
import '../common/status_copy.dart';
import '../requests/request_labels.dart';
import '../shell/app_shell.dart';
import '../shell/profile_button.dart';

enum _Tab { active, history }

class MyParcelsScreen extends ConsumerStatefulWidget {
  const MyParcelsScreen({super.key});

  @override
  ConsumerState<MyParcelsScreen> createState() => _MyParcelsScreenState();
}

class _ParcelEntry {
  const _ParcelEntry({this.request, this.deal});

  final DeliveryRequest? request;
  final Deal? deal;
}

class _MyParcelsScreenState extends ConsumerState<MyParcelsScreen> {
  _Tab _tab = _Tab.active;

  /// How close to the end of the loaded history the next page is requested.
  static const _prefetchWithin = 3;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (ref.watch(isGuestProvider)) {
      return GuestTabScreen(
        title: l.navParcels,
        headline: l.guestParcelsTitle,
        body: l.guestParcelsBody,
        icon: Icons.inventory_2_outlined,
        reason: AccountReason.deliveries,
      );
    }
    final accountId = ref.watch(
      accountProvider.select((account) => account?.id),
    );
    if (accountId == null) {
      return const AppScaffold(body: SkeletonCardList());
    }

    final requests = ref.watch(myRequestsProvider);
    final historyAsync = _tab == _Tab.history
        ? ref.watch(dealHistoryProvider)
        : null;
    final dealsAsync = _tab == _Tab.active
        ? ref.watch(currentDealsProvider)
        : (historyAsync ?? const AsyncLoading<DealHistory>()).whenData(
            (history) => history.deals,
          );
    final matches = _tab == _Tab.active
        ? ref.watch(matchesProvider).value ?? const <Match>[]
        : const <Match>[];

    return AppScaffold(
      topBar: AppTopBar(
        title: l.navParcels,
        actions: const [NotificationBell(), ProfileAvatarButton()],
      ),
      body: RefreshIndicator(
        onRefresh: () async => refreshVolatileState(ref),
        child: _body(
          context,
          l,
          viewerId: accountId,
          requests: requests,
          deals: dealsAsync,
          history: historyAsync?.value,
          matches: matches,
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    L l, {
    required int viewerId,
    required AsyncValue<List<DeliveryRequest>> requests,
    required AsyncValue<List<Deal>> deals,
    required DealHistory? history,
    required List<Match> matches,
  }) {
    if ((!requests.hasValue && requests.hasError) ||
        (!deals.hasValue && deals.hasError)) {
      final error = !requests.hasValue ? requests.error! : deals.error!;
      return ListView(
        padding: AppScrollPadding.page(context),
        children: [
          InlineFailure(
            error: error,
            onRetry: () {
              ref.invalidate(myRequestsProvider);
              ref.invalidate(
                _tab == _Tab.active
                    ? currentDealsProvider
                    : dealHistoryProvider,
              );
            },
          ),
        ],
      );
    }
    if (!requests.hasValue || !deals.hasValue) {
      return ListView(
        padding: AppScrollPadding.page(context),
        children: const [SkeletonCardList()],
      );
    }

    final entries = _entries(
      requests: requests.requireValue,
      deals: deals.requireValue,
      viewerId: viewerId,
      history: _tab == _Tab.history,
    );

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
              if (entries.isEmpty)
                SliverToBoxAdapter(
                  child: _tab == _Tab.active
                      ? AppEmptyState(
                          title: l.parcelsEmptyTitle,
                          body: l.parcelsEmptyBody,
                          icon: Icons.inventory_2_outlined,
                          actionLabel: l.homeCreateRequest,
                          onAction: () => context.openRequestCreate(),
                          secondaryLabel: l.requestFindTravelers,
                          onSecondary: () => context.openBrowseTrips(),
                        )
                      : AppEmptyState(
                          title: l.listHistoryEmptyTitle,
                          body: l.parcelsHistoryEmptyBody,
                          icon: Icons.history_rounded,
                        ),
                )
              else
                SliverList.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    if (history != null &&
                        index >= entries.length - _prefetchWithin) {
                      _maybeLoadMore(history);
                    }
                    final entry = entries[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.md),
                      child: _buildCard(
                        context,
                        l,
                        viewerId: viewerId,
                        entry: entry,
                        matches: matches,
                      ),
                    );
                  },
                ),
              // A person can see who is traveling before they have a parcel.
              if (_tab == _Tab.active && entries.isNotEmpty)
                SliverToBoxAdapter(
                  child: AppButton(
                    label: l.parcelsSeeAllTravelers,
                    variant: AppButtonVariant.tertiary,
                    onPressed: () => context.openBrowseTrips(),
                  ),
                ),
              if (history != null)
                SliverToBoxAdapter(
                  child: _HistoryFooter(
                    history: history,
                    onRetry: () => loadMoreDealHistory(ref),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  void _maybeLoadMore(DealHistory history) {
    if (!history.hasMore ||
        history.loadingMore ||
        history.loadMoreError != null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) loadMoreDealHistory(ref);
    });
  }

  List<_ParcelEntry> _entries({
    required List<DeliveryRequest> requests,
    required List<Deal> deals,
    required int viewerId,
    required bool history,
  }) {
    final senderDeals = deals
        .where((deal) => deal.isSender(viewerId))
        .toList(growable: false);
    final byRequest = <int, Deal>{};
    for (final deal in senderDeals) {
      final requestId = deal.deliveryRequestId;
      if (requestId != null) byRequest[requestId] = deal;
    }
    final requestById = {for (final request in requests) request.id: request};
    final entries = <_ParcelEntry>[];
    final shownRequests = <int>{};

    for (final request in requests) {
      final deal = byRequest[request.id];
      final isHistory = deal != null
          ? deal.status.isFinished
          : request.status.isFinished;
      if (isHistory != history) continue;
      entries.add(_ParcelEntry(request: request, deal: deal));
      shownRequests.add(request.id);
    }
    for (final deal in senderDeals) {
      if (deal.status.isFinished != history) continue;
      final requestId = deal.deliveryRequestId;
      if (requestId != null && shownRequests.contains(requestId)) continue;
      entries.add(
        _ParcelEntry(
          request: requestId == null ? null : requestById[requestId],
          deal: deal,
        ),
      );
      if (requestId != null) shownRequests.add(requestId);
    }
    return entries;
  }

  Widget _buildCard(
    BuildContext context,
    L l, {
    required int viewerId,
    required _ParcelEntry entry,
    required List<Match> matches,
  }) {
    final locale = Localizations.localeOf(context);
    final request = entry.request;
    final deal = entry.deal;
    final category =
        request?.category ?? deal?.parcel?.category ?? ItemCategory.unknown;
    final title = _title(context, l, request, deal, category);
    final hasRequestRoute = request != null && requestHasRoute(request);
    final from = hasRequestRoute
        ? requestPickupLabel(l, request)
        : deal?.pickupCity;
    final to = hasRequestRoute
        ? requestDeliveryLabel(l, request)
        : deal?.deliveryCity;
    final weight = request?.actualWeightKg ?? deal?.parcel?.weightKg;
    final travelerName = _firstName(deal?.counterparty?.name);

    StatusCopy situation;
    ParcelProgress? progress;
    String? actionLabel;
    VoidCallback? onAction;
    VoidCallback onTap;

    if (deal != null) {
      final step = dealNextStep(deal, viewerId);
      final pickupZone =
          request?.pickupPlace?.timeZone ??
          deal.legs?.firstOrNull?.origin?.timeZone;
      final meetBy = deal.agreedPickupAt;
      situation =
          step.action == NextAction.showPickupCode &&
              pickupZone != null &&
              meetBy != null &&
              meetBy.isAfter(DateTime.now())
          ? StatusCopy(
              label: l.parcelMeetBy(
                LocaleFormats.dateTime(locale, meetBy, zone: pickupZone),
              ),
              tone: StatusTone.action,
              icon: Icons.schedule_rounded,
            )
          : dealSituationCopy(l, deal, step);
      final action = step.action;
      if (action != null) {
        actionLabel = nextActionLabel(l, action);
        onAction = () => openNextAction(context, deal, action);
      } else if (step.stage == DeliveryStage.inPossession) {
        actionLabel = l.parcelActionFollow;
        onAction = () => context.openDeal(deal.id);
      }
      progress = ParcelProgress.ofDeal(step);
      onTap = () => context.openDeal(deal.id);
    } else {
      onTap = () => context.openRequest(request!.id);
      if (request!.status == RequestStatus.awaitingDeposit) {
        situation = StatusCopy(
          label: l.parcelNotPaidYet,
          tone: StatusTone.action,
          icon: Icons.credit_card_rounded,
        );
        actionLabel = l.parcelPayToPost;
        onAction = () => context.openPostingPayment(request.id);
      } else if (request.status == RequestStatus.pendingApproval) {
        situation = StatusCopy(
          label: l.parcelApprovalTitle,
          tone: StatusTone.progress,
          icon: Icons.fact_check_outlined,
        );
      } else if (request.status == RequestStatus.open && request.isExpired) {
        situation = StatusCopy(
          label: l.parcelStatusDeadlinePassed,
          tone: StatusTone.action,
          icon: Icons.event_busy_rounded,
        );
        actionLabel = l.parcelActionExtendOrRefund;
        onAction = () => context.openRequest(request.id);
      } else {
        final waiting = request.status == RequestStatus.open
            ? _waitingAsk(request.id, viewerId, matches)
            : null;
        if (request.status == RequestStatus.open) {
          progress = ParcelProgress.searching;
        }
        if (waiting != null) {
          situation = StatusCopy(
            label: personSentence(
              l.parcelStatusWaitingForAnswer(
                waiting.counterpartyName(viewerId),
              ),
            ),
            tone: StatusTone.waiting,
            icon: Icons.hourglass_top_rounded,
          );
        } else if (request.status == RequestStatus.open) {
          final deadline = request.deadlineAt;
          situation = StatusCopy(
            label: deadline == null
                ? l.requestStatusOpen
                : l.parcelDeliverBy(
                    LocaleFormats.dayMonth(
                      locale,
                      deadline,
                      zone: request.deliveryPlace?.timeZone,
                    ),
                  ),
            tone: StatusTone.progress,
            icon: Icons.travel_explore_rounded,
          );
          actionLabel = l.parcelActionFindTravelers;
          onAction = () => context.openDiscovery(request.id);
        } else {
          situation = requestStatusCopy(context, request.status);
        }
      }
    }

    return ParcelCard(
      key: deal != null
          ? ValueKey('parcel-deal-${deal.id}')
          : ValueKey('parcel-request-${request!.id}'),
      title: title,
      category: category,
      requestId: request?.id ?? deal?.deliveryRequestId,
      photoMediaId: request?.itemPhotoMediaId ?? deal?.parcel?.itemPhotoMediaId,
      fromLabel: from,
      toLabel: to,
      fromCountry: request?.pickupPlace?.countryCode ?? deal?.pickupCountryCode,
      toCountry:
          request?.deliveryPlace?.countryCode ?? deal?.deliveryCountryCode,
      weightKg: weight,
      legTime: deal == null ? null : dealLegTimeLabel(context, deal),
      person: travelerName != null
          ? l.homeCounterparty(travelerName)
          : progress == ParcelProgress.searching
          ? l.parcelNoTravelerYet
          : null,
      personRating: deal?.counterparty?.rating,
      personDeliveries: deal?.counterparty?.completedDeliveries,
      personVerified: deal?.counterparty?.identityVerified,
      situation: situation,
      progress: progress,
      actionLabel: actionLabel,
      onAction: onAction,
      onTap: onTap,
    );
  }

  static String _title(
    BuildContext context,
    L l,
    DeliveryRequest? request,
    Deal? deal,
    ItemCategory category,
  ) {
    final requestTitle = request?.title.trim() ?? '';
    if (requestTitle.isNotEmpty) return requestTitle;
    if (request != null && request.products.isNotEmpty) {
      final label = productSnapshotLabel(
        Localizations.localeOf(context),
        request.products.first,
      );
      // Stored labels only: a legacy row with an empty label must not fall
      // back to a raw key such as "box".
      if (label.isNotEmpty) return label;
    }
    if (deal != null) return dealParcelName(l, deal);
    return itemCategoryLabel(l, category);
  }

  static String? _firstName(String? name) {
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    return trimmed.split(RegExp(r'\s+')).first;
  }

  /// A match on this request whose pending ask is waiting for the traveler.
  static Match? _waitingAsk(int requestId, int viewerId, List<Match> matches) {
    Match? found;
    for (final match in matches) {
      if (match.parcelId != requestId ||
          match.hasDeal ||
          !match.isSender(viewerId)) {
        continue;
      }
      final offer = match.latestOffer;
      if (offer == null || !offer.isAwaiting(match.travelerId)) continue;
      if (found == null ||
          (match.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0)).isAfter(
            found.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
          )) {
        found = match;
      }
    }
    return found;
  }
}

class _HistoryFooter extends StatelessWidget {
  const _HistoryFooter({required this.history, required this.onRetry});

  final DealHistory history;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final error = history.loadMoreError;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.sm),
        child: InlineFailure(error: error, onRetry: onRetry),
      );
    }
    if (!history.loadingMore) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      ),
    );
  }
}
