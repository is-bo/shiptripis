/// A sender's delivery request.
///
/// Only `schema_version == 2` exists in V1. Version 1 rows are the retired
/// airport/DZD contract and are structurally empty of V1 fields; the client
/// neither creates nor renders them as live requests.
///
/// `travelerReward` and `boostEur` are sent only to travelers. The owner sees
/// `isBoosted` here and their own price on `/pricing`.
library;

import '../core/money/money.dart';
import 'json.dart';
import 'location.dart';
import 'canonical_place.dart';
import 'parcel_catalogue.dart';

enum RequestStatus {
  awaitingDeposit,
  pendingApproval,
  open,
  matched,
  inTransit,
  delivered,
  completed,
  cancelled,
  expired,
  rejected,
  unknown;

  bool get isFinished =>
      this == completed ||
      this == cancelled ||
      this == expired ||
      this == rejected;

  /// No longer a live shipment: finished, or delivered and inside protection.
  ///
  /// The server projects a request's status from its latest Deal
  /// (`apps.parcels.lifecycle`), so `delivered` and `cancelled` here are the
  /// same facts as that Deal's `completed` and `cancelled` activity buckets —
  /// and a reservation that lapsed before funding reopens the request rather
  /// than settling it. Home and Deliveries used to rebuild this from a full
  /// Deal list, which only ever held its first page (K5).
  bool get isSettled => isFinished || this == delivered;

  /// Pending approval, open and awaiting deposit can be cancelled through the
  /// parcel endpoint; anything later belongs to the Deal cancellation workflow.
  bool get isCancellableAsRequest =>
      this == open || this == awaitingDeposit || this == pendingApproval;
}

enum ItemCategory {
  documents,
  smallBox,
  electronics,
  clothing,
  medicine,
  food,
  beautyCare,
  other,
  unknown,
}

/// The category as the API names it. One home: the create body and the draft
/// quote must classify a parcel the same way, or the quote is priced for a
/// different parcel than the one posted.
String itemCategoryWire(ItemCategory category) => switch (category) {
  ItemCategory.smallBox => 'small_box',
  ItemCategory.beautyCare => 'beauty_care',
  ItemCategory.unknown => 'other',
  _ => category.name,
};

/// What a stored parcel image is for.
///
/// The required photograph of the item is not interchangeable with anything
/// a sender adds afterwards, so the distinction is carried on the wire rather
/// than inferred from position in a list.
enum ParcelMediaPurpose { itemPhoto, attachment, unknown }

class ParcelMedia {
  const ParcelMedia({
    required this.id,
    required this.contentType,
    required this.bytes,
    this.purpose = ParcelMediaPurpose.itemPhoto,
  });

  factory ParcelMedia.fromJson(Map<String, dynamic> json) => ParcelMedia(
    id: readInt(json['id']) ?? 0,
    contentType: readText(json['content_type']),
    bytes: readInt(json['bytes']) ?? 0,
    purpose: switch (readText(json['purpose'])) {
      'item_photo' => ParcelMediaPurpose.itemPhoto,
      'attachment' => ParcelMediaPurpose.attachment,
      // An older build's response carried no purpose at all. Treating that as
      // `unknown` rather than guessing keeps a legacy row out of the
      // "this is the item" slot instead of promoting it there by accident.
      '' => ParcelMediaPurpose.unknown,
      _ => ParcelMediaPurpose.unknown,
    },
  );

  final int id;
  final String contentType;
  final int bytes;
  final ParcelMediaPurpose purpose;

  bool get isItemPhoto => purpose == ParcelMediaPurpose.itemPhoto;
}

