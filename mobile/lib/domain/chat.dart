/// Chat.
///
/// Two server rules the client mirrors rather than reimplements:
///
/// * **Reading outlives writing.** A thread stays listed and readable after a
///   delivery closes; only sending stops. The server publishes `can_send` per
///   thread and the composer is gated on that, never inferred from a status.
///
/// * **An unfunded V1 deal cannot chat.** The eligibility pre-flight returns
///   `eligible: false` with `reason: payment_pending`; a rejected send carries
///   the same reason in its structured response. [ChatBlockReason] carries
///   that vocabulary so the UI can explain the block and offer the payment
///   screen instead of showing a dead composer.
library;

import 'json.dart';
import 'person_photo.dart';
import 'support.dart';

/// Why the server refused a send.
enum ChatBlockReason {
  ok,
  notAParty,
  noAcceptedOffer,

  /// The V1 deal exists but has not been funded. The sender can fix this.
  paymentPending,

  matchClosed,
  productRequestRetired,

  /// One of the two members blocks the other. The conversation stays
  /// readable; only sending stops.
  blocked,

  /// Support chat is switched off. History stays readable and email is offered.
  supportChatOff,
  unknown;

  static ChatBlockReason parse(Object? raw) => readEnum(
    raw,
    ChatBlockReason.values,
    fallback: ChatBlockReason.unknown,
    aliases: const {
      'v1_payment_unavailable': ChatBlockReason.paymentPending,
      'support_chat_off': ChatBlockReason.supportChatOff,
    },
  );

  /// The one block a sender can act on themselves.
  bool get isFixableByFunding => this == paymentPending;
}

/// Why a member reports a message. The server's codes.
enum ChatReportReason {
  spam,
  harassment,
  scam,
  inappropriate,
  other;

  String get code => name;
}

/// The server's pre-flight answer for one conversation.
///
/// This is intentionally fetched before history. An unfunded match has no
/// readable thread yet, and asking the history endpoint first turns the
/// expected `payment_pending` state into a generic permission error.
class ChatEligibility {
  const ChatEligibility({
    required this.eligible,
    required this.reason,
    required this.matchId,
    this.blockedByMe = false,
    this.staffCanRead = false,
  });

  factory ChatEligibility.fromJson(Map<String, dynamic> json) =>
      ChatEligibility(
        eligible: readBool(json['eligible']),
        reason: ChatBlockReason.parse(json['reason']),
        matchId: readInt(json['match_id']) ?? 0,
        blockedByMe: readBool(json['blocked_by_me']),
        staffCanRead: readBool(json['staff_can_read']),
      );

  final bool eligible;
  final ChatBlockReason reason;
  final int matchId;

  /// The viewer blocks the other member, so the app offers to unblock.
  final bool blockedByMe;

  /// Staff may read this chat while the deal has an open dispute.
  final bool staffCanRead;

  /// Closed, blocked, and disabled-support conversations remain readable even
  /// though they are not writable.
  bool get canReadHistory =>
      eligible ||
      reason == ChatBlockReason.matchClosed ||
      reason == ChatBlockReason.blocked ||
      reason == ChatBlockReason.supportChatOff;
}

class ChatThread {
  const ChatThread({
    required this.matchId,
    required this.counterpartyId,
    required this.counterpartyName,
    required this.route,
    required this.statusRaw,
    required this.canSend,
    required this.unreadCount,
    this.dealId,
    this.lastMessage,
    this.lastMessageAt,
    this.lastMessageRemoved = false,
    this.lastMessageHasPhoto = false,
    this.counterpartyPhoto,
    this.counterpartyProfileId,
    this.viewerRole,
    this.parcelTitle = '',
    this.parcelCategory = '',
    this.pickupCity,
    this.deliveryCity,
    this.counterpartyDeleted = false,
    this.blockedByMe = false,
  });

