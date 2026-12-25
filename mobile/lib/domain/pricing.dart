/// Authoritative posting pricing and request pricing domain models.
///
/// The sender sees only what they pay (the fixed price and any Boost) and what
/// comes back to them. Neither Wassla's fee nor the traveler's pay is sent on
/// these endpoints. This file defines the read contracts returned by
/// `POST /api/parcels/pricing-quote` and `GET /api/parcels/<id>/pricing`.
library;

import '../core/money/local_prices.dart';
import '../core/money/money.dart';
import 'boost.dart';
import 'deal.dart';
import 'json.dart';

/// True when the size, not the scales, decides what is charged.
///
/// The server rounds the chargeable weight **up** to the 0.5 kg step, so it
/// can sit slightly above the volumetric weight; equality would miss those.
bool pricedBySize({
  required double? actualKg,
  required double? volumetricKg,
  required double? chargeableKg,
}) =>
    actualKg != null &&
    volumetricKg != null &&
    chargeableKg != null &&
    volumetricKg > actualKg &&
    chargeableKg >= volumetricKg;

/// The sender's price total, computed server-side.
class EconomicsBlock {
  const EconomicsBlock({required this.senderTotal});

  factory EconomicsBlock.fromJson(Map<String, dynamic> json) => EconomicsBlock(
    senderTotal: Money.eurCents(readInt(json['sender_total_minor']) ?? 0),
  );

  final Money senderTotal;
}

/// The fixed price of a request, from `POST /api/parcels/pricing-quote` and
/// the `price` block of the per-request pricing and posting payment reads.
class PostingPrice {
  const PostingPrice({
    required this.currency,
    required this.economics,
    required this.pricingVersion,
    this.actualWeightKg,
    this.volumetricWeightKg,
    this.chargeableWeightKg,
    this.requiresApproval = false,
  });

  factory PostingPrice.fromJson(Map<String, dynamic> json) {
    final economics = EconomicsBlock.fromJson(
      readObject(json['economics']) ?? const {},
    );
    return PostingPrice(
      currency: readText(json['currency']).isEmpty
          ? 'EUR'
          : readText(json['currency']),
      economics: economics,
      pricingVersion: readText(json['pricing_version']),
      actualWeightKg: readDouble(json['actual_weight_kg']),
      volumetricWeightKg: readDouble(json['volumetric_weight_kg']),
      chargeableWeightKg: readDouble(json['chargeable_weight_kg']),
      requiresApproval: readBool(json['requires_approval']),
    );
  }

  final String currency;
  final EconomicsBlock economics;
  final String pricingVersion;

  /// The three weights the server priced with. All null when the server sent
  /// none.
  final double? actualWeightKg;
  final double? volumetricWeightKg;
  final double? chargeableWeightKg;

  /// True when a declared line needs staff approval before the request can be
  /// posted.
  final bool requiresApproval;

  Money get senderTotal => economics.senderTotal;

  /// True when the server priced this parcel by its size, not its weight.
  bool get isPricedBySize => pricedBySize(
    actualKg: actualWeightKg,
    volumetricKg: volumetricWeightKg,
    chargeableKg: chargeableWeightKg,
  );
}

/// Boost pricing block from request pricing.
///
/// Describes what the sender has paid for the Boost and the limits for a new
/// one. The sender's whole obligation, Boost included, is
/// [ChosenTerms.senderTotalWithBoost] — never a sum of this block and the base
/// price.
class PricingBoostQuote {
  const PricingBoostQuote({
    this.currency = 'EUR',
    required this.senderCost,
    this.policy,
  });

  factory PricingBoostQuote.fromJson(Map<String, dynamic> json) {
    final policyRaw = readObject(json['policy']);
    final currency = readText(json['currency']);
    return PricingBoostQuote(
      currency: currency.isEmpty ? 'EUR' : currency,
      senderCost: Money.eurCents(
        readInt(json['boost_sender_cost_eur_cents']) ?? 0,
      ),
      policy: policyRaw != null ? BoostPolicy.fromJson(policyRaw) : null,
    );
  }

  final String currency;
  final Money senderCost;
  final BoostPolicy? policy;

  bool get isBoosted => senderCost.isPositive;
}

/// What the sender pays for this request with any Boost included, published by
/// the server as `chosen_terms`.
///
/// The same field names and meanings as an Offer and a Deal's terms, parsed
/// through [DealTerms] so the three cannot drift. Every figure is the server's;
/// nothing here adds a Boost to anything.
class ChosenTerms {
  const ChosenTerms({required this.status, this.terms});

