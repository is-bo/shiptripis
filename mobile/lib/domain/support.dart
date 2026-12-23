/// Wassla Support chat models, parsed strictly from the server contract.
library;

import 'chat.dart';
import 'delivery_request.dart' show ItemCategory;
import 'dispute.dart';
import 'json.dart';

/// Thread state reported by `GET /api/support/chat` and `GET /api/support/messages`.
enum SupportThreadState {
  none,
  waitingUs,
  waitingMember,
  solved;

  static SupportThreadState parse(Object? raw) => readEnum(
    raw,
    SupportThreadState.values,
    fallback: SupportThreadState.none,
  );
}

/// Reply promise bucket reported by the server while waiting for staff.
enum SupportReplyPromise {
  today,
  tomorrow,
  late;

  static SupportReplyPromise parse(Object? raw) => readEnum(
    raw,
    SupportReplyPromise.values,
    fallback: SupportReplyPromise.today,
  );
}

/// What a support message represents.
enum SupportMessageKind {
  text,
  button,
  solved;

  static SupportMessageKind parse(Object? raw) => readEnum(
    raw,
    SupportMessageKind.values,
    fallback: SupportMessageKind.text,
  );
}

/// Action carried by a `kind: "button"` staff message.
enum SupportButtonAction {
  openDispute,
  addEvidence,
  openDelivery,
  none;

  static SupportButtonAction parse(Object? raw) {
    final text = readString(raw);
    if (text == null || text.isEmpty) return SupportButtonAction.none;
    return readEnum(
      text,
      SupportButtonAction.values,
      fallback: SupportButtonAction.none,
    );
  }
}

/// Evidence decision state attached to a member's own photo message.
enum SupportEvidenceState {
  offer,
  added,
  declined;

  static SupportEvidenceState? maybe(Object? raw) {
    final text = readString(raw);
    if (text == null || text.isEmpty) return null;
    return switch (text) {
      'offer' => SupportEvidenceState.offer,
      'added' => SupportEvidenceState.added,
      'declined' => SupportEvidenceState.declined,
      _ => null,
    };
  }
}

/// Brief dispute block nested inside a [SupportDealCard].
class SupportDealDispute {
  const SupportDealDispute({
    required this.id,
    required this.status,
    required this.active,
  });

  static SupportDealDispute? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final id = readInt(json['id']);
    if (id == null || id <= 0) return null;
    return SupportDealDispute(
      id: id,
      status: readEnum(
        json['status'],
        DisputeStatus.values,
        fallback: DisputeStatus.unknown,
      ),
      active: readBool(json['active']),
    );
  }

  final int id;
  final DisputeStatus status;
  final bool active;
}

/// Delivery card returned by `GET /api/support/chat` (`deals` list) and
/// `GET /api/support/messages` (`deals` map keyed by id string).
class SupportDealCard {
  const SupportDealCard({
    required this.id,
    required this.title,
    required this.category,
    required this.status,
    required this.role,
    required this.otherName,
    this.trackingNumber,
    this.pickupCity,
    this.deliveryCity,
    this.deliveredAt,
    this.canOpenDispute = false,
    this.disputeDeadline,
    this.dispute,
  });

  factory SupportDealCard.fromJson(Map<String, dynamic> json) =>
      SupportDealCard(
        id: readInt(json['id']) ?? 0,
        trackingNumber: readTrackingNumber(json['tracking_number']),
        title: readText(json['title']),
        category: readText(json['category']),
        pickupCity: readString(json['pickup_city']),
        deliveryCity: readString(json['delivery_city']),
        status: readText(json['status']),
        role: readText(json['role']),
        otherName: readText(json['other_name']),
        deliveredAt: readDate(json['delivered_at']),
        canOpenDispute: readBool(json['can_open_dispute']),
        disputeDeadline: readDate(json['dispute_deadline']),
        dispute: SupportDealDispute.maybe(json['dispute']),
      );

  final int id;
  final String? trackingNumber;
  final String title;
  final String category;
  final String? pickupCity;
  final String? deliveryCity;
  final String status;

  /// `sender` or `traveler`.
  final String role;
  final String otherName;
  final DateTime? deliveredAt;

  /// Server decision for whether the dispute card may be offered.
  final bool canOpenDispute;
  final DateTime? disputeDeadline;
  final SupportDealDispute? dispute;

  ItemCategory get itemCategory =>
      readEnum(category, ItemCategory.values, fallback: ItemCategory.unknown);

  bool get isSender => role == 'sender';
  bool get hasActiveDispute => dispute?.active ?? false;

