/// The Deal: a funded (or funding) agreement between one sender and one
/// traveller, and the object the whole delivery lifecycle hangs off.
///
/// `GET /api/deals/<id>` returns the aggregate — terms, allocations, recipient,
/// handover, protection, dispute, cancellation availability and ratings — in
/// one response. That is deliberate on the server's part and this client
/// honours it: the deal screen makes **one** call, not eight.
///
/// Every lifecycle instant here is server-issued and nullable. The client
/// never computes one. `protection_ends_at` in particular lives on the Deal
/// and *not* on the handover payload, so a protection countdown reads it from
/// here.
library;

import '../core/money/money.dart';
import 'cancellation.dart';
import 'communication_language.dart';
import 'delivery_request.dart' show ItemCategory;
import 'dispute.dart';
import 'find_travelers.dart' show TravelerRating;
import 'handover.dart';
import 'json.dart';
import 'money_perspective.dart';
import 'parcel_catalogue.dart';
import 'payment.dart';
import 'payout.dart';
import 'person_photo.dart';
import 'progress.dart';
import 'rating.dart';
import 'transport_mode.dart';

enum DealStatus {
  offerAccepted,
  paymentRequired,
  funded,
  pickupReady,
  pickedUp,
  inTransit,
  deliveryReady,
  deliveryConfirmed,
  protectionWindow,
  completed,
  cancelled,
  expired,
  paymentFailed,
  disputed,
  refunded,
  partiallyRefunded,
  unknown;

  /// Money has not been taken yet.
  bool get needsFunding =>
      this == paymentRequired || this == paymentFailed || this == offerAccepted;

  bool get isFinished =>
      this == completed ||
      this == cancelled ||
      this == expired ||
      this == refunded ||
      this == partiallyRefunded;

  /// Chat closes on these. `disputed` is deliberately not among them — parties
  /// in a dispute still need to talk.
  bool get closesChat =>
      this == completed ||
      this == cancelled ||
      this == expired ||
      this == refunded ||
      this == partiallyRefunded;
}

/// Whether this Deal is still a live shipment. Server-owned.
enum ActivityState {
  active,
  completed,
  cancelled,
  unknown;

  static ActivityState parse(String? raw) => switch (raw) {
    'active' => active,
    'completed' => completed,
    'cancelled' => cancelled,
    _ => unknown,
  };

  String get wire => switch (this) {
    active => 'active',
    completed => 'completed',
    cancelled => 'cancelled',
    unknown => '',
  };
}

class DealTerms {
  const DealTerms({
    required this.currency,
    required this.isLegacy,
    this.travelerReward,
    this.commissionRateBps,
    this.platformFee,
    this.senderTotal,
    this.boostAmount,
    this.boostTravelerBonus,
    this.boostPlatformFee,
    this.travelerTotal,
    this.platformTotal,
    this.senderTotalWithBoost,
    this.businessSettingsVersion,
    this.pricingVersion,
  });

  static DealTerms? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final currency = readText(json['currency']).isEmpty
        ? 'EUR'
        : readText(json['currency']);
    return DealTerms(
      currency: currency,
      travelerReward: Money.minorOrNull(
        json['traveler_reward_minor'],
        currency: currency,
      ),
      commissionRateBps: readInt(json['commission_rate_bps']),
      platformFee: Money.minorOrNull(
        json['platform_fee_minor'],
        currency: currency,
      ),
      senderTotal: Money.minorOrNull(
        json['sender_total_minor'],
        currency: currency,
      ),
      boostAmount: Money.minorOrNull(
        json['boost_amount_minor'],
        currency: currency,
      ),
      boostTravelerBonus: Money.minorOrNull(
        json['boost_traveler_bonus_minor'],
        currency: currency,
      ),
      boostPlatformFee: Money.minorOrNull(
        json['boost_platform_fee_minor'],
        currency: currency,
      ),
      travelerTotal: Money.minorOrNull(
        json['traveler_total_minor'],
        currency: currency,
      ),
      platformTotal: Money.minorOrNull(
        json['platform_total_minor'],
        currency: currency,
      ),
      senderTotalWithBoost: Money.minorOrNull(
        json['sender_total_with_boost_minor'],
        currency: currency,
      ),
      businessSettingsVersion: readInt(json['business_settings_version']),
      pricingVersion: readString(json['pricing_version']),
      isLegacy: readBool(json['is_legacy']),
    );
  }

  final String currency;

  /// What the traveller is paid.
  final Money? travelerReward;

  final int? commissionRateBps;

  /// Added on top of the reward.
  final Money? platformFee;

  /// What the sender pays. Frozen at acceptance.
  final Money? senderTotal;
  final Money? boostAmount;
  final Money? boostTravelerBonus;
  final Money? boostPlatformFee;
  final Money? travelerTotal;
  final Money? platformTotal;
  final Money? senderTotalWithBoost;

  final int? businessSettingsVersion;
  final String? pricingVersion;
  final bool isLegacy;

  /// The final amount this party sees, using only server-published totals.
  /// Historical rows without Boost totals fall back to their original terms.
  Money? totalFor(MoneyPerspective perspective) => switch (perspective) {
    MoneyPerspective.sender => senderTotalWithBoost ?? senderTotal,
    MoneyPerspective.traveler => travelerTotal ?? travelerReward,
  };
}

