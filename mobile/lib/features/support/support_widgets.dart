/// Shared visual pieces for Wassla Support (row, header, cards, banners).
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;

import '../../core/format/locale_formats.dart';
import '../../core/media/avatar_cache.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../domain/chat.dart';
import '../../domain/deal.dart' show DealStatus;
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/json.dart' show readEnum;
import '../../domain/support.dart';
import '../../l10n/app_localizations.dart';
import '../chat/chat_copy.dart' show parcelDisplayName;
import '../chat/chat_source.dart' show SupportChatSource;
import '../common/delivery_card.dart' show ParcelThumb;
import '../common/status_copy.dart' show dealStatusCopy;

/// Algeria's fixed UTC+1 offset (no summer time).
const Duration algeriaUtcOffset = Duration(hours: 1);

/// The header's promise line, with "(Algeria time)" only when the phone's
/// offset differs from Algeria's.
String supportHoursLine(L l, {Duration? utcOffset}) =>
    (utcOffset ?? DateTime.now().timeZoneOffset) == algeriaUtcOffset
    ? l.supportHours
    : l.supportHoursAlgeria;

/// The Wassla mark inside a navy circle, matching the approved support designs.
class SupportAvatar extends StatelessWidget {
  const SupportAvatar({this.size = 48, this.semanticLabel, super.key});

  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final mark = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.colors.brand,
        shape: BoxShape.circle,
      ),
      child: Image.asset(
        'assets/branding/wassla-symbol-ivory.png',
        width: size * 0.58,
        height: size * 0.58,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: mark);
    return Semantics(
      image: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: mark,
    );
  }
}

/// The blue verified badge next to "Wassla Support".
class SupportVerifiedBadge extends StatelessWidget {
  const SupportVerifiedBadge({this.size = 18, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: L.of(context).supportVerifiedLabel,
    excludeSemantics: true,
    child: Icon(Icons.verified_rounded, size: size, color: context.colors.info),
  );
}

/// The row that opens the support chat from a delivery or a dispute.
class SupportEntryRow extends StatelessWidget {
  const SupportEntryRow({
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.xs,
      ),
      child: AppRow(
        leading: const SupportAvatar(size: 48),
        title: l.supportWriteTitle,
        subtitle: subtitle,
        onTap: onTap,
      ),
    );
  }
}

