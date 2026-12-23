/// Words and small shared pieces the chat screens use.
library;

import 'package:flutter/material.dart';

import '../../design/components/route.dart';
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

ItemCategory chatParcelCategory(ChatThread thread) => readEnum(
  thread.parcelCategory,
  ItemCategory.values,
  fallback: ItemCategory.unknown,
);

/// The parcel's name as a row names it: title, else its category.
String parcelDisplayName(L l, String rawTitle, String rawCategory) {
  final title = rawTitle.trim();
  if (title.isNotEmpty) return title;
  if (rawCategory.trim().isEmpty) return l.parcelFallbackName;
  return itemCategoryLabel(
    l,
    readEnum(rawCategory, ItemCategory.values, fallback: ItemCategory.unknown),
  );
}

/// The parcel's name as the row names it: title, else its category.
String chatParcelName(L l, ChatThread thread) =>
    parcelDisplayName(l, thread.parcelTitle, thread.parcelCategory);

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

/// How the app words each report reason.
String chatReportReasonLabel(L l, ChatReportReason reason) => switch (reason) {
  ChatReportReason.spam => l.chatReportReasonSpam,
  ChatReportReason.harassment => l.chatReportReasonHarassment,
  ChatReportReason.scam => l.chatReportReasonScam,
  ChatReportReason.inappropriate => l.chatReportReasonInappropriate,
  ChatReportReason.other => l.chatReportReasonOther,
};