enum LegAllocationStatus {
  pendingPayment,
  funded,
  inTransit,
  released,
  completed,
  cancelled,
  unknown,
}

class LegAllocation {
  const LegAllocation({
    required this.id,
    required this.journeyLegId,
    required this.position,
    required this.status,
    this.allocatedWeightKg,
    this.reservedAt,
    this.expiresAt,
    this.releasedAt,
    this.releaseReason,
  });

  factory LegAllocation.fromJson(Map<String, dynamic> json) => LegAllocation(
    id: readInt(json['id']) ?? 0,
    journeyLegId: readInt(json['journey_leg_id']) ?? 0,
    position: readInt(json['journey_leg_position']) ?? 0,
    status: readEnum(
      json['status'],
      LegAllocationStatus.values,
      fallback: LegAllocationStatus.unknown,
    ),
    allocatedWeightKg: readDouble(json['allocated_weight_kg']),
    reservedAt: readDate(json['reserved_at']),
    expiresAt: readDate(json['expires_at']),
    releasedAt: readDate(json['released_at']),
    releaseReason: readString(json['release_reason']),
  );

  final int id;
  final int journeyLegId;
  final int position;
  final LegAllocationStatus status;
  final double? allocatedWeightKg;
  final DateTime? reservedAt;

  /// When an unfunded reservation lapses. The sender's funding deadline.
  final DateTime? expiresAt;

  final DateTime? releasedAt;
  final String? releaseReason;
}

/// The constraints on payout timing from `protection.payout_floor`.
class DealPayoutFloor {
  const DealPayoutFloor({
    required this.gateOpen,
    this.protectionEndsAt,
    this.fundedScheduledArrivalFloorAt,
    this.payoutEligibleFrom,
    this.basis,
    this.serverTime,
  });

  factory DealPayoutFloor.fromJson(Map<String, dynamic> json) =>
      DealPayoutFloor(
        protectionEndsAt: readDate(json['protection_ends_at']),
        fundedScheduledArrivalFloorAt: readDate(
          json['funded_scheduled_arrival_floor_at'],
        ),
        payoutEligibleFrom: readDate(json['payout_eligible_from']),
        basis: readString(json['basis']),
        gateOpen: readBool(json['gate_open']),
        serverTime: readDate(json['server_time']),
      );

  static DealPayoutFloor? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : DealPayoutFloor.fromJson(json);
  }

  final DateTime? protectionEndsAt;
  final DateTime? fundedScheduledArrivalFloorAt;
  final DateTime? payoutEligibleFrom;
  final String? basis;
  final bool gateOpen;
  final DateTime? serverTime;
}

/// The protection window and the payout it gates.
class ProtectionState {
  const ProtectionState({
    this.protectionEndsAt,
    this.deliveryConfirmedAt,
    this.payout,
    this.payoutFloor,
  });

