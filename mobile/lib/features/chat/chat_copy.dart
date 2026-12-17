/// Words and small shared pieces the chat screens use.
library;

import 'package:flutter/material.dart';

import '../../design/components/route.dart';
import '../../design/tokens.dart';
import '../../domain/chat.dart';
import '../../domain/delivery_request.dart' show ItemCategory;
import '../../domain/json.dart';
import '../../domain/person_photo.dart';
import '../../l10n/app_localizations.dart';
import '../requests/request_labels.dart';

/// The other member's name, or "Deleted account" once they deleted it.
String chatCounterpartyName(L l, ChatThread thread) =>
    thread.counterpartyDeleted ? l.chatDeletedAccount : thread.counterpartyName;

/// The other member's photo, or none once their account is deleted: a deleted
/// account is shown by initials only, whatever the thread row still carries.
PersonPhoto? chatCounterpartyPhoto(ChatThread thread) =>
    thread.counterpartyDeleted ? null : thread.counterpartyPhoto;

/// The viewer's side, or null on a row that carries no role.
bool? chatIsSending(String? viewerRole) => switch (viewerRole) {
  'sender' => true,
  'traveler' => false,
  _ => null,
};

/// The parcel's name as the row names it: title, else its category.
String chatParcelName(L l, ChatThread thread) {
  final title = thread.parcelTitle.trim();
  if (title.isNotEmpty) return title;
  final category = readEnum(
    thread.parcelCategory,
    ItemCategory.values,
    fallback: ItemCategory.unknown,
  );
  if (thread.parcelCategory.trim().isEmpty) return l.parcelFallbackName;
  return itemCategoryLabel(l, category);
}

/// Whether there is a route to draw: both cities, or the server's coarse pair.
bool chatHasRoute(String? pickupCity, String? deliveryCity, String fallback) =>
    ((pickupCity?.trim().isNotEmpty ?? false) &&
        (deliveryCity?.trim().isNotEmpty ?? false)) ||
    fallback.trim().isNotEmpty;

/// The route with the mirrored arrow; the coarse server text only as fallback.
class ChatRoute extends StatelessWidget {
  const ChatRoute({
    required this.pickupCity,
    required this.deliveryCity,
    this.fallback = '',
    this.style,
    this.arrowColor,
    super.key,
  });

  final String? pickupCity;
  final String? deliveryCity;
  final String fallback;
  final TextStyle? style;
  final Color? arrowColor;

  @override
  Widget build(BuildContext context) {
    final from = pickupCity?.trim() ?? '';
    final to = deliveryCity?.trim() ?? '';
    if (from.isNotEmpty && to.isNotEmpty) {
      return InlineRoute(
        stops: [
          InlineRouteStop(label: from),
          InlineRouteStop(label: to),
        ],
        style: style,
        arrowColor: arrowColor,
      );
    }
    final coarse = fallback.trim();
    if (coarse.isEmpty) return const SizedBox.shrink();
    return Text(
      coarse,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// "You're sending" or "You're carrying", with its icon as well as its words.
class ChatPerspectiveTag extends StatelessWidget {
  const ChatPerspectiveTag({required this.sending, super.key});

  final bool sending;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          sending ? Icons.outbox_rounded : Icons.luggage_rounded,
          size: AppIconSize.small,
          color: c.brandStrong,
        ),
        const SizedBox(width: AppSpace.xs),
        Flexible(
          child: Text(
            sending ? l.perspectiveSending : l.perspectiveCarrying,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: c.brandStrong,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// How the app words each report reason.
String chatReportReasonLabel(L l, ChatReportReason reason) => switch (reason) {
  ChatReportReason.spam => l.chatReportReasonSpam,
  ChatReportReason.harassment => l.chatReportReasonHarassment,
  ChatReportReason.scam => l.chatReportReasonScam,
  ChatReportReason.inappropriate => l.chatReportReasonInappropriate,
  ChatReportReason.other => l.chatReportReasonOther,
};
