/// The machine-readable error vocabulary, taken verbatim from the backend.
///
/// Deliberately **not** a Dart `enum`. An enum over 145 server-defined strings
/// would have to be regenerated every time the backend adds one, and an
/// unrecognised value would either crash the parse or need a sentinel member
/// anyway. A value class keeps the raw string, compares as cheaply as an enum,
/// and lets a `switch` cover only the codes a given screen actually reacts to
/// while everything else falls through to a generic recovery.
///
/// Screens branch on these constants. Screens never branch on English text —
/// `serverDetail` is for logs, not for `if`.
library;

import 'package:flutter/foundation.dart';

@immutable
class ApiErrorCode {
  const ApiErrorCode(this.raw);

  /// The wire string, or `''` when the response carried no `code` at all.
  final String raw;

  static const unknown = ApiErrorCode('');

  bool get isKnownToServer => raw.isNotEmpty;

  static ApiErrorCode parse(String? raw) =>
      (raw == null || raw.isEmpty) ? unknown : ApiErrorCode(raw);

  // ---------------------------------------------------------------------------
  // Authorization
  // ---------------------------------------------------------------------------
  static const notAuthorized = ApiErrorCode('not_authorized');

  /// Posting a parcel and changing payout setup need a confirmed email.
  static const emailVerificationRequired = ApiErrorCode(
    'email_verification_required',
  );

  /// Starting something new needs the Terms version published now accepted.
  /// The session account is read again so the router can open the Terms
  /// screen.
  static const termsRequired = ApiErrorCode('terms_required');

  // ---------------------------------------------------------------------------
  // Sign-in and the profile
  // ---------------------------------------------------------------------------

  static const emailChallengeRequired = ApiErrorCode(
    'email_challenge_required',
  );
  static const emailChallengeInvalid = ApiErrorCode('email_challenge_invalid');

  /// A banned or disabled account, for a password and a social sign-in alike.
  static const accountDisabled = ApiErrorCode('account_disabled');

  /// The server has no client id for the provider yet.
  static const googleSignInUnavailable = ApiErrorCode(
    'google_sign_in_unavailable',
  );
  static const appleSignInUnavailable = ApiErrorCode(
    'apple_sign_in_unavailable',
  );

  /// `PATCH /api/me` sets a name only while the account has none.
  static const nameAlreadySet = ApiErrorCode('name_already_set');

  /// A deactivated or banned account may not upload a profile photo.
  static const accountInactive = ApiErrorCode('account_inactive');

  /// `PUT /api/me/photo`. A 413 is "too large" whatever its body, because the
  /// edge proxy may refuse a big body before Django sees it.
  static const profilePhotoMissing = ApiErrorCode('profile_photo_missing');
  static const profilePhotoTooLarge = ApiErrorCode('profile_photo_too_large');
  static const profilePhotoMediaTypeUnsupported = ApiErrorCode(
    'profile_photo_media_type_unsupported',
  );
  static const profilePhotoChanged = ApiErrorCode('profile_photo_changed');
  static const profilePhotoStorageUnavailable = ApiErrorCode(
    'profile_photo_storage_unavailable',
  );
  static const chatPhotoInvalid = ApiErrorCode('chat_photo_invalid');

  // ---------------------------------------------------------------------------
  // Support chat
  // ---------------------------------------------------------------------------
  static const supportChatOff = ApiErrorCode('support_chat_off');
  static const supportMessageEmpty = ApiErrorCode('support_message_empty');
  static const supportMessageTooLong = ApiErrorCode('support_message_too_long');
  static const supportPhotoInvalid = ApiErrorCode('support_photo_invalid');
  static const supportPhotoUnavailable = ApiErrorCode(
    'support_photo_unavailable',
  );
  static const supportDeliveryUnknown = ApiErrorCode(
    'support_delivery_unknown',
  );
  static const supportEvidenceDecided = ApiErrorCode(
    'support_evidence_decided',
  );
  static const supportEvidenceUnavailable = ApiErrorCode(
    'support_evidence_unavailable',
  );
  static const supportIdempotencyConflict = ApiErrorCode(
    'support_idempotency_conflict',
  );