  factory ChatThread.fromJson(Map<String, dynamic> json) {
    final parcel = readObject(json['parcel']);
    return ChatThread(
      matchId: readInt(json['match_id']) ?? 0,
      // Null on a legacy match that never became a Deal.
      dealId: readInt(json['deal_id']),
      counterpartyId: readInt(json['counterparty_id']) ?? 0,
      counterpartyName: readText(json['counterparty_name']),
      counterpartyPhoto: PersonPhoto.maybe(json['counterparty_photo']),
      counterpartyProfileId: readString(json['counterparty_profile_id']),
      viewerRole: readString(json['viewer_role']),
      parcelTitle: readText(parcel?['title']),
      parcelCategory: readText(parcel?['category']),
      pickupCity: readString(json['pickup_city']),
      deliveryCity: readString(json['delivery_city']),
      route: readText(json['route']),
      statusRaw: readText(json['status']),
      canSend: readBool(json['can_send']),
      lastMessage: readString(json['last_message']),
      lastMessageAt: readDate(json['last_message_at']),
      lastMessageRemoved: readBool(json['last_message_removed']),
      lastMessageHasPhoto: readBool(json['last_message_has_photo']),
      unreadCount: readInt(json['unread_count']) ?? 0,
      counterpartyDeleted: readBool(json['counterparty_deleted']),
      blockedByMe: readBool(json['blocked_by_me']),
    );
  }

  final int matchId;
  final int? dealId;
  final int counterpartyId;
  final String counterpartyName;

  /// Null when they have none, and when the account is gone.
  final PersonPhoto? counterpartyPhoto;

  /// The other member's public profile id when their profile is visible to
  /// this viewer; null otherwise.
  final String? counterpartyProfileId;

  /// The viewer's side in this match: `sender` or `traveler`.
  final String? viewerRole;

  /// The match's parcel, as a list row names it.
  final String parcelTitle;
  final String parcelCategory;

  /// Public city labels; null on a payload that carries none.
  final String? pickupCity;
  final String? deliveryCity;

  /// Coarse city pair only — never an address.
  final String route;

  /// The **Match** status, not the Deal status.
  final String statusRaw;

  /// The only thing the composer is enabled from.
  final bool canSend;

  final String? lastMessage;
  final DateTime? lastMessageAt;

  /// Wassla removed the last message; its text is never sent.
  final bool lastMessageRemoved;

  /// The last message carries a photo.
  final bool lastMessageHasPhoto;
  final int unreadCount;

  /// The other member deleted their account; the app names them so.
  final bool counterpartyDeleted;

  /// The viewer blocks the other member.
  final bool blockedByMe;

  bool get hasUnread => unreadCount > 0;
}

/// A photo attached to a chat message. [url] is short-lived and never stored
/// on disk or logged.
class ChatPhoto {
  const ChatPhoto({
    required this.url,
    required this.width,
    required this.height,
  });

  static ChatPhoto? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final url = readString(json['url']);
    final width = readInt(json['width']);
    final height = readInt(json['height']);
    if (url == null || url.isEmpty) return null;
    return ChatPhoto(
      url: url,
      width: (width != null && width > 0) ? width : 0,
      height: (height != null && height > 0) ? height : 0,
    );
  }

  final String url;
  final int width;
  final int height;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.matchId,
    required this.senderId,
    required this.body,
    this.removed = false,
    this.photo,
    this.photoExpired = false,
    this.createdAt,
    this.readAt,
    this.clientMessageId,
    this.fromStaff = false,
    this.kind = SupportMessageKind.text,
    this.button = SupportButtonAction.none,
    this.dealId,
    this.evidence,
    this.buttonDone = false,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: readInt(json['id']) ?? 0,
    matchId: readInt(json['match_id']) ?? 0,
    senderId: readInt(json['sender_id']) ?? 0,
    body: readText(json['body']),
    removed: readBool(json['removed']),
    photo: ChatPhoto.maybe(json['photo']),
    photoExpired: readBool(json['photo_expired']),
    createdAt: readDate(json['created_at']),
    readAt: readDate(json['read_at']),
    clientMessageId: readString(json['client_message_id']),
  );

  final int id;
  final int matchId;
  final int senderId;
  final String body;

  /// Wassla removed this message after a report; [body] is empty.
  final bool removed;

  /// Short-lived signed photo info, or null when there is no photo.
  final ChatPhoto? photo;

  /// True when the photo aged out past retention and is no longer available.
  final bool photoExpired;
  final DateTime? createdAt;
  final DateTime? readAt;
  final String? clientMessageId;

  /// Support chat fields; unused by match chat.
  final bool fromStaff;
  final SupportMessageKind kind;
  final SupportButtonAction button;
  final int? dealId;
  final SupportEvidenceState? evidence;
  final bool buttonDone;

  bool isMine(int viewerId) => senderId == viewerId;
}

/// One page of history, oldest first within the page.
class ChatMessagePage {
  const ChatMessagePage({
    required this.count,
    required this.messages,
    required this.hasMore,
    this.oldestId,
    this.latestId,
    this.next,
    this.support,
  });