/// Unread message count badge shared by Messages rows.
class ChatUnreadBadge extends StatelessWidget {
  const ChatUnreadBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
      decoration: BoxDecoration(
        color: c.attention,
        borderRadius: AppRadius.rPill,
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          count > 9 ? '9+' : '$count',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Label for a staff button action.
String supportButtonLabel(
  L l,
  SupportButtonAction action, {
  bool done = false,
}) => switch (action) {
  SupportButtonAction.openDispute =>
    done ? l.disputeOpened : l.dealActionDispute,
  SupportButtonAction.addEvidence => l.supportBtnAddEvidence,
  SupportButtonAction.openDelivery => l.supportBtnOpenDelivery,
  SupportButtonAction.none => '',
};

/// One-line preview for the Messages list's Wassla Support row.
({String text, bool isPhotoOnly}) supportLastMessagePreview(
  L l,
  SupportChatSummary? summary,
) {
  final last = summary?.lastMessage;
  if (last == null) return (text: l.supportRowSubtitle, isPhotoOnly: false);
  if (last.kind == SupportMessageKind.solved) {
    return (text: l.supportSolved, isPhotoOnly: false);
  }
  if (last.kind == SupportMessageKind.button) {
    final label = supportButtonLabel(l, last.button);
    if (label.isNotEmpty) return (text: label, isPhotoOnly: false);
  }
  if (last.hasPhoto && last.body.trim().isEmpty) {
    return (text: l.chatPhotoLastMessage, isPhotoOnly: true);
  }
  final body = last.body.trim();
  return (text: body.isEmpty ? l.supportRowSubtitle : body, isPhotoOnly: false);
}

/// The delivery's display title: its title, else its category's name.
String supportDealName(L l, SupportDealCard? deal) => deal == null
    ? l.parcelFallbackName
    : parcelDisplayName(l, deal.title, deal.category);

/// The other person in a delivery, or a neutral word when none was sent.
String supportOtherName(L l, SupportDealCard? deal) {
  final name = deal?.otherName.trim() ?? '';
  return name.isEmpty ? l.supportOtherPerson : name;
}

/// `Small box, Jijel → Paris` (Arabic: `علبة صغيرة، من جيجيل إلى باريس`).
String supportDeliveryLabelText(L l, SupportDealCard deal) {
  final title = supportDealName(l, deal);
  final from = deal.pickupCity?.trim() ?? '';
  final to = deal.deliveryCity?.trim() ?? '';
  if (from.isEmpty || to.isEmpty) return title;
  return l.supportDeliveryLabel(title, l.supportRoute(from, to));
}

/// The small line under a delivery in the support start list and sheet.
String supportDealSubtitle(BuildContext context, SupportDealCard deal) {
  final l = L.of(context);
  final other = supportOtherName(l, deal);
  final status = readEnum(
    deal.status,
    DealStatus.values,
    fallback: DealStatus.unknown,
  );
  return switch (status) {
    DealStatus.pickedUp || DealStatus.inTransit || DealStatus.deliveryReady =>
      deal.isSender
          ? l.supportDealOnTheWay(other)
          : l.supportDealYouCarry(other),
    DealStatus.deliveryConfirmed ||
    DealStatus.protectionWindow ||
    DealStatus.completed =>
      deal.isSender
          ? l.supportDealDeliveredWith(other)
          : l.supportDealDeliveredFor(other),
    _ => dealStatusCopy(context, status, viewerIsSender: deal.isSender).label,
  };
}

/// The state line's words for the reply promise while waiting for us.
({String title, String body, StatusTone tone, IconData icon}) supportStateCopy(
  L l, {
  required SupportReplyPromise reply,
  required bool isOpen,
}) {
  if (!isOpen) {
    return (
      title: l.supportStateClosedTitle,
      body: l.supportStateClosedBody,
      tone: StatusTone.progress,
      icon: Icons.nightlight_round,
    );
  }
  if (reply == SupportReplyPromise.late) {
    return (
      title: l.supportStateLateTitle,
      body: l.supportStateLateBody,
      tone: StatusTone.action,
      icon: Icons.hourglass_empty_rounded,
    );
  }
  if (reply == SupportReplyPromise.tomorrow) {
    return (
      title: l.supportStateReceivedTitle,
      body: l.supportStateTomorrowBody,
      tone: StatusTone.progress,
      icon: Icons.schedule_rounded,
    );
  }
  return (
    title: l.supportStateReceivedTitle,
    body: l.supportStateTodayBody,
    tone: StatusTone.progress,
    icon: Icons.schedule_rounded,
  );
}

/// The state line shown under the last message while waiting for us.
class SupportStateNotice extends StatelessWidget {
  const SupportStateNotice({
    required this.reply,
    required this.isOpen,
    super.key,
  });

  final SupportReplyPromise reply;
  final bool isOpen;

  @override
  Widget build(BuildContext context) {
    final copy = supportStateCopy(L.of(context), reply: reply, isOpen: isOpen);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: InfoNotice(
        title: copy.title,
        message: copy.body,
        tone: copy.tone,
        icon: copy.icon,
      ),
    );
  }
}

/// The greeting bubble before the first message.
class SupportGreetingBubble extends StatelessWidget {
  const SupportGreetingBubble({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final textStyle = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.86,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.md,
            ),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: const BorderRadiusDirectional.only(
                topStart: Radius.circular(AppRadius.lg),
                topEnd: Radius.circular(AppRadius.lg),
                bottomStart: Radius.circular(AppRadius.xs),
                bottomEnd: Radius.circular(AppRadius.lg),
              ),
              border: Border.all(color: c.hairline),
            ),
            child: Text(
              text,
              textDirection: Bidi.detectRtlDirectionality(text)
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              style: textStyle.bodyLarge?.copyWith(color: c.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

/// The member's deliveries, up to [limit] until "See more", plus "Something
/// else". Used inline before the first message and inside the sheet after a
/// solved line.
class SupportDeliveryChoices extends StatelessWidget {
  const SupportDeliveryChoices({
    required this.deals,
    required this.onPick,
    required this.onSomethingElse,
    this.expanded = false,
    this.onSeeMore,
    this.limit = 3,
    this.wrappedInCard = true,
    super.key,
  });

  final List<SupportDealCard> deals;
  final ValueChanged<SupportDealCard> onPick;
  final VoidCallback onSomethingElse;
  final bool expanded;
  final VoidCallback? onSeeMore;
  final int limit;
  final bool wrappedInCard;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final visible = expanded || deals.length <= limit
        ? deals
        : deals.take(limit).toList(growable: false);
    final rows = <Widget>[
      for (final deal in visible)
        _SupportDealRow(deal: deal, onTap: () => onPick(deal)),
      if (!expanded && deals.length > limit && onSeeMore != null)
        Center(
          child: TextButton(
            onPressed: onSeeMore,
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSpace.minTapTarget,
                AppSpace.minTapTarget,
              ),
            ),
            child: Text(l.supportSeeMore),
          ),
        ),
      SupportSomethingElseRow(onTap: onSomethingElse),
    ];
    final list = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, color: c.hairline),
          rows[i],
        ],
      ],
    );
    if (!wrappedInCard) return list;
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: list,
    );
  }
}