  // ---------------------------------------------------------------------------
  // Deleting the account (`/api/me/deletion`)
  // ---------------------------------------------------------------------------
  static const passwordIncorrect = ApiErrorCode('password_incorrect');

  /// Something is still open; the body lists `blockers`.
  static const accountDeletionBlocked = ApiErrorCode(
    'account_deletion_blocked',
  );

  /// A limited account (deletion confirmed) tried to start something new.
  static const accountDeletionRestricted = ApiErrorCode(
    'account_deletion_restricted',
  );

  static const googleAuthorizationRequired = ApiErrorCode(
    'google_authorization_required',
  );
  static const googleAuthorizationRefused = ApiErrorCode(
    'google_authorization_refused',
  );
  static const googleAuthorizationUnavailable = ApiErrorCode(
    'google_authorization_unavailable',
  );

  /// The account signs in with Apple and the request carried no fresh code.
  static const appleAuthorizationRequired = ApiErrorCode(
    'apple_authorization_required',
  );

  /// Apple refused the code; asking Apple again usually works.
  static const appleAuthorizationRefused = ApiErrorCode(
    'apple_authorization_refused',
  );

  /// Apple could not be reached; nothing was deleted.
  static const appleRevokeUnavailable = ApiErrorCode(
    'apple_revoke_unavailable',
  );

  /// Staff accounts are closed in the console, not from the app.
  static const staffAccount = ApiErrorCode('staff_account');

  // ---------------------------------------------------------------------------
  // Blocking
  // ---------------------------------------------------------------------------

  /// One of the two members blocks the other, so neither can start a
  /// delivery with the other.
  static const partyBlocked = ApiErrorCode('party_blocked');

  // ---------------------------------------------------------------------------
  // Retired V1 surfaces. Reaching one of these means the client called
  // something that no longer exists — a bug in the app, not a user problem.
  // ---------------------------------------------------------------------------
  static const legacyContractNotSupported = ApiErrorCode(
    'legacy_contract_not_supported',
  );
  static const productRequestRetired = ApiErrorCode('product_request_retired');

  static const manualEurPayoutsDisabled = ApiErrorCode(
    'manual_eur_payouts_disabled',
  );

  // ---------------------------------------------------------------------------
  // Request / journey lifecycle
  // ---------------------------------------------------------------------------
  static const requestNotOpen = ApiErrorCode('request_not_open');
  static const requestAlreadyMatched = ApiErrorCode('request_already_matched');
  static const requestWeightInvalid = ApiErrorCode('request_weight_invalid');
  static const parcelNotCancellable = ApiErrorCode('parcel_not_cancellable');

