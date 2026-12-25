/// Conversations.
///
/// A thread is listed as soon as the server says its history is visible, which
/// outlives the delivery: a completed or cancelled deal stays readable. Whether
/// the composer opens is a *separate* server answer, `can_send`, and this list
/// shows both facts rather than collapsing them into one.
///
/// Every row carries the parcel, route and perspective it belongs to, and two
/// conversations with the same person for two parcels stay two rows.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../design/components/feedback.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/chat.dart';
import '../../domain/support.dart';
import '../../l10n/app_localizations.dart';
import '../common/parcel_context.dart';
import '../auth/account_gate.dart';
import '../auth/guest_states.dart';
import '../common/formatters.dart';
import '../shell/app_shell.dart';
import '../shell/profile_button.dart';
import '../support/support_widgets.dart';
import 'chat_copy.dart';

class ChatListScreen extends ConsumerWidget {
  const ChatListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    if (ref.watch(isGuestProvider)) {
      return GuestTabScreen(
        title: l.chatTitle,
        headline: l.guestChatTitle,
        body: l.guestChatBody,
        icon: Icons.forum_outlined,
        reason: AccountReason.chat,
      );
    }
    final threads = ref.watch(chatThreadsProvider);
    final support = ref.watch(supportChatProvider).value;

    final supportRow = _SupportRow(summary: support);
    final padding = AppScrollPadding.page(context);

    return AppScaffold(
      topBar: AppTopBar(
        title: l.chatTitle,
        actions: const [NotificationBell(), ProfileAvatarButton()],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(chatThreadsProvider)
            ..invalidate(supportChatProvider);
        },
        child: AsyncView<List<ChatThread>>(
          value: threads,
          onRetry: () => ref.invalidate(chatThreadsProvider),
          loading: () => ListView(
            padding: padding,
            children: [
              supportRow,
              const SizedBox(height: AppSpace.md),
              const SkeletonCardList(),
            ],
          ),
          error: (error) => ListView(
            padding: padding,
            children: [
              supportRow,
              const SizedBox(height: AppSpace.md),
              AppErrorState(
                error: error,
                onRetry: () => ref.invalidate(chatThreadsProvider),
              ),
            ],
          ),
          data: (all) {
            if (all.isEmpty) {
              return ListView(
                padding: padding,
                children: [
                  supportRow,
                  const SizedBox(height: AppSpace.lg),
                  AppEmptyState(
                    title: l.chatEmptyTitle,
                    // States the actual rule: chat opens on funding.
                    body: l.chatEmptyBody,
                    icon: Icons.forum_outlined,
                  ),
                ],
              );
            }

            // The server lists recent first; unread conversations move ahead
            // of read ones without losing that order inside each group.
            final ordered = [
              ...all.where((thread) => thread.hasUnread),
              ...all.where((thread) => !thread.hasUnread),
            ];

            return ListView.separated(
              padding: padding,
              itemCount: ordered.length + 1,
              separatorBuilder: (context, _) =>
                  const SizedBox(height: AppSpace.md),
              itemBuilder: (context, index) => index == 0
                  ? supportRow
                  : _ThreadRow(thread: ordered[index - 1]),
            );
          },
        ),
      ),
    );
  }
}

/// Pinned first row for Wassla Support.
class _SupportRow extends StatelessWidget {
  const _SupportRow({required this.summary});

  final SupportChatSummary? summary;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final data = summary;
    final preview = supportLastMessagePreview(l, data);
    final hasUnread = data?.hasUnread ?? false;
    final lastAt = data?.lastMessage?.createdAt;
    final quiet = text.bodySmall?.copyWith(color: c.textSecondary);

