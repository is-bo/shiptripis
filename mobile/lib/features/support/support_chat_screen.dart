/// The member's conversation with Wassla Support.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/chat.dart';
import '../../domain/support.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chat_bubbles.dart';
import '../chat/chat_composer.dart';
import '../chat/chat_photo.dart';
import '../chat/chat_scroll.dart';
import '../chat/chat_source.dart';
import '../chat/chat_thread_controller.dart';
import '../common/contact_support.dart';
import '../deals/deal_parts.dart' show firstNameOf;
import 'support_widgets.dart';

class SupportChatScreen extends ConsumerStatefulWidget {
  const SupportChatScreen({this.dealId, super.key});

  final int? dealId;

  @override
  ConsumerState<SupportChatScreen> createState() => _SupportChatScreenState();
}

class _SupportChatScreenState extends ConsumerState<SupportChatScreen>
    with ChatScroll<SupportChatScreen> {
  final _composer = TextEditingController();

  /// What the member chose on this visit. Null: the conversation itself says
  /// which delivery it is about.
  ({int? dealId})? _choice;

  /// The chosen delivery shows as a card until it leaves with a message.
  bool _cardShown = false;
  bool _showAllDeliveries = false;
  final Map<int, bool> _evidenceBusyAdd = {};

  @override
  ChatThreadController readThread() =>
      ref.read(supportThreadControllerProvider);

  @override
  void initState() {
    super.initState();
    if (widget.dealId case final dealId?) {
      _choice = (dealId: dealId);
      _cardShown = true;
    }
  }

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  int? get _attachedDealId => _cardShown ? _choice?.dealId : null;

  /// The delivery the next message is about: the member's choice, else the one
  /// of their last message. A solved conversation starts from nothing.
  int? _subjectId(ChatThreadController controller) {
    if (_choice case final choice?) return choice.dealId;
    if (controller.pendingMessages.isNotEmpty) {
      return controller.pendingMessages.last.dealId;
    }
    for (final message in controller.messages.reversed) {
      if (message.kind == SupportMessageKind.solved) return null;
      if (!message.fromStaff || message.dealId != null) return message.dealId;
    }
    return null;
  }

  void _choose(int? dealId) => setState(() {
    _choice = (dealId: dealId);
    _cardShown = dealId != null;
  });

  /// Before the first message, removing the card brings the choice back.
  void _removeCard(ChatThreadController controller) => setState(() {
    _choice = controller.messages.isEmpty && controller.pendingMessages.isEmpty
        ? null
        : (dealId: null);
    _cardShown = false;
  });

  void _afterSend(int? dealId) {
    setState(() {
      _choice = (dealId: dealId);
      _cardShown = false;
    });
    scrollToLatest();
  }

  Future<void> _send(ChatThreadController controller) async {
    final body = _composer.text.trim();
    if (body.isEmpty || !controller.canAcceptSend(body)) return;
    final dealId = _subjectId(controller);
    final result = controller.send(body, dealId: dealId);
    _composer.clear();
    _afterSend(dealId);
    await result;
  }

  Future<void> _pickPhoto(ChatThreadController controller) async {
    if (!controller.canSend) return;
    final selection = await chooseChatPhotos(
      context,
      ref,
      L.of(context).supportTitle,
    );
    if (!mounted || selection == null || !controller.canSend) return;
    final dealId = _subjectId(controller);
    unawaited(
      controller.sendPhotos(
        selection.files,
        caption: selection.caption,
        dealId: dealId,
      ),
    );
    _afterSend(dealId);
  }

  Future<void> _retry(
    ChatThreadController controller,
    PendingChatMessage message,
  ) async {
    await controller.retry(message);
  }

  Future<void> _deletePending(
    ChatThreadController controller,
    PendingChatMessage message,
  ) async {
    await controller.deletePending(message);
  }

  Future<void> _openSubjectSheet(SupportChatSource source) async {
    final deals = _dealsOf(source);
    final result = await showAppSheet<({int? dealId})>(
      context,
      builder: (sheetContext) => AppSheet(
        title: L.of(sheetContext).supportAboutDelivery,
        child: SupportDeliveryChoices(
          deals: deals,
          expanded: true,
          wrappedInCard: false,
          onPick: (deal) => Navigator.of(sheetContext).pop((dealId: deal.id)),
          onSomethingElse: () =>
              Navigator.of(sheetContext).pop(const (dealId: null)),
        ),
      ),
    );
    if (mounted && result != null) _choose(result.dealId);
  }

  Future<void> _decideEvidence(
    ChatThreadController controller,
    ChatMessage message,
    bool add,
  ) async {
    if (_evidenceBusyAdd.containsKey(message.id)) return;
    setState(() => _evidenceBusyAdd[message.id] = add);
    final l = L.of(context);
    try {
      final updated = await ref
          .read(supportRepositoryProvider)
          .decideEvidence(messageId: message.id, add: add);
      if (!mounted) return;
      controller.upsertMessage(updated);
    } on Object catch (error) {
      if (!mounted) return;
      String? fallback;
      if (error is ApiException) {
        if (error.code == ApiErrorCode.supportEvidenceDecided) {
          fallback = l.supportEvidenceDecided;
        } else if (error.code == ApiErrorCode.supportEvidenceUnavailable) {
          fallback = l.supportEvidenceUnavailable;
        }
        if (error.code == ApiErrorCode.supportEvidenceDecided ||
            error.code == ApiErrorCode.supportEvidenceUnavailable) {
          unawaited(controller.reconcile());
        }
      }
      AppSnack.failure(context, error, fallback: fallback);
    } finally {
      if (mounted) setState(() => _evidenceBusyAdd.remove(message.id));
    }
  }

  VoidCallback? _staffButtonAction(
    ChatThreadController controller,
    SupportChatSource source,
    ChatMessage message,
  ) {
    final dealId = message.dealId ?? _subjectId(controller);
    switch (message.button) {
      case SupportButtonAction.openDispute:
        if (dealId == null) return null;
        final disputeId = source.dealById(dealId)?.dispute?.id;
        if (message.buttonDone && disputeId != null) {
          return () => context.openDispute(disputeId);
        }
        return () => context.openDisputeForm(dealId);
      case SupportButtonAction.addEvidence:
        return dealId == null
            ? null
            : () {
                _choose(dealId);
                unawaited(_pickPhoto(controller));
              };
      case SupportButtonAction.openDelivery:
        return dealId == null ? null : () => context.openDeal(dealId);
      case SupportButtonAction.none:
        return null;
    }
  }

  List<SupportDealCard> _dealsOf(SupportChatSource source) {
    if (source.summaryDeals.isNotEmpty) return source.summaryDeals;
    return source.dealsById.values.toList(growable: false);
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
    final controller = ref.watch(supportThreadControllerProvider);
    final supportSource = ref.watch(supportChatSourceProvider);
    ref.listen<int>(
      supportThreadControllerProvider.select((value) => value.latestMessageId),
      (previous, next) {
        followLatest(previous, next);
        if (controller.messages.lastOrNull?.kind == SupportMessageKind.solved &&
            !_cardShown) {
          setState(() => _choice = null);
        }
      },
    );
    final email = ref.watch(supportEmailProvider).value;
    final eligibility = controller.eligibility;
    final chatOff =
        eligibility?.reason == ChatBlockReason.supportChatOff ||
        controller.sendBlock == ChatBlockReason.supportChatOff;
    final subjectId = _subjectId(controller);
    final subjectCard = supportSource.dealById(subjectId);
    final activeDispute = subjectCard?.hasActiveDispute ?? false;
    final subtitle = activeDispute
        ? l.supportDisputeSubtitle(supportDealName(l, subjectCard))
        : supportHoursLine(l);
    final deals = _dealsOf(supportSource);
    final messages = controller.messages;
    final pending = controller.pendingMessages;
    final hasSolvedLine = messages.any(
      (message) => message.kind == SupportMessageKind.solved,
    );
    final startFlow =
        messages.isEmpty && pending.isEmpty && _choice == null && !chatOff;

    return AppScaffold(
      topBar: AppTopBar(
        title: l.supportTitle,
        subtitle: subtitle,
        titleLeading: const SupportAvatar(size: 40),
        titleBadge: const SupportVerifiedBadge(size: 16),
        showBack: true,
      ),
      body: Column(
        children: [
          if (activeDispute)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                AppSpace.xs,
                AppSpace.gutter,
                AppSpace.sm,
              ),
              child: SupportPrivacyBanner(
                otherName: supportOtherName(l, subjectCard),
              ),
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
                  return AppEmptyState(
                    title: l.chatClosedTitle,
                    body: l.chatClosedBody,
                    icon: Icons.lock_outline_rounded,
                  );
                }
                if (startFlow) {
                  final name = firstNameOf(account?.fullName);
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.gutter,
                      AppSpace.lg,
                      AppSpace.gutter,
                      AppSpace.lg,
                    ),
                    children: _startChildren(
                      context,
                      name.isEmpty
                          ? l.supportGreetingNoName
                          : l.supportGreeting(name),
                      deals,
                    ),
                  );
                }
                final children = _messageChildren(
                  context,
                  controller,
                  supportSource,
                  subjectCard,
                  messages,
                  pending,
                  chatOff,
                );
                // Newest at the bottom; a short conversation starts at the top.
                return Align(
                  alignment: Alignment.topCenter,
                  child: ListView(
                    controller: scroll,
                    reverse: true,
                    shrinkWrap: true,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(AppSpace.gutter),
                    children: [
                      ...children.reversed,
                      if (controller.isLoadingOlder)
                        const Padding(
                          padding: EdgeInsets.all(AppSpace.md),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      footer: _buildFooter(
        context,
        controller,
        supportSource,
        email,
        chatOff,
        hasSolvedLine,
      ),
    );
  }

  List<Widget> _startChildren(
    BuildContext context,
    String greeting,
    List<SupportDealCard> deals,
  ) {
    final l = L.of(context);
    return [
      SupportGreetingBubble(text: greeting),
      if (deals.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: Text(
            l.supportAboutDeliveryPrompt,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
        SupportDeliveryChoices(
          deals: deals,
          expanded: _showAllDeliveries,
          onSeeMore: () => setState(() => _showAllDeliveries = true),
          onPick: (deal) => _choose(deal.id),
          onSomethingElse: () => _choose(null),
        ),
      ],
    ];
  }

  List<Widget> _messageChildren(
    BuildContext context,
    ChatThreadController controller,
    SupportChatSource source,
    SupportDealCard? subjectCard,
    List<ChatMessage> messages,
    List<PendingChatMessage> pending,
    bool chatOff,
  ) {
    final l = L.of(context);
    final children = <Widget>[];
    final now = DateTime.now();
    final attachedCard = _attachedDealId == null
        ? null
        : source.dealById(_attachedDealId!);
    final attachedDispute =
        attachedCard != null && attachedCard.canShowDisputeCard(now)
        ? attachedCard
        : null;
    ChatMessage? disputeMessage;
    SupportDealCard? disputeMessageCard;
    if (attachedDispute == null) {
      for (final message in messages.reversed) {
        final id = message.dealId;
        if (id == null) continue;
        final card = source.dealById(id);
        if (card != null && card.canShowDisputeCard(now)) {
          disputeMessage = message;
          disputeMessageCard = card;
          break;
        }
      }
    }

    int? previousDealId;
    for (final message in messages) {
      final dealId = message.dealId;
      final deal = dealId == null ? null : source.dealById(dealId);
      if (dealId != previousDealId && deal != null) {
        children.add(SupportDeliveryLabel(deal: deal));
      }
      previousDealId = dealId;

      final isMine = !message.fromStaff;
      switch (message.kind) {
        case SupportMessageKind.solved:
          children.add(
            SupportSolvedLine(
              showHint:
                  pending.isEmpty &&
                  message.id == messages.last.id &&
                  message.kind == SupportMessageKind.solved,
            ),
          );
        // The dispute card below carries the same button and its deadline.
        case SupportMessageKind.button
            when message.id == disputeMessage?.id &&
                message.button == SupportButtonAction.openDispute:
          break;
        case SupportMessageKind.button:
          children.add(
            SupportStaffButtonCard(
              message: message,
              onPressed: _staffButtonAction(controller, source, message),
            ),
          );
        case SupportMessageKind.text:
          children.add(
            ChatBubble(
              message: message,
              isMine: isMine,
              conversationKey: controller.conversationKey,
              senderName: l.supportTitle,
              onRefreshPhoto: () => controller.refreshMessage(message.id),
            ),
          );
          if (isMine && message.evidence != null) {
            switch (message.evidence!) {
              case SupportEvidenceState.offer:
                final card =
                    (dealId == null ? null : source.dealById(dealId)) ??
                    subjectCard;
                final busy = _evidenceBusyAdd[message.id];
                children.add(
                  SupportEvidenceCard(
                    message: message,
                    otherName: supportOtherName(l, card),
                    busyAdd: busy == true,
                    busyKeep: busy == false,
                    onAdd: () => _decideEvidence(controller, message, true),
                    onKeep: () => _decideEvidence(controller, message, false),
                  ),
                );
              case SupportEvidenceState.added:
                children.add(const SupportEvidenceResult(added: true));
              case SupportEvidenceState.declined:
                children.add(const SupportEvidenceResult(added: false));
            }
          }
      }
      if (disputeMessage?.id == message.id && disputeMessageCard != null) {
        final card = disputeMessageCard;
        children.add(
          SupportDisputeCard(
            deal: card,
            onOpenDispute: () => context.openDisputeForm(card.id),
          ),
        );
      }
    }

    for (final item in pending) {
      final dealId = item.dealId;
      final deal = dealId == null ? null : source.dealById(dealId);
      if (dealId != previousDealId && deal != null) {
        children.add(SupportDeliveryLabel(deal: deal));
      }
      previousDealId = dealId;
      children.add(
        ChatPendingBubble(
          message: item,
          onRetry: controller.canSend ? () => _retry(controller, item) : null,
          onDelete: () => _deletePending(controller, item),
        ),
      );
    }

    if (attachedDispute != null) {
      children.add(
        SupportDisputeCard(
          deal: attachedDispute,
          onOpenDispute: () => context.openDisputeForm(attachedDispute.id),
        ),
      );
    }

    if (!chatOff &&
        source.state == SupportThreadState.waitingUs &&
        (messages.isNotEmpty || pending.isNotEmpty)) {
      children.add(
        SupportStateNotice(reply: source.reply, isOpen: source.isOpen),
      );
    }
    return children;
  }

  Widget? _buildFooter(
    BuildContext context,
    ChatThreadController controller,
    SupportChatSource source,
    String? email,
    bool chatOff,
    bool hasSolvedLine,
  ) {
    final eligibility = controller.eligibility;
    if (controller.isInitialLoading ||
        controller.initialError != null ||
        eligibility == null ||
        !eligibility.canReadHistory) {
      return null;
    }
    final l = L.of(context);
    if (chatOff) {
      return InfoNotice(
        title: l.supportOffTitle,
        message: l.supportOffBody,
        icon: Icons.mail_outline_rounded,
        actionLabel: email == null ? null : l.supportEmailAction,
        onAction: email == null ? null : () => openSupportEmail(context, email),
      );
    }
    Widget? topSlot;
    if (_attachedDealId != null) {
      topSlot = SupportAttachedCard(
        deal: source.dealById(_attachedDealId!),
        onRemove: () => _removeCard(controller),
      );
    } else if (hasSolvedLine) {
      topSlot = Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => _openSubjectSheet(source),
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppSpace.minTapTarget,
              AppSpace.minTapTarget,
            ),
          ),
          icon: const Icon(
            Icons.inventory_2_outlined,
            size: AppIconSize.medium,
          ),
          label: Text(l.supportAboutDelivery),
        ),
      );
    }
    return ChatComposer(
      controller: _composer,
      onSend: () => _send(controller),
      onPickPhoto: () => _pickPhoto(controller),
      showOfflineBanner: controller.hasOfflineWaiting,
      safetyNote: l.supportSafetyNote,
      topSlot: topSlot,
    );
  }
}