  /// The sender's own parcel update: a parcel with a live deal, or one no
  /// longer open, cannot be changed any more.
  static const parcelHasDeal = ApiErrorCode('parcel_has_deal');
  static const parcelNotUpdatable = ApiErrorCode('parcel_not_updatable');
  static const parcelPhotoMissing = ApiErrorCode('parcel_photo_missing');
  static const parcelPhotoTooLarge = ApiErrorCode('parcel_photo_too_large');
  static const parcelPhotoMediaTypeUnsupported = ApiErrorCode(
    'parcel_photo_media_type_unsupported',
  );
  static const parcelPhotoStorageUnavailable = ApiErrorCode(
    'parcel_photo_storage_unavailable',
  );
  static const idempotencyKeyReused = ApiErrorCode('idempotency_key_reused');
  static const parcelItemPhotoUnavailable = ApiErrorCode(
    'parcel_item_photo_unavailable',
  );
  static const parcelCancellationForbidden = ApiErrorCode(
    'parcel_cancellation_forbidden',
  );
  static const parcelCancellationFailed = ApiErrorCode(
    'parcel_cancellation_failed',
  );
  static const journeyNotActive = ApiErrorCode('journey_not_active');
  static const journeyNotOwned = ApiErrorCode('journey_not_owned');
  static const journeyProofUploadClosed = ApiErrorCode(
    'journey_proof_upload_closed',
  );
  static const proofNotRequired = ApiErrorCode('proof_not_required');
  static const proofFileMissing = ApiErrorCode('proof_file_missing');
  static const proofFileTooLarge = ApiErrorCode('proof_file_too_large');
  static const proofMediaTypeUnsupported = ApiErrorCode(
    'proof_media_type_unsupported',
  );
  static const proofKindUnknown = ApiErrorCode('proof_kind_unknown');
  static const proofStorageUnavailable = ApiErrorCode(
    'proof_storage_unavailable',
  );
  static const journeyNotEditable = ApiErrorCode('journey_not_editable');
  static const journeyHasDependentState = ApiErrorCode(
    'journey_has_dependent_state',
  );
  static const journeyLegNotFound = ApiErrorCode('journey_leg_not_found');
  static const journeyLegModeUnavailable = ApiErrorCode(
    'journey_leg_mode_unavailable',
  );
  static const seaProofNotApproved = ApiErrorCode('sea_proof_not_approved');
  static const journeyStopInvalid = ApiErrorCode('journey_stop_invalid');
  static const journeyPaused = ApiErrorCode('journey_paused');
  static const journeyPausedByStaff = ApiErrorCode('journey_paused_by_staff');
  static const journeyPausedByOwner = ApiErrorCode('journey_paused_by_owner');
  static const journeyNotPausable = ApiErrorCode('journey_not_pausable');
  static const flightProofNotApproved = ApiErrorCode(
    'flight_proof_not_approved',
  );

  // ---------------------------------------------------------------------------
  // Matching, capacity and negotiation
  // ---------------------------------------------------------------------------
  static const capacityExceeded = ApiErrorCode('capacity_exceeded');
  static const incompatibleCandidate = ApiErrorCode('incompatible_candidate');
  static const candidateNotFound = ApiErrorCode('candidate_not_found');
  static const invalidLegRange = ApiErrorCode('invalid_leg_range');
  static const matchNotPending = ApiErrorCode('match_not_pending');
  static const offerNotPending = ApiErrorCode('offer_not_pending');

  /// A second proposal to the same trip while one already waits. The body
  /// carries `match_id`; the sender opens that request instead.
  static const offerAlreadyPending = ApiErrorCode('offer_already_pending');

  /// The traveler declined this parcel on this trip. A decline closes the pair.
  static const travelerDeclined = ApiErrorCode('traveler_declined');

  /// L12A. The proposal's deadline has passed. Not a failure to report: the
  /// screen re-reads and shows the expired state with its next step.
  static const offerExpired = ApiErrorCode('offer_expired');
  static const offerEconomicsMissing = ApiErrorCode('offer_economics_missing');

  /// J6.1. The offer's Boost-inclusive totals moved after the user read them,
  /// or a Boost is included and no total was confirmed. Nothing committed.
  static const travelerConfirmationRequired = ApiErrorCode(
    'traveler_confirmation_required',
  );
  static const offerEconomicsChanged = ApiErrorCode('offer_economics_changed');
  static const offerEconomicsConfirmationRequired = ApiErrorCode(
    'offer_economics_confirmation_required',
  );

  /// The traveler has not chosen a payout currency yet. Refused on any
  /// acceptance until they have.
  static const payoutPreferenceRequired = ApiErrorCode(
    'payout_preference_required',
  );

  /// The traveler cannot be paid in the currency the parcel was paid in.
  /// Refused on propose and on accept.
  static const paymentCurrencyNotAccepted = ApiErrorCode(
    'payment_currency_not_accepted',
  );

  /// The sender's posting deposit cannot pay this traveler — a currency or
  /// payout-rail mismatch. Acceptance only.
  static const fundingRouteUnavailable = ApiErrorCode(
    'funding_route_unavailable',
  );

