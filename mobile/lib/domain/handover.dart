/// Pickup and delivery handover.
///
/// ## The one invariant this file exists to make structurally true
///
/// **The traveller can never obtain the delivery code.** The server refuses
/// them with `403 not_authorized`, and its handover-state payload hard-codes
/// `traveler_can_view_delivery_code: false`. This client mirrors that shape
/// rather than reimplementing the rule:
///
/// * [RevealedCode] is the *only* type that carries plaintext. It is
///   constructed exclusively from the sender-only reveal endpoints, is never
///   held by a repository, never written to storage, never logged, and never
///   embedded in any other model — including [HandoverState], which is the
///   object both parties receive.
/// * [HandoverState.travelerCanViewDeliveryCode] is parsed and exposed
///   precisely so a test can assert it, and so no screen ever has to invent
///   the answer.
///
/// The 30-minute buffer is likewise the server's clock. The client renders a
/// countdown to `delivery_code_available_at` and, when it elapses, *asks the
/// server again*. It never treats its own timer reaching zero as permission.
library;

import 'json.dart';
import 'parcel_catalogue.dart';

enum HandoverCodeStatus {
  buffered,
  active,
  used,
  locked,
  superseded,
  cancelled,
  unknown,
}

enum HandoverKind { pickup, delivery, unknown }

enum PickupDifferenceStatus { waiting, confirmed, declined, withdrawn, unknown }

/// A different parcel taken at pickup: what changed from what was posted, its
/// status, and when it was declared and answered. The photo has its own signed
/// route keyed by [id].
class PickupDifference {
  const PickupDifference({
    required this.id,
    required this.status,
    required this.packagingChanged,
    required this.hasPhoto,
    this.items,
    this.postedItems,
    this.weightKg,
    this.postedWeightKg,
    this.category,
    this.categoryLabels,
    this.createdAt,
    this.closedAt,
  });

  static PickupDifference? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final id = readInt(json['id']);
    if (id == null) return null;
    final category = readString(json['category'])?.trim();
    final rawLabels = readObject(json['category_labels']);
    final labels = rawLabels == null
        ? null
        : LocalizedLabels.fromJson(rawLabels);
    return PickupDifference(
      id: id,
      status: readEnum(
        json['status'],
        PickupDifferenceStatus.values,
        fallback: PickupDifferenceStatus.unknown,
      ),
      packagingChanged: readBool(json['packaging_changed']),
      items: readInt(json['items']),
      postedItems: readInt(json['posted_items']),
      weightKg: readDouble(json['weight_kg']),
      postedWeightKg: readDouble(json['posted_weight_kg']),
      category: category == null || category.isEmpty ? null : category,
      categoryLabels: labels == null || labels.isEmpty ? null : labels,
      hasPhoto: readBool(json['has_photo']),
      createdAt: readDate(json['created_at']),
      closedAt: readDate(json['closed_at']),
    );
  }

  final int id;
  final PickupDifferenceStatus status;
  final bool packagingChanged;
  final int? items;
  final int? postedItems;
  final double? weightKg;
  final double? postedWeightKg;
  final String? category;
  final LocalizedLabels? categoryLabels;
  final bool hasPhoto;
  final DateTime? createdAt;
  final DateTime? closedAt;

  bool get isWaiting => status == PickupDifferenceStatus.waiting;
  bool get isConfirmed => status == PickupDifferenceStatus.confirmed;
  bool get isDeclined => status == PickupDifferenceStatus.declined;
}

/// What the state endpoint says about one of the two codes.
///
/// Carries no code material. `exists` goes false once a code leaves its live
/// statuses, which is itself deliberate: a traveller cannot learn from here
/// whether a code was used or locked.
class HandoverCodeSlot {
  const HandoverCodeSlot({
    required this.exists,
    required this.status,
    this.lockedUntil,
    this.rotation,
  });

  static HandoverCodeSlot fromJson(Object? raw) {
    final json = readObject(raw);
    if (json == null) {
      return const HandoverCodeSlot(
        exists: false,
        status: HandoverCodeStatus.unknown,
      );
    }
    return HandoverCodeSlot(
      exists: readBool(json['exists']),
      status: readEnum(
        json['status'],
        HandoverCodeStatus.values,
        fallback: HandoverCodeStatus.unknown,
      ),
      lockedUntil: readDate(json['locked_until']),
      rotation: readInt(json['rotation']),
    );
  }

  final bool exists;
  final HandoverCodeStatus status;

  /// Set while a code is in a timed lockout after too many wrong attempts.
  final DateTime? lockedUntil;

  final int? rotation;
}

/// `GET /api/deals/<id>/handover`.
///
/// The same JSON shape reaches both parties; only the `can*` booleans differ.
/// Neither projection contains code material.
class HandoverState {
  const HandoverState({
    required this.dealStatusRaw,
    required this.inDeliveryCodeBuffer,
    required this.pickup,
    required this.delivery,
    required this.canRevealPickupCode,
    required this.canRevealDeliveryCode,
    required this.travelerCanViewDeliveryCode,
    required this.canSubmitPickupCode,
    required this.canSubmitDeliveryCode,
    this.canDeclareDifference = false,
    this.canAnswerDifference = false,
    this.difference,
    this.pickupConfirmedAt,
    this.deliveryCodeAvailableAt,
    this.deliveryCodeReleasedAt,
    this.deliveryConfirmedAt,
  });