  /// True only when the server permits opening a dispute and the deadline, if
  /// any, has not yet passed on the device clock.
  bool canShowDisputeCard(DateTime now) =>
      canOpenDispute &&
      (disputeDeadline == null || disputeDeadline!.isAfter(now));
}

/// Preview of the last message on `GET /api/support/chat`.
class SupportLastMessage {
  const SupportLastMessage({
    required this.body,
    required this.fromStaff,
    required this.kind,
    required this.hasPhoto,
    this.button = SupportButtonAction.none,
    this.createdAt,
  });

  static SupportLastMessage? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    return SupportLastMessage(
      body: readText(json['body']),
      fromStaff: readBool(json['from_staff']),
      kind: SupportMessageKind.parse(json['kind']),
      hasPhoto: readBool(json['has_photo']),
      button: SupportButtonAction.parse(json['button']),
      createdAt: readDate(json['created_at']),
    );
  }

  final String body;
  final bool fromStaff;
  final SupportMessageKind kind;
  final bool hasPhoto;
  final SupportButtonAction button;
  final DateTime? createdAt;
}

/// Summary payload of `GET /api/support/chat`.
class SupportChatSummary {
  const SupportChatSummary({
    required this.enabled,
    required this.state,
    required this.unreadCount,
    required this.waiting,
    required this.reply,
    required this.isOpen,
    this.lastMessage,
    this.opensAt,
    this.deals = const [],
  });

  factory SupportChatSummary.fromJson(Map<String, dynamic> json) =>
      SupportChatSummary(
        enabled: readBool(json['enabled'], fallback: true),
        state: SupportThreadState.parse(json['state']),
        unreadCount: readInt(json['unread_count']) ?? 0,
        lastMessage: SupportLastMessage.maybe(json['last_message']),
        waiting: readBool(json['waiting']),
        reply: SupportReplyPromise.parse(json['reply']),
        isOpen: readBool(json['is_open'], fallback: true),
        opensAt: readDate(json['opens_at']),
        deals: readObjectList(
          json['deals'],
        ).map(SupportDealCard.fromJson).toList(growable: false),
      );

  final bool enabled;
  final SupportThreadState state;
  final int unreadCount;
  final SupportLastMessage? lastMessage;
  final bool waiting;
  final SupportReplyPromise reply;
  final bool isOpen;
  final DateTime? opensAt;
  final List<SupportDealCard> deals;

  bool get hasUnread => unreadCount > 0;
  bool get hasConversation =>
      state != SupportThreadState.none || lastMessage != null;
}

/// Support-specific envelope fields accompanying a page of support history.
class SupportPageMeta {
  const SupportPageMeta({
    required this.state,
    required this.reply,
    required this.isOpen,
    this.opensAt,
    this.deals = const {},
  });

  factory SupportPageMeta.fromJson(Map<String, dynamic> json) {
    final rawDeals = readObject(json['deals']);
    final deals = <int, SupportDealCard>{};
    if (rawDeals != null) {
      for (final entry in rawDeals.entries) {
        final id = int.tryParse(entry.key);
        final cardJson = readObject(entry.value);
        if (id != null && id > 0 && cardJson != null) {
          deals[id] = SupportDealCard.fromJson(cardJson);
        }
      }
    }
    return SupportPageMeta(
      state: SupportThreadState.parse(json['state']),
      reply: SupportReplyPromise.parse(json['reply']),
      isOpen: readBool(json['is_open'], fallback: true),
      opensAt: readDate(json['opens_at']),
      deals: deals,
    );
  }

  final SupportThreadState state;
  final SupportReplyPromise reply;
  final bool isOpen;
  final DateTime? opensAt;
  final Map<int, SupportDealCard> deals;
}

/// Parses one support message payload into the shared [ChatMessage] model.
ChatMessage parseSupportMessage(Map<String, dynamic> json) => ChatMessage(
  id: readInt(json['id']) ?? 0,
  matchId: 0,
  senderId: 0,
  body: readText(json['body']),
  photo: ChatPhoto.maybe(json['photo']),
  photoExpired: readBool(json['photo_expired']),
  createdAt: readDate(json['created_at']),
  readAt: readDate(json['read_at']),
  clientMessageId: readString(json['client_message_id']),
  fromStaff: readBool(json['from_staff']),
  kind: SupportMessageKind.parse(json['kind']),
  button: SupportButtonAction.parse(json['button']),
  dealId: readInt(json['deal_id']),
  evidence: SupportEvidenceState.maybe(json['evidence']),
  buttonDone: readBool(json['button_done']),
);