  static ProtectionState? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final payout = readObject(json['payout']);
    final floor = readObject(json['payout_floor']);
    return ProtectionState(
      protectionEndsAt: readDate(json['protection_ends_at']),
      deliveryConfirmedAt: readDate(json['delivery_confirmed_at']),
      payout: payout == null ? null : DealPayout.fromJson(payout),
      payoutFloor: floor == null ? null : DealPayoutFloor.fromJson(floor),
    );
  }

  final DateTime? protectionEndsAt;
  final DateTime? deliveryConfirmedAt;

  /// Null until the finance side has created the row.
  final DealPayout? payout;

  /// Constraints on release timing, including the funded arrival floor.
  final DealPayoutFloor? payoutFloor;

  bool get isActive {
    final ends = protectionEndsAt;
    return ends != null && ends.isAfter(DateTime.now());
  }
}

enum DealRouteBasis {
  fundedSnapshot,
  liveJourney,
  unknown;

  static DealRouteBasis parse(String? raw) => switch (raw) {
    'funded_snapshot' => fundedSnapshot,
    'live_journey' => liveJourney,
    _ => unknown,
  };
}

class DealRouteEndpoint {
  const DealRouteEndpoint({
    required this.kind,
    required this.name,
    required this.displayLabel,
    this.id,
    this.placeType,
    this.iataCode,
    this.countryCode,
    this.parentName,
    this.timeZone,
    this.latitude,
    this.longitude,
  });

  factory DealRouteEndpoint.fromJson(Map<String, dynamic> json) =>
      DealRouteEndpoint(
        kind: readText(json['kind']),
        id: readInt(json['id']),
        name: readText(json['name']),
        displayLabel: readText(json['display_label']),
        placeType: readString(json['place_type']),
        iataCode: readString(json['iata_code']),
        countryCode: readString(json['country_code']),
        parentName: readString(json['parent_name']),
        timeZone: readString(json['time_zone']),
        latitude: readDouble(json['latitude']),
        longitude: readDouble(json['longitude']),
      );

  static DealRouteEndpoint? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : DealRouteEndpoint.fromJson(json);
  }

  final String kind;
  final int? id;
  final String name;
  final String displayLabel;
  final String? placeType;
  final String? iataCode;
  final String? countryCode;
  final String? parentName;

  /// The IANA zone of the city this endpoint is in; null falls back to the
  /// phone's clock.
  final String? timeZone;

  /// Where the city or airport is on Earth; null when the server has none, and
  /// always null for a place a person named themselves.
  final double? latitude;
  final double? longitude;

  bool get isAirport =>
      placeType == 'airport' || (iataCode != null && iataCode!.isNotEmpty);
}

class DealRouteLeg {
  const DealRouteLeg({
    required this.position,
    required this.mode,
    this.legId,
    this.origin,
    this.destination,
    this.departAt,
    this.arriveAt,
    this.carriesParcel = true,
  });

  factory DealRouteLeg.fromJson(Map<String, dynamic> json) => DealRouteLeg(
    legId: readInt(json['leg_id']),
    position: readInt(json['position']) ?? 0,
    mode: TransportMode.parse(json['mode']),
    origin: DealRouteEndpoint.maybe(json['origin']),
    destination: DealRouteEndpoint.maybe(json['destination']),
    departAt: readDate(json['depart_at']),
    arriveAt: readDate(json['arrive_at']),
    carriesParcel: readBool(json['carries_parcel'], fallback: true),
  );

  final int? legId;
  final int position;
  final TransportMode mode;
  final DealRouteEndpoint? origin;
  final DealRouteEndpoint? destination;
  final DateTime? departAt;
  final DateTime? arriveAt;
  final bool carriesParcel;
}

/// The traveller's handover detail for one of the two stops a parcel uses,
/// frozen when the deal was funded. Only the two parties of a funded deal ever
/// receive it.
class DealHandoverStop {
  const DealHandoverStop({
    required this.isPickup,
    required this.position,
    this.note = '',
    this.windowStart,
    this.windowEnd,
  });

  factory DealHandoverStop.fromJson(Map<String, dynamic> json) =>
      DealHandoverStop(
        isPickup: json['role'] != 'dropoff',
        position: readInt(json['position']) ?? 0,
        note: readText(json['handover_note']),
        windowStart: readDate(json['window_start']),
        windowEnd: readDate(json['window_end']),
      );

  /// Pickup or drop-off.
  final bool isPickup;

