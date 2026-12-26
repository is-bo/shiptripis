/// The sender's Boost: an amount, in euros, paid to have a parcel seen first.
///
/// The amount the sender picks is what they pay in all. A Boost raises ranking
/// and cannot make an incompatible traveler compatible. The server states this
/// as a literal contract field, `affects_compatibility`, hard-coded false, and
/// the client surfaces it as [BoostState.affectsCompatibility] so the copy on
/// screen is backed by the API rather than by a promise in a comment. Neither
/// Wassla's fee nor the traveler's share is sent here.
library;

import '../core/money/money.dart';
import 'json.dart';

/// The limits a client may show before the sender chooses a Boost, in what they
/// pay.
class BoostPolicy {
  const BoostPolicy({
    required this.currency,
    required this.enabled,
    required this.minimumSenderCost,
    required this.maximumSenderCost,
    required this.settingsVersion,
    required this.affectsCompatibility,
    required this.hasExpiry,
  });

  factory BoostPolicy.fromJson(Map<String, dynamic> json) => BoostPolicy(
    currency: readText(json['currency']).isEmpty
        ? 'EUR'
        : readText(json['currency']),
    enabled: readBool(json['enabled']),
    minimumSenderCost: Money.eurCents(
      readInt(json['minimum_sender_cost_eur_cents']) ?? 0,
    ),
    maximumSenderCost: Money.eurCents(
      readInt(json['maximum_sender_cost_eur_cents']) ?? 10000,
    ),
    settingsVersion: readInt(json['settings_version']) ?? 0,
    affectsCompatibility: readBool(json['affects_compatibility']),
    hasExpiry: readBool(json['has_expiry']),
  );

  final String currency;
  final bool enabled;
  final Money minimumSenderCost;
  final Money maximumSenderCost;
  final int settingsVersion;
  final bool affectsCompatibility;
  final bool hasExpiry;
}

/// A history audit event when a sender sets or updates a Boost.
class BoostIntentHistoryEvent {
  const BoostIntentHistoryEvent({
    required this.reason,
    required this.senderCost,
    required this.createdAt,
  });

  factory BoostIntentHistoryEvent.fromJson(Map<String, dynamic> json) =>
      BoostIntentHistoryEvent(
        reason: readText(json['reason']),
        senderCost: Money.eurCents(
          readInt(json['boost_sender_cost_eur_cents']) ?? 0,
        ),
        createdAt: readDate(json['created_at']) ?? DateTime.now(),
      );

  final String reason;
  final Money senderCost;
  final DateTime createdAt;
}

/// A quote for a separate order. None of this money is active yet.
class PendingBoost {
  const PendingBoost._(this.reference, this.currency, this.target, this.cost);

  static PendingBoost? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    final reference = readText(json['public_reference']);
    final currency = readText(json['payment_currency']);
    final target = Money.eurCentsOrNull(json['boost_sender_cost_eur_cents']);
    final cost = Money.eurCentsOrNull(json['amount_eur_cents']);
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(reference) ||
        (currency != 'EUR' && currency != 'DZD') ||
        target == null ||
        !target.isPositive ||
        cost == null ||
        !cost.isPositive) {
      return null;
    }
    return PendingBoost._(reference, currency, target, cost);
  }

  final String reference;
  final String currency;

  /// Total paid for the Boost in all after this payment settles.
  final Money target;

  /// Amount to pay now for this increase.
  final Money cost;
}

/// `GET /api/parcels/<id>/boost`.
class BoostState {
  const BoostState({
    required this.deliveryRequestId,
    required this.requestStatusRaw,
    required this.isOwner,
    required this.rankingBoostActive,
    required this.rankingBoostWeight,
    required this.affectsCompatibility,
    this.rankingBoostExpiresAt,
    this.senderCost = Money.zeroEur,
    this.nextSenderCost,
    this.pendingPayment,
    this.policy,
    this.canEdit = false,
    this.eligibleUntil,
    this.history = const [],
  });

  factory BoostState.fromJson(Map<String, dynamic> json) => BoostState(
    deliveryRequestId: readInt(json['delivery_request_id']) ?? 0,
    requestStatusRaw: readText(json['request_status']),
    isOwner: readBool(json['is_owner']),
    rankingBoostActive: readBool(json['ranking_boost_active']),
    rankingBoostWeight: readInt(json['ranking_boost_weight']) ?? 0,
    rankingBoostExpiresAt: readDate(json['ranking_boost_expires_at']),
    affectsCompatibility: readBool(json['affects_compatibility']),
    senderCost: Money.eurCents(
      readInt(json['boost_sender_cost_eur_cents']) ?? 0,
    ),
    nextSenderCost: Money.eurCentsOrNull(json['next_sender_cost_eur_cents']),
    pendingPayment: readBool(json['is_owner'])
        ? PendingBoost.maybe(json['pending_payment'])
        : null,
    policy: readObject(json['policy']) == null
        ? null
        : BoostPolicy.fromJson(readObject(json['policy'])!),
    canEdit: readBool(json['can_edit']),
    eligibleUntil: readDate(json['eligible_until']),
    history: readObjectList(
      json['history'],
    ).map(BoostIntentHistoryEvent.fromJson).toList(growable: false),
  );

  final int deliveryRequestId;
  final String requestStatusRaw;
  final bool isOwner;
  final bool rankingBoostActive;
  final int rankingBoostWeight;
  final DateTime? rankingBoostExpiresAt;

  /// Contractually false.
  final bool affectsCompatibility;

  /// Total paid for the Boost so far, in canonical EUR cents.
  final Money senderCost;

  /// The least a raise may total: not every cent can be charged.
  final Money? nextSenderCost;
  final PendingBoost? pendingPayment;
  final BoostPolicy? policy;
  final bool canEdit;
  final DateTime? eligibleUntil;
  final List<BoostIntentHistoryEvent> history;

  bool get isBoosted => senderCost.isPositive;
}