  static HandoverState? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    return HandoverState(
      dealStatusRaw: readText(json['deal_status']),
      pickupConfirmedAt: readDate(json['pickup_confirmed_at']),
      deliveryCodeAvailableAt: readDate(json['delivery_code_available_at']),
      deliveryCodeReleasedAt: readDate(json['delivery_code_released_at']),
      deliveryConfirmedAt: readDate(json['delivery_confirmed_at']),
      inDeliveryCodeBuffer: readBool(json['in_delivery_code_buffer']),
      pickup: HandoverCodeSlot.fromJson(json['pickup']),
      delivery: HandoverCodeSlot.fromJson(json['delivery']),
      canRevealPickupCode: readBool(json['can_reveal_pickup_code']),
      canRevealDeliveryCode: readBool(json['can_reveal_delivery_code']),
      travelerCanViewDeliveryCode: readBool(
        json['traveler_can_view_delivery_code'],
      ),
      canSubmitPickupCode: readBool(json['can_submit_pickup_code']),
      canSubmitDeliveryCode: readBool(json['can_submit_delivery_code']),
      canDeclareDifference: readBool(json['can_declare_difference']),
      canAnswerDifference: readBool(json['can_answer_difference']),
      difference: PickupDifference.maybe(json['difference']),
    );
  }

  final String dealStatusRaw;
  final DateTime? pickupConfirmedAt;

  /// When the 30-minute safety buffer ends. The countdown target, and the only
  /// clock the client is allowed to show.
  final DateTime? deliveryCodeAvailableAt;

  final DateTime? deliveryCodeReleasedAt;
  final DateTime? deliveryConfirmedAt;

  /// True while the buffer is still open. Server-computed.
  final bool inDeliveryCodeBuffer;

  final HandoverCodeSlot pickup;
  final HandoverCodeSlot delivery;

  final bool canRevealPickupCode;
  final bool canRevealDeliveryCode;

  /// Always false. Present so the invariant is assertable from the client
  /// side, not because it could ever be true.
  final bool travelerCanViewDeliveryCode;

  final bool canSubmitPickupCode;
  final bool canSubmitDeliveryCode;
  final bool canDeclareDifference;
  final bool canAnswerDifference;
  final PickupDifference? difference;

  bool get isPickupConfirmed => pickupConfirmedAt != null;
  bool get isDeliveryConfirmed => deliveryConfirmedAt != null;

  /// True while the viewer has any live action on the pickup page: code
  /// reveal/entry, answering a different parcel, or returning to wait.
  bool get canActOnPickup =>
      canRevealPickupCode ||
      canSubmitPickupCode ||
      canAnswerDifference ||
      canDeclareDifference;
}

/// Plaintext. Sender-only, transient, never stored.
///
/// Held in screen state for as long as the sender is looking at it and dropped
/// when they leave. Nothing in this app persists, caches or logs an instance.
class RevealedCode {
  const RevealedCode({
    required this.code,
    required this.formatted,
    required this.kind,
    this.availableAt,
    this.rotation,
  });

  factory RevealedCode.fromJson(Map<String, dynamic> json) => RevealedCode(
    code: readText(json['code']),
    formatted: readText(json['formatted']),
    kind: readEnum(
      json['kind'],
      HandoverKind.values,
      fallback: HandoverKind.unknown,
    ),
    availableAt: readDate(json['available_at']),
    rotation: readInt(json['rotation']),
  );

  /// Ungrouped, for copying.
  final String code;

  /// Grouped `ABCD-EFGH`, for reading aloud. This is what a screen displays.
  final String formatted;

  final HandoverKind kind;
  final DateTime? availableAt;
  final int? rotation;

  /// Never let a code reach a log, a crash report or a `toString()` dump.
  @override
  String toString() => 'RevealedCode(${kind.name}, redacted)';
}

/// The result of submitting a code.
class HandoverSubmission {
  const HandoverSubmission({
    required this.dealId,
    required this.kind,
    required this.dealStatusRaw,
    required this.changed,
  });

  factory HandoverSubmission.fromJson(Map<String, dynamic> json) =>
      HandoverSubmission(
        dealId: readInt(json['deal_id']) ?? 0,
        kind: readEnum(
          json['kind'],
          HandoverKind.values,
          fallback: HandoverKind.unknown,
        ),
        // This is the **Deal's** new status, not the code's.
        dealStatusRaw: readText(json['status']),
        changed: readBool(json['changed']),
      );

  final int dealId;
  final HandoverKind kind;
  final String dealStatusRaw;
  final bool changed;
}

/// What a rejected code submission told us, read from the error envelope.
///
/// Extracted rather than parsed from prose: `attempts_remaining`,
/// `locked_until` and `requires_new_code` are structured fields the server
/// attaches to `handover_code_invalid` and `handover_code_locked`.
class CodeAttemptOutcome {
  const CodeAttemptOutcome({
    this.attemptsRemaining,
    this.lockedUntil,
    this.requiresNewCode = false,
    this.retryAfterSeconds,
  });

  final int? attemptsRemaining;
  final DateTime? lockedUntil;

  /// True once the code is permanently locked — only a sender rotation issues
  /// a usable one again.
  final bool requiresNewCode;

  /// Present on a rate-limit refusal.
  final int? retryAfterSeconds;
}