  /// The journey stop's position: a pickup is where leg `position` begins and
  /// a drop-off is where leg `position - 1` ends.
  final int position;
  final String note;
  final DateTime? windowStart;
  final DateTime? windowEnd;

  bool get hasWindow => windowStart != null && windowEnd != null;
  bool get hasDetail => note.isNotEmpty || hasWindow;
}

class DealRoute {
  const DealRoute({
    required this.basis,
    required this.legs,
    this.journeyId,
    this.handoverStops = const [],
  });

  factory DealRoute.fromJson(Map<String, dynamic> json) {
    final rawLegs = readObjectList(json['legs']);
    final legs = rawLegs.map(DealRouteLeg.fromJson).toList()
      ..sort((a, b) => a.position.compareTo(b.position));

    return DealRoute(
      basis: DealRouteBasis.parse(readString(json['basis'])),
      journeyId: readInt(json['journey_id']),
      legs: legs,
      handoverStops: readObjectList(
        json['handover_stops'],
      ).map(DealHandoverStop.fromJson).toList(growable: false),
    );
  }

  static DealRoute? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : DealRoute.fromJson(json);
  }

  final DealRouteBasis basis;
  final int? journeyId;
  final List<DealRouteLeg> legs;

  /// Where and when the traveller said they would hand over, for this deal's
  /// two stops. Empty when they said nothing.
  final List<DealHandoverStop> handoverStops;
}

/// The payout block nested on a Deal. Thinner than the standalone [Payout].
class DealPayout {
  const DealPayout({
    required this.status,
    required this.method,
    this.amount,
    this.eligibleAt,
    this.paidAt,
  });

  factory DealPayout.fromJson(Map<String, dynamic> json) => DealPayout(
    status: readEnum(
      json['status'],
      PayoutStatus.values,
      fallback: PayoutStatus.unknown,
    ),
    method: readEnum(
      json['method'],
      PayoutMethod.values,
      fallback: PayoutMethod.unknown,
    ),
    amount: Money.eurCentsOrNull(json['amount_eur_cents']),
    eligibleAt: readDate(json['eligible_at']),
    paidAt: readDate(json['paid_at']),
  );

  final PayoutStatus status;
  final PayoutMethod method;
  final Money? amount;
  final DateTime? eligibleAt;
  final DateTime? paidAt;
}

/// The recipient, projected for whoever is asking.
///
/// The traveller never receives the recipient's email or phone at any stage —
/// so the platform stays between them — and receives the name only after
/// pickup is confirmed.
class RecipientView {
  const RecipientView({
    required this.recorded,
    this.fullName,
    this.email,
    this.phone,
    this.deliveryNote,
    this.communicationLanguage,
    this.revision,
    this.updatedAt,
  });

  static RecipientView? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    return RecipientView(
      // The sender's full projection has no `recorded` key; its presence at
      // all means a recipient exists.
      recorded: readBool(json['recorded'], fallback: true),
      fullName: readString(json['full_name']),
      email: readString(json['email']),
      phone: readString(json['phone']),
      deliveryNote: readString(json['delivery_note']),
      // Absent on the traveller's projection, and absent entirely against a
      // deployment older than the preference. `maybe` keeps those two cases
      // distinguishable from a stored blank, which the server itself already
      // resolves to English.
      communicationLanguage: CommunicationLanguage.maybe(
        json['communication_language'],
      ),
      revision: readInt(json['revision']),
      updatedAt: readDate(json['updated_at']),
    );
  }

  final bool recorded;
  final String? fullName;

  /// Sender-only. Never rendered on a traveller screen and never logged.
  final String? email;

  /// Sender-only.
  final String? phone;

  final String? deliveryNote;

  /// Sender-only, and the language of the recipient's delivery-code email.
  ///
  /// Null means the server did not send the field to this viewer — it never
  /// means English. An edit form reads it to preserve what is stored rather
  /// than re-deriving it from the sender's own preference.
  final CommunicationLanguage? communicationLanguage;

  final int? revision;
  final DateTime? updatedAt;

  /// True when this viewer got the full record rather than the existence flag.
  bool get isFullRecord => email != null;

  @override
  String toString() => 'RecipientView(recorded: $recorded, details redacted)';
}

class NoShowRecord {
  const NoShowRecord({required this.party, this.recordedAt, this.note});