  static const provisional = 'provisional';
  static const frozen = 'frozen';
  static const unavailable = 'unavailable';

  factory ChosenTerms.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ChosenTerms(status: unavailable);
    final status = readText(json['terms_status']);
    return ChosenTerms(
      status: status.isEmpty ? unavailable : status,
      terms: DealTerms.maybe(json),
    );
  }

  final String status;
  final DealTerms? terms;

  /// Fixed price before any Boost.
  Money? get baseSenderTotal => terms?.senderTotal;
  Money? get senderTotalWithBoost => terms?.senderTotalWithBoost;

  /// True only when the server published a Boost-inclusive total.
  bool get hasTotals => status != unavailable && senderTotalWithBoost != null;
}

/// The posting payment summary in `GET /api/parcels/<id>/pricing`.
class RequestPayment {
  const RequestPayment({
    this.amount,
    this.paid,
    this.outstanding,
    this.refundable,
    this.paidRate,
    required this.orderStatus,
  });

  static RequestPayment? maybe(Object? raw) {
    final json = readObject(raw);
    if (json == null) return null;
    return RequestPayment(
      amount: Money.eurCentsOrNull(json['amount_eur_cents']),
      paid: Money.eurCentsOrNull(json['paid_eur_cents']),
      outstanding: Money.eurCentsOrNull(json['outstanding_eur_cents']),
      refundable: switch (json['refundable_currency']) {
        'EUR' || 'DZD' => Money.minorOrNull(
          json['refundable_amount_minor'],
          currency: readString(json['refundable_currency']),
        ),
        _ => null,
      },
      paidRate: LocalRate.paid(json['card_charge']),
      orderStatus: readText(json['order_status']),
    );
  }

  final Money? amount;
  final Money? paid;
  final Money? outstanding;
  final Money? refundable;

  /// What the sender's own card paid per euro, when it did not pay euros.
  final LocalRate? paidRate;
  final String orderStatus;
}

/// Permitted actions determined authoritatively by the backend.
class PricingActions {
  const PricingActions({
    required this.canPay,
    required this.canEditBoost,
    required this.canExtendDeadline,
    required this.canCancel,
  });

  factory PricingActions.fromJson(Map<String, dynamic> json) => PricingActions(
    canPay: readBool(json['can_pay']),
    canEditBoost: readBool(json['can_edit_boost']),
    canExtendDeadline: readBool(json['can_extend_deadline']),
    canCancel: readBool(json['can_cancel']),
  );

  final bool canPay;
  final bool canEditBoost;
  final bool canExtendDeadline;
  final bool canCancel;
}

/// The response from `GET /api/parcels/<id>/pricing`.
class RequestPricing {
  const RequestPricing({
    required this.deliveryRequestId,
    required this.requestStatus,
    required this.currency,
    required this.price,
    required this.boost,
    this.chosenTerms = const ChosenTerms(status: ChosenTerms.unavailable),
    this.payment,
    required this.deadlinePassed,
    this.autoRefundAt,
    required this.actions,
    this.requiresApproval = false,
  });

  factory RequestPricing.fromJson(Map<String, dynamic> json) {
    final price = PostingPrice.fromJson(readObject(json['price']) ?? const {});
    return RequestPricing(
      deliveryRequestId: readInt(json['delivery_request_id']) ?? 0,
      requestStatus: readText(json['request_status']),
      currency: readText(json['currency']).isEmpty
          ? price.currency
          : readText(json['currency']),
      price: price,
      boost: PricingBoostQuote.fromJson(readObject(json['boost']) ?? const {}),
      chosenTerms: ChosenTerms.fromJson(readObject(json['chosen_terms'])),
      payment: RequestPayment.maybe(json['payment']),
      deadlinePassed: readBool(json['deadline_passed']),
      autoRefundAt: readDate(json['auto_refund_at']),
      actions: PricingActions.fromJson(readObject(json['actions']) ?? const {}),
      requiresApproval: readBool(json['requires_approval']),
    );
  }

  final int deliveryRequestId;
  final String requestStatus;
  final String currency;

  /// The frozen posting price.
  final PostingPrice price;
  final PricingBoostQuote boost;

  /// What the sender pays, with any Boost included.
  final ChosenTerms chosenTerms;
  final RequestPayment? payment;
  final bool deadlinePassed;
  final DateTime? autoRefundAt;
  final PricingActions actions;

  /// True when the request needs staff approval before it can be posted.
  final bool requiresApproval;
}
