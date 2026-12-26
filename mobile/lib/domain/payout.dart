/// Traveler payout models conforming to Phase 8F-H6A mobile payout contract.
///
/// Flutter never calculates eligibility, rails, readiness, settlement amounts,
/// FX rates, or return states. Every field arrives from the server.
library;

import '../core/money/money.dart';
import 'json.dart';
import 'payment.dart' show PayoutStatus;

/// Authoritative preference values accepted by PATCH /api/payouts/methods.
enum PayoutPreference {
  eurOnly('eur_only'),
  dzdOnly('dzd_only'),
  both('both'),
  unknown('');

  const PayoutPreference(this.wire);
  final String wire;

  static PayoutPreference? parse(String? raw) => switch (raw) {
    'eur_only' => eurOnly,
    'dzd_only' => dzdOnly,
    'both' => both,
    null => null,
    _ => unknown,
  };
}

/// Server states for EUR method card.
enum EurPayoutState {
  notConfigured('not_configured'),
  setupRequired('setup_required'),
  pendingVerification('pending_verification'),
  pendingReview('pending_review'),
  ready('ready'),
  needsAttention('needs_attention'),
  inactive('inactive'),
  unknown('');

  const EurPayoutState(this.wire);
  final String wire;

  static EurPayoutState parse(String? raw) => switch (raw) {
    'not_configured' => notConfigured,
    'setup_required' => setupRequired,
    'pending_verification' => pendingVerification,
    'pending_review' => pendingReview,
    'ready' => ready,
    'needs_attention' => needsAttention,
    'inactive' => inactive,
    _ => unknown,
  };
}

/// Server states for DZD method card.
enum DzdPayoutState {
  notConfigured('not_configured'),
  setupRequired('setup_required'),
  pendingReview('pending_review'),
  ready('ready'),
  needsAttention('needs_attention'),
  inactive('inactive'),
  unknown('');

  const DzdPayoutState(this.wire);
  final String wire;

  static DzdPayoutState parse(String? raw) => switch (raw) {
    'not_configured' => notConfigured,
    'setup_required' => setupRequired,
    'pending_review' => pendingReview,
    'ready' => ready,
    'needs_attention' => needsAttention,
    'inactive' => inactive,
    _ => unknown,
  };
}

/// Semantic display states from H6A table.
enum PayoutDisplayState {
  awaitingDelivery('awaiting_delivery'),
  protectionActive('protection_active'),
  releasePending('release_pending'),
  ready('ready'),
  processing('processing'),
  sent('sent'),
  paid('paid'),
  needsAttention('needs_attention'),
  cancelled('cancelled'),
  unknown('');

  const PayoutDisplayState(this.wire);
  final String wire;

  static PayoutDisplayState parse(String? raw) => switch (raw) {
    'awaiting_delivery' => awaitingDelivery,
    'protection_active' => protectionActive,
    'release_pending' => releasePending,
    'ready' => ready,
    'processing' => processing,
    'sent' => sent,
    'paid' => paid,
    'needs_attention' => needsAttention,
    'cancelled' => cancelled,
    _ => unknown,
  };
}

/// Payout rails from H6A.
enum PayoutRail {
  stripeEur('stripe_eur'),
  manualDzd('manual_dzd'),
  manualEur('manual_eur'),
  unavailable('unavailable'),
  unknown('');

  const PayoutRail(this.wire);
  final String wire;

  static PayoutRail parse(String? raw) => switch (raw) {
    'stripe_eur' => stripeEur,
    'manual_dzd' => manualDzd,
    'manual_eur' => manualEur,
    'unavailable' => unavailable,
    _ => unknown,
  };
}

/// EUR EUR manual bank-details profile summary. Full credentials never leave
/// the server after submission.
class EurManualProfileSummary {
  const EurManualProfileSummary({
    required this.reference,
    required this.reviewState,
    this.ibanLastFour,
    this.bankCountry,
    this.submittedAt,
  });

  factory EurManualProfileSummary.fromJson(Map<String, dynamic> json) =>
      EurManualProfileSummary(
        reference: readText(json['reference']),
        reviewState: readText(json['review_state']),
        ibanLastFour: _maskedTail(json['iban_last_four']),
        bankCountry: readString(json['bank_country']),
        submittedAt: readDate(json['submitted_at']),
      );