  static NoShowRecord? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    return NoShowRecord(
      party: readText(json['party']),
      recordedAt: readDate(json['recorded_at']),
      note: readString(json['note']),
    );
  }

  final String party;
  final DateTime? recordedAt;
  final String? note;
}

/// The five booleans a Deal list row carries about what the viewer may do now.
///
/// The server computes them with the same functions as the detail's `handover`
/// and `ratings` blocks, so reading them here is reading the detail's answer
/// without fetching the detail. They carry no code material and no instants.
class DealAttentionFlags {
  const DealAttentionFlags({
    this.canRevealPickupCode = false,
    this.canSubmitPickupCode = false,
    this.canRevealDeliveryCode = false,
    this.canSubmitDeliveryCode = false,
    this.canDeclareDifference = false,
    this.canAnswerDifference = false,
    this.canRate = false,
  });

  static DealAttentionFlags? maybe(Object? raw) {
    if (raw is! Map) return null;
    return DealAttentionFlags(
      canRevealPickupCode: readBool(raw['can_reveal_pickup_code']),
      canSubmitPickupCode: readBool(raw['can_submit_pickup_code']),
      canRevealDeliveryCode: readBool(raw['can_reveal_delivery_code']),
      canSubmitDeliveryCode: readBool(raw['can_submit_delivery_code']),
      canDeclareDifference: readBool(raw['can_declare_difference']),
      canAnswerDifference: readBool(raw['can_answer_difference']),
      canRate: readBool(raw['can_rate']),
    );
  }

  final bool canRevealPickupCode;
  final bool canSubmitPickupCode;
  final bool canRevealDeliveryCode;
  final bool canSubmitDeliveryCode;
  final bool canDeclareDifference;
  final bool canAnswerDifference;
  final bool canRate;

  bool get canActOnPickup =>
      canRevealPickupCode ||
      canSubmitPickupCode ||
      canDeclareDifference ||
      canAnswerDifference;
}

/// The other party on a Deal projection, as a list row or the detail names them.
class DealCounterparty {
  const DealCounterparty({
    required this.id,
    required this.name,
    this.photo,
    this.publicProfileId,
    this.rating,
    this.completedDeliveries,
    this.identityVerified,
  });

  static DealCounterparty? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final rating = readObject(json['rating']);
    return DealCounterparty(
      id: readInt(json['id']) ?? 0,
      name: readText(json['name']),
      photo: PersonPhoto.maybe(json['photo']),
      publicProfileId: readString(json['public_profile_id']),
      rating: rating == null ? null : TravelerRating.fromJson(rating),
      completedDeliveries: readInt(json['completed_deliveries']),
      identityVerified: json['identity_verified'] is bool
          ? json['identity_verified'] as bool
          : null,
    );
  }

  final int id;
  final String name;
  final PersonPhoto? photo;

  /// Present only while the other party's public profile is visible.
  final String? publicProfileId;

  /// List-row trust summary; null when absent or the member is not public.
  final TravelerRating? rating;
  final int? completedDeliveries;
  final bool? identityVerified;
}

/// The parcel a Deal names: title, category and weight, plus its item photo id
/// on list rows and its product lines on the Deal detail.
class DealParcelMini {
  const DealParcelMini({
    required this.title,
    required this.category,
    this.weightKg,
    this.itemPhotoMediaId,
    this.products = const [],
  });

  static DealParcelMini? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    return DealParcelMini(
      title: readText(json['title']),
      category: readEnum(
        json['category'],
        ItemCategory.values,
        fallback: ItemCategory.unknown,
      ),
      weightKg: readDouble(json['weight_kg']),
      itemPhotoMediaId: readInt(json['item_photo_media_id']),
      products: readObjectList(
        json['products'],
      ).map(ParcelProduct.fromJson).toList(growable: false),
    );
  }

  final String title;
  final ItemCategory category;
  final double? weightKg;
  final int? itemPhotoMediaId;
  final List<ParcelProduct> products;
}

