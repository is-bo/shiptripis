/// The notification inbox, reached from the header bell.
///
/// Every row navigates from **structured data** — the dotted channel plus the
/// ids in the payload — resolved by `AppNotification.destination`. No English
/// message string is ever parsed to decide where a tap goes, which is also
/// what lets the whole inbox be translated.
///
/// The newest notice that still waits for the person opens the page: its
/// sentence is the title and its button the one thing to press. Everything
/// else is one list under it.
///
/// Push and WebSocket delivery both reconcile back to this authoritative list.
library;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/sentences.dart';
import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/icons.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../domain/delivery_request.dart';
import '../../domain/json.dart';
import '../../domain/money_perspective.dart';
import '../../domain/notification.dart';
import '../../domain/offer.dart';
import '../../domain/progress.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/formatters.dart';
import '../common/next_step.dart';
import '../journeys/progress_actions.dart';
import '../offers/offer_deadline.dart';
import '../requests/request_labels.dart';
import '../support/support_widgets.dart';

class _Inbox {
  const _Inbox(this.items, this.nextPage, {this.loading = false, this.error});

  final List<AppNotification> items;
  final int? nextPage;
  final bool loading;
  final Object? error;
}

typedef _InboxKey = ({AccountSession session, bool history});

class _InboxController extends AsyncNotifier<_Inbox> {
  _InboxController(this.key);

  final _InboxKey key;
  late CancelToken _cancel;

  @override
  Future<_Inbox> build() {
    final unsubscribe = ref
        .read(liveUpdatesProvider)
        .register(const LiveResource.notifications(), ref.invalidateSelf);
    ref.onDispose(unsubscribe);
    _cancel = cancelOnDispose(ref);
    return _read(ref.watch(notificationRepositoryProvider), 1, const []);
  }

  Future<_Inbox> _read(
    NotificationRepository repo,
    int page,
    List<AppNotification> items,
  ) async {
    final result = await repo.page(
      bucket: key.history ? 'history' : 'active',
      page: page,
      cancelToken: _cancel,
    );
    final seen = {for (final item in items) item.id};
    return _Inbox([
      ...items,
      ...result.items.where((item) => seen.add(item.id)),
    ], result.hasMore ? page + 1 : null);
  }

  Future<void> loadMore() async {
    final current = state.asData?.value;
    final page = current?.nextPage;
    if (state.isLoading || current == null || page == null || current.loading) {
      return;
    }
    final cancel = _cancel;
    state = AsyncData(_Inbox(current.items, page, loading: true));
    _Inbox next;
    try {
      next = await _read(
        ref.read(notificationRepositoryProvider),
        page,
        current.items,
      );
    } on Object catch (error) {
      next = _Inbox(current.items, page, error: error);
    }
    if (!cancel.isCancelled &&
        ref.read(accountSessionProvider) == key.session) {
      state = AsyncData(next);
    }
  }
}

