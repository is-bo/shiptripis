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
import '../../l10n/app_localizations.dart';
import '../common/parcel_context.dart';
import '../auth/account_gate.dart';
import '../auth/guest_states.dart';
import '../common/formatters.dart';
import '../shell/app_shell.dart';
import '../shell/profile_button.dart';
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

    return AppScaffold(
      topBar: AppTopBar(
        title: l.chatTitle,
        actions: const [NotificationBell(), ProfileAvatarButton()],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(chatThreadsProvider),
        child: AsyncView<List<ChatThread>>(
          value: threads,
          onRetry: () => ref.invalidate(chatThreadsProvider),
          loading: () => ListView(
            padding: AppScrollPadding.page(context),
            children: const [SkeletonCardList()],
          ),
          data: (all) {
            if (all.isEmpty) {
              return ListView(
                padding: AppScrollPadding.page(context),
                children: [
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
              padding: AppScrollPadding.page(context),
              itemCount: ordered.length,
              separatorBuilder: (context, _) =>
                  Divider(height: 1, color: context.colors.hairline),
              itemBuilder: (context, index) =>
                  _ThreadRow(thread: ordered[index]),
            );
          },
        ),
      ),
    );
  }
}

class _ThreadRow extends StatelessWidget {
  const _ThreadRow({required this.thread});

  final ChatThread thread;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context);
    final last = thread.lastMessageAt;
    final name = chatCounterpartyName(l, thread);
    final preview = thread.lastMessageRemoved
        ? l.chatMessageRemoved
        : thread.lastMessage;
    final sending = chatIsSending(thread.viewerRole);
    final parcelName = chatParcelName(l, thread);
    final routeStyle = text.bodySmall?.copyWith(color: c.textSecondary);

    return Semantics(
      button: true,
      label: thread.hasUnread ? '$name, ${thread.unreadCount}' : name,
      onTap: () =>
          context.openChatThread(thread.matchId, dealId: thread.dealId),
      child: ExcludeSemantics(
        child: InkWell(
          onTap: () =>
              context.openChatThread(thread.matchId, dealId: thread.dealId),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppAvatar(
                  initials: initialsFor(name),
                  name: name,
                  photo: chatCounterpartyPhoto(thread),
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
                              style: text.titleSmall?.copyWith(
                                fontWeight: thread.hasUnread
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (last != null) ...[
                            const SizedBox(width: AppSpace.sm),
                            Text(
                              LocaleFormats.dayMonth(locale, last),
                              style: text.bodySmall?.copyWith(
                                color: c.textTertiary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (sending != null) ...[
                        const SizedBox(height: AppSpace.xs),
                        PerspectiveTag(sending: sending),
                      ],
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        parcelName,
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (chatHasRoute(
                        thread.pickupCity,
                        thread.deliveryCity,
                        thread.route,
                      )) ...[
                        const SizedBox(height: 2),
                        ChatRoute(
                          pickupCity: thread.pickupCity,
                          deliveryCity: thread.deliveryCity,
                          fallback: thread.route,
                          style: routeStyle,
                          arrowColor: c.textTertiary,
                        ),
                      ],
                      if (preview != null && preview.isNotEmpty) ...[
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          preview,
                          style: text.bodyMedium?.copyWith(
                            color: thread.hasUnread
                                ? c.textPrimary
                                : c.textSecondary,
                            fontStyle: thread.lastMessageRemoved
                                ? FontStyle.italic
                                : null,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      // Read-only is a real state and gets said, not implied by
                      // a greyed-out composer the user only meets after tapping.
                      if (!thread.canSend) ...[
                        const SizedBox(height: AppSpace.sm),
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
                    ],
                  ),
                ),
                if (thread.hasUnread) ...[
                  const SizedBox(width: AppSpace.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.xs,
                    ),
                    constraints: const BoxConstraints(minWidth: 20),
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.brand,
                      borderRadius: AppRadius.rPill,
                    ),
                    child: Text(
                      thread.unreadCount > 9 ? '9+' : '${thread.unreadCount}',
                      style: text.labelSmall?.copyWith(color: c.onBrand),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