class DeliveryRequest {
  const DeliveryRequest({
    required this.id,
    required this.senderId,
    required this.status,
    required this.schemaVersion,
    required this.title,
    required this.handlingNotes,
    required this.category,
    required this.categoryKey,
    this.products = const [],
    this.requiresApproval = false,
    required this.fragile,
    required this.media,
    required this.acknowledgements,
    this.itemPhotoMediaId,
    this.trackingNumber,
    this.targetTravelerId,
    this.pickupLocation,
    this.deliveryLocation,
    this.pickupPlace,
    this.deliveryPlace,
    this.readyWindowStart,
    this.readyWindowEnd,
    this.deadlineAt,
    this.actualWeightKg,
    this.lengthCm,
    this.widthCm,
    this.heightCm,
    this.declaredValue,
    this.travelerReward,
    this.boostEur,
    this.totalOfferedReward,
    this.isBoosted = false,
    this.createdAt,
    this.updatedAt,
    this.serverDeadlinePassed,
  });

  factory DeliveryRequest.fromJson(Map<String, dynamic> json) =>
      DeliveryRequest(
        id: readInt(json['id']) ?? 0,
        senderId: readInt(json['sender_id']) ?? 0,
        targetTravelerId: readInt(json['target_traveler_id']),
        status: readEnum(
          json['status'],
          RequestStatus.values,
          fallback: RequestStatus.unknown,
        ),
        schemaVersion: readInt(json['schema_version']) ?? 0,
        pickupLocation: AppLocation.maybe(json['pickup_location']),
        deliveryLocation: AppLocation.maybe(json['delivery_location']),
        pickupPlace: _place(json['pickup_place']),
        deliveryPlace: _place(json['delivery_place']),
        readyWindowStart: readDate(json['ready_window_start']),
        readyWindowEnd: readDate(json['ready_window_end']),
        deadlineAt: readDate(json['deadline_at']),
        actualWeightKg: readDouble(json['actual_weight_kg']),
        lengthCm: readDouble(json['length_cm']),
        widthCm: readDouble(json['width_cm']),
        heightCm: readDouble(json['height_cm']),
        declaredValue: Money.eurCentsOrNull(json['declared_value_eur_cents']),
        travelerReward: Money.eurCentsOrNull(json['traveler_reward_eur_cents']),
        boostEur: Money.eurCentsOrNull(json['boost_eur_cents']),
        totalOfferedReward: Money.eurCentsOrNull(
          json['total_offered_reward_eur_cents'],
        ),
        isBoosted: readBool(json['is_boosted']),
        title: readText(json['title']),
        handlingNotes: readText(json['handling_notes']),
        category: readEnum(
          json['category'],
          ItemCategory.values,
          fallback: ItemCategory.unknown,
        ),
        categoryKey: readText(json['category']),
        products: readObjectList(
          json['products'],
        ).map(ParcelProduct.fromJson).toList(growable: false),
        requiresApproval: readBool(json['requires_approval']),
        fragile: readBool(json['fragile']),
        media: readObjectList(
          json['media'],
        ).map(ParcelMedia.fromJson).toList(growable: false),
        acknowledgements: SafetyAcknowledgements.fromJson(json),
        itemPhotoMediaId: readInt(json['item_photo_media_id']),
        trackingNumber: readTrackingNumber(json['tracking_number']),
        createdAt: readDate(json['created_at']),
        updatedAt: readDate(json['updated_at']),
        serverDeadlinePassed: switch (json['deadline_passed']) {
          final bool value => value,
          _ => null,
        },
      );

  final int id;
  final int senderId;

  /// The parcel's number. The server sends it to the sender only.
  final String? trackingNumber;

  /// Set when the sender addressed this request to one traveller. A private
  /// request is invisible to everyone else.
  final int? targetTravelerId;

  final RequestStatus status;
  final int schemaVersion;

  /// Exact only for the sender, or for a traveller whose Deal is funded.
  /// Coarse for everyone else. Ask [AppLocation.isExact] rather than assuming.
  final AppLocation? pickupLocation;
  final AppLocation? deliveryLocation;
  final CanonicalPlace? pickupPlace;
  final CanonicalPlace? deliveryPlace;

  final DateTime? readyWindowStart;
  final DateTime? readyWindowEnd;
  final DateTime? deadlineAt;

  final double? actualWeightKg;
  final double? lengthCm;
  final double? widthCm;
  final double? heightCm;

  final Money? declaredValue;

  /// The fixed reward the traveler receives. Sent only to travelers.
  final Money? travelerReward;