    return AppCard(
      onTap: () => context.openSupport(),
      semanticLabel: [
        l.supportTitle,
        l.supportVerifiedLabel,
        if (hasUnread) '${data!.unreadCount}',
        preview.text,
      ].join(', '),
      child: ExcludeSemantics(
        child: Row(
          children: [
            const SupportAvatar(size: 48),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                l.supportTitle,
                                style: text.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: AppSpace.xs),
                            const SupportVerifiedBadge(size: 16),
                          ],
                        ),
                      ),
                      if (lastAt != null) ...[
                        const SizedBox(width: AppSpace.sm),
                        MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: Text(_when(context, lastAt), style: quiet),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Row(
                    children: [
                      if (preview.isPhotoOnly) ...[
                        Icon(
                          Icons.photo_camera_outlined,
                          size: AppIconSize.small,
                          color: hasUnread ? c.textPrimary : c.textSecondary,
                        ),
                        const SizedBox(width: AppSpace.xs),
                      ],
                      Expanded(
                        child: Text(
                          preview.text,
                          style: text.bodyMedium?.copyWith(
                            color: hasUnread ? c.textPrimary : c.textSecondary,
                            fontWeight: hasUnread ? FontWeight.w600 : null,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (hasUnread) ...[
                        const SizedBox(width: AppSpace.sm),
                        ChatUnreadBadge(data!.unreadCount),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (lastAt == null && !hasUnread) ...[
              const SizedBox(width: AppSpace.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: AppIconSize.large,
                color: c.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One conversation: who, what they last said, and which parcel it is about.
class _ThreadRow extends StatelessWidget {
  const _ThreadRow({required this.thread});

  final ChatThread thread;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final name = chatCounterpartyName(l, thread);
    final isPhotoOnly =
        !thread.lastMessageRemoved &&
        thread.lastMessageHasPhoto &&
        (thread.lastMessage?.trim().isEmpty ?? true);
    final preview = thread.lastMessageRemoved
        ? l.chatMessageRemoved
        : isPhotoOnly
        ? l.chatPhotoLastMessage
        : thread.lastMessage ?? '';
    final sending = chatIsSending(thread.viewerRole);
    final parcelName = chatParcelName(l, thread);
    final quiet = text.bodySmall?.copyWith(color: c.textSecondary);

    return AppCard(
      onTap: () =>
          context.openChatThread(thread.matchId, dealId: thread.dealId),
      semanticLabel: [
        name,
        if (thread.hasUnread) '${thread.unreadCount}',
        parcelName,
        if (preview.isNotEmpty) preview,
      ].join(', '),
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppAvatar(
              initials: initialsFor(name),
              name: name,
              photo: chatCounterpartyPhoto(thread),
              size: 48,
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          style: text.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (thread.lastMessageAt case final last?) ...[
                        const SizedBox(width: AppSpace.sm),
                        MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: Text(_when(context, last), style: quiet),
                        ),
                      ],
                    ],
                  ),
                  if (preview.isNotEmpty || thread.hasUnread)
                    Row(
                      children: [
                        if (isPhotoOnly) ...[
                          Icon(
                            Icons.photo_camera_outlined,
                            size: AppIconSize.small,
                            color: thread.hasUnread
                                ? c.textPrimary
                                : c.textSecondary,
                          ),
                          const SizedBox(width: AppSpace.xs),
                        ],
                        Expanded(
                          child: Text(
                            preview,
                            style: text.bodyMedium?.copyWith(
                              color: thread.hasUnread
                                  ? c.textPrimary
                                  : c.textSecondary,
                              fontWeight: thread.hasUnread
                                  ? FontWeight.w600
                                  : null,
                              fontStyle: thread.lastMessageRemoved
                                  ? FontStyle.italic
                                  : null,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (thread.hasUnread) ...[
                          const SizedBox(width: AppSpace.sm),
                          ChatUnreadBadge(thread.unreadCount),
                        ],
                      ],
                    ),
                  const SizedBox(height: AppSpace.sm),
                  Wrap(
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (sending != null) PerspectiveTag(sending: sending),
                      Text(
                        parcelName,
                        style: quiet,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      // Read-only is a real state and gets said, not implied
                      // by a composer the user only misses after tapping.
                      if (!thread.canSend)
                        StatusPill(
                          label: thread.blockedByMe
                              ? l.chatBlockedPill
                              : l.chatClosedTitle,
                          tone: StatusTone.neutral,
                          icon: thread.blockedByMe
                              ? Icons.block_rounded
                              : Icons.lock_outline_rounded,
                          compact: true,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The hour today, the day before that.
String _when(BuildContext context, DateTime last) {
  final locale = Localizations.localeOf(context);
  return DateUtils.isSameDay(last.toLocal(), DateTime.now())
      ? LocaleFormats.time(locale, last)
      : LocaleFormats.dayMonth(locale, last);
}
