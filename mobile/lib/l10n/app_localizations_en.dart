// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class LEn extends L {
  LEn([String locale = 'en']) : super(locale);

  @override
  String get payoutLegalCountryTitle => 'Payout account country';

  @override
  String get payoutLegalCountryBody =>
      'Select the country where your Stripe account is legally based.';

  @override
  String get appName => 'Wassla';

  @override
  String get actionContinue => 'Continue';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionSave => 'Save';

  @override
  String get actionRetry => 'Try again';

  @override
  String get actionDone => 'Done';

  @override
  String get actionBack => 'Back';

  @override
  String get actionNext => 'Next';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionCopy => 'Copy';

  @override
  String get actionCopied => 'Copied';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get actionGoBack => 'Go back';

  @override
  String get actionNotNow => 'Not now';

  @override
  String get actionOpen => 'Open';

  @override
  String get actionAdd => 'Add';

  @override
  String get actionSelect => 'Select';

  @override
  String get actionClear => 'Clear';

  @override
  String get actionStartOver => 'Start over';

  @override
  String get actionContactSupport => 'Contact support';

  @override
  String get navHome => 'Home';

  @override
  String get navNotifications => 'Notifications';

  @override
  String navNotificationsWithCount(int count) {
    return 'Notifications, $count unread';
  }

  @override
  String get authSignIn => 'Sign in';

  @override
  String get authSignUp => 'Create my account';

  @override
  String get authSignOut => 'Sign out';

  @override
  String get authEmail => 'Email';

  @override
  String get authPassword => 'Password';

  @override
  String get authFullName => 'Full name';

  @override
  String get authForgotPassword => 'Forgot your password?';

  @override
  String get authHaveAccount => 'I already have one';

  @override
  String get authVerifyEmailTitle => 'Confirm your email';

  @override
  String get authSignOutConfirmTitle => 'Sign out?';

  @override
  String get authSignOutConfirmBody =>
      'You\'ll need to sign in again to see your deliveries.';

  @override
  String get validationRequired => 'This is required';

  @override
  String get validationCodeSixDigits => 'Code must be 6 digits';

  @override
  String get validationCcpNumberDigits =>
      'CCP account number must contain 1 to 10 digits';

  @override
  String get validationCcpKeyDigits => 'CCP key must be exactly 2 digits';

  @override
  String get validationRipDigits => 'RIP must be exactly 20 digits';

  @override
  String get validationEmailInvalid => 'Enter a valid email address';

  @override
  String get validationPasswordTooShort => 'Use at least 8 characters';

  @override
  String get validationNumberInvalid => 'Enter a number';

  @override
  String get validationMoneyPrecision => 'Use no more than 2 decimal places';

  @override
  String get validationMustBePositive => 'Enter a number greater than zero';

  @override
  String validationTooLong(int max) {
    return 'Use at most $max characters';
  }

  @override
  String get validationSelectOne => 'Choose one';

  @override
  String get validationDateInPast => 'Choose a date in the future';

  @override
  String get validationDeadlineBeforeReady =>
      'The delivery deadline must be at or after the end of the pickup window';

  @override
  String get stateOfflineTitle => 'You\'re offline';

  @override
  String get stateOfflineBody =>
      'Check your connection. We\'ll load this as soon as you\'re back.';

  @override
  String get stateTimeoutTitle => 'That took too long';

  @override
  String get stateTimeoutBody =>
      'The server didn’t answer in time. Nothing was lost — try again.';

  @override
  String get stateServerErrorTitle => 'Something went wrong on our side';

  @override
  String get stateServerErrorBody =>
      'This isn\'t your fault. Try again in a moment.';

  @override
  String get stateMaintenanceTitle => 'Wassla is being updated';

  @override
  String get stateMaintenanceBody =>
      'It will be back in a few minutes. Nothing was lost: try again shortly.';

  @override
  String get stateNotFoundTitle => 'Not found';

  @override
  String get stateNotFoundBody =>
      'This may have been removed, or it was never yours to see.';

  @override
  String get stateForbiddenTitle => 'You can\'t do that here';

  @override
  String get stateForbiddenBody => 'Your account doesn\'t have access to this.';

  @override
  String get stateSessionExpiredTitle => 'Please sign in again';

  @override
  String get stateSessionExpiredBody =>
      'Your session ended. Sign in to pick up where you left off.';

  @override
  String get stateRateLimitedTitle => 'Too many attempts';

  @override
  String get stateRateLimitedBody => 'Wait a moment before trying again.';

  @override
  String get stateUnexpectedTitle => 'Something unexpected happened';

  @override
  String get stateUnexpectedBody =>
      'We couldn\'t complete that. Try again, and tell us if it keeps happening.';

  @override
  String get notFoundTitle => 'This page is gone';

  @override
  String get notFoundBody => 'The link may be old.';

  @override
  String get notFoundGoHome => 'Go to Home';

  @override
  String get stateSessionNotSavedTitle => 'This phone couldn\'t save that';

  @override
  String get stateSessionNotSavedBody =>
      'Nothing changed. Try again, and restart your phone if it keeps happening.';

  @override
  String get stateAppOutdatedTitle => 'This version is out of date';

  @override
  String get stateAppOutdatedBody =>
      'Update Wassla to continue. This part of the app no longer works on this version.';

  @override
  String get staleTitle => 'This has changed';

  @override
  String get staleTryAgain => 'Reload this screen and try again.';

  @override
  String get staleRequestNotOpen => 'This request isn\'t open any more.';

  @override
  String get staleRequestAlreadyMatched =>
      'This request has already been matched with a traveler.';

  @override
  String get staleJourneyNotActive => 'This journey isn\'t active any more.';

  @override
  String get staleOfferNotPending => 'This offer has already been answered.';

  @override
  String get staleMatchNotPending =>
      'This match isn\'t waiting on anyone any more.';

  @override
  String get staleCapacityExceeded =>
      'There isn\'t enough space left on this journey.';

  @override
  String get staleRouteChanged =>
      'The route details changed. We\'ve refreshed the price.';

  @override
  String get staleKycInvalid =>
      'Your identity check needs attention before you can do this.';

  @override
  String get staleTicketInvalid =>
      'A ticket on this journey needs attention before it can match.';

  @override
  String get staleReservationExpired => 'Your reserved space expired.';

  @override
  String get staleDealClosed => 'This delivery is closed.';

  @override
  String get stalePayoutProfileInvalid =>
      'Your payout details changed while you were on this page. Pull down to refresh, then try again.';

  @override
  String get stalePayoutCountryUnsupported =>
      'EUR payouts are not available in that country yet. Choose another country, or use DZD payouts.';

  @override
  String get staleStripeConnectUnavailable =>
      'EUR payout setup is temporarily unavailable. Your details are unchanged — please try again shortly.';

  @override
  String get staleStripeConnectProviderError =>
      'Stripe could not complete the request. Nothing was changed; please try again shortly.';

  @override
  String get stalePayoutSetupInvalid =>
      'That payout setup could not be completed. Check the details and try again.';

  @override
  String get stalePayoutSetupInProgress =>
      'Your Stripe payout account is being created. Continue the setup first; you can change the country or turn off EUR payouts once it is done.';

  @override
  String get stalePayoutEvidenceUnavailable =>
      'The uploaded document is no longer available. Please upload the crossed cheque again.';

  @override
  String get stalePayoutDocumentRefused =>
      'We couldn\'t accept this document. Upload a clear photo or a plain PDF without a password.';

  @override
  String get stalePayoutDocumentTooLarge =>
      'That file is over 8 MB. Choose a smaller one.';

  @override
  String get staleOfferExpired => 'This offer is no longer available.';

  @override
  String get moneyYouPay => 'You pay';

  @override
  String get moneyYouReceive => 'You receive';

  @override
  String get moneyYourEarnings => 'Your earnings';

  @override
  String get moneyTotalYouReceive => 'Total you receive';

  @override
  String get moneyMinimumReward => 'Minimum reward';

  @override
  String get moneyTotal => 'Total';

  @override
  String get moneyDepositPaid => 'Payments already applied';

  @override
  String get moneyRemainingToPay => 'Remaining to pay';

  @override
  String get paymentPayWhatIsLeftTitle => 'Pay what is left';

  @override
  String get paymentLeftToPay => 'Left to pay';

  @override
  String paymentAlreadyPaidOfTotal(String paid, String total) {
    return '$paid of $total is already paid';
  }

  @override
  String get moneyRefundToYou => 'Refund to you';

  @override
  String get moneyBreakdownTitle => 'How this adds up';

  @override
  String get moneyDepositNotExtra =>
      'This is credited towards your final payment. It isn\'t an extra charge.';

  @override
  String get moneyAmountCharged => 'You\'ll be charged';

  @override
  String moneyExchangeRate(String rate) {
    return 'Rate: $rate';
  }

  @override
  String get moneyChargedInDinars =>
      'Chargily charges in Algerian dinars. The delivery price stays in euros.';

  @override
  String get homeCreateRequest => 'Send a parcel';

  @override
  String get deliveriesTitle => 'Deliveries';

  @override
  String get dealUnavailableTitle => 'Delivery unavailable';

  @override
  String get dealUnavailableBody =>
      'This delivery is not available for this account. It may have changed, or the link may be out of date.';

  @override
  String get deliveriesFilterHistory => 'History';

  @override
  String get deliveriesJourneysSection => 'My journeys';

  @override
  String get requestStatusAwaitingDeposit => 'Payment needed';

  @override
  String get requestStatusOpen => 'Finding a traveler';

  @override
  String get requestStatusMatched => 'Matched';

  @override
  String get requestStatusInTransit => 'On the way';

  @override
  String get requestStatusDelivered => 'Delivered';

  @override
  String get requestStatusCompleted => 'Completed';

  @override
  String get requestStatusCancelled => 'Cancelled';

  @override
  String get requestStatusExpired => 'Expired';

  @override
  String get dealStatusOfferAccepted => 'Offer accepted';

  @override
  String get dealStatusPaymentRequired => 'Payment due';

  @override
  String get dealStatusFunded => 'Paid and protected';

  @override
  String get dealStatusPickupReady => 'Ready for pickup';

  @override
  String get dealStatusPickedUp => 'Picked up';

  @override
  String get dealStatusInTransit => 'On the way';

  @override
  String get dealStatusDeliveryReady => 'Ready to deliver';

  @override
  String get dealStatusDeliveryConfirmed => 'Delivered';

  @override
  String get dealStatusProtection => 'Payment protected';

  @override
  String get dealStatusCompleted => 'Completed';

  @override
  String get dealStatusCancelled => 'Cancelled';

  @override
  String get dealStatusDisputed => 'Under dispute';

  @override
  String get dealStatusRefunded => 'Refunded';

  @override
  String get dealStatusPartiallyRefunded => 'Partly refunded';

  @override
  String get dealStatusPaymentFailed => 'Payment failed';

  @override
  String get dealStatusExpired => 'Expired';

  @override
  String get requestCreateTitle => 'Send a parcel';

  @override
  String get requestAlreadyOpen => 'A parcel form is already open';

  @override
  String get requestOfferRoute =>
      'Use this route for your parcel? Your other details will stay the same.';

  @override
  String get requestApplyRoute => 'Apply route';

  @override
  String get requestKeepRoute => 'Keep current route';

  @override
  String get requestPickupLocation => 'Pickup from';

  @override
  String get requestDeliveryLocation => 'Deliver to';

  @override
  String get requestPickupHint => 'Where the traveler collects the parcel';

  @override
  String get requestDeliveryHint =>
      'Where the parcel is handed to the recipient';

  @override
  String get requestReadyFrom => 'Available for pickup from';

  @override
  String get requestDeadline => 'Must arrive by';

  @override
  String get requestTitle => 'What are you sending?';

  @override
  String get requestTitleHint => 'For example: 2 jeans and a jacket';

  @override
  String get requestCategory => 'Category';

  @override
  String get requestWeight => 'Weight';

  @override
  String get requestWeightUnit => 'kg';

  @override
  String get requestDimensions => 'Size';

  @override
  String get requestLength => 'Length';

  @override
  String get requestWidth => 'Width';

  @override
  String get requestHeight => 'Height';

  @override
  String get requestDimensionUnit => 'cm';

  @override
  String get requestSizeSmall => 'Small';

  @override
  String get requestSizeMedium => 'Medium';

  @override
  String get requestSizeExact => 'Exact size';

  @override
  String get requestSizeSmallHelp => 'Fits in a shoe box';

  @override
  String get requestSizeMediumHelp => 'Up to 40 × 30 × 20 cm';

  @override
  String get requestSizeExactHelp => 'I’ll measure it';

  @override
  String get requestDeclaredValue => 'Declared value';

  @override
  String get parcelWorthLabel => 'Worth';

  @override
  String get requestPhotos => 'Photos';

  @override
  String get requestHandlingNotes => 'Anything the traveler should know?';

  @override
  String get requestHandlingNotesHint => 'For example: keep it upright';

  @override
  String get requestHandlingNotesHintDocuments =>
      'For example: don\'t fold, keep it dry';

  @override
  String get requestNoteLabel => 'Note';

  @override
  String get parcelNoteToTraveler => 'Your note to the traveler';

  @override
  String get requestFragile => 'Fragile';

  @override
  String get requestAcknowledgementsTitle => 'Tick each one if it’s true';

  @override
  String get requestAckDescriptionAccurate => 'My description is accurate';

  @override
  String get requestAckItemLegal => 'It’s legal to send and receive';

  @override
  String get requestAckNoProhibited => 'Nothing prohibited is inside';

  @override
  String get requestAckValueAccurate => 'The value is accurate';

  @override
  String get requestAckCustoms => 'Customs rules are on me';

  @override
  String get requestProhibitedItemsLink => 'What can’t I send?';

  @override
  String get requestSizeExplainer =>
      'Larger parcels take more luggage space, so the price uses the bigger of the real weight and the size.';

  @override
  String sizePricingCountsAs(String chargeable, String actual) {
    return 'Counts as $chargeable because of its size (actual weight $actual)';
  }

  @override
  String get sizePricingWhy => 'Larger parcels take more luggage space.';

  @override
  String get requestCreated => 'Posted';

  @override
  String get requestAlreadyCreated =>
      'Your earlier request was saved. These changes weren’t applied. Review the original request before posting another.';

  @override
  String get depositRefundNote =>
      'It is refunded in full if nobody takes your parcel or if you cancel before a traveler accepts.';

  @override
  String get pricingUpdating => 'Updating the price';

  @override
  String get journeyTitle => 'Journey';

  @override
  String get journeyFrom => 'From';

  @override
  String get journeyTo => 'To';

  @override
  String get journeyModeFlight => 'Flight';

  @override
  String get journeyModeDrive => 'Drive';

  @override
  String get journeyDeparts => 'Departs';

  @override
  String get journeyArrives => 'Arrives';

  @override
  String get journeyCapacity => 'Space you can carry';

  @override
  String get journeyFlightNumber => 'Flight number';

  @override
  String get journeyFlightNumberHint => 'e.g. AH1006';

  @override
  String get journeyPublish => 'Publish journey';

  @override
  String get journeyCancel => 'Cancel journey';

  @override
  String get journeyStatusDraft => 'Draft';

  @override
  String get journeyStatusPendingVerification => 'Being checked';

  @override
  String get journeyStatusActive => 'Live';

  @override
  String get journeyStatusInProgress => 'Under way';

  @override
  String get journeyStatusCompleted => 'Completed';

  @override
  String get journeyStatusCancelled => 'Cancelled';

  @override
  String get journeyStatusExpired => 'Expired';

  @override
  String get journeyEmptyLegsTitle => 'Add your first leg';

  @override
  String get journeyEmptyLegsBody =>
      'A journey is made of legs. Paris to Algiers by plane, then Algiers to Jijel by road.';

  @override
  String get journeyRouteShape => 'Your route';

  @override
  String get journeyModeLabel => 'How you\'re traveling';

  @override
  String get journeyChooseDateTime => 'Choose date and time';

  @override
  String get journeyMaxLegsReached => 'A journey can hold at most 20 legs.';

  @override
  String get journeyCapacityInvalid =>
      'Enter between 0.01 and 200 kg, to two decimal places.';

  @override
  String get journeyLegDepartRequired => 'Say when this leg departs.';

  @override
  String get journeyLegDepartNotAfterPrevious =>
      'This leg has to depart after the leg before it.';

  @override
  String get journeyLegDepartBeforePreviousArrival =>
      'This leg departs before the previous one lands.';

  @override
  String get journeyLegArriveRequired => 'Add when this leg arrives.';

  @override
  String get journeyLegArriveBeforeDepart =>
      'Arrival has to be after departure.';

  @override
  String get journeyNotesLabel => 'Anything senders should know (optional)';

  @override
  String get journeyNotesHint =>
      'No liquids, small parcels only, meeting near the terminal…';

  @override
  String get journeySaveDraft => 'Yes, save it';

  @override
  String get journeyDraftNextSteps =>
      'Nothing is visible to senders yet. Publish it when your flight proof is approved.';

  @override
  String get journeyDraftNextStepsAuto =>
      'Nothing is visible to senders yet. Your trip goes live by itself once every check is approved.';

  @override
  String get journeyPublishBlockedProof =>
      'Every flight and ferry leg needs an approved ticket before this can go live.';

  @override
  String get journeyPublished =>
      'Your journey is live. Senders heading your way can see it.';

  @override
  String get journeyErrorNotPublishable =>
      'This journey can\'t be published from where it is now.';

  @override
  String get journeyErrorNoLegs =>
      'This journey has no legs, so there is nothing to publish.';

  @override
  String get journeyErrorLegPositions =>
      'The legs are numbered wrongly. Cancel this journey and create it again.';

  @override
  String get journeyErrorEndpointsMismatch =>
      'The first and last legs don\'t match the journey\'s start and destination.';

  @override
  String get journeyErrorLegEndpoints =>
      'One leg starts or ends somewhere the route doesn\'t pass through.';

  @override
  String get journeyErrorLegTime => 'One leg arrives before it departs.';

  @override
  String get journeyErrorLegArrivalRequired =>
      'Every leg needs an arrival time before you publish. Without it, no sender can be matched with this trip.';

  @override
  String get journeyErrorLegsDisconnected =>
      'The legs don\'t join up into one route.';

  @override
  String get journeyErrorLegTimeOrder => 'The legs aren\'t in time order.';

  @override
  String get journeyErrorNotOwned => 'This journey belongs to someone else.';

  @override
  String get journeyCancelConfirmTitle => 'Cancel this journey?';

  @override
  String get journeyCancelConfirmBody =>
      'Senders stop seeing it and any space they were holding is released. This can\'t be undone.';

  @override
  String get journeyCancelled => 'Journey cancelled.';

  @override
  String journeyReleasedAllocations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reserved spaces were released.',
      one: '1 reserved space was released.',
      zero: 'No reserved space was being held.',
    );
    return '$_temp0';
  }

  @override
  String get journeyErrorNotCancellable =>
      'This journey can\'t be cancelled from where it is now.';

  @override
  String get journeyErrorHasFundedDeal =>
      'A paid delivery is riding on this journey. Sort that delivery out first.';

  @override
  String get journeyMatchesInfoTitle => 'Senders make the first move';

  @override
  String get journeyMatchesInfoBody =>
      'You can\'t offer on these. If one of these senders picks you, their request arrives here.';

  @override
  String get routeStopLabel => 'Stop';

  @override
  String get routeAddStopTitle => 'Where do you stop?';

  @override
  String get routeChangeStopTitle => 'Change this stop';

  @override
  String get routeRemoveStop => 'Remove this stop';

  @override
  String get routeMoveStopEarlier => 'Move this stop earlier';

  @override
  String get routeMoveStopLater => 'Move this stop later';

  @override
  String get routeStopSameAsPrevious =>
      'This is the same city as the stop before it. Choose somewhere else, or remove one of them.';

  @override
  String routeSegmentBetween(String from, String to) {
    return '$from to $to';
  }

  @override
  String get routeFlightAirportsRequired =>
      'A flight starts and ends at an airport. Choose the airport for each end of this part.';

  @override
  String get routeAirportNeededTitle => 'Which airport?';

  @override
  String routeAirportNeededBody(String stop) {
    return 'You\'re flying from $stop, so we need the airport. The stop stays $stop — we just need to know how you leave it.';
  }

  @override
  String get routeChooseAirport => 'Choose airport';

  @override
  String get routeChooseAirportTitle => 'Which airport?';

  @override
  String get routeChangeAirport => 'Change';

  @override
  String get routeErrorModeUnavailable =>
      'That part of the route can\'t be driven. There\'s no road between those two countries, so it has to be a flight.';

  @override
  String get journeyEditTitle => 'Edit journey';

  @override
  String get journeyEditAction => 'Edit';

  @override
  String get journeySaveChanges => 'Save changes';

  @override
  String get journeyEditSaved => 'Journey updated.';

  @override
  String journeyEditSavedProofReset(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Journey updated. $count flight proofs went back for review because those flights changed.',
      one:
          'Journey updated. One flight proof went back for review because that flight changed.',
    );
    return '$_temp0';
  }

  @override
  String get journeyEditBlockedTitle => 'This journey can\'t be edited';

  @override
  String get journeyEditBlockedStatus =>
      'This journey can no longer be edited because it is already published. Cancel it and create a new one if the route has changed.';

  @override
  String get journeyEditBlockedDependent =>
      'This journey can no longer be edited because a sender is already counting on this route.';

  @override
  String get journeyEditStaleRoute =>
      'This route changed while you were editing it. Reopen it and try again.';

  @override
  String get journeyEditProofNotice =>
      'Changing a flight or ferry leg\'s places, number or times means its ticket no longer shows that trip, so we\'ll check it again.';

  @override
  String get journeyEditProofWarningTitle =>
      'Your ticket will be checked again';

  @override
  String get journeyEditProofWarningBody =>
      'You\'ve changed a leg that already has a ticket. That ticket no longer shows this trip, so it goes back for review and the journey can\'t go live until it\'s approved again.';

  @override
  String get proofErrorStorageUnavailable =>
      'We couldn\'t store your file just now.';

  @override
  String get proofRetryTitle => 'Upload didn\'t finish';

  @override
  String get proofRetryFileKept => 'Your image is still selected.';

  @override
  String get proofRetry => 'Try again';

  @override
  String get proofTitle => 'Show us your ticket';

  @override
  String get proofExplainerFlight =>
      'Boarding pass or booking. We check it, then you can publish your trip.';

  @override
  String get proofExplainerFlightAuto =>
      'Boarding pass or booking. Once every check is approved, your trip goes live by itself.';

  @override
  String get proofDriveNotRequired =>
      'You drive this part, so there is nothing to send.';

  @override
  String get proofUpload => 'Send my ticket';

  @override
  String get proofStatusMissing => 'Not uploaded';

  @override
  String get proofStatusPending => 'Being reviewed';

  @override
  String get proofStatusApproved => 'Approved';

  @override
  String get proofStatusRejected => 'Not accepted';

  @override
  String proofRejectedReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get proofKindLabel => 'What is it?';

  @override
  String get proofKindTicket => 'Ticket';

  @override
  String get proofKindBoardingPass => 'Boarding pass';

  @override
  String get proofKindBookingConfirmation => 'Booking';

  @override
  String get proofFileTooLarge =>
      'That image is over 10 MB. Pick a smaller one.';

  @override
  String get proofFileTypeNotAllowed =>
      'Only JPEG, PNG and WebP images are accepted.';

  @override
  String get proofTakePhoto => 'Take a photo';

  @override
  String get proofUploading => 'Uploading your proof…';

  @override
  String get proofUploaded => 'Proof received. We\'ll review it shortly.';

  @override
  String get proofExistingTitle => 'What you\'ve already sent';

  @override
  String get proofErrorUploadClosed =>
      'This journey is past the point where proof can be added.';

  @override
  String proofLegLabel(int position, String from, String to) {
    return 'Leg $position: $from to $to';
  }

  @override
  String get kycTitle => 'Identity check';

  @override
  String get kycStatusNotStarted => 'Not started';

  @override
  String get kycStatusPending => 'Being reviewed';

  @override
  String get kycStatusApproved => 'Verified';

  @override
  String get kycStatusRejected => 'Not approved';

  @override
  String get kycStartAction => 'Start identity check';

  @override
  String get kycRetryAction => 'Try again';

  @override
  String get kycPendingBody =>
      'We\'re reviewing your documents. This usually takes less than a day.';

  @override
  String get kycApprovedBody =>
      'You\'re verified. You can publish journeys and carry parcels.';

  @override
  String get kycRejectedBody =>
      'We couldn\'t verify your documents. You can submit again.';

  @override
  String get kycRequiredForJourney =>
      'You need to be verified before you can publish a journey.';

  @override
  String get discoveryTravelersTitle => 'Travelers for this parcel';

  @override
  String get discoveryEmptyRequestsTitle => 'No parcels yet';

  @override
  String get discoveryEmptyRequestsBody =>
      'Nothing matches your journey right now. We\'ll notify you when something does.';

  @override
  String get findTravelersRouteFitExcellent => 'Excellent route match';

  @override
  String get findTravelersRouteFitGood => 'Good route match';

  @override
  String get findTravelersRouteFitCompatible => 'Compatible route';

  @override
  String get findTravelersTimingComfortable => 'Arrives with time to spare';

  @override
  String get findTravelersTimingFits => 'Fits your delivery window';

  @override
  String get findTravelersNewTraveller => 'New';

  @override
  String get findTravelersIneligibleAwaitingDeposit =>
      'Pay to publish this request. Travelers can\'t see it yet.';

  @override
  String get findTravelersIneligibleAlreadyMatched =>
      'This parcel already has a traveler.';

  @override
  String get findTravelersIneligibleClosed => 'This request is closed.';

  @override
  String get findTravelersIneligibleInProgress =>
      'This parcel is already on its way.';

  @override
  String get findTravelersDirectLeg => 'Carried in one leg';

  @override
  String get findTravelersWholeTripMatches => 'This whole trip is your route';

  @override
  String get findTravelersIdentityVerified => 'Identity verified';

  @override
  String get findTravelersFlightProofApproved => 'Flight ticket verified';

  @override
  String get findTravelersSortBestMatch => 'Best match';

  @override
  String get findTravelersSortSoonest => 'Soonest trip';

  @override
  String get findTravelersShowMore => 'Show more travelers';

  @override
  String findTravelersStop(String city, String iata) {
    return '$city · $iata';
  }

  @override
  String findTravelersTransfers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count transfers',
      one: '1 transfer',
    );
    return '$_temp0';
  }

  @override
  String findTravelersPicksUpIn(String place) {
    return 'Picks up in $place';
  }

  @override
  String findTravelersArrivesIn(String place) {
    return 'Arrives in $place';
  }

  @override
  String findTravelersArrivesBeforeDeadline(String arrival, String deadline) {
    return 'Arrives $arrival, before your $deadline deadline';
  }

  @override
  String findTravelersHasRoomFor(String weight) {
    return 'Has room for $weight kg';
  }

  @override
  String findTravelersDeliveries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deliveries',
      one: '1 delivery',
      zero: 'No deliveries yet',
    );
    return '$_temp0';
  }

  @override
  String get discoveryDetourSmall => 'Barely a detour';

  @override
  String get discoveryDetourModerate => 'Small detour';

  @override
  String get discoveryDetourLarge => 'Noticeable detour';

  @override
  String get offerProposeTitle => 'Request to carry';

  @override
  String offerLoweredBoost(String amount) {
    return 'The sender lowered the Boost. New total $amount.';
  }

  @override
  String get offerTravelerMustConfirm =>
      'The traveler must confirm the new total first.';

  @override
  String get offerAccept => 'Accept';

  @override
  String get offerDecline => 'Decline';

  @override
  String get offerWithdraw => 'Withdraw request';

  @override
  String get offerAwaitingYou => 'Your move';

  @override
  String get offerStatusPending => 'Waiting';

  @override
  String get offerStatusAccepted => 'Accepted';

  @override
  String get offerStatusDeclined => 'Declined';

  @override
  String get offerStatusWithdrawn => 'Withdrawn';

  @override
  String get offerStatusExpired => 'Expired';

  @override
  String get offerDeclineConfirmTitle => 'Decline this request?';

  @override
  String get offerDeclineConfirmBody =>
      'The other side will be told. This parcel closes for this trip.';

  @override
  String get offerAcceptTravelerBody =>
      'You’re paid 48 hours after delivery. You can chat once you say yes.';

  @override
  String offerAcceptTravelerConfirmTitle(String amount) {
    return 'Receive $amount for this delivery?';
  }

  @override
  String get offerPayoutCurrencyTitle => 'Choose how you\'ll be paid';

  @override
  String get offerPayoutCurrencyTraveler =>
      'Before you accept, choose the currency you want to be paid in. Your bank details can wait until later.';

  @override
  String get offerChoosePayoutCurrency => 'Choose payout currency';

  @override
  String get offerCannotAcceptTitle => 'This offer can\'t be accepted yet';

  @override
  String get offerDepositRouteTraveler =>
      'Wassla can\'t pay you for this parcel with your current payout choice, so this offer can\'t be accepted yet. Check your payout methods, or look at other parcels.';

  @override
  String get offerPaymentsPaused =>
      'Accepting offers is paused while payments are being set up. Please try again later.';

  @override
  String get offerNoLongerFits =>
      'The parcel or the trip changed, and they no longer fit together.';

  @override
  String get offerEmptyTitle => 'No request yet';

  @override
  String get offerEmptyBody => 'A request to carry a parcel will show up here.';

  @override
  String get paymentTitle => 'Payment';

  @override
  String get paymentChooseProvider => 'How would you like to pay?';

  @override
  String get paymentProviderStripe => 'Card, in euros';

  @override
  String get paymentProviderStripeSubtitle =>
      'Visa, Mastercard and other cards';

  @override
  String get paymentProviderChargily => 'CIB or Edahabia card, in dinars';

  @override
  String get paymentProviderChargilySubtitle =>
      'Algerian cards — CIB and Edahabia';

  @override
  String get paymentProviderUnavailable => 'Unavailable right now';

  @override
  String get paymentProviderNotConfigured => 'Not available yet';

  @override
  String get paymentProviderDisabled => 'Temporarily switched off';

  @override
  String get paymentProviderConfigurationInvalid => 'Not ready yet';

  @override
  String get paymentProviderAmountTooSmall => 'Below this method\'s minimum';

  @override
  String get paymentCheckoutFailedTitle => 'We could not start this payment';

  @override
  String get paymentCheckoutFailedBody =>
      'The payment provider refused to open a checkout. Nothing has been charged. Try the other method, or come back shortly.';

  @override
  String paymentRailEquivalent(String amount) {
    return 'Equivalent to $amount';
  }

  @override
  String paymentRailRate(String rate) {
    return '€1 = $rate DA';
  }

  @override
  String get paymentRailRateLocked =>
      'The rate is locked when you start the payment. The delivery price stays in euros.';

  @override
  String a11yPaymentRailCharge(String provider, String amount) {
    return '$provider, charges $amount';
  }

  @override
  String get paymentNoProvidersTitle => 'No payment method available';

  @override
  String get paymentNoProvidersBody =>
      'Payment is temporarily unavailable. Nothing has been charged and your delivery is unaffected.';

  @override
  String paymentPayAction(String amount) {
    return 'Pay $amount';
  }

  @override
  String get paymentOpeningProvider => 'Opening secure checkout…';

  @override
  String get paymentFailedTitle => 'Payment didn\'t go through';

  @override
  String get paymentFailedBody => 'Nothing was charged. You can try again.';

  @override
  String get paymentStatusRequired => 'Payment needed';

  @override
  String get paymentStatusPaid => 'Paid';

  @override
  String get paymentStatusRefundPending => 'Refund on the way';

  @override
  String get paymentStatusPartiallyRefunded => 'Partly refunded';

  @override
  String get paymentStatusRefunded => 'Refunded';

  @override
  String get paymentRedirectNotProof =>
      'We confirm every payment with the provider before marking it paid.';

  @override
  String get guestPayTitle => 'Payment request';

  @override
  String get guestPayAsked => 'You’re asked to pay';

  @override
  String get guestPayWith => 'Pay with';

  @override
  String get guestPayNoAccount => 'You don’t need an account.';

  @override
  String get guestPayPaidTitle => 'This is already paid';

  @override
  String get guestPayPaidBody => 'Nothing more to do. You can close this page.';

  @override
  String get guestPayLessThanHour => 'less than an hour';

  @override
  String guestPayHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more hours',
      one: '1 more hour',
    );
    return '$_temp0';
  }

  @override
  String guestPayDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more days',
      one: '1 more day',
    );
    return '$_temp0';
  }

  @override
  String guestPayValidFor(String duration) {
    return 'This link works for $duration.';
  }

  @override
  String get guestPayPayerEmail => 'Email for your receipt';

  @override
  String get guestPayPayerEmailHelp =>
      'Also used if you get a refund. No account is created.';

  @override
  String get guestPayInvalidTitle => 'This link is no longer active';

  @override
  String get guestPayInvalidBody =>
      'It may have expired or been stopped by the person who sent it. If a payment is still needed, ask them for a new link.';

  @override
  String get recipientTitle => 'Who receives it?';

  @override
  String get recipientName => 'Name';

  @override
  String get recipientEmail => 'Email';

  @override
  String get recipientEmailUnavailable =>
      'This email cannot be used. Enter another email for the recipient.';

  @override
  String get recipientEmailConflictAfterPickup =>
      'The recipient email cannot be used. Contact support to update it.';

  @override
  String get recipientLanguage => 'Language';

  @override
  String get recipientPhone => 'Phone (optional)';

  @override
  String get recipientNote => 'Note for the recipient (optional)';

  @override
  String get recipientSave => 'Save';

  @override
  String get recipientSaved => 'Recipient saved';

  @override
  String get recipientRequiredBody =>
      'Add the recipient to get your pickup code.';

  @override
  String get recipientRecordedForTraveler =>
      'The sender has provided the recipient\'s details.';

  @override
  String get pickupSenderReveal => 'Show my code';

  @override
  String get pickupSenderWarning => 'Never send this code in a message';

  @override
  String get pickupTravelerExplainer =>
      'Ask the sender for their pickup code when they hand you the parcel.';

  @override
  String get pickupCodeLabel => 'Pickup code';

  @override
  String get pickupConfirmAction => 'Confirm collection';

  @override
  String get pickupConfirmedTitle => 'Pickup confirmed';

  @override
  String get pickupConfirmedBody => 'You\'re carrying this parcel now.';

  @override
  String get pickupAwaitingTitle => 'Waiting for pickup';

  @override
  String get pickupAwaitingSenderBody =>
      'The traveler will ask for your pickup code when you meet.';

  @override
  String get pickupAwaitingTravelerBody =>
      'Meet the sender and ask for their pickup code.';

  @override
  String get deliveryTravelerExplainer =>
      'Let the recipient check the parcel, enter their code, then hand it over.';

  @override
  String get deliveryCodeLabel => 'Delivery code';

  @override
  String get deliveryConfirmAction => 'Confirm delivery';

  @override
  String get deliveryConfirmedTitle => 'Delivery confirmed';

  @override
  String get deliveryConfirmedTravelerBody =>
      'Thank you. Your payout is being prepared.';

  @override
  String get deliveryConfirmedSenderBody =>
      'Your parcel arrived. Your payment stays protected for a little longer.';

  @override
  String get deliverySenderTitle => 'Delivery code';

  @override
  String get deliveryCodeLockedBody =>
      'For safety, the delivery code stays locked for 30 minutes after pickup. The recipient hasn\'t been emailed yet either.';

  @override
  String get deliveryCodeLockedWhy => 'Why the wait?';

  @override
  String get deliveryCodeLockedWhyBody =>
      'The pause means a code can\'t be handed over at the same moment as the parcel. It\'s what stops a delivery being marked complete before it happens.';

  @override
  String deliveryCodeSentToRecipient(String recipient) {
    return 'We\'ve emailed the code to $recipient.';
  }

  @override
  String get deliveryCodeReveal => 'Show delivery code';

  @override
  String get deliveryCodeSenderWarning =>
      'Give it only to your recipient, never to the traveler.';

  @override
  String get deliveryCodeTravelerNever =>
      'Only the recipient has this code. Ask them for it in person after they check the parcel.';

  @override
  String codeAttemptsRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attempts left',
      one: '1 attempt left',
    );
    return '$_temp0';
  }

  @override
  String get codeIncorrect => 'That code isn\'t right. Check it and try again.';

  @override
  String get codeLockedTitle => 'Too many wrong attempts';

  @override
  String codeLockedBody(String when) {
    return 'Try again at $when. If you\'re stuck, ask the sender to issue a new code.';
  }

  @override
  String get codeRotate => 'Get a new code';

  @override
  String get codeRotated => 'New code issued. The old one no longer works.';

  @override
  String get codeRotateConfirmTitle => 'Issue a new code?';

  @override
  String get codeRotateConfirmBody =>
      'The code you already shared will stop working immediately.';

  @override
  String get codeNotAvailableYet =>
      'This code isn\'t available yet. Wait for the safety period to end, then try again.';

  @override
  String get protectionTitle => 'Payment protected';

  @override
  String protectionSenderBody(String when) {
    return 'Your payment is held until $when. If something\'s wrong with the delivery, open a dispute before then.';
  }

  @override
  String protectionTravelerBody(String when) {
    return 'Delivered. Your payout is released after $when, once the protection window closes.';
  }

  @override
  String get protectionEnded => 'Protection window closed';

  @override
  String get protectionExplainerBody =>
      'Funds are held pending delivery confirmation and the 48-hour protection period. Wassla releases them only after that period ends and no dispute is open.';

  @override
  String get payoutTitle => 'Payout';

  @override
  String get payoutStatusNotEligible => 'Not yet';

  @override
  String get payoutStatusEligible => 'Ready';

  @override
  String get payoutStatusScheduled => 'Scheduled';

  @override
  String get payoutStatusProcessing => 'On the way';

  @override
  String get payoutStatusPaid => 'Paid';

  @override
  String get payoutStatusFailed => 'Failed';

  @override
  String get payoutStatusCancelled => 'Cancelled';

  @override
  String get payoutStatusFrozen => 'On hold';

  @override
  String get payoutFrozenBody =>
      'A dispute is open on this delivery, so the payout is on hold until it\'s resolved.';

  @override
  String get payoutEmptyTitle => 'No payouts yet';

  @override
  String get payoutEmptyBody =>
      'Complete a delivery and your earnings appear here.';

  @override
  String get disputeOpenTitle => 'What went wrong?';

  @override
  String get disputeReasonNotDelivered => 'It never arrived';

  @override
  String get disputeReasonDamaged => 'It’s damaged';

  @override
  String get disputeReasonWrongItem => 'It’s the wrong item';

  @override
  String get disputeReasonLate => 'It came too late';

  @override
  String disputeReasonNoShow(String name) {
    return '$name didn’t come';
  }

  @override
  String get disputeReasonPayment => 'A money problem';

  @override
  String disputeStopsMoneyTitle(String name) {
    return '$name’s money stops now';
  }

  @override
  String disputeOpenNoticeSender(String name) {
    return 'Payment is paused while we check. Wassla can read your chat with $name while the dispute is open. A refund isn’t guaranteed.';
  }

  @override
  String get disputeCheckingTitle => 'We’re checking';

  @override
  String get disputeWaitingProofTitle => 'Send us more proof';

  @override
  String get disputeStageYouTold => 'You tell us';

  @override
  String disputeStageOtherTold(String name) {
    return '$name told us';
  }

  @override
  String get disputeStageOpened => 'Opened';

  @override
  String get disputeStageWeCheck => 'We check';

  @override
  String get disputeStageWeDecide => 'We decide';

  @override
  String disputeStaysWithUs(String amount) {
    return 'Your $amount stays with us';
  }

  @override
  String get disputeStaysWithUsBody =>
      'Nobody is paid until we decide. A refund isn’t guaranteed.';

  @override
  String get disputeWhatYouSent => 'What you sent';

  @override
  String get disputeWhatBothSent => 'What you both sent';

  @override
  String get disputeAddFewWords => 'Add a few words';

  @override
  String disputeDetailsRowSubtitle(String reference) {
    return 'Case $reference, dates, history';
  }

  @override
  String disputeDetailsDecidedRowSubtitle(String reference) {
    return 'Case $reference, photos, history';
  }

  @override
  String get disputeDecidedRefundSenderTitle => 'You get it all back';

  @override
  String get disputeDecidedRefundTravelerTitle => 'The sender gets a refund';

  @override
  String disputeDecidedTravelerPaidSenderTitle(String name) {
    return 'We paid $name';
  }

  @override
  String get disputeDecidedTravelerPaidTravelerTitle => 'You get your full pay';

  @override
  String get disputeDecidedSplitSenderTitle => 'You get part of it back';

  @override
  String get disputeDecidedSplitTravelerTitle => 'You get part of your pay';

  @override
  String disputeFromName(String parcel, String name) {
    return '$parcel, from $name';
  }

  @override
  String disputeOfYouPaid(String amount) {
    return 'of the $amount you paid';
  }

  @override
  String disputeInsteadOf(String amount) {
    return 'instead of $amount';
  }

  @override
  String get disputeWhyLabel => 'Why';

  @override
  String get disputeBackHowPaidTitle => 'Back the way you paid';

  @override
  String get disputeDecisionNotReceiptShort =>
      'This is our decision, not proof the money has arrived yet. Check your payment method.';

  @override
  String get disputeNoRefundSentTitle => 'No refund is sent';

  @override
  String get disputeNoPayoutSentTitle => 'No pay for this delivery';

  @override
  String get disputeSentLikeOtherPayTitle => 'Sent like your other pay';

  @override
  String get disputeFollowInYourMoney => 'Follow it in Your money';

  @override
  String get disputeSeeDelivery => 'See the delivery';

  @override
  String get disputeDescription => 'What happened?';

  @override
  String get disputeDescriptionHint =>
      'What you expected, and what actually happened';

  @override
  String get disputeSubmit => 'Next: add photos';

  @override
  String get disputeStatusOpen => 'Open';

  @override
  String get disputeStatusAwaitingEvidence => 'Waiting for evidence';

  @override
  String get disputeStatusUnderReview => 'Being reviewed';

  @override
  String get disputeStatusResolved => 'Resolved';

  @override
  String get disputeStatusClosed => 'Closed';

  @override
  String get disputeEvidenceTitle => 'Evidence';

  @override
  String get disputeAddPhoto => 'Add a photo';

  @override
  String get disputeAddNote => 'Add a note';

  @override
  String disputeUploading(int percent) {
    return 'Uploading… $percent%';
  }

  @override
  String disputeFileTooLarge(String limit) {
    return 'That file is too large. The limit is $limit.';
  }

  @override
  String get disputeFileTypeNotAllowed => 'Choose a JPEG, PNG or WebP photo.';

  @override
  String get disputeEvidenceLimitReached =>
      'You\'ve added the maximum number of items.';

  @override
  String get disputeResolutionTitle => 'Decision';

  @override
  String get disputeResolutionRefunded => 'Refund decided for the sender';

  @override
  String get disputeResolutionTravelerPaid => 'Payout decided for the traveler';

  @override
  String get disputeResolutionPartial => 'Shared between both sides';

  @override
  String get disputeWindowClosedTitle => 'The dispute window has closed';

  @override
  String get disputeWindowClosedBody =>
      'Disputes can be opened for 48 hours after delivery.';

  @override
  String get cancelTitle => 'Cancel this delivery?';

  @override
  String get cancelConfirmAction => 'Cancel the delivery';

  @override
  String get cancelKeepAction => 'Keep it';

  @override
  String get cancelYouGetBack => 'You get back';

  @override
  String cancelNotRefundedTitle(String amount) {
    return '$amount isn’t refunded';
  }

  @override
  String cancelLateReason(String name) {
    return 'Pickup is close. It covers $name’s time and Wassla’s service.';
  }

  @override
  String cancelFreeUntil(String deadline) {
    return 'Free until $deadline';
  }

  @override
  String get cancelFullRefund => 'You\'ll be refunded in full.';

  @override
  String get cancelWithCompensation =>
      'Because it\'s close to pickup, part of your payment isn\'t refunded. It covers the traveler\'s time and Wassla\'s service.';

  @override
  String get cancelNotAllowedTitle => 'This can\'t be cancelled here';

  @override
  String get cancelAfterPickupBody =>
      'The parcel has already been picked up. If something\'s wrong, open a dispute instead.';

  @override
  String get cancelOutcomeTitle => 'What happens';

  @override
  String get cancelCancelledTitle => 'Cancelled';

  @override
  String get cancelRefundOnWay => 'Your refund is on the way.';

  @override
  String get ratingTitle => 'How was your experience?';

  @override
  String ratingHowWas(String name) {
    return 'How was $name?';
  }

  @override
  String ratingBlindNoteNamed(String name) {
    return '$name sees it once you have both left one, or when the time is up.';
  }

  @override
  String get ratingSenderPrompt => 'Rate the traveler';

  @override
  String get ratingTravelerPrompt => 'Rate the sender';

  @override
  String ratingScoreLabel(int score) {
    return '$score out of 5';
  }

  @override
  String get ratingTagsLabel => 'What stood out?';

  @override
  String get ratingTagCommunication => 'Good communication';

  @override
  String get ratingTagPunctual => 'On time';

  @override
  String get ratingTagCarefulHandling => 'Careful with the parcel';

  @override
  String get ratingTagClearInstructions => 'Clear instructions';

  @override
  String get ratingTagFriendly => 'Friendly';

  @override
  String get ratingTagLate => 'Late';

  @override
  String get ratingTagPoorCommunication => 'Poor communication';

  @override
  String get ratingTagDamaged => 'Damaged parcel';

  @override
  String get ratingCommentLabel => 'Anything else? (optional)';

  @override
  String get ratingSubmit => 'Send my review';

  @override
  String get ratingWaitingForOther =>
      'Your rating is saved. You\'ll see theirs once they\'ve rated you too.';

  @override
  String get ratingHiddenUntilBoth => 'Hidden until you both rate';

  @override
  String get ratingWindowClosed => 'The rating window has closed.';

  @override
  String get ratingEmptyTitle => 'No ratings yet';

  @override
  String get ratingEmptyBody => 'Ratings appear after a delivery is completed.';

  @override
  String get boostExplainer => 'Travelers see your parcel first.';

  @override
  String get chatTitle => 'Messages';

  @override
  String get chatEmptyTitle => 'No conversations';

  @override
  String get chatEmptyBody => 'Chat opens once a delivery is paid for.';

  @override
  String get chatThreadEmptyTitle => 'Say hello';

  @override
  String get chatThreadEmptyBody => 'Arrange where and when to meet.';

  @override
  String get chatComposerHint => 'Write a message';

  @override
  String get chatSend => 'Send';

  @override
  String get chatSending => 'Sending…';

  @override
  String get chatClosedTitle => 'This conversation is closed';

  @override
  String get chatClosedBody =>
      'You can still read it, but new messages aren\'t possible.';

  @override
  String get chatUnavailableTitle => 'Chat isn\'t available yet';

  @override
  String get chatUnavailableBody =>
      'Chat opens for this delivery once payment is confirmed.';

  @override
  String get chatNeverShareCodes => 'Never send a secret code here.';

  @override
  String get chatAddPhoto => 'Add a photo';

  @override
  String get chatPhotoSheetTitle => 'Send a photo';

  @override
  String get chatPhotoTake => 'Take a photo';

  @override
  String get chatPhotoChoose => 'Choose from your photos';

  @override
  String get chatPhotoLimitHint => 'Up to 5 at once';

  @override
  String chatPhotoPreviewTo(String name) {
    return 'To $name';
  }

  @override
  String get chatPhotoCaptionHint => 'Add a few words';

  @override
  String get chatPhotoRemove => 'Remove photo';

  @override
  String get chatPhotoAddMore => 'Add more photos';

  @override
  String get chatPhotoExpired => 'Photo no longer available';

  @override
  String get chatPhotoTapToReload => 'Tap to load again';

  @override
  String get chatPhotoLastMessage => 'Photo';

  @override
  String chatPhotoFrom(String name, String time) {
    return 'Photo from $name, $time';
  }

  @override
  String chatPhotoMine(String time) {
    return 'Your photo, $time';
  }

  @override
  String chatPhotoFromNoTime(String name) {
    return 'Photo from $name';
  }

  @override
  String get chatPhotoMineNoTime => 'Your photo';

  @override
  String get chatPhotoCloseViewer => 'Close photo';

  @override
  String get chatPhotoInvalid =>
      'This photo couldn\'t be sent. Choose another one.';

  @override
  String get chatMessageNotSent => 'Not sent. It\'s still here.';

  @override
  String get chatTryAgain => 'Try again';

  @override
  String get chatDeletePending => 'Delete';

  @override
  String get chatOfflineBanner =>
      'No internet. Your messages will be sent when you\'re back online.';

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get notificationsMarkAllRead => 'Mark all as read';

  @override
  String get notificationsEmptyTitle => 'Nothing new';

  @override
  String get notificationsEmptyBody =>
      'Offers, payments and delivery updates show up here.';

  @override
  String get profileTitle => 'Profile';

  @override
  String get profilePhotoTitle => 'Profile photo';

  @override
  String get profilePhotoHelpEmpty =>
      'Add a photo so people recognise you. It\'s optional. Anyone who sees your first name also sees your photo, visitors included.';

  @override
  String get profilePhotoHelpActive =>
      'Anyone who sees your first name also sees this photo, visitors included.';

  @override
  String get profilePhotoTake => 'Take a photo';

  @override
  String get profilePhotoChoose => 'Choose from library';

  @override
  String get profilePhotoRemove => 'Remove photo';

  @override
  String get profilePhotoView => 'View photo';

  @override
  String get profilePhotoUploading => 'Uploading your photo…';

  @override
  String get profilePhotoUpdated => 'Photo updated';

  @override
  String get profilePhotoRemoved => 'Photo removed';

  @override
  String get profilePhotoRemoveTitle => 'Remove your photo?';

  @override
  String get profilePhotoRemoveBody =>
      'People will see your initials instead. You can add a new photo at any time.';

  @override
  String get profilePhotoWassla => 'Wassla removed your photo';

  @override
  String get profilePhotoWasslaBody =>
      'It didn\'t follow our rules. You can add a different photo.';

  @override
  String profilePhotoWasslaReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get profilePhotoDismiss => 'Dismiss';

  @override
  String get profilePhotoTooLarge =>
      'That image is too large. Choose one under 10 MB.';

  @override
  String get profilePhotoTypeNotAllowed =>
      'That file type isn\'t accepted. Use a JPEG, PNG or WebP image.';

  @override
  String get profilePhotoAccountInactive =>
      'Your account can\'t add a photo right now. Contact support if you think this is a mistake.';

  @override
  String get profilePhotoStorageUnavailable =>
      'Photo storage is unavailable right now. Your photo is still selected. Try again in a moment.';

  @override
  String get profilePhotoOffline =>
      'You\'re offline. Your photo is still selected. Try again once you\'re connected.';

  @override
  String get profilePhotoFailed =>
      'Your photo didn\'t upload. It\'s still selected. Try again.';

  @override
  String get profilePhotoChanged =>
      'Your photo changed since this page opened. This is the current one: try again to replace it.';

  @override
  String get profilePhotoPickFailed =>
      'We couldn\'t open your camera or photos. Check that Wassla is allowed to use them in your device settings.';

  @override
  String get profilePhotoUnreadable =>
      'We couldn\'t read that photo. Choose it again.';

  @override
  String get photoPickBlocked =>
      'We couldn\'t open your camera or photos safely just now. Try again in a moment.';

  @override
  String get profilePhotoUncertain =>
      'We couldn\'t be sure that photo was the one you chose, so it wasn\'t used. Choose it again.';

  @override
  String get profilePhotoPrepareFailed =>
      'We couldn\'t get that photo ready. Try again, or choose a different photo.';

  @override
  String get profilePhotoDiscard => 'Discard this photo';

  @override
  String get profileVerification => 'Identity verification';

  @override
  String get profileNotificationSettings => 'Notifications';

  @override
  String get profileLanguage => 'Language';

  @override
  String get profileLanguageSystem => 'Device language';

  @override
  String get profileAppLanguage => 'App language';

  @override
  String get profileAppLanguageHelp =>
      'What you read inside Wassla. Stored on this phone.';

  @override
  String get profileEmailLanguage => 'Email language';

  @override
  String get profileEmailLanguageHelp =>
      'What we write to you in: payments, verification, deliveries, disputes and account security. Saved to your account.';

  @override
  String get profileEmailLanguageSaved => 'Email language updated';

  @override
  String get profileTerms => 'Terms of service';

  @override
  String get profilePrivacy => 'Privacy policy';

  @override
  String get profileLinkOpenFailed =>
      'We couldn\'t open that page. Check that you have a browser installed.';

  @override
  String get profileCurrency => 'Currency';

  @override
  String get currencyTitle => 'Your currency';

  @override
  String get currencyHelp =>
      'Prices show in it. At first we pick it from your phone.';

  @override
  String currencyName(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'EUR': 'Euro',
      'AED': 'UAE dirham',
      'USD': 'US dollar',
      'GBP': 'British pound',
      'CAD': 'Canadian dollar',
      'CHF': 'Swiss franc',
      'MAD': 'Moroccan dirham',
      'SAR': 'Saudi riyal',
      'QAR': 'Qatari riyal',
      'TRY': 'Turkish lira',
      'CNY': 'Chinese yuan',
      'other': '$code',
    });
    return '$_temp0';
  }

  @override
  String get profileAppearance => 'Light or dark';

  @override
  String get profileAppearanceSystem => 'Match device';

  @override
  String get profileAppearanceLight => 'Light';

  @override
  String get profileAppearanceDark => 'Dark';

  @override
  String get profileEmailVerified => 'Email verified';

  @override
  String get profileEmailUnverified => 'Email not verified';

  @override
  String profileMemberSince(String date) {
    return 'With Wassla since $date';
  }

  @override
  String profileVersion(String version) {
    return 'Version $version';
  }

  @override
  String get locationSearchTitle => 'Choose a place';

  @override
  String get locationSearchHint => 'Search localities and airports';

  @override
  String get locationSearchStart =>
      'Type a locality, municipality, commune, or airport';

  @override
  String placeTierWilaya(String name) {
    return '$name Province';
  }

  @override
  String placeTierDepartment(String name) {
    return '$name department';
  }

  @override
  String placeTierRegion(String name) {
    return '$name region';
  }

  @override
  String placeTierProvince(String name) {
    return '$name province';
  }

  @override
  String placeTierAutonomousCommunity(String name) {
    return '$name autonomous community';
  }

  @override
  String placeTierState(String name) {
    return '$name state';
  }

  @override
  String placeTierDistrict(String name) {
    return '$name district';
  }

  @override
  String get locationTypeAirport => 'Airport';

  @override
  String locationAirportServesPlace(String place) {
    return 'Serves $place';
  }

  @override
  String locationAirportNearPlace(String place) {
    return 'Near $place';
  }

  @override
  String locationAirportNearbyDistance(String distance) {
    return 'Nearby airport · $distance km';
  }

  @override
  String get locationHiddenUntilFunded =>
      'Exact address available after payment';

  @override
  String get locationSearchEmptyTitle => 'No results';

  @override
  String get countryNameAlgeria => 'Algeria';

  @override
  String get countryNameFrance => 'France';

  @override
  String get countryNameSpain => 'Spain';

  @override
  String get countryNameGermany => 'Germany';

  @override
  String get countryNameUnitedKingdom => 'United Kingdom';

  @override
  String get countryNamePortugal => 'Portugal';

  @override
  String get countryNameTurkiye => 'Türkiye';

  @override
  String get countryNameUnitedArabEmirates => 'United Arab Emirates';

  @override
  String get countryNameChina => 'China';

  @override
  String get countryNameQatar => 'Qatar';

  @override
  String get countryNameSaudiArabia => 'Saudi Arabia';

  @override
  String get countryNameCanada => 'Canada';

  @override
  String get countryNameUnitedStates => 'United States';

  @override
  String get countryNameMorocco => 'Morocco';

  @override
  String get countryNameTunisia => 'Tunisia';

  @override
  String get countryNameBelgium => 'Belgium';

  @override
  String get countryNameNetherlands => 'Netherlands';

  @override
  String get countryNameItaly => 'Italy';

  @override
  String get countryNameSwitzerland => 'Switzerland';

  @override
  String get locationCountryQuestion => 'Which country?';

  @override
  String get locationChangeCountry => 'Change';

  @override
  String get locationCountriesUnavailable =>
      'No countries are available right now.';

  @override
  String get locationSelectCountryBody =>
      'Pick a country above, then search for the town, commune or airport.';

  @override
  String get locationSearchReadyTitle => 'Ready when you are';

  @override
  String get locationSearchHintAirports => 'Search airports';

  @override
  String get locationSearchStartAirports =>
      'Type an airport name or its three-letter code.';

  @override
  String get locationAirportsOnly =>
      'This leg flies, so only airports are offered.';

  @override
  String locationAirportsForCity(String city) {
    return 'Airports for $city';
  }

  @override
  String locationNoAirportsForCity(String city) {
    return 'No airport found for $city. Search for the nearest one.';
  }

  @override
  String get locationCurrentSelection => 'Currently selected';

  @override
  String locationSearchNoMatch(String query) {
    return 'Nothing here matches “$query”. Check the spelling, or try the nearest larger town.';
  }

  @override
  String locationSearchNoMatchAirports(String query) {
    return 'No airport here matches “$query”. Try the city name, or the three-letter code.';
  }

  @override
  String get timelineTitle => 'Progress';

  @override
  String get timelineDone => 'Done';

  @override
  String get a11yStatusPrefix => 'Status';

  @override
  String get a11yMoneyAmount => 'Amount';

  @override
  String get a11yRequiredField => 'Required';

  @override
  String get a11yCloseSheet => 'Close';

  @override
  String get a11yLoadingContent => 'Loading content';

  @override
  String get a11ySelected => 'Selected';

  @override
  String get a11yNotSelected => 'Not selected';

  @override
  String get a11yExpandSection => 'Expand';

  @override
  String get a11yCollapseSection => 'Collapse';

  @override
  String get disputeCategoryNotDelivered => 'Never arrived';

  @override
  String get disputeCategoryDamaged => 'Arrived damaged';

  @override
  String get disputeCategoryWrongItem => 'Wrong item';

  @override
  String get disputeCategoryLate => 'Arrived too late';

  @override
  String get disputeCategoryNotAsDescribed =>
      'The parcel isn\'t what was described';

  @override
  String get disputeCategoryNoShow => 'The other person didn\'t show up';

  @override
  String get disputeCategorySenderNoShow => 'The sender didn\'t show up';

  @override
  String get disputeCategoryPayment => 'Something is wrong with the money';

  @override
  String get disputeCategoryOther => 'Something else';

  @override
  String unitWeightKg(String value) {
    return '$value kg';
  }

  @override
  String unitDimensions(String length, String width, String height) {
    return '$length × $width × $height cm';
  }

  @override
  String unitCapacityKg(String value) {
    return '$value kg free';
  }

  @override
  String unitDurationH(int hours) {
    return '${hours}h';
  }

  @override
  String unitDurationHm(int hours, int minutes) {
    return '${hours}h ${minutes}m';
  }

  @override
  String unitDurationM(int minutes) {
    return '${minutes}m';
  }

  @override
  String distanceUnder(String max) {
    return 'Under $max km';
  }

  @override
  String distanceBetween(String min, String max) {
    return '$min–$max km';
  }

  @override
  String distanceOver(String min) {
    return 'Over $min km';
  }

  @override
  String get homeVerifyIdentityTitle => 'Verify your identity';

  @override
  String get homeVerifyIdentityBody =>
      'Travelers must be verified before a journey can go live.';

  @override
  String get homeAttentionOfferAwaiting =>
      'An offer is waiting for your answer';

  @override
  String journeyLegCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count legs',
      one: '1 leg',
    );
    return '$_temp0';
  }

  @override
  String journeyProofNeeded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tickets need checking',
      one: '1 ticket needs checking',
    );
    return '$_temp0';
  }

  @override
  String get onboardingGetStarted => 'Create an account';

  @override
  String onboardingPageOf(int current, int total) {
    return 'Page $current of $total';
  }

  @override
  String get authInvalidCredentials => 'Email or password is incorrect';

  @override
  String get authShowPassword => 'Show password';

  @override
  String get authHidePassword => 'Hide password';

  @override
  String get authPhone => 'Phone';

  @override
  String get authResetCodeSent =>
      'If that address has an account, we\'ve sent it a six-digit code.';

  @override
  String get authChallengeTitle => 'Check your email';

  @override
  String get authChallengeSignIn =>
      'If your email and password are correct, look for a six-digit code. If nothing arrives, go back and check your details.';

  @override
  String get authChallengeReset =>
      'If your reset details are correct, look for a second six-digit code. Enter the new code here.';

  @override
  String get authChallengeCode => 'New email code';

  @override
  String get authChallengeInvalid =>
      'That code is incorrect or has expired. Try again or request a new one.';

  @override
  String get authChallengeWait =>
      'You can request another code after one minute.';

  @override
  String get authResetCodeLabel => 'Six-digit code';

  @override
  String get authNewPassword => 'New password';

  @override
  String get authResetDone =>
      'Password changed. You were signed out everywhere. Sign in with the new password.';

  @override
  String get authSendCode => 'Send code';

  @override
  String get authResendCode => 'Send a new code';

  @override
  String get authVerifyDone => 'Email verified';

  @override
  String get authTermsHeadline => 'One last step';

  @override
  String get authTermsBody =>
      'To keep using Wassla, confirm you are 18 or older and accept our Terms.';

  @override
  String get authTermsAcceptPrefix => 'I am 18 or older and I accept the ';

  @override
  String get authTermsAcceptAnd => ' and the ';

  @override
  String get authTermsAcceptEnd => '.';

  @override
  String get authTermsAccept => 'Accept and continue';

  @override
  String get authTermsRequired => 'Tick the box to accept the Terms.';

  @override
  String get authVerifyNoCode =>
      'Nothing arrived? Check your spam folder, then ask for a new code. Only the code in the newest email works.';

  @override
  String get kycFileTooLarge =>
      'That image is too large. Each photo must be under 8 MB.';

  @override
  String get kycFileTypeNotAllowed => 'Only JPEG and PNG photos are accepted.';

  @override
  String get kycUploading => 'Sending your documents…';

  @override
  String get kycSubmitAction => 'Send my photos';

  @override
  String get kycSubmitted => 'Documents received. We\'ll review them shortly.';

  @override
  String get kycSelfieHelp =>
      'A clear photo of your face, taken now. We compare it with your document.';

  @override
  String get kycUnavailable =>
      'Verification is temporarily unavailable. Please try again shortly.';

  @override
  String get chatBlockedPayAction => 'Go to payment';

  @override
  String get paymentProviderNewCheckoutsDisabled =>
      'Not taking new payments right now';

  @override
  String get paymentProviderPickAnother => 'Try a different payment method.';

  @override
  String get paymentContinueAction => 'Continue payment';

  @override
  String get paymentWaitingTitle => 'Your payment is waiting';

  @override
  String get paymentWaitingBody =>
      'You started this payment but haven\'t finished it. Continue where you left off, or start over.';

  @override
  String get paymentOpenFailedTitle => 'We couldn\'t open the payment page';

  @override
  String get paymentOpenFailedBody =>
      'Your payment hasn\'t been confirmed. Try again, or start over with a new payment page.';

  @override
  String get paymentStartOver => 'Start over';

  @override
  String get paymentCopyLink => 'Copy payment link';

  @override
  String get paymentPayAnotherWay => 'Or pay another way';

  @override
  String get paymentCheckAgain => 'Check again';

  @override
  String get paymentNothingOutstandingTitle => 'Nothing left to pay';

  @override
  String get paymentNothingOutstandingBody => 'This has already been settled.';

  @override
  String get paymentOrderClosedTitle => 'This can\'t be paid now';

  @override
  String get paymentOrderClosedBody =>
      'This payment was closed or refunded, so no new checkout can be opened.';

  @override
  String get paymentProofRequiredTitle => 'Proof is now required';

  @override
  String get paymentProofRequiredBody =>
      'The proof needed for this parcel changed after you posted it. Cancel this unpaid parcel and post it again with the required proof.';

  @override
  String get requestReadyUntil => 'Available for pickup until';

  @override
  String get requestPickupToday => 'Today';

  @override
  String get requestPickupTomorrow => 'Tomorrow';

  @override
  String get requestPickupNext7 => 'Next 7 days';

  @override
  String get requestPickupChooseDates => 'Choose dates';

  @override
  String get requestReadyWindow => 'Pickup window';

  @override
  String get requestReadyWindowHelp =>
      'A traveler can pick up during this window and leave after it ends if they can deliver by your deadline.';

  @override
  String get requestDeadlineHelp =>
      'Choose the latest delivery time, at or after the end of the pickup window.';

  @override
  String get requestDeadlineSameDay => 'Same day';

  @override
  String get requestDeadlineNextDay => 'Next day';

  @override
  String get requestDeadlineThreeDays => 'In 3 days';

  @override
  String get requestDeadlineChoose => 'Pick a date';

  @override
  String get requestCategoryDocuments => 'Documents';

  @override
  String get requestCategorySmallBox => 'Box';

  @override
  String get requestCategoryElectronics => 'Electronics';

  @override
  String get requestCategoryClothing => 'Clothing';

  @override
  String get requestCategoryMedicine => 'Medicine';

  @override
  String get requestCategoryFood => 'Food';

  @override
  String get requestCategoryBeautyCare => 'Beauty & care';

  @override
  String get requestCategoryOther => 'Something else';

  @override
  String get requestReviewTitle => 'Is this right?';

  @override
  String get requestConfirmEmailFirst =>
      'Confirm your email before you post this parcel. You can do it now and carry on here.';

  @override
  String get requestDraftKept => 'We kept what you entered last time.';

  @override
  String get requestPostAction => 'Continue';

  @override
  String get requestDetailTitle => 'Your request';

  @override
  String get requestRouteNotRecorded => 'Route not recorded';

  @override
  String get requestMatchesSection => 'Asked';

  @override
  String get requestNotPublishedTitle => 'Not posted yet';

  @override
  String get requestAwaitingDepositNotice => 'Travelers see it once you pay.';

  @override
  String get requestFindTravelers => 'Find travelers';

  @override
  String get requestCancelAction => 'Cancel this parcel';

  @override
  String get requestCancelConfirmTitle => 'Cancel this request?';

  @override
  String get requestCancelConfirmBody =>
      'Travelers will stop seeing your parcel. You’ll get a full refund, including any paid Boost.';

  @override
  String get requestCancelled => 'Request cancelled';

  @override
  String get requestCancelNotCancellableBody =>
      'A traveler is already matched with this request, so it can\'t be cancelled here.';

  @override
  String get requestCancelViaDealBody =>
      'This request has become a delivery. Cancel it from the delivery instead.';

  @override
  String requestPhotoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos',
      one: '1 photo',
      zero: 'No photos',
    );
    return '$_temp0';
  }

  @override
  String get requestNotFragile => 'No';

  @override
  String get requestFragileYes => 'Handle with care';

  @override
  String get requestTargetedNotice =>
      'You addressed this request to one traveler. Nobody else can see it.';

  @override
  String get discoveryProposeBlocked =>
      'We can\'t work out which part of this journey fits your parcel. Refresh and try again.';

  @override
  String get discoveryViewOffer => 'View offer';

  @override
  String get discoveryDeclinedChooseAnother =>
      'This traveler declined this parcel. Choose another traveler.';

  @override
  String get discoveryOfferAlreadyPending =>
      'You already asked this traveler to carry this parcel.';

  @override
  String get discoveryLegRangeMoved =>
      'This traveler\'s route changed while you were looking. We\'ve refreshed it.';

  @override
  String discoveryIncompatibleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This traveler no longer fits your parcel, for $count reasons.',
      one: 'This traveler no longer fits your parcel, for 1 reason.',
    );
    return '$_temp0';
  }

  @override
  String get boostCompatibilityNote =>
      'Only travelers who can take your parcel see it. A Boost doesn’t change that.';

  @override
  String get moneyBaseReward => 'Base delivery reward';

  @override
  String get moneyBoostBonus => 'Boost bonus';

  @override
  String get validationReadyWindowOrder =>
      'The pickup window has to end after it starts';

  @override
  String validationWeightRange(String min, String max) {
    return 'Enter a weight between $min and $max kg';
  }

  @override
  String get dealStepAgreed => 'Terms agreed';

  @override
  String get dealStepPaid => 'Payment held';

  @override
  String get dealStepRecipient => 'Recipient added';

  @override
  String get dealStepPickedUp => 'Parcel collected';

  @override
  String get dealStepDelivered => 'Delivered';

  @override
  String get dealStepProtection => 'Protected payment';

  @override
  String get dealStepCompleted => 'Completed';

  @override
  String get dealOpenChat => 'Message';

  @override
  String get dealActionPay => 'Pay now';

  @override
  String get dealActionRecipient => 'Add recipient';

  @override
  String get dealActionPickup => 'Pickup';

  @override
  String get dealActionDelivery => 'Delivery';

  @override
  String get dealActionDispute => 'Open a dispute';

  @override
  String get dealActionCancel => 'Cancel this delivery';

  @override
  String get dealActionRate => 'Leave a rating';

  @override
  String dealFundingDeadline(String time) {
    return 'Pay before $time or the space is released';
  }

  @override
  String get dealTravelerAwaitingPayment =>
      'Waiting for the sender to pay the remaining balance.';

  @override
  String get dealTravelerPaymentFunded =>
      'The sender\'s payment is confirmed and protected.';

  @override
  String get ratingBlindNote =>
      'Neither of you sees the other\'s rating until you\'ve both left one, or the window closes.';

  @override
  String get ratingSubmittedTitle => 'Rating saved';

  @override
  String get ratingClosedTitle => 'Rating closed';

  @override
  String get ratingTheirsTitle => 'Their rating';

  @override
  String get ratingRevealedNote =>
      'You have both rated, so your ratings are now visible to each other.';

  @override
  String get pickupTitle => 'Pickup';

  @override
  String get deliverySafetyWaitingTitle => 'Waiting for the safety period';

  @override
  String get deliverySafetyWaitingSenderBody =>
      'Pickup is confirmed. Delivery confirmation becomes available after the safety period; then Wassla emails the delivery code to your recipient.';

  @override
  String get deliverySafetyWaitingTravelerBody =>
      'Pickup is confirmed. Continue to the recipient. After the safety period, let them check the parcel and ask for their code. Wassla never shows it to you.';

  @override
  String get pickupNotFundedBody =>
      'Payment for this delivery isn\'t confirmed yet. Try again once it is.';

  @override
  String get pickupNotReadyBody =>
      'This delivery isn\'t ready for pickup yet. Try again at pickup time.';

  @override
  String get pickupAlreadyConfirmedBody =>
      'Pickup is already confirmed on this delivery. The latest state is shown below.';

  @override
  String get recipientRequiredTravelerBody =>
      'Only the sender can fix this: they must add the recipient first.';

  @override
  String get codeRequiresNewCodeBody =>
      'This code can\'t be used again. Ask the sender to issue a new one, then try again.';

  @override
  String codeRateLimitedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Too many tries. Wait $count seconds and try again.',
      one: 'Too many tries. Wait a second and try again.',
    );
    return '$_temp0';
  }

  @override
  String get deliveryTitle => 'Delivery';

  @override
  String get deliverySenderExplainer =>
      'Your recipient checks the parcel, then gives this code to the traveler.';

  @override
  String get deliveryCodeSentToRecipientUnknown =>
      'We\'ve emailed the code to your recipient.';

  @override
  String get deliveryCodeBufferOpenBody =>
      'The delivery code is still locked. Wait for the safety period to end, then try again.';

  @override
  String get deliveryNotInCarriageBody =>
      'This delivery isn\'t in transit, so a new code can\'t be issued. Try again once the parcel has been collected.';

  @override
  String get deliveryAwaitingTitle => 'Not yet';

  @override
  String get deliveryAwaitingSenderBody =>
      'The delivery code appears here once the parcel has been picked up.';

  @override
  String get deliveryAwaitingTravelerBody =>
      'Confirm the pickup first. At delivery, let the recipient check the parcel, then enter their code.';

  @override
  String get protectionEndsInLabel => 'Ends in';

  @override
  String get payoutAmountLabel => 'Amount';

  @override
  String get payoutEligibleLabel => 'Expected';

  @override
  String get disputeViewAction => 'View the dispute';

  @override
  String get disputeOpened => 'Dispute opened';

  @override
  String get disputeExistingOpenedBody =>
      'You already have a dispute open on this delivery. We\'ve taken you to it.';

  @override
  String get disputeFreezesPayoutBody =>
      'We hear both sides, then decide. A refund isn’t guaranteed.';

  @override
  String get disputeNotAvailableTitle => 'You can\'t open a dispute yet';

  @override
  String get disputeNotAvailableBody =>
      'A dispute can be opened once the parcel has been picked up. Before that, cancel the delivery instead.';

  @override
  String get disputeAlreadyResolvedBody =>
      'There\'s already a resolved dispute on this delivery.';

  @override
  String get disputeDetailTitle => 'Dispute';

  @override
  String get disputeReasonLabel => 'What was reported';

  @override
  String get disputeOpenedByLabel => 'Opened by';

  @override
  String get disputeOpenedBySender => 'The sender';

  @override
  String get disputeOpenedByTraveler => 'The traveler';

  @override
  String get disputeOpenedAtLabel => 'Opened';

  @override
  String get disputeProtectionEndsLabel => 'Protection window ends';

  @override
  String get disputePayoutFrozenTitle => 'The money is on pause';

  @override
  String get disputePayoutFrozenTravelerTitle => 'Your payment is on pause';

  @override
  String get disputePayoutSettledBody =>
      'The payout had already gone out before this dispute was opened.';

  @override
  String get disputeOutcomeTravelerPaidSender =>
      'Wassla decided in the traveler\'s favour: the payout goes to the traveler.';

  @override
  String get disputeOutcomeTravelerPaidTraveler =>
      'Wassla decided in your favour: the payout goes to you.';

  @override
  String get disputeOutcomeRefundedSender =>
      'Wassla decided in your favour: a refund goes to you.';

  @override
  String get disputeOutcomeRefundedTraveler =>
      'Wassla decided in the sender\'s favour: a refund goes to the sender.';

  @override
  String get disputeOutcomeSplitSender =>
      'Wassla decided a split: part is refunded to you and part goes to the traveler.';

  @override
  String get disputeOutcomeSplitTraveler =>
      'Wassla decided a split: part goes to you and part is refunded to the sender.';

  @override
  String get disputeAmountsTitle => 'How the money was decided';

  @override
  String get disputeAmountsExplainer => 'These amounts are Wassla\'s decision.';

  @override
  String get disputeResolutionNoteLabel => 'Note from Wassla';

  @override
  String get disputeTimelineTitle => 'What\'s happened';

  @override
  String get disputeEventOpened => 'Dispute opened';

  @override
  String disputeEventStatusChanged(String status) {
    return 'Status changed to $status';
  }

  @override
  String get disputeEventEvidenceAdded => 'Evidence added';

  @override
  String get disputeEventResolved => 'Decision made';

  @override
  String get disputeEventClosed => 'Dispute closed';

  @override
  String get disputeEventPayoutFrozen => 'Payout put on hold';

  @override
  String get disputeEventNote => 'Note added';

  @override
  String get disputeEventOther => 'Update';

  @override
  String get disputeEvidenceNone => 'Nothing added yet';

  @override
  String get disputeEvidenceView => 'View';

  @override
  String get disputeEvidenceOpenFailed => 'We couldn\'t open that. Try again.';

  @override
  String get disputeEvidenceKindText => 'Note';

  @override
  String get disputeEvidenceKindPhoto => 'Photo';

  @override
  String get disputeEvidenceKindVideo => 'Video';

  @override
  String disputeEvidenceCount(int count, int max) {
    return '$count of $max added';
  }

  @override
  String get disputeEvidenceNoteHint => 'What you want us to know';

  @override
  String get disputeEvidenceAdded => 'Evidence added';

  @override
  String get disputeEvidenceClosedBody =>
      'This dispute is closed, so nothing more can be added.';

  @override
  String get disputeEvidenceTypeMismatchBody =>
      'That file doesn\'t match the type you chose.';

  @override
  String get disputeEvidenceContentMismatchBody =>
      'That file isn\'t what it claims to be. Try a different one.';

  @override
  String get disputeEvidenceTextRequiredBody =>
      'Write something before adding a note.';

  @override
  String get disputeEvidenceFileRequiredBody => 'Choose a file first.';

  @override
  String get benefitsChapterOneTitle => 'Send it with someone already going';

  @override
  String get benefitsChapterOneBody =>
      'A verified traveler carries your parcel in their luggage.';

  @override
  String get benefitsChapterTwoTitle => 'Earn on trips you already make';

  @override
  String get benefitsChapterTwoBody =>
      'Fill the kilos you don’t use. You choose what you carry.';

  @override
  String get benefitsChapterThreeTitle => 'Protected from hand to hand';

  @override
  String get benefitsChapterThreeBody =>
      'Your payment is held until 48 hours after delivery. The recipient checks the parcel and gives a code before handover.';

  @override
  String get authSignInHeadline => 'Welcome back';

  @override
  String get authSignInSubhead => 'Sign in to follow your deliveries.';

  @override
  String get authSignUpHeadline => 'Nice to meet you';

  @override
  String get authForgotHeadline => 'Let’s get you back in';

  @override
  String stateRateLimitedWait(int seconds) {
    return 'Wait about $seconds seconds before trying again.';
  }

  @override
  String get authForgotSubhead =>
      'Tell us the address on your account and we\'ll send a six-digit code to it.';

  @override
  String get requestItemPhoto => 'Photo of the item';

  @override
  String get requestItemPhotoHelp =>
      'Add a clear photo of what you\'re sending. Travelers decide from this.';

  @override
  String get requestItemPhotoHelpDocuments =>
      'A photo of the closed envelope or folder is enough. Travelers decide from this.';

  @override
  String get requestItemPhotoChoose => 'Choose a photo';

  @override
  String get requestItemPhotoFromGallery => 'From gallery';

  @override
  String get requestItemPhotoTakePhoto => 'Take a photo';

  @override
  String get requestItemPhotoReplace => 'Retake';

  @override
  String get requestItemPhotoRemove => 'Remove photo';

  @override
  String get requestItemPhotoUploading => 'Uploading your photo…';

  @override
  String get requestItemPhotoReady => 'Photo added';

  @override
  String get requestItemPhotoRequired => 'A photo of the item is required.';

  @override
  String get requestItemPhotoTooLarge =>
      'That image is too large. Choose one under 10 MB.';

  @override
  String get requestItemPhotoTypeNotAllowed =>
      'That file type isn\'t accepted. Use a JPEG, PNG or WebP image.';

  @override
  String get requestItemPhotoUploadFailed =>
      'The photo didn\'t upload. It\'s still selected — try again.';

  @override
  String get photoLoadFailed => 'Couldn’t load the photo';

  @override
  String get requestItemPhotoStorageUnavailable =>
      'Photo storage is unavailable right now. Try again in a moment.';

  @override
  String get requestItemPhotoPrivacy =>
      'Only travelers who can see this request can see the photo.';

  @override
  String get fieldOptional => 'Optional';

  @override
  String get requestSizeRequired => 'Choose a size';

  @override
  String get requestDimensionsPartialFix =>
      'Enter length, width and height together, or clear all three.';

  @override
  String get formFixBeforeContinuing =>
      'Fix the highlighted field before continuing.';

  @override
  String formFixCountBeforeContinuing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Fix $count fields before continuing.',
      one: 'Fix 1 field before continuing.',
    );
    return '$_temp0';
  }

  @override
  String get formServerRefusedOnStep =>
      'The server refused this request. The problem is on this step, marked below.';

  @override
  String get pushPermissionHeading => 'On this phone';

  @override
  String get pushPermissionBody =>
      'Get timely updates about offers, payments, delivery, messages and verification. Wassla asks once, when you first open the app, and you can enable notifications here at any time.';

  @override
  String get pushPermissionEnabled => 'Notifications are enabled.';

  @override
  String get pushPermissionEnabledGuest =>
      'Notifications are allowed on this phone. Sign in and Wassla will start sending them here.';

  @override
  String get pushGuestSignInNote =>
      'Sign in to receive notifications for your account and to choose which kinds you get.';

  @override
  String get pushPermissionDeniedRequestable =>
      'Notifications are still off. Choose Enable notifications to ask Android again. Your in-app inbox keeps working either way.';

  @override
  String get pushPermissionDeniedRequestableGuest =>
      'Notifications are still off. Choose Enable notifications to ask Android again.';

  @override
  String get pushPermissionDenied =>
      'Notifications are off at system level. You can enable them in Settings.';

  @override
  String get pushPermissionUnavailable =>
      'Push is not configured in this build. In-app notifications still work.';

  @override
  String get pushPermissionInitializationFailed =>
      'Push could not start on this phone. Your in-app notifications still work; reopen Wassla to try again.';

  @override
  String get pushPermissionUnavailableGuest =>
      'Push is not configured in this build.';

  @override
  String get pushPermissionInitializationFailedGuest =>
      'Push could not start on this phone. Reopen Wassla to try again.';

  @override
  String get pushEnableAction => 'Enable notifications';

  @override
  String get pushOpenSettingsAction => 'Open notification settings';

  @override
  String get pushRegistrationPending =>
      'System notification permission is on. Wassla is finishing notification setup for this phone.';

  @override
  String get pushRegistrationFailed =>
      'System notification permission is on, but Wassla could not finish registering this phone. Check your connection and try again.';

  @override
  String get pushRetryRegistrationAction => 'Retry notification setup';

  @override
  String get pushPreferencesHeading => 'Notification types';

  @override
  String get pushPreferencesBody =>
      'These choices control messages and marketplace activity. They do not change this phone\'s system permission, and essential delivery and account updates stay available.';

  @override
  String get pushEssentialTitle => 'Essential updates';

  @override
  String get pushEssentialBody =>
      'Payment, delivery, dispute, verification and account-security updates stay on.';

  @override
  String get pushMessagesTitle => 'Messages';

  @override
  String get pushMessagesBody => 'New chat activity.';

  @override
  String get pushMarketplaceTitle => 'Marketplace activity';

  @override
  String get pushMarketplaceBody => 'Offers, matches, journeys and requests.';

  @override
  String get payoutMethodsTitle => 'How you get paid';

  @override
  String get profilePayoutMethods => 'Payout methods';

  @override
  String get payoutPreferenceTitle => 'What senders can pay you in';

  @override
  String get payoutPreferenceEurOnly => 'Euros';

  @override
  String get payoutPreferenceDzdOnly => 'Dinars';

  @override
  String get payoutPreferenceBoth => 'Both';

  @override
  String get payoutPreferenceBothExplainer =>
      'Paid by card in euros, you get euros. Paid in dinars, you get dinars.';

  @override
  String get payoutPreferenceScopeNote => 'For your next deliveries.';

  @override
  String get payoutEurNotConfiguredBody =>
      'Connect your bank account with Stripe. Your earnings are in euros; a UK, US or Canadian bank receives them in its own currency, converted by Stripe.';

  @override
  String get payoutEurSetupRequiredBody =>
      'Complete your account setup with Stripe to enable EUR payouts.';

  @override
  String get payoutEurPendingVerificationBody =>
      'Stripe is verifying your account details. You\'ll be notified once approved.';

  @override
  String get payoutEurReadyBody =>
      'Your EUR account is verified and ready to receive payouts.';

  @override
  String get payoutEurNeedsAttentionBody =>
      'Your Stripe account requires attention before payouts can proceed.';

  @override
  String get payoutActionSetupEur => 'Set up my euro account';

  @override
  String get payoutActionResumeEur => 'Resume setup';

  @override
  String get payoutActionManageEur => 'Manage with Stripe';

  @override
  String get payoutActionRefresh => 'Refresh status';

  @override
  String get payoutEurManualTitle => 'Your bank account';

  @override
  String get payoutEurManualSubtitle => 'We send you euros by transfer.';

  @override
  String get payoutEurManualNotConfiguredBody =>
      'Add your bank details and bank document to receive EUR payouts by bank transfer.';

  @override
  String get payoutEurManualSetupRequiredBody =>
      'Submit your bank details and bank document to enable EUR payouts.';

  @override
  String get payoutEurManualPendingReviewBody =>
      'Your bank details and bank document are being reviewed by our team.';

  @override
  String get payoutEurManualReadyBody =>
      'Your bank account is verified and ready for EUR payouts.';

  @override
  String get payoutEurManualNeedsAttentionBody =>
      'Your bank details require attention before payouts can proceed.';

  @override
  String get payoutEurManualCorrectionBody =>
      'Your bank details need a correction. Submit them again with a clear bank document.';

  @override
  String get payoutEurManualRejectedBody =>
      'This bank account was not accepted for payouts. Submit a different account in your own name.';

  @override
  String get payoutEurManualInactiveBody =>
      'Manual EUR payouts are currently inactive for your account.';

  @override
  String get payoutActionSetupEurManual => 'Set up EUR bank transfer';

  @override
  String get payoutActionReplaceEurManual => 'Update bank details';

  @override
  String get payoutEurBankCountryLabel => 'Bank country';

  @override
  String get payoutEurBankCountrySub => 'Country of your bank';

  @override
  String get payoutEurManualIbanLabel => 'IBAN or account number';

  @override
  String get payoutEurManualIbanHint =>
      'IBAN, or 6 to 34 letters and digits where the country has no IBAN';

  @override
  String get payoutEurManualBicLabel => 'SWIFT/BIC';

  @override
  String get payoutEurManualBankShortLabel => 'Bank';

  @override
  String get payoutEurManualDocumentLabel => 'Bank account document';

  @override
  String get payoutEurManualDocumentTitle => 'Bank statement';

  @override
  String get payoutEurManualDocumentSub =>
      'Photo or PDF with your name and IBAN, up to 8 MB';

  @override
  String get payoutEurManualDocumentReplace => 'Replace document';

  @override
  String get payoutEurManualPickPdf => 'Choose a PDF';

  @override
  String get payoutEurManualPdfSelected => 'PDF selected';

  @override
  String get payoutEurManualPdfInvalid => 'Choose a valid PDF document.';

  @override
  String get payoutEurManualPdfTooLarge => 'Choose a PDF no larger than 8 MB.';

  @override
  String get payoutEurManualPdfFailed => 'Couldn\'t open the file. Try again.';

  @override
  String get payoutEurManualHint =>
      'We check it before your first payout. Wassla pays the transfer; your bank may take a small fee. Applies to future payouts only.';

  @override
  String get payoutEurManualSubmitAction => 'Send for checking';

  @override
  String get payoutEurManualSubmitSuccess =>
      'Bank details submitted for review.';

  @override
  String get payoutEurManualRevisionChanged =>
      'Your saved EUR payout information changed. Review this form before submitting it again.';

  @override
  String get payoutEurManualLastFourLabel => 'Account';

  @override
  String get payoutLegalCountryManualHint =>
      'Countries without Stripe payouts use manual bank transfer in euros.';

  @override
  String get validationEurManualAccount =>
      'Enter a valid IBAN or an account number of 6 to 34 letters and digits.';

  @override
  String get validationEurManualBic => 'Enter an 8 or 11 character SWIFT/BIC.';

  @override
  String get payoutDzdTitle => 'DZD payouts (CCP / BaridiMob)';

  @override
  String get payoutDzdNotConfiguredBody =>
      'Add your CCP account and crossed cheque to receive payouts in Algeria.';

  @override
  String get payoutDzdSetupRequiredBody =>
      'Submit your CCP information and crossed cheque to proceed.';

  @override
  String get payoutDzdPendingReviewBody =>
      'Your CCP details and crossed cheque are being reviewed by our team.';

  @override
  String get payoutDzdReadyBody =>
      'Your CCP account is verified and ready for DZD payouts.';

  @override
  String get payoutDzdNeedsAttentionBody =>
      'Your payout profile requires verification or an update.';

  @override
  String get payoutDzdRejectedBody =>
      'This CCP account was not accepted for payouts. Submit a different account in your own name.';

  @override
  String get payoutDzdCorrectionBody =>
      'Your payout details need a correction. Submit them again with a clear photo of the whole crossed cheque.';

  @override
  String get payoutDzdInactiveBody =>
      'DZD payouts are currently inactive for your account.';

  @override
  String get payoutActionSetupDzd => 'Add my CCP account';

  @override
  String get payoutActionReplaceDzd => 'Update payout information';

  @override
  String get payoutDzdCcpLabel => 'CCP account';

  @override
  String get payoutDzdRipLabel => 'RIP';

  @override
  String get dzdFormTitle => 'Your CCP account';

  @override
  String get dzdFormSubtitle => 'We check it once, then pay you there.';

  @override
  String get dzdFirstNameLabel => 'First name';

  @override
  String get dzdLastNameLabel => 'Last name';

  @override
  String get dzdCcpNumberLabel => 'CCP account number';

  @override
  String get dzdCcpNumberHint => '1 to 10 digits';

  @override
  String get dzdCcpKeyShortLabel => 'Key';

  @override
  String get dzdCcpKeyHint => '2 digits';

  @override
  String get dzdRipFieldLabel => 'RIP, 20 digits';

  @override
  String get dzdRipHint => '20 digits';

  @override
  String get dzdChequeProofLabel => 'Photo of the full crossed cheque';

  @override
  String get dzdChequeProofHelper =>
      'Upload a clear photo of the full crossed cheque.';

  @override
  String get dzdChequeReplacePhoto => 'Replace photo';

  @override
  String get dzdPrivacyHint => 'Only our staff see these details.';

  @override
  String get dzdSeparateChoiceHint =>
      'You choose separately whether to accept dinars for future payments.';

  @override
  String get dzdSubmitAction => 'Send for checking';

  @override
  String get dzdSubmitSuccess => 'Cheque submitted for review.';

  @override
  String get payoutReasonSetupRequired => 'Payout setup required';

  @override
  String get payoutReasonUnderReview => 'Profile under review';

  @override
  String get payoutReasonNeedsAttention => 'Profile needs attention';

  @override
  String get payoutReasonOnHold => 'Payout on hold';

  @override
  String get payoutReasonDisputeActive => 'Dispute open on this delivery';

  @override
  String get payoutReasonFailed => 'Payout attempt failed';

  @override
  String get payoutReasonReturned => 'Bank payout was returned';

  @override
  String get payoutReasonCountryUnsupported =>
      'Country not supported for Stripe EUR payouts';

  @override
  String payoutRateLabel(String rate) {
    return 'Frozen rate: $rate';
  }

  @override
  String get payoutDetailTitle => 'Payout detail';

  @override
  String get payoutDetailPaidLabel => 'Paid to you';

  @override
  String payoutDetailFromSender(String name) {
    return 'From $name';
  }

  @override
  String get payoutToBank => 'To your bank account';

  @override
  String get payoutToCcp => 'To your CCP account';

  @override
  String get payoutByStripe => 'By Stripe';

  @override
  String get payoutByWassla => 'By Wassla';

  @override
  String get payoutPaymentNumberHelp =>
      'Payment number, if you ask us about it';

  @override
  String get payoutRailLabel => 'Payout rail';

  @override
  String get payoutRailStripeEur => 'Stripe EUR';

  @override
  String get payoutRailManualDzd => 'CCP Transfer (DZD)';

  @override
  String get payoutRailManualEur => 'Manual bank transfer (EUR)';

  @override
  String get payoutRailUnavailable => 'Unavailable';

  @override
  String get payoutReferenceLabel => 'Payout reference';

  @override
  String get payoutDeliveryLabel => 'Associated delivery';

  @override
  String get payoutEligibleAtLabel => 'Eligible at';

  @override
  String get payoutSentAtLabel => 'Sent at';

  @override
  String get payoutPaidAtLabel => 'Paid at';

  @override
  String get payoutProtectionEndsAtLabel => 'Protection ends at';

  @override
  String get payoutViewAction => 'View payout';

  @override
  String get payoutViewHistoryAction => 'See past payments';

  @override
  String get payoutOpenStripeError =>
      'Could not open Stripe setup link. Please try again.';

  @override
  String get payoutStatusAwaitingDelivery => 'Awaiting delivery';

  @override
  String get payoutStatusProtectionActive => 'Protection period';

  @override
  String get payoutStatusReleasePending => 'Awaiting release';

  @override
  String get payoutStatusReady => 'Payout ready';

  @override
  String get payoutStatusSent => 'Payout sent';

  @override
  String get payoutStatusNeedsAttention => 'Needs attention';

  @override
  String get payoutFloorScheduledArrivalLabel =>
      'Scheduled arrival for this delivery';

  @override
  String get payoutFloorExplanation =>
      'Arriving early does not make the payout available earlier than the protected payout date for this delivery.';

  @override
  String get payoutFloorEligibleFromLabel => 'Payout eligible from';

  @override
  String get routeTitle => 'Route';

  @override
  String get routeUnavailableFunded =>
      'The travel route was not recorded for this delivery.';

  @override
  String get routeUnavailableBeforeFunding =>
      'The travel route appears here once the delivery is funded.';

  @override
  String get routeFlightMode => 'Flight';

  @override
  String get routeDriveMode => 'Drive';

  @override
  String get routeBasisSnapshot => 'Frozen at booking';

  @override
  String get routeBasisLive => 'Live journey';

  @override
  String get boostSectionTitle => 'Boost this request';

  @override
  String get boostPreset5 => '€5';

  @override
  String get boostPreset10 => '€10';

  @override
  String get boostPresetCustom => 'Other';

  @override
  String get boostCustomAmountLabel => 'Total Boost';

  @override
  String boostCurrentActive(String amount) {
    return 'Your Boost now: $amount';
  }

  @override
  String get boostAddAction => 'Add a Boost';

  @override
  String get boostReview => 'See the price';

  @override
  String get boostHigherRequired =>
      'Enter a total higher than the Boost you paid.';

  @override
  String boostAmountBelowMinimum(String amount) {
    return 'Enter at least $amount';
  }

  @override
  String get boostChangeQuote => 'Change the Boost';

  @override
  String get boostRefresh =>
      'Check your Boost and payment again before continuing.';

  @override
  String get situationBalancePaymentNeeded => 'Balance due';

  @override
  String get boostHistoryTitle => 'Boost details';

  @override
  String get boostNotEditable =>
      'You can’t add or raise a Boost on this parcel right now.';

  @override
  String get guestPaymentTitle => 'Someone else pays';

  @override
  String get guestPaymentSubtitle => 'They need no account.';

  @override
  String get guestHeroLabel => 'They pay';

  @override
  String guestWorksUntil(String date) {
    return 'The link works until $date.';
  }

  @override
  String get guestTrustHint => 'Only send it to someone you trust';

  @override
  String get guestNewLinkRow => 'Make a new link';

  @override
  String get guestNewLinkRowHint => 'The old one stops working';

  @override
  String get guestNewLinkConfirmTitle => 'Make a new payment link?';

  @override
  String get guestNewLinkConfirmBody =>
      'The current link stops working as soon as the new one is ready.';

  @override
  String get guestCreateAction => 'Create payment link';

  @override
  String get guestShareAction => 'Share the link';

  @override
  String get guestCopyAction => 'Copy link';

  @override
  String get guestCopiedAction => 'Copied';

  @override
  String get guestLinkCopied => 'Link copied';

  @override
  String get guestShareSubject => 'Wassla payment request';

  @override
  String guestShareMessage(String amount, String link) {
    return 'Could you pay $amount for my Wassla delivery? Here is the secure link: $link';
  }

  @override
  String get guestLinkLabel => 'Payment link';

  @override
  String get guestStatusPaying => 'Someone is paying now';

  @override
  String get guestStatusPayingBody =>
      'This updates by itself as soon as their payment goes through.';

  @override
  String get guestStatusExpired => 'This payment link has expired';

  @override
  String get guestStatusRevoked => 'This payment link is no longer active';

  @override
  String get guestStatusNewLinkBody =>
      'Create a new link if someone else should still pay.';

  @override
  String get guestStatusHidden => 'Your earlier link still works';

  @override
  String get guestStatusHiddenBody =>
      'For security it can’t be shown again. Create a new link to share — the earlier one will then stop working.';

  @override
  String get guestStatusClosed => 'This payment can no longer be made by link.';

  @override
  String get guestCreateNewAction => 'Create a new payment link';

  @override
  String get guestMoreActions => 'More options';

  @override
  String get guestRevokeAction => 'Turn the link off';

  @override
  String get guestRevokeConfirmTitle => 'Revoke this payment link?';

  @override
  String get guestRevokeConfirmBody =>
      'Anyone who has it won’t be able to pay with it. You can create a new link afterwards.';

  @override
  String get guestRevokeKeep => 'Keep link';

  @override
  String get guestRevokedDone => 'Link revoked';

  @override
  String get guestPaidTitle => 'Payment received';

  @override
  String guestPaidBody(String amount) {
    return '$amount has been paid.';
  }

  @override
  String get guestPaidBodyPlain => 'The payment has been received.';

  @override
  String get guestErrorLoad =>
      'We couldn’t load your payment link. Check your connection and try again.';

  @override
  String get guestErrorBusy =>
      'Someone is paying with your current link right now. Try again once they’ve finished.';

  @override
  String get guestErrorRevokeBusy =>
      'Someone is paying with this link right now, so it can’t be revoked.';

  @override
  String get guestErrorRevoke => 'We couldn’t revoke the link. Try again.';

  @override
  String get guestErrorShare =>
      'Sharing isn’t available right now. Copy the link instead.';

  @override
  String get guestPurposeDeposit => 'Payment for your request';

  @override
  String get guestPurposeRemaining => 'Remaining delivery payment';

  @override
  String get guestPurposeDelivery => 'Delivery payment';

  @override
  String get guestPurposeBoost => 'Boost payment';

  @override
  String get guestPurposeOther => 'Wassla payment';

  @override
  String get guestPayingNowTitle => 'Someone else is paying this now';

  @override
  String get guestPayingNowBody =>
      'They opened your payment link. This updates as soon as their payment goes through.';

  @override
  String get paymentInProgressTitle => 'A payment is already under way';

  @override
  String get paymentInProgressBody =>
      'Someone, perhaps you, is already paying this. Try again in a few minutes.';

  @override
  String get paymentUnderReviewTitle => 'A payment is being checked';

  @override
  String get paymentUnderReviewBody =>
      'A payment for this order is being checked. Please don’t pay again. Check again for an update.';

  @override
  String get paymentStatusRefreshFailed =>
      'We couldn’t refresh the payment status. You’re seeing the last confirmed status.';

  @override
  String get guestPayPurposeDeposit => 'For a Wassla delivery';

  @override
  String get guestPayPurposeDelivery => 'For a Wassla delivery';

  @override
  String get guestPayPurposeBoost => 'Extra reward for a delivery';

  @override
  String get guestPayHandoff =>
      'You finish on a secure card page. Wassla never sees your card.';

  @override
  String get paymentSuccessAmountPaid => 'Amount paid';

  @override
  String get paymentSuccessViewRequestAction => 'View request';

  @override
  String get paymentSuccessViewDeliveryAction => 'View delivery';

  @override
  String get boostBreakdownTitle => 'Paid Boost';

  @override
  String get boostYourCostLabel => 'Paid for the Boost';

  @override
  String get boostAddsOnTop =>
      'You only pay for the increase. Extending your deadline keeps your paid Boost at no extra charge.';

  @override
  String boostAmountAboveMaximum(String amount) {
    return 'The most you can add is $amount';
  }

  @override
  String get boostHistoryReasonSenderSet => 'You added a Boost';

  @override
  String get boostHistoryReasonSenderIncreased => 'You raised the Boost';

  @override
  String get boostLateRefundPending =>
      'This payment arrived too late to boost your parcel. Your refund has started.';

  @override
  String get boostLateRefunded =>
      'This payment arrived too late to boost your parcel and has been refunded.';

  @override
  String get boostHistoryReasonFrozen =>
      'Locked in when the delivery was agreed';

  @override
  String get boostHistoryReasonConsumed => 'Included in the delivery payment';

  @override
  String get boostHistoryReasonReleased =>
      'Released when the match fell through';

  @override
  String get boostHistoryReasonRequestClosed => 'Ended with the request';

  @override
  String get boostHistoryReasonOther => 'Boost updated';

  @override
  String get guestPaymentLinkFailed =>
      'We couldn\'t create a payment link. Try again.';

  @override
  String get findTravelersIneligibleUnknown =>
      'This request can\'t be matched right now.';

  @override
  String get findTravelersPayDeposit => 'Pay to publish';

  @override
  String get findTravelersTrustTitle => 'Checks Wassla has done';

  @override
  String get tripWhatPeopleSay => 'What people say';

  @override
  String get journeyPostNew => 'Post a trip';

  @override
  String offerBoostLine(String amount) {
    return '$amount is Boost';
  }

  @override
  String offerBoostIncludedTraveler(String amount) {
    return 'Includes a Boost bonus of $amount. The total is locked in when you accept.';
  }

  @override
  String get offerBoostIncludedSender =>
      'Includes your paid Boost. Paying for an increase updates this request.';

  @override
  String get moneyTotalExcludingBoost => 'Total before any Boost';

  @override
  String get staleOfferEconomicsChanged =>
      'The amounts on this offer changed. Check the new figures before accepting.';

  @override
  String get offerEconomicsUpdated =>
      'Offer updated. These are the latest amounts.';

  @override
  String get payResultAlreadyCompleteTitle =>
      'This payment is already complete';

  @override
  String get payResultCheckingTitle => 'Checking your payment';

  @override
  String get payResultCheckingBody =>
      'If you finished paying, it will show here in a moment. You don\'t need to pay again.';

  @override
  String get payResultStillCheckingTitle =>
      'We\'re still confirming your payment';

  @override
  String get payResultStillCheckingBody =>
      'This is taking longer than usual. If the payment went through, it will appear here, and you won\'t be charged twice.';

  @override
  String get payResultBackToPayment => 'Back to payment';

  @override
  String get payResultCancelledTitle => 'Payment cancelled';

  @override
  String get payResultCancelledBody =>
      'No completed payment was recorded. You can try again when you\'re ready.';

  @override
  String payResultSomeoneElsePaid(String amount) {
    return 'Someone else paid $amount for this payment.';
  }

  @override
  String get payResultRequestPublished => 'Your request is now published';

  @override
  String get payResultPaidInFull => 'Paid in full';

  @override
  String get payResultPaidNow => 'Paid now';

  @override
  String get payResultDeliveryTotal => 'Delivery total';

  @override
  String get payResultRemaining => 'Remaining';

  @override
  String payResultRemainingNote(String amount) {
    return 'Pay the remaining $amount to confirm the delivery. The traveler can\'t collect the parcel until it\'s paid.';
  }

  @override
  String get payResultDealNext =>
      'Funds are held pending delivery. Follow the delivery steps to continue.';

  @override
  String get payResultNextTitle => 'What happens next';

  @override
  String get payResultBackHome => 'Back to Home';

  @override
  String payResultPayRemaining(String amount) {
    return 'Pay remaining $amount';
  }

  @override
  String a11yPaymentResultAmount(String label, String amount, String purpose) {
    return '$label: $amount. $purpose';
  }

  @override
  String get guestPayHandoffTitle => 'Finish on the payment page';

  @override
  String get guestPayHandoffBody =>
      'Complete the payment on our payment provider\'s secure page. That page will show you the result, and the person who asked you will see it in Wassla.';

  @override
  String get alertsTitle => 'Alerts';

  @override
  String get alertsIntro => 'At most one message per trip every few hours.';

  @override
  String get alertsEmptyTitle => 'No route alerts yet';

  @override
  String get alertsEmptyBody =>
      'Get a notification when a trip or a parcel appears on a route you care about.';

  @override
  String get alertAdd => 'Add alert';

  @override
  String get alertAddTitle => 'New route alert';

  @override
  String get alertAddSubtitle =>
      'Get an alert for new listings between these cities, on any date.';

  @override
  String get alertCreate => 'Create alert';

  @override
  String get alertPickCity => 'Choose a city';

  @override
  String get alertWatchLabel => 'Watch for';

  @override
  String get alertWatchesTrips => 'New trips';

  @override
  String get alertWatchesRequests => 'New parcels';

  @override
  String alertFollowing(String name) {
    return 'Following $name';
  }

  @override
  String alertRemoveA11y(String route) {
    return 'Remove alert for $route';
  }

  @override
  String get alertRemoved => 'Alert removed';

  @override
  String get alertSaved => 'Route alert saved';

  @override
  String get alertSwitchLabel => 'Alert me about this route';

  @override
  String get alertTurnedOn => 'Alert turned on';

  @override
  String get alertTurnedOff => 'Alert turned off';

  @override
  String get alertLimitReached =>
      'You have reached the maximum number of active alerts. Remove one to add another.';

  @override
  String get alertSameCity => 'Choose two different cities.';

  @override
  String get alertSelf => 'You can\'t follow yourself.';

  @override
  String get setupUsualRoutesTitle => 'Where do you usually travel?';

  @override
  String get setupUsualRoutesBody =>
      'Add the routes you take often to your public profile.';

  @override
  String get setupAddRoutes => 'Edit profile';

  @override
  String get setupTripsTitle => 'Watch this route?';

  @override
  String get setupTripsBody =>
      'Get an alert when someone posts a new trip between these cities, on any date.';

  @override
  String get setupRequestsTitle => 'Watch this route?';

  @override
  String get setupRequestsBody =>
      'Get an alert for new parcels between these cities, on any date.';

  @override
  String get setupReviewAlert => 'Set up an alert';

  @override
  String get setupTravelerTitle => 'Planning to carry parcels?';

  @override
  String get setupTravelerBody =>
      'Verify your identity before publishing a trip.';

  @override
  String get setupVerifyIdentity => 'Verify my identity';

  @override
  String get updateOfferTitle => 'A new version is ready';

  @override
  String get updateOfferBody => 'Update Wassla to get the latest improvements.';

  @override
  String get updateAction => 'Update';

  @override
  String get updateRequiredTitle => 'Update Wassla to continue';

  @override
  String get updateRequiredBody =>
      'This version no longer works. Your account, parcels and trips are waiting in the new one.';

  @override
  String get updateOpenFailed =>
      'Google Play did not open. Open it yourself and search for Wassla.';

  @override
  String get browseTripsTitle => 'Travelers leaving soon';

  @override
  String get browseRequestsTitle => 'Parcels to carry';

  @override
  String get browseTripsEmptyTitle => 'No trips right now';

  @override
  String get browseTripsEmptyBody =>
      'Trips appear here as soon as travelers publish them.';

  @override
  String get browseTripsEmptyAction => 'Send a parcel';

  @override
  String get browseRequestsEmptyTitle => 'No parcels to carry right now';

  @override
  String get browseRequestsEmptyBody =>
      'Parcels appear here as soon as senders post them.';

  @override
  String get browseRequestsEmptyAction => 'Post a trip';

  @override
  String get browseNoMatchTitle => 'No results';

  @override
  String get browseNoMatchBody =>
      'Nothing matches these filters. Try other cities or another date.';

  @override
  String get browseClearFilters => 'Clear filters';

  @override
  String browseClearFilter(String label) {
    return 'Clear $label';
  }

  @override
  String get browseFilterFrom => 'From';

  @override
  String get browseFilterTo => 'To';

  @override
  String get browseFilterDate => 'From date';

  @override
  String get browseFilterPickupDate => 'Pickup on or after';

  @override
  String get corridorAll => 'All routes';

  @override
  String corridorA11y(String from, String to) {
    return 'From $from to $to';
  }

  @override
  String get discoveryListingsOffTitle => 'Not available right now';

  @override
  String get discoveryListingsOff =>
      'Browsing trips and parcels is paused for now. Please check back later.';

  @override
  String get discoveryProfilesOffTitle => 'Not available right now';

  @override
  String get discoveryProfilesOff =>
      'Public profiles are paused for now. Please check back later.';

  @override
  String get discoveryProfileGone => 'This profile is no longer available.';

  @override
  String get discoveryShowingEarlier => 'Showing what we loaded earlier';

  @override
  String get requestCarryAction => 'I can carry this';

  @override
  String get carryExplain =>
      'We\'ll let the sender know you can carry it, and they decide. Nothing is reserved yet.';

  @override
  String get carryChooseTrip => 'Which trip?';

  @override
  String get carryChooseTripHint => 'Pick the journey you would carry this on.';

  @override
  String get carryPublishTrip => 'Post a trip to carry this';

  @override
  String get carrySentTitle => 'Sender notified';

  @override
  String get carryAlreadySentTitle => 'Already sent';

  @override
  String get carrySentBody =>
      'We let the sender know. They can ask you to carry it.';

  @override
  String get carrySentPartialBody =>
      'We let the sender know. They can change their parcel to fit your trip, then ask you to carry it.';

  @override
  String partialPickupMoves(String city, int km) {
    return 'This trip leaves from $city, $km km from your pickup city.';
  }

  @override
  String partialDeliveryMoves(String city, int km) {
    return 'This trip arrives in $city, $km km from your delivery city.';
  }

  @override
  String get partialPickupCityDiffers =>
      'The trip doesn\'t leave from the parcel\'s pickup city';

  @override
  String get partialDeliveryCityDiffers =>
      'The trip doesn\'t arrive in the parcel\'s delivery city';

  @override
  String get partialPickupDates => 'Pickup dates would need to change';

  @override
  String get partialDeadline => 'Arrives after the delivery deadline';

  @override
  String get partialLabelNearbyPickupAndDelivery =>
      'Other pickup and delivery cities';

  @override
  String get partialLabelNearbyDelivery => 'Other delivery city';

  @override
  String get partialLabelNearbyPickup => 'Other pickup city';

  @override
  String get partialLabelDates => 'Different dates';

  @override
  String get carryIncompatible => 'This parcel doesn\'t fit that trip:';

  @override
  String get carryDailyCap =>
      'You have reached today\'s limit for \"I can carry this\". Try again tomorrow.';

  @override
  String get carryRequestGone => 'That parcel is no longer open.';

  @override
  String get carryJourneyGone => 'That trip is no longer available.';

  @override
  String get rejectCapacity => 'There isn\'t enough space left on every leg.';

  @override
  String get rejectDeadline => 'It would arrive after the deadline.';

  @override
  String get discoveryPickupTimePassed => 'Pickup time passed';

  @override
  String get rejectPickupWindow =>
      'The traveler can’t collect the parcel during its pickup window.';

  @override
  String get rejectPickupStop =>
      'This trip doesn\'t stop in the parcel\'s pickup city or country.';

  @override
  String get rejectDeliveryStop =>
      'This trip doesn\'t stop in the parcel\'s delivery city or country.';

  @override
  String get rejectTiming =>
      'This trip goes the other way or in the wrong order.';

  @override
  String get rejectTripTiming =>
      'This trip has already left the pickup city, or no longer takes parcels there.';

  @override
  String get rejectRoute => 'The detour from the route is too large.';

  @override
  String get rejectPlaceUnavailable =>
      'One of the places isn\'t available for matching right now.';

  @override
  String get rejectClosed => 'One of them is no longer open.';

  @override
  String get rejectVerification =>
      'The traveler\'s verification isn\'t complete.';

  @override
  String get rejectItem => 'This item can\'t be carried on this trip.';

  @override
  String get rejectGeneric => 'The trip and the parcel don\'t match.';

  @override
  String get focusTripMissingTitle => 'That trip doesn\'t fit this parcel';

  @override
  String get focusTripMissingBody =>
      'This trip isn\'t in your list of compatible travelers.';

  @override
  String tripLeaves(String date) {
    return 'Leaves $date';
  }

  @override
  String get tripSpace => 'Space left';

  @override
  String tripSpaceLeft(String kg) {
    return '$kg kg left';
  }

  @override
  String get tripSpaceLeftUnderOne => 'Less than 1 kg left';

  @override
  String get tripPreviewSubtitle =>
      'Nothing is booked until the traveler says yes.';

  @override
  String get tripChooseParcel => 'Choose one of your parcels';

  @override
  String get tripPostForRoute => 'Post a parcel for this route';

  @override
  String requestCardDeadline(String date) {
    return 'By $date';
  }

  @override
  String get requestOfferedReward => 'Offered reward';

  @override
  String publicRatingA11y(String rating) {
    return 'Rated $rating out of 5';
  }

  @override
  String get profileNoUsualRoutes => 'No usual routes shown';

  @override
  String get homePeopleSenderTitle => 'Travelers on Wassla';

  @override
  String get homePeopleEmptyTitle => 'No public profiles yet';

  @override
  String get homePeopleEmptyBody =>
      'People who choose to show a public profile will appear here.';

  @override
  String get optInTitle => 'Be found on Wassla';

  @override
  String get optInBody =>
      'Let senders and travelers find you. Only your first name, your trust badges and the routes you choose are shown.';

  @override
  String get optInPreviewLabel => 'This is what others would see';

  @override
  String get optInShow => 'Show my profile';

  @override
  String get optInNotNow => 'Not now';

  @override
  String get personTitle => 'Profile';

  @override
  String get personGoneTitle => 'Profile unavailable';

  @override
  String get personUsualRoutes => 'Usual routes';

  @override
  String personAlertHint(String name) {
    return 'Turn on an alert to hear when $name posts on a route.';
  }

  @override
  String personNoUsualRoutes(String name) {
    return '$name hasn\'t added usual routes.';
  }

  @override
  String personRequests(String name) {
    return '$name\'s parcels';
  }

  @override
  String personNothingListed(String name) {
    return '$name has no live trips or open parcels right now.';
  }

  @override
  String get publicShownTitle => 'What others see';

  @override
  String get publicNeverTitle => 'Always private';

  @override
  String get publicShowSwitch => 'Show my profile';

  @override
  String get publicProfileOn => 'Your public profile is on';

  @override
  String get publicHiddenNotice =>
      'Your profile is not currently visible to others.';

  @override
  String get publicRoutesTitle => 'Trips you often make';

  @override
  String get publicRoutesLimit => 'Three trips is the most you can show.';

  @override
  String get publicRouteAdd => 'Add a trip';

  @override
  String get publicRouteFrom => 'Trip you often make: from';

  @override
  String get publicRouteTo => 'Trip you often make: to';

  @override
  String publicRouteRemove(String route) {
    return 'Remove $route';
  }

  @override
  String get publicRouteDuplicate => 'That route is already on your profile.';

  @override
  String get publicPreviewVisible => 'This is what others see right now.';

  @override
  String get publicPreviewHidden =>
      'This is what others would see if you turn it on.';

  @override
  String get journeyModeSea => 'Ferry';

  @override
  String get routeSeaMode => 'Ferry';

  @override
  String get routeSeaSwitchedOff => 'Ferry legs are switched off for now.';

  @override
  String get routeSeaTicketNote =>
      'A ferry leg needs your ticket checked before the journey can go live. You add it after saving.';

  @override
  String get routeSeaRefusedSwitchedOff =>
      'Ferry legs are switched off right now. Choose another way to travel this part.';

  @override
  String get routeSeaRefusedNoCrossing =>
      'No ferry line runs between these two cities in this direction right now.';

  @override
  String get routeSeaRefusedNotPort =>
      'A ferry runs between port cities. Choose the city, not an airport, for each end of this part.';

  @override
  String get routeSeaLinesFailedTitle => 'Ferry lines didn\'t load';

  @override
  String get routeSeaLinesFailedBody =>
      'Flights and road legs work as usual. Try again to add a ferry leg.';

  @override
  String get routeErrorSeaRefused =>
      'A ferry leg on your route can\'t be used right now. The reason is shown on that leg.';

  @override
  String get journeyErrorStopInvalid =>
      'One of your stops has handover options we can\'t use. Check the options on each stop.';

  @override
  String get journeyErrorRoutesInvalid =>
      'Those pickup and delivery routes can\'t be used. Keep at least one route on and try again.';

  @override
  String get routeOfferedTitle => 'Where can you carry parcels?';

  @override
  String get routePresetAll => 'All routes';

  @override
  String get routePresetInternational => 'International only';

  @override
  String get routePresetFinalDestination => 'To my final destination';

  @override
  String get routePresetCustom => 'Custom';

  @override
  String get routePairDomestic => 'Domestic';

  @override
  String get routePairInternational => 'International';

  @override
  String get routeLastPairLocked => 'At least one route has to stay on.';

  @override
  String routeSummaryOn(int on, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total routes',
      one: '1 route',
    );
    return '$on of $_temp0 on';
  }

  @override
  String get routeCapacityMore => 'More capacity options';

  @override
  String get routeCapacityMoreHelp =>
      'Optional. Leave a box empty to set no limit.';

  @override
  String get routeParcelsLabel => 'Number of parcels (optional)';

  @override
  String get routeParcelsInvalid =>
      'Enter a whole number of parcels from 1 to 10,000.';

  @override
  String get routeHandoverWindowFrom => 'From';

  @override
  String get routeHandoverWindowTo => 'Until';

  @override
  String get routeHandoverNoteLabel => 'Note (optional)';

  @override
  String get routeHandoverNoteHint =>
      'For example: meet at the café by the ferry terminal.';

  @override
  String get routeHandoverNoteSeen =>
      'Only you see this until a delivery that uses this stop is paid for. Then the sender of that delivery sees it too.';

  @override
  String get routeWindowIncomplete =>
      'Set both a start and an end, or remove the window.';

  @override
  String get routeWindowOrder => 'The window has to end after it starts.';

  @override
  String get routeWindowOutside =>
      'The window has to fall between arriving at this stop and leaving it.';

  @override
  String get routeCarryTitle => 'What you carry';

  @override
  String get routeCarryHelp =>
      'Switch off anything you won\'t take. Expand a group to pick items. Senders only find you for parcels you accept.';

  @override
  String get routeCarryLastOne => 'At least one kind of item has to stay on.';

  @override
  String routeCarryAcceptedCount(int accepted, int total) {
    return '$accepted of $total accepted';
  }

  @override
  String get routeMaxParcelLabel => 'Biggest parcel I accept';

  @override
  String get routeMaxParcelAny => 'Any size';

  @override
  String get routeMaxParcelAnyHelp => 'No size limit';

  @override
  String get journeyStepRoute => 'Route';

  @override
  String get journeyStepLegs => 'Transport and times';

  @override
  String get journeyStepCapacity => 'Capacity';

  @override
  String get journeyStepReview => 'Review';

  @override
  String get journeyRouteWhere => 'Where are you going?';

  @override
  String get journeyCapacityTitle => 'How much can you take?';

  @override
  String get journeyCapacityHelp =>
      'One capacity for the whole trip. A parcel only uses space on the legs it travels.';

  @override
  String get journeyCapacityPerLeg => 'My capacity is different on some legs';

  @override
  String get journeyPickupRolePickup => 'Pickup';

  @override
  String get journeyPickupRoleDropoff => 'Drop-off';

  @override
  String get journeyPickupRoleBoth => 'Pickup and drop-off';

  @override
  String get journeyPickupOtherTimes => 'Other times';

  @override
  String get journeyPickupNoWindow =>
      'No time set: you\'ll agree on one in the chat.';

  @override
  String get journeyPickupWindowRemove => 'Remove';

  @override
  String journeyPickupWindowSameDay(
    String city,
    String from,
    String to,
    String date,
  ) {
    return 'Senders can meet you in $city from $from to $to, $date ($city time)';
  }

  @override
  String journeyPickupWindow(String city, String from, String to) {
    return 'Senders can meet you in $city from $from to $to ($city time)';
  }

  @override
  String get journeyReviewTitle => 'Is this your trip?';

  @override
  String get journeyPauseAction => 'Pause journey';

  @override
  String get journeyPauseConfirmTitle => 'Pause this journey?';

  @override
  String get journeyPauseConfirmBody =>
      'Senders stop finding it and nobody can start a new offer on it. Deliveries already paid for carry on, and an offer already pending can\'t be accepted until you resume.';

  @override
  String get journeyPaused => 'Journey paused.';

  @override
  String get journeyResumeAction => 'Resume journey';

  @override
  String get journeyResumed => 'Journey resumed.';

  @override
  String get journeyPausedBannerTitle => 'This journey is paused';

  @override
  String get journeyPausedBannerBody =>
      'Senders can\'t find it and offers on it can\'t be accepted. Deliveries already paid for carry on as normal.';

  @override
  String get journeyPausedStaffBody =>
      'Wassla paused this journey. Contact support to have it resumed.';

  @override
  String get journeyErrorNotPausable =>
      'This journey can\'t be paused in its current state.';

  @override
  String get journeyErrorPausedByStaff =>
      'Wassla paused this journey, so only support can resume it.';

  @override
  String journeyCapacityParcelsValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels',
      one: '1 parcel',
    );
    return '$_temp0';
  }

  @override
  String get journeyHandoverTitle => 'Handover at your stops';

  @override
  String journeyHandoverWindow(String from, String to) {
    return 'Between $from and $to';
  }

  @override
  String get journeyCarryTitle => 'What you carry';

  @override
  String get journeyCarryAll => 'Takes every kind of item';

  @override
  String journeyCarryRefuses(String items) {
    return 'Won\'t take: $items';
  }

  @override
  String get journeyCarryNoFragile => 'No fragile items';

  @override
  String journeyCarriesRoutes(String routes) {
    return 'Carries parcels: $routes';
  }

  @override
  String journeyBiggestParcel(String size) {
    return 'Biggest parcel: $size';
  }

  @override
  String get proofExplainerSea =>
      'Ferry ticket or booking. We check it, then you can publish your trip.';

  @override
  String get proofExplainerSeaAuto =>
      'Ferry ticket or booking. Once every check is approved, your trip goes live by itself.';

  @override
  String get proofChecklistTitle => 'Can you read it all?';

  @override
  String get proofChecklistFlight =>
      'Your name, the flight, the date and both airports.';

  @override
  String get proofChecklistSea =>
      'Your name, the ferry, the date and both ports.';

  @override
  String get rejectSea =>
      'A ferry line on this trip isn\'t available right now.';

  @override
  String get rejectPaused => 'The traveler has paused this trip.';

  @override
  String get rejectHandover =>
      'The traveler doesn\'t take handovers at the places you need.';

  @override
  String get rejectNotAccepted =>
      'The traveler doesn\'t take this kind of item.';

  @override
  String get rejectVolume =>
      'There isn\'t enough room left for this parcel\'s size.';

  @override
  String get rejectParcelSlots => 'The traveler has no parcel places left.';

  @override
  String get findTravelersSeaProofApproved => 'Ferry ticket verified';

  @override
  String get findTravelersCaveatVolume =>
      'This traveler limits volume and your request has no size, so we couldn\'t check that your parcel fits. They decide when they accept.';

  @override
  String get staleJourneyPaused =>
      'This journey is paused, so nothing on it can be accepted until it resumes.';

  @override
  String get dealHandoverTitle => 'Where and when to meet';

  @override
  String get dealHandoverPickup => 'Pickup';

  @override
  String get dealHandoverDropoff => 'Drop-off';

  @override
  String get trackingNumberLabel => 'Tracking number';

  @override
  String get trackingNumberCopy => 'Copy tracking number';

  @override
  String get trackingNumberCopied => 'Tracking number copied';

  @override
  String get progressTitle => 'Trip progress';

  @override
  String get progressIntro =>
      'Tell senders how your trip is going. They see your update marked as reported by you. It never moves a payment.';

  @override
  String get progressReportedAtPort => 'At the port';

  @override
  String get progressReportedDeparted => 'Departed';

  @override
  String get progressReportedArrived => 'Arrived';

  @override
  String get progressStepFlightDeparted => 'Boarded';

  @override
  String get progressStepFlightArrived => 'Landed';

  @override
  String get progressStepDriveDeparted => 'Set off';

  @override
  String get progressStepDriveArrived => 'Arrived';

  @override
  String get progressStepSeaDeparted => 'Ferry left';

  @override
  String get progressStepSeaArrived => 'Ferry arrived';

  @override
  String progressAvailableFrom(String time) {
    return 'You can press it after $time.';
  }

  @override
  String get progressNeedsNetwork =>
      'Needs a connection. Nothing is saved for later.';

  @override
  String get progressUndo => 'Undo';

  @override
  String get progressUndoHint => 'You can undo an update for 10 minutes.';

  @override
  String get progressSent => 'Update shared with the senders.';

  @override
  String get progressUndone => 'Update removed.';

  @override
  String get progressErrorOffline =>
      'No connection, so your update was not sent. Try again when you are back online.';

  @override
  String get progressErrorTooEarly => 'It is too early to report this.';

  @override
  String get progressErrorOutOfOrder =>
      'That step does not come next. Pull down to refresh.';

  @override
  String get progressErrorNotReportable =>
      'This journey cannot take updates right now.';

  @override
  String get progressErrorUndoClosed =>
      'The 10 minutes to undo this update have passed.';

  @override
  String get progressErrorHasFollowup =>
      'A later update depends on this one, so it cannot be undone.';

  @override
  String progressQuestionDeparted(String place) {
    return 'Did you depart from $place?';
  }

  @override
  String get progressQuestionDepartedBare => 'Did you depart?';

  @override
  String progressQuestionArrived(String place) {
    return 'Did you arrive in $place?';
  }

  @override
  String get progressQuestionArrivedBare => 'Did you arrive?';

  @override
  String progressQuestionAtPort(String place) {
    return 'Are you at the port in $place?';
  }

  @override
  String get progressQuestionAtPortBare => 'Are you at the port?';

  @override
  String progressQuestionFlightDeparted(String place) {
    return 'Have you boarded your flight from $place?';
  }

  @override
  String get progressQuestionFlightDepartedBare => 'Are you on the plane?';

  @override
  String progressQuestionFlightArrived(String place) {
    return 'Have you landed in $place?';
  }

  @override
  String get progressQuestionFlightArrivedBare => 'Have you landed?';

  @override
  String progressQuestionDriveDeparted(String place) {
    return 'Have you set off from $place?';
  }

  @override
  String get progressQuestionDriveDepartedBare => 'Have you set off?';

  @override
  String progressQuestionDriveArrived(String place) {
    return 'Have you arrived in $place?';
  }

  @override
  String get progressQuestionDriveArrivedBare => 'Have you arrived?';

  @override
  String progressQuestionSeaDeparted(String place) {
    return 'Has your ferry left $place?';
  }

  @override
  String get progressQuestionSeaDepartedBare => 'Has your ferry left?';

  @override
  String progressQuestionSeaArrived(String place) {
    return 'Has your ferry arrived in $place?';
  }

  @override
  String get progressQuestionSeaArrivedBare => 'Has your ferry arrived?';

  @override
  String get progressYesDeparted => 'Yes, departed';

  @override
  String get progressYesArrived => 'Yes, arrived';

  @override
  String get progressYesAtPort => 'Yes, I\'m here';

  @override
  String get progressYesFlightDeparted => 'Yes, I’m on board';

  @override
  String get progressYesFlightArrived => 'I’ve landed';

  @override
  String get progressYesDriveDeparted => 'Yes, I\'ve set off';

  @override
  String get progressYesDriveArrived => 'Yes, I\'ve arrived';

  @override
  String get progressYesSea => 'Yes';

  @override
  String progressEventConfirmed(String step, String time) {
    return '$step at $time';
  }

  @override
  String get progressEventConfirmedBy => 'Confirmed by the traveler';

  @override
  String get progressEventConfirmedByYou => 'Confirmed by you';

  @override
  String progressEventEstimate(String time) {
    return 'Now expected $time';
  }

  @override
  String progressEventEstimateNote(String scheduled) {
    return 'Traveler\'s estimate · scheduled $scheduled';
  }

  @override
  String progressEventEstimateNoteYou(String scheduled) {
    return 'Your estimate · scheduled $scheduled';
  }

  @override
  String progressEventDue(String time) {
    return 'Due $time';
  }

  @override
  String get progressEventDueNote => 'Waiting for the traveler to confirm';

  @override
  String get progressEventDueNoteYou => 'Waiting for you to confirm';

  @override
  String progressEventScheduled(String time) {
    return 'Scheduled $time';
  }

  @override
  String progressEventNotReported(String step) {
    return '$step: not reported';
  }

  @override
  String progressCityTime(String time, String city) {
    return '$time, $city time';
  }

  @override
  String progressTimeScheduled(String time) {
    return 'Scheduled $time';
  }

  @override
  String progressTimeEstimate(String time) {
    return 'Your estimate: $time';
  }

  @override
  String get progressQuestionNote => 'Every sender on this leg is told.';

  @override
  String get progressAskLater => 'Ask me later';

  @override
  String progressSnoozedUntil(String time) {
    return 'We\'ll ask you again at $time';
  }

  @override
  String get progressRunningLate => 'I\'m running late';

  @override
  String get reminderAnswerSent => 'Done. Your senders can see it.';

  @override
  String reminderAnswerSnoozed(String time) {
    return 'We\'ll ask you again at $time.';
  }

  @override
  String get reminderAnswerAlready =>
      'Already answered. Open Wassla to see your trip.';

  @override
  String get reminderAnswerFailed =>
      'We couldn\'t send your answer. Tap to answer in Wassla.';

  @override
  String get progressDelayTitle => 'Running late?';

  @override
  String get progressDelayQuestionBoard => 'When do you now expect to board?';

  @override
  String get progressDelayQuestionLeave => 'When do you now expect to leave?';

  @override
  String get progressDelayQuestionLand => 'When do you now expect to land?';

  @override
  String get progressDelayQuestionArrive => 'When do you now expect to arrive?';

  @override
  String get progressDelayIn30 => 'In 30 minutes';

  @override
  String get progressDelayIn1Hour => 'In 1 hour';

  @override
  String get progressDelayIn2Hours => 'In 2 hours';

  @override
  String get progressDelayLate30 => '30 minutes late';

  @override
  String get progressDelayLate1Hour => '1 hour late';

  @override
  String get progressDelayLate2Hours => '2 hours late';

  @override
  String get progressDelayOther => 'Other time';

  @override
  String progressDelayNewTime(String time) {
    return 'New time: $time';
  }

  @override
  String get progressDelaySubmit => 'Tell my senders';

  @override
  String get progressDelayNote =>
      'Every sender with a parcel on this leg sees it, marked as your estimate.';

  @override
  String get progressDelayChangeTimes => 'Change trip times';

  @override
  String get progressErrorEstimateClosed =>
      'That step is already done, so there is nothing to change.';

  @override
  String get progressErrorEstimateInPast => 'Choose a time in the future.';

  @override
  String get progressErrorEstimateTooLate =>
      'This is more than 48 hours after the planned time. Change the trip times instead.';

  @override
  String get progressErrorEstimateOrder =>
      'The arrival must come after the departure.';

  @override
  String get trackingTitle => 'Where your parcel is';

  @override
  String get trackingSubtitle =>
      'Reported by your traveler, not GPS. Times on each city\'s clock. Only the recipient\'s code marks it delivered.';

  @override
  String get trackingTitleTraveler => 'The parcel you\'re carrying';

  @override
  String get trackingSubtitleTraveler =>
      'Times on each city\'s clock. Enter the recipient\'s code at delivery to mark it delivered.';

  @override
  String get problemsTitle => 'Problems reported';

  @override
  String get problemReportAction => 'Report a problem';

  @override
  String get problemSheetTitle => 'Report a problem';

  @override
  String get problemSheetIntro => 'What went wrong with this delivery?';

  @override
  String get problemKindSenderUnavailable => 'The sender did not come';

  @override
  String get problemKindTravelerNoShow => 'The traveler did not come';

  @override
  String get problemKindRecipientUnavailable =>
      'The recipient is not available';

  @override
  String get problemKindParcelMismatch =>
      'The parcel is not what was described';

  @override
  String get problemKindParcelDamaged => 'The parcel is damaged';

  @override
  String get problemKindPickupRefused => 'Parcel refused at pickup';

  @override
  String get problemKindParcelLost => 'The parcel is lost';

  @override
  String get problemKindParcelStolen => 'The parcel was stolen';

  @override
  String get problemKindParcelSeized => 'The parcel was seized';

  @override
  String get problemKindParcelDelayed => 'The parcel is late';

  @override
  String get problemKindNotDelivered => 'The parcel was not delivered';

  @override
  String get problemClaimLabel => 'Parcel value claim (optional)';

  @override
  String get problemClaimHelp =>
      'Only you and Wassla staff can see this claim. It does not guarantee compensation.';

  @override
  String get problemClaimInvalid =>
      'Enter a positive amount in euros with up to two decimal places.';

  @override
  String get problemClaimPending => 'Claim under review';

  @override
  String get problemClaimRecorded => 'Claim recorded';

  @override
  String get problemClaimDeclined => 'Claim declined';

  @override
  String get problemBeforePickup => 'Before pickup';

  @override
  String get problemInTransit => 'In transit';

  @override
  String get problemDelivered => 'After delivery';

  @override
  String get problemPhotoIntro =>
      'Optional photo for Wassla staff only. JPEG or PNG, up to 10 MB.';

  @override
  String get problemPhotoReadyTitle => 'Report saved';

  @override
  String get problemSendPhoto => 'Send photo';

  @override
  String get problemPhotoReady => 'Photo selected';

  @override
  String get problemPhotoAttached => 'Photo sent to Wassla staff';

  @override
  String get problemPhotoPartial =>
      'Your report was saved, but the photo was not sent. Try uploading just the photo again.';

  @override
  String get problemPhotoInvalid => 'Choose a JPEG or PNG photo up to 10 MB.';

  @override
  String get problemPhotoClosed =>
      'Your report was saved. It no longer accepts a photo.';

  @override
  String get problemDuplicate =>
      'A report already exists. Review it in the delivery details.';

  @override
  String get problemKindTripDisrupted => 'The trip is cancelled or delayed';

  @override
  String get problemKindCustomsDelay => 'Held up at customs';

  @override
  String get problemKindOther => 'Something else';

  @override
  String get problemNoteLabel => 'What happened? (optional)';

  @override
  String get problemNoteHint =>
      'Both parties can read this note. Leave out private details.';

  @override
  String get problemNextBody =>
      'This records the problem for Wassla to review. It does not cancel the delivery or refund anyone by itself.';

  @override
  String get problemPhotoOnlyStaff => 'Only our staff see it';

  @override
  String get problemDoesNotStopMoney =>
      'A report doesn’t stop the money. Open a dispute for that.';

  @override
  String get problemSendAction => 'Send the report';

  @override
  String get problemReportedByYou => 'Reported by you';

  @override
  String get problemReportedByOther => 'Reported by the other person';

  @override
  String get problemStatusOpen => 'Sent';

  @override
  String get problemStatusEscalated => 'With Wassla staff';

  @override
  String get problemStatusAcknowledged => 'Being looked at';

  @override
  String get problemStatusClosed => 'Closed';

  @override
  String get problemErrorOffline =>
      'No connection. Nothing was sent. Try again when you are online.';

  @override
  String get problemErrorNoShowClosed =>
      'This can’t be reported right now. The pickup time may not have come yet, or the parcel may already be collected.';

  @override
  String get problemErrorNotAllowed =>
      'This delivery can’t take a report right now.';

  @override
  String get problemErrorNoteTooLong =>
      'The note is too long. Keep it under 1,000 characters.';

  @override
  String get noShowActionSender => 'The sender did not come';

  @override
  String get noShowActionTraveler => 'The traveler did not come';

  @override
  String get noShowSheetIntro =>
      'Tell us if the other person has not shown up for the handover.';

  @override
  String get noShowNextBody =>
      'Wassla staff will look at it. Nothing is cancelled or refunded yet.';

  @override
  String get noShowSendAction => 'Send to Wassla';

  @override
  String get noShowReportedSender =>
      'You reported that the sender did not come';

  @override
  String get noShowReportedTraveler =>
      'You reported that the traveler did not come';

  @override
  String get noShowMessageInChat => 'Message in chat';

  @override
  String get noShowReplyInChat => 'Reply in chat';

  @override
  String get noShowAgainstSenderTitle => 'The traveler says you did not come';

  @override
  String get noShowAgainstSenderBody =>
      'If there is a mix-up, tell them in chat. Wassla staff will look at it. Nothing is cancelled or refunded yet.';

  @override
  String get noShowAgainstTravelerTitle => 'The sender says you did not come';

  @override
  String get noShowAgainstTravelerBody =>
      'If there is a mix-up, tell them in chat. Wassla staff will look at it. Nothing is cancelled or refunded yet.';

  @override
  String get scheduleDeparture => 'Departure';

  @override
  String get scheduleArrival => 'Arrival';

  @override
  String get schedulePickup => 'Pickup';

  @override
  String get scheduleParcelFallback => 'A parcel';

  @override
  String get scheduleReasonDeadline =>
      'The new arrival is after your deadline.';

  @override
  String get scheduleReasonShift =>
      'The arrival moves by more than the allowed margin.';

  @override
  String get scheduleReasonPickup => 'The pickup time moves.';

  @override
  String scheduleWaitingPill(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Waiting for $count senders',
      one: 'Waiting for 1 sender',
    );
    return '$_temp0';
  }

  @override
  String get scheduleWaitingBody =>
      'Your trip keeps its current times until every sender who must agree has answered.';

  @override
  String get scheduleSendersTitle => 'Senders asked';

  @override
  String get scheduleConsentPending => 'Waiting';

  @override
  String get scheduleConsentAccepted => 'Agreed';

  @override
  String get scheduleConsentDeclined => 'Declined';

  @override
  String get scheduleWithdrawAction => 'Withdraw the new times';

  @override
  String get scheduleWithdrawn => 'The new times were withdrawn.';

  @override
  String get scheduleWithdrawnByYou =>
      'You withdrew the last new times. Your trip keeps its earlier times.';

  @override
  String get scheduleWithdrawnNoLongerValid =>
      'The last new times were dropped because the trip had moved on. Your trip keeps its current times.';

  @override
  String get scheduleChangeTitle => 'Change times';

  @override
  String get scheduleChangeIntro =>
      'Pick the new times. You will see who is affected before anything is sent.';

  @override
  String get scheduleStopsNote =>
      'Only times can change on a live trip. To add or remove a stop, cancel the trip and create a new one.';

  @override
  String get scheduleReviewAction => 'Next';

  @override
  String get scheduleReviewTitle => 'Your new times';

  @override
  String get scheduleEditTimes => 'Change the times';

  @override
  String get scheduleSendAction => 'Ask the senders';

  @override
  String get scheduleApplyAction => 'Save the new times';

  @override
  String get scheduleAppliesAtOnceTitle => 'No one has to say yes';

  @override
  String get scheduleAppliesAtOnceBody =>
      'The new times start when you save them. We tell the senders they affect.';

  @override
  String scheduleWaitsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count senders must say yes',
      one: 'The sender must say yes',
    );
    return '$_temp0';
  }

  @override
  String get scheduleWaitsBody => 'Until then, nothing changes.';

  @override
  String get scheduleNoParcelsAffected =>
      'No parcel is affected by these times.';

  @override
  String get scheduleMustAgreeTitle => 'Who must say yes';

  @override
  String get scheduleToldTitle => 'Who we will tell';

  @override
  String get scheduleReasonLabel => 'Tell them why (optional)';

  @override
  String get scheduleReasonHint => 'My flight is delayed.';

  @override
  String scheduleSentToSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sent. Waiting for $count senders.',
      one: 'Sent. Waiting for 1 sender.',
    );
    return '$_temp0';
  }

  @override
  String get scheduleApplied =>
      'New times saved. Affected senders have been told.';

  @override
  String get scheduleErrorOffline =>
      'No connection. Nothing was changed. Try again when you are online.';

  @override
  String get scheduleErrorNotReschedulable =>
      'Times can only change on a trip that is live and not finished.';

  @override
  String get scheduleErrorEmpty =>
      'These are the times already in force. Change at least one.';

  @override
  String get scheduleErrorPending =>
      'New times are already waiting for senders. Withdraw them first to send others.';

  @override
  String get scheduleErrorLegArrived =>
      'A leg that has already arrived can’t change.';

  @override
  String get scheduleErrorLegDeparted =>
      'A leg that has already departed keeps its departure. Only its arrival can move.';

  @override
  String get scheduleErrorDepartureInPast =>
      'A departure can’t be in the past.';

  @override
  String get scheduleErrorNotWaiting =>
      'These new times are no longer waiting. The screen has been refreshed.';

  @override
  String get scheduleAnswerTitle => 'New times';

  @override
  String get scheduleNoneTitle => 'No change to the times';

  @override
  String get scheduleNoneBody =>
      'The traveler has not changed the times of this delivery.';

  @override
  String get scheduleAskedHeadline => 'The traveler changed the times';

  @override
  String get scheduleYouAcceptedHeadline => 'You agreed to the new times';

  @override
  String get scheduleYouDeclinedHeadline => 'You declined the new times';

  @override
  String get scheduleAppliedHeadline => 'The new times are in force';

  @override
  String get scheduleAppliedBody =>
      'The traveler’s trip now runs on the times below.';

  @override
  String get scheduleWithdrawnHeadline => 'The new times were withdrawn';

  @override
  String get scheduleWithdrawnBody =>
      'Nothing changes for your delivery. The earlier times still stand.';

  @override
  String get scheduleInformedHeadline => 'The traveler’s times changed';

  @override
  String get scheduleInformedBody =>
      'Your parcel has already been collected, so you are not asked to agree. The arrival you agreed to when you paid still protects you. If something is wrong, you can report a problem or open a dispute.';

  @override
  String get scheduleLegsTitle => 'Changed legs';

  @override
  String get scheduleAcceptAction => 'Yes, that’s fine';

  @override
  String get scheduleAcceptInstead => 'Accept the new times instead';

  @override
  String get scheduleDeclineAction => 'No';

  @override
  String get scheduleDeclineInstead => 'Decline instead';

  @override
  String get scheduleDeclineKeep => 'Go back';

  @override
  String get scheduleDeclineConfirmTitle => 'Decline the new times?';

  @override
  String get scheduleDeclineConfirmBody =>
      'Nothing is cancelled. You will then be able to cancel this delivery, and because the traveler changed the times, that cancellation is not counted as yours. You can still change your mind until the traveler decides.';

  @override
  String get scheduleAcceptedSnack => 'You agreed to the new times.';

  @override
  String get scheduleDeclinedSnack => 'You declined the new times.';

  @override
  String get scheduleIfYouCancelTitle => 'If you cancel now';

  @override
  String get scheduleCancelCountsAsTraveler =>
      'Counted as the traveler’s cancellation, because they changed the times.';

  @override
  String get scheduleCancelNotAvailable =>
      'This delivery can’t be cancelled right now.';

  @override
  String get scheduleInformedActionsTitle => 'If something is wrong';

  @override
  String get scheduleErrorNoAnswerNeeded =>
      'No answer is needed for this delivery.';

  @override
  String get scheduleViewAction => 'View';

  @override
  String get scheduleDealAskedBody =>
      'Check the new times and tell us if they work for you.';

  @override
  String get scheduleDealDeclinedBody =>
      'You can cancel this delivery, and it won’t be counted as yours.';

  @override
  String get scheduleDealAcceptedBody =>
      'You agreed to the new times. We are waiting for the other senders.';

  @override
  String get scheduleDealInformedBody =>
      'The traveler’s times changed after pickup. See the old and new times.';

  @override
  String offerAnswerBy(String when) {
    return 'Answer by $when';
  }

  @override
  String offerWaitingUntil(String when) {
    return 'Waiting for an answer until $when';
  }

  @override
  String offerAnswerWithin(String time) {
    return 'Answer within $time';
  }

  @override
  String offerWaitingWithin(String time) {
    return 'Waiting for an answer, $time left';
  }

  @override
  String offerMinutesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes',
      one: '1 minute',
      zero: 'less than a minute',
    );
    return '$_temp0';
  }

  @override
  String get offerDeadlinePassed => 'The time to answer has passed';

  @override
  String offerExpiredOn(String when) {
    return 'Expired $when';
  }

  @override
  String get offerExpiredTitle => 'This request expired';

  @override
  String get offerExpiredBodySender =>
      'No answer came in time. Nothing extra was charged, and your parcel is still open for other travelers.';

  @override
  String get offerExpiredBodyTraveler =>
      'No answer came in time. Nothing was reserved or charged. Other parcels may fit your trip.';

  @override
  String get offerExpiredActionSender => 'Find another traveler';

  @override
  String get offerExpiredActionTraveler => 'Browse parcels';

  @override
  String requestFitsTripHint(String route) {
    return 'Suggested for your trip $route';
  }

  @override
  String get discoveryFocusGoneRequestTitle => 'This parcel is no longer open';

  @override
  String get discoveryFocusGoneRequestBody =>
      'It may have been taken or withdrawn. Here are the parcels that are open now.';

  @override
  String get discoveryFocusGoneTripTitle => 'This trip is no longer listed';

  @override
  String get discoveryFocusGoneTripBody =>
      'Here are the trips that are listed now.';

  @override
  String get reviewsTitle => 'Reviews';

  @override
  String reviewsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reviews',
      one: '1 review',
    );
    return '$_temp0';
  }

  @override
  String reviewsRatingA11y(String rating, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reviews',
      one: '1 review',
    );
    return 'Rated $rating out of 5, $_temp0. Opens the reviews.';
  }

  @override
  String get reviewsEmptyTitle => 'No reviews yet';

  @override
  String get reviewsEmptyBody =>
      'A review shows here once a delivery has been rated and the review is open to both sides.';

  @override
  String get reviewsOffTitle => 'Reviews are not available';

  @override
  String get reviewsOffBody =>
      'Reviews are switched off for now. Please check back later.';

  @override
  String get reviewsGoneTitle => 'This is not available any more';

  @override
  String get reviewsGoneBody =>
      'The person or trip is no longer listed, so its reviews cannot be shown.';

  @override
  String get reviewsFromSender => 'From a sender';

  @override
  String get reviewsFromTraveler => 'From a traveler';

  @override
  String get reviewsCommentRemoved => 'Comment removed by Wassla';

  @override
  String get reviewsMenuLabel => 'Review options';

  @override
  String get reviewsReportAction => 'Report';

  @override
  String get reviewsReportReceived => 'You reported this. We have received it.';

  @override
  String get reviewsReportReviewed => 'You reported this. We have reviewed it.';

  @override
  String get reviewReportSheetTitle => 'Report this review';

  @override
  String get reviewReportSheetIntro =>
      'Tell us what is wrong. We will look at it, and the person is not told that you reported it.';

  @override
  String get reviewReasonOffensive => 'Offensive or abusive';

  @override
  String get reviewReasonPersonalInformation => 'Shares personal information';

  @override
  String get reviewReasonUnrelated => 'Not about the delivery';

  @override
  String get reviewReasonUntrue => 'Not true';

  @override
  String get reviewReasonOther => 'Something else';

  @override
  String get reviewReportNoteLabel => 'Note (optional)';

  @override
  String get reviewReportNoteHint => 'Anything that helps us understand';

  @override
  String get reviewReportSend => 'Send report';

  @override
  String get reviewReportThanks => 'Thanks, we will review it';

  @override
  String get reviewReportOwn => 'You cannot report your own review.';

  @override
  String get reviewReportRemoved => 'Wassla has already removed this review.';

  @override
  String get reviewReportGone => 'This review is not available any more.';

  @override
  String get ratingRemovedByWassla => 'Removed by Wassla, not counted';

  @override
  String get ratingCommentHiddenByWassla =>
      'Wassla hid the comment from others. The score still counts.';

  @override
  String get supportEmailSubject => 'Help with Wassla';

  @override
  String supportEmailFailed(String email) {
    return 'No email app opened. Write to $email.';
  }

  @override
  String get authVerifyResent =>
      'We sent a new code. Use the code in the newest email.';

  @override
  String get authVerifyResend => 'Send the code again';

  @override
  String get profileVerifyEmail => 'Verify email';

  @override
  String get accountGateEmail => 'Continue with email';

  @override
  String get accountGateHaveAccount => 'I already have an account';

  @override
  String get accountReasonPostRequestTitle =>
      'Create your account\nto send your parcel.';

  @override
  String get accountReasonPostRequestBody =>
      'Travelers see who is sending. Your payment is held, and the traveler is paid 48 hours after delivery.';

  @override
  String get accountReasonPostTripTitle =>
      'Create your account\nto post your trip.';

  @override
  String get accountReasonPostTripBody =>
      'Senders choose travelers they can trust: your account holds your ID check and your reviews.';

  @override
  String get accountReasonCarryTitle =>
      'Create your account\nto carry this parcel.';

  @override
  String get accountReasonCarryBody =>
      'The sender sees who offers to carry it. You are paid into your account 48 hours after delivery.';

  @override
  String get accountReasonAlertTitle =>
      'Create your account\nto get route alerts.';

  @override
  String get accountReasonAlertBody =>
      'We tell you when a trip or a parcel matches this route.';

  @override
  String get accountReasonReportTitle => 'Create your account\nto report this.';

  @override
  String get accountReasonReportBody =>
      'Reports come from members, so we can look into them with you.';

  @override
  String get accountReasonDeliveriesTitle =>
      'Create your account\nto follow deliveries.';

  @override
  String get accountReasonDeliveriesBody =>
      'The parcels you send and the ones you carry all appear in one place.';

  @override
  String get accountReasonChatTitle => 'Create your account\nto chat.';

  @override
  String get accountReasonChatBody =>
      'Chat opens between a sender and a traveler once a delivery is paid for.';

  @override
  String get accountReasonNotificationsTitle =>
      'Create your account\nto get notifications.';

  @override
  String get accountReasonNotificationsBody =>
      'Offers, messages and delivery updates reach you here.';

  @override
  String get accountReasonGenericTitle =>
      'Create your account\nto get started.';

  @override
  String get accountReasonGenericBody =>
      'Send a parcel, or carry one on a trip you are already making.';

  @override
  String get guestSignedOutNotice => 'You were signed out. Sign in again.';

  @override
  String get guestNoticeDismiss => 'Dismiss';

  @override
  String get guestHowItWorks => 'How Wassla works';

  @override
  String get guestAccountAction => 'Sign in or create an account';

  @override
  String get guestChatTitle => 'Your conversations appear here';

  @override
  String get guestChatBody =>
      'Chat opens between a sender and a traveler once a delivery is paid for.';

  @override
  String get guestProfileTitle => 'You are looking around as a guest';

  @override
  String get guestProfileBody =>
      'Create an account to send a parcel or to carry one. It takes two minutes.';

  @override
  String get socialContinueWithApple => 'Continue with Apple';

  @override
  String get socialContinueWithGoogle => 'Continue with Google';

  @override
  String get socialOr => 'or';

  @override
  String get socialGoogleFailed =>
      'We couldn’t sign you in with Google. Try again.';

  @override
  String socialProviderReason(String reason) {
    return 'Google’s reason: $reason';
  }

  @override
  String get socialAppleFailed =>
      'We couldn’t sign you in with Apple. Try again.';

  @override
  String get socialGoogleUnavailable =>
      'Sign in with Google is not available right now.';

  @override
  String get socialAppleUnavailable =>
      'Sign in with Apple is not available right now.';

  @override
  String get socialAccountDisabled =>
      'This account is disabled. Contact support if you think this is a mistake.';

  @override
  String get accountNameTitle => 'What should we call you?';

  @override
  String get accountNameBody =>
      'Your account has no name yet. The people you send or carry with see it on your offers and deliveries.';

  @override
  String get accountNameLabel => 'Your name';

  @override
  String get chatSafetySubtitle => 'To report a message, press and hold it.';

  @override
  String get chatBlockAction => 'Block';

  @override
  String get chatBlockActionDetail =>
      'Stop messages and new deliveries between you.';

  @override
  String get chatUnblockAction => 'Unblock';

  @override
  String get chatUnblockActionDetail => 'You can message each other again.';

  @override
  String get chatBlockConfirmTitle => 'Block this member?';

  @override
  String get chatBlockConfirmBody =>
      'Neither of you will be able to send messages here, and neither of you can start a new delivery with the other. A delivery that is already paid goes on as agreed. You can unblock them from Profile at any time.';

  @override
  String get chatBlockDone => 'You blocked this member.';

  @override
  String get chatUnblockDone => 'You unblocked this member.';

  @override
  String get chatBlockedByMeTitle => 'You blocked this member';

  @override
  String get chatBlockedByMeBody =>
      'Neither of you can send messages here. A delivery that is already paid goes on as agreed.';

  @override
  String get chatBlockedTitle => 'Messaging is off';

  @override
  String get chatBlockedBody =>
      'You can no longer send messages in this conversation. A delivery that is already paid goes on as agreed.';

  @override
  String get chatBlockedPill => 'Blocked';

  @override
  String get chatReportTitle => 'Report this message';

  @override
  String get chatReportSubtitle =>
      'Wassla’s team reviews every report within a day. The sender is not told who reported it.';

  @override
  String get chatReportReasonLabel => 'What’s wrong with it?';

  @override
  String get chatReportReasonSpam => 'Spam or advertising';

  @override
  String get chatReportReasonHarassment => 'Harassment or threats';

  @override
  String get chatReportReasonScam =>
      'A scam, or a request to pay outside Wassla';

  @override
  String get chatReportReasonInappropriate => 'Offensive or inappropriate';

  @override
  String get chatReportReasonOther => 'Something else';

  @override
  String get chatReportChooseReason => 'Choose a reason.';

  @override
  String get chatReportNoteLabel => 'Anything to add? (optional)';

  @override
  String get chatReportAlsoBlock => 'Also block this member';

  @override
  String get chatReportAlsoBlockDetail =>
      'Neither of you can send messages here any more.';

  @override
  String get chatReportSend => 'Send report';

  @override
  String get chatReportSent => 'Thanks. Wassla’s team will review it.';

  @override
  String get listingSafetyMenu => 'Report or block';

  @override
  String get listingReportProfileTitle => 'Report this profile';

  @override
  String get listingReportTripTitle => 'Report this trip';

  @override
  String get listingReportRequestTitle => 'Report this request';

  @override
  String get listingReportSubtitle =>
      'Wassla’s team reviews every report within a day. The person is not told who reported them.';

  @override
  String get listingReportReasonProhibited => 'Prohibited or dangerous item';

  @override
  String get listingReportReasonFake => 'Fake or misleading';

  @override
  String get listingReportAlsoBlockDetail =>
      'You won’t see each other’s trips, requests or profile, and you can’t start a new delivery together.';

  @override
  String listingBlockConfirmTitle(String name) {
    return 'Block $name?';
  }

  @override
  String get listingBlockConfirmBody =>
      'You won’t see each other’s trips, requests or profile, and you can’t start a new delivery together. Deliveries already paid continue. You can unblock in Profile > Blocked people.';

  @override
  String get listingOwnContent => 'You can’t report or block your own listing.';

  @override
  String get listingGone => 'This listing is no longer available.';

  @override
  String get chatMessageRemoved => 'Removed by Wassla';

  @override
  String get chatDeletedAccount => 'Deleted account';

  @override
  String get partyBlockedTitle => 'Not possible with this member';

  @override
  String get partyBlockedBody =>
      'One of you blocked the other, so neither of you can start a delivery with the other. You can see the people you block in Profile.';

  @override
  String get blockedPeopleTitle => 'Blocked people';

  @override
  String get blockedPeopleBody =>
      'You and these people can’t message each other or start a new delivery together. Unblocking lets you do both again.';

  @override
  String get blockedPeopleEmptyTitle => 'You haven’t blocked anyone';

  @override
  String get blockedPeopleEmptyBody =>
      'When you block someone from a chat, they appear here.';

  @override
  String blockedPeopleSince(String date) {
    return 'Blocked on $date';
  }

  @override
  String get profileDeleteAccount => 'Delete account';

  @override
  String get deleteAccountTitle => 'Delete your account';

  @override
  String get deleteAccountSubtitle => 'You can’t get it back.';

  @override
  String deleteAccountBlockersTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things to finish first',
      two: 'Two things to finish first',
      one: 'One thing to finish first',
    );
    return '$_temp0';
  }

  @override
  String get deleteAccountFinishAfter =>
      'Confirm now and your account deletes itself after.';

  @override
  String deleteAccountListPair(String first, String second) {
    return '$first and $second';
  }

  @override
  String deleteAccountListLast(String items, String last) {
    return '$items, and $last';
  }

  @override
  String get deleteAccountBlockerShortDeliveries => 'a delivery';

  @override
  String get deleteAccountBlockerShortDisputes => 'an open dispute';

  @override
  String get deleteAccountBlockerShortProblems => 'a report being reviewed';

  @override
  String get deleteAccountBlockerShortPayouts => 'a payout on its way';

  @override
  String get deleteAccountBlockerShortRefunds => 'a refund on its way';

  @override
  String get deleteAccountBlockerShortPayments =>
      'a payment being settled or disputed';

  @override
  String get deleteAccountBlockerShortRequests => 'an open parcel request';

  @override
  String get deleteAccountBlockerShortJourneys => 'an active trip';

  @override
  String get deleteAccountBlockerShortPreservation =>
      'records we must keep for now';

  @override
  String get deleteAccountBlockerShortOther => 'something still open';

  @override
  String get deleteAccountRightAwayTitle => 'Right away';

  @override
  String get deleteAccountRightAwayBody =>
      'Your profile disappears, you can’t sign in again, and nothing new can be started. Parcels nobody took are cancelled, and paid ones are refunded in full. Trips without a delivery are cancelled. Deliveries under way must finish first.';

  @override
  String get deleteAccountEraseTitle => 'We erase';

  @override
  String get deleteAccountEraseBody =>
      'Your name, email, phone number, sign-in methods, notifications, alerts and public profile.';

  @override
  String get deleteAccountKeepTitle => 'We must keep';

  @override
  String get deleteAccountKeepBody =>
      'Without your contact details: past deliveries, payments, payouts, ID check decisions, reviews, disputes and chat messages. If you ever paid or were paid, your name stays locked with those payment records for ten years.';

  @override
  String get deleteAccountBeingDeletedTitle => 'Your account is being deleted';

  @override
  String get deleteAccountHomeNoticeBody =>
      'Your profile is hidden and you can’t start anything new. Your account deletes itself once everything open finishes.';

  @override
  String get deleteAccountViewDetails => 'See status';

  @override
  String get deleteAccountRestrictedBody =>
      'Your account is being deleted, so you can’t start anything new.';

  @override
  String deleteAccountConfirmedNotice(String reference, String date) {
    return 'Started on $date.\nReference: $reference';
  }

  @override
  String get deleteAccountFinishingSoon =>
      'Everything is finished. Your account will be deleted within an hour.';

  @override
  String get deleteAccountCopyReference => 'Copy reference';

  @override
  String get deleteAccountReferenceCopied => 'Reference copied';

  @override
  String get deleteAccountBlockerDeliveries =>
      'A delivery that hasn’t finished';

  @override
  String get deleteAccountBlockerDeliveriesStep =>
      'Finish or cancel it from My parcels or My trips.';

  @override
  String get deleteAccountBlockerDisputes => 'A dispute that is still open';

  @override
  String get deleteAccountBlockerDisputesStep =>
      'Waiting for our team to close it.';

  @override
  String get deleteAccountBlockerProblems => 'A report our team is reviewing';

  @override
  String get deleteAccountBlockerProblemsStep =>
      'Waiting for our team to finish reviewing it.';

  @override
  String get deleteAccountBlockerPayouts =>
      'A payout that hasn’t reached you yet';

  @override
  String get deleteAccountBlockerPayoutsStep =>
      'Waiting for it to reach your account.';

  @override
  String get deleteAccountBlockerRefunds =>
      'A refund that hasn’t reached you yet';

  @override
  String get deleteAccountBlockerRefundsStep => 'Waiting for it to go through.';

  @override
  String get deleteAccountBlockerPayments =>
      'A payment still being processed or disputed';

  @override
  String get deleteAccountBlockerPaymentsStep =>
      'Waiting for the payment provider to settle it.';

  @override
  String get deleteAccountBlockerRequests =>
      'A parcel request that is still open';

  @override
  String get deleteAccountBlockerRequestsStep => 'Cancel it from My parcels.';

  @override
  String get deleteAccountBlockerJourneys =>
      'A trip that is published or under way';

  @override
  String get deleteAccountBlockerJourneysStep =>
      'Cancel or finish it from My trips.';

  @override
  String get deleteAccountBlockerPreservation =>
      'We must keep your records for now';

  @override
  String get deleteAccountBlockerPreservationStep =>
      'Contact support if you have questions.';

  @override
  String get deleteAccountBlockerOther =>
      'Something still open on your account';

  @override
  String get deleteAccountBlockerOtherStep =>
      'Contact support if you need help.';

  @override
  String get deleteAccountCheckAgain => 'Check again';

  @override
  String get deleteAccountGoogleNote =>
      'To confirm deletion, sign in again with the Google account you use for Wassla.';

  @override
  String get deleteAccountAppleNote =>
      'You use Sign in with Apple. Apple asks you to confirm, then Wassla stops using your Apple ID.';

  @override
  String get deleteAccountAppleElsewhereTitle => 'Delete it from an iPhone';

  @override
  String get deleteAccountAppleElsewhereBody =>
      'Your account uses Sign in with Apple, and only Apple can confirm its deletion. Open Wassla on an iPhone or iPad to delete it, or write to support.';

  @override
  String get deleteAccountPasswordLabel => 'Your password';

  @override
  String get deleteAccountPasswordMissing => 'Enter your password.';

  @override
  String get deleteAccountPasswordIncorrect => 'That password isn’t right.';

  @override
  String get deleteAccountAction => 'Delete my account';

  @override
  String get deleteAccountConfirmTitle => 'Delete your account?';

  @override
  String get deleteAccountConfirmBody =>
      'This can’t be undone. You will be signed out on every device.';

  @override
  String get deleteAccountConfirmOpenBody =>
      'This can’t be undone. Your access is limited now, and your account will be deleted when everything open finishes.';

  @override
  String get deleteAccountConfirm => 'Delete';

  @override
  String get deleteAccountChanged =>
      'Something changed on your account. Check the list again.';

  @override
  String get deleteAccountAppleRefused =>
      'Apple didn’t confirm. Nothing was deleted. Try again.';

  @override
  String get deleteAccountAppleUnavailable =>
      'We couldn’t reach Apple. Nothing was deleted. Try again in a few minutes.';

  @override
  String get deleteAccountStaff =>
      'A staff account is closed by a Super Admin, not from the app.';

  @override
  String get deleteAccountDone => 'Your account is deleted.';

  @override
  String get payoutHistoryLoadMore => 'Load more payouts';

  @override
  String get payoutSetupUnavailable => 'Payout setup is currently unavailable.';

  @override
  String get payoutSetupTravelerRequired =>
      'Payout setup is available to travelers. Enable the traveler role in your profile to continue.';

  @override
  String get payoutSetupEmailRequired =>
      'Confirm your email address to set up payouts.';

  @override
  String get payoutSetupVerifyEmail => 'Confirm email';

  @override
  String get payoutEurConnectOff => 'Stripe setup is currently unavailable.';

  @override
  String get payoutEurNoCountries =>
      'Stripe setup is unavailable because no account country is open.';

  @override
  String get payoutEurCountryMismatch =>
      'Your Stripe account is registered in a different country.';

  @override
  String get payoutEurSetupInProgress =>
      'Your Stripe account setup has started. Continue with Stripe to finish it.';

  @override
  String get payoutDzdChoiceOff =>
      'DZD is currently unavailable as a new payment choice.';

  @override
  String get payoutDzdEvidenceUnavailable =>
      'Cheque upload is currently unavailable. Currency preferences are managed separately.';

  @override
  String get payoutPreferenceUnavailable =>
      'This choice is currently unavailable.';

  @override
  String get payoutEurChooseBeforeSetup =>
      'To start Stripe setup, first choose a payout preference that includes EUR.';

  @override
  String get payoutDzdConsentAction => 'Accept DZD for future payments';

  @override
  String get payoutDzdConsentBody =>
      'You can accept DZD for future payments separately from your cheque review.';

  @override
  String get payoutDzdConsentKeepEur =>
      'Your EUR choice will also apply to future payments.';

  @override
  String get payoutRevisionChanged =>
      'Your payout settings changed. Review them before trying again.';

  @override
  String get payoutDzdRevisionChanged =>
      'Your saved DZD information changed. Review this form before submitting it again.';

  @override
  String get payoutDzdReviewApproved => 'Cheque approved';

  @override
  String get payoutDestinationUnderReview => 'Under review';

  @override
  String payoutDestinationQuestion(String account) {
    return 'Your payout account changed. Send this payout to $account?';
  }

  @override
  String payoutDestinationReview(String account) {
    return 'You confirmed $account. Our finance team will review the change.';
  }

  @override
  String get payoutDetailSetupScope =>
      'Any saved destination for this payout stays in place. Check its status here after setup.';

  @override
  String get paymentPayoutPreferenceRequired =>
      'Payment can begin once the traveler chooses a payout currency.';

  @override
  String get paymentPayoutProfilesDisabled =>
      'Payments for this delivery are paused while payout setup is unavailable.';

  @override
  String get paymentCurrencyNotAccepted =>
      'The available payment currencies don’t match the traveler’s payout choice.';

  @override
  String get paymentFundingRouteUnavailable =>
      'No payment method can be used for this delivery right now.';

  @override
  String get guestShareUnavailable =>
      'This payment link cannot be shared right now.';

  @override
  String get guestManagePaymentLink => 'Manage payment link';

  @override
  String get guestPaymentUnavailable =>
      'No payment methods are available for this link right now.';

  @override
  String get updateParcelTitle => 'Update your parcel for this trip';

  @override
  String updateParcelDeliveryTo(String city) {
    return 'Deliver to $city instead';
  }

  @override
  String updateParcelPickupTo(String city) {
    return 'Hand over in $city instead';
  }

  @override
  String get updateParcelDates => 'Change my parcel\'s dates';

  @override
  String get updateDatesTitle => 'New dates';

  @override
  String get updateDatesSubtitle => 'The price stays the same.';

  @override
  String get updateDatesWindowLabel => 'A traveler can collect it';

  @override
  String updateDatesFromValue(String when) {
    return 'From $when';
  }

  @override
  String updateDatesUntilValue(String when) {
    return 'Until $when';
  }

  @override
  String get updateDatesFromEmpty => 'Choose start date';

  @override
  String get updateDatesUntilEmpty => 'Choose end date';

  @override
  String get updateDatesArriveLabel => 'It must arrive';

  @override
  String updateDatesByValue(String when) {
    return 'By $when';
  }

  @override
  String get updateDatesSave => 'Save the new dates';

  @override
  String get updateParcelToFit => 'Update my parcel to fit';

  @override
  String get updateParcelOffersNote =>
      'Any offer you already sent for this parcel is withdrawn.';

  @override
  String get updateParcelPriceStays =>
      'Your price stays the same. No extra charge.';

  @override
  String updateParcelHandOver(String pickupCity, String deliveryCity) {
    return 'You hand the parcel over in $pickupCity, and your recipient collects it in $deliveryCity.';
  }

  @override
  String get updateParcelConfirm => 'Update parcel';

  @override
  String get updateParcelDone => 'Parcel updated.';

  @override
  String get updateParcelNotAllowed =>
      'This parcel can\'t be changed any more.';

  @override
  String get updateParcelStale =>
      'These changes are no longer possible. Refresh the list and try again.';

  @override
  String journeyLocalTime(String city) {
    return 'Local time in $city';
  }

  @override
  String get routeLeavesAfterArriving => 'Leaves after arriving';

  @override
  String get routeTransferOnArrival => 'On arrival';

  @override
  String get routeJourneyTime => 'Journey time';

  @override
  String get routeRecalculateAction => 'Recalculate from the arrival';

  @override
  String routeRecalculateDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Times updated on $count legs',
      one: 'Times updated on one leg',
    );
    return '$_temp0';
  }

  @override
  String get routeContinueTrip => 'Continue the trip';

  @override
  String routeTimeHere(String duration) {
    return 'Time here: $duration';
  }

  @override
  String get routeOther => 'Other';

  @override
  String get routeHoursLabel => 'Hours';

  @override
  String get routeMinutesLabel => 'Minutes';

  @override
  String get tripDetailsTitle => 'Trip details';

  @override
  String itineraryDepartureAt(String time) {
    return 'Departure at $time';
  }

  @override
  String itineraryArrivalAt(String time) {
    return 'Arrival at $time';
  }

  @override
  String itineraryFinalArrivalAt(String time) {
    return 'Final arrival at $time';
  }

  @override
  String itineraryTransferTime(String duration) {
    return 'Transfer time: $duration';
  }

  @override
  String get itineraryLocalTimes => 'Times are local to each city';

  @override
  String get itineraryStartsEarlier => 'The trip starts earlier';

  @override
  String get itineraryContinuesAfter => 'The trip continues after';

  @override
  String get itineraryParcelPickup => 'Your parcel boards here';

  @override
  String get itineraryParcelDropoff => 'Your parcel gets off here';

  @override
  String get tripYourParcel => 'Your parcel';

  @override
  String get postingPaymentTitle => 'Payment needed';

  @override
  String get postingPaymentFullPriceNote =>
      'This is the full price, paid now. It is refunded in full if nobody takes your parcel or if you cancel before a traveler accepts.';

  @override
  String get postingPaymentNoneTitle => 'Nothing to pay';

  @override
  String get postingPaymentNoneBody =>
      'There is no payment to make for this request.';

  @override
  String postingPaymentPayAction(String amount) {
    return 'Pay $amount to post';
  }

  @override
  String get postingPaymentPayActionGeneric => 'Pay to post';

  @override
  String get requestFixedPriceCaption =>
      'This is the fixed price you paid when you posted.';

  @override
  String get requestDeadlinePassedTitle => 'No one took it in time';

  @override
  String requestDeadlineAutoRefund(String date) {
    return 'If you do nothing, we refund you on $date.';
  }

  @override
  String get requestExtendDeadlineAction => 'Keep looking';

  @override
  String get requestFullRefundAction => 'Get a full refund';

  @override
  String get requestRefundConfirmTitle => 'Get a full refund?';

  @override
  String requestRefundConfirmBody(String amount) {
    return 'You’ll get $amount back, including any paid Boost. Card refunds are automatic. Wassla handles dinar refunds.';
  }

  @override
  String get payResultPaymentCoversTotal =>
      'You’ve paid the full delivery price. You can pay separately for an optional Boost.';

  @override
  String get payResultPaymentNext =>
      'Find a traveler going your way and ask them to carry it.';

  @override
  String get offerPaymentCurrencyTitle =>
      'You can\'t be paid in this currency yet';

  @override
  String get offerPaymentCurrencyTraveler =>
      'This parcel was paid in a currency you can\'t be paid in yet. You can carry it once you can be paid in that currency: add it in your payout methods.';

  @override
  String get offerPaymentCurrencySender =>
      'This traveler can\'t be paid in the currency you paid in. Choose another traveler.';

  @override
  String offerTravelerHeading(String name) {
    return '$name asks you to carry this parcel';
  }

  @override
  String discoveryAskToCarry(String name) {
    return 'Ask $name to carry it';
  }

  @override
  String get situationPaymentNeeded => 'Payment needed';

  @override
  String get situationRecipientNeeded => 'Add who receives the parcel';

  @override
  String get situationWaitingSenderPayment =>
      'Waiting for the sender’s payment';

  @override
  String get situationWaitingRecipient =>
      'Waiting for the recipient\'s details';

  @override
  String get situationReadyForPickup => 'Ready for pickup';

  @override
  String situationMeetTraveler(String name) {
    return 'Meet $name and hand over your parcel';
  }

  @override
  String get situationToCollect => 'Ready to collect';

  @override
  String situationCollectFrom(String name) {
    return 'Collect $name\'s parcel';
  }

  @override
  String get situationOnTheWay => 'Collected and on its way';

  @override
  String get situationHandToRecipient =>
      'Let the recipient check the parcel, then enter their code';

  @override
  String get situationInYourCare => 'In your care';

  @override
  String get situationCompleted => 'Completed';

  @override
  String get situationDelivered => 'Delivered';

  @override
  String get situationDeliveredPayoutPending =>
      'Delivered · paid out after the protection period';

  @override
  String get situationProblemReported => 'Under review';

  @override
  String get situationClosed => 'Closed';

  @override
  String get nextActionPay => 'Pay the balance';

  @override
  String get nextActionAddRecipient => 'Add recipient';

  @override
  String get nextActionShowPickupCode => 'Pickup code';

  @override
  String get nextActionConfirmCollection => 'Confirm collection';

  @override
  String get nextActionShowDeliveryCode => 'Delivery code';

  @override
  String get nextActionConfirmDelivery => 'Confirm delivery';

  @override
  String get nextActionViewIssue => 'View problem';

  @override
  String get nextActionRate => 'Leave a review';

  @override
  String get parcelFallbackName => 'Parcel';

  @override
  String get perspectiveSending => 'Sending';

  @override
  String get perspectiveCarrying => 'Carrying';

  @override
  String get profileButtonLabel => 'Profile';

  @override
  String get homeNeedsAttention => 'Needs your attention';

  @override
  String homeViewAllAttention(int count) {
    return 'View all ($count)';
  }

  @override
  String get homeSendParcelHint => 'Find someone to carry it';

  @override
  String get homeTravelAction => 'I\'m traveling';

  @override
  String get homeTravelHint => 'Earn on your next trip';

  @override
  String get homePayToPublish => 'Pay to publish';

  @override
  String get homeDeadlinePassedSituation => 'Your parcel passed its deadline';

  @override
  String get homeDeadlinePassedAction => 'Extend or get a refund';

  @override
  String homeCounterparty(String name) {
    return 'With $name';
  }

  @override
  String homeTripParcelsToCollect(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels to collect',
      one: '1 parcel to collect',
    );
    return '$_temp0';
  }

  @override
  String get navParcels => 'My parcels';

  @override
  String get navTrips => 'My trips';

  @override
  String get guestParcelsTitle => 'Your parcels appear here';

  @override
  String get guestParcelsBody => 'Sign in to follow the parcels you send.';

  @override
  String get guestTripsTitle => 'Your trips appear here';

  @override
  String get guestTripsBody =>
      'Sign in to post trips and follow the parcels you carry.';

  @override
  String get parcelsEmptyTitle => 'Send your first parcel';

  @override
  String get parcelsEmptyBody =>
      'Post a parcel and find a traveler already going that way.';

  @override
  String get parcelsHistoryEmptyBody =>
      'Completed, cancelled and expired parcels stay here.';

  @override
  String get listHistoryEmptyTitle => 'No history yet';

  @override
  String get tripsEmptyTitle => 'Post your next trip';

  @override
  String get tripsEmptyBody =>
      'Tell us where you are going and what you can carry.';

  @override
  String get tripsHistoryEmptyBody => 'Finished trips stay here.';

  @override
  String get parcelStatusDeadlinePassed => 'Deadline passed';

  @override
  String parcelStatusWaitingForAnswer(String name) {
    return 'Waiting for $name to answer';
  }

  @override
  String get parcelActionExtendOrRefund => 'Extend or refund';

  @override
  String parcelCardTraveler(String name) {
    return 'Traveler: $name';
  }

  @override
  String tripCardBooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels booked',
      one: '1 parcel booked',
    );
    return '$_temp0';
  }

  @override
  String tripCardInCare(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count in your care',
      one: '1 in your care',
    );
    return '$_temp0';
  }

  @override
  String tripCardAsksWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count replies waiting',
      one: '1 reply waiting',
    );
    return '$_temp0';
  }

  @override
  String get tripNeedsIdentityCheck => 'Identity check needed';

  @override
  String get tripNeedsFlightTicket => 'Flight ticket needed';

  @override
  String get tripNeedsFerryTicket => 'Ferry ticket needed';

  @override
  String get tripsUnlinkedParcelsTitle => 'Parcels you carry without a trip';

  @override
  String get tripTabOffers => 'Requests';

  @override
  String get tripTabDetails => 'Trip details';

  @override
  String get tripYouWillEarn => 'You\'ll earn';

  @override
  String tripParcelsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels',
      one: '1 parcel',
      zero: 'No parcels yet',
    );
    return '$_temp0';
  }

  @override
  String tripCollectedCount(int count) {
    return '$count collected';
  }

  @override
  String tripDeliveredCount(int count) {
    return '$count delivered';
  }

  @override
  String get tripTellSendersTitle => 'Tell your senders where you are';

  @override
  String tripLastUpdate(String step, String when) {
    return 'Last: $step, $when';
  }

  @override
  String get tripChangeTimesTitle => 'Change my times';

  @override
  String get tripChangeTimesSubtitle => 'We tell the senders it touches';

  @override
  String get tripPauseRowSubtitle => 'Your paid parcels carry on';

  @override
  String get tripGroupAwaitingConfirmation => 'Awaiting confirmation';

  @override
  String get tripGroupDelivered => 'Delivered';

  @override
  String tripGroupHeader(String label, int count) {
    return '$label · $count';
  }

  @override
  String get tripDeliveriesStopEmpty => 'No deliveries at this stop.';

  @override
  String get tripStopAll => 'All';

  @override
  String tripDeliveryFrom(String name) {
    return 'From $name';
  }

  @override
  String get tripOffersCompatibleTitle => 'Parcels you could carry';

  @override
  String tripProgressInCare(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels are in your care.',
      one: '1 parcel is in your care.',
      zero: 'No parcels are in your care.',
    );
    return '$_temp0';
  }

  @override
  String get journeyStatusPaused => 'Paused';

  @override
  String parcelContextSender(String name) {
    return 'Sender: $name';
  }

  @override
  String get dealViewTrip => 'View trip';

  @override
  String dealDeliveryConfirmationOpensAt(String time) {
    return 'Delivery confirmation opens at $time';
  }

  @override
  String get dealAwaitingTravelerUpdate =>
      'Awaiting an update from your traveler';

  @override
  String get dealExplainPay =>
      'Pay the remaining balance to confirm this delivery.';

  @override
  String get dealExplainMeetTraveler =>
      'Show your pickup code only when you hand over the parcel.';

  @override
  String get dealExplainInTransit => 'The parcel is with the traveler.';

  @override
  String get dealExplainLocked =>
      'Pickup is confirmed. The delivery code unlocks 30 minutes after pickup.';

  @override
  String get dealExplainCarrying =>
      'Keep the parcel with you until the recipient’s code is accepted.';

  @override
  String get dealExplainCompleted => 'This delivery is complete.';

  @override
  String get dealExplainClosed => 'This delivery is closed.';

  @override
  String get dealExplainOpenProblem =>
      'A problem has been reported on this delivery. Follow it below.';

  @override
  String get dealHavingProblem => 'Something wrong?';

  @override
  String get recipientSectionTitle => 'Recipient';

  @override
  String requestBookedWith(String name) {
    return 'Booked with $name';
  }

  @override
  String get requestOpenExplain => 'Your parcel is posted.';

  @override
  String get requestBookedExplain =>
      'Your payment is protected. Follow the delivery for pickup, transit and delivery updates.';

  @override
  String get requestOpenTitle => 'Looking for a traveler';

  @override
  String get offerSenderTitle => 'Your request';

  @override
  String offerWaitingForAnswer(String name) {
    return 'Waiting for $name to answer';
  }

  @override
  String get offerYouEarn => 'You earn';

  @override
  String get offerYouPaid => 'You paid';

  @override
  String get offerAcceptedTitle => 'Booked.';

  @override
  String get offerIdentityTitle => 'Complete your identity check';

  @override
  String get offerIdentityTraveler =>
      'Your identity check is no longer valid, so this request can\'t be accepted. Complete it to continue.';

  @override
  String get offerHistoryTitle => 'History';

  @override
  String get offerHistoryRequestSent => 'Request sent';

  @override
  String get publishedTitle => 'Your parcel is published';

  @override
  String get publishedBody => 'It is now visible to travelers on this route.';

  @override
  String get publishedViewParcelAction => 'View my parcel';

  @override
  String get paymentSummaryAlreadyPaid => 'Already paid';

  @override
  String get paymentExpiredTitle => 'This payment expired';

  @override
  String get paymentExpiredBody =>
      'This payment is no longer open. Nothing was charged.';

  @override
  String get paymentRefundPendingBody =>
      'Your refund is being processed. It will go back to your original payment method.';

  @override
  String get paymentRefundedBody => 'This payment has been refunded.';

  @override
  String get situationWaitingSenderRecipient =>
      'Waiting for the sender to add the recipient';

  @override
  String pickupSenderInstruction(String name) {
    return 'Only when $name is holding the parcel.';
  }

  @override
  String pickupTravelerInstruction(String name) {
    return '$name has it on the phone. Type it here.';
  }

  @override
  String get pickupCollectedTitle => 'Parcel collected';

  @override
  String get pickupCollectedTravelerBody => 'This parcel is now in your care.';

  @override
  String pickupCollectedDeliveryFrom(String time) {
    return 'You can confirm delivery from $time';
  }

  @override
  String get pickupCollectedSenderBody =>
      'Your recipient will get the delivery code by email.';

  @override
  String get handoverBackToTripAction => 'Back to my trip';

  @override
  String get handoverViewDeliveryAction => 'View delivery';

  @override
  String get deliveryConfirmedBody => 'The parcel is with its recipient.';

  @override
  String deliveryPayoutAfterProtection(String when) {
    return 'Yours on $when, after 48 hours of protection, if no problem is reported.';
  }

  @override
  String get deliveryPayoutAfterProtectionPending =>
      'Yours after 48 hours of protection, if no problem is reported.';

  @override
  String get chatMenuTitle => 'Conversation options';

  @override
  String get chatViewDelivery => 'View delivery';

  @override
  String get chatViewOffer => 'View offer';

  @override
  String get chatViewProfile => 'View profile';

  @override
  String get chatReportPersonTitle => 'Report this person';

  @override
  String get chatGetHelp => 'Get help with this delivery';

  @override
  String get chatNoPublicProfile =>
      'This person has not shared a public profile.';

  @override
  String get chatReportUnavailable =>
      'There is no message from this person to report yet.';

  @override
  String get notificationActionNeeded => 'Action needed';

  @override
  String get profileNoReviewsYet => 'No reviews yet';

  @override
  String get profileRatingsAndReviews => 'My reviews';

  @override
  String get profileEarnings => 'My earnings';

  @override
  String get profilePublicAndRoutes => 'What others see';

  @override
  String get identityNotVerified => 'Identity not verified';

  @override
  String usualRoutePair(String origin, String destination) {
    return '$origin ↔ $destination';
  }

  @override
  String get publicHiddenEffect =>
      'While your profile is off, people cannot find you in discovery, open your public profile, or follow your routes. Deliveries you are part of are not affected.';

  @override
  String get earningsTitle => 'Your money';

  @override
  String get earningsExpected => 'For parcels you carry now';

  @override
  String get earningsExpectedNote => 'Not earned yet';

  @override
  String get ratingScreenTitle => 'Review';

  @override
  String get ratingReviewSubmitted => 'Review submitted';

  @override
  String get ratingSubmittedBlindBody =>
      'Thank you. It becomes visible when the other person has reviewed too or the review window closes.';

  @override
  String findTravelersAskSent(String name, String deadline) {
    return 'Request sent · Waiting for $name to answer by $deadline';
  }

  @override
  String findTravelersAskSentNoDeadline(String name) {
    return 'Request sent · Waiting for $name to answer';
  }

  @override
  String get tripPublishChecklistTitle => 'Finish your trip';

  @override
  String get tripPublishChecklistBody =>
      'Your trip is saved. Complete these steps, then publish it.';

  @override
  String get tripAutoPublishTitle => 'Go live automatically';

  @override
  String get tripAutoPublishOn =>
      'As soon as every check is approved, senders can see your trip. We\'ll tell you.';

  @override
  String get tripAutoPublishOff =>
      'You publish it yourself once every check is approved.';

  @override
  String get tripAutoPublishChecklistBody =>
      'Your trip is saved. Once these steps are approved, it goes live by itself.';

  @override
  String get tripPublishTripDetails => 'Trip details';

  @override
  String get tripPublishDone => 'Done';

  @override
  String get tripPublishIdentityCheck => 'Identity check';

  @override
  String get tripPublishTicketAction => 'Open ticket';

  @override
  String get tripPublishedTitle => 'Your trip is published';

  @override
  String get tripPublishedBody =>
      'Senders on this route can now find you and ask you to carry their parcel.';

  @override
  String get tripPublishedManage => 'Manage my trip';

  @override
  String get deliveryHelpLost => 'It’s lost';

  @override
  String get deliveryHelpLate => 'It’s late';

  @override
  String get deliveryHelpDisputeSubtitle => 'The money stops while we check';

  @override
  String get deliveryHelpCancelSubtitle => 'See what you get back first';

  @override
  String deliveryHelpReportPersonNamed(String name) {
    return 'Report $name';
  }

  @override
  String get deliveryHelpReportPersonSubtitle => 'For your safety';

  @override
  String get deliveryHelpNothing =>
      'There is nothing to report on this delivery right now.';

  @override
  String get problemReportedTitle => 'Problem reported';

  @override
  String get problemReportedBody => 'Your report has been received.';

  @override
  String get problemStatusLabel => 'Status';

  @override
  String get problemConfirmationNote =>
      'You can follow this report on the delivery.';

  @override
  String get problemBackToDelivery => 'Back to the delivery';

  @override
  String get disputeCaseReference => 'Case reference';

  @override
  String get disputeViewDelivery => 'View delivery';

  @override
  String get disputeWhatHappensNext => 'What happens next';

  @override
  String get disputeNextOpen =>
      'Wassla has received this dispute. It has not been reviewed yet.';

  @override
  String get disputeNextAwaitingEvidence =>
      'Wassla needs more information. Add a note or photo evidence below.';

  @override
  String get disputeNextUnderReview =>
      'Wassla is reviewing the information from both sides.';

  @override
  String get disputeNextResolved =>
      'Wassla has made a decision. See the decision and amounts below.';

  @override
  String get disputeNextClosed => 'This dispute is closed.';

  @override
  String get disputeNextUnknown => 'There is no new update yet.';

  @override
  String get disputeRequiredActions => 'Required actions';

  @override
  String get disputeActionAddEvidence =>
      'Add the information Wassla asked for below.';

  @override
  String get disputeNoActionNeeded => 'No action is needed from you right now.';

  @override
  String get disputeDecidedTitle => 'Decision made';

  @override
  String get disputeDecisionNotReceipt =>
      'This is Wassla\'s decision. It does not confirm that the money has already reached you; check your payment method for its status.';

  @override
  String get disputeNotAllowedReportHint =>
      'You can still report a problem to Wassla or contact support.';

  @override
  String get disputeExistingBody =>
      'You already have a dispute on this delivery.';

  @override
  String get parcelProducts => 'Products';

  @override
  String get parcelQuantity => 'Quantity';

  @override
  String get parcelLineWeight => 'Total weight';

  @override
  String get parcelLineValue => 'Total value';

  @override
  String get parcelLineTotalsHelp =>
      'Weight and value cover all units in this line.';

  @override
  String get parcelProductDescription => 'Product description (optional)';

  @override
  String get parcelProductDescriptionHint => 'e.g. Blue cotton shirt';

  @override
  String get parcelChooseCategory => 'Choose a category';

  @override
  String get parcelChooseSubcategory => 'Choose a type';

  @override
  String get parcelAddProduct => 'Add another item';

  @override
  String get parcelRemoveProduct => 'Remove product';

  @override
  String get parcelChangeProduct => 'Change product';

  @override
  String get parcelCategoryUnavailable =>
      'This category is no longer available. Choose another.';

  @override
  String get parcelMedicineWarning =>
      'Medicine: check the original packaging, prescription and destination restrictions.';

  @override
  String get parcelPerfumesWarning =>
      'Perfumes are flammable liquids. Check the carrier\'s restrictions.';

  @override
  String get parcelApprovalNotice =>
      'Wassla reviews this parcel after payment and before it is published. If it is rejected, you get a full refund.';

  @override
  String get parcelApprovalPostPaymentBody =>
      'Wassla checks this parcel before publishing it. If it is declined, you get a full refund.';

  @override
  String get parcelAwaitingApproval => 'Awaiting approval';

  @override
  String get parcelRejected => 'Rejected';

  @override
  String get parcelRejectedTitle => 'This parcel was declined';

  @override
  String get parcelRejectedBody =>
      'Wassla couldn\'t approve it, so it wasn\'t published and travelers can\'t see it.';

  @override
  String get parcelRefundPending => 'Refund pending';

  @override
  String get parcelRefunded => 'Refunded';

  @override
  String get parcelQuantityRange => 'Enter a whole number from 1 to 999';

  @override
  String get parcelLineValueRange => 'Enter an amount up to €1,000,000';

  @override
  String get parcelTotalWeightExceeded =>
      'The total weight of all products cannot exceed 100 kg.';

  @override
  String get parcelTotalValueExceeded =>
      'The total value of all products cannot exceed €1,000,000.';

  @override
  String get parcelEnvelopeOnce =>
      'Only one envelope can be declared per parcel.';

  @override
  String parcelEnvelopeWeight(String weight) {
    return 'Envelope weight: $weight';
  }

  @override
  String get parcelProofRequired =>
      'Upload the required proof for this product.';

  @override
  String get parcelOptionalType => 'Optional: choose a type';

  @override
  String get parcelProofPrivacy => 'Visible to Wassla reviewers only';

  @override
  String get parcelProofFormatRule => 'JPEG, PNG or PDF, up to 10 MB.';

  @override
  String get parcelProofChooseFile => 'Choose file';

  @override
  String get parcelProofReplace => 'Replace';

  @override
  String get parcelProofTakePhoto => 'Take a photo';

  @override
  String get parcelProofUploading => 'Uploading your proof…';

  @override
  String get parcelProofReady => 'Proof added';

  @override
  String get parcelProofUploadFailed => 'The proof didn’t upload. Try again.';

  @override
  String get parcelProofTooLarge =>
      'That file is over 10 MB. Choose a smaller one.';

  @override
  String get parcelProofTypeNotAllowed =>
      'Choose a JPEG or PNG photo, or a plain PDF, then upload it again.';

  @override
  String get parcelProofOneFile => 'Send one file at a time.';

  @override
  String get parcelProofPickFailed => 'We couldn’t open that. Try again.';

  @override
  String get splashTagline => 'Someone is already going there.';

  @override
  String get benefitsExampleParcel => 'Two T-shirts';

  @override
  String get benefitsExampleFrom => 'Jijel';

  @override
  String get benefitsExampleTo => 'Paris';

  @override
  String benefitsExampleEarn(String amount) {
    return 'Earn $amount';
  }

  @override
  String get actionSkip => 'Skip';

  @override
  String get parcelRailPosted => 'Posted';

  @override
  String get parcelRailTravelerFound => 'Traveler found';

  @override
  String get parcelRailSearching => 'Searching';

  @override
  String get parcelRailOnTheWay => 'On the way';

  @override
  String get parcelRailDelivered => 'Delivered';

  @override
  String get parcelNoTravelerYet => 'No traveler yet';

  @override
  String get parcelActionFollow => 'Follow';

  @override
  String get homeQuestion => 'Where is your parcel going?';

  @override
  String get homeHowPostTitle => 'Post and pay';

  @override
  String get homeHowPostBody => 'Your money is held, not sent to the traveler.';

  @override
  String get homeHowCarryTitle => 'A verified traveler carries it';

  @override
  String get homeHowCarryBody => 'You see each step of the trip.';

  @override
  String get homeHowCodeTitle => 'A code confirms delivery';

  @override
  String get homeHowCodeBody =>
      'The recipient checks the parcel and gives the code. Then the traveler hands it over and is paid 48 hours later.';

  @override
  String get homeParcelOnItsWay => 'Your parcel is on its way';

  @override
  String homeParcelNamedOnItsWay(String name) {
    return '$name, on its way';
  }

  @override
  String homeTripLeaves(String name, String time) {
    return '$name leaves at $time';
  }

  @override
  String homeTripLeavesOn(String name, String day, String time) {
    return '$name leaves on $day at $time';
  }

  @override
  String homeTripArrives(String mode, String name, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name lands about $time',
      'other': '$name arrives about $time',
    });
    return '$_temp0';
  }

  @override
  String homeTripArrivesOn(String mode, String name, String day, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name lands on $day, about $time',
      'other': '$name arrives on $day, about $time',
    });
    return '$_temp0';
  }

  @override
  String homeTripDue(String time) {
    return 'Arrival was planned for $time';
  }

  @override
  String homeTripThere(String name, String city) {
    return '$name is in $city';
  }

  @override
  String homeYouTravel(String mode, String city) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'You’re flying to $city',
      'other': 'You’re on your way to $city',
    });
    return '$_temp0';
  }

  @override
  String homeYourTrip(String city) {
    return 'Your trip to $city';
  }

  @override
  String homeYouAreIn(String city) {
    return 'You’re in $city';
  }

  @override
  String homeYouLeave(String time) {
    return 'Leaving today at $time';
  }

  @override
  String homeYouLeaveOn(String day, String time) {
    return 'Leaving on $day at $time';
  }

  @override
  String homeYouArrive(String mode, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Landing about $time',
      'other': 'Arriving about $time',
    });
    return '$_temp0';
  }

  @override
  String homeYouArriveOn(String mode, String day, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Landing on $day, about $time',
      'other': 'Arriving on $day, about $time',
    });
    return '$_temp0';
  }

  @override
  String get homeWhatsNext => 'What’s next';

  @override
  String get homePressWhenLanded => 'Press when you land';

  @override
  String get homePressWhenArrived => 'Press when you arrive';

  @override
  String get homePressWhenBoarded => 'Press when you’re on board';

  @override
  String get homePressWhenLeft => 'Press when you leave';

  @override
  String get homePressWhenAtPort => 'Press when you’re at the port';

  @override
  String homeWeTellSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'We tell your $count senders',
      one: 'We tell your sender',
    );
    return '$_temp0';
  }

  @override
  String homeParcelsToGive(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels to give',
      one: '1 parcel to give',
    );
    return '$_temp0';
  }

  @override
  String homeParcelsToGiveIn(String city) {
    return 'In $city';
  }

  @override
  String get homeIveLanded => 'I’ve landed';

  @override
  String get homeIveArrived => 'I’ve arrived';

  @override
  String get homeImOnBoard => 'I’m on board';

  @override
  String get homeIveLeft => 'I’ve left';

  @override
  String get homeImAtPort => 'I’m at the port';

  @override
  String get authSignUpTitle => 'Create an account';

  @override
  String authVerifySent(String email) {
    return 'We sent a six-digit code to $email.';
  }

  @override
  String get notificationsEarlier => 'Earlier';

  @override
  String get notificationSeeAndReply => 'See and reply';

  @override
  String get notificationSeeIt => 'See it';

  @override
  String notificationYouEarn(String amount) {
    return 'You earn $amount';
  }

  @override
  String notificationToday(String time) {
    return 'Today, $time';
  }

  @override
  String personAsk(Object name) {
    return 'Ask $name';
  }

  @override
  String personSeeAllReviews(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'See all $count reviews',
      one: 'See the review',
    );
    return '$_temp0';
  }

  @override
  String get publicTitleOn => 'People can find you';

  @override
  String get publicTitleOff => 'People can’t find you';

  @override
  String get publicShownBody =>
      'Others see your first name, photo, reviews and deliveries, whether your identity is verified, the month you joined and these trips.';

  @override
  String get publicNeverBody =>
      'Your last name, contact details and exact place.';

  @override
  String get publicPreviewAction => 'See what others see';

  @override
  String alertsWatchingTitle(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'We’re watching $count routes',
      one: 'We’re watching 1 route',
    );
    return '$_temp0';
  }

  @override
  String get alertWatchAnother => 'Watch another trip';

  @override
  String get requestWhereWhenTitle => 'Where and when?';

  @override
  String get requestFromLabel => 'From';

  @override
  String get requestToLabel => 'To';

  @override
  String get requestReadyQuestion => 'When is it ready?';

  @override
  String get requestReadyToday => 'Ready today';

  @override
  String get requestReadyTomorrow => 'Ready tomorrow';

  @override
  String requestReadyOn(String date) {
    return 'Ready $date';
  }

  @override
  String requestTimeSpan(String from, String to) {
    return '$from to $to';
  }

  @override
  String requestDateSpan(String from, String to) {
    return '$from to $to';
  }

  @override
  String requestReadyUntilShort(String when) {
    return 'Until $when';
  }

  @override
  String get requestMustArrive => 'It must arrive';

  @override
  String requestArriveBy(String when) {
    return 'By $when';
  }

  @override
  String get requestCityOnlyNote =>
      'Until a traveler says yes, others only see the city.';

  @override
  String get requestTypesTitle => 'What’s inside?';

  @override
  String get requestItemTitle => 'Your parcel';

  @override
  String get requestItemPhotoAdd => 'Add a photo';

  @override
  String get requestFactWeight => 'weight';

  @override
  String get requestFactWorth => 'worth';

  @override
  String get requestFactItems => 'items';

  @override
  String get requestEditItem => 'Edit this item';

  @override
  String get requestAddNote => 'Add a note for the traveler';

  @override
  String get requestSizeTitle => 'How big is it?';

  @override
  String get requestSizeSubtitle => 'Once it’s packed.';

  @override
  String get requestFragileHelp => 'Travelers will see this';

  @override
  String requestTicksLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more to tick',
      one: '1 more to tick',
    );
    return '$_temp0';
  }

  @override
  String get requestDetails => 'Details';

  @override
  String get payStoryYouPay => 'You pay';

  @override
  String get payStoryWeHold => 'We hold it';

  @override
  String get payStoryDelivered => 'It’s delivered';

  @override
  String get payStoryPaidLater => 'Traveler paid 48 h after delivery.';

  @override
  String get payStoryRefund => 'No traveler? You get it all back.';

  @override
  String get guestPaymentHint => 'By link, no account needed';

  @override
  String get boostAddTitle => 'Add a Boost?';

  @override
  String get boostRaiseTitle => 'Raise your Boost?';

  @override
  String get boostOnlyUp =>
      'Once paid, it can only go up. If no one takes your parcel, you get it back.';

  @override
  String get boostAsSoonAsYouPay =>
      'Travelers see your parcel first as soon as you pay.';

  @override
  String boostGoesUp(String from, String to) {
    return 'Your Boost goes from $from to $to.';
  }

  @override
  String get boostPaidTitle => 'Your parcel is first';

  @override
  String get boostPaidBody => 'Travelers see your parcel before other parcels.';

  @override
  String get boostIfNoOne => 'If no one takes it';

  @override
  String get boostYouGetItBack => 'You get it back';

  @override
  String get boostSeeParcel => 'See my parcel';

  @override
  String get requestFindTraveler => 'Find a traveler';

  @override
  String requestFromDay(String day) {
    return 'From $day';
  }

  @override
  String requestByDay(String day) {
    return 'By $day';
  }

  @override
  String requestHeld(String amount) {
    return '$amount held by Wassla';
  }

  @override
  String get boostSeenFirst => 'Be seen first';

  @override
  String get boostSeenFirstNow => 'Seen first';

  @override
  String requestIfNoOne(String day, String amount) {
    return 'No one by $day? Extend it or get $amount back. If you do nothing, we refund you.';
  }

  @override
  String requestIfNoOnePlain(String day) {
    return 'No one by $day? Extend it or get your money back.';
  }

  @override
  String get parcelApprovalTitle => 'Wassla is checking';

  @override
  String requestHadToArriveBy(String day) {
    return 'It had to arrive by $day. What now?';
  }

  @override
  String requestGetAmountBack(String amount) {
    return 'Get my $amount back';
  }

  @override
  String get requestAllOfIt => 'All of it';

  @override
  String get requestKeepLookingHint => 'New date, same price';

  @override
  String get boostKeptOrRefunded =>
      'Your Boost stays if you keep looking, and comes back with a refund.';

  @override
  String offerSaidYes(String name) {
    return '$name said yes';
  }

  @override
  String get offerYes => 'Yes, I’ll take it';

  @override
  String get offerNo => 'No';

  @override
  String offerCollectIn(String place) {
    return 'Collect in $place';
  }

  @override
  String offerDeliverIn(String place) {
    return 'Deliver in $place';
  }

  @override
  String get offerAlreadyPaid => 'Already paid';

  @override
  String findTravelersCanTakeIt(String name) {
    return '$name can take it';
  }

  @override
  String findTravelersAsk(String name) {
    return 'Ask $name';
  }

  @override
  String get findTravelersAlso => 'Also possible';

  @override
  String get findTravelersSort => 'Sort';

  @override
  String findTravelersYouNeed(String weight) {
    return 'You need $weight kg';
  }

  @override
  String get findTravelersRoomTitle => 'Room for your parcel';

  @override
  String get parcelsNow => 'Now';

  @override
  String get parcelsFinished => 'Finished';

  @override
  String get parcelsSeeAllTravelers => 'See all travelers';

  @override
  String get parcelNotPaidYet => 'Not paid yet, so no one sees it';

  @override
  String get parcelPayToPost => 'Pay to post it';

  @override
  String parcelDeliverBy(String day) {
    return 'Deliver by $day';
  }

  @override
  String parcelMeetBy(String time) {
    return 'Meet by $time';
  }

  @override
  String get parcelActionFindTravelers => 'Find travelers';

  @override
  String get dealTheTraveler => 'the traveler';

  @override
  String get dealTheSender => 'the sender';

  @override
  String get dealTheRecipient => 'the recipient';

  @override
  String get dealYourTraveler => 'Your traveler';

  @override
  String get dealYourSender => 'Sender';

  @override
  String get dealDetails => 'Details';

  @override
  String get dealRailPaid => 'Paid';

  @override
  String get dealRailPickedUp => 'Picked up';

  @override
  String dealRailPaidBy(String name) {
    return 'Paid by $name';
  }

  @override
  String get dealRailMoneyToYou => 'Money to you';

  @override
  String dealRecipientReceives(String name) {
    return '$name receives it';
  }

  @override
  String get dealYouGet => 'You get';

  @override
  String dealYouGetOn(String when) {
    return 'On $when, if no problem is reported.';
  }

  @override
  String get dealSenderHeldCaption =>
      'We hold it until at least 48 hours after delivery.';

  @override
  String dealPayoutPaidOn(String when) {
    return 'Paid on $when.';
  }

  @override
  String get dealYourTrip => 'Your trip';

  @override
  String get dealTheParcel => 'The parcel';

  @override
  String get dealTheParcelSubtitle => 'What\'s inside, handover details';

  @override
  String get dealAllSteps => 'All the steps';

  @override
  String get dealAllStepsSubtitle => 'With their dates';

  @override
  String get wayMapOpen => 'See the route on the map';

  @override
  String wayMapHow(String name) {
    return 'We work this out from what $name tells us. It isn’t GPS.';
  }

  @override
  String get wayMapHowYou =>
      'We work this out from what you confirm. It isn’t GPS.';

  @override
  String wayWhenTime(String time) {
    return 'at $time';
  }

  @override
  String wayWhenDate(String date, String time) {
    return 'on $date at $time';
  }

  @override
  String wayHasParcel(String name) {
    return '$name has your parcel';
  }

  @override
  String wayBoarded(String name) {
    return '$name is on the plane';
  }

  @override
  String wayLate(String name) {
    return '$name is running late';
  }

  @override
  String wayAskLeft(String mode, String name) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Has $name left?',
      'drive': 'Has $name left?',
      'sea': 'Has $name left?',
      'other': 'Has $name left?',
    });
    return '$_temp0';
  }

  @override
  String wayAskArrived(String mode, String name) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Has $name landed?',
      'drive': 'Has $name arrived?',
      'sea': 'Has $name arrived?',
      'other': 'Has $name arrived?',
    });
    return '$_temp0';
  }

  @override
  String wayWaitingConfirm(String name) {
    return 'Waiting for $name to confirm';
  }

  @override
  String wayArrived(String name, String city) {
    return '$name is in $city';
  }

  @override
  String wayNext(String name, String recipient) {
    return 'Next: $name meets $recipient';
  }

  @override
  String wayLeaves(String mode, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Nothing to do. The flight leaves $when.',
      'drive': 'Nothing to do. The drive starts $when.',
      'sea': 'Nothing to do. The ferry leaves $when.',
      'other': 'Nothing to do. The drive starts $when.',
    });
    return '$_temp0';
  }

  @override
  String wayMoving(String mode, String city) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Flying to $city',
      'drive': 'On the road to $city',
      'sea': 'Sailing to $city',
      'other': 'On the road to $city',
    });
    return '$_temp0';
  }

  @override
  String wayUntil(String time) {
    return 'Nothing to do until about $time.';
  }

  @override
  String wayLeg(String city, int part, int total) {
    return 'Part $part of $total, then on to $city';
  }

  @override
  String get wayYouHaveParcel => 'You have the parcel';

  @override
  String get wayYouBoarded => 'You’re on the plane';

  @override
  String get wayYouLate => 'You’re running late';

  @override
  String get wayYouAskLeft => 'Have you left?';

  @override
  String wayYouAskArrived(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Have you landed?',
      'drive': 'Have you arrived?',
      'sea': 'Have you arrived?',
      'other': 'Have you arrived?',
    });
    return '$_temp0';
  }

  @override
  String get wayYouConfirm => 'Confirm it on your trip';

  @override
  String wayYouArrived(String city) {
    return 'You’re in $city';
  }

  @override
  String wayYouNext(String recipient) {
    return 'Next: meet $recipient';
  }

  @override
  String get wayChipPicked => 'Picked up';

  @override
  String get wayChipBoarded => 'On board';

  @override
  String wayChipMoving(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'In the air',
      'drive': 'On the road',
      'sea': 'At sea',
      'other': 'On the road',
    });
    return '$_temp0';
  }

  @override
  String get wayChipLate => 'Late';

  @override
  String get wayChipWaiting => 'Waiting for news';

  @override
  String wayChipArrived(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Landed',
      'drive': 'Arrived',
      'sea': 'Arrived',
      'other': 'Arrived',
    });
    return '$_temp0';
  }

  @override
  String wayCodeOf(String name) {
    return '$name’s secret code';
  }

  @override
  String get wayCodeOfRecipient => 'The recipient’s secret code';

  @override
  String get wayCodeAtDelivery => 'Shown at delivery';

  @override
  String get wayCodeAsk => 'Ask for it at delivery';

  @override
  String wayCodeOpens(String time) {
    return 'Opens at $time, for safety';
  }

  @override
  String readyGive(String name) {
    return 'Give it to $name';
  }

  @override
  String readyWindow(String date, String from, String to) {
    return '$date, $from to $to';
  }

  @override
  String get readyToday => 'Today';

  @override
  String get readyAgreeTime => 'No time agreed yet';

  @override
  String get readyAgreePlace => 'Agree the exact spot too';

  @override
  String readyLeaves(String mode, String name, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name flies $when',
      'drive': '$name leaves $when',
      'sea': 'The ferry leaves $when',
      'other': '$name leaves $when',
    });
    return '$_temp0';
  }

  @override
  String readyYouLeave(String mode, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'You fly $when',
      'drive': 'You leave $when',
      'sea': 'Your ferry leaves $when',
      'other': 'You leave $when',
    });
    return '$_temp0';
  }

  @override
  String readyMoney(String amount) {
    return 'Your $amount stays with us until 48 hours after delivery.';
  }

  @override
  String readyEarn(String amount) {
    return '$amount for you, 48 hours after delivery.';
  }

  @override
  String pickupShowTo(String name) {
    return 'Show this to $name';
  }

  @override
  String pickupTurnsGreen(String name) {
    return '$name types it in. Then this page turns green.';
  }

  @override
  String pickupDoneToday(String time) {
    return 'Done today at $time';
  }

  @override
  String pickupDoneOn(String date, String time) {
    return 'Done on $date at $time';
  }

  @override
  String get pickupFollowTrip => 'Follow the trip';

  @override
  String get collectTitle => 'Is it the same?';

  @override
  String collectBody(String name) {
    return 'Open the parcel with $name and look.';
  }

  @override
  String get collectYes => 'Yes, enter the code';

  @override
  String get collectNo => 'No, it’s different';

  @override
  String collectItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'items',
      one: 'item',
    );
    return '$_temp0';
  }

  @override
  String get collectWeight => 'weight';

  @override
  String codeAskFor(String name) {
    return 'Ask $name for the code';
  }

  @override
  String codeMoreToType(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more to type',
      one: '1 more to type',
    );
    return '$_temp0';
  }

  @override
  String get arrivedTitle => 'It arrived';

  @override
  String arrivedGiven(String name, String recipient, String date, String time) {
    return '$name gave it to $recipient on $date at $time.';
  }

  @override
  String arrivedGivenTo(String recipient) {
    return 'Given to $recipient';
  }

  @override
  String arrivedHow(String name) {
    return 'How was $name?';
  }

  @override
  String arrivedWellDone(String name) {
    return 'Well done, $name';
  }

  @override
  String get arrivedWellDoneNoName => 'Well done';

  @override
  String arrivedHasIt(String recipient) {
    return '$recipient has the parcel.';
  }

  @override
  String get recipientMore => 'Phone or note, if you like';

  @override
  String scheduleNeedsNewTime(String name) {
    return '$name needs a new time';
  }

  @override
  String scheduleQuote(String words) {
    return '“$words”';
  }

  @override
  String scheduleLeaves(String name) {
    return '$name leaves';
  }

  @override
  String get scheduleArrives => 'It arrives';

  @override
  String get scheduleStillOnTime => 'Still on time for you';

  @override
  String get scheduleTooLate => 'It would arrive after your date';

  @override
  String scheduleYouNeedIt(String when) {
    return 'You need it by $when.';
  }

  @override
  String get scheduleIfYouSayNo =>
      'If you say no, the delivery stays booked. You can change your mind.';

  @override
  String disputeAbout(String parcel, String name) {
    return '$parcel, with $name';
  }

  @override
  String disputePauses(String name) {
    return 'This pauses $name’s payment while we check. A refund isn’t guaranteed.';
  }

  @override
  String get disputePausesYours =>
      'Your payment stays on pause while we check both sides.';

  @override
  String disputePossibleUntil(String deadline) {
    return 'Possible until $deadline';
  }

  @override
  String get disputeShowTitle => 'Show us what happened';

  @override
  String get disputeShowBody => 'Photos and a few words help us decide.';

  @override
  String get disputeSent => 'Sent';

  @override
  String get scheduleDeclineConfirmAction => 'Say no';

  @override
  String get routeAddStop => 'Add a stop';

  @override
  String get journeyChooseCity => 'Choose a city';

  @override
  String get journeyChooseStart => 'Choose where you start';

  @override
  String get journeyChooseEnd => 'Choose where you land';

  @override
  String get journeySwapEnds => 'Swap the two cities';

  @override
  String get journeyEarlierRoutes => 'You went here before';

  @override
  String get journeyWhenFly => 'When do you fly?';

  @override
  String get journeyWhenLeave => 'When do you leave?';

  @override
  String journeyLeaves(String city) {
    return 'Leaves $city';
  }

  @override
  String journeyLands(String city) {
    return 'Lands in $city';
  }

  @override
  String journeyArrivesIn(String city) {
    return 'Arrives in $city';
  }

  @override
  String get journeyHowLongFlight => 'How long is the flight?';

  @override
  String get journeyHowLongDrive => 'How long is the drive?';

  @override
  String get journeyHowLongSea => 'How long is the crossing?';

  @override
  String get journeyChooseDuration => 'Choose';

  @override
  String get journeyShorter => 'Half an hour less';

  @override
  String get journeyLonger => 'Half an hour more';

  @override
  String journeyHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours',
      one: '1 hour',
    );
    return '$_temp0';
  }

  @override
  String get journeyLocalTimes => 'Local time in each city.';

  @override
  String get journeyTakeAnything => 'I take anything';

  @override
  String get journeyAnyKindAnySize => 'Any kind, any size';

  @override
  String get journeyFragileToo => 'Fragile things too';

  @override
  String get journeyWeightLess => 'One kilo less';

  @override
  String get journeyWeightMore => 'One kilo more';

  @override
  String get journeyMeetInChat => 'Agree times in chat';

  @override
  String get journeyMeetTimesSet => 'Times to meet you';

  @override
  String get journeyMeetTitle => 'When can people meet you?';

  @override
  String get journeyMeetBeforeFlight => 'Before the flight';

  @override
  String get journeyMeetAfterLanding => 'After landing';

  @override
  String journeyMeetBeforeLeaving(String city) {
    return 'Before you leave $city';
  }

  @override
  String journeyMeetAfterArriving(String city) {
    return 'After you arrive in $city';
  }

  @override
  String journeyMeetHoursBefore(int count) {
    return '$count h before';
  }

  @override
  String journeyMeetForHours(int count) {
    return 'For $count h';
  }

  @override
  String journeyMeetSpan(String from, String to) {
    return '$from – $to';
  }

  @override
  String get journeyMeetEndsHourBefore => 'Ends 1 h before';

  @override
  String get journeyMeetEndsNextDay => 'Ends the next day';

  @override
  String get journeyAddNote => 'Add a note';

  @override
  String get journeyNextTicket => 'Next: a photo of your ticket';

  @override
  String get tripFindParcels => 'Find parcels';

  @override
  String get tripToday => 'Today';

  @override
  String get tripBoarding => 'Boarding';

  @override
  String get tripInTheAir => 'In the air';

  @override
  String get tripOnTheRoad => 'On the road';

  @override
  String get tripAtSea => 'At sea';

  @override
  String tripWeTellSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'We tell your $count senders.',
      one: 'We tell your sender.',
    );
    return '$_temp0';
  }

  @override
  String get tripFinishedTitle => 'Trip finished';

  @override
  String tripToCollectTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels to collect',
      one: '1 parcel to collect',
    );
    return '$_temp0';
  }

  @override
  String tripToGiveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels to give',
      one: '1 parcel to give',
    );
    return '$_temp0';
  }

  @override
  String tripYouHaveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You have $count parcels',
      one: 'You have 1 parcel',
    );
    return '$_temp0';
  }

  @override
  String get tripGoodFlight => 'Have a good flight';

  @override
  String get tripGoodTrip => 'Have a good trip';

  @override
  String tripNothingUntilLanding(String time) {
    return 'Nothing to do until you land, about $time.';
  }

  @override
  String tripNothingUntilArrival(String time) {
    return 'Nothing to do until you arrive, about $time.';
  }

  @override
  String get tripAllDelivered => 'All delivered';

  @override
  String get tripNoParcelsTitle => 'No parcels yet';

  @override
  String get tripNoParcelsBody =>
      'Senders on your way can ask you. You can also look for parcels.';

  @override
  String get tripNothingToDo => 'Nothing to do yet';

  @override
  String get tripNothingToDoBody =>
      'We tell you when a parcel is ready to collect.';

  @override
  String tripLegOf(int index, int total) {
    return 'Leg $index of $total';
  }

  @override
  String tripYouEarn(String amount) {
    return 'You earn $amount';
  }

  @override
  String tripWithPerson(String name) {
    return 'I’m with $name';
  }

  @override
  String tripGiveParcel(String parcel) {
    return 'Give $parcel';
  }

  @override
  String get tripYouHaveIt => 'You have it';

  @override
  String tripTimeAndPlace(String time, String place) {
    return '$time, $place';
  }

  @override
  String get tripPublishTicket => 'Your ticket';

  @override
  String get tripsSeeAllParcels => 'See all parcels';

  @override
  String tripHours(String from, String to) {
    return '$from to $to';
  }

  @override
  String get tripCardEmpty => 'No parcels yet';

  @override
  String get tripCardFindParcels => 'Find parcels';

  @override
  String get proofThreeThings => 'Your photo must show these 3 things.';

  @override
  String get proofShowsName => 'Your name';

  @override
  String get proofShowsFlight => 'Flight and date';

  @override
  String get proofShowsCrossing => 'Ferry and date';

  @override
  String get proofShowsAirports => 'Both airports';

  @override
  String get proofShowsPorts => 'Both ports';

  @override
  String get proofAnother => 'Take another photo';

  @override
  String get photoFromLibrary => 'Choose from my photos';

  @override
  String get proofPhotoLabel => 'The photo of your ticket';

  @override
  String kycPhotosLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Three photos to go',
      two: 'Two photos to go',
      one: 'One photo to go',
      zero: 'Your photos are ready',
    );
    return '$_temp0';
  }

  @override
  String get kycWhyShort => 'People trust a verified traveler.';

  @override
  String get kycSlotIdFront => 'ID card, front';

  @override
  String get kycSlotIdBack => 'ID card, back';

  @override
  String get kycSlotLicenceFront => 'Driving licence, front';

  @override
  String get kycSlotLicenceBack => 'Driving licence, back';

  @override
  String get kycSlotPassport => 'Passport, photo page';

  @override
  String get kycSlotFace => 'Your face';

  @override
  String get kycSlotDone => 'Done';

  @override
  String get kycSlotNow => 'Now';

  @override
  String get kycSlotNext => 'Then this one';

  @override
  String get kycTakeFront => 'Take a photo of the front';

  @override
  String get kycTakeBack => 'Take a photo of the back';

  @override
  String get kycTakePassport => 'Take a photo of the page';

  @override
  String get kycTakeFace => 'Take a photo of my face';

  @override
  String get kycUseIdCard => 'Use an ID card instead';

  @override
  String get kycUsePassport => 'Use a passport instead';

  @override
  String get kycUseLicence => 'Use a driving licence instead';

  @override
  String get kycPendingTitle => 'We’re checking your photos';

  @override
  String get kycApprovedTitle => 'You’re verified';

  @override
  String get kycRejectedTitle => 'We couldn’t check you';

  @override
  String get proofNoneTitle => 'No ticket needed';

  @override
  String browseParcelsOnWay(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels on your way',
      one: '1 parcel on your way',
    );
    return '$_temp0';
  }

  @override
  String get browseFilter => 'Filter';

  @override
  String browseFilterCount(int count) {
    return 'Filter ($count)';
  }

  @override
  String get browseNoParcelsHere => 'No parcels here yet';

  @override
  String get browseNoTripsHere => 'No trips here yet';

  @override
  String get browseCanTell => 'We can tell you when someone posts one.';

  @override
  String get browseWillTell => 'We’ll tell you when someone posts one.';

  @override
  String get browseTellMe => 'Tell me';

  @override
  String get browseLookEverywhere => 'Look everywhere';

  @override
  String get previewYouEarn => 'You earn';

  @override
  String previewCollectOn(String day) {
    return 'Collect $day';
  }

  @override
  String get previewCollect => 'Collect';

  @override
  String previewDeliverBy(String day) {
    return 'Deliver by $day';
  }

  @override
  String get previewDeliver => 'Deliver';

  @override
  String previewCityWhen(String city, String when) {
    return '$city, $when';
  }

  @override
  String get previewSender => 'The sender';

  @override
  String browseByDay(String date) {
    return 'by $date';
  }

  @override
  String get scheduleYouLeave => 'You leave';

  @override
  String get scheduleYouArrive => 'You arrive';

  @override
  String scheduleOneMustAgree(String name) {
    return '$name must say yes';
  }

  @override
  String scheduleCancelCounts(String name) {
    return 'If $name cancels, it counts against you';
  }

  @override
  String get scheduleCancelCountsAny =>
      'If a sender cancels, it counts against you';

  @override
  String scheduleTellWhy(String name) {
    return 'Tell $name why (optional)';
  }

  @override
  String scheduleAskName(String name) {
    return 'Ask $name';
  }

  @override
  String scheduleNewArrival(String time) {
    return 'New arrival $time';
  }

  @override
  String get earningsOnTheWay => 'On its way to you';

  @override
  String get earningsPaidSoFar => 'Paid to you so far';

  @override
  String earningsLineComing(String amount) {
    return '$amount being sent';
  }

  @override
  String earningsLineProtected(String amount) {
    return '$amount after the 48 hours';
  }

  @override
  String get earningsDeliveries => 'Your deliveries';

  @override
  String get earningsHowPaid => 'How I get paid';

  @override
  String earningsHeldUntil(String day) {
    return 'Held until $day';
  }

  @override
  String earningsPaidOn(String day) {
    return 'Paid $day';
  }

  @override
  String earningsSentOn(String day) {
    return 'Sent $day';
  }

  @override
  String get earningsNeedsCcp => 'Needs a CCP account';

  @override
  String get payoutCurrencyEur => 'Euros';

  @override
  String get payoutCurrencyDzd => 'Dinars';

  @override
  String get payoutEurViaStripe => 'Stripe';

  @override
  String get payoutEurViaBank => 'Bank transfer';

  @override
  String payoutAccountIn(String way, String country) {
    return '$way, account in $country';
  }

  @override
  String get payoutDzdVia => 'CCP, for an account in Algeria';

  @override
  String get payoutMethodReady => 'Ready';

  @override
  String get payoutMethodNotSetUp => 'Not set up';

  @override
  String get payoutMethodChecking => 'Being checked';

  @override
  String get payoutMethodAttention => 'Needs a fix';

  @override
  String get payoutMethodOff => 'Off';

  @override
  String payoutMoneyWaiting(String amount) {
    return '$amount is waiting for you';
  }

  @override
  String get payoutMoneyWaitingCcp => 'Add your CCP account to get it.';

  @override
  String get payoutMoneyWaitingEur => 'Set up your account to get it.';

  @override
  String get payoutMethodMore => 'Show account details';

  @override
  String collectPhotoFrom(String name) {
    return '$name’s photo';
  }

  @override
  String get collectPhotoProtects =>
      'This photo protects you at customs and in a dispute.';

  @override
  String get homeLookTravelers => 'Find travelers';

  @override
  String get homeLookTravelersHint => 'See who is leaving soon';

  @override
  String get homeLookTravelersFits => 'Some fit your parcel';

  @override
  String get homeLookParcels => 'Find parcels';

  @override
  String get homeLookParcelsHint => 'See what you could carry';

  @override
  String get homeLookParcelsFits => 'Some fit your trip';

  @override
  String get browseForParcels => 'For your parcels';

  @override
  String get browseForTrips => 'For your trips';

  @override
  String get browseAllTravelers => 'All travelers';

  @override
  String get browseAllParcels => 'All parcels';

  @override
  String browseTravelersFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count travelers can take it',
      one: '1 traveler can take it',
    );
    return '$_temp0';
  }

  @override
  String browseParcelsFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count parcels fit',
      one: '1 parcel fits',
    );
    return '$_temp0';
  }

  @override
  String tripPersonGoing(String name, String city) {
    return '$name is going to $city';
  }

  @override
  String get browseTravelersFitMany => 'Several travelers can take it';

  @override
  String get browseParcelsFitMany => 'Several parcels fit';

  @override
  String get pushAskTitle => 'Know when it moves';

  @override
  String get pushAskBody => 'This phone is silent right now.';

  @override
  String get pushAskSampleTitle => 'Karim is in Paris';

  @override
  String get pushAskSampleBody => 'Next, Nadia collects your T-shirts.';

  @override
  String get pushAskParcel => 'Your parcel';

  @override
  String get pushAskParcelBody => 'Picked up, landed, delivered';

  @override
  String get pushAskMessagesBody => 'When someone writes to you';

  @override
  String get pushAskMoney => 'Money and safety';

  @override
  String get pushAskMoneyBody => 'Always on';

  @override
  String get pushAskOn => 'Turn on';

  @override
  String get supportTitle => 'Wassla Support';

  @override
  String get supportVerifiedLabel => 'Verified';

  @override
  String get supportRowSubtitle => 'A question? Write to us.';

  @override
  String get supportHours => 'Answers every day, 9:00 to 22:00';

  @override
  String get supportHoursAlgeria => 'Every day, 9:00 to 22:00 (Algeria)';

  @override
  String supportDisputeSubtitle(String title) {
    return 'About your dispute, $title';
  }

  @override
  String supportGreeting(String name) {
    return 'Hello $name! Tell us what’s wrong. A photo helps too.';
  }

  @override
  String get supportGreetingNoName =>
      'Hello! Tell us what’s wrong. A photo helps too.';

  @override
  String get supportAboutDeliveryPrompt => 'Is it about one of these?';

  @override
  String get supportSomethingElse => 'Something else';

  @override
  String get supportSeeMore => 'See more';

  @override
  String supportDealOnTheWay(String name) {
    return 'On its way with $name';
  }

  @override
  String supportDealYouCarry(String name) {
    return 'You carry it for $name';
  }

  @override
  String supportDealDeliveredWith(String name) {
    return 'Delivered with $name';
  }

  @override
  String supportDealDeliveredFor(String name) {
    return 'Delivered for $name';
  }

  @override
  String get supportAttached => 'Already attached';

  @override
  String get supportRemoveDelivery => 'Remove delivery';

  @override
  String get supportAboutDelivery => 'About a delivery?';

  @override
  String supportRoute(String from, String to) {
    return '$from → $to';
  }

  @override
  String supportDeliveryLabel(String title, String route) {
    return '$title, $route';
  }

  @override
  String get supportStateReceivedTitle => 'We got your message';

  @override
  String get supportStateTodayBody =>
      'We’ll answer today. You can close the app, we’ll notify you.';

  @override
  String get supportStateTomorrowBody =>
      'We’ll answer tomorrow. You can close the app, we’ll notify you.';

  @override
  String get supportStateClosedTitle => 'We’re back at 9:00';

  @override
  String get supportStateClosedBody =>
      'Your message is first in line. We’ll notify you when we answer.';

  @override
  String get supportStateLateTitle => 'Sorry, this is taking longer';

  @override
  String get supportStateLateBody =>
      'You’re still in line, no need to write again. We’ll notify you.';

  @override
  String get supportDisputeTitle => 'Damaged or missing?';

  @override
  String supportDisputeBody(String name, String deadline) {
    return 'Open a dispute to pause $name’s payment. Possible until $deadline.';
  }

  @override
  String supportDisputeBodyNoDeadline(String name) {
    return 'Open a dispute to pause $name’s payment.';
  }

  @override
  String supportPrivateBanner(String name) {
    return 'Private. $name can’t see this chat.';
  }

  @override
  String get supportEvidenceTitle => 'Add this photo to the evidence?';

  @override
  String supportEvidenceBody(String name) {
    return '$name will see the photo, not your messages.';
  }

  @override
  String get supportEvidenceAdd => 'Add it to the evidence';

  @override
  String get supportEvidenceKeep => 'Keep it private';

  @override
  String get supportEvidenceAdded => 'Added to the evidence';

  @override
  String get supportEvidenceDeclined => 'Kept private';

  @override
  String get supportEvidenceDecided =>
      'A decision was already made for this photo.';

  @override
  String get supportEvidenceUnavailable =>
      'This photo can’t be added to the evidence.';

  @override
  String get supportPhotoUnavailable =>
      'The photo couldn’t be sent right now. Try again.';

  @override
  String get supportMessageTooLong => 'This message is too long.';

  @override
  String get supportDeliveryUnknown => 'That delivery is no longer available.';

  @override
  String get supportIdempotencyConflict =>
      'This message was already sent with different content.';

  @override
  String get supportSolved => 'Solved';

  @override
  String get supportSolvedHint => 'Not fixed? Just write again.';

  @override
  String get supportBtnAddEvidence => 'Add a photo to the evidence';

  @override
  String get supportBtnOpenDelivery => 'Open the delivery';

  @override
  String get supportSafetyNote => 'Wassla never asks for your secret code.';

  @override
  String get supportOffTitle => 'Please write to us by email';

  @override
  String get supportOffBody =>
      'The chat is closed for now. Your history stays here.';

  @override
  String get supportEmailAction => 'Email us';

  @override
  String get supportOtherPerson => 'The other person';

  @override
  String get supportWriteTitle => 'Write to Wassla Support';

  @override
  String get supportDeliveryAttached => 'Your delivery is attached';

  @override
  String supportOnlyWeRead(String name) {
    return 'Only we read it. $name doesn\'t.';
  }

  @override
  String get chatStaffCanReadTitle => 'Wassla can read this chat';

  @override
  String chatStaffCanReadBody(String name) {
    return 'Only this chat, and only while the dispute is open. $name sees this notice too.';
  }

  @override
  String disputeChatReadNotice(String name) {
    return 'While the dispute is open, Wassla can read your chat with $name.';
  }

  @override
  String get nameReserved =>
      'This name can\'t be used. Please use your own name.';

  @override
  String findTravelersAsAsked(String route) {
    return '$route, as you asked.';
  }

  @override
  String get findTravelersNewOnWassla => 'New on Wassla';

  @override
  String findTravelersCanTakeItTo(String name, String city) {
    return '$name can take it to $city';
  }

  @override
  String findTravelersCanTakeItFrom(String name, String city) {
    return '$name can take it from $city';
  }

  @override
  String findTravelersCanTakeItOtherDates(String name) {
    return '$name can take it on other dates';
  }

  @override
  String findTravelersCanTakeItChanges(String name) {
    return '$name can take it with changes';
  }

  @override
  String findTravelersNoOneToYet(String city) {
    return 'No one goes to $city yet.';
  }

  @override
  String get findTravelersNoOneFitsYet => 'No one fits exactly yet.';

  @override
  String get findTravelersToAnotherCity => 'To another city';

  @override
  String get findTravelersWithChanges => 'With changes';

  @override
  String partialNotTitle(String newCity, String oldCity) {
    return '$newCity, not $oldCity';
  }

  @override
  String partialDeliveryApart(int km, String city) {
    return '$km km apart. Your recipient collects it in $city.';
  }

  @override
  String partialPickupApart(int km, String city) {
    return '$km km apart. You hand it over in $city.';
  }

  @override
  String findTravelersUpdateCaption(String name) {
    return 'Same price. $name still has to say yes.';
  }

  @override
  String findTravelersOrWait(String city) {
    return 'Or wait for $city';
  }

  @override
  String get findTravelersOrWaitBody => 'We tell you when someone fits';

  @override
  String get findTravelersNobodyTitle => 'No traveler yet';

  @override
  String get findTravelersNobodySubtitle =>
      'Your parcel is posted. Nothing to do.';

  @override
  String findTravelersByDate(String date) {
    return 'by $date';
  }

  @override
  String get findTravelersAlertTitle => 'Tell me if someone fits';

  @override
  String get findTravelersAlertBody => 'On this phone';

  @override
  String get findTravelersMoreTimeTitle => 'Give it more time';

  @override
  String get findTravelersMoreTimeBody => 'Later date, same price';

  @override
  String findTravelersRefundHint(String date) {
    return 'No one by $date? Add time, or get all your money back.';
  }

  @override
  String get findTravelersRefundHintNoDate =>
      'No one yet? Add time, or get all your money back.';

  @override
  String get offerAgreeWhereWhen => 'Now agree where and when to meet.';

  @override
  String chatWith(String name) {
    return 'Chat with $name';
  }

  @override
  String get offerSeeDelivery => 'See the delivery';

  @override
  String readyWithSender(String name) {
    return 'I’m with $name, show my code';
  }

  @override
  String readyWithTraveler(String name) {
    return 'I’m with $name, check the parcel';
  }

  @override
  String get dealChatPill => 'Chat';

  @override
  String get recipientStepEmailTitle => 'We email them a secret code';

  @override
  String recipientStepEmailBody(String name) {
    return '30 minutes after $name picks it up.';
  }

  @override
  String get recipientStepCheckTitle => 'They check the parcel';

  @override
  String recipientStepCheckBody(String name) {
    return 'Then they give $name the code.';
  }

  @override
  String recipientStepTypeTitle(String name) {
    return '$name types the code';
  }

  @override
  String recipientStepTypeBody(String name) {
    return 'Only then, $name hands it over.';
  }

  @override
  String recipientNeverGiveToTraveler(String name) {
    return 'You see the code too, but never give it to $name. With it, $name could be paid without delivering.';
  }

  @override
  String get deliveryKeepParcelTitle => 'Keep the parcel for now';

  @override
  String get deliveryKeepParcelBody =>
      'Give it only when the code is accepted.';

  @override
  String deliveryStepCheck(String name) {
    return 'Let $name check the parcel';
  }

  @override
  String deliveryStepType(String name) {
    return 'Type the code $name got by email';
  }

  @override
  String get deliveryStepGive => 'Code accepted? Give the parcel';

  @override
  String get codeAcceptedTitle => 'Code accepted';

  @override
  String codeAcceptedGive(String name) {
    return 'Now give the parcel to $name.';
  }

  @override
  String homeCardOf(int current, int total) {
    return '$current of $total';
  }

  @override
  String homeParcelTo(String parcel, String city) {
    return '$parcel to $city';
  }

  @override
  String homeMustArriveBy(String day) {
    return 'Must arrive by $day';
  }

  @override
  String homeTripFlies(String name, String time) {
    return '$name flies today at $time';
  }

  @override
  String homeTripFliesOn(String name, String day, String time) {
    return '$name flies on $day at $time';
  }

  @override
  String get homeNoParcelYet => 'No parcel yet';

  @override
  String get homeFindOne => 'Find one';

  @override
  String get homeLookAction => 'Look';

  @override
  String get homeSeeAction => 'See';

  @override
  String get homeAgreeATime => 'Agree a time';

  @override
  String homeTravelersFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count travelers fit',
      one: '1 traveler fits',
    );
    return '$_temp0';
  }

  @override
  String get homeTravelersFitMany => 'Several travelers fit';

  @override
  String get nextActionCheckNewPhoto => 'Check the new photo';

  @override
  String get situationNewPhoto => 'A new photo was taken';

  @override
  String situationNewPhotoNamed(String name) {
    return '$name took a new photo';
  }

  @override
  String get differentParcelSheetTitle =>
      'It’s different. What do you want to do?';

  @override
  String get differentParcelTakeTitle => 'Take it anyway';

  @override
  String differentParcelTakeSubtitle(String name) {
    return 'New photo, then $name confirms';
  }

  @override
  String get differentParcelRefuseTitle => 'Refuse it';

  @override
  String differentParcelRefuseSubtitle(String name) {
    return 'Leave the parcel with $name';
  }

  @override
  String get differentParcelWarning =>
      'Never take something forbidden, or a parcel you can’t open and look inside.';

  @override
  String get takeDifferentTitle => 'What are you taking?';

  @override
  String get takeDifferentTakePhoto => 'Take a photo';

  @override
  String get takeDifferentRetakePhoto => 'Tap to retake photo';

  @override
  String takeDifferentYourPhotoAt(String time) {
    return 'Your photo, $time';
  }

  @override
  String get takeDifferentWhatsDifferent => 'What’s different?';

  @override
  String get takeDifferentChipPackaging => 'Packaging';

  @override
  String get takeDifferentChipItems => 'Number of items';

  @override
  String get takeDifferentChipWeight => 'Weight';

  @override
  String get takeDifferentChipAnotherItem => 'Another item';

  @override
  String get takeDifferentItemsLabel => 'Items';

  @override
  String get takeDifferentWeightLabel => 'Weight';

  @override
  String get takeDifferentCategoryLabel => 'Kind of item';

  @override
  String get takeDifferentCategoryPlaceholder =>
      'Choose what kind of item it is';

  @override
  String get takeDifferentAgreeLead =>
      'I looked inside. I agree to carry this parcel as it is in my photo, and ';

  @override
  String get takeDifferentAgreeBold =>
      'I’m responsible for it until it’s delivered';

  @override
  String get takeDifferentAgreeEnd => '.';

  @override
  String takeDifferentSubmit(String name) {
    return 'Ask $name to confirm';
  }

  @override
  String get takeDifferentMissingPhoto => 'Take a photo of the parcel first.';

  @override
  String get takeDifferentMissingChange =>
      'Select at least one thing that’s different.';

  @override
  String get takeDifferentMissingItems =>
      'Enter the number of items (1 to 999).';

  @override
  String get takeDifferentMissingWeight => 'Enter the parcel’s weight.';

  @override
  String get takeDifferentMissingCategory => 'Choose what kind of item it is.';

  @override
  String get takeDifferentMissingAgree =>
      'Tick the box to agree before sending.';

  @override
  String get takeDifferentErrorInvalid =>
      'Check what you entered and try again.';

  @override
  String get takeDifferentErrorPhotoTooLarge =>
      'That photo is too large. Take it again and try once more.';

  @override
  String get takeDifferentErrorPhotoUnavailable =>
      'Photos could not be saved right now. Try again in a moment.';

  @override
  String get cannotTakeTitle => 'You can’t take this one';

  @override
  String cannotTakeNeedsApproval(String name) {
    return 'This kind of item needs a check by Wassla before it travels. Leave it with $name.';
  }

  @override
  String cannotTakeUnavailable(String name) {
    return 'This kind of item is not allowed on this delivery. Leave it with $name.';
  }

  @override
  String cannotTakeTooHeavy(String max, String name) {
    return 'This parcel is heavier than the $max limit for this delivery. Leave it with $name.';
  }

  @override
  String cannotTakeTooHeavyGeneric(String name) {
    return 'This parcel is too heavy for this delivery. Leave it with $name.';
  }

  @override
  String get cannotTakeListTitle => 'You can’t take';

  @override
  String get cannotTakeRuleForbidden => 'Forbidden items';

  @override
  String get cannotTakeRuleApproval => 'Items Wassla must approve first';

  @override
  String get cannotTakeRuleWeight => 'More than 1 kg heavier than posted';

  @override
  String get cannotTakeRefuseAction => 'Refuse the parcel';

  @override
  String waitingForPerson(String name) {
    return 'Waiting for $name';
  }

  @override
  String waitingForPersonBody(String name) {
    return '$name is checking your photo on their phone. The code page opens by itself.';
  }

  @override
  String waitingCodeLockedNote(String name) {
    return 'The pickup code doesn’t work until $name says yes. Don’t leave with the parcel yet.';
  }

  @override
  String get waitingRefuseInstead => 'Refuse it instead';

  @override
  String differenceDeclinedNotice(String name) {
    return '$name said this is not their parcel. Refuse it, or take a new photo.';
  }

  @override
  String get confirmDifferenceTitle => 'Is this your parcel?';

  @override
  String confirmDifferenceSubtitle(String name) {
    return '$name says it’s not the one in your photo, but will take it.';
  }

  @override
  String get confirmDifferenceYourPhoto => 'Your photo';

  @override
  String get confirmDifferencePackagingChanged => 'Changed';

  @override
  String get confirmDifferenceItemLabel => 'Item';

  @override
  String get confirmDifferencePriceLabel => 'Price';

  @override
  String get confirmDifferencePriceNoChange => 'No change';

  @override
  String differenceChangedA11y(String label, String before, String after) {
    return '$label: was $before, now $after';
  }

  @override
  String confirmDifferenceCounts(String name) {
    return 'From now on, $name’s photo is the one that counts.';
  }

  @override
  String get confirmDifferenceYes => 'Yes, show the pickup code';

  @override
  String get confirmDifferenceNo => 'No, that’s wrong';

  @override
  String get confirmDifferenceWaitPhoto =>
      'Wait for the new photo to load before confirming.';

  @override
  String get confirmDifferenceClosedRefresh =>
      'This changed meanwhile. Look at the latest state.';

  @override
  String confirmDifferenceDeclinedTitle(String name) {
    return '$name has been told';
  }

  @override
  String get confirmDifferenceDeclinedBody =>
      'Bring the parcel in your photo so the pickup code works, or cancel the delivery.';

  @override
  String get takenAsDifferentTitle => 'Taken as different';

  @override
  String get takenAsDifferentRowSubtitle => 'See both photos and what changed';

  @override
  String get takenAsDifferentBefore => 'Before';

  @override
  String takenAsDifferentAfter(String name, String time) {
    return '$name, $time';
  }

  @override
  String get takenAsDifferentYouShort => 'You';

  @override
  String takenAsDifferentTravelerAgreed(String name) {
    return '$name took a new photo and agreed to carry it and be responsible';
  }

  @override
  String get takenAsDifferentYouAgreed =>
      'You took a new photo and agreed to carry it and be responsible';

  @override
  String takenAsDifferentSenderConfirmed(String name) {
    return '$name confirmed it’s their parcel';
  }

  @override
  String get takenAsDifferentYouConfirmed => 'You confirmed it’s your parcel';

  @override
  String get takenAsDifferentPickupEntered => 'Pickup code entered';

  @override
  String get takenAsDifferentStaffNote =>
      'Wassla staff see both photos and these times if there is a dispute.';

  @override
  String get photoNoLongerKept => 'This photo is no longer kept';

  @override
  String get refuseParcelTitle => 'Refuse the parcel';

  @override
  String refuseParcelSubtitle(String name) {
    return 'Leave it with $name. Don’t type the pickup code.';
  }

  @override
  String get refuseParcelWhy => 'Why?';

  @override
  String get refusalReasonAnotherItem => 'It’s another item';

  @override
  String get refusalReasonTooBig => 'Too big or heavy';

  @override
  String get refusalReasonForbidden => 'Forbidden';

  @override
  String get refusalReasonCannotInspect => 'I can’t look inside';

  @override
  String get refusalReasonOther => 'Other';

  @override
  String get refuseParcelPhotoLabel => 'Photo of the parcel';

  @override
  String get refuseParcelPhotoCaption =>
      'Only Wassla staff see it. It shows them that the parcel was different.';

  @override
  String get refuseParcelNoPhotoNote =>
      'Wassla can only pay you for coming if your photo shows the parcel was different.';

  @override
  String get refuseParcelNoteOptional => 'Add a note (optional)';

  @override
  String get refuseParcelNoteRequired => 'Add a note';

  @override
  String refuseParcelNoteHint(String name) {
    return '$name can read it too.';
  }

  @override
  String get refuseParcelPickReason => 'Choose a reason first.';

  @override
  String get refuseParcelOtherNeedsNote => 'Write a short note explaining why.';

  @override
  String get refuseParcelContinueWithoutPhoto => 'Continue without photo';

  @override
  String get refusedTravelerTitle => 'You refused the parcel';

  @override
  String refusedTravelerSubtitle(String name) {
    return '$name and Wassla have been told. The delivery is still open and nobody has been refunded.';
  }

  @override
  String refusedTravelerBringsTitle(String name) {
    return '$name brings the right parcel';
  }

  @override
  String get refusedTravelerBringsBody =>
      'Check it again. The same pickup code works.';

  @override
  String get refusedTravelerWasslaTitle => 'Wassla checks your photo';

  @override
  String refusedTravelerWasslaBody(String amount) {
    return 'If the parcel was different, the delivery is cancelled and you get $amount for coming.';
  }

  @override
  String get refusedTravelerNoPhotoTitle => 'No photo was sent';

  @override
  String get refusedTravelerNoPhotoBody =>
      'Add a photo so Wassla can check it. Without one, you cannot be paid for coming.';

  @override
  String get refusedAddPhotoAction => 'Add a photo';

  @override
  String get refusedTravelerCancelTitle => 'Or you cancel';

  @override
  String refusedTravelerCancelFullRefund(String name) {
    return '$name gets a full refund and you are not paid. It is better to wait for Wassla’s check.';
  }

  @override
  String get refusedTravelerCancelGeneric =>
      'Check the cancellation details before cancelling.';

  @override
  String refusedSenderTitle(String name) {
    return '$name refused the parcel';
  }

  @override
  String refusedSenderSubtitleWithReason(String reason) {
    String _temp0 = intl.Intl.selectLogic(reason, {
      'another_item': 'it’s another item',
      'too_big': 'it’s too big or heavy',
      'forbidden': 'it’s forbidden',
      'cannot_inspect': 'it wasn’t possible to look inside',
      'other': 'see the note below',
    });
    return 'Reason: $_temp0. You keep the parcel, and nothing has been refunded yet.';
  }

  @override
  String get refusedSenderSubtitle =>
      'You keep the parcel, and nothing has been refunded yet.';

  @override
  String refusedSenderNoteFrom(String name) {
    return 'Note from $name';
  }

  @override
  String get refusedSenderBringTitle => 'Bring the parcel in your photo';

  @override
  String refusedSenderBringBody(String name) {
    return '$name checks it again. Your pickup code still works.';
  }

  @override
  String get refusedSenderCancelTitle => 'Or cancel';

  @override
  String get refusedMoneyYouPaid => 'You paid';

  @override
  String get refusedMoneyBackToYou => 'Back to you';

  @override
  String refusedMessagePerson(String name) {
    return 'Message $name';
  }

  @override
  String get refusedCancelDelivery => 'Cancel the delivery';

  @override
  String get refusedSeeWhatHappensNext => 'See what happens next';

  @override
  String get moneyTotalPaid => 'Total paid';

  @override
  String get moneyNotRefunded => 'Not refunded';

  @override
  String cancelTravelerCompensation(String amount) {
    return 'You receive $amount for coming.';
  }

  @override
  String get cancelTravelerFullRefund =>
      'The sender gets a full refund and you are not paid.';

  @override
  String get cancelTravelerNoPay => 'You are not paid for this delivery.';

  @override
  String offerAcceptSenderConfirmTitle(String amount) {
    return 'Accept for $amount?';
  }

  @override
  String get offerAcceptSenderBody =>
      'Once you accept, you can chat to arrange pickup.';

  @override
  String currencyWord(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'AED': 'dirhams',
      'CAD': 'Canadian dollars',
      'CHF': 'Swiss francs',
      'CNY': 'yuan',
      'GBP': 'pounds',
      'MAD': 'dirhams',
      'QAR': 'riyals',
      'SAR': 'riyals',
      'TRY': 'lira',
      'USD': 'dollars',
      'other': '$code',
    });
    return '$_temp0';
  }

  @override
  String moneyAbout(String amount) {
    return 'about $amount';
  }

  @override
  String a11yMoneyEstimate(String local, String euros) {
    return 'about $local, $euros';
  }

  @override
  String get paymentProviderCard => 'Card';

  @override
  String get paymentPayByCard => 'Pay by card';

  @override
  String paymentCardExactAmount(String currency) {
    return 'The card page shows the exact amount in $currency. It can differ a little. You can choose euros there too.';
  }

  @override
  String paymentPlaceNowTitle(String country) {
    String _temp0 = intl.Intl.selectLogic(country, {
      'DZ': 'You\'re in Algeria now',
      'TN': 'You\'re in Tunisia now',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String paymentPlaceEurosBody(String country) {
    String _temp0 = intl.Intl.selectLogic(country, {
      'DZ': 'Payments made from Algeria are in euros.',
      'TN': 'Payments made from Tunisia are in euros.',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String get payResultFullRefundTitle => 'If you get a full refund';

  @override
  String payResultFullRefundBody(String amount) {
    return 'You get $amount back';
  }

  @override
  String earningsSentEuros(String amount) {
    return 'You\'re sent $amount';
  }

  @override
  String get earningsManualNoteTitle => 'We send you euros';

  @override
  String earningsManualNoteBody(String currency) {
    return 'Your bank changes them to $currency at its own rate, so the amount can differ.';
  }

  @override
  String earningsFromEuros(String amount) {
    return 'From $amount';
  }

  @override
  String earningsStripeNoteTitle(String currency) {
    return 'You\'re paid in $currency';
  }

  @override
  String get earningsStripeNoteBody =>
      'Stripe changes the euros on the day we pay you, so the amount can move a little.';
}