  static EurManualProfileSummary? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : EurManualProfileSummary.fromJson(json);
  }

  static String? _maskedTail(Object? raw) =>
      raw is String && RegExp(r'^[A-Za-z0-9]{1,4}$').hasMatch(raw) ? raw : null;

  final String reference;
  final String reviewState;
  final String? ibanLastFour;
  final String? bankCountry;
  final DateTime? submittedAt;
}

/// Masked DZD profile summary. Full credentials are never exposed after submission.
class DzdProfileSummary {
  const DzdProfileSummary({
    required this.reference,
    required this.reviewState,
    this.ccpLastFour,
    this.ripLastFour,
    this.submittedAt,
  });

  factory DzdProfileSummary.fromJson(Map<String, dynamic> json) =>
      DzdProfileSummary(
        reference: readText(json['reference']),
        reviewState: readText(json['review_state']),
        ccpLastFour: _maskedDigits(json['ccp_last_four']),
        ripLastFour: _maskedDigits(json['rip_last_four']),
        submittedAt: readDate(json['submitted_at']),
      );

  static DzdProfileSummary? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : DzdProfileSummary.fromJson(json);
  }

  static String? _maskedDigits(Object? raw) =>
      raw is String && RegExp(r'^[0-9]{1,4}$').hasMatch(raw) ? raw : null;

  final String reference;
  final String reviewState;
  final String? ccpLastFour;
  final String? ripLastFour;
  final DateTime? submittedAt;
}

/// Stable requirement item codes from `payout_requirements.py`.
enum PayoutRequirementItemCode {
  name('name'),
  birthDate('birth_date'),
  address('address'),
  phone('phone'),
  email('email'),
  idNumber('id_number'),
  idDocument('id_document'),
  addressDocument('address_document'),
  selfieCheck('selfie_check'),
  bankAccount('bank_account'),
  agreement('agreement'),
  businessDetails('business_details'),
  other('other');

  const PayoutRequirementItemCode(this.wire);
  final String wire;

  static PayoutRequirementItemCode parse(Object? raw) =>
      values.firstWhere((v) => v.wire == raw, orElse: () => other);
}

/// Stable problem codes when Stripe reports an error on a requirement.
enum PayoutRequirementProblemCode {
  unreadable('unreadable'),
  expired('expired'),
  doesNotMatch('does_not_match'),
  missing('missing'),
  notAccepted('not_accepted'),
  other('other');

  const PayoutRequirementProblemCode(this.wire);
  final String wire;

  static PayoutRequirementProblemCode? parse(Object? raw) {
    if (raw == null) return null;
    if (raw is! String) return other;
    final value = raw.trim();
    if (value.isEmpty) return null;
    return values.firstWhere((v) => v.wire == value, orElse: () => other);
  }
}

/// One missing or rejected detail requested by Stripe.
class PayoutRequirementItem {
  const PayoutRequirementItem({required this.code, this.problem});

  factory PayoutRequirementItem.fromJson(Map<String, dynamic> json) =>
      PayoutRequirementItem(
        code: PayoutRequirementItemCode.parse(json['code']),
        problem: PayoutRequirementProblemCode.parse(json['problem']),
      );

  final PayoutRequirementItemCode code;
  final PayoutRequirementProblemCode? problem;
}

/// Allowlisted requirements summary for the Stripe EUR payout method.
class PayoutRequirements {
  const PayoutRequirements({
    this.items = const [],
    this.deadline,
    this.payoutsPaused = false,
  });

  static const empty = PayoutRequirements();

  factory PayoutRequirements.fromJson(Object? raw) {
    final json = readObject(raw);
    if (json == null) return empty;
    final items = readObjectList(
      json['items'],
    ).map(PayoutRequirementItem.fromJson).toList(growable: false);
    return PayoutRequirements(
      items: items,
      deadline: readDate(json['deadline']),
      payoutsPaused: json['payouts_paused'] == true,
    );
  }

  final List<PayoutRequirementItem> items;
  final DateTime? deadline;
  final bool payoutsPaused;

  bool get hasItems => items.isNotEmpty;
}

/// EUR payout method status from `GET /api/payouts/methods`.
class EurPayoutMethod {
  const EurPayoutMethod({
    required this.state,
    required this.ready,
    required this.supported,
    required this.availableActions,
    required this.supportedCountries,
    this.rail = 'stripe_connect',
    this.manualCountries = const [],
    this.profile,
    this.requirements = PayoutRequirements.empty,
    this.blockingReason,
    this.country,
    this.countrySupported,
    this.accountCountry,
    this.unavailableReason,
    this.checkedAt,
  });