  /// Payments are paused, so no offer can be accepted right now.
  static const payoutProfilesDisabled = ApiErrorCode(
    'payout_profiles_disabled',
  );

  /// The traveler's identity check is missing, rejected or expired.
  static const travelerKycNotApproved = ApiErrorCode(
    'traveler_kyc_not_approved',
  );
  static const routeInputsChanged = ApiErrorCode('route_inputs_changed');
  static const routePreflightMissing = ApiErrorCode('route_preflight_missing');
  static const routeProviderUnavailable = ApiErrorCode(
    'route_provider_unavailable',
  );
  static const routeProviderError = ApiErrorCode('route_provider_error');
  static const invalidReservationGrace = ApiErrorCode(
    'invalid_reservation_grace',
  );
  static const constraintConflict = ApiErrorCode('constraint_conflict');

  // ---------------------------------------------------------------------------
  // Public discovery (L2A contract, section 7)
  // ---------------------------------------------------------------------------
  static const requestNotFound = ApiErrorCode('request_not_found');
  static const journeyNotFound = ApiErrorCode('journey_not_found');
  static const profileNotFound = ApiErrorCode('profile_not_found');
  static const tripNotFound = ApiErrorCode('trip_not_found');
  static const reviewNotFound = ApiErrorCode('review_not_found');
  static const ownReview = ApiErrorCode('own_review');
  static const reviewRemoved = ApiErrorCode('review_removed');
  static const placeNotFound = ApiErrorCode('place_not_found');
  static const interestDailyCapReached = ApiErrorCode(
    'interest_daily_cap_reached',
  );
  static const discoveryListingsDisabled = ApiErrorCode(
    'discovery_listings_disabled',
  );
  static const discoveryProfilesDisabled = ApiErrorCode(
    'discovery_profiles_disabled',
  );
  static const usualRouteSameCity = ApiErrorCode('usual_route_same_city');
  static const usualRouteDuplicate = ApiErrorCode('usual_route_duplicate');
  static const routeAlertSameCity = ApiErrorCode('route_alert_same_city');
  static const routeAlertSelf = ApiErrorCode('route_alert_self');
  static const routeAlertLimitReached = ApiErrorCode(
    'route_alert_limit_reached',
  );

  /// A2 listing reports and blocks. `not_found` is the one answer for a
  /// listing that is no longer public, whichever of the three kinds it was.
  static const ownContent = ApiErrorCode('own_content');
  static const listingNotFound = ApiErrorCode('not_found');

  // ---------------------------------------------------------------------------
  // Deal lifecycle
  // ---------------------------------------------------------------------------
  static const dealNotFunded = ApiErrorCode('deal_not_funded');
  static const dealNotPickupReady = ApiErrorCode('deal_not_pickup_ready');
  static const dealNotInTransit = ApiErrorCode('deal_not_in_transit');
  static const dealNotInCarriage = ApiErrorCode('deal_not_in_carriage');
  static const dealNotDeliveryReady = ApiErrorCode('deal_not_delivery_ready');
  static const dealNotCancellable = ApiErrorCode('deal_not_cancellable');
  static const dealClosed = ApiErrorCode('deal_closed');
  static const dealTermsMissing = ApiErrorCode('deal_terms_missing');
  static const dealCancellationNotAvailable = ApiErrorCode(
    'deal_cancellation_not_available',
  );
  static const cancellationNotAvailableAfterPickup = ApiErrorCode(
    'cancellation_not_available_after_pickup',
  );
  static const recipientNotSet = ApiErrorCode('recipient_not_set');
  static const recipientRequired = ApiErrorCode('recipient_required');
  static const recipientEmailUnavailable = ApiErrorCode(
    'recipient_email_unavailable',
  );