class Deal {
  const Deal({
    required this.id,
    required this.senderId,
    required this.travelerId,
    required this.status,
    required this.isLegacy,
    required this.legAllocations,
    this.acceptedOfferId,
    this.matchId,
    this.deliveryRequestId,
    this.journeyId,
    this.trackingNumber,
    this.pickupCity,
    this.deliveryCity,
    this.pickupCountryCode,
    this.deliveryCountryCode,
    this.legs,
    this.counterparty,
    this.parcel,
    this.openIssue = false,
    this.cancellationReason,
    this.fundedAt,
    this.agreedPickupAt,
    this.pickupConfirmedAt,
    this.deliveryCodeAvailableAt,
    this.deliveryCodeReleasedAt,
    this.deliveryConfirmedAt,
    this.protectionEndsAt,
    this.ratingWindowEndsAt,
    this.completedAt,
    this.cancelledAt,
    this.terms,
    this.recipient,
    this.handover,
    this.protection,
    this.dispute,
    this.cancellation,
    this.ratings,
    this.attention,
    this.noShow,
    this.payoutSummary,
    this.activityState = ActivityState.unknown,
    this.fundedScheduledArrivalFloorAt,
    this.route,
    this.availableActions = const [],
    this.tracking = const [],
    this.serverTime,
    this.createdAt,
    this.updatedAt,
  });