  factory EurPayoutMethod.fromJson(
    Map<String, dynamic> json,
  ) => EurPayoutMethod(
    state: EurPayoutState.parse(readString(json['state'])),
    ready: readBool(json['ready']),
    supported: readBool(json['supported']),
    rail: readString(json['rail']) ?? 'stripe_connect',
    blockingReason: readString(json['blocking_reason']),
    country: readString(json['country']),
    countrySupported: json['country_supported'] as bool?,
    accountCountry: readString(json['account_country']),
    unavailableReason: readString(json['unavailable_reason']),
    checkedAt: readDate(json['checked_at']),
    profile: EurManualProfileSummary.maybe(json['profile']),
    requirements: PayoutRequirements.fromJson(json['requirements']),
    availableActions: (json['available_actions'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .where((s) => s.isNotEmpty)
        .toList(growable: false),
    supportedCountries:
        (json['supported_countries'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
    manualCountries: (json['manual_countries'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false),
  );

  static EurPayoutMethod? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : EurPayoutMethod.fromJson(json);
  }

  final EurPayoutState state;
  final bool ready;
  final bool supported;
  final String rail;
  final String? blockingReason;
  final String? country;
  final bool? countrySupported;
  final String? accountCountry;
  final String? unavailableReason;
  final DateTime? checkedAt;
  final EurManualProfileSummary? profile;
  final PayoutRequirements requirements;
  final List<String> availableActions;
  final List<String> supportedCountries;
  final List<String> manualCountries;

  bool can(String action) => availableActions.contains(action);

  bool get isManual => rail == 'manual';

  bool get canEditManualProfile =>
      can('configure_eur_manual') || can('replace_eur_manual_profile');
}

/// DZD payout method status from `GET /api/payouts/methods`.
class DzdPayoutMethod {
  const DzdPayoutMethod({
    required this.state,
    required this.ready,
    required this.supported,
    required this.availableActions,
    this.blockingReason,
    this.country,
    this.profile,
    this.replacementScope,
    this.unavailableReason,
  });

  factory DzdPayoutMethod.fromJson(Map<String, dynamic> json) =>
      DzdPayoutMethod(
        state: DzdPayoutState.parse(readString(json['state'])),
        ready: readBool(json['ready']),
        supported: readBool(json['supported']),
        blockingReason: readString(json['blocking_reason']),
        country: readString(json['country']),
        profile: DzdProfileSummary.maybe(json['profile']),
        replacementScope: readString(json['replacement_scope']),
        unavailableReason: readString(json['unavailable_reason']),
        availableActions:
            (json['available_actions'] as List<dynamic>? ?? const [])
                .map((e) => e.toString())
                .where((s) => s.isNotEmpty)
                .toList(growable: false),
      );

  static DzdPayoutMethod? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : DzdPayoutMethod.fromJson(json);
  }

  final DzdPayoutState state;
  final bool ready;
  final bool supported;
  final String? blockingReason;
  final String? country;
  final DzdProfileSummary? profile;
  final String? replacementScope;
  final String? unavailableReason;
  final List<String> availableActions;

  bool can(String action) => availableActions.contains(action);

  bool get canEditProfile => can('configure_dzd') || can('replace_dzd_profile');
}

/// Root response from `GET /api/payouts/methods` and `PATCH /api/payouts/methods`.
class PayoutMethodsSummary {
  const PayoutMethodsSummary({
    required this.contractVersion,
    required this.preferenceRequired,
    required this.revisions,
    required this.availableActions,
    this.preference,
    this.eur,
    this.dzd,
    this.preferenceScope,
    this.setupAvailable = false,
    this.setupUnavailableReason,
    this.preferenceOptions = const {},
  });

  factory PayoutMethodsSummary.fromJson(Map<String, dynamic> json) {
    final revMap = <String, int>{};
    final rawRevs = readObject(json['revisions']);
    if (rawRevs != null) {
      for (final entry in rawRevs.entries) {
        final val = readInt(entry.value);
        if (val != null) revMap[entry.key] = val;
      }
    }

    final rawActions = json['available_actions'] as List<dynamic>? ?? const [];
    final actions = rawActions.map((e) => e.toString()).toList(growable: false);
    final setup = readObject(json['setup']);

    return PayoutMethodsSummary(
      contractVersion: readText(json['contract_version']),
      preference: PayoutPreference.parse(readString(json['preference'])),
      preferenceRequired: readBool(json['preference_required']),
      revisions: revMap,
      eur: EurPayoutMethod.maybe(json['eur']),
      dzd: DzdPayoutMethod.maybe(json['dzd']),
      availableActions: actions,
      preferenceScope: readString(json['preference_scope']),
      setupAvailable: readBool(setup?['available']),
      setupUnavailableReason: readString(setup?['unavailable_reason']),
      preferenceOptions: {
        for (final raw in setup?['preference_options'] as List? ?? const [])
          ?PayoutPreference.parse(readString(raw)),
      },
    );
  }

  final String contractVersion;
  final PayoutPreference? preference;
  final bool preferenceRequired;
  final Map<String, int> revisions;
  final EurPayoutMethod? eur;
  final DzdPayoutMethod? dzd;
  final List<String> availableActions;
  final String? preferenceScope;
  final bool setupAvailable;
  final String? setupUnavailableReason;
  final Set<PayoutPreference> preferenceOptions;

  int revisionFor(String currency) => revisions[currency] ?? 0;
  bool can(String action) => availableActions.contains(action);

  bool canChoose(PayoutPreference option) =>
      setupAvailable && preferenceOptions.contains(option);
}

typedef PayoutDestinationChange = ({
  String versionId,
  String maskedDestination,
  int expectedStateVersion,
  bool confirmed,
});

PayoutDestinationChange? _destinationChange(Object? value) => switch (value) {
  {
    'version_id': final String version,
    'masked_destination': final String label,
    'expected_state_version': final int state,
    'confirmed': final bool confirmed,
  }
      when version.isNotEmpty && label.trim().isNotEmpty && state >= 0 =>
    (
      versionId: version,
      maskedDestination: label,
      expectedStateVersion: state,
      confirmed: confirmed,
    ),
  _ => null,
};

/// Normalized mobile payout representation from `payout_status`.
/// Used in `mobile` field of Payouts, `payout_summary` of Deal, and `GET /api/payouts/<ref>`.
class PayoutMobile {
  const PayoutMobile({
    required this.reference,
    required this.dealId,
    required this.rail,
    required this.amountEurCents,
    required this.state,
    required this.displayState,
    required this.messageKey,
    required this.protectionActive,
    required this.availableActions,
    this.trackingNumber,
    this.settlementCurrency,
    this.dzdAmount,
    this.fxRateMicros,
    this.protectionEndsAt,
    this.serverTime,
    this.eligibleAt,
    this.blockingReason,
    this.updatedAt,
    this.sentAt,
    this.paidAt,
    this.destinationScope,
    this.destinationChange,
    this.fundedScheduledArrivalFloorAt,
    this.earliestReleaseAt,
  });

  factory PayoutMobile.fromJson(Map<String, dynamic> json) {
    final rawActions = json['available_actions'] as List<dynamic>? ?? const [];
    final actions = rawActions.map((e) => e.toString()).toList(growable: false);

    return PayoutMobile(
      reference: readText(json['reference']),
      dealId: readInt(json['deal_id']) ?? 0,
      trackingNumber: readTrackingNumber(json['tracking_number']),
      rail: PayoutRail.parse(readString(json['rail'])),
      settlementCurrency: readString(json['settlement_currency']),
      amountEurCents: readInt(json['amount_eur_cents']) ?? 0,
      dzdAmount: readInt(json['dzd_amount']),
      fxRateMicros: readInt(json['fx_rate_micros']),
      state: readEnum(
        json['state'],
        PayoutStatus.values,
        fallback: PayoutStatus.unknown,
      ),
      displayState: PayoutDisplayState.parse(readString(json['display_state'])),
      messageKey: readText(json['message_key']),
      protectionActive: readBool(json['protection_active']),
      protectionEndsAt: readDate(json['protection_ends_at']),
      serverTime: readDate(json['server_time']),
      eligibleAt: readDate(json['eligible_at']),
      blockingReason: readString(json['blocking_reason']),
      availableActions: actions,
      updatedAt: readDate(json['updated_at']),
      sentAt: readDate(json['sent_at']),
      paidAt: readDate(json['paid_at']),
      destinationScope: readString(json['destination_scope']),
      destinationChange: _destinationChange(json['destination_change']),
      fundedScheduledArrivalFloorAt: readDate(
        json['funded_scheduled_arrival_floor_at'],
      ),
      earliestReleaseAt: readDate(json['earliest_release_at']),
    );
  }

  static PayoutMobile? maybe(Object? raw) {
    final json = readObject(raw);
    return json == null ? null : PayoutMobile.fromJson(json);
  }

  final String reference;
  final int dealId;
  final String? trackingNumber;
  final PayoutRail rail;
  final String? settlementCurrency;
  final int amountEurCents;
  final int? dzdAmount;
  final int? fxRateMicros;
  final PayoutStatus state;
  final PayoutDisplayState displayState;
  final String messageKey;
  final bool protectionActive;
  final DateTime? protectionEndsAt;
  final DateTime? serverTime;
  final DateTime? eligibleAt;
  final String? blockingReason;
  final List<String> availableActions;
  final DateTime? updatedAt;
  final DateTime? sentAt;
  final DateTime? paidAt;
  final String? destinationScope;
  final PayoutDestinationChange? destinationChange;
  final DateTime? fundedScheduledArrivalFloorAt;
  final DateTime? earliestReleaseAt;

  Money get canonicalEurAmount => Money.eurCents(amountEurCents);

  bool can(String action) => availableActions.contains(action);

  /// Formatted exchange rate string if fxRateMicros is provided (e.g. 260000000 -> 260).
  /// Micros is integer 1,000,000 * rate.
  String? get formattedFxRate {
    final micros = fxRateMicros;
    if (micros == null || micros <= 0) return null;
    final rate = micros / 1000000.0;
    if (rate == rate.roundToDouble()) {
      return rate.toInt().toString();
    }
    return rate.toStringAsFixed(2);
  }
}

/// Paginated payout history response from `GET /api/payouts?page=X&page_size=Y`.
class PayoutHistoryPage {
  const PayoutHistoryPage({
    required this.count,
    required this.results,
    this.next,
    this.previous,
  });

  factory PayoutHistoryPage.fromJson(Map<String, dynamic> json) =>
      PayoutHistoryPage(
        count: readInt(json['count']) ?? 0,
        next: readString(json['next']),
        previous: readString(json['previous']),
        results: (json['results'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((r) => PayoutListItem.fromJson(Map<String, dynamic>.from(r)))
            .toList(growable: false),
      );

  final int count;
  final String? next;
  final String? previous;
  final List<PayoutListItem> results;

  bool get hasNext => next != null && next!.isNotEmpty;
}

/// Item in the payout history list containing legacy fields plus `mobile`.
class PayoutListItem {
  const PayoutListItem({
    required this.id,
    required this.dealId,
    required this.amountEurCents,
    required this.method,
    required this.status,
    required this.reference,
    this.trackingNumber,
    this.payoutCurrency,
    this.payoutAmountLabel,
    this.eligibleAt,
    this.paidAt,
    this.createdAt,
    this.mobile,
  });

  factory PayoutListItem.fromJson(Map<String, dynamic> json) => PayoutListItem(
    id: readInt(json['id']) ?? 0,
    dealId: readInt(json['deal_id']) ?? 0,
    amountEurCents: readInt(json['amount_eur_cents']) ?? 0,
    method: readText(json['method']),
    status: readText(json['status']),
    reference: readText(json['reference']),
    trackingNumber: readTrackingNumber(json['tracking_number']),
    payoutCurrency: readString(json['payout_currency']),
    payoutAmountLabel: readString(json['payout_amount']),
    eligibleAt: readDate(json['eligible_at']),
    paidAt: readDate(json['paid_at']),
    createdAt: readDate(json['created_at']),
    mobile: PayoutMobile.maybe(json['mobile']),
  );

  final int id;
  final int dealId;
  final int amountEurCents;
  final String method;
  final String status;
  final String reference;
  final String? trackingNumber;
  final String? payoutCurrency;
  final String? payoutAmountLabel;
  final DateTime? eligibleAt;
  final DateTime? paidAt;
  final DateTime? createdAt;
  final PayoutMobile? mobile;

  Money get amountEur => Money.eurCents(amountEurCents);
}