  // ---------------------------------------------------------------------------
  // Handover
  // ---------------------------------------------------------------------------
  static const handoverCodeInvalid = ApiErrorCode('handover_code_invalid');
  static const handoverCodeLocked = ApiErrorCode('handover_code_locked');
  static const handoverRateLimited = ApiErrorCode('handover_rate_limited');
  static const handoverSealInvalid = ApiErrorCode('handover_seal_invalid');
  static const codeNotAvailable = ApiErrorCode('code_not_available');
  static const deliveryCodeBufferOpen = ApiErrorCode(
    'delivery_code_buffer_open',
  );
  static const deliveryCodeNotArmed = ApiErrorCode('delivery_code_not_armed');
  static const pickupAlreadyConfirmed = ApiErrorCode(
    'pickup_already_confirmed',
  );
  static const pickupDifferenceWaiting = ApiErrorCode(
    'pickup_difference_waiting',
  );
  static const pickupDifferenceNotAllowed = ApiErrorCode(
    'pickup_difference_not_allowed',
  );
  static const pickupDifferenceInvalid = ApiErrorCode(
    'pickup_difference_invalid',
  );
  static const pickupDifferenceClosed = ApiErrorCode(
    'pickup_difference_closed',
  );
  static const pickupDifferenceNotFound = ApiErrorCode(
    'pickup_difference_not_found',
  );
  static const mediaExpired = ApiErrorCode('media_expired');
  static const problemPhotoInvalid = ApiErrorCode('problem_photo_invalid');
  static const problemPhotoTooLarge = ApiErrorCode('problem_photo_too_large');
  static const problemPhotoUnavailable = ApiErrorCode(
    'problem_photo_unavailable',
  );
  static const problemRefusalReasonInvalid = ApiErrorCode(
    'problem_refusal_reason_invalid',
  );
  static const problemReportConflict = ApiErrorCode('problem_report_conflict');
  static const reasonRequired = ApiErrorCode('reason_required');
  static const pickupNotConfirmed = ApiErrorCode('pickup_not_confirmed');
  static const deliveryAlreadyConfirmed = ApiErrorCode(
    'delivery_already_confirmed',
  );
  static const deliveryNotConfirmed = ApiErrorCode('delivery_not_confirmed');

  // ---------------------------------------------------------------------------
  // Payments
  // ---------------------------------------------------------------------------
  static const providerUnavailable = ApiErrorCode('provider_unavailable');
  static const providerDisabled = ApiErrorCode('provider_disabled');
  static const providerNotConfigured = ApiErrorCode('provider_not_configured');
  static const providerNewCheckoutsDisabled = ApiErrorCode(
    'provider_new_checkouts_disabled',
  );

  /// Credentials exist but describe an environment the server will not
  /// transact in — a rail switched on before its configuration agreed with
  /// itself. Distinct from "not configured": the fix is an operator's, not the
  /// payer's, and no amount of retrying changes it.
  static const providerConfigurationInvalid = ApiErrorCode(
    'provider_configuration_invalid',
  );

  /// The provider understood the request and refused to open a checkout.
  /// Definite, so the copy must not promise that trying again will work.
  static const providerCheckoutFailed = ApiErrorCode(
    'provider_checkout_failed',
  );
  static const clientSuppliedAmountRejected = ApiErrorCode(
    'client_supplied_amount_rejected',
  );
  static const nothingOutstanding = ApiErrorCode('nothing_outstanding');
  static const orderNotCollectable = ApiErrorCode('order_not_collectable');
  static const dealBalanceOrderMissing = ApiErrorCode(
    'deal_balance_order_missing',
  );
  static const guestLinkInvalid = ApiErrorCode('guest_link_invalid');

  /// Someone is paying with the sender's live guest link right now, so it can
  /// be neither replaced nor revoked until their checkout ends.
  static const guestCheckoutInProgress = ApiErrorCode(
    'guest_checkout_in_progress',
  );

  /// A payment for this order is already under way: a checkout is still
  /// being opened, or one cannot be confirmed closed, or a payment is
  /// settling. The server never opens a second checkout beside it; the payer
  /// waits a few minutes and tries again (G1).
  static const checkoutInProgress = ApiErrorCode('checkout_in_progress');

