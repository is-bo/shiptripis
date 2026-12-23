/// One conversation.
///
/// ## Why the composer is gated on the server, not on a status
///
/// Chat opens when the deal is **funded**, and the server says so in two
/// places: `can_send` on the thread, and a `402` with `{"reason":
/// "payment_pending"}` if a send is attempted anyway. Note the field is
/// `reason`, not the `code` used everywhere else in the API, and the body
/// carries no human string at all — so the copy for that state is written
/// here, keyed off [ChatBlockReason].
///
/// `payment_pending` is the one block a user can act on, and only the sender
/// can act on it. The screen therefore turns that refusal into a route to the
/// payment screen rather than a dead composer with a shrug.
///
/// ## Report and block
///
/// A member presses and holds a message they received to report it, and may
/// block the sender in the same step. The top bar's menu blocks or unblocks
/// the other member. A block stops sending both ways and keeps the history
/// readable; the server decides, and the screen reads its answer again.
///
/// ## Full screen, no tab bar
///
/// A composer, a keyboard and a navigation bar are three fixed strips at the
/// bottom of a small phone. The tab bar earns its place least while somebody
/// is typing, so this route sits above the shell.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/chat.dart';
import '../../domain/deal.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../common/delivery_card.dart';
import '../common/formatters.dart';
import '../common/listing_safety.dart';
import '../common/next_step.dart';
import '../common/report_sheet.dart';
import '../problems/problem_widgets.dart';
import 'chat_bubbles.dart';
import 'chat_composer.dart';
import 'chat_copy.dart';
import 'chat_photo.dart';
import 'chat_scroll.dart';
import 'chat_thread_controller.dart';

enum _ChatMenuAction {
  viewDelivery,
  viewProfile,
  reportPerson,
  block,
  unblock,
  getHelp,
}

class ChatThreadScreen extends ConsumerStatefulWidget {
  const ChatThreadScreen({required this.matchId, this.dealId, super.key});

  final int matchId;
  final int? dealId;