  factory ChatMessagePage.fromJson(Map<String, dynamic> json) =>
      _parsePage(json, ChatMessage.fromJson);

  factory ChatMessagePage.fromSupportJson(Map<String, dynamic> json) =>
      _parsePage(
        json,
        parseSupportMessage,
        support: SupportPageMeta.fromJson(json),
      );

  static ChatMessagePage _parsePage(
    Map<String, dynamic> json,
    ChatMessage Function(Map<String, dynamic>) decode, {
    SupportPageMeta? support,
  }) {
    final messages = readObjectList(
      json['results'],
    ).map(decode).toList(growable: false);
    return ChatMessagePage(
      count: readInt(json['count']) ?? messages.length,
      messages: messages,
      // `next` keeps older deployments readable. Cursor-aware deployments
      // publish `has_more`, whose meaning follows the selected direction.
      hasMore:
          (json.containsKey('has_more') && readBool(json['has_more'])) ||
          readString(json['next']) != null,
      oldestId:
          readInt(json['oldest_id']) ??
          (messages.isEmpty ? null : messages.first.id),
      latestId:
          readInt(json['latest_id']) ??
          (messages.isEmpty ? null : messages.last.id),
      next: readString(json['next']),
      support: support,
    );
  }

  final int count;
  final List<ChatMessage> messages;
  final bool hasMore;
  final int? oldestId;
  final int? latestId;
  final String? next;
  final SupportPageMeta? support;
}

/// The persistent outbox state of an unsent message.
enum PendingMessageState { waiting, refused }

/// A message the user wrote that has not been acknowledged by the server yet.
///
/// Kept separate from [ChatMessage] so an optimistic bubble can never be
/// mistaken for a delivered one — it has no server id and renders with its own
/// pending or refused affordance.
class PendingChatMessage {
  const PendingChatMessage({
    required this.localId,
    required this.body,
    required this.createdAt,
    this.conversationKey = '',
    this.dealId,
    this.photoFileName,
    this.photoPath,
    this.photoWidth,
    this.photoHeight,
    this.state = PendingMessageState.waiting,
    this.offline = false,
    this.lastError,
  });

  final String conversationKey;
  final String localId;
  final String body;

  /// Delivery id attached to a support message; persisted across restarts.
  final int? dealId;
  final String? photoFileName;

  /// Resolved path on disk for display/sending; never persisted in the index.
  final String? photoPath;
  final int? photoWidth;
  final int? photoHeight;
  final DateTime createdAt;
  final PendingMessageState state;

  /// True when the latest attempt failed because there was no connection.
  final bool offline;

  /// In-memory error from the latest refusal (e.g. `chat_photo_invalid`).
  final Object? lastError;

  bool get hasPhoto => photoFileName != null || photoPath != null;
  bool get hasFailed => state == PendingMessageState.refused;

  PendingChatMessage copyWith({
    PendingMessageState? state,
    String? photoPath,
    bool? offline,
    Object? lastError,
    bool clearError = false,
  }) => PendingChatMessage(
    conversationKey: conversationKey,
    localId: localId,
    body: body,
    dealId: dealId,
    photoFileName: photoFileName,
    photoPath: photoPath ?? this.photoPath,
    photoWidth: photoWidth,
    photoHeight: photoHeight,
    createdAt: createdAt,
    state: state ?? this.state,
    offline: offline ?? this.offline,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );

  PendingChatMessage failed([Object? error]) => copyWith(
    state: PendingMessageState.refused,
    offline: false,
    lastError: error,
  );

  PendingChatMessage waiting({bool offline = false}) => copyWith(
    state: PendingMessageState.waiting,
    offline: offline,
    clearError: true,
  );

  PendingChatMessage retrying() => waiting(offline: false);
}

/// Someone the viewer blocks, as Profile lists them.
class BlockedPerson {
  const BlockedPerson({
    required this.userId,
    required this.name,
    required this.deleted,
    this.blockedAt,
  });

  factory BlockedPerson.fromJson(Map<String, dynamic> json) => BlockedPerson(
    userId: readInt(json['user_id']) ?? 0,
    name: readText(json['name']),
    deleted: readBool(json['deleted']),
    blockedAt: readDate(json['blocked_at']),
  );

  final int userId;
  final String name;

  /// They deleted their account since.
  final bool deleted;
  final DateTime? blockedAt;
}