  /// A payment for this order is being checked: its provider reported one
  /// that is held until it is accounted for. The order takes no new payment
  /// meanwhile, so the payer must not pay again (G1).
  static const paymentUnderReview = ApiErrorCode('payment_under_review');
  static const v1DealPaymentNotAvailable = ApiErrorCode(
    'v1_deal_payment_not_available',
  );
  static const refundNotPermitted = ApiErrorCode('refund_not_permitted');
  static const invalidMoney = ApiErrorCode('invalid_money');
  static const payoutDestinationChanged = ApiErrorCode(
    'payout_destination_changed',
  );
  static const payoutProfileInvalid = ApiErrorCode('payout_profile_invalid');
  static const payoutCountryUnsupported = ApiErrorCode(
    'payout_country_unsupported',
  );
  static const stripeConnectUnavailable = ApiErrorCode(
    'stripe_connect_unavailable',
  );
  static const stripeConnectProviderError = ApiErrorCode(
    'stripe_connect_provider_error',
  );
  static const payoutSetupInvalid = ApiErrorCode('payout_setup_invalid');
  static const payoutSetupInProgress = ApiErrorCode('payout_setup_in_progress');
  static const payoutEvidenceUnavailable = ApiErrorCode(
    'payout_evidence_unavailable',
  );
  static const payoutDocumentRefused = ApiErrorCode('payout_document_refused');
  static const payoutDocumentTooLarge = ApiErrorCode(
    'payout_document_too_large',
  );

  // ---------------------------------------------------------------------------
  // Disputes
  // ---------------------------------------------------------------------------
  static const disputeNotAvailable = ApiErrorCode('dispute_not_available');
  static const disputeNotActive = ApiErrorCode('dispute_not_active');
  static const disputeNotFound = ApiErrorCode('dispute_not_found');
  static const disputeWindowClosed = ApiErrorCode('dispute_window_closed');
  static const disputeAlreadyResolved = ApiErrorCode(
    'dispute_already_resolved',
  );
  static const disputeAlreadyFinished = ApiErrorCode(
    'dispute_already_finished',
  );
  static const disputeReasonRequired = ApiErrorCode('dispute_reason_required');
  static const disputeCategoryInvalid = ApiErrorCode(
    'dispute_category_invalid',
  );
  static const disputeEvidenceLimitReached = ApiErrorCode(
    'dispute_evidence_limit_reached',
  );
  static const disputeEvidenceTooLarge = ApiErrorCode(
    'dispute_evidence_too_large',
  );
  static const disputeEvidenceTypeNotAllowed = ApiErrorCode(
    'dispute_evidence_type_not_allowed',
  );
  static const disputeEvidenceTypeMismatch = ApiErrorCode(
    'dispute_evidence_type_mismatch',
  );
  static const disputeEvidenceContentMismatch = ApiErrorCode(
    'dispute_evidence_content_mismatch',
  );
  static const disputeEvidenceFileRequired = ApiErrorCode(
    'dispute_evidence_file_required',
  );
  static const disputeEvidenceTextRequired = ApiErrorCode(
    'dispute_evidence_text_required',
  );
  static const disputeEvidenceKindInvalid = ApiErrorCode(
    'dispute_evidence_kind_invalid',
  );

  // ---------------------------------------------------------------------------
  // Ratings and boosts
  // ---------------------------------------------------------------------------
  static const ratingAlreadySubmitted = ApiErrorCode(
    'rating_already_submitted',
  );
  static const ratingNotAvailable = ApiErrorCode('rating_not_available');
  static const ratingWindowClosed = ApiErrorCode('rating_window_closed');
  static const ratingScoreInvalid = ApiErrorCode('rating_score_invalid');
  static const ratingTagInvalid = ApiErrorCode('rating_tag_invalid');
  static const boostDisabled = ApiErrorCode('boost_disabled');
  static const boostIncreaseRequired = ApiErrorCode('boost_increase_required');
  static const boostLimitReached = ApiErrorCode('boost_limit_reached');
  static const boostPackageUnknown = ApiErrorCode('boost_package_unknown');
  static const boostRequestExpired = ApiErrorCode('boost_request_expired');
  static const boostRequestNotActive = ApiErrorCode('boost_request_not_active');
  static const boostRequestNotEligible = ApiErrorCode(
    'boost_request_not_eligible',
  );