  @override
  ConsumerState<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends ConsumerState<ChatThreadScreen>
    with ChatScroll<ChatThreadScreen> {
  final _composer = TextEditingController();

  @override
  ChatThreadController readThread() =>
      ref.read(chatThreadControllerProvider(widget.matchId));

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  ChatThread? _threadFrom(List<ChatThread> threads) {
    for (final thread in threads) {
      if (thread.matchId == widget.matchId) return thread;
    }
    return null;
  }

  Future<void> _send() async {
    final body = _composer.text.trim();
    final controller = ref.read(chatThreadControllerProvider(widget.matchId));
    if (body.isEmpty || !controller.canAcceptSend(body)) return;

    // Clear only once the controller has actually taken the message.
    final result = controller.send(body);
    _composer.clear();
    scrollToLatest();
    await result;
  }

  Future<void> _pickPhoto(ChatThreadController controller, String name) async {
    final selection = await chooseChatPhotos(context, ref, name);
    if (!mounted || selection == null) return;
    unawaited(
      controller.sendPhotos(selection.files, caption: selection.caption),
    );
    scrollToLatest();
  }

  Future<void> _retry(PendingChatMessage message) async {
    final controller = ref.read(chatThreadControllerProvider(widget.matchId));
    await controller.retry(message);
  }

  Future<void> _deletePending(PendingChatMessage message) async {
    final controller = ref.read(chatThreadControllerProvider(widget.matchId));
    await controller.deletePending(message);
  }

  Future<void> _afterBlockChange(ChatThreadController controller) async {
    ref
      ..invalidate(chatThreadsProvider)
      ..invalidate(unreadNotificationsProvider);
    await controller.reconcile();
  }

  Future<void> _reportMessage(
    ChatThreadController controller,
    ChatMessage message, {
    required ChatReportReason reason,
    String note = '',
    bool alsoBlock = false,
  }) async {
    await ref
        .read(chatRepositoryProvider)
        .report(
          messageId: message.id,
          reason: reason,
          note: note,
          block: alsoBlock,
        );
    if (alsoBlock) await _afterBlockChange(controller);
  }

  Future<void> _openMenu(
    ChatThreadController controller,
    ChatThread? thread,
  ) async {
    final l = L.of(context);
    final dealId = widget.dealId ?? thread?.dealId;
    final blockedByMe = controller.eligibility?.blockedByMe ?? false;
    final offersSafety =
        controller.eligibility?.canReadHistory == true &&
        thread?.counterpartyDeleted != true;
    final profileId = offersSafety ? thread?.counterpartyProfileId : null;
    final reportableMessage = _lastReportableMessage(controller);
    final canReport =
        offersSafety && (profileId != null || reportableMessage != null);
    final options = <AppSheetOption<_ChatMenuAction>>[
      AppSheetOption(
        value: _ChatMenuAction.viewDelivery,
        label: dealId != null ? l.chatViewDelivery : l.chatViewOffer,
        icon: Icons.inventory_2_outlined,
      ),
      if (thread != null)
        AppSheetOption(
          value: _ChatMenuAction.viewProfile,
          label: l.chatViewProfile,
          detail: profileId == null ? l.chatNoPublicProfile : null,
          icon: Icons.person_outline_rounded,
          enabled: profileId != null,
        ),
      if (offersSafety)
        AppSheetOption(
          value: _ChatMenuAction.reportPerson,
          label: l.chatReportPersonTitle,
          detail: canReport ? null : l.chatReportUnavailable,
          icon: Icons.flag_outlined,
          enabled: canReport,
        ),
      if (offersSafety)
        AppSheetOption(
          value: blockedByMe ? _ChatMenuAction.unblock : _ChatMenuAction.block,
          label: blockedByMe ? l.chatUnblockAction : l.chatBlockAction,
          detail: blockedByMe
              ? l.chatUnblockActionDetail
              : l.chatBlockActionDetail,
          icon: blockedByMe ? Icons.lock_open_rounded : Icons.block_rounded,
        ),
      if (dealId != null)
        AppSheetOption(
          value: _ChatMenuAction.getHelp,
          label: l.chatGetHelp,
          icon: Icons.support_agent_rounded,
        ),
    ];
    final choice = await showAppSheet<_ChatMenuAction>(
      context,
      builder: (_) => AppChoiceSheet<_ChatMenuAction>(
        title: l.chatMenuTitle,
        subtitle: l.chatSafetySubtitle,
        selected: null,
        options: options,
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _ChatMenuAction.viewDelivery:
        if (dealId != null) {
          context.openDeal(dealId);
        } else {
          context.openNegotiation(widget.matchId);
        }
      case _ChatMenuAction.viewProfile:
        if (profileId != null) context.openPerson(profileId);
      case _ChatMenuAction.reportPerson:
        await _reportPerson(
          controller,
          profileId: profileId,
          message: reportableMessage,
          offersSafety: offersSafety,
        );
      case _ChatMenuAction.block:
        await _block(controller);
      case _ChatMenuAction.unblock:
        await _unblock(controller);
      case _ChatMenuAction.getHelp:
        if (dealId != null) await _openHelp(dealId);
    }
  }

  ChatMessage? _lastReportableMessage(ChatThreadController controller) {
    final viewerId = controller.accountId;
    if (viewerId == null) return null;
    for (final message in controller.messages.reversed) {
      if (message.senderId != viewerId && !message.removed) return message;
    }
    return null;
  }

  Future<void> _reportPerson(
    ChatThreadController controller, {
    required String? profileId,
    required ChatMessage? message,
    required bool offersSafety,
  }) async {
    final l = L.of(context);
    final canBlock =
        offersSafety && !(controller.eligibility?.blockedByMe ?? false);
    if (profileId != null) {
      final sent = await showAppSheet<bool>(
        context,
        builder: (_) => ReportSheet<String>(
          title: l.chatReportPersonTitle,
          subtitle: l.listingReportSubtitle,
          reasons: [
            for (final reason in ListingReportReason.values)
              ReportOption(
                value: reason.code,
                label: listingReportReasonLabel(l, reason),
              ),
          ],
          canBlock: canBlock,
          alsoBlockTitle: l.chatReportAlsoBlock,
          alsoBlockDetail: l.listingReportAlsoBlockDetail,
          failureMessage: listingFailureMessage,
          onSubmit: (reason, note, alsoBlock) async {
            await ref
                .read(listingSafetyRepositoryProvider)
                .report(
                  target: ListingTarget.profile(profileId),
                  reason: reason,
                  note: note,
                );
            if (alsoBlock) {
              await ref.read(chatRepositoryProvider).block(widget.matchId);
              await _afterBlockChange(controller);
            }
          },
        ),
      );
      if (mounted && sent == true) AppSnack.success(context, l.chatReportSent);
      return;
    }
    if (message == null) return;
    final sent = await showAppSheet<bool>(
      context,
      builder: (_) => ReportSheet<ChatReportReason>(
        title: l.chatReportPersonTitle,
        subtitle: l.chatReportSubtitle,
        reasons: [
          for (final reason in ChatReportReason.values)
            ReportOption(
              value: reason,
              label: chatReportReasonLabel(l, reason),
            ),
        ],
        canBlock: canBlock,
        alsoBlockTitle: l.chatReportAlsoBlock,
        alsoBlockDetail: l.chatReportAlsoBlockDetail,
        onSubmit: (reason, note, alsoBlock) => _reportMessage(
          controller,
          message,
          reason: reason,
          note: note,
          alsoBlock: alsoBlock,
        ),
      ),
    );
    if (mounted && sent == true) AppSnack.success(context, l.chatReportSent);
  }

  Future<void> _openHelp(int dealId) async {
    final deal = ref
        .read(currentDealsProvider)
        .value
        ?.where((d) => d.id == dealId)
        .firstOrNull;
    if (deal != null) return showDeliveryHelp(context, deal);
    try {
      final problems = await ref
          .read(problemRepositoryProvider)
          .forDeal(dealId);
      if (!mounted) return;
      await showProblemSheet(context, problems: problems);
    } on Object catch (error) {
      if (mounted) AppSnack.failure(context, error);
    }
  }

  Future<void> _block(ChatThreadController controller) async {
    final l = L.of(context);
    final confirmed = await confirmAction(
      context,
      title: l.chatBlockConfirmTitle,
      body: l.chatBlockConfirmBody,
      confirmLabel: l.chatBlockAction,
      isDestructive: true,
    );
    if (!mounted || !confirmed) return;
    try {
      await ref.read(chatRepositoryProvider).block(widget.matchId);
      await _afterBlockChange(controller);
      if (mounted) AppSnack.success(context, l.chatBlockDone);
    } on Object catch (error) {
      if (mounted) AppSnack.failure(context, error);
    }
  }

  Future<void> _unblock(ChatThreadController controller) async {
    final l = L.of(context);
    try {
      await ref.read(chatRepositoryProvider).unblock(widget.matchId);
      await _afterBlockChange(controller);
      if (mounted) AppSnack.success(context, l.chatUnblockDone);
    } on Object catch (error) {
      if (mounted) AppSnack.failure(context, error);
    }
  }

  Future<void> _report(
    ChatThreadController controller,
    ChatMessage message,
  ) async {
    final l = L.of(context);
    final sent = await showAppSheet<bool>(
      context,
      builder: (_) => ReportSheet<ChatReportReason>(
        title: l.chatReportTitle,
        subtitle: l.chatReportSubtitle,
        reasons: [
          for (final reason in ChatReportReason.values)
            ReportOption(
              value: reason,
              label: chatReportReasonLabel(l, reason),
            ),
        ],
        canBlock: !(controller.eligibility?.blockedByMe ?? false),
        alsoBlockTitle: l.chatReportAlsoBlock,
        alsoBlockDetail: l.chatReportAlsoBlockDetail,
        onSubmit: (reason, note, alsoBlock) => _reportMessage(
          controller,
          message,
          reason: reason,
          note: note,
          alsoBlock: alsoBlock,
        ),
      ),
    );
    if (mounted && sent == true) AppSnack.success(context, l.chatReportSent);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    ref.listen<int?>(accountProvider.select((value) => value?.id), (
      previous,
      next,
    ) {
      if (previous != next) _composer.clear();
    });
    final threads = ref.watch(chatThreadsProvider);
    final thread = _threadFrom(threads.value ?? const <ChatThread>[]);
    final controller = ref.watch(chatThreadControllerProvider(widget.matchId));
    ref.listen<int>(
      chatThreadControllerProvider(
        widget.matchId,
      ).select((value) => value.latestMessageId),
      followLatest,
    );
    final eligibility = controller.eligibility;
    final canSend = eligibility?.eligible ?? false;
    final blocked = !canSend || controller.sendBlock != ChatBlockReason.ok;
    final dealId = widget.dealId ?? thread?.dealId;
    // Blocking someone who deleted their account changes nothing.
    final offersSafety =
        eligibility?.canReadHistory == true &&
        thread?.counterpartyDeleted != true;
    final profileId = offersSafety ? thread?.counterpartyProfileId : null;
    final currentDeal = dealId == null
        ? null
        : (ref.watch(currentDealsProvider).value ?? const <Deal>[])
              .where((deal) => deal.id == dealId)
              .firstOrNull;
    final step = currentDeal != null && account != null
        ? dealNextStep(currentDeal, account.id)
        : null;
    final situation = currentDeal == null || step == null
        ? null
        : dealSituation(l, currentDeal, step);
    final showMenu = thread != null || eligibility?.canReadHistory == true;
    void openDelivery() {
      if (dealId != null) {
        context.openDeal(dealId);
      } else {
        context.openNegotiation(widget.matchId);
      }
    }

    final recipientName = thread == null
        ? l.chatTitle
        : chatCounterpartyName(l, thread);

    return AppScaffold(
      topBar: AppTopBar(
        title: recipientName,
        // No avatar while the thread row is unknown: nothing to draw yet.
        titleLeading: thread == null
            ? null
            : AppAvatar(
                initials: initialsFor(recipientName),
                name: recipientName,
                photo: chatCounterpartyPhoto(thread),
                size: 40,
              ),
        onTitleTap: profileId == null
            ? null
            : () => context.openPerson(profileId),
        titleTapHint: l.chatViewProfile,
        showBack: true,
        actions: [
          if (showMenu)
            AppIconButton(
              icon: Icons.more_vert_rounded,
              label: l.chatMenuTitle,
              onPressed: () => _openMenu(controller, thread),
            ),
        ],
      ),
      body: Column(
        children: [
          // A keyboard leaves room for the messages alone.
          if (thread != null && !isKeyboardVisible(context))
            _ContextCard(
              thread: thread,
              situation: situation,
              openLabel: dealId != null ? l.chatViewDelivery : l.chatViewOffer,
              onOpen: openDelivery,
            ),
          Expanded(
            child: Builder(
              builder: (context) {
                if (controller.isInitialLoading) {
                  return const Padding(
                    padding: EdgeInsets.all(AppSpace.gutter),
                    child: SkeletonLines(count: 6, spacing: AppSpace.lg),
                  );
                }
                if (controller.initialError case final error?) {
                  return AppErrorState(
                    error: error,
                    onRetry: controller.reload,
                  );
                }
                if (eligibility == null) {
                  return const SizedBox.shrink();
                }
                if (!eligibility.canReadHistory) {
                  return _ChatUnavailableState(
                    reason: eligibility.reason,
                    dealId: dealId,
                  );
                }

                final messages = controller.messages;
                final pending = controller.pendingMessages;
                final staffNotice = eligibility.staffCanRead
                    ? _StaffReadNotice(otherName: recipientName)
                    : null;
                if (messages.isEmpty && pending.isEmpty) {
                  final empty = AppEmptyState(
                    title: l.chatThreadEmptyTitle,
                    body: l.chatThreadEmptyBody,
                    icon: Icons.forum_outlined,
                  );
                  if (staffNotice == null) return empty;
                  return ListView(
                    padding: const EdgeInsets.all(AppSpace.gutter),
                    children: [staffNotice, empty],
                  );
                }

                final items = <Object>[
                  // Next to the newest message, so it is read without scrolling.
                  ?staffNotice,
                  ...pending.reversed,
                  ...messages.reversed,
                ];

                return ListView.builder(
                  controller: scroll,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.gutter,
                    vertical: AppSpace.lg,
                  ),
                  itemCount: items.length + (controller.isLoadingOlder ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == items.length) {
                      return const Padding(
                        padding: EdgeInsets.all(AppSpace.md),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final item = items[index];
                    if (item is _StaffReadNotice) return item;
                    if (item is PendingChatMessage) {
                      return ChatPendingBubble(
                        message: item,
                        onRetry: controller.canSend ? () => _retry(item) : null,
                        onDelete: () => _deletePending(item),
                      );
                    }
                    final message = item as ChatMessage;
                    final isMine =
                        account != null && message.isMine(account.id);
                    return ChatBubble(
                      message: message,
                      isMine: isMine,
                      conversationKey: controller.conversationKey,
                      senderName: recipientName,
                      onReport: isMine || message.removed || !offersSafety
                          ? null
                          : () => _report(controller, message),
                      onRefreshPhoto: () =>
                          controller.refreshMessage(message.id),
                    );
                  },
                );
              },
            ),
          ),
          if (!controller.isInitialLoading &&
              eligibility?.canReadHistory == true &&
              blocked)
            _BlockedNotice(
              reason: controller.sendBlock == ChatBlockReason.ok
                  ? eligibility!.reason
                  : controller.sendBlock,
              dealId: dealId,
              blockedByMe: eligibility?.blockedByMe ?? false,
              onUnblock: () => _unblock(controller),
            ),
        ],
      ),
      footer: blocked
          ? null
          : ChatComposer(
              controller: _composer,
              onSend: _send,
              onPickPhoto: () => _pickPhoto(controller, recipientName),
              showOfflineBanner: controller.hasOfflineWaiting,
            ),
    );
  }
}

/// Tells both parties that staff can read this chat while a dispute is open.
class _StaffReadNotice extends StatelessWidget {
  const _StaffReadNotice({required this.otherName});

  final String otherName;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: InfoNotice(
        title: l.chatStaffCanReadTitle,
        message: l.chatStaffCanReadBody(otherName),
        tone: StatusTone.progress,
        icon: Icons.visibility_outlined,
      ),
    );
  }
}