class _SupportDealRow extends StatelessWidget {
  const _SupportDealRow({required this.deal, required this.onTap});

  final SupportDealCard deal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final title = supportDealName(l, deal);
    final subtitle = supportDealSubtitle(context, deal);
    return Semantics(
      button: true,
      label: '$title, $subtitle',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm,
              ),
              child: Row(
                children: [
                  ParcelThumb(category: deal.itemCategory, size: 48),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: text.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          subtitle,
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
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
}

class SupportSomethingElseRow extends StatelessWidget {
  const SupportSomethingElseRow({required this.onTap, super.key});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: l.supportSomethingElse,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm,
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.surfaceSunken,
                      borderRadius: AppRadius.rMd,
                    ),
                    child: Icon(
                      Icons.forum_outlined,
                      size: AppIconSize.large,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Text(l.supportSomethingElse, style: text.titleSmall),
                  ),
                  const SizedBox(width: AppSpace.sm),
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
}

/// The centered `<title>, <city> → <city>` label shown whenever a message's
/// delivery differs from the one before it.
class SupportDeliveryLabel extends StatelessWidget {
  const SupportDeliveryLabel({required this.deal, super.key});

  final SupportDealCard deal;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final label = supportDeliveryLabelText(l, deal);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xs, bottom: AppSpace.sm),
      child: Center(
        child: Semantics(
          label: label,
          excludeSemantics: true,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.xs,
            ),
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: AppRadius.rPill,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.storefront_outlined,
                  size: AppIconSize.small,
                  color: c.textSecondary,
                ),
                const SizedBox(width: AppSpace.xs),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: text.labelMedium?.copyWith(color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The privacy banner during an active dispute of the subject delivery.
class SupportPrivacyBanner extends StatelessWidget {
  const SupportPrivacyBanner({required this.otherName, super.key});

  final String otherName;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final words = l.supportPrivateBanner(otherName);
    return Semantics(
      container: true,
      label: words,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.sm,
        ),
        decoration: BoxDecoration(
          color: c.infoSoft,
          borderRadius: AppRadius.rMd,
        ),
        child: Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: AppIconSize.medium,
              color: c.info,
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                words,
                style: text.bodyMedium?.copyWith(color: c.onInfoSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The removable attached-delivery card above the composer.
class SupportAttachedCard extends StatelessWidget {
  const SupportAttachedCard({
    required this.deal,
    required this.onRemove,
    super.key,
  });

  final SupportDealCard? deal;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final title = supportDealName(l, deal);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: AppRadius.rLg,
        border: Border.all(color: c.hairline),
        boxShadow: context.elevation.card,
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpace.sm,
        AppSpace.sm,
        AppSpace.xs,
        AppSpace.sm,
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: ParcelThumb(
              category: deal?.itemCategory ?? ItemCategory.unknown,
              size: 44,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Semantics(
              label: '$title, ${l.supportAttached}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    l.supportAttached,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: onRemove,
            tooltip: l.supportRemoveDelivery,
            style: IconButton.styleFrom(
              fixedSize: const Size.square(AppSpace.minTapTarget),
            ),
            icon: Icon(Icons.close_rounded, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// The dispute card under the newest delivery message or attachment.
class SupportDisputeCard extends StatelessWidget {
  const SupportDisputeCard({
    required this.deal,
    required this.onOpenDispute,
    super.key,
  });

  final SupportDealCard deal;
  final VoidCallback onOpenDispute;

  @override
  Widget build(BuildContext context) {
    if (!deal.canShowDisputeCard(DateTime.now())) {
      return const SizedBox.shrink();
    }
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final deadline = deal.disputeDeadline == null
        ? null
        : LocaleFormats.dateTime(
            Localizations.localeOf(context),
            deal.disputeDeadline!,
          );
    final body = deal.isSender
        ? (deadline == null
              ? l.supportDisputeBodyNoDeadline(supportOtherName(l, deal))
              : l.supportDisputeBody(supportOtherName(l, deal), deadline))
        : (deadline == null
              ? l.disputePausesYours
              : '${l.disputePausesYours} ${l.disputePossibleUntil(deadline)}');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Semantics(
        container: true,
        child: Container(
          padding: const EdgeInsets.all(AppSpace.lg),
          decoration: BoxDecoration(
            color: c.attentionSoft,
            borderRadius: AppRadius.rLg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.pause_circle_outline_rounded,
                      size: AppIconSize.large,
                      color: c.attention,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      l.supportDisputeTitle,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.sm),
              Text(
                body,
                style: text.bodyMedium?.copyWith(color: c.onAttentionSoft),
              ),
              const SizedBox(height: AppSpace.lg),
              AppButton(label: l.dealActionDispute, onPressed: onOpenDispute),
            ],
          ),
        ),
      ),
    );
  }
}

/// The evidence choice card under the member's own photo.
class SupportEvidenceCard extends StatelessWidget {
  const SupportEvidenceCard({
    required this.message,
    required this.otherName,
    required this.busyAdd,
    required this.busyKeep,
    required this.onAdd,
    required this.onKeep,
    super.key,
  });

  final ChatMessage message;
  final String otherName;
  final bool busyAdd;
  final bool busyKeep;
  final VoidCallback onAdd;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final busy = busyAdd || busyKeep;
    final photo = message.photo;
    final placeholder = Container(
      color: c.surfaceSunken,
      alignment: Alignment.center,
      child: Icon(
        Icons.image_outlined,
        size: AppIconSize.large,
        color: c.textTertiary,
      ),
    );
    final thumb = SizedBox(
      width: 56,
      height: 56,
      child: ClipRRect(
        borderRadius: AppRadius.rMd,
        child: photo == null || message.photoExpired
            ? placeholder
            : CachedNetworkImage(
                imageUrl: photo.url,
                cacheKey: chatPhotoCacheKey(
                  conversationKey: SupportChatSource.key,
                  messageId: message.id,
                  url: photo.url,
                ),
                fit: BoxFit.cover,
                placeholder: (_, _) => placeholder,
                errorWidget: (_, _, _) => placeholder,
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Semantics(
        container: true,
        child: Container(
          padding: const EdgeInsets.all(AppSpace.md),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: AppRadius.rLg,
            border: Border.all(color: c.hairline),
            boxShadow: context.elevation.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    image: true,
                    label: l.supportEvidenceTitle,
                    excludeSemantics: true,
                    child: thumb,
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.supportEvidenceTitle, style: text.titleSmall),
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          l.supportEvidenceBody(otherName),
                          style: text.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              AppButton(
                label: l.supportEvidenceAdd,
                isLoading: busyAdd,
                onPressed: busy ? null : onAdd,
              ),
              const SizedBox(height: AppSpace.sm),
              AppButton(
                label: l.supportEvidenceKeep,
                variant: AppButtonVariant.outline,
                isLoading: busyKeep,
                onPressed: busy ? null : onKeep,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The quiet line after the member decided about the photo evidence.
class SupportEvidenceResult extends StatelessWidget {
  const SupportEvidenceResult({required this.added, super.key});

  final bool added;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Semantics(
          liveRegion: true,
          child: Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                added
                    ? Icons.check_circle_outline_rounded
                    : Icons.lock_outline_rounded,
                size: AppIconSize.small,
                color: c.textSecondary,
              ),
              Text(
                added ? l.supportEvidenceAdded : l.supportEvidenceDeclined,
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A staff-sent button message: a card with one button.
class SupportStaffButtonCard extends StatelessWidget {
  const SupportStaffButtonCard({
    required this.message,
    required this.onPressed,
    super.key,
  });

  final ChatMessage message;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final label = supportButtonLabel(
      l,
      message.button,
      done: message.buttonDone,
    );
    final body = message.body.trim();
    if (label.isEmpty && body.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.86,
          ),
          child: Semantics(
            container: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: AppRadius.rLg,
                border: Border.all(color: c.hairline),
                boxShadow: context.elevation.card,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (body.isNotEmpty) ...[
                    Text(
                      body,
                      textDirection: Bidi.detectRtlDirectionality(body)
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      style: text.bodyLarge?.copyWith(color: c.textPrimary),
                    ),
                    if (label.isNotEmpty) const SizedBox(height: AppSpace.md),
                  ],
                  if (label.isNotEmpty)
                    AppButton(label: label, onPressed: onPressed),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Solved" divider line; under the last one, the hint to write again.
class SupportSolvedLine extends StatelessWidget {
  const SupportSolvedLine({required this.showHint, super.key});

  final bool showHint;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xs, bottom: AppSpace.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: l.supportSolved,
            excludeSemantics: true,
            child: Row(
              children: [
                Expanded(child: Divider(color: c.hairline)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: AppIconSize.medium,
                        color: c.success,
                      ),
                      const SizedBox(width: AppSpace.xs),
                      Text(
                        l.supportSolved,
                        style: text.titleSmall?.copyWith(
                          color: c.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: Divider(color: c.hairline)),
              ],
            ),
          ),
          if (showHint) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              l.supportSolvedHint,
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