final _notificationsProvider = AsyncNotifierProvider.autoDispose
    .family<_InboxController, _Inbox, _InboxKey>(_InboxController.new);

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key, this.history = false});
  final bool history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final session = ref.watch(accountSessionProvider);
    final query = session == null
        ? null
        : _notificationsProvider((session: session, history: history));
    final page = query == null
        ? const AsyncLoading<_Inbox>()
        : ref.watch(query);
    void loadMore() {
      if (query != null && ref.read(accountSessionProvider) == session) {
        ref.read(query.notifier).loadMore();
      }
    }

    // "Mark all read" is about unread rows in the active inbox, not the bell
    // total: an unread row already in History is not on this screen.
    final unreadActive =
        ref.watch(unreadActiveNotificationsProvider).value ?? 0;
    final inbox = _InboxContext(
      viewerId: ref.watch(accountProvider)?.id,
      deals: ref.watch(currentDealsProvider).value ?? const <Deal>[],
      matches: ref.watch(matchesProvider).value ?? const <Match>[],
      requests:
          ref.watch(myRequestsProvider).value ?? const <DeliveryRequest>[],
      attention: ref.watch(attentionProvider),
    );

    final items = page.value?.items ?? const <AppNotification>[];
    final lead = history ? null : items.where(inbox.needsAction).firstOrNull;

    return AppScaffold(
      topBar: AppTopBar(
        title: history
            ? l.deliveriesFilterHistory
            : lead != null
            ? _Row._describe(l, lead, inbox.resolve(l, lead)).$1
            : l.notificationsTitle,
        showBack: true,
        actions: [
          if (!history)
            IconButton(
              icon: const Icon(Icons.history),
              tooltip: l.deliveriesFilterHistory,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const NotificationsScreen(history: true),
                ),
              ),
            ),
          if (!history && unreadActive > 0)
            TextButton(
              onPressed: () => _markAllRead(context, ref),
              child: Text(l.notificationsMarkAllRead),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(_notificationsProvider)
            ..invalidate(unreadNotificationsProvider)
            ..invalidate(unreadActiveNotificationsProvider);
        },
        child: AsyncView<_Inbox>(
          value: page,
          onRetry: () => ref.invalidate(_notificationsProvider),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonCardList()],
          ),
          data: (data) {
            if (data.items.isEmpty) {
              return ListView(
                padding: AppScrollPadding.page(context),
                children: [
                  AppEmptyState(
                    title: l.notificationsEmptyTitle,
                    body: l.notificationsEmptyBody,
                    icon: Icons.notifications_none_rounded,
                  ),
                ],
              );
            }

            return NotificationListener<ScrollNotification>(
              onNotification: (scroll) {
                if (data.nextPage != null &&
                    data.error == null &&
                    !data.loading &&
                    scroll.metrics.extentAfter < 240) {
                  loadMore();
                }
                return false;
              },
              child: _InboxList(
                data: data,
                lead: lead,
                inbox: inbox,
                onOpen: (item) => _open(context, ref, item),
                onLoadMore: loadMore,
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _markAllRead(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(notificationRepositoryProvider).markAllRead();
    } on Object catch (error) {
      if (!context.mounted) return;
      AppSnack.failure(context, error);
      return;
    }
    if (!context.mounted) return;
    ref
      ..invalidate(_notificationsProvider)
      ..invalidate(unreadNotificationsProvider)
      ..invalidate(unreadActiveNotificationsProvider);
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    AppNotification notification,
  ) async {
    final destination = notification.destination;

    // Marking read is a side effect of opening, not a reason to block on the
    // network: the navigation happens either way.
    if (notification.isUnread) _markReadInBackground(ref, notification.id);

    if (destination == null || !context.mounted) return;
    switch (destination) {
      case OpenChat(:final matchId):
        context.openChatThread(matchId);
      case OpenSupport():
        context.openSupport();
      case OpenMatch(:final matchId):
        context.openNegotiation(matchId);
      case OpenDeal(:final dealId):
        ref.invalidate(dealDetailProvider(dealId));
        context.openDeal(dealId);
      case OpenScheduleChange(:final dealId):
        ref.invalidate(dealScheduleChangeProvider(dealId));
        context.openScheduleChange(dealId);
      case OpenPickup(:final dealId):
        ref.invalidate(dealDetailProvider(dealId));
        context.openPickup(dealId);
      case OpenRequest(:final requestId):
        context.openRequest(requestId);
      case OpenPayments():
        context.pushNamed(Routes.profilePayouts);
      case OpenPayoutDetail(:final reference):
        context.openPayoutDetail(reference);
      case OpenPayoutMethods():
        context.openPayoutMethods();
      case OpenJourney(:final journeyId):
        context.pushNamed(
          Routes.journeyDetail,
          pathParameters: {'id': '$journeyId'},
        );
      case OpenProgressQuestion(:final journeyId, :final legId, :final kind):
        context.openJourneyQuestion(journeyId, legId, kind);
      case OpenDispute(:final disputeId):
        context.pushNamed(
          Routes.disputeDetail,
          pathParameters: {'id': '$disputeId'},
        );
      case OpenKyc():
        context.pushNamed(Routes.kyc);
      case OpenRouteAlert(:final alertId, :final journeyId, :final requestId):
        if (journeyId != null) {
          context.openBrowseTrips(alertId: alertId, focusJourneyId: journeyId);
        } else if (requestId != null) {
          context.openBrowseRequests(
            alertId: alertId,
            focusRequestId: requestId,
          );
        } else {
          context.openRouteAlerts();
        }
      case OpenTravelerInterest(:final requestId, :final journeyId):
        context.openDiscovery(requestId, focusJourneyId: journeyId);
      case OpenRequestFit(:final requestId, :final journeyId):
        context.openBrowseRequests(
          focusRequestId: requestId,
          carryJourneyId: journeyId,
        );
    }
  }

  /// Fire and forget. A failed read-marker is not worth blocking navigation
  /// for, and the badge simply stays until the next refresh.
  void _markReadInBackground(WidgetRef ref, int id) {
    ref
        .read(notificationRepositoryProvider)
        .markRead(id)
        .then((_) {
          // Reading can resolve the underlying action, which moves the row out
          // of Active and into History. Refreshing only the badge left the list
          // showing a row the server no longer counts as active, styled unread.
          ref
            ..invalidate(unreadNotificationsProvider)
            ..invalidate(unreadActiveNotificationsProvider)
            ..invalidate(_notificationsProvider);
        })
        .catchError((Object _) {});
  }
}

class _InboxContext {
  const _InboxContext({
    required this.viewerId,
    required this.deals,
    required this.matches,
    required this.requests,
    required this.attention,
  });

  final int? viewerId;
  final List<Deal> deals;
  final List<Match> matches;
  final List<DeliveryRequest> requests;
  final List<AttentionItem> attention;

  _RowContext resolve(L l, AppNotification n) {
    final viewer = viewerId;
    Deal? deal;
    Match? match;
    DeliveryRequest? request;

    final dealId = n.dealId;
    if (dealId != null) {
      deal = deals.where((row) => row.id == dealId).firstOrNull;
    }
    final matchId = n.matchId;
    if (matchId != null) {
      match = matches.where((row) => row.id == matchId).firstOrNull;
      if (deal == null && match?.dealId != null) {
        final linkedId = match!.dealId!;
        deal = deals.where((row) => row.id == linkedId).firstOrNull;
      }
      deal ??= deals.where((row) => row.matchId == matchId).firstOrNull;
    }
    final requestId = n.parcelId ?? n.requestId;
    if (requestId != null) {
      request = requests.where((row) => row.id == requestId).firstOrNull;
    }
    if (request == null && match != null) {
      request ??= requests
          .where((row) => row.id == match!.parcelId)
          .firstOrNull;
    }
    if (deal != null && deal.deliveryRequestId != null) {
      request ??= requests
          .where((row) => row.id == deal!.deliveryRequestId)
          .firstOrNull;
    }

    String? parcelName;
    String? from;
    String? to;
    if (deal?.parcel != null) {
      parcelName = dealParcelName(l, deal!);
      from = deal.pickupCity;
      to = deal.deliveryCity;
    } else if (request != null) {
      parcelName = _requestParcelName(l, request);
      if (requestHasRoute(request)) {
        from = requestPickupLabel(l, request);
        to = requestDeliveryLabel(l, request);
      }
    } else if (match?.parcel != null) {
      final parcel = match!.parcel!;
      parcelName = parcel.title.trim().isNotEmpty
          ? parcel.title.trim()
          : itemCategoryLabel(l, parcel.category);
      from = parcel.origin?.coarseLabel;
      to = parcel.destination?.coarseLabel;
    }

    String? counterparty;
    if (deal?.counterparty != null) {
      final name = deal!.counterparty!.name.trim();
      if (name.isNotEmpty) counterparty = name;
    } else if (match != null && viewer != null) {
      final name = match.counterpartyName(viewer).trim();
      if (name.isNotEmpty) counterparty = name;
    }
    bool? viewerIsSender;
    if (viewer != null) {
      if (deal != null) {
        viewerIsSender = deal.isSender(viewer);
      } else if (match != null) {
        viewerIsSender = match.isSender(viewer);
      }
    }
    return _RowContext(
      deal: deal,
      match: match,
      category:
          deal?.parcel?.category ??
          request?.category ??
          match?.parcel?.category ??
          ItemCategory.unknown,
      counterparty: counterparty,
      viewerIsSender: viewerIsSender,
      parcelName: parcelName,
      from: from,
      to: to,
    );
  }

  bool needsAction(AppNotification n) {
    bool dealAction() {
      final id = n.dealId;
      if (id == null) return false;
      return attention.any((item) => item.dealId == id);
    }

    bool requestAction() {
      final id = n.parcelId ?? n.requestId;
      if (id == null) return false;
      return attention.any(
        (item) =>
            item.requestId == id &&
            (item.reason == AttentionReason.postingPayment ||
                item.reason == AttentionReason.deadlinePassed),
      );
    }

    return switch (n.channel) {
      NotificationChannel.offerCreated ||
      NotificationChannel.offerUpdated ||
      NotificationChannel.offerEconomicsChanged ||
      NotificationChannel.offerResponseReminder => attention.any(
        (item) =>
            item.reason == AttentionReason.offerAwaitingYou &&
            item.matchId == n.matchId,
      ),
      NotificationChannel.offerAccepted ||
      NotificationChannel.paymentCaptured ||
      NotificationChannel.paymentFailed => dealAction() || requestAction(),
      NotificationChannel.parcelCreated ||
      NotificationChannel.parcelDeadlinePassed => requestAction(),
      NotificationChannel.matchInTransit ||
      NotificationChannel.matchCompleted ||
      NotificationChannel.deliveryCodeAvailable ||
      NotificationChannel.deliveryConfirmed ||
      NotificationChannel.pickupDifference ||
      NotificationChannel.dealUpdated ||
      NotificationChannel.dealCancelled ||
      NotificationChannel.dealProblemReported ||
      NotificationChannel.dealProgressReported ||
      NotificationChannel.disputeOpened ||
      NotificationChannel.disputeResolved => dealAction(),
      NotificationChannel.kycStatusChanged =>
        _kycNeedsAction(n) &&
            attention.any((item) => item.reason == AttentionReason.kycRequired),
      NotificationChannel.journeyLegReminder => attention.any(
        (item) =>
            item.reason == AttentionReason.progressQuestion &&
            item.question?.journeyId == n.journeyId &&
            item.question?.legId == n.legId,
      ),
      _ => false,
    };
  }

  static bool _kycNeedsAction(AppNotification n) {
    final decision =
        (readString(n.payload['outcome']) ??
                readString(n.payload['status']) ??
                '')
            .toLowerCase();
    return decision == 'rejected' || decision == 'resubmission_requested';
  }
}

String _requestParcelName(L l, DeliveryRequest request) =>
    request.title.trim().isNotEmpty
    ? request.title.trim()
    : itemCategoryLabel(l, request.category);

class _RowContext {
  const _RowContext({
    this.deal,
    this.match,
    this.category = ItemCategory.unknown,
    this.counterparty,
    this.viewerIsSender,
    this.parcelName,
    this.from,
    this.to,
  });

  final Deal? deal;
  final Match? match;
  final ItemCategory category;
  final String? counterparty;
  final bool? viewerIsSender;
  final String? parcelName;
  final String? from;
  final String? to;

  bool get hasContextLine =>
      (parcelName?.trim().isNotEmpty ?? false) ||
      ((from?.trim().isNotEmpty ?? false) && (to?.trim().isNotEmpty ?? false));
}

/// The notice that waits, then the others in one card. The card is drawn
/// behind the lazy list, so a long inbox still builds only what shows.
class _InboxList extends StatelessWidget {
  const _InboxList({
    required this.data,
    required this.lead,
    required this.inbox,
    required this.onOpen,
    required this.onLoadMore,
  });

  final _Inbox data;
  final AppNotification? lead;
  final _InboxContext inbox;
  final ValueChanged<AppNotification> onOpen;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final lead = this.lead;
    final rest = [
      for (final item in data.items)
        if (item.id != lead?.id) item,
    ];
    final page = AppScrollPadding.page(context, top: AppSpace.sm);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: page,
          sliver: SliverMainAxisGroup(
            slivers: [
              if (lead != null)
                SliverToBoxAdapter(
                  child: _LeadCard(
                    notification: lead,
                    inbox: inbox,
                    onOpen: () => onOpen(lead),
                  ),
                ),
              if (lead != null && rest.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: AppSpace.xxl,
                      bottom: AppSpace.sm,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        l.notificationsEarlier,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              if (rest.isNotEmpty)
                DecoratedSliver(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: AppRadius.card,
                    border: Border.all(color: c.hairline),
                    boxShadow: context.elevation.card,
                  ),
                  sliver: SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                      vertical: AppSpace.xs,
                    ),
                    sliver: SliverList.separated(
                      itemCount: rest.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: (context, index) => _Row(
                        notification: rest[index],
                        inbox: inbox,
                        onTap: () => onOpen(rest[index]),
                      ),
                    ),
                  ),
                ),
              if (data.loading || data.error != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
                    child: data.loading
                        ? const Center(
                            child: CircularProgressIndicator.adaptive(),
                          )
                        : InlineFailure(error: data.error, onRetry: onLoadMore),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The one notice to answer: which parcel, what it earns when it is an offer
/// to carry, until when, and the button.
class _LeadCard extends StatelessWidget {
  const _LeadCard({
    required this.notification,
    required this.inbox,
    required this.onOpen,
  });

  final AppNotification notification;
  final _InboxContext inbox;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final resolved = inbox.resolve(l, notification);
    final viewer = inbox.viewerId;
    final offer = resolved.match?.latestOffer;
    final asked = offer != null && viewer != null && offer.isAwaiting(viewer)
        ? offer
        : null;
    // Only what the server states the traveler receives.
    final earns = asked != null && resolved.viewerIsSender == false
        ? asked.amountFor(MoneyPerspective.traveler)
        : null;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (resolved.hasContextLine) ...[
            Row(
              children: [
                ParcelThumb(category: resolved.category, size: 64),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (resolved.parcelName case final name?)
                        Text(name.trim(), style: text.titleSmall),
                      _NoticeRoute(resolved),
                      if (earns != null)
                        Text(
                          l.notificationYouEarn(
                            earns.format(Localizations.localeOf(context)),
                          ),
                          style: text.titleSmall?.copyWith(color: c.success),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
          ],
          AppButton(
            label: asked != null
                ? l.notificationSeeAndReply
                : l.notificationSeeIt,
            onPressed: onOpen,
          ),
          if (asked != null && viewer != null) ...[
            const SizedBox(height: AppSpace.md),
            Center(
              child: OfferDeadline(offer: asked, viewerId: viewer),
            ),
          ] else if (notification.createdAt case final sentAt?) ...[
            const SizedBox(height: AppSpace.sm),
            Center(
              child: Text(
                _noticeTime(context, sentAt),
                style: text.bodySmall?.copyWith(color: c.textTertiary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Today, 12:04", and the date before today.
String _noticeTime(BuildContext context, DateTime when) {
  final locale = Localizations.localeOf(context);
  return DateUtils.isSameDay(when.toLocal(), DateTime.now())
      ? L.of(context).notificationToday(LocaleFormats.time(locale, when))
      : LocaleFormats.dateTime(locale, when);
}

class _Row extends StatelessWidget {
  const _Row({
    required this.notification,
    required this.inbox,
    required this.onTap,
  });

  final AppNotification notification;
  final _InboxContext inbox;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final when = notification.createdAt;
    final navigable = notification.destination != null;
    final resolved = inbox.resolve(l, notification);
    final (title, icon) = _describe(l, notification, resolved);
    final actionNeeded = inbox.needsAction(notification);
    final from = resolved.from?.trim() ?? '';
    final to = resolved.to?.trim() ?? '';
    final hasRoute = from.isNotEmpty && to.isNotEmpty;
    final contextText = resolved.hasContextLine
        ? [
            if (resolved.parcelName?.trim().isNotEmpty ?? false)
              resolved.parcelName!.trim(),
            if (hasRoute)
              routeSemanticLabel(
                stops: [
                  InlineRouteStop(label: from),
                  InlineRouteStop(label: to),
                ],
                locale: Localizations.localeOf(context),
              ),
          ].join(' · ')
        : null;
    final name = resolved.counterparty?.trim() ?? '';
    final semantics = [
      title,
      ?contextText,
      if (actionNeeded) l.notificationActionNeeded,
    ].join('. ');

    return Semantics(
      button: navigable,
      label: semantics,
      onTap: navigable ? onTap : null,
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: navigable ? onTap : null,
            borderRadius: AppRadius.rSm,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    child: Center(
                      child:
                          notification.channel ==
                              NotificationChannel.supportMessage
                          ? const SupportAvatar(size: 40)
                          : notification.channel ==
                                    NotificationChannel.chatMessage &&
                                name.isNotEmpty
                          ? AppAvatar(initials: initialsFor(name), name: name)
                          : switch (notification.channel) {
                              NotificationChannel.offerAccepted =>
                                const WasslaIcon(WasslaGlyph.handover),
                              NotificationChannel.parcelCreated =>
                                const WasslaIcon(WasslaGlyph.parcel),
                              NotificationChannel.deliveryConfirmed ||
                              NotificationChannel.matchCompleted =>
                                const WasslaIcon(WasslaGlyph.delivered),
                              NotificationChannel.deliveryCodeAvailable =>
                                const WasslaIcon(WasslaGlyph.code),
                              _ => Icon(
                                icon,
                                size: AppIconSize.large,
                                color: c.textPrimary,
                              ),
                            },
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleSmall),
                        Text(
                          [
                            if (when != null) _noticeTime(context, when),
                            if (resolved.parcelName case final parcel?
                                when parcel.trim().isNotEmpty)
                              parcel.trim(),
                          ].join(' · '),
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        if (actionNeeded)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.xs),
                            child: StatusPill(
                              label: l.notificationActionNeeded,
                              tone: StatusTone.action,
                              icon: Icons.priority_high_rounded,
                              compact: true,
                            ),
                          ),
                        // An unrecognised channel is listed but not tappable,
                        // rather than being dropped or leading nowhere.
                        if (!navigable)
                          Text(
                            l.stateUnexpectedTitle,
                            style: text.labelSmall?.copyWith(
                              color: c.textTertiary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (notification.isUnread) ...[
                    const SizedBox(width: AppSpace.sm),
                    Container(
                      width: AppSpace.sm,
                      height: AppSpace.sm,
                      decoration: BoxDecoration(
                        color: c.attention,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                  if (navigable)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: AppIconSize.large,
                      color: c.textTertiary,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Copy chosen from the channel, payload and the lists already loaded.
  static (String, IconData) _describe(
    L l,
    AppNotification n,
    _RowContext resolved,
  ) {
    final name = resolved.counterparty?.trim();
    final named = name == null || name.isEmpty ? null : name;
    String? status() {
      final raw = readString(n.payload['status'])?.toLowerCase();
      return raw == null || raw.isEmpty ? null : raw;
    }

    return switch (n.channel) {
      NotificationChannel.offerUpdated
          when n.payload['kind'] == 'offer_total_changed' =>
        (l.notificationOfferTotalChanged, Icons.price_change_outlined),
      NotificationChannel.offerCreated => (
        named == null
            ? l.notificationOfferCreated
            : l.offerTravelerHeading(named),
        Icons.swap_horiz_rounded,
      ),
      NotificationChannel.offerUpdated => (
        switch (status()) {
          'expired' => l.notificationOfferExpired,
          'declined' =>
            named == null
                ? l.notificationOfferDeclined
                : l.notificationOfferDeclinedNamed(named),
          'withdrawn' => l.notificationOfferWithdrawn,
          'cancelled' => l.notificationOfferCancelled,
          _ => l.notificationOfferChanged,
        },
        Icons.swap_horiz_rounded,
      ),
      NotificationChannel.offerEconomicsChanged => (
        l.notificationOfferBoostChanged,
        Icons.swap_horiz_rounded,
      ),
      NotificationChannel.offerAccepted => (
        named == null
            ? l.notificationOfferAccepted
            : l.notificationOfferAcceptedNamed(named),
        Icons.handshake_outlined,
      ),
      NotificationChannel.offerResponseReminder => (
        named == null
            ? l.notificationOfferReminder
            : l.notificationOfferReminderNamed(named),
        Icons.hourglass_bottom_rounded,
      ),
      NotificationChannel.paymentCaptured => (
        resolved.deal != null && resolved.viewerIsSender == false
            ? l.notificationPaymentReceived
            : l.notificationPaymentCaptured,
        Icons.credit_card_rounded,
      ),
      NotificationChannel.paymentRefunded => (
        l.notificationPaymentRefunded,
        Icons.currency_exchange_rounded,
      ),
      NotificationChannel.paymentFailed => (
        l.notificationPaymentFailed,
        Icons.credit_card_off_rounded,
      ),
      NotificationChannel.chatMessage => (
        named == null
            ? l.notificationChat
            : personSentence(l.notificationChatFrom(named)),
        Icons.forum_rounded,
      ),
      NotificationChannel.supportMessage => (
        l.notificationSupportMessage,
        Icons.support_agent_rounded,
      ),
      NotificationChannel.parcelCreated => (
        l.notificationParcelCreated,
        Icons.inventory_2_rounded,
      ),
      NotificationChannel.parcelCancelled => (
        n.reason == 'approval_rejected'
            ? l.parcelRejected
            : l.notificationParcelCancelled,
        Icons.inventory_2_rounded,
      ),
      NotificationChannel.parcelDeadlinePassed => (
        l.notificationParcelDeadlinePassed,
        Icons.timer_off_rounded,
      ),
      NotificationChannel.matchInTransit => (
        named != null && resolved.viewerIsSender != false
            ? l.notificationParcelCollectedNamed(named)
            : l.notificationParcelCollected,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.matchCompleted => (
        l.notificationDeliveryComplete,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.deliveryCodeAvailable => (
        l.notificationDeliveryCodeReady,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.deliveryConfirmed => (
        resolved.viewerIsSender == false
            ? l.notificationDeliveryConfirmed
            : l.notificationDelivered,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.pickupDifference => (
        named == null
            ? l.notificationPickupDifference
            : personSentence(l.notificationPickupDifferenceNamed(named)),
        Icons.photo_camera_outlined,
      ),
      NotificationChannel.dealUpdated => (
        l.notificationDealUpdated,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.dealCancelled => (
        l.notificationDealCancelled,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.disputeOpened => (
        named == null
            ? l.notificationDisputeOpened
            : l.notificationDisputeOpenedNamed(named),
        Icons.gavel_outlined,
      ),
      NotificationChannel.disputeResolved => (
        l.notificationDisputeResolved,
        Icons.gavel_outlined,
      ),
      NotificationChannel.kycStatusChanged => (
        _kycTitle(l, n),
        Icons.verified_user_outlined,
      ),
      NotificationChannel.legProofStatusChanged => (
        _ticketTitle(l, n) ?? l.notificationTicketUpdated,
        Icons.verified_user_outlined,
      ),
      NotificationChannel.payoutStatusChanged => (
        _payoutTitle(l, n),
        Icons.account_balance_wallet_outlined,
      ),
      NotificationChannel.discoveryRouteAlert => (
        l.notificationRouteAlert,
        Icons.add_alert_outlined,
      ),
      NotificationChannel.discoveryTravelerInterested => (
        l.notificationTravelerInterested,
        Icons.back_hand_outlined,
      ),
      NotificationChannel.discoveryRequestFitsTrip => (
        l.notificationFitsTrip,
        Icons.inventory_2_outlined,
      ),
      NotificationChannel.dealProgressReported =>
        n.isTravelerEstimate
            ? (
                named == null
                    ? l.notificationProgressEstimate
                    : l.notificationProgressEstimateNamed(named),
                Icons.schedule_rounded,
              )
            : (
                named == null
                    ? l.notificationProgressReported
                    : l.notificationProgressReportedNamed(named),
                Icons.flag_outlined,
              ),
      NotificationChannel.journeyLegReminder => (
        switch ((n.progressKind, n.progressMode)) {
          (final ProgressKind kind, final TransportMode mode) =>
            progressQuestionLabel(l, mode, kind, ''),
          _ => l.notificationLegReminder,
        },
        Icons.flight_takeoff_rounded,
      ),
      NotificationChannel.dealProblemReported => (
        named == null
            ? l.notificationProblemReported
            : l.notificationProblemReportedNamed(named),
        Icons.report_problem_outlined,
      ),
      NotificationChannel.journeyScheduleChangeProposed => (
        l.notificationScheduleChangeProposed,
        Icons.schedule_rounded,
      ),
      NotificationChannel.journeyScheduleChangeAnswered => (
        l.notificationScheduleChangeAnswered,
        Icons.how_to_reg_outlined,
      ),
      NotificationChannel.journeyScheduleChangeApplied => (
        l.notificationScheduleChangeApplied,
        Icons.event_available_outlined,
      ),
      NotificationChannel.journeyScheduleChangeWithdrawn => (
        l.notificationScheduleChangeWithdrawn,
        Icons.event_busy_outlined,
      ),
      NotificationChannel.unknown => (
        l.notificationOther,
        Icons.notifications_none_rounded,
      ),
    };
  }

  static String _kycTitle(L l, AppNotification notification) {
    final decision =
        (readString(notification.payload['outcome']) ??
                readString(notification.payload['status']) ??
                '')
            .toLowerCase();
    return switch (decision) {
      'approved' => l.notificationKycApproved,
      'resubmission_requested' => l.notificationKycResubmit,
      'rejected' => l.notificationKycRejected,
      _ => l.notificationKycUpdated,
    };
  }

  /// "Flight ticket approved" and its siblings, from the mode and decision the
  /// server published. Null when either is missing or unknown, so the row
  /// keeps its generic label.
  static String? _ticketTitle(L l, AppNotification notification) =>
      switch ((notification.ticketMode, notification.ticketDecision)) {
        (TicketMode.flight, TicketDecision.approved) =>
          l.notificationFlightTicketApproved,
        (TicketMode.flight, TicketDecision.rejected) =>
          l.notificationFlightTicketRejected,
        (TicketMode.flight, TicketDecision.resubmissionRequested) =>
          l.notificationFlightTicketResubmit,
        (TicketMode.ferry, TicketDecision.approved) =>
          l.notificationFerryTicketApproved,
        (TicketMode.ferry, TicketDecision.rejected) =>
          l.notificationFerryTicketRejected,
        (TicketMode.ferry, TicketDecision.resubmissionRequested) =>
          l.notificationFerryTicketResubmit,
        _ => null,
      };

  static String _payoutTitle(L l, AppNotification notification) {
    final event = (readString(notification.payload['event']) ?? '')
        .toLowerCase();
    final key = (readString(notification.payload['message_key']) ?? '')
        .toLowerCase();
    return switch (event) {
      'eligible' => l.notificationPayoutReady,
      'setup_required' => l.notificationPayoutSetupNeeded,
      'profile_ready' => l.notificationPayoutMethodReady,
      'profile_needs_attention' => l.notificationPayoutMethodNeedsAttention,
      'needs_attention' => l.notificationPayoutNeedsAttention,
      'processing' => l.notificationPayoutProcessing,
      'sent' => l.notificationPayoutSent,
      'paid' => l.notificationPayoutPaid,
      'returned' => l.notificationPayoutReturned,
      _ => switch (key) {
        'payout.ready' => l.notificationPayoutReady,
        'payout.setup_required' => l.notificationPayoutSetupNeeded,
        'payout.needs_attention' => l.notificationPayoutNeedsAttention,
        'payout.profile_ready' => l.notificationPayoutMethodReady,
        'payout.profile_needs_attention' =>
          l.notificationPayoutMethodNeedsAttention,
        'payout.processing' => l.notificationPayoutProcessing,
        'payout.sent' => l.notificationPayoutSent,
        'payout.paid' => l.notificationPayoutPaid,
        'payout.returned' => l.notificationPayoutReturned,
        _ => l.notificationPayoutUpdated,
      },
    };
  }
}

/// The way of the parcel a notice is about.
class _NoticeRoute extends StatelessWidget {
  const _NoticeRoute(this.resolved);

  final _RowContext resolved;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final from = resolved.from?.trim() ?? '';
    final to = resolved.to?.trim() ?? '';
    if (from.isEmpty || to.isEmpty) return const SizedBox.shrink();
    return InlineRoute(
      stops: [
        InlineRouteStop(label: from),
        InlineRouteStop(label: to),
      ],
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
      arrowColor: c.textTertiary,
    );
  }
}