  /// Traveler's Boost bonus. Sent only to travelers.
  final Money? boostEur;

  /// Total reward offered to the traveler (reward + boost). Sent only to
  /// travelers.
  final Money? totalOfferedReward;

  /// Whether a Boost is active on this request. Sent to both sides without
  /// disclosing the other side's amount.
  final bool isBoosted;

  final String title;
  final String handlingNotes;

  /// The legacy summary enum, kept for summary cards.
  final ItemCategory category;

  /// The raw summary category key the server sent, paired with [category].
  final String categoryKey;

  /// The declared product lines, sent to a signed-in viewer. Only the sender's
  /// copy carries their value.
  final List<ParcelProduct> products;

  final bool requiresApproval;
  final bool fragile;
  final List<ParcelMedia> media;

  /// The required photograph of the item, named by the server rather than
  /// searched for in [media]. Null only on a legacy row posted before the
  /// rule existed.
  final int? itemPhotoMediaId;

  final SafetyAcknowledgements acknowledgements;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isV1 => schemaVersion >= 2;
  bool get isCanonical =>
      schemaVersion >= 3 && pickupPlace != null && deliveryPlace != null;
  bool get isTargeted => targetTravelerId != null;
  bool get hasItemPhoto => itemPhotoMediaId != null;
  bool get hasDimensions =>
      lengthCm != null && widthCm != null && heightCm != null;

  bool get isExpired {
    final deadline = deadlineAt;
    return deadline != null && deadline.isBefore(DateTime.now());
  }

  /// An open request nobody took by its deadline. The server's own answer when
  /// it sent one; otherwise the same rule read from [deadlineAt].
  bool get deadlinePassed =>
      serverDeadlinePassed ?? (status == RequestStatus.open && isExpired);

  /// The server's `deadline_passed`, when the payload carried it.
  final bool? serverDeadlinePassed;
}

CanonicalPlace? _place(Object? raw) {
  final value = readObject(raw);
  return value == null ? null : CanonicalPlace.fromJson(value);
}

/// The five declarations a sender must make before a request can be published.
///
/// Recorded separately rather than as one blanket agreement because they are
/// five distinct claims about a physical object crossing a border, and a
/// dispute may turn on exactly one of them.
class SafetyAcknowledgements {
  const SafetyAcknowledgements({
    required this.descriptionIsAccurate,
    required this.itemIsLegal,
    required this.noProhibitedGoods,
    required this.declaredValueIsAccurate,
    required this.customsResponsibilitiesUnderstood,
  });

  factory SafetyAcknowledgements.fromJson(Map<String, dynamic> json) =>
      SafetyAcknowledgements(
        descriptionIsAccurate: readBool(json['description_is_accurate']),
        itemIsLegal: readBool(json['item_is_legal']),
        noProhibitedGoods: readBool(json['no_prohibited_goods']),
        declaredValueIsAccurate: readBool(json['declared_value_is_accurate']),
        customsResponsibilitiesUnderstood: readBool(
          json['customs_responsibilities_understood'],
        ),
      );

  const SafetyAcknowledgements.none()
    : descriptionIsAccurate = false,
      itemIsLegal = false,
      noProhibitedGoods = false,
      declaredValueIsAccurate = false,
      customsResponsibilitiesUnderstood = false;

  final bool descriptionIsAccurate;
  final bool itemIsLegal;
  final bool noProhibitedGoods;
  final bool declaredValueIsAccurate;
  final bool customsResponsibilitiesUnderstood;

  bool get allConfirmed =>
      descriptionIsAccurate &&
      itemIsLegal &&
      noProhibitedGoods &&
      declaredValueIsAccurate &&
      customsResponsibilitiesUnderstood;

  Map<String, dynamic> toJson() => {
    'description_is_accurate': descriptionIsAccurate,
    'item_is_legal': itemIsLegal,
    'no_prohibited_goods': noProhibitedGoods,
    'declared_value_is_accurate': declaredValueIsAccurate,
    'customs_responsibilities_understood': customsResponsibilitiesUnderstood,
  };
}
