/// The notification inbox, reached from the header bell.
///
/// Every row navigates from **structured data** — the dotted channel plus the
/// ids in the payload — resolved by `AppNotification.destination`. No English
/// message string is ever parsed to decide where a tap goes, which is also
/// what lets the whole inbox be translated.
///
/// Push and WebSocket delivery both reconcile back to this authoritative list.
library;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/live/live_updates.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/notification.dart';
import '../../domain/progress.dart';
import '../../domain/transport_mode.dart';
import '../../l10n/app_localizations.dart';
import '../journeys/progress_actions.dart';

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

    // "Mark all read" is about unread rows, not about the bell total: the
    // badge counts live actions, so gating on it offered the button when
    // everything had already been read and pressing it changed nothing.
    final unreadActive =
        ref.watch(unreadActiveNotificationsProvider).value ?? 0;

    return AppScaffold(
      topBar: AppTopBar(
        title: history ? l.deliveriesFilterHistory : l.notificationsTitle,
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
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppScrollPadding.page(context),
                itemCount:
                    data.items.length +
                    (data.loading || data.error != null ? 1 : 0),
                separatorBuilder: (context, _) =>
                    Divider(height: 1, color: context.colors.hairline),
                itemBuilder: (context, index) {
                  if (index == data.items.length) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.lg,
                      ),
                      child: data.loading
                          ? const Center(
                              child: CircularProgressIndicator.adaptive(),
                            )
                          : InlineFailure(error: data.error, onRetry: loadMore),
                    );
                  }
                  final item = data.items[index];
                  return _Row(
                    notification: item,
                    onTap: () => _open(context, ref, item),
                  );
                },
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
      case OpenMatch(:final matchId):
        context.openNegotiation(matchId);
      case OpenDeal(:final dealId):
        ref.invalidate(dealDetailProvider(dealId));
        context.openDeal(dealId);
      case OpenScheduleChange(:final dealId):
        ref.invalidate(dealScheduleChangeProvider(dealId));
        context.openScheduleChange(dealId);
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

class _Row extends StatelessWidget {
  const _Row({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final when = notification.createdAt;
    final navigable = notification.destination != null;

    final (title, icon) = _describe(context, notification);

    return Semantics(
      button: navigable,
      label: title,
      onTap: navigable ? onTap : null,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: navigable ? onTap : null,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: notification.isUnread
                        ? c.brandSoft
                        : c.surfaceSunken,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: AppIconSize.medium,
                    color: notification.isUnread ? c.brandInk : c.textTertiary,
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.titleSmall?.weighted(
                          notification.isUnread
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      if (when != null) ...[
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          LocaleFormats.dateTime(locale, when),
                          style: text.bodySmall?.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (navigable)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: AppIconSize.medium,
                    color: c.textTertiary,
                  )
                else
                  // An unrecognised channel is listed but not tappable, rather
                  // than being dropped or leading nowhere.
                  Text(
                    l.stateUnexpectedTitle,
                    style: text.labelSmall?.copyWith(color: c.textTertiary),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Copy chosen from the channel, never from the server's message text.
  (String, IconData) _describe(
    BuildContext context,
    AppNotification notification,
  ) {
    final l = L.of(context);
    return switch (notification.channel) {
      NotificationChannel.offerUpdated
          when notification.payload['kind'] == 'offer_total_changed' =>
        (l.notificationOfferTotalChanged, Icons.price_change_outlined),
      NotificationChannel.offerCreated ||
      NotificationChannel.offerUpdated ||
      NotificationChannel.offerEconomicsChanged ||
      NotificationChannel.offerAccepted => (
        l.notificationOffer,
        Icons.swap_horiz_rounded,
      ),
      NotificationChannel.offerResponseReminder => (
        l.notificationOfferReminder,
        Icons.hourglass_bottom_rounded,
      ),
      NotificationChannel.paymentCaptured ||
      NotificationChannel.paymentRefunded ||
      NotificationChannel.paymentFailed => (
        l.notificationPayment,
        Icons.credit_card_rounded,
      ),
      NotificationChannel.payoutStatusChanged => (
        l.notificationPayout,
        Icons.account_balance_wallet_outlined,
      ),
      NotificationChannel.chatMessage => (
        l.notificationChat,
        Icons.forum_rounded,
      ),
      NotificationChannel.parcelCreated ||
      NotificationChannel.parcelCancelled => (
        l.notificationRequest,
        Icons.inventory_2_rounded,
      ),
      NotificationChannel.matchInTransit ||
      NotificationChannel.matchCompleted => (
        l.notificationDelivery,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.deliveryCodeAvailable ||
      NotificationChannel.deliveryConfirmed ||
      NotificationChannel.dealUpdated ||
      NotificationChannel.dealCancelled => (
        l.notificationDelivery,
        Icons.local_shipping_rounded,
      ),
      NotificationChannel.dealArrivalReported => (
        l.notificationArrivalReported,
        Icons.flight_land_rounded,
      ),
      NotificationChannel.dealArrivalConfirmed => (
        l.notificationArrivalConfirmed,
        Icons.check_circle_outline_rounded,
      ),
      NotificationChannel.dealArrivalDeclined => (
        l.notificationArrivalDeclined,
        Icons.info_outline_rounded,
      ),
      NotificationChannel.legProofStatusChanged => (
        _ticketTitle(l, notification) ?? l.notificationAccount,
        Icons.verified_user_outlined,
      ),
      NotificationChannel.kycStatusChanged => (
        l.notificationAccount,
        Icons.verified_user_outlined,
      ),
      NotificationChannel.disputeOpened ||
      NotificationChannel.disputeResolved => (
        l.notificationDispute,
        Icons.gavel_outlined,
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
        notification.isTravelerEstimate
            ? (l.notificationProgressEstimate, Icons.schedule_rounded)
            : (l.notificationProgressReported, Icons.flag_outlined),
      NotificationChannel.journeyLegReminder => (
        switch ((notification.progressKind, notification.progressMode)) {
          (final ProgressKind kind, final TransportMode mode) =>
            progressQuestionLabel(l, mode, kind, ''),
          _ => l.notificationLegReminder,
        },
        Icons.flight_takeoff_rounded,
      ),
      NotificationChannel.dealProblemReported => (
        l.notificationProblemReported,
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

  /// "Flight ticket approved" and its siblings, from the mode and decision the
  /// server published. Null when either is missing or unknown, so the row
  /// keeps its generic label.
  String? _ticketTitle(L l, AppNotification notification) =>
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
}