/// What the conversation is about: what happens next for this parcel, and the
/// way to it.
class _ContextCard extends StatelessWidget {
  const _ContextCard({
    required this.thread,
    required this.situation,
    required this.openLabel,
    required this.onOpen,
  });

  final ChatThread thread;
  final String? situation;
  final String openLabel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final quiet = text.bodySmall?.copyWith(color: c.textSecondary);
    final name = chatParcelName(l, thread);
    final next = situation;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.xs,
        AppSpace.gutter,
        AppSpace.sm,
      ),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpace.md),
        onTap: onOpen,
        child: Semantics(
          hint: openLabel,
          child: Row(
            children: [
              ParcelThumb(category: chatParcelCategory(thread), size: 50),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The messages keep most of the page; the delivery itself
                    // says it in full.
                    Text(
                      next ?? name,
                      style: text.titleSmall,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Wrap(
                      spacing: AppSpace.sm,
                      children: [
                        if (next != null)
                          Text(
                            name,
                            style: quiet,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (chatHasRoute(
                          thread.pickupCity,
                          thread.deliveryCity,
                          thread.route,
                        ))
                          ChatRoute(
                            pickupCity: thread.pickupCity,
                            deliveryCity: thread.deliveryCity,
                            fallback: thread.route,
                            style: quiet,
                            arrowColor: c.textTertiary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: AppIconSize.large,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A normal gate state, distinct from a transport failure. In particular,
/// `payment_pending` is not rendered as a raw 402/403 or as an empty white
/// screen: it names what is waiting and, when the originating Deal is known,
/// gives the sender the payment action.
class _ChatUnavailableState extends StatelessWidget {
  const _ChatUnavailableState({required this.reason, this.dealId});

  final ChatBlockReason reason;
  final int? dealId;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final paymentPending = reason == ChatBlockReason.paymentPending;
    return AppEmptyState(
      title: paymentPending ? l.chatUnavailableTitle : l.chatClosedTitle,
      body: paymentPending ? l.chatUnavailableBody : l.chatClosedBody,
      icon: paymentPending
          ? Icons.credit_card_rounded
          : Icons.lock_outline_rounded,
      actionLabel: paymentPending && dealId != null
          ? l.chatBlockedPayAction
          : null,
      onAction: paymentPending && dealId != null
          ? () => context.openDealPayment(dealId!)
          : null,
    );
  }
}

/// Why the composer is missing, and what to do about it.
class _BlockedNotice extends StatelessWidget {
  const _BlockedNotice({
    required this.reason,
    required this.blockedByMe,
    required this.onUnblock,
    this.dealId,
  });

  final ChatBlockReason reason;
  final int? dealId;
  final bool blockedByMe;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);

    if (reason == ChatBlockReason.blocked) {
      return AppFooterBar(
        child: InfoNotice(
          title: blockedByMe ? l.chatBlockedByMeTitle : l.chatBlockedTitle,
          message: blockedByMe ? l.chatBlockedByMeBody : l.chatBlockedBody,
          tone: StatusTone.neutral,
          icon: Icons.block_rounded,
          actionLabel: blockedByMe ? l.chatUnblockAction : null,
          onAction: blockedByMe ? onUnblock : null,
        ),
      );
    }

    final (title, body, action) = switch (reason) {
      // The only one a user can fix, and only the sender can fix it.
      ChatBlockReason.paymentPending => (
        l.chatUnavailableTitle,
        l.chatUnavailableBody,
        dealId == null ? null : l.chatBlockedPayAction,
      ),
      ChatBlockReason.noAcceptedOffer => (
        l.chatUnavailableTitle,
        l.chatUnavailableBody,
        null,
      ),
      ChatBlockReason.matchClosed => (
        l.chatClosedTitle,
        l.chatClosedBody,
        null,
      ),
      ChatBlockReason.notAParty ||
      ChatBlockReason.blocked ||
      ChatBlockReason.productRequestRetired ||
      ChatBlockReason.supportChatOff ||
      ChatBlockReason.unknown ||
      ChatBlockReason.ok => (l.chatClosedTitle, l.chatClosedBody, null),
    };

    return AppFooterBar(
      child: InfoNotice(
        title: title,
        message: body,
        tone: reason == ChatBlockReason.paymentPending
            ? StatusTone.action
            : StatusTone.neutral,
        icon: reason == ChatBlockReason.paymentPending
            ? Icons.credit_card_rounded
            : Icons.lock_outline_rounded,
        actionLabel: action,
        onAction: action == null || dealId == null
            ? null
            : () => context.openDealPayment(dealId!),
      ),
    );
  }
}