  // ---------------------------------------------------------------------------
  // Platform
  // ---------------------------------------------------------------------------
  static const businessSettingsUnavailable = ApiErrorCode(
    'business_settings_unavailable',
  );
  static const phase4PolicyUnavailable = ApiErrorCode(
    'phase4_policy_unavailable',
  );
  static const invalidPaymentPolicy = ApiErrorCode('invalid_payment_policy');
  static const invalidPhase2Policy = ApiErrorCode('invalid_phase2_policy');
  static const internalError = ApiErrorCode('internal_error');

  /// The edge proxy stopped requests for a server update (HTTP 503).
  /// Nothing was processed; try again in a few minutes.
  static const maintenance = ApiErrorCode('maintenance');

  // ---------------------------------------------------------------------------
  // Classification
  // ---------------------------------------------------------------------------

  /// Codes that mean the screen is showing a world that no longer exists.
  ///
  /// The recovery for every one of these is the same shape: say plainly what
  /// changed, re-fetch authoritative state, and offer whatever action is still
  /// valid. Never a dead-end alert.
  static const _staleStateCodes = <String>{
    'request_not_open',
    'request_already_matched',
    'journey_not_active',
    'offer_not_pending',
    'traveler_confirmation_required',
    'offer_economics_changed',
    'offer_economics_confirmation_required',
    'match_not_pending',
    'capacity_exceeded',
    'flight_proof_not_approved',
    'sea_proof_not_approved',
    'journey_paused',
    'route_inputs_changed',
    'route_preflight_missing',
    'incompatible_candidate',
    'deal_not_funded',
    'deal_not_pickup_ready',
    'deal_not_in_transit',
    'deal_not_in_carriage',
    'deal_not_delivery_ready',
    'deal_not_cancellable',
    'deal_closed',
    'pickup_already_confirmed',
    'pickup_difference_waiting',
    'pickup_difference_closed',
    'pickup_not_confirmed',
    'delivery_already_confirmed',
    'delivery_not_confirmed',
    'delivery_code_buffer_open',
    'delivery_code_not_armed',
    'code_not_available',
    'recipient_not_set',
    'recipient_required',
    'nothing_outstanding',
    'order_not_collectable',
    'dispute_window_closed',
    'dispute_already_resolved',
    'dispute_already_finished',
    'dispute_not_active',
    'rating_already_submitted',
    'rating_window_closed',
    'rating_not_available',
    'boost_request_expired',
    'boost_request_not_active',
    'boost_request_not_eligible',
    'cancellation_not_available_after_pickup',
    'deal_cancellation_not_available',
    'parcel_not_cancellable',
    'guest_link_invalid',
    'offer_expired',
  };

  bool get impliesStaleClientState => _staleStateCodes.contains(raw);

  /// Codes that mean the *client* called something that no longer exists.
  /// These are never the user's fault and must never be shown as though they
  /// were; they are a release bug and should be reported, not retried.
  static const _retiredCodes = <String>{
    'legacy_contract_not_supported',
    'product_request_retired',
  };

  bool get isRetiredSurface => _retiredCodes.contains(raw);

  /// Codes about a payment provider being unusable right now. The recovery is
  /// to offer the other provider, or to explain that payment is temporarily
  /// unavailable — never to retry the same rail in a loop.
  static const _providerCodes = <String>{
    'provider_unavailable',
    'provider_disabled',
    'provider_not_configured',
    'provider_new_checkouts_disabled',
    'provider_configuration_invalid',
  };

  bool get isProviderUnavailable => _providerCodes.contains(raw);

  @override
  bool operator ==(Object other) => other is ApiErrorCode && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;

  @override
  String toString() => raw.isEmpty ? '<no code>' : raw;
}