  factory Deal.fromJson(Map<String, dynamic> json) => Deal(
    id: readInt(json['id']) ?? 0,
    acceptedOfferId: readInt(json['accepted_offer_id']),
    matchId: readInt(json['match_id']),
    deliveryRequestId: readInt(json['delivery_request_id']),
    journeyId: readInt(json['journey_id']),
    trackingNumber: readTrackingNumber(json['tracking_number']),
    pickupCity: readString(json['pickup_city']),
    deliveryCity: readString(json['delivery_city']),
    pickupCountryCode: readString(json['pickup_country_code']),
    deliveryCountryCode: readString(json['delivery_country_code']),
    legs: json['legs'] is List
        ? (readObjectList(json['legs']).map(DealRouteLeg.fromJson).toList()
            ..sort((a, b) => a.position.compareTo(b.position)))
        : null,
    counterparty: DealCounterparty.maybe(json['counterparty']),
    parcel: DealParcelMini.maybe(json['parcel']),
    openIssue: readBool(json['open_issue']),
    senderId: readInt(json['sender_id']) ?? 0,
    travelerId: readInt(json['traveler_id']) ?? 0,
    status: readEnum(
      json['status'],
      DealStatus.values,
      fallback: DealStatus.unknown,
    ),
    activityState: readEnum(
      json['activity_state'],
      ActivityState.values,
      fallback: ActivityState.unknown,
    ),
    isLegacy: readBool(json['is_legacy']),
    cancellationReason: readString(json['cancellation_reason']),
    fundedAt: readDate(json['funded_at']),
    agreedPickupAt: readDate(json['agreed_pickup_at']),
    pickupConfirmedAt: readDate(json['pickup_confirmed_at']),
    deliveryCodeAvailableAt: readDate(json['delivery_code_available_at']),
    deliveryCodeReleasedAt: readDate(json['delivery_code_released_at']),
    deliveryConfirmedAt: readDate(json['delivery_confirmed_at']),
    fundedScheduledArrivalFloorAt: readDate(
      json['funded_scheduled_arrival_floor_at'],
    ),
    protectionEndsAt: readDate(json['protection_ends_at']),
    ratingWindowEndsAt: readDate(json['rating_window_ends_at']),
    completedAt: readDate(json['completed_at']),
    cancelledAt: readDate(json['cancelled_at']),
    terms: DealTerms.maybe(json['terms']),
    legAllocations:
        (readObjectList(
            json['leg_allocations'],
          ).map(LegAllocation.fromJson).toList()
          ..sort((a, b) => a.position.compareTo(b.position))),
    recipient: RecipientView.maybe(json['recipient']),
    handover: HandoverState.maybe(json['handover']),
    protection: ProtectionState.maybe(json['protection']),
    dispute: DisputeSummary.maybe(json['dispute']),
    cancellation: CancellationAvailability.maybe(json['cancellation']),
    ratings: RatingState.maybe(json['ratings']),
    attention: DealAttentionFlags.maybe(json['attention']),
    noShow: NoShowRecord.maybe(json['no_show']),
    payoutSummary: PayoutMobile.maybe(json['payout_summary']),
    route: DealRoute.maybe(json['route']),
    availableActions: (json['available_actions'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(growable: false),
    tracking:
        (readObjectList(json['tracking']).map(TrackingLeg.fromJson).toList()
          ..sort((a, b) => a.position.compareTo(b.position))),
    serverTime: readDate(json['server_time']),
    createdAt: readDate(json['created_at']),
    updatedAt: readDate(json['updated_at']),
  );

  final int id;
  final int? acceptedOfferId;
  final int? matchId;
  final int? deliveryRequestId;

  /// The legs carrying this parcel, with the steps the server reports for
  /// each. Empty until the deal is funded. Statements, not status: nothing in
  /// the deal moves because of them.
  final List<TrackingLeg> tracking;

  /// The parcel's number, shown to both parties.
  final String? trackingNumber;

  /// Public city labels for the route, as the list/detail projection sends
  /// them. Null on a legacy payload or a route entry that names no city.
  final String? pickupCity;
  final String? deliveryCity;
  final String? pickupCountryCode;
  final String? deliveryCountryCode;

  /// The carrying legs from the list projection, with current times. Null on
  /// a detail read (which carries `route.legs` instead) or when unfunded.
  final List<DealRouteLeg>? legs;

  /// The other party and the parcel, on a list row only. Null on a detail
  /// read, which names neither.
  final DealCounterparty? counterparty;
  final DealParcelMini? parcel;

  /// A live shipment problem or an open dispute exists on this Deal.
  final bool openIssue;
  final int? journeyId;
  final int senderId;
  final int travelerId;
  final DealStatus status;
  final ActivityState activityState;
  final bool isLegacy;
  final String? cancellationReason;

  // ---- Server-issued lifecycle instants. Never computed here. ----

  /// The privacy boundary: exact locations and chat unlock from here.
  final DateTime? fundedAt;

  final DateTime? agreedPickupAt;
  final DateTime? pickupConfirmedAt;

  /// End of the 30-minute delivery-code safety buffer.
  final DateTime? deliveryCodeAvailableAt;

  final DateTime? deliveryCodeReleasedAt;
  final DateTime? deliveryConfirmedAt;

  /// The frozen scheduled-arrival instant — the payout floor.
  final DateTime? fundedScheduledArrivalFloorAt;

  /// End of the 48-hour protection window. Payout waits for it; a dispute
  /// freezes it.
  final DateTime? protectionEndsAt;

  final DateTime? ratingWindowEndsAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;

  final DealTerms? terms;
  final List<LegAllocation> legAllocations;

  // ---- Detail-only blocks. Absent on the list projection. ----

  final RecipientView? recipient;
  final HandoverState? handover;
  final ProtectionState? protection;
  final DisputeSummary? dispute;
  final CancellationAvailability? cancellation;
  final RatingState? ratings;

  /// The viewer's pending actions, as the **list** row states them.
  ///
  /// Null on a detail read (which carries the full `handover` and `ratings`
  /// blocks instead) and from a server that predates K5.
  final DealAttentionFlags? attention;
  final NoShowRecord? noShow;
  final PayoutMobile? payoutSummary;
  final DealRoute? route;
  final List<String> availableActions;
  final DateTime? serverTime;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isFunded => fundedAt != null;

  bool isSender(int viewerId) => viewerId == senderId;

  MoneyPerspective? moneyPerspectiveFor(int viewerId) =>
      MoneyPerspective.resolve(
        viewerId: viewerId,
        senderId: senderId,
        travelerId: travelerId,
      );

  int counterpartyId(int viewerId) =>
      viewerId == senderId ? travelerId : senderId;

  /// A dispute is open and money is frozen behind it.
  bool get hasActiveDispute => dispute?.isActive ?? false;

  /// The deadline for funding, from the reservation held on the journey legs.
  /// Null once funded or when no reservation carries one.
  DateTime? get fundingDeadline {
    if (isFunded) return null;
    final deadlines = legAllocations
        .where((a) => a.status == LegAllocationStatus.pendingPayment)
        .map((a) => a.expiresAt)
        .whereType<DateTime>()
        .toList(growable: false);
    if (deadlines.isEmpty) return null;
    return deadlines.reduce((a, b) => a.isBefore(b) ? a : b);
  }
}
