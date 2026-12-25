import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of L
/// returned by `L.of(context)`.
///
/// Applications need to include `L.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: L.localizationsDelegates,
///   supportedLocales: L.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the L.supportedLocales
/// property.
abstract class L {
  L(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static L of(BuildContext context) {
    return Localizations.of<L>(context, L)!;
  }

  static const LocalizationsDelegate<L> delegate = _LDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('fr'),
  ];

  /// No description provided for @payoutLegalCountryTitle.
  ///
  /// In en, this message translates to:
  /// **'Payout account country'**
  String get payoutLegalCountryTitle;

  /// No description provided for @payoutLegalCountryBody.
  ///
  /// In en, this message translates to:
  /// **'Select the country where your Stripe account is legally based.'**
  String get payoutLegalCountryBody;

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Wassla'**
  String get appName;

  /// No description provided for @actionContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get actionContinue;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionRetry;

  /// No description provided for @actionDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get actionDone;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get actionNext;

  /// No description provided for @actionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get actionConfirm;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @actionCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get actionCopy;

  /// No description provided for @actionCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get actionCopied;

  /// No description provided for @actionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get actionRefresh;

  /// No description provided for @actionGoBack.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get actionGoBack;

  /// No description provided for @actionNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get actionNotNow;

  /// No description provided for @actionOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get actionOpen;

  /// No description provided for @actionAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get actionAdd;

  /// No description provided for @actionSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get actionSelect;

  /// No description provided for @actionClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get actionClear;

  /// No description provided for @actionStartOver.
  ///
  /// In en, this message translates to:
  /// **'Start over'**
  String get actionStartOver;

  /// No description provided for @actionContactSupport.
  ///
  /// In en, this message translates to:
  /// **'Contact support'**
  String get actionContactSupport;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get navNotifications;

  /// Screen-reader label for the header bell.
  ///
  /// In en, this message translates to:
  /// **'Notifications, {count} unread'**
  String navNotificationsWithCount(int count);

  /// No description provided for @authSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get authSignIn;

  /// No description provided for @authSignUp.
  ///
  /// In en, this message translates to:
  /// **'Create my account'**
  String get authSignUp;

  /// No description provided for @authSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get authSignOut;

  /// No description provided for @authEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get authEmail;

  /// No description provided for @authPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authPassword;

  /// No description provided for @authFullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get authFullName;

  /// No description provided for @authForgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot your password?'**
  String get authForgotPassword;

  /// No description provided for @authHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'I already have one'**
  String get authHaveAccount;

  /// No description provided for @authVerifyEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm your email'**
  String get authVerifyEmailTitle;

  /// No description provided for @authSignOutConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign out?'**
  String get authSignOutConfirmTitle;

  /// No description provided for @authSignOutConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'You\'ll need to sign in again to see your deliveries.'**
  String get authSignOutConfirmBody;

  /// No description provided for @validationRequired.
  ///
  /// In en, this message translates to:
  /// **'This is required'**
  String get validationRequired;

  /// No description provided for @validationCodeSixDigits.
  ///
  /// In en, this message translates to:
  /// **'Code must be 6 digits'**
  String get validationCodeSixDigits;

  /// No description provided for @validationCcpNumberDigits.
  ///
  /// In en, this message translates to:
  /// **'CCP account number must contain 1 to 10 digits'**
  String get validationCcpNumberDigits;

  /// No description provided for @validationCcpKeyDigits.
  ///
  /// In en, this message translates to:
  /// **'CCP key must be exactly 2 digits'**
  String get validationCcpKeyDigits;

  /// No description provided for @validationRipDigits.
  ///
  /// In en, this message translates to:
  /// **'RIP must be exactly 20 digits'**
  String get validationRipDigits;

  /// No description provided for @validationEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address'**
  String get validationEmailInvalid;

  /// No description provided for @validationPasswordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Use at least 8 characters'**
  String get validationPasswordTooShort;

  /// No description provided for @validationNumberInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a number'**
  String get validationNumberInvalid;

  /// No description provided for @validationMoneyPrecision.
  ///
  /// In en, this message translates to:
  /// **'Use no more than 2 decimal places'**
  String get validationMoneyPrecision;

  /// No description provided for @validationMustBePositive.
  ///
  /// In en, this message translates to:
  /// **'Enter a number greater than zero'**
  String get validationMustBePositive;

  /// No description provided for @validationTooLong.
  ///
  /// In en, this message translates to:
  /// **'Use at most {max} characters'**
  String validationTooLong(int max);

  /// No description provided for @validationSelectOne.
  ///
  /// In en, this message translates to:
  /// **'Choose one'**
  String get validationSelectOne;

  /// No description provided for @validationDateInPast.
  ///
  /// In en, this message translates to:
  /// **'Choose a date in the future'**
  String get validationDateInPast;

  /// No description provided for @validationDeadlineBeforeReady.
  ///
  /// In en, this message translates to:
  /// **'The delivery deadline must be at or after the end of the pickup window'**
  String get validationDeadlineBeforeReady;

  /// No description provided for @stateOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline'**
  String get stateOfflineTitle;

  /// No description provided for @stateOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'Check your connection. We\'ll load this as soon as you\'re back.'**
  String get stateOfflineBody;

  /// No description provided for @stateTimeoutTitle.
  ///
  /// In en, this message translates to:
  /// **'That took too long'**
  String get stateTimeoutTitle;

  /// No description provided for @stateTimeoutBody.
  ///
  /// In en, this message translates to:
  /// **'The server didn’t answer in time. Nothing was lost — try again.'**
  String get stateTimeoutBody;

  /// No description provided for @stateServerErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on our side'**
  String get stateServerErrorTitle;

  /// No description provided for @stateServerErrorBody.
  ///
  /// In en, this message translates to:
  /// **'This isn\'t your fault. Try again in a moment.'**
  String get stateServerErrorBody;

  /// No description provided for @stateMaintenanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Wassla is being updated'**
  String get stateMaintenanceTitle;

  /// No description provided for @stateMaintenanceBody.
  ///
  /// In en, this message translates to:
  /// **'It will be back in a few minutes. Nothing was lost: try again shortly.'**
  String get stateMaintenanceBody;

  /// No description provided for @stateNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Not found'**
  String get stateNotFoundTitle;

  /// No description provided for @stateNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'This may have been removed, or it was never yours to see.'**
  String get stateNotFoundBody;

  /// No description provided for @stateForbiddenTitle.
  ///
  /// In en, this message translates to:
  /// **'You can\'t do that here'**
  String get stateForbiddenTitle;

  /// No description provided for @stateForbiddenBody.
  ///
  /// In en, this message translates to:
  /// **'Your account doesn\'t have access to this.'**
  String get stateForbiddenBody;

  /// No description provided for @stateSessionExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again'**
  String get stateSessionExpiredTitle;

  /// No description provided for @stateSessionExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'Your session ended. Sign in to pick up where you left off.'**
  String get stateSessionExpiredBody;

  /// No description provided for @stateRateLimitedTitle.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts'**
  String get stateRateLimitedTitle;

  /// No description provided for @stateRateLimitedBody.
  ///
  /// In en, this message translates to:
  /// **'Wait a moment before trying again.'**
  String get stateRateLimitedBody;

  /// No description provided for @stateUnexpectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Something unexpected happened'**
  String get stateUnexpectedTitle;

  /// No description provided for @stateUnexpectedBody.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t complete that. Try again, and tell us if it keeps happening.'**
  String get stateUnexpectedBody;

  /// No description provided for @notFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'This page is gone'**
  String get notFoundTitle;

  /// No description provided for @notFoundBody.
  ///
  /// In en, this message translates to:
  /// **'The link may be old.'**
  String get notFoundBody;

  /// No description provided for @notFoundGoHome.
  ///
  /// In en, this message translates to:
  /// **'Go to Home'**
  String get notFoundGoHome;

  /// No description provided for @stateSessionNotSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'This phone couldn\'t save that'**
  String get stateSessionNotSavedTitle;

  /// No description provided for @stateSessionNotSavedBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing changed. Try again, and restart your phone if it keeps happening.'**
  String get stateSessionNotSavedBody;

  /// No description provided for @stateAppOutdatedTitle.
  ///
  /// In en, this message translates to:
  /// **'This version is out of date'**
  String get stateAppOutdatedTitle;

  /// No description provided for @stateAppOutdatedBody.
  ///
  /// In en, this message translates to:
  /// **'Update Wassla to continue. This part of the app no longer works on this version.'**
  String get stateAppOutdatedBody;

  /// No description provided for @staleTitle.
  ///
  /// In en, this message translates to:
  /// **'This has changed'**
  String get staleTitle;

  /// No description provided for @staleTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Reload this screen and try again.'**
  String get staleTryAgain;

  /// No description provided for @staleRequestNotOpen.
  ///
  /// In en, this message translates to:
  /// **'This request isn\'t open any more.'**
  String get staleRequestNotOpen;

  /// No description provided for @staleRequestAlreadyMatched.
  ///
  /// In en, this message translates to:
  /// **'This request has already been matched with a traveler.'**
  String get staleRequestAlreadyMatched;

  /// No description provided for @staleJourneyNotActive.
  ///
  /// In en, this message translates to:
  /// **'This journey isn\'t active any more.'**
  String get staleJourneyNotActive;

  /// No description provided for @staleOfferNotPending.
  ///
  /// In en, this message translates to:
  /// **'This offer has already been answered.'**
  String get staleOfferNotPending;

  /// No description provided for @staleMatchNotPending.
  ///
  /// In en, this message translates to:
  /// **'This match isn\'t waiting on anyone any more.'**
  String get staleMatchNotPending;

  /// No description provided for @staleCapacityExceeded.
  ///
  /// In en, this message translates to:
  /// **'There isn\'t enough space left on this journey.'**
  String get staleCapacityExceeded;

  /// No description provided for @staleRouteChanged.
  ///
  /// In en, this message translates to:
  /// **'The route details changed. We\'ve refreshed the price.'**
  String get staleRouteChanged;

  /// No description provided for @staleKycInvalid.
  ///
  /// In en, this message translates to:
  /// **'Your identity check needs attention before you can do this.'**
  String get staleKycInvalid;

  /// No description provided for @staleTicketInvalid.
  ///
  /// In en, this message translates to:
  /// **'A ticket on this journey needs attention before it can match.'**
  String get staleTicketInvalid;

  /// No description provided for @staleReservationExpired.
  ///
  /// In en, this message translates to:
  /// **'Your reserved space expired.'**
  String get staleReservationExpired;

  /// No description provided for @staleDealClosed.
  ///
  /// In en, this message translates to:
  /// **'This delivery is closed.'**
  String get staleDealClosed;

  /// No description provided for @stalePayoutProfileInvalid.
  ///
  /// In en, this message translates to:
  /// **'Your payout details changed while you were on this page. Pull down to refresh, then try again.'**
  String get stalePayoutProfileInvalid;

  /// No description provided for @stalePayoutCountryUnsupported.
  ///
  /// In en, this message translates to:
  /// **'EUR payouts are not available in that country yet. Choose another country, or use DZD payouts.'**
  String get stalePayoutCountryUnsupported;

  /// No description provided for @staleStripeConnectUnavailable.
  ///
  /// In en, this message translates to:
  /// **'EUR payout setup is temporarily unavailable. Your details are unchanged — please try again shortly.'**
  String get staleStripeConnectUnavailable;

  /// No description provided for @staleStripeConnectProviderError.
  ///
  /// In en, this message translates to:
  /// **'Stripe could not complete the request. Nothing was changed; please try again shortly.'**
  String get staleStripeConnectProviderError;

  /// No description provided for @stalePayoutSetupInvalid.
  ///
  /// In en, this message translates to:
  /// **'That payout setup could not be completed. Check the details and try again.'**
  String get stalePayoutSetupInvalid;

  /// No description provided for @stalePayoutSetupInProgress.
  ///
  /// In en, this message translates to:
  /// **'Your Stripe payout account is being created. Continue the setup first; you can change the country or turn off EUR payouts once it is done.'**
  String get stalePayoutSetupInProgress;

  /// No description provided for @stalePayoutEvidenceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The uploaded document is no longer available. Please upload the crossed cheque again.'**
  String get stalePayoutEvidenceUnavailable;

  /// No description provided for @stalePayoutDocumentRefused.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t accept this document. Upload a clear photo or a plain PDF without a password.'**
  String get stalePayoutDocumentRefused;

  /// No description provided for @stalePayoutDocumentTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That file is over 8 MB. Choose a smaller one.'**
  String get stalePayoutDocumentTooLarge;

  /// No description provided for @staleOfferExpired.
  ///
  /// In en, this message translates to:
  /// **'This offer is no longer available.'**
  String get staleOfferExpired;

  /// No description provided for @moneyYouPay.
  ///
  /// In en, this message translates to:
  /// **'You pay'**
  String get moneyYouPay;

  /// No description provided for @moneyYouReceive.
  ///
  /// In en, this message translates to:
  /// **'You receive'**
  String get moneyYouReceive;

  /// No description provided for @moneyYourEarnings.
  ///
  /// In en, this message translates to:
  /// **'Your earnings'**
  String get moneyYourEarnings;

  /// No description provided for @moneyTotalYouReceive.
  ///
  /// In en, this message translates to:
  /// **'Total you receive'**
  String get moneyTotalYouReceive;

  /// No description provided for @moneyMinimumReward.
  ///
  /// In en, this message translates to:
  /// **'Minimum reward'**
  String get moneyMinimumReward;

  /// No description provided for @moneyTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get moneyTotal;

  /// No description provided for @moneyDepositPaid.
  ///
  /// In en, this message translates to:
  /// **'Payments already applied'**
  String get moneyDepositPaid;

  /// No description provided for @moneyRemainingToPay.
  ///
  /// In en, this message translates to:
  /// **'Remaining to pay'**
  String get moneyRemainingToPay;

  /// No description provided for @paymentPayWhatIsLeftTitle.
  ///
  /// In en, this message translates to:
  /// **'Pay what is left'**
  String get paymentPayWhatIsLeftTitle;

  /// No description provided for @paymentLeftToPay.
  ///
  /// In en, this message translates to:
  /// **'Left to pay'**
  String get paymentLeftToPay;

  /// Caption under the remaining balance when part of the total was already paid.
  ///
  /// In en, this message translates to:
  /// **'{paid} of {total} is already paid'**
  String paymentAlreadyPaidOfTotal(String paid, String total);

  /// No description provided for @moneyRefundToYou.
  ///
  /// In en, this message translates to:
  /// **'Refund to you'**
  String get moneyRefundToYou;

  /// No description provided for @moneyBreakdownTitle.
  ///
  /// In en, this message translates to:
  /// **'How this adds up'**
  String get moneyBreakdownTitle;

  /// No description provided for @moneyDepositNotExtra.
  ///
  /// In en, this message translates to:
  /// **'This is credited towards your final payment. It isn\'t an extra charge.'**
  String get moneyDepositNotExtra;

  /// No description provided for @moneyAmountCharged.
  ///
  /// In en, this message translates to:
  /// **'You\'ll be charged'**
  String get moneyAmountCharged;

  /// No description provided for @moneyExchangeRate.
  ///
  /// In en, this message translates to:
  /// **'Rate: {rate}'**
  String moneyExchangeRate(String rate);

  /// No description provided for @moneyChargedInDinars.
  ///
  /// In en, this message translates to:
  /// **'Chargily charges in Algerian dinars. The delivery price stays in euros.'**
  String get moneyChargedInDinars;

  /// No description provided for @homeCreateRequest.
  ///
  /// In en, this message translates to:
  /// **'Send a parcel'**
  String get homeCreateRequest;

  /// No description provided for @deliveriesTitle.
  ///
  /// In en, this message translates to:
  /// **'Deliveries'**
  String get deliveriesTitle;

  /// No description provided for @dealUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery unavailable'**
  String get dealUnavailableTitle;

  /// No description provided for @dealUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'This delivery is not available for this account. It may have changed, or the link may be out of date.'**
  String get dealUnavailableBody;

  /// No description provided for @deliveriesFilterHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get deliveriesFilterHistory;

  /// No description provided for @deliveriesJourneysSection.
  ///
  /// In en, this message translates to:
  /// **'My journeys'**
  String get deliveriesJourneysSection;

  /// No description provided for @requestStatusAwaitingDeposit.
  ///
  /// In en, this message translates to:
  /// **'Payment needed'**
  String get requestStatusAwaitingDeposit;

  /// No description provided for @requestStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Finding a traveler'**
  String get requestStatusOpen;

  /// No description provided for @requestStatusMatched.
  ///
  /// In en, this message translates to:
  /// **'Matched'**
  String get requestStatusMatched;

  /// No description provided for @requestStatusInTransit.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get requestStatusInTransit;

  /// No description provided for @requestStatusDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get requestStatusDelivered;

  /// No description provided for @requestStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get requestStatusCompleted;

  /// No description provided for @requestStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get requestStatusCancelled;

  /// No description provided for @requestStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get requestStatusExpired;

  /// No description provided for @dealStatusOfferAccepted.
  ///
  /// In en, this message translates to:
  /// **'Offer accepted'**
  String get dealStatusOfferAccepted;

  /// No description provided for @dealStatusPaymentRequired.
  ///
  /// In en, this message translates to:
  /// **'Payment due'**
  String get dealStatusPaymentRequired;

  /// No description provided for @dealStatusFunded.
  ///
  /// In en, this message translates to:
  /// **'Paid and protected'**
  String get dealStatusFunded;

  /// No description provided for @dealStatusPickupReady.
  ///
  /// In en, this message translates to:
  /// **'Ready for pickup'**
  String get dealStatusPickupReady;

  /// No description provided for @dealStatusPickedUp.
  ///
  /// In en, this message translates to:
  /// **'Picked up'**
  String get dealStatusPickedUp;

  /// No description provided for @dealStatusInTransit.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get dealStatusInTransit;

  /// No description provided for @dealStatusDeliveryReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to deliver'**
  String get dealStatusDeliveryReady;

  /// No description provided for @dealStatusDeliveryConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get dealStatusDeliveryConfirmed;

  /// No description provided for @dealStatusProtection.
  ///
  /// In en, this message translates to:
  /// **'Payment protected'**
  String get dealStatusProtection;

  /// No description provided for @dealStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get dealStatusCompleted;

  /// No description provided for @dealStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get dealStatusCancelled;

  /// No description provided for @dealStatusDisputed.
  ///
  /// In en, this message translates to:
  /// **'Under dispute'**
  String get dealStatusDisputed;

  /// No description provided for @dealStatusRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get dealStatusRefunded;

  /// No description provided for @dealStatusPartiallyRefunded.
  ///
  /// In en, this message translates to:
  /// **'Partly refunded'**
  String get dealStatusPartiallyRefunded;

  /// No description provided for @dealStatusPaymentFailed.
  ///
  /// In en, this message translates to:
  /// **'Payment failed'**
  String get dealStatusPaymentFailed;

  /// No description provided for @dealStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get dealStatusExpired;

  /// No description provided for @requestCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Send a parcel'**
  String get requestCreateTitle;

  /// No description provided for @requestAlreadyOpen.
  ///
  /// In en, this message translates to:
  /// **'A parcel form is already open'**
  String get requestAlreadyOpen;

  /// No description provided for @requestOfferRoute.
  ///
  /// In en, this message translates to:
  /// **'Use this route for your parcel? Your other details will stay the same.'**
  String get requestOfferRoute;

  /// No description provided for @requestApplyRoute.
  ///
  /// In en, this message translates to:
  /// **'Apply route'**
  String get requestApplyRoute;

  /// No description provided for @requestKeepRoute.
  ///
  /// In en, this message translates to:
  /// **'Keep current route'**
  String get requestKeepRoute;

  /// No description provided for @requestPickupLocation.
  ///
  /// In en, this message translates to:
  /// **'Pickup from'**
  String get requestPickupLocation;

  /// No description provided for @requestDeliveryLocation.
  ///
  /// In en, this message translates to:
  /// **'Deliver to'**
  String get requestDeliveryLocation;

  /// No description provided for @requestPickupHint.
  ///
  /// In en, this message translates to:
  /// **'Where the traveler collects the parcel'**
  String get requestPickupHint;

  /// No description provided for @requestDeliveryHint.
  ///
  /// In en, this message translates to:
  /// **'Where the parcel is handed to the recipient'**
  String get requestDeliveryHint;

  /// No description provided for @requestReadyFrom.
  ///
  /// In en, this message translates to:
  /// **'Available for pickup from'**
  String get requestReadyFrom;

  /// No description provided for @requestDeadline.
  ///
  /// In en, this message translates to:
  /// **'Must arrive by'**
  String get requestDeadline;

  /// No description provided for @requestTitle.
  ///
  /// In en, this message translates to:
  /// **'What are you sending?'**
  String get requestTitle;

  /// No description provided for @requestTitleHint.
  ///
  /// In en, this message translates to:
  /// **'For example: 2 jeans and a jacket'**
  String get requestTitleHint;

  /// No description provided for @requestCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get requestCategory;

  /// No description provided for @requestWeight.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get requestWeight;

  /// No description provided for @requestWeightUnit.
  ///
  /// In en, this message translates to:
  /// **'kg'**
  String get requestWeightUnit;

  /// No description provided for @requestDimensions.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get requestDimensions;

  /// No description provided for @requestLength.
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get requestLength;

  /// No description provided for @requestWidth.
  ///
  /// In en, this message translates to:
  /// **'Width'**
  String get requestWidth;

  /// No description provided for @requestHeight.
  ///
  /// In en, this message translates to:
  /// **'Height'**
  String get requestHeight;

  /// No description provided for @requestDimensionUnit.
  ///
  /// In en, this message translates to:
  /// **'cm'**
  String get requestDimensionUnit;

  /// No description provided for @requestSizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get requestSizeSmall;

  /// No description provided for @requestSizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get requestSizeMedium;

  /// No description provided for @requestSizeExact.
  ///
  /// In en, this message translates to:
  /// **'Exact size'**
  String get requestSizeExact;

  /// No description provided for @requestSizeSmallHelp.
  ///
  /// In en, this message translates to:
  /// **'Fits in a shoe box'**
  String get requestSizeSmallHelp;

  /// No description provided for @requestSizeMediumHelp.
  ///
  /// In en, this message translates to:
  /// **'Up to 40 × 30 × 20 cm'**
  String get requestSizeMediumHelp;

  /// No description provided for @requestSizeExactHelp.
  ///
  /// In en, this message translates to:
  /// **'I’ll measure it'**
  String get requestSizeExactHelp;

  /// No description provided for @requestDeclaredValue.
  ///
  /// In en, this message translates to:
  /// **'Declared value'**
  String get requestDeclaredValue;

  /// No description provided for @parcelWorthLabel.
  ///
  /// In en, this message translates to:
  /// **'Worth'**
  String get parcelWorthLabel;

  /// No description provided for @requestPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get requestPhotos;

  /// No description provided for @requestHandlingNotes.
  ///
  /// In en, this message translates to:
  /// **'Anything the traveler should know?'**
  String get requestHandlingNotes;

  /// No description provided for @requestHandlingNotesHint.
  ///
  /// In en, this message translates to:
  /// **'For example: keep it upright'**
  String get requestHandlingNotesHint;

  /// No description provided for @requestHandlingNotesHintDocuments.
  ///
  /// In en, this message translates to:
  /// **'For example: don\'t fold, keep it dry'**
  String get requestHandlingNotesHintDocuments;

  /// No description provided for @requestNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get requestNoteLabel;

  /// No description provided for @parcelNoteToTraveler.
  ///
  /// In en, this message translates to:
  /// **'Your note to the traveler'**
  String get parcelNoteToTraveler;

  /// No description provided for @requestFragile.
  ///
  /// In en, this message translates to:
  /// **'Fragile'**
  String get requestFragile;

  /// No description provided for @requestAcknowledgementsTitle.
  ///
  /// In en, this message translates to:
  /// **'Tick each one if it’s true'**
  String get requestAcknowledgementsTitle;

  /// No description provided for @requestAckDescriptionAccurate.
  ///
  /// In en, this message translates to:
  /// **'My description is accurate'**
  String get requestAckDescriptionAccurate;

  /// No description provided for @requestAckItemLegal.
  ///
  /// In en, this message translates to:
  /// **'It’s legal to send and receive'**
  String get requestAckItemLegal;

  /// No description provided for @requestAckNoProhibited.
  ///
  /// In en, this message translates to:
  /// **'Nothing prohibited is inside'**
  String get requestAckNoProhibited;

  /// No description provided for @requestAckValueAccurate.
  ///
  /// In en, this message translates to:
  /// **'The value is accurate'**
  String get requestAckValueAccurate;

  /// No description provided for @requestAckCustoms.
  ///
  /// In en, this message translates to:
  /// **'Customs rules are on me'**
  String get requestAckCustoms;

  /// No description provided for @requestProhibitedItemsLink.
  ///
  /// In en, this message translates to:
  /// **'What can’t I send?'**
  String get requestProhibitedItemsLink;

  /// No description provided for @requestSizeExplainer.
  ///
  /// In en, this message translates to:
  /// **'Larger parcels take more luggage space, so the price uses the bigger of the real weight and the size.'**
  String get requestSizeExplainer;

  /// Why a parcel is priced by its size: the chargeable weight the server used, and the real weight.
  ///
  /// In en, this message translates to:
  /// **'Counts as {chargeable} because of its size (actual weight {actual})'**
  String sizePricingCountsAs(String chargeable, String actual);

  /// No description provided for @sizePricingWhy.
  ///
  /// In en, this message translates to:
  /// **'Larger parcels take more luggage space.'**
  String get sizePricingWhy;

  /// No description provided for @requestCreated.
  ///
  /// In en, this message translates to:
  /// **'Posted'**
  String get requestCreated;

  /// No description provided for @requestAlreadyCreated.
  ///
  /// In en, this message translates to:
  /// **'Your earlier request was saved. These changes weren’t applied. Review the original request before posting another.'**
  String get requestAlreadyCreated;

  /// No description provided for @depositRefundNote.
  ///
  /// In en, this message translates to:
  /// **'It is refunded in full if nobody takes your parcel or if you cancel before a traveler accepts.'**
  String get depositRefundNote;

  /// No description provided for @pricingUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating the price'**
  String get pricingUpdating;

  /// No description provided for @journeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Journey'**
  String get journeyTitle;

  /// No description provided for @journeyFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get journeyFrom;

  /// No description provided for @journeyTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get journeyTo;

  /// No description provided for @journeyModeFlight.
  ///
  /// In en, this message translates to:
  /// **'Flight'**
  String get journeyModeFlight;

  /// No description provided for @journeyModeDrive.
  ///
  /// In en, this message translates to:
  /// **'Drive'**
  String get journeyModeDrive;

  /// No description provided for @journeyDeparts.
  ///
  /// In en, this message translates to:
  /// **'Departs'**
  String get journeyDeparts;

  /// No description provided for @journeyArrives.
  ///
  /// In en, this message translates to:
  /// **'Arrives'**
  String get journeyArrives;

  /// No description provided for @journeyCapacity.
  ///
  /// In en, this message translates to:
  /// **'Space you can carry'**
  String get journeyCapacity;

  /// No description provided for @journeyFlightNumber.
  ///
  /// In en, this message translates to:
  /// **'Flight number'**
  String get journeyFlightNumber;

  /// No description provided for @journeyFlightNumberHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. AH1006'**
  String get journeyFlightNumberHint;

  /// No description provided for @journeyPublish.
  ///
  /// In en, this message translates to:
  /// **'Publish journey'**
  String get journeyPublish;

  /// No description provided for @journeyCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel journey'**
  String get journeyCancel;

  /// No description provided for @journeyStatusDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get journeyStatusDraft;

  /// No description provided for @journeyStatusPendingVerification.
  ///
  /// In en, this message translates to:
  /// **'Being checked'**
  String get journeyStatusPendingVerification;

  /// No description provided for @journeyStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get journeyStatusActive;

  /// No description provided for @journeyStatusInProgress.
  ///
  /// In en, this message translates to:
  /// **'Under way'**
  String get journeyStatusInProgress;

  /// No description provided for @journeyStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get journeyStatusCompleted;

  /// No description provided for @journeyStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get journeyStatusCancelled;

  /// No description provided for @journeyStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get journeyStatusExpired;

  /// No description provided for @journeyEmptyLegsTitle.
  ///
  /// In en, this message translates to:
  /// **'Add your first leg'**
  String get journeyEmptyLegsTitle;

  /// No description provided for @journeyEmptyLegsBody.
  ///
  /// In en, this message translates to:
  /// **'A journey is made of legs. Paris to Algiers by plane, then Algiers to Jijel by road.'**
  String get journeyEmptyLegsBody;

  /// No description provided for @journeyRouteShape.
  ///
  /// In en, this message translates to:
  /// **'Your route'**
  String get journeyRouteShape;

  /// No description provided for @journeyModeLabel.
  ///
  /// In en, this message translates to:
  /// **'How you\'re traveling'**
  String get journeyModeLabel;

  /// No description provided for @journeyChooseDateTime.
  ///
  /// In en, this message translates to:
  /// **'Choose date and time'**
  String get journeyChooseDateTime;

  /// No description provided for @journeyMaxLegsReached.
  ///
  /// In en, this message translates to:
  /// **'A journey can hold at most 20 legs.'**
  String get journeyMaxLegsReached;

  /// No description provided for @journeyCapacityInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter between 0.01 and 200 kg, to two decimal places.'**
  String get journeyCapacityInvalid;

  /// No description provided for @journeyLegDepartRequired.
  ///
  /// In en, this message translates to:
  /// **'Say when this leg departs.'**
  String get journeyLegDepartRequired;

  /// No description provided for @journeyLegDepartNotAfterPrevious.
  ///
  /// In en, this message translates to:
  /// **'This leg has to depart after the leg before it.'**
  String get journeyLegDepartNotAfterPrevious;

  /// No description provided for @journeyLegDepartBeforePreviousArrival.
  ///
  /// In en, this message translates to:
  /// **'This leg departs before the previous one lands.'**
  String get journeyLegDepartBeforePreviousArrival;

  /// No description provided for @journeyLegArriveRequired.
  ///
  /// In en, this message translates to:
  /// **'Add when this leg arrives.'**
  String get journeyLegArriveRequired;

  /// No description provided for @journeyLegArriveBeforeDepart.
  ///
  /// In en, this message translates to:
  /// **'Arrival has to be after departure.'**
  String get journeyLegArriveBeforeDepart;

  /// No description provided for @journeyNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Anything senders should know (optional)'**
  String get journeyNotesLabel;

  /// No description provided for @journeyNotesHint.
  ///
  /// In en, this message translates to:
  /// **'No liquids, small parcels only, meeting near the terminal…'**
  String get journeyNotesHint;

  /// No description provided for @journeySaveDraft.
  ///
  /// In en, this message translates to:
  /// **'Yes, save it'**
  String get journeySaveDraft;

  /// No description provided for @journeyDraftNextSteps.
  ///
  /// In en, this message translates to:
  /// **'Nothing is visible to senders yet. Publish it when your flight proof is approved.'**
  String get journeyDraftNextSteps;

  /// No description provided for @journeyDraftNextStepsAuto.
  ///
  /// In en, this message translates to:
  /// **'Nothing is visible to senders yet. Your trip goes live by itself once every check is approved.'**
  String get journeyDraftNextStepsAuto;

  /// No description provided for @journeyPublishBlockedProof.
  ///
  /// In en, this message translates to:
  /// **'Every flight and ferry leg needs an approved ticket before this can go live.'**
  String get journeyPublishBlockedProof;

  /// No description provided for @journeyPublished.
  ///
  /// In en, this message translates to:
  /// **'Your journey is live. Senders heading your way can see it.'**
  String get journeyPublished;

  /// No description provided for @journeyErrorNotPublishable.
  ///
  /// In en, this message translates to:
  /// **'This journey can\'t be published from where it is now.'**
  String get journeyErrorNotPublishable;

  /// No description provided for @journeyErrorNoLegs.
  ///
  /// In en, this message translates to:
  /// **'This journey has no legs, so there is nothing to publish.'**
  String get journeyErrorNoLegs;

  /// No description provided for @journeyErrorLegPositions.
  ///
  /// In en, this message translates to:
  /// **'The legs are numbered wrongly. Cancel this journey and create it again.'**
  String get journeyErrorLegPositions;

  /// No description provided for @journeyErrorEndpointsMismatch.
  ///
  /// In en, this message translates to:
  /// **'The first and last legs don\'t match the journey\'s start and destination.'**
  String get journeyErrorEndpointsMismatch;

  /// No description provided for @journeyErrorLegEndpoints.
  ///
  /// In en, this message translates to:
  /// **'One leg starts or ends somewhere the route doesn\'t pass through.'**
  String get journeyErrorLegEndpoints;

  /// No description provided for @journeyErrorLegTime.
  ///
  /// In en, this message translates to:
  /// **'One leg arrives before it departs.'**
  String get journeyErrorLegTime;

  /// No description provided for @journeyErrorLegArrivalRequired.
  ///
  /// In en, this message translates to:
  /// **'Every leg needs an arrival time before you publish. Without it, no sender can be matched with this trip.'**
  String get journeyErrorLegArrivalRequired;

  /// No description provided for @journeyErrorLegsDisconnected.
  ///
  /// In en, this message translates to:
  /// **'The legs don\'t join up into one route.'**
  String get journeyErrorLegsDisconnected;

  /// No description provided for @journeyErrorLegTimeOrder.
  ///
  /// In en, this message translates to:
  /// **'The legs aren\'t in time order.'**
  String get journeyErrorLegTimeOrder;

  /// No description provided for @journeyErrorNotOwned.
  ///
  /// In en, this message translates to:
  /// **'This journey belongs to someone else.'**
  String get journeyErrorNotOwned;

  /// No description provided for @journeyCancelConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this journey?'**
  String get journeyCancelConfirmTitle;

  /// No description provided for @journeyCancelConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Senders stop seeing it and any space they were holding is released. This can\'t be undone.'**
  String get journeyCancelConfirmBody;

  /// No description provided for @journeyCancelled.
  ///
  /// In en, this message translates to:
  /// **'Journey cancelled.'**
  String get journeyCancelled;

  /// How many pending capacity reservations the server released when a journey was cancelled.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No reserved space was being held.} =1{1 reserved space was released.} other{{count} reserved spaces were released.}}'**
  String journeyReleasedAllocations(int count);

  /// No description provided for @journeyErrorNotCancellable.
  ///
  /// In en, this message translates to:
  /// **'This journey can\'t be cancelled from where it is now.'**
  String get journeyErrorNotCancellable;

  /// No description provided for @journeyErrorHasFundedDeal.
  ///
  /// In en, this message translates to:
  /// **'A paid delivery is riding on this journey. Sort that delivery out first.'**
  String get journeyErrorHasFundedDeal;

  /// No description provided for @journeyMatchesInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Senders make the first move'**
  String get journeyMatchesInfoTitle;

  /// No description provided for @journeyMatchesInfoBody.
  ///
  /// In en, this message translates to:
  /// **'You can\'t offer on these. If one of these senders picks you, their request arrives here.'**
  String get journeyMatchesInfoBody;

  /// No description provided for @routeStopLabel.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get routeStopLabel;

  /// No description provided for @routeAddStopTitle.
  ///
  /// In en, this message translates to:
  /// **'Where do you stop?'**
  String get routeAddStopTitle;

  /// No description provided for @routeChangeStopTitle.
  ///
  /// In en, this message translates to:
  /// **'Change this stop'**
  String get routeChangeStopTitle;

  /// No description provided for @routeRemoveStop.
  ///
  /// In en, this message translates to:
  /// **'Remove this stop'**
  String get routeRemoveStop;

  /// No description provided for @routeMoveStopEarlier.
  ///
  /// In en, this message translates to:
  /// **'Move this stop earlier'**
  String get routeMoveStopEarlier;

  /// No description provided for @routeMoveStopLater.
  ///
  /// In en, this message translates to:
  /// **'Move this stop later'**
  String get routeMoveStopLater;

  /// No description provided for @routeStopSameAsPrevious.
  ///
  /// In en, this message translates to:
  /// **'This is the same city as the stop before it. Choose somewhere else, or remove one of them.'**
  String get routeStopSameAsPrevious;

  /// Heading on the leg editor between two stops.
  ///
  /// In en, this message translates to:
  /// **'{from} to {to}'**
  String routeSegmentBetween(String from, String to);

  /// No description provided for @routeFlightAirportsRequired.
  ///
  /// In en, this message translates to:
  /// **'A flight starts and ends at an airport. Choose the airport for each end of this part.'**
  String get routeFlightAirportsRequired;

  /// No description provided for @routeAirportNeededTitle.
  ///
  /// In en, this message translates to:
  /// **'Which airport?'**
  String get routeAirportNeededTitle;

  /// Asks for the airport a stop is reached by, without replacing the city.
  ///
  /// In en, this message translates to:
  /// **'You\'re flying from {stop}, so we need the airport. The stop stays {stop} — we just need to know how you leave it.'**
  String routeAirportNeededBody(String stop);

  /// No description provided for @routeChooseAirport.
  ///
  /// In en, this message translates to:
  /// **'Choose airport'**
  String get routeChooseAirport;

  /// No description provided for @routeChooseAirportTitle.
  ///
  /// In en, this message translates to:
  /// **'Which airport?'**
  String get routeChooseAirportTitle;

  /// No description provided for @routeChangeAirport.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get routeChangeAirport;

  /// No description provided for @routeErrorModeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'That part of the route can\'t be driven. There\'s no road between those two countries, so it has to be a flight.'**
  String get routeErrorModeUnavailable;

  /// No description provided for @journeyEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit journey'**
  String get journeyEditTitle;

  /// No description provided for @journeyEditAction.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get journeyEditAction;

  /// No description provided for @journeySaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get journeySaveChanges;

  /// No description provided for @journeyEditSaved.
  ///
  /// In en, this message translates to:
  /// **'Journey updated.'**
  String get journeyEditSaved;

  /// How much reviewed flight proof an edit sent back to the queue.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Journey updated. One flight proof went back for review because that flight changed.} other{Journey updated. {count} flight proofs went back for review because those flights changed.}}'**
  String journeyEditSavedProofReset(int count);

  /// No description provided for @journeyEditBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'This journey can\'t be edited'**
  String get journeyEditBlockedTitle;

  /// No description provided for @journeyEditBlockedStatus.
  ///
  /// In en, this message translates to:
  /// **'This journey can no longer be edited because it is already published. Cancel it and create a new one if the route has changed.'**
  String get journeyEditBlockedStatus;

  /// No description provided for @journeyEditBlockedDependent.
  ///
  /// In en, this message translates to:
  /// **'This journey can no longer be edited because a sender is already counting on this route.'**
  String get journeyEditBlockedDependent;

  /// No description provided for @journeyEditStaleRoute.
  ///
  /// In en, this message translates to:
  /// **'This route changed while you were editing it. Reopen it and try again.'**
  String get journeyEditStaleRoute;

  /// No description provided for @journeyEditProofNotice.
  ///
  /// In en, this message translates to:
  /// **'Changing a flight or ferry leg\'s places, number or times means its ticket no longer shows that trip, so we\'ll check it again.'**
  String get journeyEditProofNotice;

  /// No description provided for @journeyEditProofWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'Your ticket will be checked again'**
  String get journeyEditProofWarningTitle;

  /// No description provided for @journeyEditProofWarningBody.
  ///
  /// In en, this message translates to:
  /// **'You\'ve changed a leg that already has a ticket. That ticket no longer shows this trip, so it goes back for review and the journey can\'t go live until it\'s approved again.'**
  String get journeyEditProofWarningBody;

  /// No description provided for @proofErrorStorageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t store your file just now.'**
  String get proofErrorStorageUnavailable;

  /// No description provided for @proofRetryTitle.
  ///
  /// In en, this message translates to:
  /// **'Upload didn\'t finish'**
  String get proofRetryTitle;

  /// No description provided for @proofRetryFileKept.
  ///
  /// In en, this message translates to:
  /// **'Your image is still selected.'**
  String get proofRetryFileKept;

  /// No description provided for @proofRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get proofRetry;

  /// No description provided for @proofTitle.
  ///
  /// In en, this message translates to:
  /// **'Show us your ticket'**
  String get proofTitle;

  /// No description provided for @proofExplainerFlight.
  ///
  /// In en, this message translates to:
  /// **'Boarding pass or booking. We check it, then you can publish your trip.'**
  String get proofExplainerFlight;

  /// No description provided for @proofExplainerFlightAuto.
  ///
  /// In en, this message translates to:
  /// **'Boarding pass or booking. Once every check is approved, your trip goes live by itself.'**
  String get proofExplainerFlightAuto;

  /// No description provided for @proofDriveNotRequired.
  ///
  /// In en, this message translates to:
  /// **'You drive this part, so there is nothing to send.'**
  String get proofDriveNotRequired;

  /// No description provided for @proofUpload.
  ///
  /// In en, this message translates to:
  /// **'Send my ticket'**
  String get proofUpload;

  /// No description provided for @proofStatusMissing.
  ///
  /// In en, this message translates to:
  /// **'Not uploaded'**
  String get proofStatusMissing;

  /// No description provided for @proofStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Being reviewed'**
  String get proofStatusPending;

  /// No description provided for @proofStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get proofStatusApproved;

  /// No description provided for @proofStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Not accepted'**
  String get proofStatusRejected;

  /// No description provided for @proofRejectedReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String proofRejectedReason(String reason);

  /// No description provided for @proofKindLabel.
  ///
  /// In en, this message translates to:
  /// **'What is it?'**
  String get proofKindLabel;

  /// No description provided for @proofKindTicket.
  ///
  /// In en, this message translates to:
  /// **'Ticket'**
  String get proofKindTicket;

  /// No description provided for @proofKindBoardingPass.
  ///
  /// In en, this message translates to:
  /// **'Boarding pass'**
  String get proofKindBoardingPass;

  /// No description provided for @proofKindBookingConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Booking'**
  String get proofKindBookingConfirmation;

  /// No description provided for @proofFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That image is over 10 MB. Pick a smaller one.'**
  String get proofFileTooLarge;

  /// No description provided for @proofFileTypeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Only JPEG, PNG and WebP images are accepted.'**
  String get proofFileTypeNotAllowed;

  /// No description provided for @proofTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get proofTakePhoto;

  /// No description provided for @proofUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading your proof…'**
  String get proofUploading;

  /// No description provided for @proofUploaded.
  ///
  /// In en, this message translates to:
  /// **'Proof received. We\'ll review it shortly.'**
  String get proofUploaded;

  /// No description provided for @proofExistingTitle.
  ///
  /// In en, this message translates to:
  /// **'What you\'ve already sent'**
  String get proofExistingTitle;

  /// No description provided for @proofErrorUploadClosed.
  ///
  /// In en, this message translates to:
  /// **'This journey is past the point where proof can be added.'**
  String get proofErrorUploadClosed;

  /// Names the leg a proof upload belongs to.
  ///
  /// In en, this message translates to:
  /// **'Leg {position}: {from} to {to}'**
  String proofLegLabel(int position, String from, String to);

  /// No description provided for @kycTitle.
  ///
  /// In en, this message translates to:
  /// **'Identity check'**
  String get kycTitle;

  /// No description provided for @kycStatusNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get kycStatusNotStarted;

  /// No description provided for @kycStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Being reviewed'**
  String get kycStatusPending;

  /// No description provided for @kycStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get kycStatusApproved;

  /// No description provided for @kycStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Not approved'**
  String get kycStatusRejected;

  /// No description provided for @kycStartAction.
  ///
  /// In en, this message translates to:
  /// **'Start identity check'**
  String get kycStartAction;

  /// No description provided for @kycRetryAction.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get kycRetryAction;

  /// No description provided for @kycPendingBody.
  ///
  /// In en, this message translates to:
  /// **'We\'re reviewing your documents. This usually takes less than a day.'**
  String get kycPendingBody;

  /// No description provided for @kycApprovedBody.
  ///
  /// In en, this message translates to:
  /// **'You\'re verified. You can publish journeys and carry parcels.'**
  String get kycApprovedBody;

  /// No description provided for @kycRejectedBody.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t verify your documents. You can submit again.'**
  String get kycRejectedBody;

  /// No description provided for @kycRequiredForJourney.
  ///
  /// In en, this message translates to:
  /// **'You need to be verified before you can publish a journey.'**
  String get kycRequiredForJourney;

  /// No description provided for @discoveryTravelersTitle.
  ///
  /// In en, this message translates to:
  /// **'Travelers for this parcel'**
  String get discoveryTravelersTitle;

  /// No description provided for @discoveryEmptyRequestsTitle.
  ///
  /// In en, this message translates to:
  /// **'No parcels yet'**
  String get discoveryEmptyRequestsTitle;

  /// No description provided for @discoveryEmptyRequestsBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches your journey right now. We\'ll notify you when something does.'**
  String get discoveryEmptyRequestsBody;

  /// No description provided for @findTravelersRouteFitExcellent.
  ///
  /// In en, this message translates to:
  /// **'Excellent route match'**
  String get findTravelersRouteFitExcellent;

  /// No description provided for @findTravelersRouteFitGood.
  ///
  /// In en, this message translates to:
  /// **'Good route match'**
  String get findTravelersRouteFitGood;

  /// No description provided for @findTravelersRouteFitCompatible.
  ///
  /// In en, this message translates to:
  /// **'Compatible route'**
  String get findTravelersRouteFitCompatible;

  /// No description provided for @findTravelersTimingComfortable.
  ///
  /// In en, this message translates to:
  /// **'Arrives with time to spare'**
  String get findTravelersTimingComfortable;

  /// No description provided for @findTravelersTimingFits.
  ///
  /// In en, this message translates to:
  /// **'Fits your delivery window'**
  String get findTravelersTimingFits;

  /// No description provided for @findTravelersNewTraveller.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get findTravelersNewTraveller;

  /// No description provided for @findTravelersIneligibleAwaitingDeposit.
  ///
  /// In en, this message translates to:
  /// **'Pay to publish this request. Travelers can\'t see it yet.'**
  String get findTravelersIneligibleAwaitingDeposit;

  /// No description provided for @findTravelersIneligibleAlreadyMatched.
  ///
  /// In en, this message translates to:
  /// **'This parcel already has a traveler.'**
  String get findTravelersIneligibleAlreadyMatched;

  /// No description provided for @findTravelersIneligibleClosed.
  ///
  /// In en, this message translates to:
  /// **'This request is closed.'**
  String get findTravelersIneligibleClosed;

  /// No description provided for @findTravelersIneligibleInProgress.
  ///
  /// In en, this message translates to:
  /// **'This parcel is already on its way.'**
  String get findTravelersIneligibleInProgress;

  /// No description provided for @findTravelersDirectLeg.
  ///
  /// In en, this message translates to:
  /// **'Carried in one leg'**
  String get findTravelersDirectLeg;

  /// No description provided for @findTravelersWholeTripMatches.
  ///
  /// In en, this message translates to:
  /// **'This whole trip is your route'**
  String get findTravelersWholeTripMatches;

  /// No description provided for @findTravelersIdentityVerified.
  ///
  /// In en, this message translates to:
  /// **'Identity verified'**
  String get findTravelersIdentityVerified;

  /// No description provided for @findTravelersFlightProofApproved.
  ///
  /// In en, this message translates to:
  /// **'Flight ticket verified'**
  String get findTravelersFlightProofApproved;

  /// No description provided for @findTravelersSortBestMatch.
  ///
  /// In en, this message translates to:
  /// **'Best match'**
  String get findTravelersSortBestMatch;

  /// No description provided for @findTravelersSortSoonest.
  ///
  /// In en, this message translates to:
  /// **'Soonest trip'**
  String get findTravelersSortSoonest;

  /// No description provided for @findTravelersShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show more travelers'**
  String get findTravelersShowMore;

  /// A route stop reached by air: the city first, the airport code beside it. Airports are a facet of a stop, never a stop of their own.
  ///
  /// In en, this message translates to:
  /// **'{city} · {iata}'**
  String findTravelersStop(String city, String iata);

  /// No description provided for @findTravelersTransfers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 transfer} other{{count} transfers}}'**
  String findTravelersTransfers(int count);

  /// No description provided for @findTravelersPicksUpIn.
  ///
  /// In en, this message translates to:
  /// **'Picks up in {place}'**
  String findTravelersPicksUpIn(String place);

  /// No description provided for @findTravelersArrivesIn.
  ///
  /// In en, this message translates to:
  /// **'Arrives in {place}'**
  String findTravelersArrivesIn(String place);

  /// Both dates arrive already formatted by the client for the reader's locale.
  ///
  /// In en, this message translates to:
  /// **'Arrives {arrival}, before your {deadline} deadline'**
  String findTravelersArrivesBeforeDeadline(String arrival, String deadline);

  /// No description provided for @findTravelersHasRoomFor.
  ///
  /// In en, this message translates to:
  /// **'Has room for {weight} kg'**
  String findTravelersHasRoomFor(String weight);

  /// No description provided for @findTravelersDeliveries.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No deliveries yet} =1{1 delivery} other{{count} deliveries}}'**
  String findTravelersDeliveries(int count);

  /// No description provided for @discoveryDetourSmall.
  ///
  /// In en, this message translates to:
  /// **'Barely a detour'**
  String get discoveryDetourSmall;

  /// No description provided for @discoveryDetourModerate.
  ///
  /// In en, this message translates to:
  /// **'Small detour'**
  String get discoveryDetourModerate;

  /// No description provided for @discoveryDetourLarge.
  ///
  /// In en, this message translates to:
  /// **'Noticeable detour'**
  String get discoveryDetourLarge;

  /// No description provided for @offerProposeTitle.
  ///
  /// In en, this message translates to:
  /// **'Request to carry'**
  String get offerProposeTitle;

  /// No description provided for @offerLoweredBoost.
  ///
  /// In en, this message translates to:
  /// **'The sender lowered the Boost. New total {amount}.'**
  String offerLoweredBoost(String amount);

  /// No description provided for @offerTravelerMustConfirm.
  ///
  /// In en, this message translates to:
  /// **'The traveler must confirm the new total first.'**
  String get offerTravelerMustConfirm;

  /// No description provided for @offerAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get offerAccept;

  /// No description provided for @offerDecline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get offerDecline;

  /// No description provided for @offerWithdraw.
  ///
  /// In en, this message translates to:
  /// **'Withdraw request'**
  String get offerWithdraw;

  /// No description provided for @offerAwaitingYou.
  ///
  /// In en, this message translates to:
  /// **'Your move'**
  String get offerAwaitingYou;

  /// No description provided for @offerStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get offerStatusPending;

  /// No description provided for @offerStatusAccepted.
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get offerStatusAccepted;

  /// No description provided for @offerStatusDeclined.
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get offerStatusDeclined;

  /// No description provided for @offerStatusWithdrawn.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn'**
  String get offerStatusWithdrawn;

  /// No description provided for @offerStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get offerStatusExpired;

  /// No description provided for @offerDeclineConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Decline this request?'**
  String get offerDeclineConfirmTitle;

  /// No description provided for @offerDeclineConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The other side will be told. This parcel closes for this trip.'**
  String get offerDeclineConfirmBody;

  /// No description provided for @offerAcceptTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'You’re paid 48 hours after delivery. You can chat once you say yes.'**
  String get offerAcceptTravelerBody;

  /// No description provided for @offerAcceptTravelerConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Receive {amount} for this delivery?'**
  String offerAcceptTravelerConfirmTitle(String amount);

  /// No description provided for @offerPayoutCurrencyTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose how you\'ll be paid'**
  String get offerPayoutCurrencyTitle;

  /// No description provided for @offerPayoutCurrencyTraveler.
  ///
  /// In en, this message translates to:
  /// **'Before you accept, choose the currency you want to be paid in. Your bank details can wait until later.'**
  String get offerPayoutCurrencyTraveler;

  /// No description provided for @offerChoosePayoutCurrency.
  ///
  /// In en, this message translates to:
  /// **'Choose payout currency'**
  String get offerChoosePayoutCurrency;

  /// No description provided for @offerCannotAcceptTitle.
  ///
  /// In en, this message translates to:
  /// **'This offer can\'t be accepted yet'**
  String get offerCannotAcceptTitle;

  /// No description provided for @offerDepositRouteTraveler.
  ///
  /// In en, this message translates to:
  /// **'Wassla can\'t pay you for this parcel with your current payout choice, so this offer can\'t be accepted yet. Check your payout methods, or look at other parcels.'**
  String get offerDepositRouteTraveler;

  /// No description provided for @offerPaymentsPaused.
  ///
  /// In en, this message translates to:
  /// **'Accepting offers is paused while payments are being set up. Please try again later.'**
  String get offerPaymentsPaused;

  /// No description provided for @offerNoLongerFits.
  ///
  /// In en, this message translates to:
  /// **'The parcel or the trip changed, and they no longer fit together.'**
  String get offerNoLongerFits;

  /// No description provided for @offerEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No request yet'**
  String get offerEmptyTitle;

  /// No description provided for @offerEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'A request to carry a parcel will show up here.'**
  String get offerEmptyBody;

  /// No description provided for @paymentTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get paymentTitle;

  /// No description provided for @paymentChooseProvider.
  ///
  /// In en, this message translates to:
  /// **'How would you like to pay?'**
  String get paymentChooseProvider;

  /// No description provided for @paymentProviderStripe.
  ///
  /// In en, this message translates to:
  /// **'Card, in euros'**
  String get paymentProviderStripe;

  /// No description provided for @paymentProviderStripeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Visa, Mastercard and other cards'**
  String get paymentProviderStripeSubtitle;

  /// No description provided for @paymentProviderChargily.
  ///
  /// In en, this message translates to:
  /// **'CIB or Edahabia card, in dinars'**
  String get paymentProviderChargily;

  /// No description provided for @paymentProviderChargilySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Algerian cards — CIB and Edahabia'**
  String get paymentProviderChargilySubtitle;

  /// No description provided for @paymentProviderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable right now'**
  String get paymentProviderUnavailable;

  /// No description provided for @paymentProviderNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Not available yet'**
  String get paymentProviderNotConfigured;

  /// No description provided for @paymentProviderDisabled.
  ///
  /// In en, this message translates to:
  /// **'Temporarily switched off'**
  String get paymentProviderDisabled;

  /// No description provided for @paymentProviderConfigurationInvalid.
  ///
  /// In en, this message translates to:
  /// **'Not ready yet'**
  String get paymentProviderConfigurationInvalid;

  /// No description provided for @paymentProviderAmountTooSmall.
  ///
  /// In en, this message translates to:
  /// **'Below this method\'s minimum'**
  String get paymentProviderAmountTooSmall;

  /// No description provided for @paymentCheckoutFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We could not start this payment'**
  String get paymentCheckoutFailedTitle;

  /// No description provided for @paymentCheckoutFailedBody.
  ///
  /// In en, this message translates to:
  /// **'The payment provider refused to open a checkout. Nothing has been charged. Try the other method, or come back shortly.'**
  String get paymentCheckoutFailedBody;

  /// No description provided for @paymentRailEquivalent.
  ///
  /// In en, this message translates to:
  /// **'Equivalent to {amount}'**
  String paymentRailEquivalent(String amount);

  /// No description provided for @paymentRailRate.
  ///
  /// In en, this message translates to:
  /// **'€1 = {rate} DA'**
  String paymentRailRate(String rate);

  /// No description provided for @paymentRailRateLocked.
  ///
  /// In en, this message translates to:
  /// **'The rate is locked when you start the payment. The delivery price stays in euros.'**
  String get paymentRailRateLocked;

  /// No description provided for @a11yPaymentRailCharge.
  ///
  /// In en, this message translates to:
  /// **'{provider}, charges {amount}'**
  String a11yPaymentRailCharge(String provider, String amount);

  /// No description provided for @paymentNoProvidersTitle.
  ///
  /// In en, this message translates to:
  /// **'No payment method available'**
  String get paymentNoProvidersTitle;

  /// No description provided for @paymentNoProvidersBody.
  ///
  /// In en, this message translates to:
  /// **'Payment is temporarily unavailable. Nothing has been charged and your delivery is unaffected.'**
  String get paymentNoProvidersBody;

  /// No description provided for @paymentPayAction.
  ///
  /// In en, this message translates to:
  /// **'Pay {amount}'**
  String paymentPayAction(String amount);

  /// No description provided for @paymentOpeningProvider.
  ///
  /// In en, this message translates to:
  /// **'Opening secure checkout…'**
  String get paymentOpeningProvider;

  /// No description provided for @paymentFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment didn\'t go through'**
  String get paymentFailedTitle;

  /// No description provided for @paymentFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing was charged. You can try again.'**
  String get paymentFailedBody;

  /// No description provided for @paymentStatusRequired.
  ///
  /// In en, this message translates to:
  /// **'Payment needed'**
  String get paymentStatusRequired;

  /// No description provided for @paymentStatusPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get paymentStatusPaid;

  /// No description provided for @paymentStatusRefundPending.
  ///
  /// In en, this message translates to:
  /// **'Refund on the way'**
  String get paymentStatusRefundPending;

  /// No description provided for @paymentStatusPartiallyRefunded.
  ///
  /// In en, this message translates to:
  /// **'Partly refunded'**
  String get paymentStatusPartiallyRefunded;

  /// No description provided for @paymentStatusRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get paymentStatusRefunded;

  /// No description provided for @paymentRedirectNotProof.
  ///
  /// In en, this message translates to:
  /// **'We confirm every payment with the provider before marking it paid.'**
  String get paymentRedirectNotProof;

  /// No description provided for @guestPayTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment request'**
  String get guestPayTitle;

  /// No description provided for @guestPayAsked.
  ///
  /// In en, this message translates to:
  /// **'You’re asked to pay'**
  String get guestPayAsked;

  /// No description provided for @guestPayWith.
  ///
  /// In en, this message translates to:
  /// **'Pay with'**
  String get guestPayWith;

  /// No description provided for @guestPayNoAccount.
  ///
  /// In en, this message translates to:
  /// **'You don’t need an account.'**
  String get guestPayNoAccount;

  /// No description provided for @guestPayPaidTitle.
  ///
  /// In en, this message translates to:
  /// **'This is already paid'**
  String get guestPayPaidTitle;

  /// No description provided for @guestPayPaidBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing more to do. You can close this page.'**
  String get guestPayPaidBody;

  /// No description provided for @guestPayLessThanHour.
  ///
  /// In en, this message translates to:
  /// **'less than an hour'**
  String get guestPayLessThanHour;

  /// No description provided for @guestPayHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more hour} other{{count} more hours}}'**
  String guestPayHours(int count);

  /// No description provided for @guestPayDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more day} other{{count} more days}}'**
  String guestPayDays(int count);

  /// No description provided for @guestPayValidFor.
  ///
  /// In en, this message translates to:
  /// **'This link works for {duration}.'**
  String guestPayValidFor(String duration);

  /// No description provided for @guestPayPayerEmail.
  ///
  /// In en, this message translates to:
  /// **'Email for your receipt'**
  String get guestPayPayerEmail;

  /// No description provided for @guestPayPayerEmailHelp.
  ///
  /// In en, this message translates to:
  /// **'Also used if you get a refund. No account is created.'**
  String get guestPayPayerEmailHelp;

  /// No description provided for @guestPayInvalidTitle.
  ///
  /// In en, this message translates to:
  /// **'This link is no longer active'**
  String get guestPayInvalidTitle;

  /// No description provided for @guestPayInvalidBody.
  ///
  /// In en, this message translates to:
  /// **'It may have expired or been stopped by the person who sent it. If a payment is still needed, ask them for a new link.'**
  String get guestPayInvalidBody;

  /// No description provided for @recipientTitle.
  ///
  /// In en, this message translates to:
  /// **'Who receives it?'**
  String get recipientTitle;

  /// No description provided for @recipientName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get recipientName;

  /// No description provided for @recipientEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get recipientEmail;

  /// No description provided for @recipientEmailUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This email cannot be used. Enter another email for the recipient.'**
  String get recipientEmailUnavailable;

  /// No description provided for @recipientEmailConflictAfterPickup.
  ///
  /// In en, this message translates to:
  /// **'The recipient email cannot be used. Contact support to update it.'**
  String get recipientEmailConflictAfterPickup;

  /// No description provided for @recipientLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get recipientLanguage;

  /// No description provided for @recipientPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone (optional)'**
  String get recipientPhone;

  /// No description provided for @recipientNote.
  ///
  /// In en, this message translates to:
  /// **'Note for the recipient (optional)'**
  String get recipientNote;

  /// No description provided for @recipientSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get recipientSave;

  /// No description provided for @recipientSaved.
  ///
  /// In en, this message translates to:
  /// **'Recipient saved'**
  String get recipientSaved;

  /// No description provided for @recipientRequiredBody.
  ///
  /// In en, this message translates to:
  /// **'Add the recipient to get your pickup code.'**
  String get recipientRequiredBody;

  /// No description provided for @recipientRecordedForTraveler.
  ///
  /// In en, this message translates to:
  /// **'The sender has provided the recipient\'s details.'**
  String get recipientRecordedForTraveler;

  /// No description provided for @pickupSenderReveal.
  ///
  /// In en, this message translates to:
  /// **'Show my code'**
  String get pickupSenderReveal;

  /// No description provided for @pickupSenderWarning.
  ///
  /// In en, this message translates to:
  /// **'Never send this code in a message'**
  String get pickupSenderWarning;

  /// No description provided for @pickupTravelerExplainer.
  ///
  /// In en, this message translates to:
  /// **'Ask the sender for their pickup code when they hand you the parcel.'**
  String get pickupTravelerExplainer;

  /// No description provided for @pickupCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Pickup code'**
  String get pickupCodeLabel;

  /// No description provided for @pickupConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Confirm collection'**
  String get pickupConfirmAction;

  /// No description provided for @pickupConfirmedTitle.
  ///
  /// In en, this message translates to:
  /// **'Pickup confirmed'**
  String get pickupConfirmedTitle;

  /// No description provided for @pickupConfirmedBody.
  ///
  /// In en, this message translates to:
  /// **'You\'re carrying this parcel now.'**
  String get pickupConfirmedBody;

  /// No description provided for @pickupAwaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting for pickup'**
  String get pickupAwaitingTitle;

  /// No description provided for @pickupAwaitingSenderBody.
  ///
  /// In en, this message translates to:
  /// **'The traveler will ask for your pickup code when you meet.'**
  String get pickupAwaitingSenderBody;

  /// No description provided for @pickupAwaitingTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'Meet the sender and ask for their pickup code.'**
  String get pickupAwaitingTravelerBody;

  /// No description provided for @deliveryTravelerExplainer.
  ///
  /// In en, this message translates to:
  /// **'Let the recipient check the parcel, enter their code, then hand it over.'**
  String get deliveryTravelerExplainer;

  /// No description provided for @deliveryCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Delivery code'**
  String get deliveryCodeLabel;

  /// No description provided for @deliveryConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Confirm delivery'**
  String get deliveryConfirmAction;

  /// No description provided for @deliveryConfirmedTitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery confirmed'**
  String get deliveryConfirmedTitle;

  /// No description provided for @deliveryConfirmedTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'Thank you. Your payout is being prepared.'**
  String get deliveryConfirmedTravelerBody;

  /// No description provided for @deliveryConfirmedSenderBody.
  ///
  /// In en, this message translates to:
  /// **'Your parcel arrived. Your payment stays protected for a little longer.'**
  String get deliveryConfirmedSenderBody;

  /// No description provided for @deliverySenderTitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery code'**
  String get deliverySenderTitle;

  /// No description provided for @deliveryCodeLockedBody.
  ///
  /// In en, this message translates to:
  /// **'For safety, the delivery code stays locked for 30 minutes after pickup. The recipient hasn\'t been emailed yet either.'**
  String get deliveryCodeLockedBody;

  /// No description provided for @deliveryCodeLockedWhy.
  ///
  /// In en, this message translates to:
  /// **'Why the wait?'**
  String get deliveryCodeLockedWhy;

  /// No description provided for @deliveryCodeLockedWhyBody.
  ///
  /// In en, this message translates to:
  /// **'The pause means a code can\'t be handed over at the same moment as the parcel. It\'s what stops a delivery being marked complete before it happens.'**
  String get deliveryCodeLockedWhyBody;

  /// No description provided for @deliveryCodeSentToRecipient.
  ///
  /// In en, this message translates to:
  /// **'We\'ve emailed the code to {recipient}.'**
  String deliveryCodeSentToRecipient(String recipient);

  /// No description provided for @deliveryCodeReveal.
  ///
  /// In en, this message translates to:
  /// **'Show delivery code'**
  String get deliveryCodeReveal;

  /// No description provided for @deliveryCodeSenderWarning.
  ///
  /// In en, this message translates to:
  /// **'Give it only to your recipient, never to the traveler.'**
  String get deliveryCodeSenderWarning;

  /// No description provided for @deliveryCodeTravelerNever.
  ///
  /// In en, this message translates to:
  /// **'Only the recipient has this code. Ask them for it in person after they check the parcel.'**
  String get deliveryCodeTravelerNever;

  /// No description provided for @codeAttemptsRemaining.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 attempt left} other{{count} attempts left}}'**
  String codeAttemptsRemaining(int count);

  /// No description provided for @codeIncorrect.
  ///
  /// In en, this message translates to:
  /// **'That code isn\'t right. Check it and try again.'**
  String get codeIncorrect;

  /// No description provided for @codeLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong attempts'**
  String get codeLockedTitle;

  /// No description provided for @codeLockedBody.
  ///
  /// In en, this message translates to:
  /// **'Try again at {when}. If you\'re stuck, ask the sender to issue a new code.'**
  String codeLockedBody(String when);

  /// No description provided for @codeRotate.
  ///
  /// In en, this message translates to:
  /// **'Get a new code'**
  String get codeRotate;

  /// No description provided for @codeRotated.
  ///
  /// In en, this message translates to:
  /// **'New code issued. The old one no longer works.'**
  String get codeRotated;

  /// No description provided for @codeRotateConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Issue a new code?'**
  String get codeRotateConfirmTitle;

  /// No description provided for @codeRotateConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The code you already shared will stop working immediately.'**
  String get codeRotateConfirmBody;

  /// No description provided for @codeNotAvailableYet.
  ///
  /// In en, this message translates to:
  /// **'This code isn\'t available yet. Wait for the safety period to end, then try again.'**
  String get codeNotAvailableYet;

  /// No description provided for @protectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment protected'**
  String get protectionTitle;

  /// No description provided for @protectionSenderBody.
  ///
  /// In en, this message translates to:
  /// **'Your payment is held until {when}. If something\'s wrong with the delivery, open a dispute before then.'**
  String protectionSenderBody(String when);

  /// No description provided for @protectionTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'Delivered. Your payout is released after {when}, once the protection window closes.'**
  String protectionTravelerBody(String when);

  /// No description provided for @protectionEnded.
  ///
  /// In en, this message translates to:
  /// **'Protection window closed'**
  String get protectionEnded;

  /// No description provided for @protectionExplainerBody.
  ///
  /// In en, this message translates to:
  /// **'Funds are held pending delivery confirmation and the 48-hour protection period. Wassla releases them only after that period ends and no dispute is open.'**
  String get protectionExplainerBody;

  /// No description provided for @payoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Payout'**
  String get payoutTitle;

  /// No description provided for @payoutStatusNotEligible.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get payoutStatusNotEligible;

  /// No description provided for @payoutStatusEligible.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get payoutStatusEligible;

  /// No description provided for @payoutStatusScheduled.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get payoutStatusScheduled;

  /// No description provided for @payoutStatusProcessing.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get payoutStatusProcessing;

  /// No description provided for @payoutStatusPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get payoutStatusPaid;

  /// No description provided for @payoutStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get payoutStatusFailed;

  /// No description provided for @payoutStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get payoutStatusCancelled;

  /// No description provided for @payoutStatusFrozen.
  ///
  /// In en, this message translates to:
  /// **'On hold'**
  String get payoutStatusFrozen;

  /// No description provided for @payoutFrozenBody.
  ///
  /// In en, this message translates to:
  /// **'A dispute is open on this delivery, so the payout is on hold until it\'s resolved.'**
  String get payoutFrozenBody;

  /// No description provided for @payoutEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No payouts yet'**
  String get payoutEmptyTitle;

  /// No description provided for @payoutEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Complete a delivery and your earnings appear here.'**
  String get payoutEmptyBody;

  /// No description provided for @disputeOpenTitle.
  ///
  /// In en, this message translates to:
  /// **'What went wrong?'**
  String get disputeOpenTitle;

  /// No description provided for @disputeReasonNotDelivered.
  ///
  /// In en, this message translates to:
  /// **'It never arrived'**
  String get disputeReasonNotDelivered;

  /// No description provided for @disputeReasonDamaged.
  ///
  /// In en, this message translates to:
  /// **'It’s damaged'**
  String get disputeReasonDamaged;

  /// No description provided for @disputeReasonWrongItem.
  ///
  /// In en, this message translates to:
  /// **'It’s the wrong item'**
  String get disputeReasonWrongItem;

  /// No description provided for @disputeReasonLate.
  ///
  /// In en, this message translates to:
  /// **'It came too late'**
  String get disputeReasonLate;

  /// Dispute or problem reason when the other person did not come.
  ///
  /// In en, this message translates to:
  /// **'{name} didn’t come'**
  String disputeReasonNoShow(String name);

  /// No description provided for @disputeReasonPayment.
  ///
  /// In en, this message translates to:
  /// **'A money problem'**
  String get disputeReasonPayment;

  /// Notice title on the sender's open-dispute form.
  ///
  /// In en, this message translates to:
  /// **'{name}’s money stops now'**
  String disputeStopsMoneyTitle(String name);

  /// Notice body on the sender's open-dispute form.
  ///
  /// In en, this message translates to:
  /// **'Payment is paused while we check. Wassla can read your chat with {name} while the dispute is open. A refund isn’t guaranteed.'**
  String disputeOpenNoticeSender(String name);

  /// No description provided for @disputeCheckingTitle.
  ///
  /// In en, this message translates to:
  /// **'We’re checking'**
  String get disputeCheckingTitle;

  /// No description provided for @disputeWaitingProofTitle.
  ///
  /// In en, this message translates to:
  /// **'Send us more proof'**
  String get disputeWaitingProofTitle;

  /// No description provided for @disputeStageYouTold.
  ///
  /// In en, this message translates to:
  /// **'You tell us'**
  String get disputeStageYouTold;

  /// No description provided for @disputeStageOtherTold.
  ///
  /// In en, this message translates to:
  /// **'{name} told us'**
  String disputeStageOtherTold(String name);

  /// No description provided for @disputeStageOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened'**
  String get disputeStageOpened;

  /// No description provided for @disputeStageWeCheck.
  ///
  /// In en, this message translates to:
  /// **'We check'**
  String get disputeStageWeCheck;

  /// No description provided for @disputeStageWeDecide.
  ///
  /// In en, this message translates to:
  /// **'We decide'**
  String get disputeStageWeDecide;

  /// No description provided for @disputeStaysWithUs.
  ///
  /// In en, this message translates to:
  /// **'Your {amount} stays with us'**
  String disputeStaysWithUs(String amount);

  /// No description provided for @disputeStaysWithUsBody.
  ///
  /// In en, this message translates to:
  /// **'Nobody is paid until we decide. A refund isn’t guaranteed.'**
  String get disputeStaysWithUsBody;

  /// No description provided for @disputeWhatYouSent.
  ///
  /// In en, this message translates to:
  /// **'What you sent'**
  String get disputeWhatYouSent;

  /// No description provided for @disputeWhatBothSent.
  ///
  /// In en, this message translates to:
  /// **'What you both sent'**
  String get disputeWhatBothSent;

  /// No description provided for @disputeAddFewWords.
  ///
  /// In en, this message translates to:
  /// **'Add a few words'**
  String get disputeAddFewWords;

  /// No description provided for @disputeDetailsRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Case {reference}, dates, history'**
  String disputeDetailsRowSubtitle(String reference);

  /// No description provided for @disputeDetailsDecidedRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Case {reference}, photos, history'**
  String disputeDetailsDecidedRowSubtitle(String reference);

  /// No description provided for @disputeDecidedRefundSenderTitle.
  ///
  /// In en, this message translates to:
  /// **'You get it all back'**
  String get disputeDecidedRefundSenderTitle;

  /// No description provided for @disputeDecidedRefundTravelerTitle.
  ///
  /// In en, this message translates to:
  /// **'The sender gets a refund'**
  String get disputeDecidedRefundTravelerTitle;

  /// No description provided for @disputeDecidedTravelerPaidSenderTitle.
  ///
  /// In en, this message translates to:
  /// **'We paid {name}'**
  String disputeDecidedTravelerPaidSenderTitle(String name);

  /// No description provided for @disputeDecidedTravelerPaidTravelerTitle.
  ///
  /// In en, this message translates to:
  /// **'You get your full pay'**
  String get disputeDecidedTravelerPaidTravelerTitle;

  /// No description provided for @disputeDecidedSplitSenderTitle.
  ///
  /// In en, this message translates to:
  /// **'You get part of it back'**
  String get disputeDecidedSplitSenderTitle;

  /// No description provided for @disputeDecidedSplitTravelerTitle.
  ///
  /// In en, this message translates to:
  /// **'You get part of your pay'**
  String get disputeDecidedSplitTravelerTitle;

  /// No description provided for @disputeFromName.
  ///
  /// In en, this message translates to:
  /// **'{parcel}, from {name}'**
  String disputeFromName(String parcel, String name);

  /// No description provided for @disputeOfYouPaid.
  ///
  /// In en, this message translates to:
  /// **'of the {amount} you paid'**
  String disputeOfYouPaid(String amount);

  /// No description provided for @disputeInsteadOf.
  ///
  /// In en, this message translates to:
  /// **'instead of {amount}'**
  String disputeInsteadOf(String amount);

  /// No description provided for @disputeWhyLabel.
  ///
  /// In en, this message translates to:
  /// **'Why'**
  String get disputeWhyLabel;

  /// No description provided for @disputeBackHowPaidTitle.
  ///
  /// In en, this message translates to:
  /// **'Back the way you paid'**
  String get disputeBackHowPaidTitle;

  /// No description provided for @disputeDecisionNotReceiptShort.
  ///
  /// In en, this message translates to:
  /// **'This is our decision, not proof the money has arrived yet. Check your payment method.'**
  String get disputeDecisionNotReceiptShort;

  /// No description provided for @disputeNoRefundSentTitle.
  ///
  /// In en, this message translates to:
  /// **'No refund is sent'**
  String get disputeNoRefundSentTitle;

  /// No description provided for @disputeNoPayoutSentTitle.
  ///
  /// In en, this message translates to:
  /// **'No pay for this delivery'**
  String get disputeNoPayoutSentTitle;

  /// No description provided for @disputeSentLikeOtherPayTitle.
  ///
  /// In en, this message translates to:
  /// **'Sent like your other pay'**
  String get disputeSentLikeOtherPayTitle;

  /// No description provided for @disputeFollowInYourMoney.
  ///
  /// In en, this message translates to:
  /// **'Follow it in Your money'**
  String get disputeFollowInYourMoney;

  /// No description provided for @disputeSeeDelivery.
  ///
  /// In en, this message translates to:
  /// **'See the delivery'**
  String get disputeSeeDelivery;

  /// No description provided for @disputeDescription.
  ///
  /// In en, this message translates to:
  /// **'What happened?'**
  String get disputeDescription;

  /// No description provided for @disputeDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'What you expected, and what actually happened'**
  String get disputeDescriptionHint;

  /// No description provided for @disputeSubmit.
  ///
  /// In en, this message translates to:
  /// **'Next: add photos'**
  String get disputeSubmit;

  /// No description provided for @disputeStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get disputeStatusOpen;

  /// No description provided for @disputeStatusAwaitingEvidence.
  ///
  /// In en, this message translates to:
  /// **'Waiting for evidence'**
  String get disputeStatusAwaitingEvidence;

  /// No description provided for @disputeStatusUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Being reviewed'**
  String get disputeStatusUnderReview;

  /// No description provided for @disputeStatusResolved.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get disputeStatusResolved;

  /// No description provided for @disputeStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get disputeStatusClosed;

  /// No description provided for @disputeEvidenceTitle.
  ///
  /// In en, this message translates to:
  /// **'Evidence'**
  String get disputeEvidenceTitle;

  /// No description provided for @disputeAddPhoto.
  ///
  /// In en, this message translates to:
  /// **'Add a photo'**
  String get disputeAddPhoto;

  /// No description provided for @disputeAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add a note'**
  String get disputeAddNote;

  /// No description provided for @disputeUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading… {percent}%'**
  String disputeUploading(int percent);

  /// No description provided for @disputeFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That file is too large. The limit is {limit}.'**
  String disputeFileTooLarge(String limit);

  /// No description provided for @disputeFileTypeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Choose a JPEG, PNG or WebP photo.'**
  String get disputeFileTypeNotAllowed;

  /// No description provided for @disputeEvidenceLimitReached.
  ///
  /// In en, this message translates to:
  /// **'You\'ve added the maximum number of items.'**
  String get disputeEvidenceLimitReached;

  /// No description provided for @disputeResolutionTitle.
  ///
  /// In en, this message translates to:
  /// **'Decision'**
  String get disputeResolutionTitle;

  /// No description provided for @disputeResolutionRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refund decided for the sender'**
  String get disputeResolutionRefunded;

  /// No description provided for @disputeResolutionTravelerPaid.
  ///
  /// In en, this message translates to:
  /// **'Payout decided for the traveler'**
  String get disputeResolutionTravelerPaid;

  /// No description provided for @disputeResolutionPartial.
  ///
  /// In en, this message translates to:
  /// **'Shared between both sides'**
  String get disputeResolutionPartial;

  /// No description provided for @disputeWindowClosedTitle.
  ///
  /// In en, this message translates to:
  /// **'The dispute window has closed'**
  String get disputeWindowClosedTitle;

  /// No description provided for @disputeWindowClosedBody.
  ///
  /// In en, this message translates to:
  /// **'Disputes can be opened for 48 hours after delivery.'**
  String get disputeWindowClosedBody;

  /// No description provided for @cancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this delivery?'**
  String get cancelTitle;

  /// No description provided for @cancelConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Cancel the delivery'**
  String get cancelConfirmAction;

  /// No description provided for @cancelKeepAction.
  ///
  /// In en, this message translates to:
  /// **'Keep it'**
  String get cancelKeepAction;

  /// No description provided for @cancelYouGetBack.
  ///
  /// In en, this message translates to:
  /// **'You get back'**
  String get cancelYouGetBack;

  /// No description provided for @cancelNotRefundedTitle.
  ///
  /// In en, this message translates to:
  /// **'{amount} isn’t refunded'**
  String cancelNotRefundedTitle(String amount);

  /// No description provided for @cancelLateReason.
  ///
  /// In en, this message translates to:
  /// **'Pickup is close. It covers {name}’s time and Wassla’s service.'**
  String cancelLateReason(String name);

  /// No description provided for @cancelFreeUntil.
  ///
  /// In en, this message translates to:
  /// **'Free until {deadline}'**
  String cancelFreeUntil(String deadline);

  /// No description provided for @cancelFullRefund.
  ///
  /// In en, this message translates to:
  /// **'You\'ll be refunded in full.'**
  String get cancelFullRefund;

  /// No description provided for @cancelWithCompensation.
  ///
  /// In en, this message translates to:
  /// **'Because it\'s close to pickup, part of your payment isn\'t refunded. It covers the traveler\'s time and Wassla\'s service.'**
  String get cancelWithCompensation;

  /// No description provided for @cancelNotAllowedTitle.
  ///
  /// In en, this message translates to:
  /// **'This can\'t be cancelled here'**
  String get cancelNotAllowedTitle;

  /// No description provided for @cancelAfterPickupBody.
  ///
  /// In en, this message translates to:
  /// **'The parcel has already been picked up. If something\'s wrong, open a dispute instead.'**
  String get cancelAfterPickupBody;

  /// No description provided for @cancelOutcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'What happens'**
  String get cancelOutcomeTitle;

  /// No description provided for @cancelCancelledTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get cancelCancelledTitle;

  /// No description provided for @cancelRefundOnWay.
  ///
  /// In en, this message translates to:
  /// **'Your refund is on the way.'**
  String get cancelRefundOnWay;

  /// No description provided for @ratingTitle.
  ///
  /// In en, this message translates to:
  /// **'How was your experience?'**
  String get ratingTitle;

  /// No description provided for @ratingHowWas.
  ///
  /// In en, this message translates to:
  /// **'How was {name}?'**
  String ratingHowWas(String name);

  /// No description provided for @ratingBlindNoteNamed.
  ///
  /// In en, this message translates to:
  /// **'{name} sees it once you have both left one, or when the time is up.'**
  String ratingBlindNoteNamed(String name);

  /// No description provided for @ratingSenderPrompt.
  ///
  /// In en, this message translates to:
  /// **'Rate the traveler'**
  String get ratingSenderPrompt;

  /// No description provided for @ratingTravelerPrompt.
  ///
  /// In en, this message translates to:
  /// **'Rate the sender'**
  String get ratingTravelerPrompt;

  /// No description provided for @ratingScoreLabel.
  ///
  /// In en, this message translates to:
  /// **'{score} out of 5'**
  String ratingScoreLabel(int score);

  /// No description provided for @ratingTagsLabel.
  ///
  /// In en, this message translates to:
  /// **'What stood out?'**
  String get ratingTagsLabel;

  /// No description provided for @ratingTagCommunication.
  ///
  /// In en, this message translates to:
  /// **'Good communication'**
  String get ratingTagCommunication;

  /// No description provided for @ratingTagPunctual.
  ///
  /// In en, this message translates to:
  /// **'On time'**
  String get ratingTagPunctual;

  /// No description provided for @ratingTagCarefulHandling.
  ///
  /// In en, this message translates to:
  /// **'Careful with the parcel'**
  String get ratingTagCarefulHandling;

  /// No description provided for @ratingTagClearInstructions.
  ///
  /// In en, this message translates to:
  /// **'Clear instructions'**
  String get ratingTagClearInstructions;

  /// No description provided for @ratingTagFriendly.
  ///
  /// In en, this message translates to:
  /// **'Friendly'**
  String get ratingTagFriendly;

  /// No description provided for @ratingTagLate.
  ///
  /// In en, this message translates to:
  /// **'Late'**
  String get ratingTagLate;

  /// No description provided for @ratingTagPoorCommunication.
  ///
  /// In en, this message translates to:
  /// **'Poor communication'**
  String get ratingTagPoorCommunication;

  /// No description provided for @ratingTagDamaged.
  ///
  /// In en, this message translates to:
  /// **'Damaged parcel'**
  String get ratingTagDamaged;

  /// No description provided for @ratingCommentLabel.
  ///
  /// In en, this message translates to:
  /// **'Anything else? (optional)'**
  String get ratingCommentLabel;

  /// No description provided for @ratingSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send my review'**
  String get ratingSubmit;

  /// No description provided for @ratingWaitingForOther.
  ///
  /// In en, this message translates to:
  /// **'Your rating is saved. You\'ll see theirs once they\'ve rated you too.'**
  String get ratingWaitingForOther;

  /// No description provided for @ratingHiddenUntilBoth.
  ///
  /// In en, this message translates to:
  /// **'Hidden until you both rate'**
  String get ratingHiddenUntilBoth;

  /// No description provided for @ratingWindowClosed.
  ///
  /// In en, this message translates to:
  /// **'The rating window has closed.'**
  String get ratingWindowClosed;

  /// No description provided for @ratingEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No ratings yet'**
  String get ratingEmptyTitle;

  /// No description provided for @ratingEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Ratings appear after a delivery is completed.'**
  String get ratingEmptyBody;

  /// No description provided for @boostExplainer.
  ///
  /// In en, this message translates to:
  /// **'Travelers see your parcel first.'**
  String get boostExplainer;

  /// No description provided for @chatTitle.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get chatTitle;

  /// No description provided for @chatEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No conversations'**
  String get chatEmptyTitle;

  /// No description provided for @chatEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Chat opens once a delivery is paid for.'**
  String get chatEmptyBody;

  /// No description provided for @chatThreadEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Say hello'**
  String get chatThreadEmptyTitle;

  /// No description provided for @chatThreadEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Arrange where and when to meet.'**
  String get chatThreadEmptyBody;

  /// No description provided for @chatComposerHint.
  ///
  /// In en, this message translates to:
  /// **'Write a message'**
  String get chatComposerHint;

  /// No description provided for @chatSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get chatSend;

  /// No description provided for @chatSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get chatSending;

  /// No description provided for @chatClosedTitle.
  ///
  /// In en, this message translates to:
  /// **'This conversation is closed'**
  String get chatClosedTitle;

  /// No description provided for @chatClosedBody.
  ///
  /// In en, this message translates to:
  /// **'You can still read it, but new messages aren\'t possible.'**
  String get chatClosedBody;

  /// No description provided for @chatUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Chat isn\'t available yet'**
  String get chatUnavailableTitle;

  /// No description provided for @chatUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'Chat opens for this delivery once payment is confirmed.'**
  String get chatUnavailableBody;

  /// No description provided for @chatNeverShareCodes.
  ///
  /// In en, this message translates to:
  /// **'Never send a secret code here.'**
  String get chatNeverShareCodes;

  /// No description provided for @chatAddPhoto.
  ///
  /// In en, this message translates to:
  /// **'Add a photo'**
  String get chatAddPhoto;

  /// No description provided for @chatPhotoSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Send a photo'**
  String get chatPhotoSheetTitle;

  /// No description provided for @chatPhotoTake.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get chatPhotoTake;

  /// No description provided for @chatPhotoChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose from your photos'**
  String get chatPhotoChoose;

  /// No description provided for @chatPhotoLimitHint.
  ///
  /// In en, this message translates to:
  /// **'Up to 5 at once'**
  String get chatPhotoLimitHint;

  /// No description provided for @chatPhotoPreviewTo.
  ///
  /// In en, this message translates to:
  /// **'To {name}'**
  String chatPhotoPreviewTo(String name);

  /// No description provided for @chatPhotoCaptionHint.
  ///
  /// In en, this message translates to:
  /// **'Add a few words'**
  String get chatPhotoCaptionHint;

  /// No description provided for @chatPhotoRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get chatPhotoRemove;

  /// No description provided for @chatPhotoAddMore.
  ///
  /// In en, this message translates to:
  /// **'Add more photos'**
  String get chatPhotoAddMore;

  /// No description provided for @chatPhotoExpired.
  ///
  /// In en, this message translates to:
  /// **'Photo no longer available'**
  String get chatPhotoExpired;

  /// No description provided for @chatPhotoTapToReload.
  ///
  /// In en, this message translates to:
  /// **'Tap to load again'**
  String get chatPhotoTapToReload;

  /// No description provided for @chatPhotoLastMessage.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get chatPhotoLastMessage;

  /// No description provided for @chatPhotoFrom.
  ///
  /// In en, this message translates to:
  /// **'Photo from {name}, {time}'**
  String chatPhotoFrom(String name, String time);

  /// No description provided for @chatPhotoMine.
  ///
  /// In en, this message translates to:
  /// **'Your photo, {time}'**
  String chatPhotoMine(String time);

  /// No description provided for @chatPhotoFromNoTime.
  ///
  /// In en, this message translates to:
  /// **'Photo from {name}'**
  String chatPhotoFromNoTime(String name);

  /// No description provided for @chatPhotoMineNoTime.
  ///
  /// In en, this message translates to:
  /// **'Your photo'**
  String get chatPhotoMineNoTime;

  /// No description provided for @chatPhotoCloseViewer.
  ///
  /// In en, this message translates to:
  /// **'Close photo'**
  String get chatPhotoCloseViewer;

  /// No description provided for @chatPhotoInvalid.
  ///
  /// In en, this message translates to:
  /// **'This photo couldn\'t be sent. Choose another one.'**
  String get chatPhotoInvalid;

  /// No description provided for @chatMessageNotSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent. It\'s still here.'**
  String get chatMessageNotSent;

  /// No description provided for @chatTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get chatTryAgain;

  /// No description provided for @chatDeletePending.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get chatDeletePending;

  /// No description provided for @chatOfflineBanner.
  ///
  /// In en, this message translates to:
  /// **'No internet. Your messages will be sent when you\'re back online.'**
  String get chatOfflineBanner;

  /// No description provided for @notificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notificationsTitle;

  /// No description provided for @notificationsMarkAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all as read'**
  String get notificationsMarkAllRead;

  /// No description provided for @notificationsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing new'**
  String get notificationsEmptyTitle;

  /// No description provided for @notificationsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Offers, payments and delivery updates show up here.'**
  String get notificationsEmptyBody;

  /// No description provided for @profileTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTitle;

  /// No description provided for @profilePhotoTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile photo'**
  String get profilePhotoTitle;

  /// No description provided for @profilePhotoHelpEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add a photo so people recognise you. It\'s optional. Anyone who sees your first name also sees your photo, visitors included.'**
  String get profilePhotoHelpEmpty;

  /// No description provided for @profilePhotoHelpActive.
  ///
  /// In en, this message translates to:
  /// **'Anyone who sees your first name also sees this photo, visitors included.'**
  String get profilePhotoHelpActive;

  /// No description provided for @profilePhotoTake.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get profilePhotoTake;

  /// No description provided for @profilePhotoChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose from library'**
  String get profilePhotoChoose;

  /// No description provided for @profilePhotoRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get profilePhotoRemove;

  /// No description provided for @profilePhotoView.
  ///
  /// In en, this message translates to:
  /// **'View photo'**
  String get profilePhotoView;

  /// No description provided for @profilePhotoUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading your photo…'**
  String get profilePhotoUploading;

  /// No description provided for @profilePhotoUpdated.
  ///
  /// In en, this message translates to:
  /// **'Photo updated'**
  String get profilePhotoUpdated;

  /// No description provided for @profilePhotoRemoved.
  ///
  /// In en, this message translates to:
  /// **'Photo removed'**
  String get profilePhotoRemoved;

  /// No description provided for @profilePhotoRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove your photo?'**
  String get profilePhotoRemoveTitle;

  /// No description provided for @profilePhotoRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'People will see your initials instead. You can add a new photo at any time.'**
  String get profilePhotoRemoveBody;

  /// No description provided for @profilePhotoWassla.
  ///
  /// In en, this message translates to:
  /// **'Wassla removed your photo'**
  String get profilePhotoWassla;

  /// No description provided for @profilePhotoWasslaBody.
  ///
  /// In en, this message translates to:
  /// **'It didn\'t follow our rules. You can add a different photo.'**
  String get profilePhotoWasslaBody;

  /// The reason Wassla's staff gave for removing the member's profile photo.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String profilePhotoWasslaReason(String reason);

  /// No description provided for @profilePhotoDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get profilePhotoDismiss;

  /// No description provided for @profilePhotoTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That image is too large. Choose one under 10 MB.'**
  String get profilePhotoTooLarge;

  /// No description provided for @profilePhotoTypeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'That file type isn\'t accepted. Use a JPEG, PNG or WebP image.'**
  String get profilePhotoTypeNotAllowed;

  /// No description provided for @profilePhotoAccountInactive.
  ///
  /// In en, this message translates to:
  /// **'Your account can\'t add a photo right now. Contact support if you think this is a mistake.'**
  String get profilePhotoAccountInactive;

  /// No description provided for @profilePhotoStorageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Photo storage is unavailable right now. Your photo is still selected. Try again in a moment.'**
  String get profilePhotoStorageUnavailable;

  /// No description provided for @profilePhotoOffline.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Your photo is still selected. Try again once you\'re connected.'**
  String get profilePhotoOffline;

  /// No description provided for @profilePhotoFailed.
  ///
  /// In en, this message translates to:
  /// **'Your photo didn\'t upload. It\'s still selected. Try again.'**
  String get profilePhotoFailed;

  /// No description provided for @profilePhotoChanged.
  ///
  /// In en, this message translates to:
  /// **'Your photo changed since this page opened. This is the current one: try again to replace it.'**
  String get profilePhotoChanged;

  /// No description provided for @profilePhotoPickFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t open your camera or photos. Check that Wassla is allowed to use them in your device settings.'**
  String get profilePhotoPickFailed;

  /// No description provided for @profilePhotoUnreadable.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t read that photo. Choose it again.'**
  String get profilePhotoUnreadable;

  /// No description provided for @photoPickBlocked.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t open your camera or photos safely just now. Try again in a moment.'**
  String get photoPickBlocked;

  /// No description provided for @profilePhotoUncertain.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t be sure that photo was the one you chose, so it wasn\'t used. Choose it again.'**
  String get profilePhotoUncertain;

  /// No description provided for @profilePhotoPrepareFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t get that photo ready. Try again, or choose a different photo.'**
  String get profilePhotoPrepareFailed;

  /// No description provided for @profilePhotoDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard this photo'**
  String get profilePhotoDiscard;

  /// No description provided for @profileVerification.
  ///
  /// In en, this message translates to:
  /// **'Identity verification'**
  String get profileVerification;

  /// No description provided for @profileNotificationSettings.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get profileNotificationSettings;

  /// No description provided for @profileLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get profileLanguage;

  /// No description provided for @profileLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'Device language'**
  String get profileLanguageSystem;

  /// No description provided for @profileAppLanguage.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get profileAppLanguage;

  /// No description provided for @profileAppLanguageHelp.
  ///
  /// In en, this message translates to:
  /// **'What you read inside Wassla. Stored on this phone.'**
  String get profileAppLanguageHelp;

  /// No description provided for @profileEmailLanguage.
  ///
  /// In en, this message translates to:
  /// **'Email language'**
  String get profileEmailLanguage;

  /// No description provided for @profileEmailLanguageHelp.
  ///
  /// In en, this message translates to:
  /// **'What we write to you in: payments, verification, deliveries, disputes and account security. Saved to your account.'**
  String get profileEmailLanguageHelp;

  /// No description provided for @profileEmailLanguageSaved.
  ///
  /// In en, this message translates to:
  /// **'Email language updated'**
  String get profileEmailLanguageSaved;

  /// No description provided for @profileTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms of service'**
  String get profileTerms;

  /// No description provided for @profilePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get profilePrivacy;

  /// Shown when tapping a legal link like Terms or Privacy cannot open in an external browser.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t open that page. Check that you have a browser installed.'**
  String get profileLinkOpenFailed;

  /// No description provided for @profileCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get profileCurrency;

  /// No description provided for @currencyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your currency'**
  String get currencyTitle;

  /// No description provided for @currencyHelp.
  ///
  /// In en, this message translates to:
  /// **'Prices show in it. At first we pick it from your phone.'**
  String get currencyHelp;

  /// No description provided for @currencyName.
  ///
  /// In en, this message translates to:
  /// **'{code, select, EUR{Euro} AED{UAE dirham} USD{US dollar} GBP{British pound} CAD{Canadian dollar} CHF{Swiss franc} MAD{Moroccan dirham} SAR{Saudi riyal} QAR{Qatari riyal} TRY{Turkish lira} CNY{Chinese yuan} other{{code}}}'**
  String currencyName(String code);

  /// No description provided for @profileAppearance.
  ///
  /// In en, this message translates to:
  /// **'Light or dark'**
  String get profileAppearance;

  /// No description provided for @profileAppearanceSystem.
  ///
  /// In en, this message translates to:
  /// **'Match device'**
  String get profileAppearanceSystem;

  /// No description provided for @profileAppearanceLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get profileAppearanceLight;

  /// No description provided for @profileAppearanceDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get profileAppearanceDark;

  /// No description provided for @profileEmailVerified.
  ///
  /// In en, this message translates to:
  /// **'Email verified'**
  String get profileEmailVerified;

  /// No description provided for @profileEmailUnverified.
  ///
  /// In en, this message translates to:
  /// **'Email not verified'**
  String get profileEmailUnverified;

  /// No description provided for @profileMemberSince.
  ///
  /// In en, this message translates to:
  /// **'With Wassla since {date}'**
  String profileMemberSince(String date);

  /// No description provided for @profileVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String profileVersion(String version);

  /// No description provided for @locationSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a place'**
  String get locationSearchTitle;

  /// No description provided for @locationSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search localities and airports'**
  String get locationSearchHint;

  /// No description provided for @locationSearchStart.
  ///
  /// In en, this message translates to:
  /// **'Type a locality, municipality, commune, or airport'**
  String get locationSearchStart;

  /// No description provided for @placeTierWilaya.
  ///
  /// In en, this message translates to:
  /// **'{name} Province'**
  String placeTierWilaya(String name);

  /// No description provided for @placeTierDepartment.
  ///
  /// In en, this message translates to:
  /// **'{name} department'**
  String placeTierDepartment(String name);

  /// No description provided for @placeTierRegion.
  ///
  /// In en, this message translates to:
  /// **'{name} region'**
  String placeTierRegion(String name);

  /// No description provided for @placeTierProvince.
  ///
  /// In en, this message translates to:
  /// **'{name} province'**
  String placeTierProvince(String name);

  /// No description provided for @placeTierAutonomousCommunity.
  ///
  /// In en, this message translates to:
  /// **'{name} autonomous community'**
  String placeTierAutonomousCommunity(String name);

  /// No description provided for @placeTierState.
  ///
  /// In en, this message translates to:
  /// **'{name} state'**
  String placeTierState(String name);

  /// No description provided for @placeTierDistrict.
  ///
  /// In en, this message translates to:
  /// **'{name} district'**
  String placeTierDistrict(String name);

  /// No description provided for @locationTypeAirport.
  ///
  /// In en, this message translates to:
  /// **'Airport'**
  String get locationTypeAirport;

  /// No description provided for @locationAirportServesPlace.
  ///
  /// In en, this message translates to:
  /// **'Serves {place}'**
  String locationAirportServesPlace(String place);

  /// No description provided for @locationAirportNearPlace.
  ///
  /// In en, this message translates to:
  /// **'Near {place}'**
  String locationAirportNearPlace(String place);

  /// Shown under an airport suggested only because it is close to the searched place. It must not read as an official served-city relationship, and it states the distance so the reader can judge it.
  ///
  /// In en, this message translates to:
  /// **'Nearby airport · {distance} km'**
  String locationAirportNearbyDistance(String distance);

  /// No description provided for @locationHiddenUntilFunded.
  ///
  /// In en, this message translates to:
  /// **'Exact address available after payment'**
  String get locationHiddenUntilFunded;

  /// No description provided for @locationSearchEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get locationSearchEmptyTitle;

  /// No description provided for @countryNameAlgeria.
  ///
  /// In en, this message translates to:
  /// **'Algeria'**
  String get countryNameAlgeria;

  /// No description provided for @countryNameFrance.
  ///
  /// In en, this message translates to:
  /// **'France'**
  String get countryNameFrance;

  /// No description provided for @countryNameSpain.
  ///
  /// In en, this message translates to:
  /// **'Spain'**
  String get countryNameSpain;

  /// No description provided for @countryNameGermany.
  ///
  /// In en, this message translates to:
  /// **'Germany'**
  String get countryNameGermany;

  /// No description provided for @countryNameUnitedKingdom.
  ///
  /// In en, this message translates to:
  /// **'United Kingdom'**
  String get countryNameUnitedKingdom;

  /// No description provided for @countryNamePortugal.
  ///
  /// In en, this message translates to:
  /// **'Portugal'**
  String get countryNamePortugal;

  /// No description provided for @countryNameTurkiye.
  ///
  /// In en, this message translates to:
  /// **'Türkiye'**
  String get countryNameTurkiye;

  /// No description provided for @countryNameUnitedArabEmirates.
  ///
  /// In en, this message translates to:
  /// **'United Arab Emirates'**
  String get countryNameUnitedArabEmirates;

  /// No description provided for @countryNameChina.
  ///
  /// In en, this message translates to:
  /// **'China'**
  String get countryNameChina;

  /// No description provided for @countryNameQatar.
  ///
  /// In en, this message translates to:
  /// **'Qatar'**
  String get countryNameQatar;

  /// No description provided for @countryNameSaudiArabia.
  ///
  /// In en, this message translates to:
  /// **'Saudi Arabia'**
  String get countryNameSaudiArabia;

  /// No description provided for @countryNameCanada.
  ///
  /// In en, this message translates to:
  /// **'Canada'**
  String get countryNameCanada;

  /// No description provided for @countryNameUnitedStates.
  ///
  /// In en, this message translates to:
  /// **'United States'**
  String get countryNameUnitedStates;

  /// No description provided for @countryNameMorocco.
  ///
  /// In en, this message translates to:
  /// **'Morocco'**
  String get countryNameMorocco;

  /// No description provided for @countryNameTunisia.
  ///
  /// In en, this message translates to:
  /// **'Tunisia'**
  String get countryNameTunisia;

  /// No description provided for @countryNameBelgium.
  ///
  /// In en, this message translates to:
  /// **'Belgium'**
  String get countryNameBelgium;

  /// No description provided for @countryNameNetherlands.
  ///
  /// In en, this message translates to:
  /// **'Netherlands'**
  String get countryNameNetherlands;

  /// No description provided for @countryNameItaly.
  ///
  /// In en, this message translates to:
  /// **'Italy'**
  String get countryNameItaly;

  /// No description provided for @countryNameSwitzerland.
  ///
  /// In en, this message translates to:
  /// **'Switzerland'**
  String get countryNameSwitzerland;

  /// No description provided for @locationCountryQuestion.
  ///
  /// In en, this message translates to:
  /// **'Which country?'**
  String get locationCountryQuestion;

  /// No description provided for @locationChangeCountry.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get locationChangeCountry;

  /// No description provided for @locationCountriesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No countries are available right now.'**
  String get locationCountriesUnavailable;

  /// No description provided for @locationSelectCountryBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a country above, then search for the town, commune or airport.'**
  String get locationSelectCountryBody;

  /// No description provided for @locationSearchReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Ready when you are'**
  String get locationSearchReadyTitle;

  /// No description provided for @locationSearchHintAirports.
  ///
  /// In en, this message translates to:
  /// **'Search airports'**
  String get locationSearchHintAirports;

  /// No description provided for @locationSearchStartAirports.
  ///
  /// In en, this message translates to:
  /// **'Type an airport name or its three-letter code.'**
  String get locationSearchStartAirports;

  /// No description provided for @locationAirportsOnly.
  ///
  /// In en, this message translates to:
  /// **'This leg flies, so only airports are offered.'**
  String get locationAirportsOnly;

  /// No description provided for @locationAirportsForCity.
  ///
  /// In en, this message translates to:
  /// **'Airports for {city}'**
  String locationAirportsForCity(String city);

  /// No description provided for @locationNoAirportsForCity.
  ///
  /// In en, this message translates to:
  /// **'No airport found for {city}. Search for the nearest one.'**
  String locationNoAirportsForCity(String city);

  /// No description provided for @locationCurrentSelection.
  ///
  /// In en, this message translates to:
  /// **'Currently selected'**
  String get locationCurrentSelection;

  /// No description provided for @locationSearchNoMatch.
  ///
  /// In en, this message translates to:
  /// **'Nothing here matches “{query}”. Check the spelling, or try the nearest larger town.'**
  String locationSearchNoMatch(String query);

  /// No description provided for @locationSearchNoMatchAirports.
  ///
  /// In en, this message translates to:
  /// **'No airport here matches “{query}”. Try the city name, or the three-letter code.'**
  String locationSearchNoMatchAirports(String query);

  /// No description provided for @timelineTitle.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get timelineTitle;

  /// No description provided for @timelineDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get timelineDone;

  /// No description provided for @a11yStatusPrefix.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get a11yStatusPrefix;

  /// No description provided for @a11yMoneyAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get a11yMoneyAmount;

  /// No description provided for @a11yRequiredField.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get a11yRequiredField;

  /// No description provided for @a11yCloseSheet.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get a11yCloseSheet;

  /// No description provided for @a11yLoadingContent.
  ///
  /// In en, this message translates to:
  /// **'Loading content'**
  String get a11yLoadingContent;

  /// No description provided for @a11ySelected.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get a11ySelected;

  /// No description provided for @a11yNotSelected.
  ///
  /// In en, this message translates to:
  /// **'Not selected'**
  String get a11yNotSelected;

  /// No description provided for @a11yExpandSection.
  ///
  /// In en, this message translates to:
  /// **'Expand'**
  String get a11yExpandSection;

  /// No description provided for @a11yCollapseSection.
  ///
  /// In en, this message translates to:
  /// **'Collapse'**
  String get a11yCollapseSection;

  /// No description provided for @disputeCategoryNotDelivered.
  ///
  /// In en, this message translates to:
  /// **'Never arrived'**
  String get disputeCategoryNotDelivered;

  /// No description provided for @disputeCategoryDamaged.
  ///
  /// In en, this message translates to:
  /// **'Arrived damaged'**
  String get disputeCategoryDamaged;

  /// No description provided for @disputeCategoryWrongItem.
  ///
  /// In en, this message translates to:
  /// **'Wrong item'**
  String get disputeCategoryWrongItem;

  /// No description provided for @disputeCategoryLate.
  ///
  /// In en, this message translates to:
  /// **'Arrived too late'**
  String get disputeCategoryLate;

  /// Traveler's dispute reason: the parcel differs from what was described.
  ///
  /// In en, this message translates to:
  /// **'The parcel isn\'t what was described'**
  String get disputeCategoryNotAsDescribed;

  /// No description provided for @disputeCategoryNoShow.
  ///
  /// In en, this message translates to:
  /// **'The other person didn\'t show up'**
  String get disputeCategoryNoShow;

  /// Traveler's dispute reason for no_show.
  ///
  /// In en, this message translates to:
  /// **'The sender didn\'t show up'**
  String get disputeCategorySenderNoShow;

  /// No description provided for @disputeCategoryPayment.
  ///
  /// In en, this message translates to:
  /// **'Something is wrong with the money'**
  String get disputeCategoryPayment;

  /// No description provided for @disputeCategoryOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get disputeCategoryOther;

  /// A weight with its unit.
  ///
  /// In en, this message translates to:
  /// **'{value} kg'**
  String unitWeightKg(String value);

  /// Parcel dimensions.
  ///
  /// In en, this message translates to:
  /// **'{length} × {width} × {height} cm'**
  String unitDimensions(String length, String width, String height);

  /// Remaining declared capacity on a leg.
  ///
  /// In en, this message translates to:
  /// **'{value} kg free'**
  String unitCapacityKg(String value);

  /// A duration of whole hours.
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String unitDurationH(int hours);

  /// A duration in hours and minutes.
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String unitDurationHm(int hours, int minutes);

  /// A duration under an hour.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String unitDurationM(int minutes);

  /// Upper-bounded distance band.
  ///
  /// In en, this message translates to:
  /// **'Under {max} km'**
  String distanceUnder(String max);

  /// A bounded distance band.
  ///
  /// In en, this message translates to:
  /// **'{min}–{max} km'**
  String distanceBetween(String min, String max);

  /// Lower-bounded distance band.
  ///
  /// In en, this message translates to:
  /// **'Over {min} km'**
  String distanceOver(String min);

  /// No description provided for @homeVerifyIdentityTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your identity'**
  String get homeVerifyIdentityTitle;

  /// No description provided for @homeVerifyIdentityBody.
  ///
  /// In en, this message translates to:
  /// **'Travelers must be verified before a journey can go live.'**
  String get homeVerifyIdentityBody;

  /// No description provided for @homeAttentionOfferAwaiting.
  ///
  /// In en, this message translates to:
  /// **'An offer is waiting for your answer'**
  String get homeAttentionOfferAwaiting;

  /// No description provided for @journeyLegCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 leg} other{{count} legs}}'**
  String journeyLegCount(int count);

  /// No description provided for @journeyProofNeeded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 ticket needs checking} other{{count} tickets need checking}}'**
  String journeyProofNeeded(int count);

  /// No description provided for @onboardingGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Create an account'**
  String get onboardingGetStarted;

  /// Screen-reader position in the onboarding carousel.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String onboardingPageOf(int current, int total);

  /// No description provided for @authInvalidCredentials.
  ///
  /// In en, this message translates to:
  /// **'Email or password is incorrect'**
  String get authInvalidCredentials;

  /// No description provided for @authShowPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get authShowPassword;

  /// No description provided for @authHidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get authHidePassword;

  /// No description provided for @authPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get authPhone;

  /// No description provided for @authResetCodeSent.
  ///
  /// In en, this message translates to:
  /// **'If that address has an account, we\'ve sent it a six-digit code.'**
  String get authResetCodeSent;

  /// No description provided for @authChallengeTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your email'**
  String get authChallengeTitle;

  /// No description provided for @authChallengeSignIn.
  ///
  /// In en, this message translates to:
  /// **'If your email and password are correct, look for a six-digit code. If nothing arrives, go back and check your details.'**
  String get authChallengeSignIn;

  /// No description provided for @authChallengeReset.
  ///
  /// In en, this message translates to:
  /// **'If your reset details are correct, look for a second six-digit code. Enter the new code here.'**
  String get authChallengeReset;

  /// No description provided for @authChallengeCode.
  ///
  /// In en, this message translates to:
  /// **'New email code'**
  String get authChallengeCode;

  /// No description provided for @authChallengeInvalid.
  ///
  /// In en, this message translates to:
  /// **'That code is incorrect or has expired. Try again or request a new one.'**
  String get authChallengeInvalid;

  /// No description provided for @authChallengeWait.
  ///
  /// In en, this message translates to:
  /// **'You can request another code after one minute.'**
  String get authChallengeWait;

  /// No description provided for @authResetCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Six-digit code'**
  String get authResetCodeLabel;

  /// No description provided for @authNewPassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get authNewPassword;

  /// No description provided for @authResetDone.
  ///
  /// In en, this message translates to:
  /// **'Password changed. You were signed out everywhere. Sign in with the new password.'**
  String get authResetDone;

  /// No description provided for @authSendCode.
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get authSendCode;

  /// No description provided for @authResendCode.
  ///
  /// In en, this message translates to:
  /// **'Send a new code'**
  String get authResendCode;

  /// No description provided for @authVerifyDone.
  ///
  /// In en, this message translates to:
  /// **'Email verified'**
  String get authVerifyDone;

  /// No description provided for @authTermsHeadline.
  ///
  /// In en, this message translates to:
  /// **'One last step'**
  String get authTermsHeadline;

  /// No description provided for @authTermsBody.
  ///
  /// In en, this message translates to:
  /// **'To keep using Wassla, confirm you are 18 or older and accept our Terms.'**
  String get authTermsBody;

  /// No description provided for @authTermsAcceptPrefix.
  ///
  /// In en, this message translates to:
  /// **'I am 18 or older and I accept the '**
  String get authTermsAcceptPrefix;

  /// No description provided for @authTermsAcceptAnd.
  ///
  /// In en, this message translates to:
  /// **' and the '**
  String get authTermsAcceptAnd;

  /// No description provided for @authTermsAcceptEnd.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get authTermsAcceptEnd;

  /// No description provided for @authTermsAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept and continue'**
  String get authTermsAccept;

  /// No description provided for @authTermsRequired.
  ///
  /// In en, this message translates to:
  /// **'Tick the box to accept the Terms.'**
  String get authTermsRequired;

  /// No description provided for @authVerifyNoCode.
  ///
  /// In en, this message translates to:
  /// **'Nothing arrived? Check your spam folder, then ask for a new code. Only the code in the newest email works.'**
  String get authVerifyNoCode;

  /// No description provided for @kycFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That image is too large. Each photo must be under 8 MB.'**
  String get kycFileTooLarge;

  /// No description provided for @kycFileTypeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Only JPEG and PNG photos are accepted.'**
  String get kycFileTypeNotAllowed;

  /// No description provided for @kycUploading.
  ///
  /// In en, this message translates to:
  /// **'Sending your documents…'**
  String get kycUploading;

  /// No description provided for @kycSubmitAction.
  ///
  /// In en, this message translates to:
  /// **'Send my photos'**
  String get kycSubmitAction;

  /// No description provided for @kycSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Documents received. We\'ll review them shortly.'**
  String get kycSubmitted;

  /// No description provided for @kycSelfieHelp.
  ///
  /// In en, this message translates to:
  /// **'A clear photo of your face, taken now. We compare it with your document.'**
  String get kycSelfieHelp;

  /// No description provided for @kycUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Verification is temporarily unavailable. Please try again shortly.'**
  String get kycUnavailable;

  /// No description provided for @chatBlockedPayAction.
  ///
  /// In en, this message translates to:
  /// **'Go to payment'**
  String get chatBlockedPayAction;

  /// No description provided for @paymentProviderNewCheckoutsDisabled.
  ///
  /// In en, this message translates to:
  /// **'Not taking new payments right now'**
  String get paymentProviderNewCheckoutsDisabled;

  /// No description provided for @paymentProviderPickAnother.
  ///
  /// In en, this message translates to:
  /// **'Try a different payment method.'**
  String get paymentProviderPickAnother;

  /// No description provided for @paymentContinueAction.
  ///
  /// In en, this message translates to:
  /// **'Continue payment'**
  String get paymentContinueAction;

  /// No description provided for @paymentWaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'Your payment is waiting'**
  String get paymentWaitingTitle;

  /// No description provided for @paymentWaitingBody.
  ///
  /// In en, this message translates to:
  /// **'You started this payment but haven\'t finished it. Continue where you left off, or start over.'**
  String get paymentWaitingBody;

  /// No description provided for @paymentOpenFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t open the payment page'**
  String get paymentOpenFailedTitle;

  /// No description provided for @paymentOpenFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Your payment hasn\'t been confirmed. Try again, or start over with a new payment page.'**
  String get paymentOpenFailedBody;

  /// No description provided for @paymentStartOver.
  ///
  /// In en, this message translates to:
  /// **'Start over'**
  String get paymentStartOver;

  /// No description provided for @paymentCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy payment link'**
  String get paymentCopyLink;

  /// No description provided for @paymentPayAnotherWay.
  ///
  /// In en, this message translates to:
  /// **'Or pay another way'**
  String get paymentPayAnotherWay;

  /// No description provided for @paymentCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get paymentCheckAgain;

  /// No description provided for @paymentNothingOutstandingTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing left to pay'**
  String get paymentNothingOutstandingTitle;

  /// No description provided for @paymentNothingOutstandingBody.
  ///
  /// In en, this message translates to:
  /// **'This has already been settled.'**
  String get paymentNothingOutstandingBody;

  /// No description provided for @paymentOrderClosedTitle.
  ///
  /// In en, this message translates to:
  /// **'This can\'t be paid now'**
  String get paymentOrderClosedTitle;

  /// No description provided for @paymentOrderClosedBody.
  ///
  /// In en, this message translates to:
  /// **'This payment was closed or refunded, so no new checkout can be opened.'**
  String get paymentOrderClosedBody;

  /// No description provided for @paymentProofRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Proof is now required'**
  String get paymentProofRequiredTitle;

  /// No description provided for @paymentProofRequiredBody.
  ///
  /// In en, this message translates to:
  /// **'The proof needed for this parcel changed after you posted it. Cancel this unpaid parcel and post it again with the required proof.'**
  String get paymentProofRequiredBody;

  /// No description provided for @requestReadyUntil.
  ///
  /// In en, this message translates to:
  /// **'Available for pickup until'**
  String get requestReadyUntil;

  /// No description provided for @requestPickupToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get requestPickupToday;

  /// No description provided for @requestPickupTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get requestPickupTomorrow;

  /// No description provided for @requestPickupNext7.
  ///
  /// In en, this message translates to:
  /// **'Next 7 days'**
  String get requestPickupNext7;

  /// No description provided for @requestPickupChooseDates.
  ///
  /// In en, this message translates to:
  /// **'Choose dates'**
  String get requestPickupChooseDates;

  /// No description provided for @requestReadyWindow.
  ///
  /// In en, this message translates to:
  /// **'Pickup window'**
  String get requestReadyWindow;

  /// No description provided for @requestReadyWindowHelp.
  ///
  /// In en, this message translates to:
  /// **'A traveler can pick up during this window and leave after it ends if they can deliver by your deadline.'**
  String get requestReadyWindowHelp;

  /// No description provided for @requestDeadlineHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose the latest delivery time, at or after the end of the pickup window.'**
  String get requestDeadlineHelp;

  /// No description provided for @requestDeadlineSameDay.
  ///
  /// In en, this message translates to:
  /// **'Same day'**
  String get requestDeadlineSameDay;

  /// No description provided for @requestDeadlineNextDay.
  ///
  /// In en, this message translates to:
  /// **'Next day'**
  String get requestDeadlineNextDay;

  /// No description provided for @requestDeadlineThreeDays.
  ///
  /// In en, this message translates to:
  /// **'In 3 days'**
  String get requestDeadlineThreeDays;

  /// No description provided for @requestDeadlineChoose.
  ///
  /// In en, this message translates to:
  /// **'Pick a date'**
  String get requestDeadlineChoose;

  /// No description provided for @requestCategoryDocuments.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get requestCategoryDocuments;

  /// No description provided for @requestCategorySmallBox.
  ///
  /// In en, this message translates to:
  /// **'Box'**
  String get requestCategorySmallBox;

  /// No description provided for @requestCategoryElectronics.
  ///
  /// In en, this message translates to:
  /// **'Electronics'**
  String get requestCategoryElectronics;

  /// No description provided for @requestCategoryClothing.
  ///
  /// In en, this message translates to:
  /// **'Clothing'**
  String get requestCategoryClothing;

  /// No description provided for @requestCategoryMedicine.
  ///
  /// In en, this message translates to:
  /// **'Medicine'**
  String get requestCategoryMedicine;

  /// No description provided for @requestCategoryFood.
  ///
  /// In en, this message translates to:
  /// **'Food'**
  String get requestCategoryFood;

  /// No description provided for @requestCategoryBeautyCare.
  ///
  /// In en, this message translates to:
  /// **'Beauty & care'**
  String get requestCategoryBeautyCare;

  /// No description provided for @requestCategoryOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get requestCategoryOther;

  /// No description provided for @requestReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Is this right?'**
  String get requestReviewTitle;

  /// No description provided for @requestConfirmEmailFirst.
  ///
  /// In en, this message translates to:
  /// **'Confirm your email before you post this parcel. You can do it now and carry on here.'**
  String get requestConfirmEmailFirst;

  /// No description provided for @requestDraftKept.
  ///
  /// In en, this message translates to:
  /// **'We kept what you entered last time.'**
  String get requestDraftKept;

  /// No description provided for @requestPostAction.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get requestPostAction;

  /// No description provided for @requestDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Your request'**
  String get requestDetailTitle;

  /// No description provided for @requestRouteNotRecorded.
  ///
  /// In en, this message translates to:
  /// **'Route not recorded'**
  String get requestRouteNotRecorded;

  /// No description provided for @requestMatchesSection.
  ///
  /// In en, this message translates to:
  /// **'Asked'**
  String get requestMatchesSection;

  /// No description provided for @requestNotPublishedTitle.
  ///
  /// In en, this message translates to:
  /// **'Not posted yet'**
  String get requestNotPublishedTitle;

  /// No description provided for @requestAwaitingDepositNotice.
  ///
  /// In en, this message translates to:
  /// **'Travelers see it once you pay.'**
  String get requestAwaitingDepositNotice;

  /// No description provided for @requestFindTravelers.
  ///
  /// In en, this message translates to:
  /// **'Find travelers'**
  String get requestFindTravelers;

  /// No description provided for @requestCancelAction.
  ///
  /// In en, this message translates to:
  /// **'Cancel this parcel'**
  String get requestCancelAction;

  /// No description provided for @requestCancelConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this request?'**
  String get requestCancelConfirmTitle;

  /// No description provided for @requestCancelConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Travelers will stop seeing your parcel. You’ll get a full refund, including any paid Boost.'**
  String get requestCancelConfirmBody;

  /// No description provided for @requestCancelled.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled'**
  String get requestCancelled;

  /// No description provided for @requestCancelNotCancellableBody.
  ///
  /// In en, this message translates to:
  /// **'A traveler is already matched with this request, so it can\'t be cancelled here.'**
  String get requestCancelNotCancellableBody;

  /// No description provided for @requestCancelViaDealBody.
  ///
  /// In en, this message translates to:
  /// **'This request has become a delivery. Cancel it from the delivery instead.'**
  String get requestCancelViaDealBody;

  /// No description provided for @requestPhotoCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No photos} =1{1 photo} other{{count} photos}}'**
  String requestPhotoCount(int count);

  /// No description provided for @requestNotFragile.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get requestNotFragile;

  /// No description provided for @requestFragileYes.
  ///
  /// In en, this message translates to:
  /// **'Handle with care'**
  String get requestFragileYes;

  /// No description provided for @requestTargetedNotice.
  ///
  /// In en, this message translates to:
  /// **'You addressed this request to one traveler. Nobody else can see it.'**
  String get requestTargetedNotice;

  /// No description provided for @discoveryProposeBlocked.
  ///
  /// In en, this message translates to:
  /// **'We can\'t work out which part of this journey fits your parcel. Refresh and try again.'**
  String get discoveryProposeBlocked;

  /// No description provided for @discoveryViewOffer.
  ///
  /// In en, this message translates to:
  /// **'View offer'**
  String get discoveryViewOffer;

  /// No description provided for @discoveryDeclinedChooseAnother.
  ///
  /// In en, this message translates to:
  /// **'This traveler declined this parcel. Choose another traveler.'**
  String get discoveryDeclinedChooseAnother;

  /// No description provided for @discoveryOfferAlreadyPending.
  ///
  /// In en, this message translates to:
  /// **'You already asked this traveler to carry this parcel.'**
  String get discoveryOfferAlreadyPending;

  /// No description provided for @discoveryLegRangeMoved.
  ///
  /// In en, this message translates to:
  /// **'This traveler\'s route changed while you were looking. We\'ve refreshed it.'**
  String get discoveryLegRangeMoved;

  /// No description provided for @discoveryIncompatibleCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This traveler no longer fits your parcel, for 1 reason.} other{This traveler no longer fits your parcel, for {count} reasons.}}'**
  String discoveryIncompatibleCount(int count);

  /// No description provided for @boostCompatibilityNote.
  ///
  /// In en, this message translates to:
  /// **'Only travelers who can take your parcel see it. A Boost doesn’t change that.'**
  String get boostCompatibilityNote;

  /// No description provided for @moneyBaseReward.
  ///
  /// In en, this message translates to:
  /// **'Base delivery reward'**
  String get moneyBaseReward;

  /// No description provided for @moneyBoostBonus.
  ///
  /// In en, this message translates to:
  /// **'Boost bonus'**
  String get moneyBoostBonus;

  /// No description provided for @validationReadyWindowOrder.
  ///
  /// In en, this message translates to:
  /// **'The pickup window has to end after it starts'**
  String get validationReadyWindowOrder;

  /// No description provided for @validationWeightRange.
  ///
  /// In en, this message translates to:
  /// **'Enter a weight between {min} and {max} kg'**
  String validationWeightRange(String min, String max);

  /// No description provided for @dealStepAgreed.
  ///
  /// In en, this message translates to:
  /// **'Terms agreed'**
  String get dealStepAgreed;

  /// No description provided for @dealStepPaid.
  ///
  /// In en, this message translates to:
  /// **'Payment held'**
  String get dealStepPaid;

  /// No description provided for @dealStepRecipient.
  ///
  /// In en, this message translates to:
  /// **'Recipient added'**
  String get dealStepRecipient;

  /// No description provided for @dealStepPickedUp.
  ///
  /// In en, this message translates to:
  /// **'Parcel collected'**
  String get dealStepPickedUp;

  /// No description provided for @dealStepDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get dealStepDelivered;

  /// No description provided for @dealStepProtection.
  ///
  /// In en, this message translates to:
  /// **'Protected payment'**
  String get dealStepProtection;

  /// No description provided for @dealStepCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get dealStepCompleted;

  /// No description provided for @dealOpenChat.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get dealOpenChat;

  /// No description provided for @dealActionPay.
  ///
  /// In en, this message translates to:
  /// **'Pay now'**
  String get dealActionPay;

  /// No description provided for @dealActionRecipient.
  ///
  /// In en, this message translates to:
  /// **'Add recipient'**
  String get dealActionRecipient;

  /// No description provided for @dealActionPickup.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get dealActionPickup;

  /// No description provided for @dealActionDelivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get dealActionDelivery;

  /// No description provided for @dealActionDispute.
  ///
  /// In en, this message translates to:
  /// **'Open a dispute'**
  String get dealActionDispute;

  /// No description provided for @dealActionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel this delivery'**
  String get dealActionCancel;

  /// No description provided for @dealActionRate.
  ///
  /// In en, this message translates to:
  /// **'Leave a rating'**
  String get dealActionRate;

  /// No description provided for @dealFundingDeadline.
  ///
  /// In en, this message translates to:
  /// **'Pay before {time} or the space is released'**
  String dealFundingDeadline(String time);

  /// No description provided for @dealTravelerAwaitingPayment.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the sender to pay the remaining balance.'**
  String get dealTravelerAwaitingPayment;

  /// No description provided for @dealTravelerPaymentFunded.
  ///
  /// In en, this message translates to:
  /// **'The sender\'s payment is confirmed and protected.'**
  String get dealTravelerPaymentFunded;

  /// No description provided for @ratingBlindNote.
  ///
  /// In en, this message translates to:
  /// **'Neither of you sees the other\'s rating until you\'ve both left one, or the window closes.'**
  String get ratingBlindNote;

  /// No description provided for @ratingSubmittedTitle.
  ///
  /// In en, this message translates to:
  /// **'Rating saved'**
  String get ratingSubmittedTitle;

  /// No description provided for @ratingClosedTitle.
  ///
  /// In en, this message translates to:
  /// **'Rating closed'**
  String get ratingClosedTitle;

  /// No description provided for @ratingTheirsTitle.
  ///
  /// In en, this message translates to:
  /// **'Their rating'**
  String get ratingTheirsTitle;

  /// No description provided for @ratingRevealedNote.
  ///
  /// In en, this message translates to:
  /// **'You have both rated, so your ratings are now visible to each other.'**
  String get ratingRevealedNote;

  /// Top bar of the pickup handover screen. Neutral: the same screen serves both parties.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get pickupTitle;

  /// No description provided for @deliverySafetyWaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the safety period'**
  String get deliverySafetyWaitingTitle;

  /// No description provided for @deliverySafetyWaitingSenderBody.
  ///
  /// In en, this message translates to:
  /// **'Pickup is confirmed. Delivery confirmation becomes available after the safety period; then Wassla emails the delivery code to your recipient.'**
  String get deliverySafetyWaitingSenderBody;

  /// No description provided for @deliverySafetyWaitingTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'Pickup is confirmed. Continue to the recipient. After the safety period, let them check the parcel and ask for their code. Wassla never shows it to you.'**
  String get deliverySafetyWaitingTravelerBody;

  /// Shown when the server refuses a pickup code with deal_not_funded.
  ///
  /// In en, this message translates to:
  /// **'Payment for this delivery isn\'t confirmed yet. Try again once it is.'**
  String get pickupNotFundedBody;

  /// Shown when the server refuses a pickup submission with deal_not_pickup_ready.
  ///
  /// In en, this message translates to:
  /// **'This delivery isn\'t ready for pickup yet. Try again at pickup time.'**
  String get pickupNotReadyBody;

  /// Shown when the server refuses with pickup_already_confirmed.
  ///
  /// In en, this message translates to:
  /// **'Pickup is already confirmed on this delivery. The latest state is shown below.'**
  String get pickupAlreadyConfirmedBody;

  /// Traveller-facing form of recipient_not_set and recipient_required. Never blames the traveller.
  ///
  /// In en, this message translates to:
  /// **'Only the sender can fix this: they must add the recipient first.'**
  String get recipientRequiredTravelerBody;

  /// Shown when handover_code_invalid carries requires_new_code.
  ///
  /// In en, this message translates to:
  /// **'This code can\'t be used again. Ask the sender to issue a new one, then try again.'**
  String get codeRequiresNewCodeBody;

  /// Shown when handover_rate_limited carries retry_after_seconds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Too many tries. Wait a second and try again.} other{Too many tries. Wait {count} seconds and try again.}}'**
  String codeRateLimitedBody(int count);

  /// Top bar of the delivery handover screen. Neutral: the same screen serves both parties.
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get deliveryTitle;

  /// Sender explainer on the delivery screen.
  ///
  /// In en, this message translates to:
  /// **'Your recipient checks the parcel, then gives this code to the traveler.'**
  String get deliverySenderExplainer;

  /// Fallback for deliveryCodeSentToRecipient when no recipient contact is on the record.
  ///
  /// In en, this message translates to:
  /// **'We\'ve emailed the code to your recipient.'**
  String get deliveryCodeSentToRecipientUnknown;

  /// Shown when the server refuses with delivery_code_buffer_open.
  ///
  /// In en, this message translates to:
  /// **'The delivery code is still locked. Wait for the safety period to end, then try again.'**
  String get deliveryCodeBufferOpenBody;

  /// Shown when a delivery-code rotation is refused with deal_not_in_carriage.
  ///
  /// In en, this message translates to:
  /// **'This delivery isn\'t in transit, so a new code can\'t be issued. Try again once the parcel has been collected.'**
  String get deliveryNotInCarriageBody;

  /// Title of the delivery screen before the code exists.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get deliveryAwaitingTitle;

  /// Sender copy before the delivery code exists.
  ///
  /// In en, this message translates to:
  /// **'The delivery code appears here once the parcel has been picked up.'**
  String get deliveryAwaitingSenderBody;

  /// Traveller copy before the delivery code can be submitted.
  ///
  /// In en, this message translates to:
  /// **'Confirm the pickup first. At delivery, let the recipient check the parcel, then enter their code.'**
  String get deliveryAwaitingTravelerBody;

  /// Label placed before a live protection-window countdown.
  ///
  /// In en, this message translates to:
  /// **'Ends in'**
  String get protectionEndsInLabel;

  /// Label for the payout amount on a deal.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get payoutAmountLabel;

  /// Label for the date a payout becomes eligible.
  ///
  /// In en, this message translates to:
  /// **'Expected'**
  String get payoutEligibleLabel;

  /// Action that opens the dispute attached to this delivery.
  ///
  /// In en, this message translates to:
  /// **'View the dispute'**
  String get disputeViewAction;

  /// Confirmation after a dispute is created.
  ///
  /// In en, this message translates to:
  /// **'Dispute opened'**
  String get disputeOpened;

  /// Shown when the idempotent open endpoint returned an existing dispute.
  ///
  /// In en, this message translates to:
  /// **'You already have a dispute open on this delivery. We\'ve taken you to it.'**
  String get disputeExistingOpenedBody;

  /// Notice body on the dispute form.
  ///
  /// In en, this message translates to:
  /// **'We hear both sides, then decide. A refund isn’t guaranteed.'**
  String get disputeFreezesPayoutBody;

  /// Shown when the server refuses with dispute_not_available.
  ///
  /// In en, this message translates to:
  /// **'You can\'t open a dispute yet'**
  String get disputeNotAvailableTitle;

  /// Body for dispute_not_available.
  ///
  /// In en, this message translates to:
  /// **'A dispute can be opened once the parcel has been picked up. Before that, cancel the delivery instead.'**
  String get disputeNotAvailableBody;

  /// Body for dispute_already_resolved.
  ///
  /// In en, this message translates to:
  /// **'There\'s already a resolved dispute on this delivery.'**
  String get disputeAlreadyResolvedBody;

  /// Top bar of the dispute detail screen.
  ///
  /// In en, this message translates to:
  /// **'Dispute'**
  String get disputeDetailTitle;

  /// Row label for the free-text reason on the dispute detail screen.
  ///
  /// In en, this message translates to:
  /// **'What was reported'**
  String get disputeReasonLabel;

  /// Row label for which party opened the dispute.
  ///
  /// In en, this message translates to:
  /// **'Opened by'**
  String get disputeOpenedByLabel;

  /// Value for opened_by_role = sender.
  ///
  /// In en, this message translates to:
  /// **'The sender'**
  String get disputeOpenedBySender;

  /// Value for opened_by_role = traveler.
  ///
  /// In en, this message translates to:
  /// **'The traveler'**
  String get disputeOpenedByTraveler;

  /// Row label for when the dispute was opened.
  ///
  /// In en, this message translates to:
  /// **'Opened'**
  String get disputeOpenedAtLabel;

  /// Row label for the dispute's protection deadline.
  ///
  /// In en, this message translates to:
  /// **'Protection window ends'**
  String get disputeProtectionEndsLabel;

  /// Notice title while payout_frozen is true.
  ///
  /// In en, this message translates to:
  /// **'The money is on pause'**
  String get disputePayoutFrozenTitle;

  /// Notice title while payout_frozen is true, shown to the traveler.
  ///
  /// In en, this message translates to:
  /// **'Your payment is on pause'**
  String get disputePayoutFrozenTravelerTitle;

  /// Shown when payout_already_settled is true.
  ///
  /// In en, this message translates to:
  /// **'The payout had already gone out before this dispute was opened.'**
  String get disputePayoutSettledBody;

  /// Resolved dispute outcome shown to the sender when the traveler is paid.
  ///
  /// In en, this message translates to:
  /// **'Wassla decided in the traveler\'s favour: the payout goes to the traveler.'**
  String get disputeOutcomeTravelerPaidSender;

  /// Resolved dispute outcome shown to the traveler when the traveler is paid.
  ///
  /// In en, this message translates to:
  /// **'Wassla decided in your favour: the payout goes to you.'**
  String get disputeOutcomeTravelerPaidTraveler;

  /// Resolved dispute outcome shown to the sender when the sender is refunded.
  ///
  /// In en, this message translates to:
  /// **'Wassla decided in your favour: a refund goes to you.'**
  String get disputeOutcomeRefundedSender;

  /// Resolved dispute outcome shown to the traveler when the sender is refunded.
  ///
  /// In en, this message translates to:
  /// **'Wassla decided in the sender\'s favour: a refund goes to the sender.'**
  String get disputeOutcomeRefundedTraveler;

  /// Resolved dispute outcome shown to the sender for a partial split.
  ///
  /// In en, this message translates to:
  /// **'Wassla decided a split: part is refunded to you and part goes to the traveler.'**
  String get disputeOutcomeSplitSender;

  /// Resolved dispute outcome shown to the traveler for a partial split.
  ///
  /// In en, this message translates to:
  /// **'Wassla decided a split: part goes to you and part is refunded to the sender.'**
  String get disputeOutcomeSplitTraveler;

  /// Title of the settlement breakdown.
  ///
  /// In en, this message translates to:
  /// **'How the money was decided'**
  String get disputeAmountsTitle;

  /// Explainer under the settlement breakdown.
  ///
  /// In en, this message translates to:
  /// **'These amounts are Wassla\'s decision.'**
  String get disputeAmountsExplainer;

  /// Row label for the resolution note.
  ///
  /// In en, this message translates to:
  /// **'Note from Wassla'**
  String get disputeResolutionNoteLabel;

  /// Section header for the dispute event log.
  ///
  /// In en, this message translates to:
  /// **'What\'s happened'**
  String get disputeTimelineTitle;

  /// Timeline entry for the 'opened' event.
  ///
  /// In en, this message translates to:
  /// **'Dispute opened'**
  String get disputeEventOpened;

  /// Timeline entry for the 'status_changed' event.
  ///
  /// In en, this message translates to:
  /// **'Status changed to {status}'**
  String disputeEventStatusChanged(String status);

  /// Timeline entry for the 'evidence_added' event.
  ///
  /// In en, this message translates to:
  /// **'Evidence added'**
  String get disputeEventEvidenceAdded;

  /// Timeline entry for the 'resolved' event.
  ///
  /// In en, this message translates to:
  /// **'Decision made'**
  String get disputeEventResolved;

  /// Timeline entry for the 'closed' event.
  ///
  /// In en, this message translates to:
  /// **'Dispute closed'**
  String get disputeEventClosed;

  /// Timeline entry for the 'payout_frozen' event.
  ///
  /// In en, this message translates to:
  /// **'Payout put on hold'**
  String get disputeEventPayoutFrozen;

  /// Timeline entry for the 'note' event.
  ///
  /// In en, this message translates to:
  /// **'Note added'**
  String get disputeEventNote;

  /// Timeline entry for an event kind this release does not recognise.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get disputeEventOther;

  /// Empty state for the evidence list.
  ///
  /// In en, this message translates to:
  /// **'Nothing added yet'**
  String get disputeEvidenceNone;

  /// Action that opens a piece of file evidence.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get disputeEvidenceView;

  /// Shown when a signed evidence URL could not be opened.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t open that. Try again.'**
  String get disputeEvidenceOpenFailed;

  /// Label for text evidence.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get disputeEvidenceKindText;

  /// Label for photo evidence.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get disputeEvidenceKindPhoto;

  /// Label for video evidence.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get disputeEvidenceKindVideo;

  /// How many evidence items have been used out of the allowance.
  ///
  /// In en, this message translates to:
  /// **'{count} of {max} added'**
  String disputeEvidenceCount(int count, int max);

  /// Hint for the evidence note field.
  ///
  /// In en, this message translates to:
  /// **'What you want us to know'**
  String get disputeEvidenceNoteHint;

  /// Confirmation after evidence is uploaded.
  ///
  /// In en, this message translates to:
  /// **'Evidence added'**
  String get disputeEvidenceAdded;

  /// Shown when the server refuses with dispute_not_active.
  ///
  /// In en, this message translates to:
  /// **'This dispute is closed, so nothing more can be added.'**
  String get disputeEvidenceClosedBody;

  /// Shown for dispute_evidence_type_mismatch.
  ///
  /// In en, this message translates to:
  /// **'That file doesn\'t match the type you chose.'**
  String get disputeEvidenceTypeMismatchBody;

  /// Shown for dispute_evidence_content_mismatch.
  ///
  /// In en, this message translates to:
  /// **'That file isn\'t what it claims to be. Try a different one.'**
  String get disputeEvidenceContentMismatchBody;

  /// Shown for dispute_evidence_text_required.
  ///
  /// In en, this message translates to:
  /// **'Write something before adding a note.'**
  String get disputeEvidenceTextRequiredBody;

  /// Shown for dispute_evidence_file_required.
  ///
  /// In en, this message translates to:
  /// **'Choose a file first.'**
  String get disputeEvidenceFileRequiredBody;

  /// No description provided for @benefitsChapterOneTitle.
  ///
  /// In en, this message translates to:
  /// **'Send it with someone already going'**
  String get benefitsChapterOneTitle;

  /// No description provided for @benefitsChapterOneBody.
  ///
  /// In en, this message translates to:
  /// **'A verified traveler carries your parcel in their luggage.'**
  String get benefitsChapterOneBody;

  /// No description provided for @benefitsChapterTwoTitle.
  ///
  /// In en, this message translates to:
  /// **'Earn on trips you already make'**
  String get benefitsChapterTwoTitle;

  /// No description provided for @benefitsChapterTwoBody.
  ///
  /// In en, this message translates to:
  /// **'Fill the kilos you don’t use. You choose what you carry.'**
  String get benefitsChapterTwoBody;

  /// No description provided for @benefitsChapterThreeTitle.
  ///
  /// In en, this message translates to:
  /// **'Protected from hand to hand'**
  String get benefitsChapterThreeTitle;

  /// No description provided for @benefitsChapterThreeBody.
  ///
  /// In en, this message translates to:
  /// **'Your payment is held until 48 hours after delivery. The recipient checks the parcel and gives a code before handover.'**
  String get benefitsChapterThreeBody;

  /// No description provided for @authSignInHeadline.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get authSignInHeadline;

  /// No description provided for @authSignInSubhead.
  ///
  /// In en, this message translates to:
  /// **'Sign in to follow your deliveries.'**
  String get authSignInSubhead;

  /// No description provided for @authSignUpHeadline.
  ///
  /// In en, this message translates to:
  /// **'Nice to meet you'**
  String get authSignUpHeadline;

  /// No description provided for @authForgotHeadline.
  ///
  /// In en, this message translates to:
  /// **'Let’s get you back in'**
  String get authForgotHeadline;

  /// Throttle message when the server sent a Retry-After delay.
  ///
  /// In en, this message translates to:
  /// **'Wait about {seconds} seconds before trying again.'**
  String stateRateLimitedWait(int seconds);

  /// No description provided for @authForgotSubhead.
  ///
  /// In en, this message translates to:
  /// **'Tell us the address on your account and we\'ll send a six-digit code to it.'**
  String get authForgotSubhead;

  /// No description provided for @requestItemPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photo of the item'**
  String get requestItemPhoto;

  /// No description provided for @requestItemPhotoHelp.
  ///
  /// In en, this message translates to:
  /// **'Add a clear photo of what you\'re sending. Travelers decide from this.'**
  String get requestItemPhotoHelp;

  /// No description provided for @requestItemPhotoHelpDocuments.
  ///
  /// In en, this message translates to:
  /// **'A photo of the closed envelope or folder is enough. Travelers decide from this.'**
  String get requestItemPhotoHelpDocuments;

  /// No description provided for @requestItemPhotoChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo'**
  String get requestItemPhotoChoose;

  /// No description provided for @requestItemPhotoFromGallery.
  ///
  /// In en, this message translates to:
  /// **'From gallery'**
  String get requestItemPhotoFromGallery;

  /// No description provided for @requestItemPhotoTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get requestItemPhotoTakePhoto;

  /// No description provided for @requestItemPhotoReplace.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get requestItemPhotoReplace;

  /// No description provided for @requestItemPhotoRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get requestItemPhotoRemove;

  /// No description provided for @requestItemPhotoUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading your photo…'**
  String get requestItemPhotoUploading;

  /// No description provided for @requestItemPhotoReady.
  ///
  /// In en, this message translates to:
  /// **'Photo added'**
  String get requestItemPhotoReady;

  /// No description provided for @requestItemPhotoRequired.
  ///
  /// In en, this message translates to:
  /// **'A photo of the item is required.'**
  String get requestItemPhotoRequired;

  /// No description provided for @requestItemPhotoTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That image is too large. Choose one under 10 MB.'**
  String get requestItemPhotoTooLarge;

  /// No description provided for @requestItemPhotoTypeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'That file type isn\'t accepted. Use a JPEG, PNG or WebP image.'**
  String get requestItemPhotoTypeNotAllowed;

  /// No description provided for @requestItemPhotoUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'The photo didn\'t upload. It\'s still selected — try again.'**
  String get requestItemPhotoUploadFailed;

  /// No description provided for @photoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the photo'**
  String get photoLoadFailed;

  /// No description provided for @requestItemPhotoStorageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Photo storage is unavailable right now. Try again in a moment.'**
  String get requestItemPhotoStorageUnavailable;

  /// No description provided for @requestItemPhotoPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Only travelers who can see this request can see the photo.'**
  String get requestItemPhotoPrivacy;

  /// No description provided for @fieldOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get fieldOptional;

  /// No description provided for @requestSizeRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a size'**
  String get requestSizeRequired;

  /// No description provided for @requestDimensionsPartialFix.
  ///
  /// In en, this message translates to:
  /// **'Enter length, width and height together, or clear all three.'**
  String get requestDimensionsPartialFix;

  /// No description provided for @formFixBeforeContinuing.
  ///
  /// In en, this message translates to:
  /// **'Fix the highlighted field before continuing.'**
  String get formFixBeforeContinuing;

  /// Shown when a step cannot be left because fields are invalid.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Fix 1 field before continuing.} other{Fix {count} fields before continuing.}}'**
  String formFixCountBeforeContinuing(int count);

  /// No description provided for @formServerRefusedOnStep.
  ///
  /// In en, this message translates to:
  /// **'The server refused this request. The problem is on this step, marked below.'**
  String get formServerRefusedOnStep;

  /// No description provided for @pushPermissionHeading.
  ///
  /// In en, this message translates to:
  /// **'On this phone'**
  String get pushPermissionHeading;

  /// No description provided for @pushPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Get timely updates about offers, payments, delivery, messages and verification. Wassla asks once, when you first open the app, and you can enable notifications here at any time.'**
  String get pushPermissionBody;

  /// No description provided for @pushPermissionEnabled.
  ///
  /// In en, this message translates to:
  /// **'Notifications are enabled.'**
  String get pushPermissionEnabled;

  /// No description provided for @pushPermissionEnabledGuest.
  ///
  /// In en, this message translates to:
  /// **'Notifications are allowed on this phone. Sign in and Wassla will start sending them here.'**
  String get pushPermissionEnabledGuest;

  /// No description provided for @pushGuestSignInNote.
  ///
  /// In en, this message translates to:
  /// **'Sign in to receive notifications for your account and to choose which kinds you get.'**
  String get pushGuestSignInNote;

  /// No description provided for @pushPermissionDeniedRequestable.
  ///
  /// In en, this message translates to:
  /// **'Notifications are still off. Choose Enable notifications to ask Android again. Your in-app inbox keeps working either way.'**
  String get pushPermissionDeniedRequestable;

  /// No description provided for @pushPermissionDeniedRequestableGuest.
  ///
  /// In en, this message translates to:
  /// **'Notifications are still off. Choose Enable notifications to ask Android again.'**
  String get pushPermissionDeniedRequestableGuest;

  /// No description provided for @pushPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off at system level. You can enable them in Settings.'**
  String get pushPermissionDenied;

  /// No description provided for @pushPermissionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Push is not configured in this build. In-app notifications still work.'**
  String get pushPermissionUnavailable;

  /// No description provided for @pushPermissionInitializationFailed.
  ///
  /// In en, this message translates to:
  /// **'Push could not start on this phone. Your in-app notifications still work; reopen Wassla to try again.'**
  String get pushPermissionInitializationFailed;

  /// No description provided for @pushPermissionUnavailableGuest.
  ///
  /// In en, this message translates to:
  /// **'Push is not configured in this build.'**
  String get pushPermissionUnavailableGuest;

  /// No description provided for @pushPermissionInitializationFailedGuest.
  ///
  /// In en, this message translates to:
  /// **'Push could not start on this phone. Reopen Wassla to try again.'**
  String get pushPermissionInitializationFailedGuest;

  /// No description provided for @pushEnableAction.
  ///
  /// In en, this message translates to:
  /// **'Enable notifications'**
  String get pushEnableAction;

  /// No description provided for @pushOpenSettingsAction.
  ///
  /// In en, this message translates to:
  /// **'Open notification settings'**
  String get pushOpenSettingsAction;

  /// No description provided for @pushRegistrationPending.
  ///
  /// In en, this message translates to:
  /// **'System notification permission is on. Wassla is finishing notification setup for this phone.'**
  String get pushRegistrationPending;

  /// No description provided for @pushRegistrationFailed.
  ///
  /// In en, this message translates to:
  /// **'System notification permission is on, but Wassla could not finish registering this phone. Check your connection and try again.'**
  String get pushRegistrationFailed;

  /// No description provided for @pushRetryRegistrationAction.
  ///
  /// In en, this message translates to:
  /// **'Retry notification setup'**
  String get pushRetryRegistrationAction;

  /// No description provided for @pushPreferencesHeading.
  ///
  /// In en, this message translates to:
  /// **'Notification types'**
  String get pushPreferencesHeading;

  /// No description provided for @pushPreferencesBody.
  ///
  /// In en, this message translates to:
  /// **'These choices control messages and marketplace activity. They do not change this phone\'s system permission, and essential delivery and account updates stay available.'**
  String get pushPreferencesBody;

  /// No description provided for @pushEssentialTitle.
  ///
  /// In en, this message translates to:
  /// **'Essential updates'**
  String get pushEssentialTitle;

  /// No description provided for @pushEssentialBody.
  ///
  /// In en, this message translates to:
  /// **'Payment, delivery, dispute, verification and account-security updates stay on.'**
  String get pushEssentialBody;

  /// No description provided for @pushMessagesTitle.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get pushMessagesTitle;

  /// No description provided for @pushMessagesBody.
  ///
  /// In en, this message translates to:
  /// **'New chat activity.'**
  String get pushMessagesBody;

  /// No description provided for @pushMarketplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Marketplace activity'**
  String get pushMarketplaceTitle;

  /// No description provided for @pushMarketplaceBody.
  ///
  /// In en, this message translates to:
  /// **'Offers, matches, journeys and requests.'**
  String get pushMarketplaceBody;

  /// No description provided for @payoutMethodsTitle.
  ///
  /// In en, this message translates to:
  /// **'How you get paid'**
  String get payoutMethodsTitle;

  /// No description provided for @profilePayoutMethods.
  ///
  /// In en, this message translates to:
  /// **'Payout methods'**
  String get profilePayoutMethods;

  /// No description provided for @payoutPreferenceTitle.
  ///
  /// In en, this message translates to:
  /// **'What senders can pay you in'**
  String get payoutPreferenceTitle;

  /// No description provided for @payoutPreferenceEurOnly.
  ///
  /// In en, this message translates to:
  /// **'Euros'**
  String get payoutPreferenceEurOnly;

  /// No description provided for @payoutPreferenceDzdOnly.
  ///
  /// In en, this message translates to:
  /// **'Dinars'**
  String get payoutPreferenceDzdOnly;

  /// No description provided for @payoutPreferenceBoth.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get payoutPreferenceBoth;

  /// No description provided for @payoutPreferenceBothExplainer.
  ///
  /// In en, this message translates to:
  /// **'Paid by card in euros, you get euros. Paid in dinars, you get dinars.'**
  String get payoutPreferenceBothExplainer;

  /// No description provided for @payoutPreferenceScopeNote.
  ///
  /// In en, this message translates to:
  /// **'For your next deliveries.'**
  String get payoutPreferenceScopeNote;

  /// No description provided for @payoutEurNotConfiguredBody.
  ///
  /// In en, this message translates to:
  /// **'Connect your bank account with Stripe. Your earnings are in euros; a UK, US or Canadian bank receives them in its own currency, converted by Stripe.'**
  String get payoutEurNotConfiguredBody;

  /// No description provided for @payoutEurSetupRequiredBody.
  ///
  /// In en, this message translates to:
  /// **'Complete your account setup with Stripe to enable EUR payouts.'**
  String get payoutEurSetupRequiredBody;

  /// No description provided for @payoutEurPendingVerificationBody.
  ///
  /// In en, this message translates to:
  /// **'Stripe is verifying your account details. You\'ll be notified once approved.'**
  String get payoutEurPendingVerificationBody;

  /// No description provided for @payoutEurReadyBody.
  ///
  /// In en, this message translates to:
  /// **'Your EUR account is verified and ready to receive payouts.'**
  String get payoutEurReadyBody;

  /// No description provided for @payoutEurNeedsAttentionBody.
  ///
  /// In en, this message translates to:
  /// **'Your Stripe account requires attention before payouts can proceed.'**
  String get payoutEurNeedsAttentionBody;

  /// No description provided for @payoutActionSetupEur.
  ///
  /// In en, this message translates to:
  /// **'Set up my euro account'**
  String get payoutActionSetupEur;

  /// No description provided for @payoutActionResumeEur.
  ///
  /// In en, this message translates to:
  /// **'Resume setup'**
  String get payoutActionResumeEur;

  /// No description provided for @payoutActionManageEur.
  ///
  /// In en, this message translates to:
  /// **'Manage with Stripe'**
  String get payoutActionManageEur;

  /// No description provided for @payoutActionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh status'**
  String get payoutActionRefresh;

  /// No description provided for @payoutEurManualTitle.
  ///
  /// In en, this message translates to:
  /// **'Your bank account'**
  String get payoutEurManualTitle;

  /// No description provided for @payoutEurManualSubtitle.
  ///
  /// In en, this message translates to:
  /// **'We send you euros by transfer.'**
  String get payoutEurManualSubtitle;

  /// No description provided for @payoutEurManualNotConfiguredBody.
  ///
  /// In en, this message translates to:
  /// **'Add your bank details and bank document to receive EUR payouts by bank transfer.'**
  String get payoutEurManualNotConfiguredBody;

  /// No description provided for @payoutEurManualSetupRequiredBody.
  ///
  /// In en, this message translates to:
  /// **'Submit your bank details and bank document to enable EUR payouts.'**
  String get payoutEurManualSetupRequiredBody;

  /// No description provided for @payoutEurManualPendingReviewBody.
  ///
  /// In en, this message translates to:
  /// **'Your bank details and bank document are being reviewed by our team.'**
  String get payoutEurManualPendingReviewBody;

  /// No description provided for @payoutEurManualReadyBody.
  ///
  /// In en, this message translates to:
  /// **'Your bank account is verified and ready for EUR payouts.'**
  String get payoutEurManualReadyBody;

  /// No description provided for @payoutEurManualNeedsAttentionBody.
  ///
  /// In en, this message translates to:
  /// **'Your bank details require attention before payouts can proceed.'**
  String get payoutEurManualNeedsAttentionBody;

  /// No description provided for @payoutEurManualCorrectionBody.
  ///
  /// In en, this message translates to:
  /// **'Your bank details need a correction. Submit them again with a clear bank document.'**
  String get payoutEurManualCorrectionBody;

  /// No description provided for @payoutEurManualRejectedBody.
  ///
  /// In en, this message translates to:
  /// **'This bank account was not accepted for payouts. Submit a different account in your own name.'**
  String get payoutEurManualRejectedBody;

  /// No description provided for @payoutEurManualInactiveBody.
  ///
  /// In en, this message translates to:
  /// **'Manual EUR payouts are currently inactive for your account.'**
  String get payoutEurManualInactiveBody;

  /// No description provided for @payoutActionSetupEurManual.
  ///
  /// In en, this message translates to:
  /// **'Set up EUR bank transfer'**
  String get payoutActionSetupEurManual;

  /// No description provided for @payoutActionReplaceEurManual.
  ///
  /// In en, this message translates to:
  /// **'Update bank details'**
  String get payoutActionReplaceEurManual;

  /// No description provided for @payoutEurBankCountryLabel.
  ///
  /// In en, this message translates to:
  /// **'Bank country'**
  String get payoutEurBankCountryLabel;

  /// No description provided for @payoutEurBankCountrySub.
  ///
  /// In en, this message translates to:
  /// **'Country of your bank'**
  String get payoutEurBankCountrySub;

  /// No description provided for @payoutEurManualIbanLabel.
  ///
  /// In en, this message translates to:
  /// **'IBAN or account number'**
  String get payoutEurManualIbanLabel;

  /// No description provided for @payoutEurManualIbanHint.
  ///
  /// In en, this message translates to:
  /// **'IBAN, or 6 to 34 letters and digits where the country has no IBAN'**
  String get payoutEurManualIbanHint;

  /// No description provided for @payoutEurManualBicLabel.
  ///
  /// In en, this message translates to:
  /// **'SWIFT/BIC'**
  String get payoutEurManualBicLabel;

  /// No description provided for @payoutEurManualBankShortLabel.
  ///
  /// In en, this message translates to:
  /// **'Bank'**
  String get payoutEurManualBankShortLabel;

  /// No description provided for @payoutEurManualDocumentLabel.
  ///
  /// In en, this message translates to:
  /// **'Bank account document'**
  String get payoutEurManualDocumentLabel;

  /// No description provided for @payoutEurManualDocumentTitle.
  ///
  /// In en, this message translates to:
  /// **'Bank statement'**
  String get payoutEurManualDocumentTitle;

  /// No description provided for @payoutEurManualDocumentSub.
  ///
  /// In en, this message translates to:
  /// **'Photo or PDF with your name and IBAN, up to 8 MB'**
  String get payoutEurManualDocumentSub;

  /// No description provided for @payoutEurManualDocumentReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace document'**
  String get payoutEurManualDocumentReplace;

  /// No description provided for @payoutEurManualPickPdf.
  ///
  /// In en, this message translates to:
  /// **'Choose a PDF'**
  String get payoutEurManualPickPdf;

  /// No description provided for @payoutEurManualPdfSelected.
  ///
  /// In en, this message translates to:
  /// **'PDF selected'**
  String get payoutEurManualPdfSelected;

  /// No description provided for @payoutEurManualPdfInvalid.
  ///
  /// In en, this message translates to:
  /// **'Choose a valid PDF document.'**
  String get payoutEurManualPdfInvalid;

  /// No description provided for @payoutEurManualPdfTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Choose a PDF no larger than 8 MB.'**
  String get payoutEurManualPdfTooLarge;

  /// No description provided for @payoutEurManualPdfFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the file. Try again.'**
  String get payoutEurManualPdfFailed;

  /// No description provided for @payoutEurManualHint.
  ///
  /// In en, this message translates to:
  /// **'We check it before your first payout. Wassla pays the transfer; your bank may take a small fee. Applies to future payouts only.'**
  String get payoutEurManualHint;

  /// No description provided for @payoutEurManualSubmitAction.
  ///
  /// In en, this message translates to:
  /// **'Send for checking'**
  String get payoutEurManualSubmitAction;

  /// No description provided for @payoutEurManualSubmitSuccess.
  ///
  /// In en, this message translates to:
  /// **'Bank details submitted for review.'**
  String get payoutEurManualSubmitSuccess;

  /// No description provided for @payoutEurManualRevisionChanged.
  ///
  /// In en, this message translates to:
  /// **'Your saved EUR payout information changed. Review this form before submitting it again.'**
  String get payoutEurManualRevisionChanged;

  /// No description provided for @payoutEurManualLastFourLabel.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get payoutEurManualLastFourLabel;

  /// No description provided for @payoutLegalCountryManualHint.
  ///
  /// In en, this message translates to:
  /// **'Countries without Stripe payouts use manual bank transfer in euros.'**
  String get payoutLegalCountryManualHint;

  /// No description provided for @validationEurManualAccount.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid IBAN or an account number of 6 to 34 letters and digits.'**
  String get validationEurManualAccount;

  /// No description provided for @validationEurManualBic.
  ///
  /// In en, this message translates to:
  /// **'Enter an 8 or 11 character SWIFT/BIC.'**
  String get validationEurManualBic;

  /// No description provided for @payoutDzdTitle.
  ///
  /// In en, this message translates to:
  /// **'DZD payouts (CCP / BaridiMob)'**
  String get payoutDzdTitle;

  /// No description provided for @payoutDzdNotConfiguredBody.
  ///
  /// In en, this message translates to:
  /// **'Add your CCP account and crossed cheque to receive payouts in Algeria.'**
  String get payoutDzdNotConfiguredBody;

  /// No description provided for @payoutDzdSetupRequiredBody.
  ///
  /// In en, this message translates to:
  /// **'Submit your CCP information and crossed cheque to proceed.'**
  String get payoutDzdSetupRequiredBody;

  /// No description provided for @payoutDzdPendingReviewBody.
  ///
  /// In en, this message translates to:
  /// **'Your CCP details and crossed cheque are being reviewed by our team.'**
  String get payoutDzdPendingReviewBody;

  /// No description provided for @payoutDzdReadyBody.
  ///
  /// In en, this message translates to:
  /// **'Your CCP account is verified and ready for DZD payouts.'**
  String get payoutDzdReadyBody;

  /// No description provided for @payoutDzdNeedsAttentionBody.
  ///
  /// In en, this message translates to:
  /// **'Your payout profile requires verification or an update.'**
  String get payoutDzdNeedsAttentionBody;

  /// No description provided for @payoutDzdRejectedBody.
  ///
  /// In en, this message translates to:
  /// **'This CCP account was not accepted for payouts. Submit a different account in your own name.'**
  String get payoutDzdRejectedBody;

  /// No description provided for @payoutDzdCorrectionBody.
  ///
  /// In en, this message translates to:
  /// **'Your payout details need a correction. Submit them again with a clear photo of the whole crossed cheque.'**
  String get payoutDzdCorrectionBody;

  /// No description provided for @payoutDzdInactiveBody.
  ///
  /// In en, this message translates to:
  /// **'DZD payouts are currently inactive for your account.'**
  String get payoutDzdInactiveBody;

  /// No description provided for @payoutActionSetupDzd.
  ///
  /// In en, this message translates to:
  /// **'Add my CCP account'**
  String get payoutActionSetupDzd;

  /// No description provided for @payoutActionReplaceDzd.
  ///
  /// In en, this message translates to:
  /// **'Update payout information'**
  String get payoutActionReplaceDzd;

  /// No description provided for @payoutDzdCcpLabel.
  ///
  /// In en, this message translates to:
  /// **'CCP account'**
  String get payoutDzdCcpLabel;

  /// No description provided for @payoutDzdRipLabel.
  ///
  /// In en, this message translates to:
  /// **'RIP'**
  String get payoutDzdRipLabel;

  /// No description provided for @dzdFormTitle.
  ///
  /// In en, this message translates to:
  /// **'Your CCP account'**
  String get dzdFormTitle;

  /// No description provided for @dzdFormSubtitle.
  ///
  /// In en, this message translates to:
  /// **'We check it once, then pay you there.'**
  String get dzdFormSubtitle;

  /// No description provided for @dzdFirstNameLabel.
  ///
  /// In en, this message translates to:
  /// **'First name'**
  String get dzdFirstNameLabel;

  /// No description provided for @dzdLastNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Last name'**
  String get dzdLastNameLabel;

  /// No description provided for @dzdCcpNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'CCP account number'**
  String get dzdCcpNumberLabel;

  /// No description provided for @dzdCcpNumberHint.
  ///
  /// In en, this message translates to:
  /// **'1 to 10 digits'**
  String get dzdCcpNumberHint;

  /// No description provided for @dzdCcpKeyShortLabel.
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get dzdCcpKeyShortLabel;

  /// No description provided for @dzdCcpKeyHint.
  ///
  /// In en, this message translates to:
  /// **'2 digits'**
  String get dzdCcpKeyHint;

  /// No description provided for @dzdRipFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'RIP, 20 digits'**
  String get dzdRipFieldLabel;

  /// No description provided for @dzdRipHint.
  ///
  /// In en, this message translates to:
  /// **'20 digits'**
  String get dzdRipHint;

  /// No description provided for @dzdChequeProofLabel.
  ///
  /// In en, this message translates to:
  /// **'Photo of the full crossed cheque'**
  String get dzdChequeProofLabel;

  /// No description provided for @dzdChequeProofHelper.
  ///
  /// In en, this message translates to:
  /// **'Upload a clear photo of the full crossed cheque.'**
  String get dzdChequeProofHelper;

  /// No description provided for @dzdChequeReplacePhoto.
  ///
  /// In en, this message translates to:
  /// **'Replace photo'**
  String get dzdChequeReplacePhoto;

  /// No description provided for @dzdPrivacyHint.
  ///
  /// In en, this message translates to:
  /// **'Only our staff see these details.'**
  String get dzdPrivacyHint;

  /// No description provided for @dzdSeparateChoiceHint.
  ///
  /// In en, this message translates to:
  /// **'You choose separately whether to accept dinars for future payments.'**
  String get dzdSeparateChoiceHint;

  /// No description provided for @dzdSubmitAction.
  ///
  /// In en, this message translates to:
  /// **'Send for checking'**
  String get dzdSubmitAction;

  /// No description provided for @dzdSubmitSuccess.
  ///
  /// In en, this message translates to:
  /// **'Cheque submitted for review.'**
  String get dzdSubmitSuccess;

  /// No description provided for @payoutReasonSetupRequired.
  ///
  /// In en, this message translates to:
  /// **'Payout setup required'**
  String get payoutReasonSetupRequired;

  /// No description provided for @payoutReasonUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Profile under review'**
  String get payoutReasonUnderReview;

  /// No description provided for @payoutReasonNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'Profile needs attention'**
  String get payoutReasonNeedsAttention;

  /// No description provided for @payoutReasonOnHold.
  ///
  /// In en, this message translates to:
  /// **'Payout on hold'**
  String get payoutReasonOnHold;

  /// No description provided for @payoutReasonDisputeActive.
  ///
  /// In en, this message translates to:
  /// **'Dispute open on this delivery'**
  String get payoutReasonDisputeActive;

  /// No description provided for @payoutReasonFailed.
  ///
  /// In en, this message translates to:
  /// **'Payout attempt failed'**
  String get payoutReasonFailed;

  /// No description provided for @payoutReasonReturned.
  ///
  /// In en, this message translates to:
  /// **'Bank payout was returned'**
  String get payoutReasonReturned;

  /// No description provided for @payoutReasonCountryUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Country not supported for Stripe EUR payouts'**
  String get payoutReasonCountryUnsupported;

  /// No description provided for @payoutRateLabel.
  ///
  /// In en, this message translates to:
  /// **'Frozen rate: {rate}'**
  String payoutRateLabel(String rate);

  /// No description provided for @payoutDetailTitle.
  ///
  /// In en, this message translates to:
  /// **'Payout detail'**
  String get payoutDetailTitle;

  /// No description provided for @payoutDetailPaidLabel.
  ///
  /// In en, this message translates to:
  /// **'Paid to you'**
  String get payoutDetailPaidLabel;

  /// No description provided for @payoutDetailFromSender.
  ///
  /// In en, this message translates to:
  /// **'From {name}'**
  String payoutDetailFromSender(String name);

  /// No description provided for @payoutToBank.
  ///
  /// In en, this message translates to:
  /// **'To your bank account'**
  String get payoutToBank;

  /// No description provided for @payoutToCcp.
  ///
  /// In en, this message translates to:
  /// **'To your CCP account'**
  String get payoutToCcp;

  /// No description provided for @payoutByStripe.
  ///
  /// In en, this message translates to:
  /// **'By Stripe'**
  String get payoutByStripe;

  /// No description provided for @payoutByWassla.
  ///
  /// In en, this message translates to:
  /// **'By Wassla'**
  String get payoutByWassla;

  /// No description provided for @payoutPaymentNumberHelp.
  ///
  /// In en, this message translates to:
  /// **'Payment number, if you ask us about it'**
  String get payoutPaymentNumberHelp;

  /// No description provided for @payoutRailLabel.
  ///
  /// In en, this message translates to:
  /// **'Payout rail'**
  String get payoutRailLabel;

  /// No description provided for @payoutRailStripeEur.
  ///
  /// In en, this message translates to:
  /// **'Stripe EUR'**
  String get payoutRailStripeEur;

  /// No description provided for @payoutRailManualDzd.
  ///
  /// In en, this message translates to:
  /// **'CCP Transfer (DZD)'**
  String get payoutRailManualDzd;

  /// No description provided for @payoutRailManualEur.
  ///
  /// In en, this message translates to:
  /// **'Manual bank transfer (EUR)'**
  String get payoutRailManualEur;

  /// No description provided for @payoutRailUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get payoutRailUnavailable;

  /// No description provided for @payoutReferenceLabel.
  ///
  /// In en, this message translates to:
  /// **'Payout reference'**
  String get payoutReferenceLabel;

  /// No description provided for @payoutDeliveryLabel.
  ///
  /// In en, this message translates to:
  /// **'Associated delivery'**
  String get payoutDeliveryLabel;

  /// No description provided for @payoutEligibleAtLabel.
  ///
  /// In en, this message translates to:
  /// **'Eligible at'**
  String get payoutEligibleAtLabel;

  /// No description provided for @payoutSentAtLabel.
  ///
  /// In en, this message translates to:
  /// **'Sent at'**
  String get payoutSentAtLabel;

  /// No description provided for @payoutPaidAtLabel.
  ///
  /// In en, this message translates to:
  /// **'Paid at'**
  String get payoutPaidAtLabel;

  /// No description provided for @payoutProtectionEndsAtLabel.
  ///
  /// In en, this message translates to:
  /// **'Protection ends at'**
  String get payoutProtectionEndsAtLabel;

  /// No description provided for @payoutViewAction.
  ///
  /// In en, this message translates to:
  /// **'View payout'**
  String get payoutViewAction;

  /// No description provided for @payoutViewHistoryAction.
  ///
  /// In en, this message translates to:
  /// **'See past payments'**
  String get payoutViewHistoryAction;

  /// No description provided for @payoutOpenStripeError.
  ///
  /// In en, this message translates to:
  /// **'Could not open Stripe setup link. Please try again.'**
  String get payoutOpenStripeError;

  /// No description provided for @payoutStatusAwaitingDelivery.
  ///
  /// In en, this message translates to:
  /// **'Awaiting delivery'**
  String get payoutStatusAwaitingDelivery;

  /// No description provided for @payoutStatusProtectionActive.
  ///
  /// In en, this message translates to:
  /// **'Protection period'**
  String get payoutStatusProtectionActive;

  /// No description provided for @payoutStatusReleasePending.
  ///
  /// In en, this message translates to:
  /// **'Awaiting release'**
  String get payoutStatusReleasePending;

  /// No description provided for @payoutStatusReady.
  ///
  /// In en, this message translates to:
  /// **'Payout ready'**
  String get payoutStatusReady;

  /// No description provided for @payoutStatusSent.
  ///
  /// In en, this message translates to:
  /// **'Payout sent'**
  String get payoutStatusSent;

  /// No description provided for @payoutStatusNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get payoutStatusNeedsAttention;

  /// No description provided for @payoutFloorScheduledArrivalLabel.
  ///
  /// In en, this message translates to:
  /// **'Scheduled arrival for this delivery'**
  String get payoutFloorScheduledArrivalLabel;

  /// No description provided for @payoutFloorExplanation.
  ///
  /// In en, this message translates to:
  /// **'Arriving early does not make the payout available earlier than the protected payout date for this delivery.'**
  String get payoutFloorExplanation;

  /// No description provided for @payoutFloorEligibleFromLabel.
  ///
  /// In en, this message translates to:
  /// **'Payout eligible from'**
  String get payoutFloorEligibleFromLabel;

  /// No description provided for @routeTitle.
  ///
  /// In en, this message translates to:
  /// **'Route'**
  String get routeTitle;

  /// No description provided for @routeUnavailableFunded.
  ///
  /// In en, this message translates to:
  /// **'The travel route was not recorded for this delivery.'**
  String get routeUnavailableFunded;

  /// No description provided for @routeUnavailableBeforeFunding.
  ///
  /// In en, this message translates to:
  /// **'The travel route appears here once the delivery is funded.'**
  String get routeUnavailableBeforeFunding;

  /// No description provided for @routeFlightMode.
  ///
  /// In en, this message translates to:
  /// **'Flight'**
  String get routeFlightMode;

  /// No description provided for @routeDriveMode.
  ///
  /// In en, this message translates to:
  /// **'Drive'**
  String get routeDriveMode;

  /// No description provided for @routeBasisSnapshot.
  ///
  /// In en, this message translates to:
  /// **'Frozen at booking'**
  String get routeBasisSnapshot;

  /// No description provided for @routeBasisLive.
  ///
  /// In en, this message translates to:
  /// **'Live journey'**
  String get routeBasisLive;

  /// No description provided for @boostSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Boost this request'**
  String get boostSectionTitle;

  /// No description provided for @boostPreset5.
  ///
  /// In en, this message translates to:
  /// **'€5'**
  String get boostPreset5;

  /// No description provided for @boostPreset10.
  ///
  /// In en, this message translates to:
  /// **'€10'**
  String get boostPreset10;

  /// No description provided for @boostPresetCustom.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get boostPresetCustom;

  /// No description provided for @boostCustomAmountLabel.
  ///
  /// In en, this message translates to:
  /// **'Total Boost'**
  String get boostCustomAmountLabel;

  /// No description provided for @boostCurrentActive.
  ///
  /// In en, this message translates to:
  /// **'Your Boost now: {amount}'**
  String boostCurrentActive(String amount);

  /// No description provided for @boostAddAction.
  ///
  /// In en, this message translates to:
  /// **'Add a Boost'**
  String get boostAddAction;

  /// No description provided for @boostReview.
  ///
  /// In en, this message translates to:
  /// **'See the price'**
  String get boostReview;

  /// No description provided for @boostHigherRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a total higher than the Boost you paid.'**
  String get boostHigherRequired;

  /// No description provided for @boostAmountBelowMinimum.
  ///
  /// In en, this message translates to:
  /// **'Enter at least {amount}'**
  String boostAmountBelowMinimum(String amount);

  /// No description provided for @boostChangeQuote.
  ///
  /// In en, this message translates to:
  /// **'Change the Boost'**
  String get boostChangeQuote;

  /// No description provided for @boostRefresh.
  ///
  /// In en, this message translates to:
  /// **'Check your Boost and payment again before continuing.'**
  String get boostRefresh;

  /// No description provided for @situationBalancePaymentNeeded.
  ///
  /// In en, this message translates to:
  /// **'Balance due'**
  String get situationBalancePaymentNeeded;

  /// No description provided for @boostHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Boost details'**
  String get boostHistoryTitle;

  /// No description provided for @boostNotEditable.
  ///
  /// In en, this message translates to:
  /// **'You can’t add or raise a Boost on this parcel right now.'**
  String get boostNotEditable;

  /// No description provided for @guestPaymentTitle.
  ///
  /// In en, this message translates to:
  /// **'Someone else pays'**
  String get guestPaymentTitle;

  /// No description provided for @guestPaymentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'They need no account.'**
  String get guestPaymentSubtitle;

  /// No description provided for @guestHeroLabel.
  ///
  /// In en, this message translates to:
  /// **'They pay'**
  String get guestHeroLabel;

  /// No description provided for @guestWorksUntil.
  ///
  /// In en, this message translates to:
  /// **'The link works until {date}.'**
  String guestWorksUntil(String date);

  /// No description provided for @guestTrustHint.
  ///
  /// In en, this message translates to:
  /// **'Only send it to someone you trust'**
  String get guestTrustHint;

  /// No description provided for @guestNewLinkRow.
  ///
  /// In en, this message translates to:
  /// **'Make a new link'**
  String get guestNewLinkRow;

  /// No description provided for @guestNewLinkRowHint.
  ///
  /// In en, this message translates to:
  /// **'The old one stops working'**
  String get guestNewLinkRowHint;

  /// No description provided for @guestNewLinkConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Make a new payment link?'**
  String get guestNewLinkConfirmTitle;

  /// No description provided for @guestNewLinkConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The current link stops working as soon as the new one is ready.'**
  String get guestNewLinkConfirmBody;

  /// No description provided for @guestCreateAction.
  ///
  /// In en, this message translates to:
  /// **'Create payment link'**
  String get guestCreateAction;

  /// No description provided for @guestShareAction.
  ///
  /// In en, this message translates to:
  /// **'Share the link'**
  String get guestShareAction;

  /// No description provided for @guestCopyAction.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get guestCopyAction;

  /// No description provided for @guestCopiedAction.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get guestCopiedAction;

  /// No description provided for @guestLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get guestLinkCopied;

  /// No description provided for @guestShareSubject.
  ///
  /// In en, this message translates to:
  /// **'Wassla payment request'**
  String get guestShareSubject;

  /// No description provided for @guestShareMessage.
  ///
  /// In en, this message translates to:
  /// **'Could you pay {amount} for my Wassla delivery? Here is the secure link: {link}'**
  String guestShareMessage(String amount, String link);

  /// No description provided for @guestLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Payment link'**
  String get guestLinkLabel;

  /// No description provided for @guestStatusPaying.
  ///
  /// In en, this message translates to:
  /// **'Someone is paying now'**
  String get guestStatusPaying;

  /// No description provided for @guestStatusPayingBody.
  ///
  /// In en, this message translates to:
  /// **'This updates by itself as soon as their payment goes through.'**
  String get guestStatusPayingBody;

  /// No description provided for @guestStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'This payment link has expired'**
  String get guestStatusExpired;

  /// No description provided for @guestStatusRevoked.
  ///
  /// In en, this message translates to:
  /// **'This payment link is no longer active'**
  String get guestStatusRevoked;

  /// No description provided for @guestStatusNewLinkBody.
  ///
  /// In en, this message translates to:
  /// **'Create a new link if someone else should still pay.'**
  String get guestStatusNewLinkBody;

  /// No description provided for @guestStatusHidden.
  ///
  /// In en, this message translates to:
  /// **'Your earlier link still works'**
  String get guestStatusHidden;

  /// No description provided for @guestStatusHiddenBody.
  ///
  /// In en, this message translates to:
  /// **'For security it can’t be shown again. Create a new link to share — the earlier one will then stop working.'**
  String get guestStatusHiddenBody;

  /// No description provided for @guestStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'This payment can no longer be made by link.'**
  String get guestStatusClosed;

  /// No description provided for @guestCreateNewAction.
  ///
  /// In en, this message translates to:
  /// **'Create a new payment link'**
  String get guestCreateNewAction;

  /// No description provided for @guestMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get guestMoreActions;

  /// No description provided for @guestRevokeAction.
  ///
  /// In en, this message translates to:
  /// **'Turn the link off'**
  String get guestRevokeAction;

  /// No description provided for @guestRevokeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Revoke this payment link?'**
  String get guestRevokeConfirmTitle;

  /// No description provided for @guestRevokeConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Anyone who has it won’t be able to pay with it. You can create a new link afterwards.'**
  String get guestRevokeConfirmBody;

  /// No description provided for @guestRevokeKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep link'**
  String get guestRevokeKeep;

  /// No description provided for @guestRevokedDone.
  ///
  /// In en, this message translates to:
  /// **'Link revoked'**
  String get guestRevokedDone;

  /// No description provided for @guestPaidTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment received'**
  String get guestPaidTitle;

  /// No description provided for @guestPaidBody.
  ///
  /// In en, this message translates to:
  /// **'{amount} has been paid.'**
  String guestPaidBody(String amount);

  /// No description provided for @guestPaidBodyPlain.
  ///
  /// In en, this message translates to:
  /// **'The payment has been received.'**
  String get guestPaidBodyPlain;

  /// No description provided for @guestErrorLoad.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t load your payment link. Check your connection and try again.'**
  String get guestErrorLoad;

  /// No description provided for @guestErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Someone is paying with your current link right now. Try again once they’ve finished.'**
  String get guestErrorBusy;

  /// No description provided for @guestErrorRevokeBusy.
  ///
  /// In en, this message translates to:
  /// **'Someone is paying with this link right now, so it can’t be revoked.'**
  String get guestErrorRevokeBusy;

  /// No description provided for @guestErrorRevoke.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t revoke the link. Try again.'**
  String get guestErrorRevoke;

  /// No description provided for @guestErrorShare.
  ///
  /// In en, this message translates to:
  /// **'Sharing isn’t available right now. Copy the link instead.'**
  String get guestErrorShare;

  /// No description provided for @guestPurposeDeposit.
  ///
  /// In en, this message translates to:
  /// **'Payment for your request'**
  String get guestPurposeDeposit;

  /// No description provided for @guestPurposeRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining delivery payment'**
  String get guestPurposeRemaining;

  /// No description provided for @guestPurposeDelivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery payment'**
  String get guestPurposeDelivery;

  /// No description provided for @guestPurposeBoost.
  ///
  /// In en, this message translates to:
  /// **'Boost payment'**
  String get guestPurposeBoost;

  /// No description provided for @guestPurposeOther.
  ///
  /// In en, this message translates to:
  /// **'Wassla payment'**
  String get guestPurposeOther;

  /// No description provided for @guestPayingNowTitle.
  ///
  /// In en, this message translates to:
  /// **'Someone else is paying this now'**
  String get guestPayingNowTitle;

  /// No description provided for @guestPayingNowBody.
  ///
  /// In en, this message translates to:
  /// **'They opened your payment link. This updates as soon as their payment goes through.'**
  String get guestPayingNowBody;

  /// No description provided for @paymentInProgressTitle.
  ///
  /// In en, this message translates to:
  /// **'A payment is already under way'**
  String get paymentInProgressTitle;

  /// No description provided for @paymentInProgressBody.
  ///
  /// In en, this message translates to:
  /// **'Someone, perhaps you, is already paying this. Try again in a few minutes.'**
  String get paymentInProgressBody;

  /// No description provided for @paymentUnderReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'A payment is being checked'**
  String get paymentUnderReviewTitle;

  /// No description provided for @paymentUnderReviewBody.
  ///
  /// In en, this message translates to:
  /// **'A payment for this order is being checked. Please don’t pay again. Check again for an update.'**
  String get paymentUnderReviewBody;

  /// No description provided for @paymentStatusRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t refresh the payment status. You’re seeing the last confirmed status.'**
  String get paymentStatusRefreshFailed;

  /// No description provided for @guestPayPurposeDeposit.
  ///
  /// In en, this message translates to:
  /// **'For a Wassla delivery'**
  String get guestPayPurposeDeposit;

  /// No description provided for @guestPayPurposeDelivery.
  ///
  /// In en, this message translates to:
  /// **'For a Wassla delivery'**
  String get guestPayPurposeDelivery;

  /// No description provided for @guestPayPurposeBoost.
  ///
  /// In en, this message translates to:
  /// **'Extra reward for a delivery'**
  String get guestPayPurposeBoost;

  /// No description provided for @guestPayHandoff.
  ///
  /// In en, this message translates to:
  /// **'You finish on a secure card page. Wassla never sees your card.'**
  String get guestPayHandoff;

  /// No description provided for @paymentSuccessAmountPaid.
  ///
  /// In en, this message translates to:
  /// **'Amount paid'**
  String get paymentSuccessAmountPaid;

  /// No description provided for @paymentSuccessViewRequestAction.
  ///
  /// In en, this message translates to:
  /// **'View request'**
  String get paymentSuccessViewRequestAction;

  /// No description provided for @paymentSuccessViewDeliveryAction.
  ///
  /// In en, this message translates to:
  /// **'View delivery'**
  String get paymentSuccessViewDeliveryAction;

  /// boostBreakdownTitle
  ///
  /// In en, this message translates to:
  /// **'Paid Boost'**
  String get boostBreakdownTitle;

  /// boostYourCostLabel
  ///
  /// In en, this message translates to:
  /// **'Paid for the Boost'**
  String get boostYourCostLabel;

  /// boostAddsOnTop
  ///
  /// In en, this message translates to:
  /// **'You only pay for the increase. Extending your deadline keeps your paid Boost at no extra charge.'**
  String get boostAddsOnTop;

  /// No description provided for @boostAmountAboveMaximum.
  ///
  /// In en, this message translates to:
  /// **'The most you can add is {amount}'**
  String boostAmountAboveMaximum(String amount);

  /// boostHistoryReasonSenderSet
  ///
  /// In en, this message translates to:
  /// **'You added a Boost'**
  String get boostHistoryReasonSenderSet;

  /// boostHistoryReasonSenderIncreased
  ///
  /// In en, this message translates to:
  /// **'You raised the Boost'**
  String get boostHistoryReasonSenderIncreased;

  /// boostLateRefundPending
  ///
  /// In en, this message translates to:
  /// **'This payment arrived too late to boost your parcel. Your refund has started.'**
  String get boostLateRefundPending;

  /// boostLateRefunded
  ///
  /// In en, this message translates to:
  /// **'This payment arrived too late to boost your parcel and has been refunded.'**
  String get boostLateRefunded;

  /// boostHistoryReasonFrozen
  ///
  /// In en, this message translates to:
  /// **'Locked in when the delivery was agreed'**
  String get boostHistoryReasonFrozen;

  /// boostHistoryReasonConsumed
  ///
  /// In en, this message translates to:
  /// **'Included in the delivery payment'**
  String get boostHistoryReasonConsumed;

  /// boostHistoryReasonReleased
  ///
  /// In en, this message translates to:
  /// **'Released when the match fell through'**
  String get boostHistoryReasonReleased;

  /// boostHistoryReasonRequestClosed
  ///
  /// In en, this message translates to:
  /// **'Ended with the request'**
  String get boostHistoryReasonRequestClosed;

  /// boostHistoryReasonOther
  ///
  /// In en, this message translates to:
  /// **'Boost updated'**
  String get boostHistoryReasonOther;

  /// guestPaymentLinkFailed
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t create a payment link. Try again.'**
  String get guestPaymentLinkFailed;

  /// findTravelersIneligibleUnknown
  ///
  /// In en, this message translates to:
  /// **'This request can\'t be matched right now.'**
  String get findTravelersIneligibleUnknown;

  /// findTravelersPayDeposit
  ///
  /// In en, this message translates to:
  /// **'Pay to publish'**
  String get findTravelersPayDeposit;

  /// findTravelersTrustTitle
  ///
  /// In en, this message translates to:
  /// **'Checks Wassla has done'**
  String get findTravelersTrustTitle;

  /// No description provided for @tripWhatPeopleSay.
  ///
  /// In en, this message translates to:
  /// **'What people say'**
  String get tripWhatPeopleSay;

  /// journeyPostNew
  ///
  /// In en, this message translates to:
  /// **'Post a trip'**
  String get journeyPostNew;

  /// No description provided for @offerBoostLine.
  ///
  /// In en, this message translates to:
  /// **'{amount} is Boost'**
  String offerBoostLine(String amount);

  /// offerBoostIncludedTraveler
  ///
  /// In en, this message translates to:
  /// **'Includes a Boost bonus of {amount}. The total is locked in when you accept.'**
  String offerBoostIncludedTraveler(String amount);

  /// Hint shown to the sender when an open offer includes their paid Boost.
  ///
  /// In en, this message translates to:
  /// **'Includes your paid Boost. Paying for an increase updates this request.'**
  String get offerBoostIncludedSender;

  /// moneyTotalExcludingBoost
  ///
  /// In en, this message translates to:
  /// **'Total before any Boost'**
  String get moneyTotalExcludingBoost;

  /// staleOfferEconomicsChanged
  ///
  /// In en, this message translates to:
  /// **'The amounts on this offer changed. Check the new figures before accepting.'**
  String get staleOfferEconomicsChanged;

  /// Shown on an open offer when its amounts changed while the viewer was looking at it, for example because the sender changed their Boost.
  ///
  /// In en, this message translates to:
  /// **'Offer updated. These are the latest amounts.'**
  String get offerEconomicsUpdated;

  /// No description provided for @payResultAlreadyCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'This payment is already complete'**
  String get payResultAlreadyCompleteTitle;

  /// No description provided for @payResultCheckingTitle.
  ///
  /// In en, this message translates to:
  /// **'Checking your payment'**
  String get payResultCheckingTitle;

  /// No description provided for @payResultCheckingBody.
  ///
  /// In en, this message translates to:
  /// **'If you finished paying, it will show here in a moment. You don\'t need to pay again.'**
  String get payResultCheckingBody;

  /// No description provided for @payResultStillCheckingTitle.
  ///
  /// In en, this message translates to:
  /// **'We\'re still confirming your payment'**
  String get payResultStillCheckingTitle;

  /// No description provided for @payResultStillCheckingBody.
  ///
  /// In en, this message translates to:
  /// **'This is taking longer than usual. If the payment went through, it will appear here, and you won\'t be charged twice.'**
  String get payResultStillCheckingBody;

  /// No description provided for @payResultBackToPayment.
  ///
  /// In en, this message translates to:
  /// **'Back to payment'**
  String get payResultBackToPayment;

  /// No description provided for @payResultCancelledTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment cancelled'**
  String get payResultCancelledTitle;

  /// No description provided for @payResultCancelledBody.
  ///
  /// In en, this message translates to:
  /// **'No completed payment was recorded. You can try again when you\'re ready.'**
  String get payResultCancelledBody;

  /// Payment result shown to the Sender when a guest payer paid. amount is the server's figure for that one payment. Never names the payer.
  ///
  /// In en, this message translates to:
  /// **'Someone else paid {amount} for this payment.'**
  String payResultSomeoneElsePaid(String amount);

  /// No description provided for @payResultRequestPublished.
  ///
  /// In en, this message translates to:
  /// **'Your request is now published'**
  String get payResultRequestPublished;

  /// No description provided for @payResultPaidInFull.
  ///
  /// In en, this message translates to:
  /// **'Paid in full'**
  String get payResultPaidInFull;

  /// No description provided for @payResultPaidNow.
  ///
  /// In en, this message translates to:
  /// **'Paid now'**
  String get payResultPaidNow;

  /// No description provided for @payResultDeliveryTotal.
  ///
  /// In en, this message translates to:
  /// **'Delivery total'**
  String get payResultDeliveryTotal;

  /// No description provided for @payResultRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get payResultRemaining;

  /// Deal payment result when money is still owed after this payment. amount is the server's remaining balance.
  ///
  /// In en, this message translates to:
  /// **'Pay the remaining {amount} to confirm the delivery. The traveler can\'t collect the parcel until it\'s paid.'**
  String payResultRemainingNote(String amount);

  /// No description provided for @payResultDealNext.
  ///
  /// In en, this message translates to:
  /// **'Funds are held pending delivery. Follow the delivery steps to continue.'**
  String get payResultDealNext;

  /// No description provided for @payResultNextTitle.
  ///
  /// In en, this message translates to:
  /// **'What happens next'**
  String get payResultNextTitle;

  /// No description provided for @payResultBackHome.
  ///
  /// In en, this message translates to:
  /// **'Back to Home'**
  String get payResultBackHome;

  /// Button on a partial Deal payment result; amount is the server's remaining balance.
  ///
  /// In en, this message translates to:
  /// **'Pay remaining {amount}'**
  String payResultPayRemaining(String amount);

  /// Screen-reader label for the hero amount on a payment result: e.g. 'Amount paid: €42.50. Delivery payment'.
  ///
  /// In en, this message translates to:
  /// **'{label}: {amount}. {purpose}'**
  String a11yPaymentResultAmount(String label, String amount, String purpose);

  /// No description provided for @guestPayHandoffTitle.
  ///
  /// In en, this message translates to:
  /// **'Finish on the payment page'**
  String get guestPayHandoffTitle;

  /// No description provided for @guestPayHandoffBody.
  ///
  /// In en, this message translates to:
  /// **'Complete the payment on our payment provider\'s secure page. That page will show you the result, and the person who asked you will see it in Wassla.'**
  String get guestPayHandoffBody;

  /// No description provided for @alertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get alertsTitle;

  /// No description provided for @alertsIntro.
  ///
  /// In en, this message translates to:
  /// **'At most one message per trip every few hours.'**
  String get alertsIntro;

  /// No description provided for @alertsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No route alerts yet'**
  String get alertsEmptyTitle;

  /// No description provided for @alertsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Get a notification when a trip or a parcel appears on a route you care about.'**
  String get alertsEmptyBody;

  /// No description provided for @alertAdd.
  ///
  /// In en, this message translates to:
  /// **'Add alert'**
  String get alertAdd;

  /// No description provided for @alertAddTitle.
  ///
  /// In en, this message translates to:
  /// **'New route alert'**
  String get alertAddTitle;

  /// No description provided for @alertAddSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Get an alert for new listings between these cities, on any date.'**
  String get alertAddSubtitle;

  /// No description provided for @alertCreate.
  ///
  /// In en, this message translates to:
  /// **'Create alert'**
  String get alertCreate;

  /// No description provided for @alertPickCity.
  ///
  /// In en, this message translates to:
  /// **'Choose a city'**
  String get alertPickCity;

  /// No description provided for @alertWatchLabel.
  ///
  /// In en, this message translates to:
  /// **'Watch for'**
  String get alertWatchLabel;

  /// No description provided for @alertWatchesTrips.
  ///
  /// In en, this message translates to:
  /// **'New trips'**
  String get alertWatchesTrips;

  /// No description provided for @alertWatchesRequests.
  ///
  /// In en, this message translates to:
  /// **'New parcels'**
  String get alertWatchesRequests;

  /// No description provided for @alertFollowing.
  ///
  /// In en, this message translates to:
  /// **'Following {name}'**
  String alertFollowing(String name);

  /// No description provided for @alertRemoveA11y.
  ///
  /// In en, this message translates to:
  /// **'Remove alert for {route}'**
  String alertRemoveA11y(String route);

  /// No description provided for @alertRemoved.
  ///
  /// In en, this message translates to:
  /// **'Alert removed'**
  String get alertRemoved;

  /// No description provided for @alertSaved.
  ///
  /// In en, this message translates to:
  /// **'Route alert saved'**
  String get alertSaved;

  /// No description provided for @alertSwitchLabel.
  ///
  /// In en, this message translates to:
  /// **'Alert me about this route'**
  String get alertSwitchLabel;

  /// No description provided for @alertTurnedOn.
  ///
  /// In en, this message translates to:
  /// **'Alert turned on'**
  String get alertTurnedOn;

  /// No description provided for @alertTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'Alert turned off'**
  String get alertTurnedOff;

  /// No description provided for @alertLimitReached.
  ///
  /// In en, this message translates to:
  /// **'You have reached the maximum number of active alerts. Remove one to add another.'**
  String get alertLimitReached;

  /// No description provided for @alertSameCity.
  ///
  /// In en, this message translates to:
  /// **'Choose two different cities.'**
  String get alertSameCity;

  /// No description provided for @alertSelf.
  ///
  /// In en, this message translates to:
  /// **'You can\'t follow yourself.'**
  String get alertSelf;

  /// No description provided for @setupUsualRoutesTitle.
  ///
  /// In en, this message translates to:
  /// **'Where do you usually travel?'**
  String get setupUsualRoutesTitle;

  /// No description provided for @setupUsualRoutesBody.
  ///
  /// In en, this message translates to:
  /// **'Add the routes you take often to your public profile.'**
  String get setupUsualRoutesBody;

  /// No description provided for @setupAddRoutes.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get setupAddRoutes;

  /// No description provided for @setupTripsTitle.
  ///
  /// In en, this message translates to:
  /// **'Watch this route?'**
  String get setupTripsTitle;

  /// No description provided for @setupTripsBody.
  ///
  /// In en, this message translates to:
  /// **'Get an alert when someone posts a new trip between these cities, on any date.'**
  String get setupTripsBody;

  /// No description provided for @setupRequestsTitle.
  ///
  /// In en, this message translates to:
  /// **'Watch this route?'**
  String get setupRequestsTitle;

  /// No description provided for @setupRequestsBody.
  ///
  /// In en, this message translates to:
  /// **'Get an alert for new parcels between these cities, on any date.'**
  String get setupRequestsBody;

  /// No description provided for @setupReviewAlert.
  ///
  /// In en, this message translates to:
  /// **'Set up an alert'**
  String get setupReviewAlert;

  /// No description provided for @setupTravelerTitle.
  ///
  /// In en, this message translates to:
  /// **'Planning to carry parcels?'**
  String get setupTravelerTitle;

  /// No description provided for @setupTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'Verify your identity before publishing a trip.'**
  String get setupTravelerBody;

  /// No description provided for @setupVerifyIdentity.
  ///
  /// In en, this message translates to:
  /// **'Verify my identity'**
  String get setupVerifyIdentity;

  /// No description provided for @updateOfferTitle.
  ///
  /// In en, this message translates to:
  /// **'A new version is ready'**
  String get updateOfferTitle;

  /// No description provided for @updateOfferBody.
  ///
  /// In en, this message translates to:
  /// **'Update Wassla to get the latest improvements.'**
  String get updateOfferBody;

  /// No description provided for @updateAction.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateAction;

  /// No description provided for @updateRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Wassla to continue'**
  String get updateRequiredTitle;

  /// No description provided for @updateRequiredBody.
  ///
  /// In en, this message translates to:
  /// **'This version no longer works. Your account, parcels and trips are waiting in the new one.'**
  String get updateRequiredBody;

  /// No description provided for @updateOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Google Play did not open. Open it yourself and search for Wassla.'**
  String get updateOpenFailed;

  /// No description provided for @browseTripsTitle.
  ///
  /// In en, this message translates to:
  /// **'Travelers leaving soon'**
  String get browseTripsTitle;

  /// No description provided for @browseRequestsTitle.
  ///
  /// In en, this message translates to:
  /// **'Parcels to carry'**
  String get browseRequestsTitle;

  /// No description provided for @browseTripsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No trips right now'**
  String get browseTripsEmptyTitle;

  /// No description provided for @browseTripsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Trips appear here as soon as travelers publish them.'**
  String get browseTripsEmptyBody;

  /// No description provided for @browseTripsEmptyAction.
  ///
  /// In en, this message translates to:
  /// **'Send a parcel'**
  String get browseTripsEmptyAction;

  /// No description provided for @browseRequestsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No parcels to carry right now'**
  String get browseRequestsEmptyTitle;

  /// No description provided for @browseRequestsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Parcels appear here as soon as senders post them.'**
  String get browseRequestsEmptyBody;

  /// No description provided for @browseRequestsEmptyAction.
  ///
  /// In en, this message translates to:
  /// **'Post a trip'**
  String get browseRequestsEmptyAction;

  /// No description provided for @browseNoMatchTitle.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get browseNoMatchTitle;

  /// No description provided for @browseNoMatchBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches these filters. Try other cities or another date.'**
  String get browseNoMatchBody;

  /// No description provided for @browseClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get browseClearFilters;

  /// No description provided for @browseClearFilter.
  ///
  /// In en, this message translates to:
  /// **'Clear {label}'**
  String browseClearFilter(String label);

  /// No description provided for @browseFilterFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get browseFilterFrom;

  /// No description provided for @browseFilterTo.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get browseFilterTo;

  /// No description provided for @browseFilterDate.
  ///
  /// In en, this message translates to:
  /// **'From date'**
  String get browseFilterDate;

  /// No description provided for @browseFilterPickupDate.
  ///
  /// In en, this message translates to:
  /// **'Pickup on or after'**
  String get browseFilterPickupDate;

  /// No description provided for @corridorAll.
  ///
  /// In en, this message translates to:
  /// **'All routes'**
  String get corridorAll;

  /// No description provided for @corridorA11y.
  ///
  /// In en, this message translates to:
  /// **'From {from} to {to}'**
  String corridorA11y(String from, String to);

  /// No description provided for @discoveryListingsOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Not available right now'**
  String get discoveryListingsOffTitle;

  /// No description provided for @discoveryListingsOff.
  ///
  /// In en, this message translates to:
  /// **'Browsing trips and parcels is paused for now. Please check back later.'**
  String get discoveryListingsOff;

  /// No description provided for @discoveryProfilesOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Not available right now'**
  String get discoveryProfilesOffTitle;

  /// No description provided for @discoveryProfilesOff.
  ///
  /// In en, this message translates to:
  /// **'Public profiles are paused for now. Please check back later.'**
  String get discoveryProfilesOff;

  /// No description provided for @discoveryProfileGone.
  ///
  /// In en, this message translates to:
  /// **'This profile is no longer available.'**
  String get discoveryProfileGone;

  /// No description provided for @discoveryShowingEarlier.
  ///
  /// In en, this message translates to:
  /// **'Showing what we loaded earlier'**
  String get discoveryShowingEarlier;

  /// No description provided for @requestCarryAction.
  ///
  /// In en, this message translates to:
  /// **'I can carry this'**
  String get requestCarryAction;

  /// No description provided for @carryExplain.
  ///
  /// In en, this message translates to:
  /// **'We\'ll let the sender know you can carry it, and they decide. Nothing is reserved yet.'**
  String get carryExplain;

  /// No description provided for @carryChooseTrip.
  ///
  /// In en, this message translates to:
  /// **'Which trip?'**
  String get carryChooseTrip;

  /// No description provided for @carryChooseTripHint.
  ///
  /// In en, this message translates to:
  /// **'Pick the journey you would carry this on.'**
  String get carryChooseTripHint;

  /// No description provided for @carryPublishTrip.
  ///
  /// In en, this message translates to:
  /// **'Post a trip to carry this'**
  String get carryPublishTrip;

  /// No description provided for @carrySentTitle.
  ///
  /// In en, this message translates to:
  /// **'Sender notified'**
  String get carrySentTitle;

  /// No description provided for @carryAlreadySentTitle.
  ///
  /// In en, this message translates to:
  /// **'Already sent'**
  String get carryAlreadySentTitle;

  /// No description provided for @carrySentBody.
  ///
  /// In en, this message translates to:
  /// **'We let the sender know. They can ask you to carry it.'**
  String get carrySentBody;

  /// No description provided for @carrySentPartialBody.
  ///
  /// In en, this message translates to:
  /// **'We let the sender know. They can change their parcel to fit your trip, then ask you to carry it.'**
  String get carrySentPartialBody;

  /// No description provided for @partialPickupMoves.
  ///
  /// In en, this message translates to:
  /// **'This trip leaves from {city}, {km} km from your pickup city.'**
  String partialPickupMoves(String city, int km);

  /// No description provided for @partialDeliveryMoves.
  ///
  /// In en, this message translates to:
  /// **'This trip arrives in {city}, {km} km from your delivery city.'**
  String partialDeliveryMoves(String city, int km);

  /// No description provided for @partialPickupCityDiffers.
  ///
  /// In en, this message translates to:
  /// **'The trip doesn\'t leave from the parcel\'s pickup city'**
  String get partialPickupCityDiffers;

  /// No description provided for @partialDeliveryCityDiffers.
  ///
  /// In en, this message translates to:
  /// **'The trip doesn\'t arrive in the parcel\'s delivery city'**
  String get partialDeliveryCityDiffers;

  /// No description provided for @partialPickupDates.
  ///
  /// In en, this message translates to:
  /// **'Pickup dates would need to change'**
  String get partialPickupDates;

  /// No description provided for @partialDeadline.
  ///
  /// In en, this message translates to:
  /// **'Arrives after the delivery deadline'**
  String get partialDeadline;

  /// No description provided for @partialLabelNearbyPickupAndDelivery.
  ///
  /// In en, this message translates to:
  /// **'Other pickup and delivery cities'**
  String get partialLabelNearbyPickupAndDelivery;

  /// No description provided for @partialLabelNearbyDelivery.
  ///
  /// In en, this message translates to:
  /// **'Other delivery city'**
  String get partialLabelNearbyDelivery;

  /// No description provided for @partialLabelNearbyPickup.
  ///
  /// In en, this message translates to:
  /// **'Other pickup city'**
  String get partialLabelNearbyPickup;

  /// No description provided for @partialLabelDates.
  ///
  /// In en, this message translates to:
  /// **'Different dates'**
  String get partialLabelDates;

  /// No description provided for @carryIncompatible.
  ///
  /// In en, this message translates to:
  /// **'This parcel doesn\'t fit that trip:'**
  String get carryIncompatible;

  /// No description provided for @carryDailyCap.
  ///
  /// In en, this message translates to:
  /// **'You have reached today\'s limit for \"I can carry this\". Try again tomorrow.'**
  String get carryDailyCap;

  /// No description provided for @carryRequestGone.
  ///
  /// In en, this message translates to:
  /// **'That parcel is no longer open.'**
  String get carryRequestGone;

  /// No description provided for @carryJourneyGone.
  ///
  /// In en, this message translates to:
  /// **'That trip is no longer available.'**
  String get carryJourneyGone;

  /// No description provided for @rejectCapacity.
  ///
  /// In en, this message translates to:
  /// **'There isn\'t enough space left on every leg.'**
  String get rejectCapacity;

  /// No description provided for @rejectDeadline.
  ///
  /// In en, this message translates to:
  /// **'It would arrive after the deadline.'**
  String get rejectDeadline;

  /// Label on a parcel card whose pickup window has already ended; the parcel stays visible and can still be signalled.
  ///
  /// In en, this message translates to:
  /// **'Pickup time passed'**
  String get discoveryPickupTimePassed;

  /// No description provided for @rejectPickupWindow.
  ///
  /// In en, this message translates to:
  /// **'The traveler can’t collect the parcel during its pickup window.'**
  String get rejectPickupWindow;

  /// No description provided for @rejectPickupStop.
  ///
  /// In en, this message translates to:
  /// **'This trip doesn\'t stop in the parcel\'s pickup city or country.'**
  String get rejectPickupStop;

  /// No description provided for @rejectDeliveryStop.
  ///
  /// In en, this message translates to:
  /// **'This trip doesn\'t stop in the parcel\'s delivery city or country.'**
  String get rejectDeliveryStop;

  /// No description provided for @rejectTiming.
  ///
  /// In en, this message translates to:
  /// **'This trip goes the other way or in the wrong order.'**
  String get rejectTiming;

  /// No description provided for @rejectTripTiming.
  ///
  /// In en, this message translates to:
  /// **'This trip has already left the pickup city, or no longer takes parcels there.'**
  String get rejectTripTiming;

  /// No description provided for @rejectRoute.
  ///
  /// In en, this message translates to:
  /// **'The detour from the route is too large.'**
  String get rejectRoute;

  /// No description provided for @rejectPlaceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'One of the places isn\'t available for matching right now.'**
  String get rejectPlaceUnavailable;

  /// No description provided for @rejectClosed.
  ///
  /// In en, this message translates to:
  /// **'One of them is no longer open.'**
  String get rejectClosed;

  /// No description provided for @rejectVerification.
  ///
  /// In en, this message translates to:
  /// **'The traveler\'s verification isn\'t complete.'**
  String get rejectVerification;

  /// No description provided for @rejectItem.
  ///
  /// In en, this message translates to:
  /// **'This item can\'t be carried on this trip.'**
  String get rejectItem;

  /// No description provided for @rejectGeneric.
  ///
  /// In en, this message translates to:
  /// **'The trip and the parcel don\'t match.'**
  String get rejectGeneric;

  /// No description provided for @focusTripMissingTitle.
  ///
  /// In en, this message translates to:
  /// **'That trip doesn\'t fit this parcel'**
  String get focusTripMissingTitle;

  /// No description provided for @focusTripMissingBody.
  ///
  /// In en, this message translates to:
  /// **'This trip isn\'t in your list of compatible travelers.'**
  String get focusTripMissingBody;

  /// No description provided for @tripLeaves.
  ///
  /// In en, this message translates to:
  /// **'Leaves {date}'**
  String tripLeaves(String date);

  /// No description provided for @tripSpace.
  ///
  /// In en, this message translates to:
  /// **'Space left'**
  String get tripSpace;

  /// No description provided for @tripSpaceLeft.
  ///
  /// In en, this message translates to:
  /// **'{kg} kg left'**
  String tripSpaceLeft(String kg);

  /// No description provided for @tripSpaceLeftUnderOne.
  ///
  /// In en, this message translates to:
  /// **'Less than 1 kg left'**
  String get tripSpaceLeftUnderOne;

  /// No description provided for @tripPreviewSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing is booked until the traveler says yes.'**
  String get tripPreviewSubtitle;

  /// No description provided for @tripChooseParcel.
  ///
  /// In en, this message translates to:
  /// **'Choose one of your parcels'**
  String get tripChooseParcel;

  /// No description provided for @tripPostForRoute.
  ///
  /// In en, this message translates to:
  /// **'Post a parcel for this route'**
  String get tripPostForRoute;

  /// No description provided for @requestCardDeadline.
  ///
  /// In en, this message translates to:
  /// **'By {date}'**
  String requestCardDeadline(String date);

  /// No description provided for @requestOfferedReward.
  ///
  /// In en, this message translates to:
  /// **'Offered reward'**
  String get requestOfferedReward;

  /// No description provided for @publicRatingA11y.
  ///
  /// In en, this message translates to:
  /// **'Rated {rating} out of 5'**
  String publicRatingA11y(String rating);

  /// No description provided for @profileNoUsualRoutes.
  ///
  /// In en, this message translates to:
  /// **'No usual routes shown'**
  String get profileNoUsualRoutes;

  /// No description provided for @homePeopleSenderTitle.
  ///
  /// In en, this message translates to:
  /// **'Travelers on Wassla'**
  String get homePeopleSenderTitle;

  /// No description provided for @homePeopleEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No public profiles yet'**
  String get homePeopleEmptyTitle;

  /// No description provided for @homePeopleEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'People who choose to show a public profile will appear here.'**
  String get homePeopleEmptyBody;

  /// No description provided for @optInTitle.
  ///
  /// In en, this message translates to:
  /// **'Be found on Wassla'**
  String get optInTitle;

  /// No description provided for @optInBody.
  ///
  /// In en, this message translates to:
  /// **'Let senders and travelers find you. Only your first name, your trust badges and the routes you choose are shown.'**
  String get optInBody;

  /// No description provided for @optInPreviewLabel.
  ///
  /// In en, this message translates to:
  /// **'This is what others would see'**
  String get optInPreviewLabel;

  /// No description provided for @optInShow.
  ///
  /// In en, this message translates to:
  /// **'Show my profile'**
  String get optInShow;

  /// No description provided for @optInNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get optInNotNow;

  /// No description provided for @personTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get personTitle;

  /// No description provided for @personGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile unavailable'**
  String get personGoneTitle;

  /// No description provided for @personUsualRoutes.
  ///
  /// In en, this message translates to:
  /// **'Usual routes'**
  String get personUsualRoutes;

  /// No description provided for @personAlertHint.
  ///
  /// In en, this message translates to:
  /// **'Turn on an alert to hear when {name} posts on a route.'**
  String personAlertHint(String name);

  /// No description provided for @personNoUsualRoutes.
  ///
  /// In en, this message translates to:
  /// **'{name} hasn\'t added usual routes.'**
  String personNoUsualRoutes(String name);

  /// No description provided for @personRequests.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s parcels'**
  String personRequests(String name);

  /// No description provided for @personNothingListed.
  ///
  /// In en, this message translates to:
  /// **'{name} has no live trips or open parcels right now.'**
  String personNothingListed(String name);

  /// No description provided for @publicShownTitle.
  ///
  /// In en, this message translates to:
  /// **'What others see'**
  String get publicShownTitle;

  /// No description provided for @publicNeverTitle.
  ///
  /// In en, this message translates to:
  /// **'Always private'**
  String get publicNeverTitle;

  /// No description provided for @publicShowSwitch.
  ///
  /// In en, this message translates to:
  /// **'Show my profile'**
  String get publicShowSwitch;

  /// No description provided for @publicProfileOn.
  ///
  /// In en, this message translates to:
  /// **'Your public profile is on'**
  String get publicProfileOn;

  /// No description provided for @publicHiddenNotice.
  ///
  /// In en, this message translates to:
  /// **'Your profile is not currently visible to others.'**
  String get publicHiddenNotice;

  /// No description provided for @publicRoutesTitle.
  ///
  /// In en, this message translates to:
  /// **'Trips you often make'**
  String get publicRoutesTitle;

  /// No description provided for @publicRoutesLimit.
  ///
  /// In en, this message translates to:
  /// **'Three trips is the most you can show.'**
  String get publicRoutesLimit;

  /// No description provided for @publicRouteAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a trip'**
  String get publicRouteAdd;

  /// No description provided for @publicRouteFrom.
  ///
  /// In en, this message translates to:
  /// **'Trip you often make: from'**
  String get publicRouteFrom;

  /// No description provided for @publicRouteTo.
  ///
  /// In en, this message translates to:
  /// **'Trip you often make: to'**
  String get publicRouteTo;

  /// No description provided for @publicRouteRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {route}'**
  String publicRouteRemove(String route);

  /// No description provided for @publicRouteDuplicate.
  ///
  /// In en, this message translates to:
  /// **'That route is already on your profile.'**
  String get publicRouteDuplicate;

  /// No description provided for @publicPreviewVisible.
  ///
  /// In en, this message translates to:
  /// **'This is what others see right now.'**
  String get publicPreviewVisible;

  /// No description provided for @publicPreviewHidden.
  ///
  /// In en, this message translates to:
  /// **'This is what others would see if you turn it on.'**
  String get publicPreviewHidden;

  /// No description provided for @journeyModeSea.
  ///
  /// In en, this message translates to:
  /// **'Ferry'**
  String get journeyModeSea;

  /// No description provided for @routeSeaMode.
  ///
  /// In en, this message translates to:
  /// **'Ferry'**
  String get routeSeaMode;

  /// No description provided for @routeSeaSwitchedOff.
  ///
  /// In en, this message translates to:
  /// **'Ferry legs are switched off for now.'**
  String get routeSeaSwitchedOff;

  /// No description provided for @routeSeaTicketNote.
  ///
  /// In en, this message translates to:
  /// **'A ferry leg needs your ticket checked before the journey can go live. You add it after saving.'**
  String get routeSeaTicketNote;

  /// No description provided for @routeSeaRefusedSwitchedOff.
  ///
  /// In en, this message translates to:
  /// **'Ferry legs are switched off right now. Choose another way to travel this part.'**
  String get routeSeaRefusedSwitchedOff;

  /// No description provided for @routeSeaRefusedNoCrossing.
  ///
  /// In en, this message translates to:
  /// **'No ferry line runs between these two cities in this direction right now.'**
  String get routeSeaRefusedNoCrossing;

  /// No description provided for @routeSeaRefusedNotPort.
  ///
  /// In en, this message translates to:
  /// **'A ferry runs between port cities. Choose the city, not an airport, for each end of this part.'**
  String get routeSeaRefusedNotPort;

  /// No description provided for @routeSeaLinesFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Ferry lines didn\'t load'**
  String get routeSeaLinesFailedTitle;

  /// No description provided for @routeSeaLinesFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Flights and road legs work as usual. Try again to add a ferry leg.'**
  String get routeSeaLinesFailedBody;

  /// No description provided for @routeErrorSeaRefused.
  ///
  /// In en, this message translates to:
  /// **'A ferry leg on your route can\'t be used right now. The reason is shown on that leg.'**
  String get routeErrorSeaRefused;

  /// No description provided for @journeyErrorStopInvalid.
  ///
  /// In en, this message translates to:
  /// **'One of your stops has handover options we can\'t use. Check the options on each stop.'**
  String get journeyErrorStopInvalid;

  /// No description provided for @journeyErrorRoutesInvalid.
  ///
  /// In en, this message translates to:
  /// **'Those pickup and delivery routes can\'t be used. Keep at least one route on and try again.'**
  String get journeyErrorRoutesInvalid;

  /// No description provided for @routeOfferedTitle.
  ///
  /// In en, this message translates to:
  /// **'Where can you carry parcels?'**
  String get routeOfferedTitle;

  /// No description provided for @routePresetAll.
  ///
  /// In en, this message translates to:
  /// **'All routes'**
  String get routePresetAll;

  /// No description provided for @routePresetInternational.
  ///
  /// In en, this message translates to:
  /// **'International only'**
  String get routePresetInternational;

  /// No description provided for @routePresetFinalDestination.
  ///
  /// In en, this message translates to:
  /// **'To my final destination'**
  String get routePresetFinalDestination;

  /// No description provided for @routePresetCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get routePresetCustom;

  /// No description provided for @routePairDomestic.
  ///
  /// In en, this message translates to:
  /// **'Domestic'**
  String get routePairDomestic;

  /// No description provided for @routePairInternational.
  ///
  /// In en, this message translates to:
  /// **'International'**
  String get routePairInternational;

  /// No description provided for @routeLastPairLocked.
  ///
  /// In en, this message translates to:
  /// **'At least one route has to stay on.'**
  String get routeLastPairLocked;

  /// How many pickup to drop-off routes are switched on.
  ///
  /// In en, this message translates to:
  /// **'{on} of {total, plural, =1{1 route} other{{total} routes}} on'**
  String routeSummaryOn(int on, int total);

  /// No description provided for @routeCapacityMore.
  ///
  /// In en, this message translates to:
  /// **'More capacity options'**
  String get routeCapacityMore;

  /// No description provided for @routeCapacityMoreHelp.
  ///
  /// In en, this message translates to:
  /// **'Optional. Leave a box empty to set no limit.'**
  String get routeCapacityMoreHelp;

  /// No description provided for @routeParcelsLabel.
  ///
  /// In en, this message translates to:
  /// **'Number of parcels (optional)'**
  String get routeParcelsLabel;

  /// No description provided for @routeParcelsInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number of parcels from 1 to 10,000.'**
  String get routeParcelsInvalid;

  /// No description provided for @routeHandoverWindowFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get routeHandoverWindowFrom;

  /// No description provided for @routeHandoverWindowTo.
  ///
  /// In en, this message translates to:
  /// **'Until'**
  String get routeHandoverWindowTo;

  /// No description provided for @routeHandoverNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get routeHandoverNoteLabel;

  /// No description provided for @routeHandoverNoteHint.
  ///
  /// In en, this message translates to:
  /// **'For example: meet at the café by the ferry terminal.'**
  String get routeHandoverNoteHint;

  /// No description provided for @routeHandoverNoteSeen.
  ///
  /// In en, this message translates to:
  /// **'Only you see this until a delivery that uses this stop is paid for. Then the sender of that delivery sees it too.'**
  String get routeHandoverNoteSeen;

  /// No description provided for @routeWindowIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Set both a start and an end, or remove the window.'**
  String get routeWindowIncomplete;

  /// No description provided for @routeWindowOrder.
  ///
  /// In en, this message translates to:
  /// **'The window has to end after it starts.'**
  String get routeWindowOrder;

  /// No description provided for @routeWindowOutside.
  ///
  /// In en, this message translates to:
  /// **'The window has to fall between arriving at this stop and leaving it.'**
  String get routeWindowOutside;

  /// No description provided for @routeCarryTitle.
  ///
  /// In en, this message translates to:
  /// **'What you carry'**
  String get routeCarryTitle;

  /// No description provided for @routeCarryHelp.
  ///
  /// In en, this message translates to:
  /// **'Switch off anything you won\'t take. Expand a group to pick items. Senders only find you for parcels you accept.'**
  String get routeCarryHelp;

  /// No description provided for @routeCarryLastOne.
  ///
  /// In en, this message translates to:
  /// **'At least one kind of item has to stay on.'**
  String get routeCarryLastOne;

  /// How many item kinds in a group stay accepted when some are switched off.
  ///
  /// In en, this message translates to:
  /// **'{accepted} of {total} accepted'**
  String routeCarryAcceptedCount(int accepted, int total);

  /// No description provided for @routeMaxParcelLabel.
  ///
  /// In en, this message translates to:
  /// **'Biggest parcel I accept'**
  String get routeMaxParcelLabel;

  /// No description provided for @routeMaxParcelAny.
  ///
  /// In en, this message translates to:
  /// **'Any size'**
  String get routeMaxParcelAny;

  /// No description provided for @routeMaxParcelAnyHelp.
  ///
  /// In en, this message translates to:
  /// **'No size limit'**
  String get routeMaxParcelAnyHelp;

  /// No description provided for @journeyStepRoute.
  ///
  /// In en, this message translates to:
  /// **'Route'**
  String get journeyStepRoute;

  /// No description provided for @journeyStepLegs.
  ///
  /// In en, this message translates to:
  /// **'Transport and times'**
  String get journeyStepLegs;

  /// No description provided for @journeyStepCapacity.
  ///
  /// In en, this message translates to:
  /// **'Capacity'**
  String get journeyStepCapacity;

  /// No description provided for @journeyStepReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get journeyStepReview;

  /// No description provided for @journeyRouteWhere.
  ///
  /// In en, this message translates to:
  /// **'Where are you going?'**
  String get journeyRouteWhere;

  /// No description provided for @journeyCapacityTitle.
  ///
  /// In en, this message translates to:
  /// **'How much can you take?'**
  String get journeyCapacityTitle;

  /// No description provided for @journeyCapacityHelp.
  ///
  /// In en, this message translates to:
  /// **'One capacity for the whole trip. A parcel only uses space on the legs it travels.'**
  String get journeyCapacityHelp;

  /// No description provided for @journeyCapacityPerLeg.
  ///
  /// In en, this message translates to:
  /// **'My capacity is different on some legs'**
  String get journeyCapacityPerLeg;

  /// No description provided for @journeyPickupRolePickup.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get journeyPickupRolePickup;

  /// No description provided for @journeyPickupRoleDropoff.
  ///
  /// In en, this message translates to:
  /// **'Drop-off'**
  String get journeyPickupRoleDropoff;

  /// No description provided for @journeyPickupRoleBoth.
  ///
  /// In en, this message translates to:
  /// **'Pickup and drop-off'**
  String get journeyPickupRoleBoth;

  /// No description provided for @journeyPickupOtherTimes.
  ///
  /// In en, this message translates to:
  /// **'Other times'**
  String get journeyPickupOtherTimes;

  /// No description provided for @journeyPickupNoWindow.
  ///
  /// In en, this message translates to:
  /// **'No time set: you\'ll agree on one in the chat.'**
  String get journeyPickupNoWindow;

  /// No description provided for @journeyPickupWindowRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get journeyPickupWindowRemove;

  /// A stop's meeting window when it starts and ends on the same day.
  ///
  /// In en, this message translates to:
  /// **'Senders can meet you in {city} from {from} to {to}, {date} ({city} time)'**
  String journeyPickupWindowSameDay(
    String city,
    String from,
    String to,
    String date,
  );

  /// A stop's meeting window when it spans more than one day.
  ///
  /// In en, this message translates to:
  /// **'Senders can meet you in {city} from {from} to {to} ({city} time)'**
  String journeyPickupWindow(String city, String from, String to);

  /// No description provided for @journeyReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Is this your trip?'**
  String get journeyReviewTitle;

  /// No description provided for @journeyPauseAction.
  ///
  /// In en, this message translates to:
  /// **'Pause journey'**
  String get journeyPauseAction;

  /// No description provided for @journeyPauseConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Pause this journey?'**
  String get journeyPauseConfirmTitle;

  /// No description provided for @journeyPauseConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Senders stop finding it and nobody can start a new offer on it. Deliveries already paid for carry on, and an offer already pending can\'t be accepted until you resume.'**
  String get journeyPauseConfirmBody;

  /// No description provided for @journeyPaused.
  ///
  /// In en, this message translates to:
  /// **'Journey paused.'**
  String get journeyPaused;

  /// No description provided for @journeyResumeAction.
  ///
  /// In en, this message translates to:
  /// **'Resume journey'**
  String get journeyResumeAction;

  /// No description provided for @journeyResumed.
  ///
  /// In en, this message translates to:
  /// **'Journey resumed.'**
  String get journeyResumed;

  /// No description provided for @journeyPausedBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'This journey is paused'**
  String get journeyPausedBannerTitle;

  /// No description provided for @journeyPausedBannerBody.
  ///
  /// In en, this message translates to:
  /// **'Senders can\'t find it and offers on it can\'t be accepted. Deliveries already paid for carry on as normal.'**
  String get journeyPausedBannerBody;

  /// No description provided for @journeyPausedStaffBody.
  ///
  /// In en, this message translates to:
  /// **'Wassla paused this journey. Contact support to have it resumed.'**
  String get journeyPausedStaffBody;

  /// No description provided for @journeyErrorNotPausable.
  ///
  /// In en, this message translates to:
  /// **'This journey can\'t be paused in its current state.'**
  String get journeyErrorNotPausable;

  /// No description provided for @journeyErrorPausedByStaff.
  ///
  /// In en, this message translates to:
  /// **'Wassla paused this journey, so only support can resume it.'**
  String get journeyErrorPausedByStaff;

  /// No description provided for @journeyCapacityParcelsValue.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel} other{{count} parcels}}'**
  String journeyCapacityParcelsValue(int count);

  /// No description provided for @journeyHandoverTitle.
  ///
  /// In en, this message translates to:
  /// **'Handover at your stops'**
  String get journeyHandoverTitle;

  /// A stop's meeting window.
  ///
  /// In en, this message translates to:
  /// **'Between {from} and {to}'**
  String journeyHandoverWindow(String from, String to);

  /// No description provided for @journeyCarryTitle.
  ///
  /// In en, this message translates to:
  /// **'What you carry'**
  String get journeyCarryTitle;

  /// No description provided for @journeyCarryAll.
  ///
  /// In en, this message translates to:
  /// **'Takes every kind of item'**
  String get journeyCarryAll;

  /// The item kinds the traveler declines.
  ///
  /// In en, this message translates to:
  /// **'Won\'t take: {items}'**
  String journeyCarryRefuses(String items);

  /// No description provided for @journeyCarryNoFragile.
  ///
  /// In en, this message translates to:
  /// **'No fragile items'**
  String get journeyCarryNoFragile;

  /// The pickup to drop-off routes a trip carries, when it leaves some out.
  ///
  /// In en, this message translates to:
  /// **'Carries parcels: {routes}'**
  String journeyCarriesRoutes(String routes);

  /// The biggest parcel a journey accepts, with its approximate size.
  ///
  /// In en, this message translates to:
  /// **'Biggest parcel: {size}'**
  String journeyBiggestParcel(String size);

  /// No description provided for @proofExplainerSea.
  ///
  /// In en, this message translates to:
  /// **'Ferry ticket or booking. We check it, then you can publish your trip.'**
  String get proofExplainerSea;

  /// No description provided for @proofExplainerSeaAuto.
  ///
  /// In en, this message translates to:
  /// **'Ferry ticket or booking. Once every check is approved, your trip goes live by itself.'**
  String get proofExplainerSeaAuto;

  /// No description provided for @proofChecklistTitle.
  ///
  /// In en, this message translates to:
  /// **'Can you read it all?'**
  String get proofChecklistTitle;

  /// No description provided for @proofChecklistFlight.
  ///
  /// In en, this message translates to:
  /// **'Your name, the flight, the date and both airports.'**
  String get proofChecklistFlight;

  /// No description provided for @proofChecklistSea.
  ///
  /// In en, this message translates to:
  /// **'Your name, the ferry, the date and both ports.'**
  String get proofChecklistSea;

  /// No description provided for @rejectSea.
  ///
  /// In en, this message translates to:
  /// **'A ferry line on this trip isn\'t available right now.'**
  String get rejectSea;

  /// No description provided for @rejectPaused.
  ///
  /// In en, this message translates to:
  /// **'The traveler has paused this trip.'**
  String get rejectPaused;

  /// No description provided for @rejectHandover.
  ///
  /// In en, this message translates to:
  /// **'The traveler doesn\'t take handovers at the places you need.'**
  String get rejectHandover;

  /// No description provided for @rejectNotAccepted.
  ///
  /// In en, this message translates to:
  /// **'The traveler doesn\'t take this kind of item.'**
  String get rejectNotAccepted;

  /// No description provided for @rejectVolume.
  ///
  /// In en, this message translates to:
  /// **'There isn\'t enough room left for this parcel\'s size.'**
  String get rejectVolume;

  /// No description provided for @rejectParcelSlots.
  ///
  /// In en, this message translates to:
  /// **'The traveler has no parcel places left.'**
  String get rejectParcelSlots;

  /// No description provided for @findTravelersSeaProofApproved.
  ///
  /// In en, this message translates to:
  /// **'Ferry ticket verified'**
  String get findTravelersSeaProofApproved;

  /// No description provided for @findTravelersCaveatVolume.
  ///
  /// In en, this message translates to:
  /// **'This traveler limits volume and your request has no size, so we couldn\'t check that your parcel fits. They decide when they accept.'**
  String get findTravelersCaveatVolume;

  /// No description provided for @staleJourneyPaused.
  ///
  /// In en, this message translates to:
  /// **'This journey is paused, so nothing on it can be accepted until it resumes.'**
  String get staleJourneyPaused;

  /// No description provided for @dealHandoverTitle.
  ///
  /// In en, this message translates to:
  /// **'Where and when to meet'**
  String get dealHandoverTitle;

  /// No description provided for @dealHandoverPickup.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get dealHandoverPickup;

  /// No description provided for @dealHandoverDropoff.
  ///
  /// In en, this message translates to:
  /// **'Drop-off'**
  String get dealHandoverDropoff;

  /// No description provided for @trackingNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Tracking number'**
  String get trackingNumberLabel;

  /// No description provided for @trackingNumberCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy tracking number'**
  String get trackingNumberCopy;

  /// No description provided for @trackingNumberCopied.
  ///
  /// In en, this message translates to:
  /// **'Tracking number copied'**
  String get trackingNumberCopied;

  /// No description provided for @progressTitle.
  ///
  /// In en, this message translates to:
  /// **'Trip progress'**
  String get progressTitle;

  /// No description provided for @progressIntro.
  ///
  /// In en, this message translates to:
  /// **'Tell senders how your trip is going. They see your update marked as reported by you. It never moves a payment.'**
  String get progressIntro;

  /// No description provided for @progressReportedAtPort.
  ///
  /// In en, this message translates to:
  /// **'At the port'**
  String get progressReportedAtPort;

  /// No description provided for @progressReportedDeparted.
  ///
  /// In en, this message translates to:
  /// **'Departed'**
  String get progressReportedDeparted;

  /// No description provided for @progressReportedArrived.
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get progressReportedArrived;

  /// No description provided for @progressStepFlightDeparted.
  ///
  /// In en, this message translates to:
  /// **'Boarded'**
  String get progressStepFlightDeparted;

  /// No description provided for @progressStepFlightArrived.
  ///
  /// In en, this message translates to:
  /// **'Landed'**
  String get progressStepFlightArrived;

  /// No description provided for @progressStepDriveDeparted.
  ///
  /// In en, this message translates to:
  /// **'Set off'**
  String get progressStepDriveDeparted;

  /// No description provided for @progressStepDriveArrived.
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get progressStepDriveArrived;

  /// No description provided for @progressStepSeaDeparted.
  ///
  /// In en, this message translates to:
  /// **'Ferry left'**
  String get progressStepSeaDeparted;

  /// No description provided for @progressStepSeaArrived.
  ///
  /// In en, this message translates to:
  /// **'Ferry arrived'**
  String get progressStepSeaArrived;

  /// No description provided for @progressAvailableFrom.
  ///
  /// In en, this message translates to:
  /// **'You can press it after {time}.'**
  String progressAvailableFrom(String time);

  /// No description provided for @progressNeedsNetwork.
  ///
  /// In en, this message translates to:
  /// **'Needs a connection. Nothing is saved for later.'**
  String get progressNeedsNetwork;

  /// No description provided for @progressUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get progressUndo;

  /// No description provided for @progressUndoHint.
  ///
  /// In en, this message translates to:
  /// **'You can undo an update for 10 minutes.'**
  String get progressUndoHint;

  /// No description provided for @progressSent.
  ///
  /// In en, this message translates to:
  /// **'Update shared with the senders.'**
  String get progressSent;

  /// No description provided for @progressUndone.
  ///
  /// In en, this message translates to:
  /// **'Update removed.'**
  String get progressUndone;

  /// No description provided for @progressErrorOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection, so your update was not sent. Try again when you are back online.'**
  String get progressErrorOffline;

  /// No description provided for @progressErrorTooEarly.
  ///
  /// In en, this message translates to:
  /// **'It is too early to report this.'**
  String get progressErrorTooEarly;

  /// No description provided for @progressErrorOutOfOrder.
  ///
  /// In en, this message translates to:
  /// **'That step does not come next. Pull down to refresh.'**
  String get progressErrorOutOfOrder;

  /// No description provided for @progressErrorNotReportable.
  ///
  /// In en, this message translates to:
  /// **'This journey cannot take updates right now.'**
  String get progressErrorNotReportable;

  /// No description provided for @progressErrorUndoClosed.
  ///
  /// In en, this message translates to:
  /// **'The 10 minutes to undo this update have passed.'**
  String get progressErrorUndoClosed;

  /// No description provided for @progressErrorHasFollowup.
  ///
  /// In en, this message translates to:
  /// **'A later update depends on this one, so it cannot be undone.'**
  String get progressErrorHasFollowup;

  /// Asks if the traveler has left a place.
  ///
  /// In en, this message translates to:
  /// **'Did you depart from {place}?'**
  String progressQuestionDeparted(String place);

  /// No description provided for @progressQuestionDepartedBare.
  ///
  /// In en, this message translates to:
  /// **'Did you depart?'**
  String get progressQuestionDepartedBare;

  /// Asks if the traveler has reached a place.
  ///
  /// In en, this message translates to:
  /// **'Did you arrive in {place}?'**
  String progressQuestionArrived(String place);

  /// No description provided for @progressQuestionArrivedBare.
  ///
  /// In en, this message translates to:
  /// **'Did you arrive?'**
  String get progressQuestionArrivedBare;

  /// Asks if the traveler is at a port.
  ///
  /// In en, this message translates to:
  /// **'Are you at the port in {place}?'**
  String progressQuestionAtPort(String place);

  /// No description provided for @progressQuestionAtPortBare.
  ///
  /// In en, this message translates to:
  /// **'Are you at the port?'**
  String get progressQuestionAtPortBare;

  /// Asks if the traveler boarded the flight leaving a place.
  ///
  /// In en, this message translates to:
  /// **'Have you boarded your flight from {place}?'**
  String progressQuestionFlightDeparted(String place);

  /// No description provided for @progressQuestionFlightDepartedBare.
  ///
  /// In en, this message translates to:
  /// **'Are you on the plane?'**
  String get progressQuestionFlightDepartedBare;

  /// Asks if the flight landed at a place.
  ///
  /// In en, this message translates to:
  /// **'Have you landed in {place}?'**
  String progressQuestionFlightArrived(String place);

  /// No description provided for @progressQuestionFlightArrivedBare.
  ///
  /// In en, this message translates to:
  /// **'Have you landed?'**
  String get progressQuestionFlightArrivedBare;

  /// Asks if a drive left a place.
  ///
  /// In en, this message translates to:
  /// **'Have you set off from {place}?'**
  String progressQuestionDriveDeparted(String place);

  /// No description provided for @progressQuestionDriveDepartedBare.
  ///
  /// In en, this message translates to:
  /// **'Have you set off?'**
  String get progressQuestionDriveDepartedBare;

  /// Asks if a drive reached a place.
  ///
  /// In en, this message translates to:
  /// **'Have you arrived in {place}?'**
  String progressQuestionDriveArrived(String place);

  /// No description provided for @progressQuestionDriveArrivedBare.
  ///
  /// In en, this message translates to:
  /// **'Have you arrived?'**
  String get progressQuestionDriveArrivedBare;

  /// Asks if the ferry left a place.
  ///
  /// In en, this message translates to:
  /// **'Has your ferry left {place}?'**
  String progressQuestionSeaDeparted(String place);

  /// No description provided for @progressQuestionSeaDepartedBare.
  ///
  /// In en, this message translates to:
  /// **'Has your ferry left?'**
  String get progressQuestionSeaDepartedBare;

  /// Asks if the ferry reached a place.
  ///
  /// In en, this message translates to:
  /// **'Has your ferry arrived in {place}?'**
  String progressQuestionSeaArrived(String place);

  /// No description provided for @progressQuestionSeaArrivedBare.
  ///
  /// In en, this message translates to:
  /// **'Has your ferry arrived?'**
  String get progressQuestionSeaArrivedBare;

  /// No description provided for @progressYesDeparted.
  ///
  /// In en, this message translates to:
  /// **'Yes, departed'**
  String get progressYesDeparted;

  /// No description provided for @progressYesArrived.
  ///
  /// In en, this message translates to:
  /// **'Yes, arrived'**
  String get progressYesArrived;

  /// No description provided for @progressYesAtPort.
  ///
  /// In en, this message translates to:
  /// **'Yes, I\'m here'**
  String get progressYesAtPort;

  /// No description provided for @progressYesFlightDeparted.
  ///
  /// In en, this message translates to:
  /// **'Yes, I’m on board'**
  String get progressYesFlightDeparted;

  /// No description provided for @progressYesFlightArrived.
  ///
  /// In en, this message translates to:
  /// **'I’ve landed'**
  String get progressYesFlightArrived;

  /// No description provided for @progressYesDriveDeparted.
  ///
  /// In en, this message translates to:
  /// **'Yes, I\'ve set off'**
  String get progressYesDriveDeparted;

  /// No description provided for @progressYesDriveArrived.
  ///
  /// In en, this message translates to:
  /// **'Yes, I\'ve arrived'**
  String get progressYesDriveArrived;

  /// No description provided for @progressYesSea.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get progressYesSea;

  /// A confirmed step with its time.
  ///
  /// In en, this message translates to:
  /// **'{step} at {time}'**
  String progressEventConfirmed(String step, String time);

  /// No description provided for @progressEventConfirmedBy.
  ///
  /// In en, this message translates to:
  /// **'Confirmed by the traveler'**
  String get progressEventConfirmedBy;

  /// No description provided for @progressEventConfirmedByYou.
  ///
  /// In en, this message translates to:
  /// **'Confirmed by you'**
  String get progressEventConfirmedByYou;

  /// The traveler's estimate.
  ///
  /// In en, this message translates to:
  /// **'Now expected {time}'**
  String progressEventEstimate(String time);

  /// The estimate line's second line, with the planned time.
  ///
  /// In en, this message translates to:
  /// **'Traveler\'s estimate · scheduled {scheduled}'**
  String progressEventEstimateNote(String scheduled);

  /// The estimate line's second line on the traveler's own trip, with the planned time.
  ///
  /// In en, this message translates to:
  /// **'Your estimate · scheduled {scheduled}'**
  String progressEventEstimateNoteYou(String scheduled);

  /// A step whose expected or scheduled time has passed.
  ///
  /// In en, this message translates to:
  /// **'Due {time}'**
  String progressEventDue(String time);

  /// No description provided for @progressEventDueNote.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the traveler to confirm'**
  String get progressEventDueNote;

  /// No description provided for @progressEventDueNoteYou.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you to confirm'**
  String get progressEventDueNoteYou;

  /// A step in the future with no estimate.
  ///
  /// In en, this message translates to:
  /// **'Scheduled {time}'**
  String progressEventScheduled(String time);

  /// A step the traveler never reported; never a warning.
  ///
  /// In en, this message translates to:
  /// **'{step}: not reported'**
  String progressEventNotReported(String step);

  /// A clock time on a city's own clock.
  ///
  /// In en, this message translates to:
  /// **'{time}, {city} time'**
  String progressCityTime(String time, String city);

  /// The time a question is about, planned.
  ///
  /// In en, this message translates to:
  /// **'Scheduled {time}'**
  String progressTimeScheduled(String time);

  /// The time a question is about, from the traveler's estimate.
  ///
  /// In en, this message translates to:
  /// **'Your estimate: {time}'**
  String progressTimeEstimate(String time);

  /// No description provided for @progressQuestionNote.
  ///
  /// In en, this message translates to:
  /// **'Every sender on this leg is told.'**
  String get progressQuestionNote;

  /// No description provided for @progressAskLater.
  ///
  /// In en, this message translates to:
  /// **'Ask me later'**
  String get progressAskLater;

  /// When a snoozed question comes back.
  ///
  /// In en, this message translates to:
  /// **'We\'ll ask you again at {time}'**
  String progressSnoozedUntil(String time);

  /// No description provided for @progressRunningLate.
  ///
  /// In en, this message translates to:
  /// **'I\'m running late'**
  String get progressRunningLate;

  /// The reminder's answer reached the server. It replaces the reminder notification.
  ///
  /// In en, this message translates to:
  /// **'Done. Your senders can see it.'**
  String get reminderAnswerSent;

  /// The traveler asked the reminder to come back later. It replaces the reminder notification.
  ///
  /// In en, this message translates to:
  /// **'We\'ll ask you again at {time}.'**
  String reminderAnswerSnoozed(String time);

  /// The reminder was answered somewhere else already. It replaces the reminder notification.
  ///
  /// In en, this message translates to:
  /// **'Already answered. Open Wassla to see your trip.'**
  String get reminderAnswerAlready;

  /// The reminder's answer could not reach the server; tapping the notification opens the question.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t send your answer. Tap to answer in Wassla.'**
  String get reminderAnswerFailed;

  /// No description provided for @progressDelayTitle.
  ///
  /// In en, this message translates to:
  /// **'Running late?'**
  String get progressDelayTitle;

  /// No description provided for @progressDelayQuestionBoard.
  ///
  /// In en, this message translates to:
  /// **'When do you now expect to board?'**
  String get progressDelayQuestionBoard;

  /// No description provided for @progressDelayQuestionLeave.
  ///
  /// In en, this message translates to:
  /// **'When do you now expect to leave?'**
  String get progressDelayQuestionLeave;

  /// No description provided for @progressDelayQuestionLand.
  ///
  /// In en, this message translates to:
  /// **'When do you now expect to land?'**
  String get progressDelayQuestionLand;

  /// No description provided for @progressDelayQuestionArrive.
  ///
  /// In en, this message translates to:
  /// **'When do you now expect to arrive?'**
  String get progressDelayQuestionArrive;

  /// No description provided for @progressDelayIn30.
  ///
  /// In en, this message translates to:
  /// **'In 30 minutes'**
  String get progressDelayIn30;

  /// No description provided for @progressDelayIn1Hour.
  ///
  /// In en, this message translates to:
  /// **'In 1 hour'**
  String get progressDelayIn1Hour;

  /// No description provided for @progressDelayIn2Hours.
  ///
  /// In en, this message translates to:
  /// **'In 2 hours'**
  String get progressDelayIn2Hours;

  /// No description provided for @progressDelayLate30.
  ///
  /// In en, this message translates to:
  /// **'30 minutes late'**
  String get progressDelayLate30;

  /// No description provided for @progressDelayLate1Hour.
  ///
  /// In en, this message translates to:
  /// **'1 hour late'**
  String get progressDelayLate1Hour;

  /// No description provided for @progressDelayLate2Hours.
  ///
  /// In en, this message translates to:
  /// **'2 hours late'**
  String get progressDelayLate2Hours;

  /// No description provided for @progressDelayOther.
  ///
  /// In en, this message translates to:
  /// **'Other time'**
  String get progressDelayOther;

  /// The chosen new time.
  ///
  /// In en, this message translates to:
  /// **'New time: {time}'**
  String progressDelayNewTime(String time);

  /// No description provided for @progressDelaySubmit.
  ///
  /// In en, this message translates to:
  /// **'Tell my senders'**
  String get progressDelaySubmit;

  /// No description provided for @progressDelayNote.
  ///
  /// In en, this message translates to:
  /// **'Every sender with a parcel on this leg sees it, marked as your estimate.'**
  String get progressDelayNote;

  /// No description provided for @progressDelayChangeTimes.
  ///
  /// In en, this message translates to:
  /// **'Change trip times'**
  String get progressDelayChangeTimes;

  /// No description provided for @progressErrorEstimateClosed.
  ///
  /// In en, this message translates to:
  /// **'That step is already done, so there is nothing to change.'**
  String get progressErrorEstimateClosed;

  /// No description provided for @progressErrorEstimateInPast.
  ///
  /// In en, this message translates to:
  /// **'Choose a time in the future.'**
  String get progressErrorEstimateInPast;

  /// No description provided for @progressErrorEstimateTooLate.
  ///
  /// In en, this message translates to:
  /// **'This is more than 48 hours after the planned time. Change the trip times instead.'**
  String get progressErrorEstimateTooLate;

  /// No description provided for @progressErrorEstimateOrder.
  ///
  /// In en, this message translates to:
  /// **'The arrival must come after the departure.'**
  String get progressErrorEstimateOrder;

  /// No description provided for @trackingTitle.
  ///
  /// In en, this message translates to:
  /// **'Where your parcel is'**
  String get trackingTitle;

  /// No description provided for @trackingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Reported by your traveler, not GPS. Times on each city\'s clock. Only the recipient\'s code marks it delivered.'**
  String get trackingSubtitle;

  /// No description provided for @trackingTitleTraveler.
  ///
  /// In en, this message translates to:
  /// **'The parcel you\'re carrying'**
  String get trackingTitleTraveler;

  /// No description provided for @trackingSubtitleTraveler.
  ///
  /// In en, this message translates to:
  /// **'Times on each city\'s clock. Enter the recipient\'s code at delivery to mark it delivered.'**
  String get trackingSubtitleTraveler;

  /// No description provided for @problemsTitle.
  ///
  /// In en, this message translates to:
  /// **'Problems reported'**
  String get problemsTitle;

  /// No description provided for @problemReportAction.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get problemReportAction;

  /// No description provided for @problemSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get problemSheetTitle;

  /// No description provided for @problemSheetIntro.
  ///
  /// In en, this message translates to:
  /// **'What went wrong with this delivery?'**
  String get problemSheetIntro;

  /// No description provided for @problemKindSenderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The sender did not come'**
  String get problemKindSenderUnavailable;

  /// No description provided for @problemKindTravelerNoShow.
  ///
  /// In en, this message translates to:
  /// **'The traveler did not come'**
  String get problemKindTravelerNoShow;

  /// No description provided for @problemKindRecipientUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The recipient is not available'**
  String get problemKindRecipientUnavailable;

  /// No description provided for @problemKindParcelMismatch.
  ///
  /// In en, this message translates to:
  /// **'The parcel is not what was described'**
  String get problemKindParcelMismatch;

  /// No description provided for @problemKindParcelDamaged.
  ///
  /// In en, this message translates to:
  /// **'The parcel is damaged'**
  String get problemKindParcelDamaged;

  /// No description provided for @problemKindPickupRefused.
  ///
  /// In en, this message translates to:
  /// **'Parcel refused at pickup'**
  String get problemKindPickupRefused;

  /// No description provided for @problemKindParcelLost.
  ///
  /// In en, this message translates to:
  /// **'The parcel is lost'**
  String get problemKindParcelLost;

  /// No description provided for @problemKindParcelStolen.
  ///
  /// In en, this message translates to:
  /// **'The parcel was stolen'**
  String get problemKindParcelStolen;

  /// No description provided for @problemKindParcelSeized.
  ///
  /// In en, this message translates to:
  /// **'The parcel was seized'**
  String get problemKindParcelSeized;

  /// No description provided for @problemKindParcelDelayed.
  ///
  /// In en, this message translates to:
  /// **'The parcel is late'**
  String get problemKindParcelDelayed;

  /// No description provided for @problemKindNotDelivered.
  ///
  /// In en, this message translates to:
  /// **'The parcel was not delivered'**
  String get problemKindNotDelivered;

  /// No description provided for @problemClaimLabel.
  ///
  /// In en, this message translates to:
  /// **'Parcel value claim (optional)'**
  String get problemClaimLabel;

  /// No description provided for @problemClaimHelp.
  ///
  /// In en, this message translates to:
  /// **'Only you and Wassla staff can see this claim. It does not guarantee compensation.'**
  String get problemClaimHelp;

  /// No description provided for @problemClaimInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a positive amount in euros with up to two decimal places.'**
  String get problemClaimInvalid;

  /// No description provided for @problemClaimPending.
  ///
  /// In en, this message translates to:
  /// **'Claim under review'**
  String get problemClaimPending;

  /// No description provided for @problemClaimRecorded.
  ///
  /// In en, this message translates to:
  /// **'Claim recorded'**
  String get problemClaimRecorded;

  /// No description provided for @problemClaimDeclined.
  ///
  /// In en, this message translates to:
  /// **'Claim declined'**
  String get problemClaimDeclined;

  /// No description provided for @problemBeforePickup.
  ///
  /// In en, this message translates to:
  /// **'Before pickup'**
  String get problemBeforePickup;

  /// No description provided for @problemInTransit.
  ///
  /// In en, this message translates to:
  /// **'In transit'**
  String get problemInTransit;

  /// No description provided for @problemDelivered.
  ///
  /// In en, this message translates to:
  /// **'After delivery'**
  String get problemDelivered;

  /// No description provided for @problemPhotoIntro.
  ///
  /// In en, this message translates to:
  /// **'Optional photo for Wassla staff only. JPEG or PNG, up to 10 MB.'**
  String get problemPhotoIntro;

  /// No description provided for @problemPhotoReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Report saved'**
  String get problemPhotoReadyTitle;

  /// No description provided for @problemSendPhoto.
  ///
  /// In en, this message translates to:
  /// **'Send photo'**
  String get problemSendPhoto;

  /// No description provided for @problemPhotoReady.
  ///
  /// In en, this message translates to:
  /// **'Photo selected'**
  String get problemPhotoReady;

  /// No description provided for @problemPhotoAttached.
  ///
  /// In en, this message translates to:
  /// **'Photo sent to Wassla staff'**
  String get problemPhotoAttached;

  /// No description provided for @problemPhotoPartial.
  ///
  /// In en, this message translates to:
  /// **'Your report was saved, but the photo was not sent. Try uploading just the photo again.'**
  String get problemPhotoPartial;

  /// No description provided for @problemPhotoInvalid.
  ///
  /// In en, this message translates to:
  /// **'Choose a JPEG or PNG photo up to 10 MB.'**
  String get problemPhotoInvalid;

  /// No description provided for @problemPhotoClosed.
  ///
  /// In en, this message translates to:
  /// **'Your report was saved. It no longer accepts a photo.'**
  String get problemPhotoClosed;

  /// No description provided for @problemDuplicate.
  ///
  /// In en, this message translates to:
  /// **'A report already exists. Review it in the delivery details.'**
  String get problemDuplicate;

  /// No description provided for @problemKindTripDisrupted.
  ///
  /// In en, this message translates to:
  /// **'The trip is cancelled or delayed'**
  String get problemKindTripDisrupted;

  /// No description provided for @problemKindCustomsDelay.
  ///
  /// In en, this message translates to:
  /// **'Held up at customs'**
  String get problemKindCustomsDelay;

  /// No description provided for @problemKindOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get problemKindOther;

  /// No description provided for @problemNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'What happened? (optional)'**
  String get problemNoteLabel;

  /// No description provided for @problemNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Both parties can read this note. Leave out private details.'**
  String get problemNoteHint;

  /// No description provided for @problemNextBody.
  ///
  /// In en, this message translates to:
  /// **'This records the problem for Wassla to review. It does not cancel the delivery or refund anyone by itself.'**
  String get problemNextBody;

  /// No description provided for @problemPhotoOnlyStaff.
  ///
  /// In en, this message translates to:
  /// **'Only our staff see it'**
  String get problemPhotoOnlyStaff;

  /// No description provided for @problemDoesNotStopMoney.
  ///
  /// In en, this message translates to:
  /// **'A report doesn’t stop the money. Open a dispute for that.'**
  String get problemDoesNotStopMoney;

  /// No description provided for @problemSendAction.
  ///
  /// In en, this message translates to:
  /// **'Send the report'**
  String get problemSendAction;

  /// No description provided for @problemReportedByYou.
  ///
  /// In en, this message translates to:
  /// **'Reported by you'**
  String get problemReportedByYou;

  /// No description provided for @problemReportedByOther.
  ///
  /// In en, this message translates to:
  /// **'Reported by the other person'**
  String get problemReportedByOther;

  /// No description provided for @problemStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get problemStatusOpen;

  /// No description provided for @problemStatusEscalated.
  ///
  /// In en, this message translates to:
  /// **'With Wassla staff'**
  String get problemStatusEscalated;

  /// No description provided for @problemStatusAcknowledged.
  ///
  /// In en, this message translates to:
  /// **'Being looked at'**
  String get problemStatusAcknowledged;

  /// No description provided for @problemStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get problemStatusClosed;

  /// No description provided for @problemErrorOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection. Nothing was sent. Try again when you are online.'**
  String get problemErrorOffline;

  /// No description provided for @problemErrorNoShowClosed.
  ///
  /// In en, this message translates to:
  /// **'This can’t be reported right now. The pickup time may not have come yet, or the parcel may already be collected.'**
  String get problemErrorNoShowClosed;

  /// No description provided for @problemErrorNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'This delivery can’t take a report right now.'**
  String get problemErrorNotAllowed;

  /// No description provided for @problemErrorNoteTooLong.
  ///
  /// In en, this message translates to:
  /// **'The note is too long. Keep it under 1,000 characters.'**
  String get problemErrorNoteTooLong;

  /// No description provided for @noShowActionSender.
  ///
  /// In en, this message translates to:
  /// **'The sender did not come'**
  String get noShowActionSender;

  /// No description provided for @noShowActionTraveler.
  ///
  /// In en, this message translates to:
  /// **'The traveler did not come'**
  String get noShowActionTraveler;

  /// No description provided for @noShowSheetIntro.
  ///
  /// In en, this message translates to:
  /// **'Tell us if the other person has not shown up for the handover.'**
  String get noShowSheetIntro;

  /// No description provided for @noShowNextBody.
  ///
  /// In en, this message translates to:
  /// **'Wassla staff will look at it. Nothing is cancelled or refunded yet.'**
  String get noShowNextBody;

  /// No description provided for @noShowSendAction.
  ///
  /// In en, this message translates to:
  /// **'Send to Wassla'**
  String get noShowSendAction;

  /// No description provided for @noShowReportedSender.
  ///
  /// In en, this message translates to:
  /// **'You reported that the sender did not come'**
  String get noShowReportedSender;

  /// No description provided for @noShowReportedTraveler.
  ///
  /// In en, this message translates to:
  /// **'You reported that the traveler did not come'**
  String get noShowReportedTraveler;

  /// No description provided for @noShowMessageInChat.
  ///
  /// In en, this message translates to:
  /// **'Message in chat'**
  String get noShowMessageInChat;

  /// No description provided for @noShowReplyInChat.
  ///
  /// In en, this message translates to:
  /// **'Reply in chat'**
  String get noShowReplyInChat;

  /// No description provided for @noShowAgainstSenderTitle.
  ///
  /// In en, this message translates to:
  /// **'The traveler says you did not come'**
  String get noShowAgainstSenderTitle;

  /// No description provided for @noShowAgainstSenderBody.
  ///
  /// In en, this message translates to:
  /// **'If there is a mix-up, tell them in chat. Wassla staff will look at it. Nothing is cancelled or refunded yet.'**
  String get noShowAgainstSenderBody;

  /// No description provided for @noShowAgainstTravelerTitle.
  ///
  /// In en, this message translates to:
  /// **'The sender says you did not come'**
  String get noShowAgainstTravelerTitle;

  /// No description provided for @noShowAgainstTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'If there is a mix-up, tell them in chat. Wassla staff will look at it. Nothing is cancelled or refunded yet.'**
  String get noShowAgainstTravelerBody;

  /// No description provided for @scheduleDeparture.
  ///
  /// In en, this message translates to:
  /// **'Departure'**
  String get scheduleDeparture;

  /// No description provided for @scheduleArrival.
  ///
  /// In en, this message translates to:
  /// **'Arrival'**
  String get scheduleArrival;

  /// No description provided for @schedulePickup.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get schedulePickup;

  /// No description provided for @scheduleParcelFallback.
  ///
  /// In en, this message translates to:
  /// **'A parcel'**
  String get scheduleParcelFallback;

  /// No description provided for @scheduleReasonDeadline.
  ///
  /// In en, this message translates to:
  /// **'The new arrival is after your deadline.'**
  String get scheduleReasonDeadline;

  /// No description provided for @scheduleReasonShift.
  ///
  /// In en, this message translates to:
  /// **'The arrival moves by more than the allowed margin.'**
  String get scheduleReasonShift;

  /// No description provided for @scheduleReasonPickup.
  ///
  /// In en, this message translates to:
  /// **'The pickup time moves.'**
  String get scheduleReasonPickup;

  /// No description provided for @scheduleWaitingPill.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Waiting for 1 sender} other{Waiting for {count} senders}}'**
  String scheduleWaitingPill(int count);

  /// No description provided for @scheduleWaitingBody.
  ///
  /// In en, this message translates to:
  /// **'Your trip keeps its current times until every sender who must agree has answered.'**
  String get scheduleWaitingBody;

  /// No description provided for @scheduleSendersTitle.
  ///
  /// In en, this message translates to:
  /// **'Senders asked'**
  String get scheduleSendersTitle;

  /// No description provided for @scheduleConsentPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get scheduleConsentPending;

  /// No description provided for @scheduleConsentAccepted.
  ///
  /// In en, this message translates to:
  /// **'Agreed'**
  String get scheduleConsentAccepted;

  /// No description provided for @scheduleConsentDeclined.
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get scheduleConsentDeclined;

  /// No description provided for @scheduleWithdrawAction.
  ///
  /// In en, this message translates to:
  /// **'Withdraw the new times'**
  String get scheduleWithdrawAction;

  /// No description provided for @scheduleWithdrawn.
  ///
  /// In en, this message translates to:
  /// **'The new times were withdrawn.'**
  String get scheduleWithdrawn;

  /// No description provided for @scheduleWithdrawnByYou.
  ///
  /// In en, this message translates to:
  /// **'You withdrew the last new times. Your trip keeps its earlier times.'**
  String get scheduleWithdrawnByYou;

  /// No description provided for @scheduleWithdrawnNoLongerValid.
  ///
  /// In en, this message translates to:
  /// **'The last new times were dropped because the trip had moved on. Your trip keeps its current times.'**
  String get scheduleWithdrawnNoLongerValid;

  /// No description provided for @scheduleChangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Change times'**
  String get scheduleChangeTitle;

  /// No description provided for @scheduleChangeIntro.
  ///
  /// In en, this message translates to:
  /// **'Pick the new times. You will see who is affected before anything is sent.'**
  String get scheduleChangeIntro;

  /// No description provided for @scheduleStopsNote.
  ///
  /// In en, this message translates to:
  /// **'Only times can change on a live trip. To add or remove a stop, cancel the trip and create a new one.'**
  String get scheduleStopsNote;

  /// No description provided for @scheduleReviewAction.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get scheduleReviewAction;

  /// No description provided for @scheduleReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Your new times'**
  String get scheduleReviewTitle;

  /// No description provided for @scheduleEditTimes.
  ///
  /// In en, this message translates to:
  /// **'Change the times'**
  String get scheduleEditTimes;

  /// No description provided for @scheduleSendAction.
  ///
  /// In en, this message translates to:
  /// **'Ask the senders'**
  String get scheduleSendAction;

  /// No description provided for @scheduleApplyAction.
  ///
  /// In en, this message translates to:
  /// **'Save the new times'**
  String get scheduleApplyAction;

  /// No description provided for @scheduleAppliesAtOnceTitle.
  ///
  /// In en, this message translates to:
  /// **'No one has to say yes'**
  String get scheduleAppliesAtOnceTitle;

  /// No description provided for @scheduleAppliesAtOnceBody.
  ///
  /// In en, this message translates to:
  /// **'The new times start when you save them. We tell the senders they affect.'**
  String get scheduleAppliesAtOnceBody;

  /// No description provided for @scheduleWaitsTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The sender must say yes} other{{count} senders must say yes}}'**
  String scheduleWaitsTitle(int count);

  /// No description provided for @scheduleWaitsBody.
  ///
  /// In en, this message translates to:
  /// **'Until then, nothing changes.'**
  String get scheduleWaitsBody;

  /// No description provided for @scheduleNoParcelsAffected.
  ///
  /// In en, this message translates to:
  /// **'No parcel is affected by these times.'**
  String get scheduleNoParcelsAffected;

  /// No description provided for @scheduleMustAgreeTitle.
  ///
  /// In en, this message translates to:
  /// **'Who must say yes'**
  String get scheduleMustAgreeTitle;

  /// No description provided for @scheduleToldTitle.
  ///
  /// In en, this message translates to:
  /// **'Who we will tell'**
  String get scheduleToldTitle;

  /// No description provided for @scheduleReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Tell them why (optional)'**
  String get scheduleReasonLabel;

  /// No description provided for @scheduleReasonHint.
  ///
  /// In en, this message translates to:
  /// **'My flight is delayed.'**
  String get scheduleReasonHint;

  /// No description provided for @scheduleSentToSenders.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Sent. Waiting for 1 sender.} other{Sent. Waiting for {count} senders.}}'**
  String scheduleSentToSenders(int count);

  /// No description provided for @scheduleApplied.
  ///
  /// In en, this message translates to:
  /// **'New times saved. Affected senders have been told.'**
  String get scheduleApplied;

  /// No description provided for @scheduleErrorOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection. Nothing was changed. Try again when you are online.'**
  String get scheduleErrorOffline;

  /// No description provided for @scheduleErrorNotReschedulable.
  ///
  /// In en, this message translates to:
  /// **'Times can only change on a trip that is live and not finished.'**
  String get scheduleErrorNotReschedulable;

  /// No description provided for @scheduleErrorEmpty.
  ///
  /// In en, this message translates to:
  /// **'These are the times already in force. Change at least one.'**
  String get scheduleErrorEmpty;

  /// No description provided for @scheduleErrorPending.
  ///
  /// In en, this message translates to:
  /// **'New times are already waiting for senders. Withdraw them first to send others.'**
  String get scheduleErrorPending;

  /// No description provided for @scheduleErrorLegArrived.
  ///
  /// In en, this message translates to:
  /// **'A leg that has already arrived can’t change.'**
  String get scheduleErrorLegArrived;

  /// No description provided for @scheduleErrorLegDeparted.
  ///
  /// In en, this message translates to:
  /// **'A leg that has already departed keeps its departure. Only its arrival can move.'**
  String get scheduleErrorLegDeparted;

  /// No description provided for @scheduleErrorDepartureInPast.
  ///
  /// In en, this message translates to:
  /// **'A departure can’t be in the past.'**
  String get scheduleErrorDepartureInPast;

  /// No description provided for @scheduleErrorNotWaiting.
  ///
  /// In en, this message translates to:
  /// **'These new times are no longer waiting. The screen has been refreshed.'**
  String get scheduleErrorNotWaiting;

  /// No description provided for @scheduleAnswerTitle.
  ///
  /// In en, this message translates to:
  /// **'New times'**
  String get scheduleAnswerTitle;

  /// No description provided for @scheduleNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'No change to the times'**
  String get scheduleNoneTitle;

  /// No description provided for @scheduleNoneBody.
  ///
  /// In en, this message translates to:
  /// **'The traveler has not changed the times of this delivery.'**
  String get scheduleNoneBody;

  /// No description provided for @scheduleAskedHeadline.
  ///
  /// In en, this message translates to:
  /// **'The traveler changed the times'**
  String get scheduleAskedHeadline;

  /// No description provided for @scheduleYouAcceptedHeadline.
  ///
  /// In en, this message translates to:
  /// **'You agreed to the new times'**
  String get scheduleYouAcceptedHeadline;

  /// No description provided for @scheduleYouDeclinedHeadline.
  ///
  /// In en, this message translates to:
  /// **'You declined the new times'**
  String get scheduleYouDeclinedHeadline;

  /// No description provided for @scheduleAppliedHeadline.
  ///
  /// In en, this message translates to:
  /// **'The new times are in force'**
  String get scheduleAppliedHeadline;

  /// No description provided for @scheduleAppliedBody.
  ///
  /// In en, this message translates to:
  /// **'The traveler’s trip now runs on the times below.'**
  String get scheduleAppliedBody;

  /// No description provided for @scheduleWithdrawnHeadline.
  ///
  /// In en, this message translates to:
  /// **'The new times were withdrawn'**
  String get scheduleWithdrawnHeadline;

  /// No description provided for @scheduleWithdrawnBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing changes for your delivery. The earlier times still stand.'**
  String get scheduleWithdrawnBody;

  /// No description provided for @scheduleInformedHeadline.
  ///
  /// In en, this message translates to:
  /// **'The traveler’s times changed'**
  String get scheduleInformedHeadline;

  /// No description provided for @scheduleInformedBody.
  ///
  /// In en, this message translates to:
  /// **'Your parcel has already been collected, so you are not asked to agree. The arrival you agreed to when you paid still protects you. If something is wrong, you can report a problem or open a dispute.'**
  String get scheduleInformedBody;

  /// No description provided for @scheduleLegsTitle.
  ///
  /// In en, this message translates to:
  /// **'Changed legs'**
  String get scheduleLegsTitle;

  /// No description provided for @scheduleAcceptAction.
  ///
  /// In en, this message translates to:
  /// **'Yes, that’s fine'**
  String get scheduleAcceptAction;

  /// No description provided for @scheduleAcceptInstead.
  ///
  /// In en, this message translates to:
  /// **'Accept the new times instead'**
  String get scheduleAcceptInstead;

  /// No description provided for @scheduleDeclineAction.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get scheduleDeclineAction;

  /// No description provided for @scheduleDeclineInstead.
  ///
  /// In en, this message translates to:
  /// **'Decline instead'**
  String get scheduleDeclineInstead;

  /// No description provided for @scheduleDeclineKeep.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get scheduleDeclineKeep;

  /// No description provided for @scheduleDeclineConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Decline the new times?'**
  String get scheduleDeclineConfirmTitle;

  /// No description provided for @scheduleDeclineConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing is cancelled. You will then be able to cancel this delivery, and because the traveler changed the times, that cancellation is not counted as yours. You can still change your mind until the traveler decides.'**
  String get scheduleDeclineConfirmBody;

  /// No description provided for @scheduleAcceptedSnack.
  ///
  /// In en, this message translates to:
  /// **'You agreed to the new times.'**
  String get scheduleAcceptedSnack;

  /// No description provided for @scheduleDeclinedSnack.
  ///
  /// In en, this message translates to:
  /// **'You declined the new times.'**
  String get scheduleDeclinedSnack;

  /// No description provided for @scheduleIfYouCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'If you cancel now'**
  String get scheduleIfYouCancelTitle;

  /// No description provided for @scheduleCancelCountsAsTraveler.
  ///
  /// In en, this message translates to:
  /// **'Counted as the traveler’s cancellation, because they changed the times.'**
  String get scheduleCancelCountsAsTraveler;

  /// No description provided for @scheduleCancelNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'This delivery can’t be cancelled right now.'**
  String get scheduleCancelNotAvailable;

  /// No description provided for @scheduleInformedActionsTitle.
  ///
  /// In en, this message translates to:
  /// **'If something is wrong'**
  String get scheduleInformedActionsTitle;

  /// No description provided for @scheduleErrorNoAnswerNeeded.
  ///
  /// In en, this message translates to:
  /// **'No answer is needed for this delivery.'**
  String get scheduleErrorNoAnswerNeeded;

  /// No description provided for @scheduleViewAction.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get scheduleViewAction;

  /// No description provided for @scheduleDealAskedBody.
  ///
  /// In en, this message translates to:
  /// **'Check the new times and tell us if they work for you.'**
  String get scheduleDealAskedBody;

  /// No description provided for @scheduleDealDeclinedBody.
  ///
  /// In en, this message translates to:
  /// **'You can cancel this delivery, and it won’t be counted as yours.'**
  String get scheduleDealDeclinedBody;

  /// No description provided for @scheduleDealAcceptedBody.
  ///
  /// In en, this message translates to:
  /// **'You agreed to the new times. We are waiting for the other senders.'**
  String get scheduleDealAcceptedBody;

  /// No description provided for @scheduleDealInformedBody.
  ///
  /// In en, this message translates to:
  /// **'The traveler’s times changed after pickup. See the old and new times.'**
  String get scheduleDealInformedBody;

  /// No description provided for @offerAnswerBy.
  ///
  /// In en, this message translates to:
  /// **'Answer by {when}'**
  String offerAnswerBy(String when);

  /// No description provided for @offerWaitingUntil.
  ///
  /// In en, this message translates to:
  /// **'Waiting for an answer until {when}'**
  String offerWaitingUntil(String when);

  /// No description provided for @offerAnswerWithin.
  ///
  /// In en, this message translates to:
  /// **'Answer within {time}'**
  String offerAnswerWithin(String time);

  /// No description provided for @offerWaitingWithin.
  ///
  /// In en, this message translates to:
  /// **'Waiting for an answer, {time} left'**
  String offerWaitingWithin(String time);

  /// No description provided for @offerMinutesLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{less than a minute} =1{1 minute} other{{count} minutes}}'**
  String offerMinutesLeft(int count);

  /// No description provided for @offerDeadlinePassed.
  ///
  /// In en, this message translates to:
  /// **'The time to answer has passed'**
  String get offerDeadlinePassed;

  /// No description provided for @offerExpiredOn.
  ///
  /// In en, this message translates to:
  /// **'Expired {when}'**
  String offerExpiredOn(String when);

  /// No description provided for @offerExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'This request expired'**
  String get offerExpiredTitle;

  /// No description provided for @offerExpiredBodySender.
  ///
  /// In en, this message translates to:
  /// **'No answer came in time. Nothing extra was charged, and your parcel is still open for other travelers.'**
  String get offerExpiredBodySender;

  /// No description provided for @offerExpiredBodyTraveler.
  ///
  /// In en, this message translates to:
  /// **'No answer came in time. Nothing was reserved or charged. Other parcels may fit your trip.'**
  String get offerExpiredBodyTraveler;

  /// No description provided for @offerExpiredActionSender.
  ///
  /// In en, this message translates to:
  /// **'Find another traveler'**
  String get offerExpiredActionSender;

  /// No description provided for @offerExpiredActionTraveler.
  ///
  /// In en, this message translates to:
  /// **'Browse parcels'**
  String get offerExpiredActionTraveler;

  /// No description provided for @requestFitsTripHint.
  ///
  /// In en, this message translates to:
  /// **'Suggested for your trip {route}'**
  String requestFitsTripHint(String route);

  /// No description provided for @discoveryFocusGoneRequestTitle.
  ///
  /// In en, this message translates to:
  /// **'This parcel is no longer open'**
  String get discoveryFocusGoneRequestTitle;

  /// No description provided for @discoveryFocusGoneRequestBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been taken or withdrawn. Here are the parcels that are open now.'**
  String get discoveryFocusGoneRequestBody;

  /// No description provided for @discoveryFocusGoneTripTitle.
  ///
  /// In en, this message translates to:
  /// **'This trip is no longer listed'**
  String get discoveryFocusGoneTripTitle;

  /// No description provided for @discoveryFocusGoneTripBody.
  ///
  /// In en, this message translates to:
  /// **'Here are the trips that are listed now.'**
  String get discoveryFocusGoneTripBody;

  /// No description provided for @reviewsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get reviewsTitle;

  /// No description provided for @reviewsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 review} other{{count} reviews}}'**
  String reviewsCount(int count);

  /// No description provided for @reviewsRatingA11y.
  ///
  /// In en, this message translates to:
  /// **'Rated {rating} out of 5, {count, plural, =1{1 review} other{{count} reviews}}. Opens the reviews.'**
  String reviewsRatingA11y(String rating, int count);

  /// No description provided for @reviewsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No reviews yet'**
  String get reviewsEmptyTitle;

  /// No description provided for @reviewsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'A review shows here once a delivery has been rated and the review is open to both sides.'**
  String get reviewsEmptyBody;

  /// No description provided for @reviewsOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Reviews are not available'**
  String get reviewsOffTitle;

  /// No description provided for @reviewsOffBody.
  ///
  /// In en, this message translates to:
  /// **'Reviews are switched off for now. Please check back later.'**
  String get reviewsOffBody;

  /// No description provided for @reviewsGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'This is not available any more'**
  String get reviewsGoneTitle;

  /// No description provided for @reviewsGoneBody.
  ///
  /// In en, this message translates to:
  /// **'The person or trip is no longer listed, so its reviews cannot be shown.'**
  String get reviewsGoneBody;

  /// No description provided for @reviewsFromSender.
  ///
  /// In en, this message translates to:
  /// **'From a sender'**
  String get reviewsFromSender;

  /// No description provided for @reviewsFromTraveler.
  ///
  /// In en, this message translates to:
  /// **'From a traveler'**
  String get reviewsFromTraveler;

  /// No description provided for @reviewsCommentRemoved.
  ///
  /// In en, this message translates to:
  /// **'Comment removed by Wassla'**
  String get reviewsCommentRemoved;

  /// No description provided for @reviewsMenuLabel.
  ///
  /// In en, this message translates to:
  /// **'Review options'**
  String get reviewsMenuLabel;

  /// No description provided for @reviewsReportAction.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get reviewsReportAction;

  /// No description provided for @reviewsReportReceived.
  ///
  /// In en, this message translates to:
  /// **'You reported this. We have received it.'**
  String get reviewsReportReceived;

  /// No description provided for @reviewsReportReviewed.
  ///
  /// In en, this message translates to:
  /// **'You reported this. We have reviewed it.'**
  String get reviewsReportReviewed;

  /// No description provided for @reviewReportSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this review'**
  String get reviewReportSheetTitle;

  /// No description provided for @reviewReportSheetIntro.
  ///
  /// In en, this message translates to:
  /// **'Tell us what is wrong. We will look at it, and the person is not told that you reported it.'**
  String get reviewReportSheetIntro;

  /// No description provided for @reviewReasonOffensive.
  ///
  /// In en, this message translates to:
  /// **'Offensive or abusive'**
  String get reviewReasonOffensive;

  /// No description provided for @reviewReasonPersonalInformation.
  ///
  /// In en, this message translates to:
  /// **'Shares personal information'**
  String get reviewReasonPersonalInformation;

  /// No description provided for @reviewReasonUnrelated.
  ///
  /// In en, this message translates to:
  /// **'Not about the delivery'**
  String get reviewReasonUnrelated;

  /// No description provided for @reviewReasonUntrue.
  ///
  /// In en, this message translates to:
  /// **'Not true'**
  String get reviewReasonUntrue;

  /// No description provided for @reviewReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get reviewReasonOther;

  /// No description provided for @reviewReportNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get reviewReportNoteLabel;

  /// No description provided for @reviewReportNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Anything that helps us understand'**
  String get reviewReportNoteHint;

  /// No description provided for @reviewReportSend.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get reviewReportSend;

  /// No description provided for @reviewReportThanks.
  ///
  /// In en, this message translates to:
  /// **'Thanks, we will review it'**
  String get reviewReportThanks;

  /// No description provided for @reviewReportOwn.
  ///
  /// In en, this message translates to:
  /// **'You cannot report your own review.'**
  String get reviewReportOwn;

  /// No description provided for @reviewReportRemoved.
  ///
  /// In en, this message translates to:
  /// **'Wassla has already removed this review.'**
  String get reviewReportRemoved;

  /// No description provided for @reviewReportGone.
  ///
  /// In en, this message translates to:
  /// **'This review is not available any more.'**
  String get reviewReportGone;

  /// No description provided for @ratingRemovedByWassla.
  ///
  /// In en, this message translates to:
  /// **'Removed by Wassla, not counted'**
  String get ratingRemovedByWassla;

  /// No description provided for @ratingCommentHiddenByWassla.
  ///
  /// In en, this message translates to:
  /// **'Wassla hid the comment from others. The score still counts.'**
  String get ratingCommentHiddenByWassla;

  /// No description provided for @supportEmailSubject.
  ///
  /// In en, this message translates to:
  /// **'Help with Wassla'**
  String get supportEmailSubject;

  /// No description provided for @supportEmailFailed.
  ///
  /// In en, this message translates to:
  /// **'No email app opened. Write to {email}.'**
  String supportEmailFailed(String email);

  /// No description provided for @authVerifyResent.
  ///
  /// In en, this message translates to:
  /// **'We sent a new code. Use the code in the newest email.'**
  String get authVerifyResent;

  /// No description provided for @authVerifyResend.
  ///
  /// In en, this message translates to:
  /// **'Send the code again'**
  String get authVerifyResend;

  /// No description provided for @profileVerifyEmail.
  ///
  /// In en, this message translates to:
  /// **'Verify email'**
  String get profileVerifyEmail;

  /// No description provided for @accountGateEmail.
  ///
  /// In en, this message translates to:
  /// **'Continue with email'**
  String get accountGateEmail;

  /// No description provided for @accountGateHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get accountGateHaveAccount;

  /// No description provided for @accountReasonPostRequestTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto send your parcel.'**
  String get accountReasonPostRequestTitle;

  /// No description provided for @accountReasonPostRequestBody.
  ///
  /// In en, this message translates to:
  /// **'Travelers see who is sending. Your payment is held, and the traveler is paid 48 hours after delivery.'**
  String get accountReasonPostRequestBody;

  /// No description provided for @accountReasonPostTripTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto post your trip.'**
  String get accountReasonPostTripTitle;

  /// No description provided for @accountReasonPostTripBody.
  ///
  /// In en, this message translates to:
  /// **'Senders choose travelers they can trust: your account holds your ID check and your reviews.'**
  String get accountReasonPostTripBody;

  /// No description provided for @accountReasonCarryTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto carry this parcel.'**
  String get accountReasonCarryTitle;

  /// No description provided for @accountReasonCarryBody.
  ///
  /// In en, this message translates to:
  /// **'The sender sees who offers to carry it. You are paid into your account 48 hours after delivery.'**
  String get accountReasonCarryBody;

  /// No description provided for @accountReasonAlertTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto get route alerts.'**
  String get accountReasonAlertTitle;

  /// No description provided for @accountReasonAlertBody.
  ///
  /// In en, this message translates to:
  /// **'We tell you when a trip or a parcel matches this route.'**
  String get accountReasonAlertBody;

  /// No description provided for @accountReasonReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto report this.'**
  String get accountReasonReportTitle;

  /// No description provided for @accountReasonReportBody.
  ///
  /// In en, this message translates to:
  /// **'Reports come from members, so we can look into them with you.'**
  String get accountReasonReportBody;

  /// No description provided for @accountReasonDeliveriesTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto follow deliveries.'**
  String get accountReasonDeliveriesTitle;

  /// No description provided for @accountReasonDeliveriesBody.
  ///
  /// In en, this message translates to:
  /// **'The parcels you send and the ones you carry all appear in one place.'**
  String get accountReasonDeliveriesBody;

  /// No description provided for @accountReasonChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto chat.'**
  String get accountReasonChatTitle;

  /// No description provided for @accountReasonChatBody.
  ///
  /// In en, this message translates to:
  /// **'Chat opens between a sender and a traveler once a delivery is paid for.'**
  String get accountReasonChatBody;

  /// No description provided for @accountReasonNotificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto get notifications.'**
  String get accountReasonNotificationsTitle;

  /// No description provided for @accountReasonNotificationsBody.
  ///
  /// In en, this message translates to:
  /// **'Offers, messages and delivery updates reach you here.'**
  String get accountReasonNotificationsBody;

  /// No description provided for @accountReasonGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your account\nto get started.'**
  String get accountReasonGenericTitle;

  /// No description provided for @accountReasonGenericBody.
  ///
  /// In en, this message translates to:
  /// **'Send a parcel, or carry one on a trip you are already making.'**
  String get accountReasonGenericBody;

  /// No description provided for @guestSignedOutNotice.
  ///
  /// In en, this message translates to:
  /// **'You were signed out. Sign in again.'**
  String get guestSignedOutNotice;

  /// No description provided for @guestNoticeDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get guestNoticeDismiss;

  /// No description provided for @guestHowItWorks.
  ///
  /// In en, this message translates to:
  /// **'How Wassla works'**
  String get guestHowItWorks;

  /// No description provided for @guestAccountAction.
  ///
  /// In en, this message translates to:
  /// **'Sign in or create an account'**
  String get guestAccountAction;

  /// No description provided for @guestChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Your conversations appear here'**
  String get guestChatTitle;

  /// No description provided for @guestChatBody.
  ///
  /// In en, this message translates to:
  /// **'Chat opens between a sender and a traveler once a delivery is paid for.'**
  String get guestChatBody;

  /// No description provided for @guestProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'You are looking around as a guest'**
  String get guestProfileTitle;

  /// No description provided for @guestProfileBody.
  ///
  /// In en, this message translates to:
  /// **'Create an account to send a parcel or to carry one. It takes two minutes.'**
  String get guestProfileBody;

  /// No description provided for @socialContinueWithApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get socialContinueWithApple;

  /// No description provided for @socialContinueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get socialContinueWithGoogle;

  /// No description provided for @socialOr.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get socialOr;

  /// No description provided for @socialGoogleFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t sign you in with Google. Try again.'**
  String get socialGoogleFailed;

  /// Second line under a failed Google sign-in: the provider's own words, untranslated.
  ///
  /// In en, this message translates to:
  /// **'Google’s reason: {reason}'**
  String socialProviderReason(String reason);

  /// No description provided for @socialAppleFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t sign you in with Apple. Try again.'**
  String get socialAppleFailed;

  /// No description provided for @socialGoogleUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google is not available right now.'**
  String get socialGoogleUnavailable;

  /// No description provided for @socialAppleUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Apple is not available right now.'**
  String get socialAppleUnavailable;

  /// No description provided for @socialAccountDisabled.
  ///
  /// In en, this message translates to:
  /// **'This account is disabled. Contact support if you think this is a mistake.'**
  String get socialAccountDisabled;

  /// No description provided for @accountNameTitle.
  ///
  /// In en, this message translates to:
  /// **'What should we call you?'**
  String get accountNameTitle;

  /// No description provided for @accountNameBody.
  ///
  /// In en, this message translates to:
  /// **'Your account has no name yet. The people you send or carry with see it on your offers and deliveries.'**
  String get accountNameBody;

  /// No description provided for @accountNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get accountNameLabel;

  /// No description provided for @chatSafetySubtitle.
  ///
  /// In en, this message translates to:
  /// **'To report a message, press and hold it.'**
  String get chatSafetySubtitle;

  /// No description provided for @chatBlockAction.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get chatBlockAction;

  /// No description provided for @chatBlockActionDetail.
  ///
  /// In en, this message translates to:
  /// **'Stop messages and new deliveries between you.'**
  String get chatBlockActionDetail;

  /// No description provided for @chatUnblockAction.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get chatUnblockAction;

  /// No description provided for @chatUnblockActionDetail.
  ///
  /// In en, this message translates to:
  /// **'You can message each other again.'**
  String get chatUnblockActionDetail;

  /// No description provided for @chatBlockConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Block this member?'**
  String get chatBlockConfirmTitle;

  /// No description provided for @chatBlockConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Neither of you will be able to send messages here, and neither of you can start a new delivery with the other. A delivery that is already paid goes on as agreed. You can unblock them from Profile at any time.'**
  String get chatBlockConfirmBody;

  /// No description provided for @chatBlockDone.
  ///
  /// In en, this message translates to:
  /// **'You blocked this member.'**
  String get chatBlockDone;

  /// No description provided for @chatUnblockDone.
  ///
  /// In en, this message translates to:
  /// **'You unblocked this member.'**
  String get chatUnblockDone;

  /// No description provided for @chatBlockedByMeTitle.
  ///
  /// In en, this message translates to:
  /// **'You blocked this member'**
  String get chatBlockedByMeTitle;

  /// No description provided for @chatBlockedByMeBody.
  ///
  /// In en, this message translates to:
  /// **'Neither of you can send messages here. A delivery that is already paid goes on as agreed.'**
  String get chatBlockedByMeBody;

  /// No description provided for @chatBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Messaging is off'**
  String get chatBlockedTitle;

  /// No description provided for @chatBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'You can no longer send messages in this conversation. A delivery that is already paid goes on as agreed.'**
  String get chatBlockedBody;

  /// No description provided for @chatBlockedPill.
  ///
  /// In en, this message translates to:
  /// **'Blocked'**
  String get chatBlockedPill;

  /// No description provided for @chatReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this message'**
  String get chatReportTitle;

  /// No description provided for @chatReportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Wassla’s team reviews every report within a day. The sender is not told who reported it.'**
  String get chatReportSubtitle;

  /// No description provided for @chatReportReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'What’s wrong with it?'**
  String get chatReportReasonLabel;

  /// No description provided for @chatReportReasonSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam or advertising'**
  String get chatReportReasonSpam;

  /// No description provided for @chatReportReasonHarassment.
  ///
  /// In en, this message translates to:
  /// **'Harassment or threats'**
  String get chatReportReasonHarassment;

  /// No description provided for @chatReportReasonScam.
  ///
  /// In en, this message translates to:
  /// **'A scam, or a request to pay outside Wassla'**
  String get chatReportReasonScam;

  /// No description provided for @chatReportReasonInappropriate.
  ///
  /// In en, this message translates to:
  /// **'Offensive or inappropriate'**
  String get chatReportReasonInappropriate;

  /// No description provided for @chatReportReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get chatReportReasonOther;

  /// No description provided for @chatReportChooseReason.
  ///
  /// In en, this message translates to:
  /// **'Choose a reason.'**
  String get chatReportChooseReason;

  /// No description provided for @chatReportNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Anything to add? (optional)'**
  String get chatReportNoteLabel;

  /// No description provided for @chatReportAlsoBlock.
  ///
  /// In en, this message translates to:
  /// **'Also block this member'**
  String get chatReportAlsoBlock;

  /// No description provided for @chatReportAlsoBlockDetail.
  ///
  /// In en, this message translates to:
  /// **'Neither of you can send messages here any more.'**
  String get chatReportAlsoBlockDetail;

  /// No description provided for @chatReportSend.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get chatReportSend;

  /// No description provided for @chatReportSent.
  ///
  /// In en, this message translates to:
  /// **'Thanks. Wassla’s team will review it.'**
  String get chatReportSent;

  /// No description provided for @listingSafetyMenu.
  ///
  /// In en, this message translates to:
  /// **'Report or block'**
  String get listingSafetyMenu;

  /// No description provided for @listingReportProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this profile'**
  String get listingReportProfileTitle;

  /// No description provided for @listingReportTripTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this trip'**
  String get listingReportTripTitle;

  /// No description provided for @listingReportRequestTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this request'**
  String get listingReportRequestTitle;

  /// No description provided for @listingReportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Wassla’s team reviews every report within a day. The person is not told who reported them.'**
  String get listingReportSubtitle;

  /// No description provided for @listingReportReasonProhibited.
  ///
  /// In en, this message translates to:
  /// **'Prohibited or dangerous item'**
  String get listingReportReasonProhibited;

  /// No description provided for @listingReportReasonFake.
  ///
  /// In en, this message translates to:
  /// **'Fake or misleading'**
  String get listingReportReasonFake;

  /// No description provided for @listingReportAlsoBlockDetail.
  ///
  /// In en, this message translates to:
  /// **'You won’t see each other’s trips, requests or profile, and you can’t start a new delivery together.'**
  String get listingReportAlsoBlockDetail;

  /// No description provided for @listingBlockConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Block {name}?'**
  String listingBlockConfirmTitle(String name);

  /// No description provided for @listingBlockConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'You won’t see each other’s trips, requests or profile, and you can’t start a new delivery together. Deliveries already paid continue. You can unblock in Profile > Blocked people.'**
  String get listingBlockConfirmBody;

  /// No description provided for @listingOwnContent.
  ///
  /// In en, this message translates to:
  /// **'You can’t report or block your own listing.'**
  String get listingOwnContent;

  /// No description provided for @listingGone.
  ///
  /// In en, this message translates to:
  /// **'This listing is no longer available.'**
  String get listingGone;

  /// No description provided for @chatMessageRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed by Wassla'**
  String get chatMessageRemoved;

  /// No description provided for @chatDeletedAccount.
  ///
  /// In en, this message translates to:
  /// **'Deleted account'**
  String get chatDeletedAccount;

  /// No description provided for @partyBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Not possible with this member'**
  String get partyBlockedTitle;

  /// No description provided for @partyBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'One of you blocked the other, so neither of you can start a delivery with the other. You can see the people you block in Profile.'**
  String get partyBlockedBody;

  /// No description provided for @blockedPeopleTitle.
  ///
  /// In en, this message translates to:
  /// **'Blocked people'**
  String get blockedPeopleTitle;

  /// No description provided for @blockedPeopleBody.
  ///
  /// In en, this message translates to:
  /// **'You and these people can’t message each other or start a new delivery together. Unblocking lets you do both again.'**
  String get blockedPeopleBody;

  /// No description provided for @blockedPeopleEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'You haven’t blocked anyone'**
  String get blockedPeopleEmptyTitle;

  /// No description provided for @blockedPeopleEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'When you block someone from a chat, they appear here.'**
  String get blockedPeopleEmptyBody;

  /// No description provided for @blockedPeopleSince.
  ///
  /// In en, this message translates to:
  /// **'Blocked on {date}'**
  String blockedPeopleSince(String date);

  /// No description provided for @profileDeleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get profileDeleteAccount;

  /// No description provided for @deleteAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your account'**
  String get deleteAccountTitle;

  /// No description provided for @deleteAccountSubtitle.
  ///
  /// In en, this message translates to:
  /// **'You can’t get it back.'**
  String get deleteAccountSubtitle;

  /// No description provided for @deleteAccountBlockersTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One thing to finish first} =2{Two things to finish first} other{{count} things to finish first}}'**
  String deleteAccountBlockersTitle(int count);

  /// No description provided for @deleteAccountFinishAfter.
  ///
  /// In en, this message translates to:
  /// **'Confirm now and your account deletes itself after.'**
  String get deleteAccountFinishAfter;

  /// No description provided for @deleteAccountListPair.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String deleteAccountListPair(String first, String second);

  /// No description provided for @deleteAccountListLast.
  ///
  /// In en, this message translates to:
  /// **'{items}, and {last}'**
  String deleteAccountListLast(String items, String last);

  /// No description provided for @deleteAccountBlockerShortDeliveries.
  ///
  /// In en, this message translates to:
  /// **'a delivery'**
  String get deleteAccountBlockerShortDeliveries;

  /// No description provided for @deleteAccountBlockerShortDisputes.
  ///
  /// In en, this message translates to:
  /// **'an open dispute'**
  String get deleteAccountBlockerShortDisputes;

  /// No description provided for @deleteAccountBlockerShortProblems.
  ///
  /// In en, this message translates to:
  /// **'a report being reviewed'**
  String get deleteAccountBlockerShortProblems;

  /// No description provided for @deleteAccountBlockerShortPayouts.
  ///
  /// In en, this message translates to:
  /// **'a payout on its way'**
  String get deleteAccountBlockerShortPayouts;

  /// No description provided for @deleteAccountBlockerShortRefunds.
  ///
  /// In en, this message translates to:
  /// **'a refund on its way'**
  String get deleteAccountBlockerShortRefunds;

  /// No description provided for @deleteAccountBlockerShortPayments.
  ///
  /// In en, this message translates to:
  /// **'a payment being settled or disputed'**
  String get deleteAccountBlockerShortPayments;

  /// No description provided for @deleteAccountBlockerShortRequests.
  ///
  /// In en, this message translates to:
  /// **'an open parcel request'**
  String get deleteAccountBlockerShortRequests;

  /// No description provided for @deleteAccountBlockerShortJourneys.
  ///
  /// In en, this message translates to:
  /// **'an active trip'**
  String get deleteAccountBlockerShortJourneys;

  /// No description provided for @deleteAccountBlockerShortPreservation.
  ///
  /// In en, this message translates to:
  /// **'records we must keep for now'**
  String get deleteAccountBlockerShortPreservation;

  /// No description provided for @deleteAccountBlockerShortOther.
  ///
  /// In en, this message translates to:
  /// **'something still open'**
  String get deleteAccountBlockerShortOther;

  /// No description provided for @deleteAccountRightAwayTitle.
  ///
  /// In en, this message translates to:
  /// **'Right away'**
  String get deleteAccountRightAwayTitle;

  /// No description provided for @deleteAccountRightAwayBody.
  ///
  /// In en, this message translates to:
  /// **'Your profile disappears, you can’t sign in again, and nothing new can be started. Parcels nobody took are cancelled, and paid ones are refunded in full. Trips without a delivery are cancelled. Deliveries under way must finish first.'**
  String get deleteAccountRightAwayBody;

  /// No description provided for @deleteAccountEraseTitle.
  ///
  /// In en, this message translates to:
  /// **'We erase'**
  String get deleteAccountEraseTitle;

  /// No description provided for @deleteAccountEraseBody.
  ///
  /// In en, this message translates to:
  /// **'Your name, email, phone number, sign-in methods, notifications, alerts and public profile.'**
  String get deleteAccountEraseBody;

  /// No description provided for @deleteAccountKeepTitle.
  ///
  /// In en, this message translates to:
  /// **'We must keep'**
  String get deleteAccountKeepTitle;

  /// No description provided for @deleteAccountKeepBody.
  ///
  /// In en, this message translates to:
  /// **'Without your contact details: past deliveries, payments, payouts, ID check decisions, reviews, disputes and chat messages. If you ever paid or were paid, your name stays locked with those payment records for ten years.'**
  String get deleteAccountKeepBody;

  /// No description provided for @deleteAccountBeingDeletedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your account is being deleted'**
  String get deleteAccountBeingDeletedTitle;

  /// No description provided for @deleteAccountHomeNoticeBody.
  ///
  /// In en, this message translates to:
  /// **'Your profile is hidden and you can’t start anything new. Your account deletes itself once everything open finishes.'**
  String get deleteAccountHomeNoticeBody;

  /// No description provided for @deleteAccountViewDetails.
  ///
  /// In en, this message translates to:
  /// **'See status'**
  String get deleteAccountViewDetails;

  /// No description provided for @deleteAccountRestrictedBody.
  ///
  /// In en, this message translates to:
  /// **'Your account is being deleted, so you can’t start anything new.'**
  String get deleteAccountRestrictedBody;

  /// No description provided for @deleteAccountConfirmedNotice.
  ///
  /// In en, this message translates to:
  /// **'Started on {date}.\nReference: {reference}'**
  String deleteAccountConfirmedNotice(String reference, String date);

  /// No description provided for @deleteAccountFinishingSoon.
  ///
  /// In en, this message translates to:
  /// **'Everything is finished. Your account will be deleted within an hour.'**
  String get deleteAccountFinishingSoon;

  /// No description provided for @deleteAccountCopyReference.
  ///
  /// In en, this message translates to:
  /// **'Copy reference'**
  String get deleteAccountCopyReference;

  /// No description provided for @deleteAccountReferenceCopied.
  ///
  /// In en, this message translates to:
  /// **'Reference copied'**
  String get deleteAccountReferenceCopied;

  /// No description provided for @deleteAccountBlockerDeliveries.
  ///
  /// In en, this message translates to:
  /// **'A delivery that hasn’t finished'**
  String get deleteAccountBlockerDeliveries;

  /// No description provided for @deleteAccountBlockerDeliveriesStep.
  ///
  /// In en, this message translates to:
  /// **'Finish or cancel it from My parcels or My trips.'**
  String get deleteAccountBlockerDeliveriesStep;

  /// No description provided for @deleteAccountBlockerDisputes.
  ///
  /// In en, this message translates to:
  /// **'A dispute that is still open'**
  String get deleteAccountBlockerDisputes;

  /// No description provided for @deleteAccountBlockerDisputesStep.
  ///
  /// In en, this message translates to:
  /// **'Waiting for our team to close it.'**
  String get deleteAccountBlockerDisputesStep;

  /// No description provided for @deleteAccountBlockerProblems.
  ///
  /// In en, this message translates to:
  /// **'A report our team is reviewing'**
  String get deleteAccountBlockerProblems;

  /// No description provided for @deleteAccountBlockerProblemsStep.
  ///
  /// In en, this message translates to:
  /// **'Waiting for our team to finish reviewing it.'**
  String get deleteAccountBlockerProblemsStep;

  /// No description provided for @deleteAccountBlockerPayouts.
  ///
  /// In en, this message translates to:
  /// **'A payout that hasn’t reached you yet'**
  String get deleteAccountBlockerPayouts;

  /// No description provided for @deleteAccountBlockerPayoutsStep.
  ///
  /// In en, this message translates to:
  /// **'Waiting for it to reach your account.'**
  String get deleteAccountBlockerPayoutsStep;

  /// No description provided for @deleteAccountBlockerRefunds.
  ///
  /// In en, this message translates to:
  /// **'A refund that hasn’t reached you yet'**
  String get deleteAccountBlockerRefunds;

  /// No description provided for @deleteAccountBlockerRefundsStep.
  ///
  /// In en, this message translates to:
  /// **'Waiting for it to go through.'**
  String get deleteAccountBlockerRefundsStep;

  /// No description provided for @deleteAccountBlockerPayments.
  ///
  /// In en, this message translates to:
  /// **'A payment still being processed or disputed'**
  String get deleteAccountBlockerPayments;

  /// No description provided for @deleteAccountBlockerPaymentsStep.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the payment provider to settle it.'**
  String get deleteAccountBlockerPaymentsStep;

  /// No description provided for @deleteAccountBlockerRequests.
  ///
  /// In en, this message translates to:
  /// **'A parcel request that is still open'**
  String get deleteAccountBlockerRequests;

  /// No description provided for @deleteAccountBlockerRequestsStep.
  ///
  /// In en, this message translates to:
  /// **'Cancel it from My parcels.'**
  String get deleteAccountBlockerRequestsStep;

  /// No description provided for @deleteAccountBlockerJourneys.
  ///
  /// In en, this message translates to:
  /// **'A trip that is published or under way'**
  String get deleteAccountBlockerJourneys;

  /// No description provided for @deleteAccountBlockerJourneysStep.
  ///
  /// In en, this message translates to:
  /// **'Cancel or finish it from My trips.'**
  String get deleteAccountBlockerJourneysStep;

  /// No description provided for @deleteAccountBlockerPreservation.
  ///
  /// In en, this message translates to:
  /// **'We must keep your records for now'**
  String get deleteAccountBlockerPreservation;

  /// No description provided for @deleteAccountBlockerPreservationStep.
  ///
  /// In en, this message translates to:
  /// **'Contact support if you have questions.'**
  String get deleteAccountBlockerPreservationStep;

  /// No description provided for @deleteAccountBlockerOther.
  ///
  /// In en, this message translates to:
  /// **'Something still open on your account'**
  String get deleteAccountBlockerOther;

  /// No description provided for @deleteAccountBlockerOtherStep.
  ///
  /// In en, this message translates to:
  /// **'Contact support if you need help.'**
  String get deleteAccountBlockerOtherStep;

  /// No description provided for @deleteAccountCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get deleteAccountCheckAgain;

  /// No description provided for @deleteAccountGoogleNote.
  ///
  /// In en, this message translates to:
  /// **'To confirm deletion, sign in again with the Google account you use for Wassla.'**
  String get deleteAccountGoogleNote;

  /// No description provided for @deleteAccountAppleNote.
  ///
  /// In en, this message translates to:
  /// **'You use Sign in with Apple. Apple asks you to confirm, then Wassla stops using your Apple ID.'**
  String get deleteAccountAppleNote;

  /// No description provided for @deleteAccountAppleElsewhereTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete it from an iPhone'**
  String get deleteAccountAppleElsewhereTitle;

  /// No description provided for @deleteAccountAppleElsewhereBody.
  ///
  /// In en, this message translates to:
  /// **'Your account uses Sign in with Apple, and only Apple can confirm its deletion. Open Wassla on an iPhone or iPad to delete it, or write to support.'**
  String get deleteAccountAppleElsewhereBody;

  /// No description provided for @deleteAccountPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Your password'**
  String get deleteAccountPasswordLabel;

  /// No description provided for @deleteAccountPasswordMissing.
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get deleteAccountPasswordMissing;

  /// No description provided for @deleteAccountPasswordIncorrect.
  ///
  /// In en, this message translates to:
  /// **'That password isn’t right.'**
  String get deleteAccountPasswordIncorrect;

  /// No description provided for @deleteAccountAction.
  ///
  /// In en, this message translates to:
  /// **'Delete my account'**
  String get deleteAccountAction;

  /// No description provided for @deleteAccountConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get deleteAccountConfirmTitle;

  /// No description provided for @deleteAccountConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This can’t be undone. You will be signed out on every device.'**
  String get deleteAccountConfirmBody;

  /// No description provided for @deleteAccountConfirmOpenBody.
  ///
  /// In en, this message translates to:
  /// **'This can’t be undone. Your access is limited now, and your account will be deleted when everything open finishes.'**
  String get deleteAccountConfirmOpenBody;

  /// No description provided for @deleteAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteAccountConfirm;

  /// No description provided for @deleteAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Something changed on your account. Check the list again.'**
  String get deleteAccountChanged;

  /// No description provided for @deleteAccountAppleRefused.
  ///
  /// In en, this message translates to:
  /// **'Apple didn’t confirm. Nothing was deleted. Try again.'**
  String get deleteAccountAppleRefused;

  /// No description provided for @deleteAccountAppleUnavailable.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t reach Apple. Nothing was deleted. Try again in a few minutes.'**
  String get deleteAccountAppleUnavailable;

  /// No description provided for @deleteAccountStaff.
  ///
  /// In en, this message translates to:
  /// **'A staff account is closed by a Super Admin, not from the app.'**
  String get deleteAccountStaff;

  /// No description provided for @deleteAccountDone.
  ///
  /// In en, this message translates to:
  /// **'Your account is deleted.'**
  String get deleteAccountDone;

  /// No description provided for @payoutHistoryLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more payouts'**
  String get payoutHistoryLoadMore;

  /// No description provided for @payoutSetupUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Payout setup is currently unavailable.'**
  String get payoutSetupUnavailable;

  /// No description provided for @payoutSetupTravelerRequired.
  ///
  /// In en, this message translates to:
  /// **'Payout setup is available to travelers. Enable the traveler role in your profile to continue.'**
  String get payoutSetupTravelerRequired;

  /// No description provided for @payoutSetupEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Confirm your email address to set up payouts.'**
  String get payoutSetupEmailRequired;

  /// No description provided for @payoutSetupVerifyEmail.
  ///
  /// In en, this message translates to:
  /// **'Confirm email'**
  String get payoutSetupVerifyEmail;

  /// No description provided for @payoutEurConnectOff.
  ///
  /// In en, this message translates to:
  /// **'Stripe setup is currently unavailable.'**
  String get payoutEurConnectOff;

  /// No description provided for @payoutEurNoCountries.
  ///
  /// In en, this message translates to:
  /// **'Stripe setup is unavailable because no account country is open.'**
  String get payoutEurNoCountries;

  /// No description provided for @payoutEurCountryMismatch.
  ///
  /// In en, this message translates to:
  /// **'Your Stripe account is registered in a different country.'**
  String get payoutEurCountryMismatch;

  /// No description provided for @payoutEurSetupInProgress.
  ///
  /// In en, this message translates to:
  /// **'Your Stripe account setup has started. Continue with Stripe to finish it.'**
  String get payoutEurSetupInProgress;

  /// No description provided for @payoutDzdChoiceOff.
  ///
  /// In en, this message translates to:
  /// **'DZD is currently unavailable as a new payment choice.'**
  String get payoutDzdChoiceOff;

  /// No description provided for @payoutDzdEvidenceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Cheque upload is currently unavailable. Currency preferences are managed separately.'**
  String get payoutDzdEvidenceUnavailable;

  /// No description provided for @payoutPreferenceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This choice is currently unavailable.'**
  String get payoutPreferenceUnavailable;

  /// No description provided for @payoutEurChooseBeforeSetup.
  ///
  /// In en, this message translates to:
  /// **'To start Stripe setup, first choose a payout preference that includes EUR.'**
  String get payoutEurChooseBeforeSetup;

  /// No description provided for @payoutDzdConsentAction.
  ///
  /// In en, this message translates to:
  /// **'Accept DZD for future payments'**
  String get payoutDzdConsentAction;

  /// No description provided for @payoutDzdConsentBody.
  ///
  /// In en, this message translates to:
  /// **'You can accept DZD for future payments separately from your cheque review.'**
  String get payoutDzdConsentBody;

  /// No description provided for @payoutDzdConsentKeepEur.
  ///
  /// In en, this message translates to:
  /// **'Your EUR choice will also apply to future payments.'**
  String get payoutDzdConsentKeepEur;

  /// No description provided for @payoutRevisionChanged.
  ///
  /// In en, this message translates to:
  /// **'Your payout settings changed. Review them before trying again.'**
  String get payoutRevisionChanged;

  /// No description provided for @payoutDzdRevisionChanged.
  ///
  /// In en, this message translates to:
  /// **'Your saved DZD information changed. Review this form before submitting it again.'**
  String get payoutDzdRevisionChanged;

  /// No description provided for @payoutDzdReviewApproved.
  ///
  /// In en, this message translates to:
  /// **'Cheque approved'**
  String get payoutDzdReviewApproved;

  /// No description provided for @payoutDestinationUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get payoutDestinationUnderReview;

  /// No description provided for @payoutDestinationQuestion.
  ///
  /// In en, this message translates to:
  /// **'Your payout account changed. Send this payout to {account}?'**
  String payoutDestinationQuestion(String account);

  /// No description provided for @payoutDestinationReview.
  ///
  /// In en, this message translates to:
  /// **'You confirmed {account}. Our finance team will review the change.'**
  String payoutDestinationReview(String account);

  /// No description provided for @payoutDetailSetupScope.
  ///
  /// In en, this message translates to:
  /// **'Any saved destination for this payout stays in place. Check its status here after setup.'**
  String get payoutDetailSetupScope;

  /// No description provided for @paymentPayoutPreferenceRequired.
  ///
  /// In en, this message translates to:
  /// **'Payment can begin once the traveler chooses a payout currency.'**
  String get paymentPayoutPreferenceRequired;

  /// No description provided for @paymentPayoutProfilesDisabled.
  ///
  /// In en, this message translates to:
  /// **'Payments for this delivery are paused while payout setup is unavailable.'**
  String get paymentPayoutProfilesDisabled;

  /// No description provided for @paymentCurrencyNotAccepted.
  ///
  /// In en, this message translates to:
  /// **'The available payment currencies don’t match the traveler’s payout choice.'**
  String get paymentCurrencyNotAccepted;

  /// No description provided for @paymentFundingRouteUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No payment method can be used for this delivery right now.'**
  String get paymentFundingRouteUnavailable;

  /// No description provided for @guestShareUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This payment link cannot be shared right now.'**
  String get guestShareUnavailable;

  /// No description provided for @guestManagePaymentLink.
  ///
  /// In en, this message translates to:
  /// **'Manage payment link'**
  String get guestManagePaymentLink;

  /// No description provided for @guestPaymentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No payment methods are available for this link right now.'**
  String get guestPaymentUnavailable;

  /// updateParcelTitle
  ///
  /// In en, this message translates to:
  /// **'Update your parcel for this trip'**
  String get updateParcelTitle;

  /// No description provided for @updateParcelDeliveryTo.
  ///
  /// In en, this message translates to:
  /// **'Deliver to {city} instead'**
  String updateParcelDeliveryTo(String city);

  /// No description provided for @updateParcelPickupTo.
  ///
  /// In en, this message translates to:
  /// **'Hand over in {city} instead'**
  String updateParcelPickupTo(String city);

  /// updateParcelDates
  ///
  /// In en, this message translates to:
  /// **'Change my parcel\'s dates'**
  String get updateParcelDates;

  /// No description provided for @updateDatesTitle.
  ///
  /// In en, this message translates to:
  /// **'New dates'**
  String get updateDatesTitle;

  /// No description provided for @updateDatesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The price stays the same.'**
  String get updateDatesSubtitle;

  /// No description provided for @updateDatesWindowLabel.
  ///
  /// In en, this message translates to:
  /// **'A traveler can collect it'**
  String get updateDatesWindowLabel;

  /// No description provided for @updateDatesFromValue.
  ///
  /// In en, this message translates to:
  /// **'From {when}'**
  String updateDatesFromValue(String when);

  /// No description provided for @updateDatesUntilValue.
  ///
  /// In en, this message translates to:
  /// **'Until {when}'**
  String updateDatesUntilValue(String when);

  /// No description provided for @updateDatesFromEmpty.
  ///
  /// In en, this message translates to:
  /// **'Choose start date'**
  String get updateDatesFromEmpty;

  /// No description provided for @updateDatesUntilEmpty.
  ///
  /// In en, this message translates to:
  /// **'Choose end date'**
  String get updateDatesUntilEmpty;

  /// No description provided for @updateDatesArriveLabel.
  ///
  /// In en, this message translates to:
  /// **'It must arrive'**
  String get updateDatesArriveLabel;

  /// No description provided for @updateDatesByValue.
  ///
  /// In en, this message translates to:
  /// **'By {when}'**
  String updateDatesByValue(String when);

  /// No description provided for @updateDatesSave.
  ///
  /// In en, this message translates to:
  /// **'Save the new dates'**
  String get updateDatesSave;

  /// updateParcelToFit
  ///
  /// In en, this message translates to:
  /// **'Update my parcel to fit'**
  String get updateParcelToFit;

  /// updateParcelOffersNote
  ///
  /// In en, this message translates to:
  /// **'Any offer you already sent for this parcel is withdrawn.'**
  String get updateParcelOffersNote;

  /// updateParcelPriceStays
  ///
  /// In en, this message translates to:
  /// **'Your price stays the same. No extra charge.'**
  String get updateParcelPriceStays;

  /// No description provided for @updateParcelHandOver.
  ///
  /// In en, this message translates to:
  /// **'You hand the parcel over in {pickupCity}, and your recipient collects it in {deliveryCity}.'**
  String updateParcelHandOver(String pickupCity, String deliveryCity);

  /// updateParcelConfirm
  ///
  /// In en, this message translates to:
  /// **'Update parcel'**
  String get updateParcelConfirm;

  /// updateParcelDone
  ///
  /// In en, this message translates to:
  /// **'Parcel updated.'**
  String get updateParcelDone;

  /// updateParcelNotAllowed
  ///
  /// In en, this message translates to:
  /// **'This parcel can\'t be changed any more.'**
  String get updateParcelNotAllowed;

  /// updateParcelStale
  ///
  /// In en, this message translates to:
  /// **'These changes are no longer possible. Refresh the list and try again.'**
  String get updateParcelStale;

  /// Under a journey time when the phone reads another clock.
  ///
  /// In en, this message translates to:
  /// **'Local time in {city}'**
  String journeyLocalTime(String city);

  /// Label of the transfer chip row.
  ///
  /// In en, this message translates to:
  /// **'Leaves after arriving'**
  String get routeLeavesAfterArriving;

  /// Transfer chip meaning no wait at all.
  ///
  /// In en, this message translates to:
  /// **'On arrival'**
  String get routeTransferOnArrival;

  /// Label of the duration chip row.
  ///
  /// In en, this message translates to:
  /// **'Journey time'**
  String get routeJourneyTime;

  /// Moves this leg and any later overlapping one after the arrival.
  ///
  /// In en, this message translates to:
  /// **'Recalculate from the arrival'**
  String get routeRecalculateAction;

  /// routeRecalculateDone
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Times updated on one leg} other{Times updated on {count} legs}}'**
  String routeRecalculateDone(int count);

  /// Adds a stop past the current destination.
  ///
  /// In en, this message translates to:
  /// **'Continue the trip'**
  String get routeContinueTrip;

  /// How long the traveller waits at an intermediate stop.
  ///
  /// In en, this message translates to:
  /// **'Time here: {duration}'**
  String routeTimeHere(String duration);

  /// Opens a custom hours-and-minutes picker.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get routeOther;

  /// routeHoursLabel
  ///
  /// In en, this message translates to:
  /// **'Hours'**
  String get routeHoursLabel;

  /// routeMinutesLabel
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get routeMinutesLabel;

  /// tripDetailsTitle
  ///
  /// In en, this message translates to:
  /// **'Trip details'**
  String get tripDetailsTitle;

  /// itineraryDepartureAt
  ///
  /// In en, this message translates to:
  /// **'Departure at {time}'**
  String itineraryDepartureAt(String time);

  /// itineraryArrivalAt
  ///
  /// In en, this message translates to:
  /// **'Arrival at {time}'**
  String itineraryArrivalAt(String time);

  /// itineraryFinalArrivalAt
  ///
  /// In en, this message translates to:
  /// **'Final arrival at {time}'**
  String itineraryFinalArrivalAt(String time);

  /// itineraryTransferTime
  ///
  /// In en, this message translates to:
  /// **'Transfer time: {duration}'**
  String itineraryTransferTime(String duration);

  /// itineraryLocalTimes
  ///
  /// In en, this message translates to:
  /// **'Times are local to each city'**
  String get itineraryLocalTimes;

  /// itineraryStartsEarlier
  ///
  /// In en, this message translates to:
  /// **'The trip starts earlier'**
  String get itineraryStartsEarlier;

  /// itineraryContinuesAfter
  ///
  /// In en, this message translates to:
  /// **'The trip continues after'**
  String get itineraryContinuesAfter;

  /// itineraryParcelPickup
  ///
  /// In en, this message translates to:
  /// **'Your parcel boards here'**
  String get itineraryParcelPickup;

  /// itineraryParcelDropoff
  ///
  /// In en, this message translates to:
  /// **'Your parcel gets off here'**
  String get itineraryParcelDropoff;

  /// tripYourParcel
  ///
  /// In en, this message translates to:
  /// **'Your parcel'**
  String get tripYourParcel;

  /// No description provided for @postingPaymentTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment needed'**
  String get postingPaymentTitle;

  /// No description provided for @postingPaymentFullPriceNote.
  ///
  /// In en, this message translates to:
  /// **'This is the full price, paid now. It is refunded in full if nobody takes your parcel or if you cancel before a traveler accepts.'**
  String get postingPaymentFullPriceNote;

  /// No description provided for @postingPaymentNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing to pay'**
  String get postingPaymentNoneTitle;

  /// No description provided for @postingPaymentNoneBody.
  ///
  /// In en, this message translates to:
  /// **'There is no payment to make for this request.'**
  String get postingPaymentNoneBody;

  /// Button on an unpaid request to pay and publish it.
  ///
  /// In en, this message translates to:
  /// **'Pay {amount} to post'**
  String postingPaymentPayAction(String amount);

  /// No description provided for @postingPaymentPayActionGeneric.
  ///
  /// In en, this message translates to:
  /// **'Pay to post'**
  String get postingPaymentPayActionGeneric;

  /// No description provided for @requestFixedPriceCaption.
  ///
  /// In en, this message translates to:
  /// **'This is the fixed price you paid when you posted.'**
  String get requestFixedPriceCaption;

  /// No description provided for @requestDeadlinePassedTitle.
  ///
  /// In en, this message translates to:
  /// **'No one took it in time'**
  String get requestDeadlinePassedTitle;

  /// No description provided for @requestDeadlineAutoRefund.
  ///
  /// In en, this message translates to:
  /// **'If you do nothing, we refund you on {date}.'**
  String requestDeadlineAutoRefund(String date);

  /// No description provided for @requestExtendDeadlineAction.
  ///
  /// In en, this message translates to:
  /// **'Keep looking'**
  String get requestExtendDeadlineAction;

  /// No description provided for @requestFullRefundAction.
  ///
  /// In en, this message translates to:
  /// **'Get a full refund'**
  String get requestFullRefundAction;

  /// No description provided for @requestRefundConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Get a full refund?'**
  String get requestRefundConfirmTitle;

  /// Confirmation before cancelling a request after its deadline for a full refund.
  ///
  /// In en, this message translates to:
  /// **'You’ll get {amount} back, including any paid Boost. Card refunds are automatic. Wassla handles dinar refunds.'**
  String requestRefundConfirmBody(String amount);

  /// No description provided for @payResultPaymentCoversTotal.
  ///
  /// In en, this message translates to:
  /// **'You’ve paid the full delivery price. You can pay separately for an optional Boost.'**
  String get payResultPaymentCoversTotal;

  /// No description provided for @payResultPaymentNext.
  ///
  /// In en, this message translates to:
  /// **'Find a traveler going your way and ask them to carry it.'**
  String get payResultPaymentNext;

  /// No description provided for @offerPaymentCurrencyTitle.
  ///
  /// In en, this message translates to:
  /// **'You can\'t be paid in this currency yet'**
  String get offerPaymentCurrencyTitle;

  /// No description provided for @offerPaymentCurrencyTraveler.
  ///
  /// In en, this message translates to:
  /// **'This parcel was paid in a currency you can\'t be paid in yet. You can carry it once you can be paid in that currency: add it in your payout methods.'**
  String get offerPaymentCurrencyTraveler;

  /// No description provided for @offerPaymentCurrencySender.
  ///
  /// In en, this message translates to:
  /// **'This traveler can\'t be paid in the currency you paid in. Choose another traveler.'**
  String get offerPaymentCurrencySender;

  /// No description provided for @offerTravelerHeading.
  ///
  /// In en, this message translates to:
  /// **'{name} asks you to carry this parcel'**
  String offerTravelerHeading(String name);

  /// No description provided for @discoveryAskToCarry.
  ///
  /// In en, this message translates to:
  /// **'Ask {name} to carry it'**
  String discoveryAskToCarry(String name);

  /// No description provided for @situationPaymentNeeded.
  ///
  /// In en, this message translates to:
  /// **'Payment needed'**
  String get situationPaymentNeeded;

  /// No description provided for @situationRecipientNeeded.
  ///
  /// In en, this message translates to:
  /// **'Add who receives the parcel'**
  String get situationRecipientNeeded;

  /// No description provided for @situationWaitingSenderPayment.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the sender’s payment'**
  String get situationWaitingSenderPayment;

  /// No description provided for @situationWaitingRecipient.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the recipient\'s details'**
  String get situationWaitingRecipient;

  /// No description provided for @situationReadyForPickup.
  ///
  /// In en, this message translates to:
  /// **'Ready for pickup'**
  String get situationReadyForPickup;

  /// No description provided for @situationMeetTraveler.
  ///
  /// In en, this message translates to:
  /// **'Meet {name} and hand over your parcel'**
  String situationMeetTraveler(String name);

  /// No description provided for @situationToCollect.
  ///
  /// In en, this message translates to:
  /// **'Ready to collect'**
  String get situationToCollect;

  /// No description provided for @situationCollectFrom.
  ///
  /// In en, this message translates to:
  /// **'Collect {name}\'s parcel'**
  String situationCollectFrom(String name);

  /// No description provided for @situationOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'Collected and on its way'**
  String get situationOnTheWay;

  /// No description provided for @situationHandToRecipient.
  ///
  /// In en, this message translates to:
  /// **'Let the recipient check the parcel, then enter their code'**
  String get situationHandToRecipient;

  /// No description provided for @situationInYourCare.
  ///
  /// In en, this message translates to:
  /// **'In your care'**
  String get situationInYourCare;

  /// No description provided for @situationCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get situationCompleted;

  /// No description provided for @situationDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get situationDelivered;

  /// No description provided for @situationDeliveredPayoutPending.
  ///
  /// In en, this message translates to:
  /// **'Delivered · paid out after the protection period'**
  String get situationDeliveredPayoutPending;

  /// No description provided for @situationProblemReported.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get situationProblemReported;

  /// No description provided for @situationClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get situationClosed;

  /// No description provided for @nextActionPay.
  ///
  /// In en, this message translates to:
  /// **'Pay the balance'**
  String get nextActionPay;

  /// No description provided for @nextActionAddRecipient.
  ///
  /// In en, this message translates to:
  /// **'Add recipient'**
  String get nextActionAddRecipient;

  /// No description provided for @nextActionShowPickupCode.
  ///
  /// In en, this message translates to:
  /// **'Pickup code'**
  String get nextActionShowPickupCode;

  /// No description provided for @nextActionConfirmCollection.
  ///
  /// In en, this message translates to:
  /// **'Confirm collection'**
  String get nextActionConfirmCollection;

  /// No description provided for @nextActionShowDeliveryCode.
  ///
  /// In en, this message translates to:
  /// **'Delivery code'**
  String get nextActionShowDeliveryCode;

  /// No description provided for @nextActionConfirmDelivery.
  ///
  /// In en, this message translates to:
  /// **'Confirm delivery'**
  String get nextActionConfirmDelivery;

  /// No description provided for @nextActionViewIssue.
  ///
  /// In en, this message translates to:
  /// **'View problem'**
  String get nextActionViewIssue;

  /// No description provided for @nextActionRate.
  ///
  /// In en, this message translates to:
  /// **'Leave a review'**
  String get nextActionRate;

  /// No description provided for @parcelFallbackName.
  ///
  /// In en, this message translates to:
  /// **'Parcel'**
  String get parcelFallbackName;

  /// No description provided for @perspectiveSending.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get perspectiveSending;

  /// No description provided for @perspectiveCarrying.
  ///
  /// In en, this message translates to:
  /// **'Carrying'**
  String get perspectiveCarrying;

  /// No description provided for @profileButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileButtonLabel;

  /// No description provided for @homeNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs your attention'**
  String get homeNeedsAttention;

  /// No description provided for @homeViewAllAttention.
  ///
  /// In en, this message translates to:
  /// **'View all ({count})'**
  String homeViewAllAttention(int count);

  /// No description provided for @homeSendParcelHint.
  ///
  /// In en, this message translates to:
  /// **'Find someone to carry it'**
  String get homeSendParcelHint;

  /// No description provided for @homeTravelAction.
  ///
  /// In en, this message translates to:
  /// **'I\'m traveling'**
  String get homeTravelAction;

  /// No description provided for @homeTravelHint.
  ///
  /// In en, this message translates to:
  /// **'Earn on your next trip'**
  String get homeTravelHint;

  /// No description provided for @homePayToPublish.
  ///
  /// In en, this message translates to:
  /// **'Pay to publish'**
  String get homePayToPublish;

  /// No description provided for @homeDeadlinePassedSituation.
  ///
  /// In en, this message translates to:
  /// **'Your parcel passed its deadline'**
  String get homeDeadlinePassedSituation;

  /// No description provided for @homeDeadlinePassedAction.
  ///
  /// In en, this message translates to:
  /// **'Extend or get a refund'**
  String get homeDeadlinePassedAction;

  /// No description provided for @homeCounterparty.
  ///
  /// In en, this message translates to:
  /// **'With {name}'**
  String homeCounterparty(String name);

  /// No description provided for @homeTripParcelsToCollect.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel to collect} other{{count} parcels to collect}}'**
  String homeTripParcelsToCollect(int count);

  /// No description provided for @navParcels.
  ///
  /// In en, this message translates to:
  /// **'My parcels'**
  String get navParcels;

  /// No description provided for @navTrips.
  ///
  /// In en, this message translates to:
  /// **'My trips'**
  String get navTrips;

  /// No description provided for @guestParcelsTitle.
  ///
  /// In en, this message translates to:
  /// **'Your parcels appear here'**
  String get guestParcelsTitle;

  /// No description provided for @guestParcelsBody.
  ///
  /// In en, this message translates to:
  /// **'Sign in to follow the parcels you send.'**
  String get guestParcelsBody;

  /// No description provided for @guestTripsTitle.
  ///
  /// In en, this message translates to:
  /// **'Your trips appear here'**
  String get guestTripsTitle;

  /// No description provided for @guestTripsBody.
  ///
  /// In en, this message translates to:
  /// **'Sign in to post trips and follow the parcels you carry.'**
  String get guestTripsBody;

  /// No description provided for @parcelsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Send your first parcel'**
  String get parcelsEmptyTitle;

  /// No description provided for @parcelsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Post a parcel and find a traveler already going that way.'**
  String get parcelsEmptyBody;

  /// No description provided for @parcelsHistoryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Completed, cancelled and expired parcels stay here.'**
  String get parcelsHistoryEmptyBody;

  /// No description provided for @listHistoryEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No history yet'**
  String get listHistoryEmptyTitle;

  /// No description provided for @tripsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Post your next trip'**
  String get tripsEmptyTitle;

  /// No description provided for @tripsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Tell us where you are going and what you can carry.'**
  String get tripsEmptyBody;

  /// No description provided for @tripsHistoryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Finished trips stay here.'**
  String get tripsHistoryEmptyBody;

  /// No description provided for @parcelStatusDeadlinePassed.
  ///
  /// In en, this message translates to:
  /// **'Deadline passed'**
  String get parcelStatusDeadlinePassed;

  /// No description provided for @parcelStatusWaitingForAnswer.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {name} to answer'**
  String parcelStatusWaitingForAnswer(String name);

  /// No description provided for @parcelActionExtendOrRefund.
  ///
  /// In en, this message translates to:
  /// **'Extend or refund'**
  String get parcelActionExtendOrRefund;

  /// No description provided for @parcelCardTraveler.
  ///
  /// In en, this message translates to:
  /// **'Traveler: {name}'**
  String parcelCardTraveler(String name);

  /// No description provided for @tripCardBooked.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel booked} other{{count} parcels booked}}'**
  String tripCardBooked(int count);

  /// No description provided for @tripCardInCare.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 in your care} other{{count} in your care}}'**
  String tripCardInCare(int count);

  /// No description provided for @tripCardAsksWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 reply waiting} other{{count} replies waiting}}'**
  String tripCardAsksWaiting(int count);

  /// No description provided for @tripNeedsIdentityCheck.
  ///
  /// In en, this message translates to:
  /// **'Identity check needed'**
  String get tripNeedsIdentityCheck;

  /// No description provided for @tripNeedsFlightTicket.
  ///
  /// In en, this message translates to:
  /// **'Flight ticket needed'**
  String get tripNeedsFlightTicket;

  /// No description provided for @tripNeedsFerryTicket.
  ///
  /// In en, this message translates to:
  /// **'Ferry ticket needed'**
  String get tripNeedsFerryTicket;

  /// No description provided for @tripsUnlinkedParcelsTitle.
  ///
  /// In en, this message translates to:
  /// **'Parcels you carry without a trip'**
  String get tripsUnlinkedParcelsTitle;

  /// No description provided for @tripTabOffers.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get tripTabOffers;

  /// No description provided for @tripTabDetails.
  ///
  /// In en, this message translates to:
  /// **'Trip details'**
  String get tripTabDetails;

  /// No description provided for @tripYouWillEarn.
  ///
  /// In en, this message translates to:
  /// **'You\'ll earn'**
  String get tripYouWillEarn;

  /// No description provided for @tripParcelsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No parcels yet} =1{1 parcel} other{{count} parcels}}'**
  String tripParcelsCount(int count);

  /// No description provided for @tripCollectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} collected'**
  String tripCollectedCount(int count);

  /// No description provided for @tripDeliveredCount.
  ///
  /// In en, this message translates to:
  /// **'{count} delivered'**
  String tripDeliveredCount(int count);

  /// No description provided for @tripTellSendersTitle.
  ///
  /// In en, this message translates to:
  /// **'Tell your senders where you are'**
  String get tripTellSendersTitle;

  /// No description provided for @tripLastUpdate.
  ///
  /// In en, this message translates to:
  /// **'Last: {step}, {when}'**
  String tripLastUpdate(String step, String when);

  /// No description provided for @tripChangeTimesTitle.
  ///
  /// In en, this message translates to:
  /// **'Change my times'**
  String get tripChangeTimesTitle;

  /// No description provided for @tripChangeTimesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'We tell the senders it touches'**
  String get tripChangeTimesSubtitle;

  /// No description provided for @tripPauseRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your paid parcels carry on'**
  String get tripPauseRowSubtitle;

  /// No description provided for @tripGroupAwaitingConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Awaiting confirmation'**
  String get tripGroupAwaitingConfirmation;

  /// No description provided for @tripGroupDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get tripGroupDelivered;

  /// No description provided for @tripGroupHeader.
  ///
  /// In en, this message translates to:
  /// **'{label} · {count}'**
  String tripGroupHeader(String label, int count);

  /// No description provided for @tripDeliveriesStopEmpty.
  ///
  /// In en, this message translates to:
  /// **'No deliveries at this stop.'**
  String get tripDeliveriesStopEmpty;

  /// No description provided for @tripStopAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get tripStopAll;

  /// No description provided for @tripDeliveryFrom.
  ///
  /// In en, this message translates to:
  /// **'From {name}'**
  String tripDeliveryFrom(String name);

  /// No description provided for @tripOffersCompatibleTitle.
  ///
  /// In en, this message translates to:
  /// **'Parcels you could carry'**
  String get tripOffersCompatibleTitle;

  /// No description provided for @tripProgressInCare.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No parcels are in your care.} =1{1 parcel is in your care.} other{{count} parcels are in your care.}}'**
  String tripProgressInCare(int count);

  /// No description provided for @journeyStatusPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get journeyStatusPaused;

  /// No description provided for @parcelContextSender.
  ///
  /// In en, this message translates to:
  /// **'Sender: {name}'**
  String parcelContextSender(String name);

  /// No description provided for @dealViewTrip.
  ///
  /// In en, this message translates to:
  /// **'View trip'**
  String get dealViewTrip;

  /// No description provided for @dealDeliveryConfirmationOpensAt.
  ///
  /// In en, this message translates to:
  /// **'Delivery confirmation opens at {time}'**
  String dealDeliveryConfirmationOpensAt(String time);

  /// No description provided for @dealAwaitingTravelerUpdate.
  ///
  /// In en, this message translates to:
  /// **'Awaiting an update from your traveler'**
  String get dealAwaitingTravelerUpdate;

  /// No description provided for @dealExplainPay.
  ///
  /// In en, this message translates to:
  /// **'Pay the remaining balance to confirm this delivery.'**
  String get dealExplainPay;

  /// No description provided for @dealExplainMeetTraveler.
  ///
  /// In en, this message translates to:
  /// **'Show your pickup code only when you hand over the parcel.'**
  String get dealExplainMeetTraveler;

  /// No description provided for @dealExplainInTransit.
  ///
  /// In en, this message translates to:
  /// **'The parcel is with the traveler.'**
  String get dealExplainInTransit;

  /// No description provided for @dealExplainLocked.
  ///
  /// In en, this message translates to:
  /// **'Pickup is confirmed. The delivery code unlocks 30 minutes after pickup.'**
  String get dealExplainLocked;

  /// No description provided for @dealExplainCarrying.
  ///
  /// In en, this message translates to:
  /// **'Keep the parcel with you until the recipient’s code is accepted.'**
  String get dealExplainCarrying;

  /// No description provided for @dealExplainCompleted.
  ///
  /// In en, this message translates to:
  /// **'This delivery is complete.'**
  String get dealExplainCompleted;

  /// No description provided for @dealExplainClosed.
  ///
  /// In en, this message translates to:
  /// **'This delivery is closed.'**
  String get dealExplainClosed;

  /// No description provided for @dealExplainOpenProblem.
  ///
  /// In en, this message translates to:
  /// **'A problem has been reported on this delivery. Follow it below.'**
  String get dealExplainOpenProblem;

  /// No description provided for @dealHavingProblem.
  ///
  /// In en, this message translates to:
  /// **'Something wrong?'**
  String get dealHavingProblem;

  /// No description provided for @recipientSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Recipient'**
  String get recipientSectionTitle;

  /// No description provided for @requestBookedWith.
  ///
  /// In en, this message translates to:
  /// **'Booked with {name}'**
  String requestBookedWith(String name);

  /// No description provided for @requestOpenExplain.
  ///
  /// In en, this message translates to:
  /// **'Your parcel is posted.'**
  String get requestOpenExplain;

  /// No description provided for @requestBookedExplain.
  ///
  /// In en, this message translates to:
  /// **'Your payment is protected. Follow the delivery for pickup, transit and delivery updates.'**
  String get requestBookedExplain;

  /// No description provided for @requestOpenTitle.
  ///
  /// In en, this message translates to:
  /// **'Looking for a traveler'**
  String get requestOpenTitle;

  /// No description provided for @offerSenderTitle.
  ///
  /// In en, this message translates to:
  /// **'Your request'**
  String get offerSenderTitle;

  /// No description provided for @offerWaitingForAnswer.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {name} to answer'**
  String offerWaitingForAnswer(String name);

  /// No description provided for @offerYouEarn.
  ///
  /// In en, this message translates to:
  /// **'You earn'**
  String get offerYouEarn;

  /// No description provided for @offerYouPaid.
  ///
  /// In en, this message translates to:
  /// **'You paid'**
  String get offerYouPaid;

  /// No description provided for @offerAcceptedTitle.
  ///
  /// In en, this message translates to:
  /// **'Booked.'**
  String get offerAcceptedTitle;

  /// No description provided for @offerIdentityTitle.
  ///
  /// In en, this message translates to:
  /// **'Complete your identity check'**
  String get offerIdentityTitle;

  /// No description provided for @offerIdentityTraveler.
  ///
  /// In en, this message translates to:
  /// **'Your identity check is no longer valid, so this request can\'t be accepted. Complete it to continue.'**
  String get offerIdentityTraveler;

  /// No description provided for @offerHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get offerHistoryTitle;

  /// No description provided for @offerHistoryRequestSent.
  ///
  /// In en, this message translates to:
  /// **'Request sent'**
  String get offerHistoryRequestSent;

  /// No description provided for @publishedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your parcel is published'**
  String get publishedTitle;

  /// No description provided for @publishedBody.
  ///
  /// In en, this message translates to:
  /// **'It is now visible to travelers on this route.'**
  String get publishedBody;

  /// No description provided for @publishedViewParcelAction.
  ///
  /// In en, this message translates to:
  /// **'View my parcel'**
  String get publishedViewParcelAction;

  /// No description provided for @paymentSummaryAlreadyPaid.
  ///
  /// In en, this message translates to:
  /// **'Already paid'**
  String get paymentSummaryAlreadyPaid;

  /// No description provided for @paymentExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'This payment expired'**
  String get paymentExpiredTitle;

  /// No description provided for @paymentExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'This payment is no longer open. Nothing was charged.'**
  String get paymentExpiredBody;

  /// No description provided for @paymentRefundPendingBody.
  ///
  /// In en, this message translates to:
  /// **'Your refund is being processed. It will go back to your original payment method.'**
  String get paymentRefundPendingBody;

  /// No description provided for @paymentRefundedBody.
  ///
  /// In en, this message translates to:
  /// **'This payment has been refunded.'**
  String get paymentRefundedBody;

  /// No description provided for @situationWaitingSenderRecipient.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the sender to add the recipient'**
  String get situationWaitingSenderRecipient;

  /// No description provided for @pickupSenderInstruction.
  ///
  /// In en, this message translates to:
  /// **'Only when {name} is holding the parcel.'**
  String pickupSenderInstruction(String name);

  /// No description provided for @pickupTravelerInstruction.
  ///
  /// In en, this message translates to:
  /// **'{name} has it on the phone. Type it here.'**
  String pickupTravelerInstruction(String name);

  /// No description provided for @pickupCollectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Parcel collected'**
  String get pickupCollectedTitle;

  /// No description provided for @pickupCollectedTravelerBody.
  ///
  /// In en, this message translates to:
  /// **'This parcel is now in your care.'**
  String get pickupCollectedTravelerBody;

  /// No description provided for @pickupCollectedDeliveryFrom.
  ///
  /// In en, this message translates to:
  /// **'You can confirm delivery from {time}'**
  String pickupCollectedDeliveryFrom(String time);

  /// No description provided for @pickupCollectedSenderBody.
  ///
  /// In en, this message translates to:
  /// **'Your recipient will get the delivery code by email.'**
  String get pickupCollectedSenderBody;

  /// No description provided for @handoverBackToTripAction.
  ///
  /// In en, this message translates to:
  /// **'Back to my trip'**
  String get handoverBackToTripAction;

  /// No description provided for @handoverViewDeliveryAction.
  ///
  /// In en, this message translates to:
  /// **'View delivery'**
  String get handoverViewDeliveryAction;

  /// No description provided for @deliveryConfirmedBody.
  ///
  /// In en, this message translates to:
  /// **'The parcel is with its recipient.'**
  String get deliveryConfirmedBody;

  /// No description provided for @deliveryPayoutAfterProtection.
  ///
  /// In en, this message translates to:
  /// **'Yours on {when}, after 48 hours of protection, if no problem is reported.'**
  String deliveryPayoutAfterProtection(String when);

  /// No description provided for @deliveryPayoutAfterProtectionPending.
  ///
  /// In en, this message translates to:
  /// **'Yours after 48 hours of protection, if no problem is reported.'**
  String get deliveryPayoutAfterProtectionPending;

  /// No description provided for @chatMenuTitle.
  ///
  /// In en, this message translates to:
  /// **'Conversation options'**
  String get chatMenuTitle;

  /// No description provided for @chatViewDelivery.
  ///
  /// In en, this message translates to:
  /// **'View delivery'**
  String get chatViewDelivery;

  /// No description provided for @chatViewOffer.
  ///
  /// In en, this message translates to:
  /// **'View offer'**
  String get chatViewOffer;

  /// No description provided for @chatViewProfile.
  ///
  /// In en, this message translates to:
  /// **'View profile'**
  String get chatViewProfile;

  /// No description provided for @chatReportPersonTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this person'**
  String get chatReportPersonTitle;

  /// No description provided for @chatGetHelp.
  ///
  /// In en, this message translates to:
  /// **'Get help with this delivery'**
  String get chatGetHelp;

  /// No description provided for @chatNoPublicProfile.
  ///
  /// In en, this message translates to:
  /// **'This person has not shared a public profile.'**
  String get chatNoPublicProfile;

  /// No description provided for @chatReportUnavailable.
  ///
  /// In en, this message translates to:
  /// **'There is no message from this person to report yet.'**
  String get chatReportUnavailable;

  /// No description provided for @notificationActionNeeded.
  ///
  /// In en, this message translates to:
  /// **'Action needed'**
  String get notificationActionNeeded;

  /// No description provided for @profileNoReviewsYet.
  ///
  /// In en, this message translates to:
  /// **'No reviews yet'**
  String get profileNoReviewsYet;

  /// No description provided for @profileRatingsAndReviews.
  ///
  /// In en, this message translates to:
  /// **'My reviews'**
  String get profileRatingsAndReviews;

  /// No description provided for @profileEarnings.
  ///
  /// In en, this message translates to:
  /// **'My earnings'**
  String get profileEarnings;

  /// No description provided for @profilePublicAndRoutes.
  ///
  /// In en, this message translates to:
  /// **'What others see'**
  String get profilePublicAndRoutes;

  /// No description provided for @identityNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Identity not verified'**
  String get identityNotVerified;

  /// No description provided for @usualRoutePair.
  ///
  /// In en, this message translates to:
  /// **'{origin} ↔ {destination}'**
  String usualRoutePair(String origin, String destination);

  /// No description provided for @publicHiddenEffect.
  ///
  /// In en, this message translates to:
  /// **'While your profile is off, people cannot find you in discovery, open your public profile, or follow your routes. Deliveries you are part of are not affected.'**
  String get publicHiddenEffect;

  /// No description provided for @earningsTitle.
  ///
  /// In en, this message translates to:
  /// **'Your money'**
  String get earningsTitle;

  /// No description provided for @earningsExpected.
  ///
  /// In en, this message translates to:
  /// **'For parcels you carry now'**
  String get earningsExpected;

  /// No description provided for @earningsExpectedNote.
  ///
  /// In en, this message translates to:
  /// **'Not earned yet'**
  String get earningsExpectedNote;

  /// No description provided for @ratingScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get ratingScreenTitle;

  /// No description provided for @ratingReviewSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Review submitted'**
  String get ratingReviewSubmitted;

  /// No description provided for @ratingSubmittedBlindBody.
  ///
  /// In en, this message translates to:
  /// **'Thank you. It becomes visible when the other person has reviewed too or the review window closes.'**
  String get ratingSubmittedBlindBody;

  /// No description provided for @findTravelersAskSent.
  ///
  /// In en, this message translates to:
  /// **'Request sent · Waiting for {name} to answer by {deadline}'**
  String findTravelersAskSent(String name, String deadline);

  /// No description provided for @findTravelersAskSentNoDeadline.
  ///
  /// In en, this message translates to:
  /// **'Request sent · Waiting for {name} to answer'**
  String findTravelersAskSentNoDeadline(String name);

  /// No description provided for @tripPublishChecklistTitle.
  ///
  /// In en, this message translates to:
  /// **'Finish your trip'**
  String get tripPublishChecklistTitle;

  /// No description provided for @tripPublishChecklistBody.
  ///
  /// In en, this message translates to:
  /// **'Your trip is saved. Complete these steps, then publish it.'**
  String get tripPublishChecklistBody;

  /// No description provided for @tripAutoPublishTitle.
  ///
  /// In en, this message translates to:
  /// **'Go live automatically'**
  String get tripAutoPublishTitle;

  /// No description provided for @tripAutoPublishOn.
  ///
  /// In en, this message translates to:
  /// **'As soon as every check is approved, senders can see your trip. We\'ll tell you.'**
  String get tripAutoPublishOn;

  /// No description provided for @tripAutoPublishOff.
  ///
  /// In en, this message translates to:
  /// **'You publish it yourself once every check is approved.'**
  String get tripAutoPublishOff;

  /// No description provided for @tripAutoPublishChecklistBody.
  ///
  /// In en, this message translates to:
  /// **'Your trip is saved. Once these steps are approved, it goes live by itself.'**
  String get tripAutoPublishChecklistBody;

  /// No description provided for @tripPublishTripDetails.
  ///
  /// In en, this message translates to:
  /// **'Trip details'**
  String get tripPublishTripDetails;

  /// No description provided for @tripPublishDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get tripPublishDone;

  /// No description provided for @tripPublishIdentityCheck.
  ///
  /// In en, this message translates to:
  /// **'Identity check'**
  String get tripPublishIdentityCheck;

  /// No description provided for @tripPublishTicketAction.
  ///
  /// In en, this message translates to:
  /// **'Open ticket'**
  String get tripPublishTicketAction;

  /// No description provided for @tripPublishedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your trip is published'**
  String get tripPublishedTitle;

  /// No description provided for @tripPublishedBody.
  ///
  /// In en, this message translates to:
  /// **'Senders on this route can now find you and ask you to carry their parcel.'**
  String get tripPublishedBody;

  /// No description provided for @tripPublishedManage.
  ///
  /// In en, this message translates to:
  /// **'Manage my trip'**
  String get tripPublishedManage;

  /// No description provided for @deliveryHelpLost.
  ///
  /// In en, this message translates to:
  /// **'It’s lost'**
  String get deliveryHelpLost;

  /// No description provided for @deliveryHelpLate.
  ///
  /// In en, this message translates to:
  /// **'It’s late'**
  String get deliveryHelpLate;

  /// No description provided for @deliveryHelpDisputeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The money stops while we check'**
  String get deliveryHelpDisputeSubtitle;

  /// No description provided for @deliveryHelpCancelSubtitle.
  ///
  /// In en, this message translates to:
  /// **'See what you get back first'**
  String get deliveryHelpCancelSubtitle;

  /// No description provided for @deliveryHelpReportPersonNamed.
  ///
  /// In en, this message translates to:
  /// **'Report {name}'**
  String deliveryHelpReportPersonNamed(String name);

  /// No description provided for @deliveryHelpReportPersonSubtitle.
  ///
  /// In en, this message translates to:
  /// **'For your safety'**
  String get deliveryHelpReportPersonSubtitle;

  /// No description provided for @deliveryHelpNothing.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to report on this delivery right now.'**
  String get deliveryHelpNothing;

  /// No description provided for @problemReportedTitle.
  ///
  /// In en, this message translates to:
  /// **'Problem reported'**
  String get problemReportedTitle;

  /// No description provided for @problemReportedBody.
  ///
  /// In en, this message translates to:
  /// **'Your report has been received.'**
  String get problemReportedBody;

  /// No description provided for @problemStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get problemStatusLabel;

  /// No description provided for @problemConfirmationNote.
  ///
  /// In en, this message translates to:
  /// **'You can follow this report on the delivery.'**
  String get problemConfirmationNote;

  /// No description provided for @problemBackToDelivery.
  ///
  /// In en, this message translates to:
  /// **'Back to the delivery'**
  String get problemBackToDelivery;

  /// No description provided for @disputeCaseReference.
  ///
  /// In en, this message translates to:
  /// **'Case reference'**
  String get disputeCaseReference;

  /// No description provided for @disputeViewDelivery.
  ///
  /// In en, this message translates to:
  /// **'View delivery'**
  String get disputeViewDelivery;

  /// No description provided for @disputeWhatHappensNext.
  ///
  /// In en, this message translates to:
  /// **'What happens next'**
  String get disputeWhatHappensNext;

  /// No description provided for @disputeNextOpen.
  ///
  /// In en, this message translates to:
  /// **'Wassla has received this dispute. It has not been reviewed yet.'**
  String get disputeNextOpen;

  /// No description provided for @disputeNextAwaitingEvidence.
  ///
  /// In en, this message translates to:
  /// **'Wassla needs more information. Add a note or photo evidence below.'**
  String get disputeNextAwaitingEvidence;

  /// No description provided for @disputeNextUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Wassla is reviewing the information from both sides.'**
  String get disputeNextUnderReview;

  /// No description provided for @disputeNextResolved.
  ///
  /// In en, this message translates to:
  /// **'Wassla has made a decision. See the decision and amounts below.'**
  String get disputeNextResolved;

  /// No description provided for @disputeNextClosed.
  ///
  /// In en, this message translates to:
  /// **'This dispute is closed.'**
  String get disputeNextClosed;

  /// No description provided for @disputeNextUnknown.
  ///
  /// In en, this message translates to:
  /// **'There is no new update yet.'**
  String get disputeNextUnknown;

  /// No description provided for @disputeRequiredActions.
  ///
  /// In en, this message translates to:
  /// **'Required actions'**
  String get disputeRequiredActions;

  /// No description provided for @disputeActionAddEvidence.
  ///
  /// In en, this message translates to:
  /// **'Add the information Wassla asked for below.'**
  String get disputeActionAddEvidence;

  /// No description provided for @disputeNoActionNeeded.
  ///
  /// In en, this message translates to:
  /// **'No action is needed from you right now.'**
  String get disputeNoActionNeeded;

  /// No description provided for @disputeDecidedTitle.
  ///
  /// In en, this message translates to:
  /// **'Decision made'**
  String get disputeDecidedTitle;

  /// No description provided for @disputeDecisionNotReceipt.
  ///
  /// In en, this message translates to:
  /// **'This is Wassla\'s decision. It does not confirm that the money has already reached you; check your payment method for its status.'**
  String get disputeDecisionNotReceipt;

  /// No description provided for @disputeNotAllowedReportHint.
  ///
  /// In en, this message translates to:
  /// **'You can still report a problem to Wassla or contact support.'**
  String get disputeNotAllowedReportHint;

  /// No description provided for @disputeExistingBody.
  ///
  /// In en, this message translates to:
  /// **'You already have a dispute on this delivery.'**
  String get disputeExistingBody;

  /// No description provided for @parcelProducts.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get parcelProducts;

  /// No description provided for @parcelQuantity.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get parcelQuantity;

  /// No description provided for @parcelLineWeight.
  ///
  /// In en, this message translates to:
  /// **'Total weight'**
  String get parcelLineWeight;

  /// No description provided for @parcelLineValue.
  ///
  /// In en, this message translates to:
  /// **'Total value'**
  String get parcelLineValue;

  /// No description provided for @parcelLineTotalsHelp.
  ///
  /// In en, this message translates to:
  /// **'Weight and value cover all units in this line.'**
  String get parcelLineTotalsHelp;

  /// No description provided for @parcelProductDescription.
  ///
  /// In en, this message translates to:
  /// **'Product description (optional)'**
  String get parcelProductDescription;

  /// No description provided for @parcelProductDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Blue cotton shirt'**
  String get parcelProductDescriptionHint;

  /// No description provided for @parcelChooseCategory.
  ///
  /// In en, this message translates to:
  /// **'Choose a category'**
  String get parcelChooseCategory;

  /// No description provided for @parcelChooseSubcategory.
  ///
  /// In en, this message translates to:
  /// **'Choose a type'**
  String get parcelChooseSubcategory;

  /// No description provided for @parcelAddProduct.
  ///
  /// In en, this message translates to:
  /// **'Add another item'**
  String get parcelAddProduct;

  /// No description provided for @parcelRemoveProduct.
  ///
  /// In en, this message translates to:
  /// **'Remove product'**
  String get parcelRemoveProduct;

  /// No description provided for @parcelChangeProduct.
  ///
  /// In en, this message translates to:
  /// **'Change product'**
  String get parcelChangeProduct;

  /// No description provided for @parcelCategoryUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This category is no longer available. Choose another.'**
  String get parcelCategoryUnavailable;

  /// No description provided for @parcelMedicineWarning.
  ///
  /// In en, this message translates to:
  /// **'Medicine: check the original packaging, prescription and destination restrictions.'**
  String get parcelMedicineWarning;

  /// No description provided for @parcelPerfumesWarning.
  ///
  /// In en, this message translates to:
  /// **'Perfumes are flammable liquids. Check the carrier\'s restrictions.'**
  String get parcelPerfumesWarning;

  /// No description provided for @parcelApprovalNotice.
  ///
  /// In en, this message translates to:
  /// **'Wassla reviews this parcel after payment and before it is published. If it is rejected, you get a full refund.'**
  String get parcelApprovalNotice;

  /// No description provided for @parcelApprovalPostPaymentBody.
  ///
  /// In en, this message translates to:
  /// **'Wassla checks this parcel before publishing it. If it is declined, you get a full refund.'**
  String get parcelApprovalPostPaymentBody;

  /// No description provided for @parcelAwaitingApproval.
  ///
  /// In en, this message translates to:
  /// **'Awaiting approval'**
  String get parcelAwaitingApproval;

  /// No description provided for @parcelRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get parcelRejected;

  /// No description provided for @parcelRejectedTitle.
  ///
  /// In en, this message translates to:
  /// **'This parcel was declined'**
  String get parcelRejectedTitle;

  /// No description provided for @parcelRejectedBody.
  ///
  /// In en, this message translates to:
  /// **'Wassla couldn\'t approve it, so it wasn\'t published and travelers can\'t see it.'**
  String get parcelRejectedBody;

  /// No description provided for @parcelRefundPending.
  ///
  /// In en, this message translates to:
  /// **'Refund pending'**
  String get parcelRefundPending;

  /// No description provided for @parcelRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get parcelRefunded;

  /// No description provided for @parcelQuantityRange.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number from 1 to 999'**
  String get parcelQuantityRange;

  /// No description provided for @parcelLineValueRange.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount up to €1,000,000'**
  String get parcelLineValueRange;

  /// No description provided for @parcelTotalWeightExceeded.
  ///
  /// In en, this message translates to:
  /// **'The total weight of all products cannot exceed 100 kg.'**
  String get parcelTotalWeightExceeded;

  /// No description provided for @parcelTotalValueExceeded.
  ///
  /// In en, this message translates to:
  /// **'The total value of all products cannot exceed €1,000,000.'**
  String get parcelTotalValueExceeded;

  /// No description provided for @parcelEnvelopeOnce.
  ///
  /// In en, this message translates to:
  /// **'Only one envelope can be declared per parcel.'**
  String get parcelEnvelopeOnce;

  /// No description provided for @parcelEnvelopeWeight.
  ///
  /// In en, this message translates to:
  /// **'Envelope weight: {weight}'**
  String parcelEnvelopeWeight(String weight);

  /// No description provided for @parcelProofRequired.
  ///
  /// In en, this message translates to:
  /// **'Upload the required proof for this product.'**
  String get parcelProofRequired;

  /// No description provided for @parcelOptionalType.
  ///
  /// In en, this message translates to:
  /// **'Optional: choose a type'**
  String get parcelOptionalType;

  /// No description provided for @parcelProofPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Visible to Wassla reviewers only'**
  String get parcelProofPrivacy;

  /// No description provided for @parcelProofFormatRule.
  ///
  /// In en, this message translates to:
  /// **'JPEG, PNG or PDF, up to 10 MB.'**
  String get parcelProofFormatRule;

  /// No description provided for @parcelProofChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose file'**
  String get parcelProofChooseFile;

  /// No description provided for @parcelProofReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get parcelProofReplace;

  /// No description provided for @parcelProofTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get parcelProofTakePhoto;

  /// No description provided for @parcelProofUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading your proof…'**
  String get parcelProofUploading;

  /// No description provided for @parcelProofReady.
  ///
  /// In en, this message translates to:
  /// **'Proof added'**
  String get parcelProofReady;

  /// No description provided for @parcelProofUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'The proof didn’t upload. Try again.'**
  String get parcelProofUploadFailed;

  /// No description provided for @parcelProofTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That file is over 10 MB. Choose a smaller one.'**
  String get parcelProofTooLarge;

  /// No description provided for @parcelProofTypeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Choose a JPEG or PNG photo, or a plain PDF, then upload it again.'**
  String get parcelProofTypeNotAllowed;

  /// No description provided for @parcelProofOneFile.
  ///
  /// In en, this message translates to:
  /// **'Send one file at a time.'**
  String get parcelProofOneFile;

  /// No description provided for @parcelProofPickFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t open that. Try again.'**
  String get parcelProofPickFailed;

  /// No description provided for @splashTagline.
  ///
  /// In en, this message translates to:
  /// **'Someone is already going there.'**
  String get splashTagline;

  /// No description provided for @benefitsExampleParcel.
  ///
  /// In en, this message translates to:
  /// **'Two T-shirts'**
  String get benefitsExampleParcel;

  /// No description provided for @benefitsExampleFrom.
  ///
  /// In en, this message translates to:
  /// **'Jijel'**
  String get benefitsExampleFrom;

  /// No description provided for @benefitsExampleTo.
  ///
  /// In en, this message translates to:
  /// **'Paris'**
  String get benefitsExampleTo;

  /// On the example trip of How Wassla works.
  ///
  /// In en, this message translates to:
  /// **'Earn {amount}'**
  String benefitsExampleEarn(String amount);

  /// No description provided for @actionSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get actionSkip;

  /// No description provided for @parcelRailPosted.
  ///
  /// In en, this message translates to:
  /// **'Posted'**
  String get parcelRailPosted;

  /// No description provided for @parcelRailTravelerFound.
  ///
  /// In en, this message translates to:
  /// **'Traveler found'**
  String get parcelRailTravelerFound;

  /// No description provided for @parcelRailSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching'**
  String get parcelRailSearching;

  /// No description provided for @parcelRailOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get parcelRailOnTheWay;

  /// No description provided for @parcelRailDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get parcelRailDelivered;

  /// No description provided for @parcelNoTravelerYet.
  ///
  /// In en, this message translates to:
  /// **'No traveler yet'**
  String get parcelNoTravelerYet;

  /// No description provided for @parcelActionFollow.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get parcelActionFollow;

  /// No description provided for @homeQuestion.
  ///
  /// In en, this message translates to:
  /// **'Where is your parcel going?'**
  String get homeQuestion;

  /// No description provided for @homeHowPostTitle.
  ///
  /// In en, this message translates to:
  /// **'Post and pay'**
  String get homeHowPostTitle;

  /// No description provided for @homeHowPostBody.
  ///
  /// In en, this message translates to:
  /// **'Your money is held, not sent to the traveler.'**
  String get homeHowPostBody;

  /// No description provided for @homeHowCarryTitle.
  ///
  /// In en, this message translates to:
  /// **'A verified traveler carries it'**
  String get homeHowCarryTitle;

  /// No description provided for @homeHowCarryBody.
  ///
  /// In en, this message translates to:
  /// **'You see each step of the trip.'**
  String get homeHowCarryBody;

  /// No description provided for @homeHowCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'A code confirms delivery'**
  String get homeHowCodeTitle;

  /// No description provided for @homeHowCodeBody.
  ///
  /// In en, this message translates to:
  /// **'The recipient checks the parcel and gives the code. Then the traveler hands it over and is paid 48 hours later.'**
  String get homeHowCodeBody;

  /// No description provided for @homeParcelOnItsWay.
  ///
  /// In en, this message translates to:
  /// **'Your parcel is on its way'**
  String get homeParcelOnItsWay;

  /// No description provided for @homeParcelNamedOnItsWay.
  ///
  /// In en, this message translates to:
  /// **'{name}, on its way'**
  String homeParcelNamedOnItsWay(String name);

  /// No description provided for @homeTripLeaves.
  ///
  /// In en, this message translates to:
  /// **'{name} leaves at {time}'**
  String homeTripLeaves(String name, String time);

  /// No description provided for @homeTripLeavesOn.
  ///
  /// In en, this message translates to:
  /// **'{name} leaves on {day} at {time}'**
  String homeTripLeavesOn(String name, String day, String time);

  /// No description provided for @homeTripArrives.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{{name} lands about {time}} other{{name} arrives about {time}}}'**
  String homeTripArrives(String mode, String name, String time);

  /// No description provided for @homeTripArrivesOn.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{{name} lands on {day}, about {time}} other{{name} arrives on {day}, about {time}}}'**
  String homeTripArrivesOn(String mode, String name, String day, String time);

  /// No description provided for @homeTripDue.
  ///
  /// In en, this message translates to:
  /// **'Arrival was planned for {time}'**
  String homeTripDue(String time);

  /// No description provided for @homeTripThere.
  ///
  /// In en, this message translates to:
  /// **'{name} is in {city}'**
  String homeTripThere(String name, String city);

  /// No description provided for @homeYouTravel.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{You’re flying to {city}} other{You’re on your way to {city}}}'**
  String homeYouTravel(String mode, String city);

  /// No description provided for @homeYourTrip.
  ///
  /// In en, this message translates to:
  /// **'Your trip to {city}'**
  String homeYourTrip(String city);

  /// No description provided for @homeYouAreIn.
  ///
  /// In en, this message translates to:
  /// **'You’re in {city}'**
  String homeYouAreIn(String city);

  /// No description provided for @homeYouLeave.
  ///
  /// In en, this message translates to:
  /// **'Leaving today at {time}'**
  String homeYouLeave(String time);

  /// No description provided for @homeYouLeaveOn.
  ///
  /// In en, this message translates to:
  /// **'Leaving on {day} at {time}'**
  String homeYouLeaveOn(String day, String time);

  /// No description provided for @homeYouArrive.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Landing about {time}} other{Arriving about {time}}}'**
  String homeYouArrive(String mode, String time);

  /// No description provided for @homeYouArriveOn.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Landing on {day}, about {time}} other{Arriving on {day}, about {time}}}'**
  String homeYouArriveOn(String mode, String day, String time);

  /// No description provided for @homeWhatsNext.
  ///
  /// In en, this message translates to:
  /// **'What’s next'**
  String get homeWhatsNext;

  /// No description provided for @homePressWhenLanded.
  ///
  /// In en, this message translates to:
  /// **'Press when you land'**
  String get homePressWhenLanded;

  /// No description provided for @homePressWhenArrived.
  ///
  /// In en, this message translates to:
  /// **'Press when you arrive'**
  String get homePressWhenArrived;

  /// No description provided for @homePressWhenBoarded.
  ///
  /// In en, this message translates to:
  /// **'Press when you’re on board'**
  String get homePressWhenBoarded;

  /// No description provided for @homePressWhenLeft.
  ///
  /// In en, this message translates to:
  /// **'Press when you leave'**
  String get homePressWhenLeft;

  /// No description provided for @homePressWhenAtPort.
  ///
  /// In en, this message translates to:
  /// **'Press when you’re at the port'**
  String get homePressWhenAtPort;

  /// No description provided for @homeWeTellSenders.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{We tell your sender} other{We tell your {count} senders}}'**
  String homeWeTellSenders(int count);

  /// No description provided for @homeParcelsToGive.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel to give} other{{count} parcels to give}}'**
  String homeParcelsToGive(int count);

  /// No description provided for @homeParcelsToGiveIn.
  ///
  /// In en, this message translates to:
  /// **'In {city}'**
  String homeParcelsToGiveIn(String city);

  /// No description provided for @homeIveLanded.
  ///
  /// In en, this message translates to:
  /// **'I’ve landed'**
  String get homeIveLanded;

  /// No description provided for @homeIveArrived.
  ///
  /// In en, this message translates to:
  /// **'I’ve arrived'**
  String get homeIveArrived;

  /// No description provided for @homeImOnBoard.
  ///
  /// In en, this message translates to:
  /// **'I’m on board'**
  String get homeImOnBoard;

  /// No description provided for @homeIveLeft.
  ///
  /// In en, this message translates to:
  /// **'I’ve left'**
  String get homeIveLeft;

  /// No description provided for @homeImAtPort.
  ///
  /// In en, this message translates to:
  /// **'I’m at the port'**
  String get homeImAtPort;

  /// No description provided for @authSignUpTitle.
  ///
  /// In en, this message translates to:
  /// **'Create an account'**
  String get authSignUpTitle;

  /// No description provided for @authVerifySent.
  ///
  /// In en, this message translates to:
  /// **'We sent a six-digit code to {email}.'**
  String authVerifySent(String email);

  /// No description provided for @notificationsEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get notificationsEarlier;

  /// No description provided for @notificationSeeAndReply.
  ///
  /// In en, this message translates to:
  /// **'See and reply'**
  String get notificationSeeAndReply;

  /// No description provided for @notificationSeeIt.
  ///
  /// In en, this message translates to:
  /// **'See it'**
  String get notificationSeeIt;

  /// No description provided for @notificationYouEarn.
  ///
  /// In en, this message translates to:
  /// **'You earn {amount}'**
  String notificationYouEarn(String amount);

  /// No description provided for @notificationToday.
  ///
  /// In en, this message translates to:
  /// **'Today, {time}'**
  String notificationToday(String time);

  /// No description provided for @personAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask {name}'**
  String personAsk(Object name);

  /// No description provided for @personSeeAllReviews.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{See the review} other{See all {count} reviews}}'**
  String personSeeAllReviews(num count);

  /// No description provided for @publicTitleOn.
  ///
  /// In en, this message translates to:
  /// **'People can find you'**
  String get publicTitleOn;

  /// No description provided for @publicTitleOff.
  ///
  /// In en, this message translates to:
  /// **'People can’t find you'**
  String get publicTitleOff;

  /// No description provided for @publicShownBody.
  ///
  /// In en, this message translates to:
  /// **'Others see your first name, photo, reviews and deliveries, whether your identity is verified, the month you joined and these trips.'**
  String get publicShownBody;

  /// No description provided for @publicNeverBody.
  ///
  /// In en, this message translates to:
  /// **'Your last name, contact details and exact place.'**
  String get publicNeverBody;

  /// No description provided for @publicPreviewAction.
  ///
  /// In en, this message translates to:
  /// **'See what others see'**
  String get publicPreviewAction;

  /// No description provided for @alertsWatchingTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{We’re watching 1 route} other{We’re watching {count} routes}}'**
  String alertsWatchingTitle(num count);

  /// No description provided for @alertWatchAnother.
  ///
  /// In en, this message translates to:
  /// **'Watch another trip'**
  String get alertWatchAnother;

  /// No description provided for @requestWhereWhenTitle.
  ///
  /// In en, this message translates to:
  /// **'Where and when?'**
  String get requestWhereWhenTitle;

  /// No description provided for @requestFromLabel.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get requestFromLabel;

  /// No description provided for @requestToLabel.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get requestToLabel;

  /// No description provided for @requestReadyQuestion.
  ///
  /// In en, this message translates to:
  /// **'When is it ready?'**
  String get requestReadyQuestion;

  /// No description provided for @requestReadyToday.
  ///
  /// In en, this message translates to:
  /// **'Ready today'**
  String get requestReadyToday;

  /// No description provided for @requestReadyTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Ready tomorrow'**
  String get requestReadyTomorrow;

  /// No description provided for @requestReadyOn.
  ///
  /// In en, this message translates to:
  /// **'Ready {date}'**
  String requestReadyOn(String date);

  /// No description provided for @requestTimeSpan.
  ///
  /// In en, this message translates to:
  /// **'{from} to {to}'**
  String requestTimeSpan(String from, String to);

  /// No description provided for @requestDateSpan.
  ///
  /// In en, this message translates to:
  /// **'{from} to {to}'**
  String requestDateSpan(String from, String to);

  /// No description provided for @requestReadyUntilShort.
  ///
  /// In en, this message translates to:
  /// **'Until {when}'**
  String requestReadyUntilShort(String when);

  /// No description provided for @requestMustArrive.
  ///
  /// In en, this message translates to:
  /// **'It must arrive'**
  String get requestMustArrive;

  /// No description provided for @requestArriveBy.
  ///
  /// In en, this message translates to:
  /// **'By {when}'**
  String requestArriveBy(String when);

  /// No description provided for @requestCityOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'Until a traveler says yes, others only see the city.'**
  String get requestCityOnlyNote;

  /// No description provided for @requestTypesTitle.
  ///
  /// In en, this message translates to:
  /// **'What’s inside?'**
  String get requestTypesTitle;

  /// No description provided for @requestItemTitle.
  ///
  /// In en, this message translates to:
  /// **'Your parcel'**
  String get requestItemTitle;

  /// No description provided for @requestItemPhotoAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a photo'**
  String get requestItemPhotoAdd;

  /// No description provided for @requestFactWeight.
  ///
  /// In en, this message translates to:
  /// **'weight'**
  String get requestFactWeight;

  /// No description provided for @requestFactWorth.
  ///
  /// In en, this message translates to:
  /// **'worth'**
  String get requestFactWorth;

  /// No description provided for @requestFactItems.
  ///
  /// In en, this message translates to:
  /// **'items'**
  String get requestFactItems;

  /// No description provided for @requestEditItem.
  ///
  /// In en, this message translates to:
  /// **'Edit this item'**
  String get requestEditItem;

  /// No description provided for @requestAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add a note for the traveler'**
  String get requestAddNote;

  /// No description provided for @requestSizeTitle.
  ///
  /// In en, this message translates to:
  /// **'How big is it?'**
  String get requestSizeTitle;

  /// No description provided for @requestSizeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Once it’s packed.'**
  String get requestSizeSubtitle;

  /// No description provided for @requestFragileHelp.
  ///
  /// In en, this message translates to:
  /// **'Travelers will see this'**
  String get requestFragileHelp;

  /// No description provided for @requestTicksLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more to tick} other{{count} more to tick}}'**
  String requestTicksLeft(int count);

  /// No description provided for @requestDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get requestDetails;

  /// No description provided for @payStoryYouPay.
  ///
  /// In en, this message translates to:
  /// **'You pay'**
  String get payStoryYouPay;

  /// No description provided for @payStoryWeHold.
  ///
  /// In en, this message translates to:
  /// **'We hold it'**
  String get payStoryWeHold;

  /// No description provided for @payStoryDelivered.
  ///
  /// In en, this message translates to:
  /// **'It’s delivered'**
  String get payStoryDelivered;

  /// No description provided for @payStoryPaidLater.
  ///
  /// In en, this message translates to:
  /// **'Traveler paid 48 h after delivery.'**
  String get payStoryPaidLater;

  /// No description provided for @payStoryRefund.
  ///
  /// In en, this message translates to:
  /// **'No traveler? You get it all back.'**
  String get payStoryRefund;

  /// No description provided for @guestPaymentHint.
  ///
  /// In en, this message translates to:
  /// **'By link, no account needed'**
  String get guestPaymentHint;

  /// No description provided for @boostAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a Boost?'**
  String get boostAddTitle;

  /// No description provided for @boostRaiseTitle.
  ///
  /// In en, this message translates to:
  /// **'Raise your Boost?'**
  String get boostRaiseTitle;

  /// No description provided for @boostOnlyUp.
  ///
  /// In en, this message translates to:
  /// **'Once paid, it can only go up. If no one takes your parcel, you get it back.'**
  String get boostOnlyUp;

  /// No description provided for @boostAsSoonAsYouPay.
  ///
  /// In en, this message translates to:
  /// **'Travelers see your parcel first as soon as you pay.'**
  String get boostAsSoonAsYouPay;

  /// No description provided for @boostGoesUp.
  ///
  /// In en, this message translates to:
  /// **'Your Boost goes from {from} to {to}.'**
  String boostGoesUp(String from, String to);

  /// No description provided for @boostPaidTitle.
  ///
  /// In en, this message translates to:
  /// **'Your parcel is first'**
  String get boostPaidTitle;

  /// No description provided for @boostPaidBody.
  ///
  /// In en, this message translates to:
  /// **'Travelers see your parcel before other parcels.'**
  String get boostPaidBody;

  /// No description provided for @boostIfNoOne.
  ///
  /// In en, this message translates to:
  /// **'If no one takes it'**
  String get boostIfNoOne;

  /// No description provided for @boostYouGetItBack.
  ///
  /// In en, this message translates to:
  /// **'You get it back'**
  String get boostYouGetItBack;

  /// No description provided for @boostSeeParcel.
  ///
  /// In en, this message translates to:
  /// **'See my parcel'**
  String get boostSeeParcel;

  /// No description provided for @requestFindTraveler.
  ///
  /// In en, this message translates to:
  /// **'Find a traveler'**
  String get requestFindTraveler;

  /// No description provided for @requestFromDay.
  ///
  /// In en, this message translates to:
  /// **'From {day}'**
  String requestFromDay(String day);

  /// No description provided for @requestByDay.
  ///
  /// In en, this message translates to:
  /// **'By {day}'**
  String requestByDay(String day);

  /// No description provided for @requestHeld.
  ///
  /// In en, this message translates to:
  /// **'{amount} held by Wassla'**
  String requestHeld(String amount);

  /// No description provided for @boostSeenFirst.
  ///
  /// In en, this message translates to:
  /// **'Be seen first'**
  String get boostSeenFirst;

  /// No description provided for @boostSeenFirstNow.
  ///
  /// In en, this message translates to:
  /// **'Seen first'**
  String get boostSeenFirstNow;

  /// No description provided for @requestIfNoOne.
  ///
  /// In en, this message translates to:
  /// **'No one by {day}? Extend it or get {amount} back. If you do nothing, we refund you.'**
  String requestIfNoOne(String day, String amount);

  /// No description provided for @requestIfNoOnePlain.
  ///
  /// In en, this message translates to:
  /// **'No one by {day}? Extend it or get your money back.'**
  String requestIfNoOnePlain(String day);

  /// No description provided for @parcelApprovalTitle.
  ///
  /// In en, this message translates to:
  /// **'Wassla is checking'**
  String get parcelApprovalTitle;

  /// No description provided for @requestHadToArriveBy.
  ///
  /// In en, this message translates to:
  /// **'It had to arrive by {day}. What now?'**
  String requestHadToArriveBy(String day);

  /// No description provided for @requestGetAmountBack.
  ///
  /// In en, this message translates to:
  /// **'Get my {amount} back'**
  String requestGetAmountBack(String amount);

  /// No description provided for @requestAllOfIt.
  ///
  /// In en, this message translates to:
  /// **'All of it'**
  String get requestAllOfIt;

  /// No description provided for @requestKeepLookingHint.
  ///
  /// In en, this message translates to:
  /// **'New date, same price'**
  String get requestKeepLookingHint;

  /// No description provided for @boostKeptOrRefunded.
  ///
  /// In en, this message translates to:
  /// **'Your Boost stays if you keep looking, and comes back with a refund.'**
  String get boostKeptOrRefunded;

  /// No description provided for @offerSaidYes.
  ///
  /// In en, this message translates to:
  /// **'{name} said yes'**
  String offerSaidYes(String name);

  /// No description provided for @offerYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, I’ll take it'**
  String get offerYes;

  /// No description provided for @offerNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get offerNo;

  /// No description provided for @offerCollectIn.
  ///
  /// In en, this message translates to:
  /// **'Collect in {place}'**
  String offerCollectIn(String place);

  /// No description provided for @offerDeliverIn.
  ///
  /// In en, this message translates to:
  /// **'Deliver in {place}'**
  String offerDeliverIn(String place);

  /// No description provided for @offerAlreadyPaid.
  ///
  /// In en, this message translates to:
  /// **'Already paid'**
  String get offerAlreadyPaid;

  /// No description provided for @findTravelersCanTakeIt.
  ///
  /// In en, this message translates to:
  /// **'{name} can take it'**
  String findTravelersCanTakeIt(String name);

  /// No description provided for @findTravelersAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask {name}'**
  String findTravelersAsk(String name);

  /// No description provided for @findTravelersAlso.
  ///
  /// In en, this message translates to:
  /// **'Also possible'**
  String get findTravelersAlso;

  /// No description provided for @findTravelersSort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get findTravelersSort;

  /// No description provided for @findTravelersYouNeed.
  ///
  /// In en, this message translates to:
  /// **'You need {weight} kg'**
  String findTravelersYouNeed(String weight);

  /// No description provided for @findTravelersRoomTitle.
  ///
  /// In en, this message translates to:
  /// **'Room for your parcel'**
  String get findTravelersRoomTitle;

  /// No description provided for @parcelsNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get parcelsNow;

  /// No description provided for @parcelsFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get parcelsFinished;

  /// No description provided for @parcelsSeeAllTravelers.
  ///
  /// In en, this message translates to:
  /// **'See all travelers'**
  String get parcelsSeeAllTravelers;

  /// No description provided for @parcelNotPaidYet.
  ///
  /// In en, this message translates to:
  /// **'Not paid yet, so no one sees it'**
  String get parcelNotPaidYet;

  /// No description provided for @parcelPayToPost.
  ///
  /// In en, this message translates to:
  /// **'Pay to post it'**
  String get parcelPayToPost;

  /// No description provided for @parcelDeliverBy.
  ///
  /// In en, this message translates to:
  /// **'Deliver by {day}'**
  String parcelDeliverBy(String day);

  /// No description provided for @parcelMeetBy.
  ///
  /// In en, this message translates to:
  /// **'Meet by {time}'**
  String parcelMeetBy(String time);

  /// No description provided for @parcelActionFindTravelers.
  ///
  /// In en, this message translates to:
  /// **'Find travelers'**
  String get parcelActionFindTravelers;

  /// No description provided for @dealTheTraveler.
  ///
  /// In en, this message translates to:
  /// **'the traveler'**
  String get dealTheTraveler;

  /// No description provided for @dealTheSender.
  ///
  /// In en, this message translates to:
  /// **'the sender'**
  String get dealTheSender;

  /// No description provided for @dealTheRecipient.
  ///
  /// In en, this message translates to:
  /// **'the recipient'**
  String get dealTheRecipient;

  /// No description provided for @dealYourTraveler.
  ///
  /// In en, this message translates to:
  /// **'Your traveler'**
  String get dealYourTraveler;

  /// No description provided for @dealYourSender.
  ///
  /// In en, this message translates to:
  /// **'Sender'**
  String get dealYourSender;

  /// No description provided for @dealDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get dealDetails;

  /// No description provided for @dealRailPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get dealRailPaid;

  /// No description provided for @dealRailPickedUp.
  ///
  /// In en, this message translates to:
  /// **'Picked up'**
  String get dealRailPickedUp;

  /// No description provided for @dealRailPaidBy.
  ///
  /// In en, this message translates to:
  /// **'Paid by {name}'**
  String dealRailPaidBy(String name);

  /// No description provided for @dealRailMoneyToYou.
  ///
  /// In en, this message translates to:
  /// **'Money to you'**
  String get dealRailMoneyToYou;

  /// No description provided for @dealRecipientReceives.
  ///
  /// In en, this message translates to:
  /// **'{name} receives it'**
  String dealRecipientReceives(String name);

  /// No description provided for @dealYouGet.
  ///
  /// In en, this message translates to:
  /// **'You get'**
  String get dealYouGet;

  /// No description provided for @dealYouGetOn.
  ///
  /// In en, this message translates to:
  /// **'On {when}, if no problem is reported.'**
  String dealYouGetOn(String when);

  /// No description provided for @dealSenderHeldCaption.
  ///
  /// In en, this message translates to:
  /// **'We hold it until at least 48 hours after delivery.'**
  String get dealSenderHeldCaption;

  /// No description provided for @dealPayoutPaidOn.
  ///
  /// In en, this message translates to:
  /// **'Paid on {when}.'**
  String dealPayoutPaidOn(String when);

  /// No description provided for @dealYourTrip.
  ///
  /// In en, this message translates to:
  /// **'Your trip'**
  String get dealYourTrip;

  /// No description provided for @dealTheParcel.
  ///
  /// In en, this message translates to:
  /// **'The parcel'**
  String get dealTheParcel;

  /// No description provided for @dealTheParcelSubtitle.
  ///
  /// In en, this message translates to:
  /// **'What\'s inside, handover details'**
  String get dealTheParcelSubtitle;

  /// No description provided for @dealAllSteps.
  ///
  /// In en, this message translates to:
  /// **'All the steps'**
  String get dealAllSteps;

  /// No description provided for @dealAllStepsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'With their dates'**
  String get dealAllStepsSubtitle;

  /// No description provided for @wayMapOpen.
  ///
  /// In en, this message translates to:
  /// **'See the route on the map'**
  String get wayMapOpen;

  /// No description provided for @wayMapHow.
  ///
  /// In en, this message translates to:
  /// **'We work this out from what {name} tells us. It isn’t GPS.'**
  String wayMapHow(String name);

  /// No description provided for @wayMapHowYou.
  ///
  /// In en, this message translates to:
  /// **'We work this out from what you confirm. It isn’t GPS.'**
  String get wayMapHowYou;

  /// No description provided for @wayWhenTime.
  ///
  /// In en, this message translates to:
  /// **'at {time}'**
  String wayWhenTime(String time);

  /// No description provided for @wayWhenDate.
  ///
  /// In en, this message translates to:
  /// **'on {date} at {time}'**
  String wayWhenDate(String date, String time);

  /// No description provided for @wayHasParcel.
  ///
  /// In en, this message translates to:
  /// **'{name} has your parcel'**
  String wayHasParcel(String name);

  /// No description provided for @wayBoarded.
  ///
  /// In en, this message translates to:
  /// **'{name} is on the plane'**
  String wayBoarded(String name);

  /// No description provided for @wayLate.
  ///
  /// In en, this message translates to:
  /// **'{name} is running late'**
  String wayLate(String name);

  /// No description provided for @wayAskLeft.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Has {name} left?} drive{Has {name} left?} sea{Has {name} left?} other{Has {name} left?}}'**
  String wayAskLeft(String mode, String name);

  /// No description provided for @wayAskArrived.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Has {name} landed?} drive{Has {name} arrived?} sea{Has {name} arrived?} other{Has {name} arrived?}}'**
  String wayAskArrived(String mode, String name);

  /// No description provided for @wayWaitingConfirm.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {name} to confirm'**
  String wayWaitingConfirm(String name);

  /// No description provided for @wayArrived.
  ///
  /// In en, this message translates to:
  /// **'{name} is in {city}'**
  String wayArrived(String name, String city);

  /// No description provided for @wayNext.
  ///
  /// In en, this message translates to:
  /// **'Next: {name} meets {recipient}'**
  String wayNext(String name, String recipient);

  /// No description provided for @wayLeaves.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Nothing to do. The flight leaves {when}.} drive{Nothing to do. The drive starts {when}.} sea{Nothing to do. The ferry leaves {when}.} other{Nothing to do. The drive starts {when}.}}'**
  String wayLeaves(String mode, String when);

  /// No description provided for @wayMoving.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Flying to {city}} drive{On the road to {city}} sea{Sailing to {city}} other{On the road to {city}}}'**
  String wayMoving(String mode, String city);

  /// No description provided for @wayUntil.
  ///
  /// In en, this message translates to:
  /// **'Nothing to do until about {time}.'**
  String wayUntil(String time);

  /// No description provided for @wayLeg.
  ///
  /// In en, this message translates to:
  /// **'Part {part} of {total}, then on to {city}'**
  String wayLeg(String city, int part, int total);

  /// No description provided for @wayYouHaveParcel.
  ///
  /// In en, this message translates to:
  /// **'You have the parcel'**
  String get wayYouHaveParcel;

  /// No description provided for @wayYouBoarded.
  ///
  /// In en, this message translates to:
  /// **'You’re on the plane'**
  String get wayYouBoarded;

  /// No description provided for @wayYouLate.
  ///
  /// In en, this message translates to:
  /// **'You’re running late'**
  String get wayYouLate;

  /// No description provided for @wayYouAskLeft.
  ///
  /// In en, this message translates to:
  /// **'Have you left?'**
  String get wayYouAskLeft;

  /// No description provided for @wayYouAskArrived.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Have you landed?} drive{Have you arrived?} sea{Have you arrived?} other{Have you arrived?}}'**
  String wayYouAskArrived(String mode);

  /// No description provided for @wayYouConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm it on your trip'**
  String get wayYouConfirm;

  /// No description provided for @wayYouArrived.
  ///
  /// In en, this message translates to:
  /// **'You’re in {city}'**
  String wayYouArrived(String city);

  /// No description provided for @wayYouNext.
  ///
  /// In en, this message translates to:
  /// **'Next: meet {recipient}'**
  String wayYouNext(String recipient);

  /// No description provided for @wayChipPicked.
  ///
  /// In en, this message translates to:
  /// **'Picked up'**
  String get wayChipPicked;

  /// No description provided for @wayChipBoarded.
  ///
  /// In en, this message translates to:
  /// **'On board'**
  String get wayChipBoarded;

  /// No description provided for @wayChipMoving.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{In the air} drive{On the road} sea{At sea} other{On the road}}'**
  String wayChipMoving(String mode);

  /// No description provided for @wayChipLate.
  ///
  /// In en, this message translates to:
  /// **'Late'**
  String get wayChipLate;

  /// No description provided for @wayChipWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for news'**
  String get wayChipWaiting;

  /// No description provided for @wayChipArrived.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{Landed} drive{Arrived} sea{Arrived} other{Arrived}}'**
  String wayChipArrived(String mode);

  /// No description provided for @wayCodeOf.
  ///
  /// In en, this message translates to:
  /// **'{name}’s secret code'**
  String wayCodeOf(String name);

  /// No description provided for @wayCodeOfRecipient.
  ///
  /// In en, this message translates to:
  /// **'The recipient’s secret code'**
  String get wayCodeOfRecipient;

  /// No description provided for @wayCodeAtDelivery.
  ///
  /// In en, this message translates to:
  /// **'Shown at delivery'**
  String get wayCodeAtDelivery;

  /// No description provided for @wayCodeAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask for it at delivery'**
  String get wayCodeAsk;

  /// No description provided for @wayCodeOpens.
  ///
  /// In en, this message translates to:
  /// **'Opens at {time}, for safety'**
  String wayCodeOpens(String time);

  /// No description provided for @readyGive.
  ///
  /// In en, this message translates to:
  /// **'Give it to {name}'**
  String readyGive(String name);

  /// No description provided for @readyWindow.
  ///
  /// In en, this message translates to:
  /// **'{date}, {from} to {to}'**
  String readyWindow(String date, String from, String to);

  /// No description provided for @readyToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get readyToday;

  /// No description provided for @readyAgreeTime.
  ///
  /// In en, this message translates to:
  /// **'No time agreed yet'**
  String get readyAgreeTime;

  /// No description provided for @readyAgreePlace.
  ///
  /// In en, this message translates to:
  /// **'Agree the exact spot too'**
  String get readyAgreePlace;

  /// No description provided for @readyLeaves.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{{name} flies {when}} drive{{name} leaves {when}} sea{The ferry leaves {when}} other{{name} leaves {when}}}'**
  String readyLeaves(String mode, String name, String when);

  /// No description provided for @readyYouLeave.
  ///
  /// In en, this message translates to:
  /// **'{mode, select, flight{You fly {when}} drive{You leave {when}} sea{Your ferry leaves {when}} other{You leave {when}}}'**
  String readyYouLeave(String mode, String when);

  /// No description provided for @readyMoney.
  ///
  /// In en, this message translates to:
  /// **'Your {amount} stays with us until 48 hours after delivery.'**
  String readyMoney(String amount);

  /// No description provided for @readyEarn.
  ///
  /// In en, this message translates to:
  /// **'{amount} for you, 48 hours after delivery.'**
  String readyEarn(String amount);

  /// No description provided for @pickupShowTo.
  ///
  /// In en, this message translates to:
  /// **'Show this to {name}'**
  String pickupShowTo(String name);

  /// No description provided for @pickupTurnsGreen.
  ///
  /// In en, this message translates to:
  /// **'{name} types it in. Then this page turns green.'**
  String pickupTurnsGreen(String name);

  /// No description provided for @pickupDoneToday.
  ///
  /// In en, this message translates to:
  /// **'Done today at {time}'**
  String pickupDoneToday(String time);

  /// No description provided for @pickupDoneOn.
  ///
  /// In en, this message translates to:
  /// **'Done on {date} at {time}'**
  String pickupDoneOn(String date, String time);

  /// No description provided for @pickupFollowTrip.
  ///
  /// In en, this message translates to:
  /// **'Follow the trip'**
  String get pickupFollowTrip;

  /// No description provided for @collectTitle.
  ///
  /// In en, this message translates to:
  /// **'Is it the same?'**
  String get collectTitle;

  /// No description provided for @collectBody.
  ///
  /// In en, this message translates to:
  /// **'Open the parcel with {name} and look.'**
  String collectBody(String name);

  /// No description provided for @collectYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, enter the code'**
  String get collectYes;

  /// No description provided for @collectNo.
  ///
  /// In en, this message translates to:
  /// **'No, it’s different'**
  String get collectNo;

  /// No description provided for @collectItems.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{item} other{items}}'**
  String collectItems(int count);

  /// No description provided for @collectWeight.
  ///
  /// In en, this message translates to:
  /// **'weight'**
  String get collectWeight;

  /// No description provided for @codeAskFor.
  ///
  /// In en, this message translates to:
  /// **'Ask {name} for the code'**
  String codeAskFor(String name);

  /// No description provided for @codeMoreToType.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more to type} other{{count} more to type}}'**
  String codeMoreToType(int count);

  /// No description provided for @arrivedTitle.
  ///
  /// In en, this message translates to:
  /// **'It arrived'**
  String get arrivedTitle;

  /// No description provided for @arrivedGiven.
  ///
  /// In en, this message translates to:
  /// **'{name} gave it to {recipient} on {date} at {time}.'**
  String arrivedGiven(String name, String recipient, String date, String time);

  /// No description provided for @arrivedGivenTo.
  ///
  /// In en, this message translates to:
  /// **'Given to {recipient}'**
  String arrivedGivenTo(String recipient);

  /// No description provided for @arrivedHow.
  ///
  /// In en, this message translates to:
  /// **'How was {name}?'**
  String arrivedHow(String name);

  /// No description provided for @arrivedWellDone.
  ///
  /// In en, this message translates to:
  /// **'Well done, {name}'**
  String arrivedWellDone(String name);

  /// No description provided for @arrivedWellDoneNoName.
  ///
  /// In en, this message translates to:
  /// **'Well done'**
  String get arrivedWellDoneNoName;

  /// No description provided for @arrivedHasIt.
  ///
  /// In en, this message translates to:
  /// **'{recipient} has the parcel.'**
  String arrivedHasIt(String recipient);

  /// No description provided for @recipientMore.
  ///
  /// In en, this message translates to:
  /// **'Phone or note, if you like'**
  String get recipientMore;

  /// No description provided for @scheduleNeedsNewTime.
  ///
  /// In en, this message translates to:
  /// **'{name} needs a new time'**
  String scheduleNeedsNewTime(String name);

  /// No description provided for @scheduleQuote.
  ///
  /// In en, this message translates to:
  /// **'“{words}”'**
  String scheduleQuote(String words);

  /// No description provided for @scheduleLeaves.
  ///
  /// In en, this message translates to:
  /// **'{name} leaves'**
  String scheduleLeaves(String name);

  /// No description provided for @scheduleArrives.
  ///
  /// In en, this message translates to:
  /// **'It arrives'**
  String get scheduleArrives;

  /// No description provided for @scheduleStillOnTime.
  ///
  /// In en, this message translates to:
  /// **'Still on time for you'**
  String get scheduleStillOnTime;

  /// No description provided for @scheduleTooLate.
  ///
  /// In en, this message translates to:
  /// **'It would arrive after your date'**
  String get scheduleTooLate;

  /// No description provided for @scheduleYouNeedIt.
  ///
  /// In en, this message translates to:
  /// **'You need it by {when}.'**
  String scheduleYouNeedIt(String when);

  /// No description provided for @scheduleIfYouSayNo.
  ///
  /// In en, this message translates to:
  /// **'If you say no, the delivery stays booked. You can change your mind.'**
  String get scheduleIfYouSayNo;

  /// No description provided for @disputeAbout.
  ///
  /// In en, this message translates to:
  /// **'{parcel}, with {name}'**
  String disputeAbout(String parcel, String name);

  /// No description provided for @disputePauses.
  ///
  /// In en, this message translates to:
  /// **'This pauses {name}’s payment while we check. A refund isn’t guaranteed.'**
  String disputePauses(String name);

  /// No description provided for @disputePausesYours.
  ///
  /// In en, this message translates to:
  /// **'Your payment stays on pause while we check both sides.'**
  String get disputePausesYours;

  /// No description provided for @disputePossibleUntil.
  ///
  /// In en, this message translates to:
  /// **'Possible until {deadline}'**
  String disputePossibleUntil(String deadline);

  /// No description provided for @disputeShowTitle.
  ///
  /// In en, this message translates to:
  /// **'Show us what happened'**
  String get disputeShowTitle;

  /// No description provided for @disputeShowBody.
  ///
  /// In en, this message translates to:
  /// **'Photos and a few words help us decide.'**
  String get disputeShowBody;

  /// No description provided for @disputeSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get disputeSent;

  /// No description provided for @scheduleDeclineConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Say no'**
  String get scheduleDeclineConfirmAction;

  /// No description provided for @routeAddStop.
  ///
  /// In en, this message translates to:
  /// **'Add a stop'**
  String get routeAddStop;

  /// No description provided for @journeyChooseCity.
  ///
  /// In en, this message translates to:
  /// **'Choose a city'**
  String get journeyChooseCity;

  /// No description provided for @journeyChooseStart.
  ///
  /// In en, this message translates to:
  /// **'Choose where you start'**
  String get journeyChooseStart;

  /// No description provided for @journeyChooseEnd.
  ///
  /// In en, this message translates to:
  /// **'Choose where you land'**
  String get journeyChooseEnd;

  /// No description provided for @journeySwapEnds.
  ///
  /// In en, this message translates to:
  /// **'Swap the two cities'**
  String get journeySwapEnds;

  /// No description provided for @journeyEarlierRoutes.
  ///
  /// In en, this message translates to:
  /// **'You went here before'**
  String get journeyEarlierRoutes;

  /// No description provided for @journeyWhenFly.
  ///
  /// In en, this message translates to:
  /// **'When do you fly?'**
  String get journeyWhenFly;

  /// No description provided for @journeyWhenLeave.
  ///
  /// In en, this message translates to:
  /// **'When do you leave?'**
  String get journeyWhenLeave;

  /// No description provided for @journeyLeaves.
  ///
  /// In en, this message translates to:
  /// **'Leaves {city}'**
  String journeyLeaves(String city);

  /// No description provided for @journeyLands.
  ///
  /// In en, this message translates to:
  /// **'Lands in {city}'**
  String journeyLands(String city);

  /// No description provided for @journeyArrivesIn.
  ///
  /// In en, this message translates to:
  /// **'Arrives in {city}'**
  String journeyArrivesIn(String city);

  /// No description provided for @journeyHowLongFlight.
  ///
  /// In en, this message translates to:
  /// **'How long is the flight?'**
  String get journeyHowLongFlight;

  /// No description provided for @journeyHowLongDrive.
  ///
  /// In en, this message translates to:
  /// **'How long is the drive?'**
  String get journeyHowLongDrive;

  /// No description provided for @journeyHowLongSea.
  ///
  /// In en, this message translates to:
  /// **'How long is the crossing?'**
  String get journeyHowLongSea;

  /// No description provided for @journeyChooseDuration.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get journeyChooseDuration;

  /// No description provided for @journeyShorter.
  ///
  /// In en, this message translates to:
  /// **'Half an hour less'**
  String get journeyShorter;

  /// No description provided for @journeyLonger.
  ///
  /// In en, this message translates to:
  /// **'Half an hour more'**
  String get journeyLonger;

  /// No description provided for @journeyHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour} other{{count} hours}}'**
  String journeyHours(int count);

  /// No description provided for @journeyLocalTimes.
  ///
  /// In en, this message translates to:
  /// **'Local time in each city.'**
  String get journeyLocalTimes;

  /// No description provided for @journeyTakeAnything.
  ///
  /// In en, this message translates to:
  /// **'I take anything'**
  String get journeyTakeAnything;

  /// No description provided for @journeyAnyKindAnySize.
  ///
  /// In en, this message translates to:
  /// **'Any kind, any size'**
  String get journeyAnyKindAnySize;

  /// No description provided for @journeyFragileToo.
  ///
  /// In en, this message translates to:
  /// **'Fragile things too'**
  String get journeyFragileToo;

  /// No description provided for @journeyWeightLess.
  ///
  /// In en, this message translates to:
  /// **'One kilo less'**
  String get journeyWeightLess;

  /// No description provided for @journeyWeightMore.
  ///
  /// In en, this message translates to:
  /// **'One kilo more'**
  String get journeyWeightMore;

  /// No description provided for @journeyMeetInChat.
  ///
  /// In en, this message translates to:
  /// **'Agree times in chat'**
  String get journeyMeetInChat;

  /// No description provided for @journeyMeetTimesSet.
  ///
  /// In en, this message translates to:
  /// **'Times to meet you'**
  String get journeyMeetTimesSet;

  /// No description provided for @journeyMeetTitle.
  ///
  /// In en, this message translates to:
  /// **'When can people meet you?'**
  String get journeyMeetTitle;

  /// No description provided for @journeyMeetBeforeFlight.
  ///
  /// In en, this message translates to:
  /// **'Before the flight'**
  String get journeyMeetBeforeFlight;

  /// No description provided for @journeyMeetAfterLanding.
  ///
  /// In en, this message translates to:
  /// **'After landing'**
  String get journeyMeetAfterLanding;

  /// No description provided for @journeyMeetBeforeLeaving.
  ///
  /// In en, this message translates to:
  /// **'Before you leave {city}'**
  String journeyMeetBeforeLeaving(String city);

  /// No description provided for @journeyMeetAfterArriving.
  ///
  /// In en, this message translates to:
  /// **'After you arrive in {city}'**
  String journeyMeetAfterArriving(String city);

  /// No description provided for @journeyMeetHoursBefore.
  ///
  /// In en, this message translates to:
  /// **'{count} h before'**
  String journeyMeetHoursBefore(int count);

  /// No description provided for @journeyMeetForHours.
  ///
  /// In en, this message translates to:
  /// **'For {count} h'**
  String journeyMeetForHours(int count);

  /// No description provided for @journeyMeetSpan.
  ///
  /// In en, this message translates to:
  /// **'{from} – {to}'**
  String journeyMeetSpan(String from, String to);

  /// No description provided for @journeyMeetEndsHourBefore.
  ///
  /// In en, this message translates to:
  /// **'Ends 1 h before'**
  String get journeyMeetEndsHourBefore;

  /// No description provided for @journeyMeetEndsNextDay.
  ///
  /// In en, this message translates to:
  /// **'Ends the next day'**
  String get journeyMeetEndsNextDay;

  /// No description provided for @journeyAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add a note'**
  String get journeyAddNote;

  /// No description provided for @journeyNextTicket.
  ///
  /// In en, this message translates to:
  /// **'Next: a photo of your ticket'**
  String get journeyNextTicket;

  /// No description provided for @tripFindParcels.
  ///
  /// In en, this message translates to:
  /// **'Find parcels'**
  String get tripFindParcels;

  /// No description provided for @tripToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get tripToday;

  /// No description provided for @tripBoarding.
  ///
  /// In en, this message translates to:
  /// **'Boarding'**
  String get tripBoarding;

  /// No description provided for @tripInTheAir.
  ///
  /// In en, this message translates to:
  /// **'In the air'**
  String get tripInTheAir;

  /// No description provided for @tripOnTheRoad.
  ///
  /// In en, this message translates to:
  /// **'On the road'**
  String get tripOnTheRoad;

  /// No description provided for @tripAtSea.
  ///
  /// In en, this message translates to:
  /// **'At sea'**
  String get tripAtSea;

  /// No description provided for @tripWeTellSenders.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{We tell your sender.} other{We tell your {count} senders.}}'**
  String tripWeTellSenders(int count);

  /// No description provided for @tripFinishedTitle.
  ///
  /// In en, this message translates to:
  /// **'Trip finished'**
  String get tripFinishedTitle;

  /// No description provided for @tripToCollectTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel to collect} other{{count} parcels to collect}}'**
  String tripToCollectTitle(int count);

  /// No description provided for @tripToGiveTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel to give} other{{count} parcels to give}}'**
  String tripToGiveTitle(int count);

  /// No description provided for @tripYouHaveTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You have 1 parcel} other{You have {count} parcels}}'**
  String tripYouHaveTitle(int count);

  /// No description provided for @tripGoodFlight.
  ///
  /// In en, this message translates to:
  /// **'Have a good flight'**
  String get tripGoodFlight;

  /// No description provided for @tripGoodTrip.
  ///
  /// In en, this message translates to:
  /// **'Have a good trip'**
  String get tripGoodTrip;

  /// No description provided for @tripNothingUntilLanding.
  ///
  /// In en, this message translates to:
  /// **'Nothing to do until you land, about {time}.'**
  String tripNothingUntilLanding(String time);

  /// No description provided for @tripNothingUntilArrival.
  ///
  /// In en, this message translates to:
  /// **'Nothing to do until you arrive, about {time}.'**
  String tripNothingUntilArrival(String time);

  /// No description provided for @tripAllDelivered.
  ///
  /// In en, this message translates to:
  /// **'All delivered'**
  String get tripAllDelivered;

  /// No description provided for @tripNoParcelsTitle.
  ///
  /// In en, this message translates to:
  /// **'No parcels yet'**
  String get tripNoParcelsTitle;

  /// No description provided for @tripNoParcelsBody.
  ///
  /// In en, this message translates to:
  /// **'Senders on your way can ask you. You can also look for parcels.'**
  String get tripNoParcelsBody;

  /// No description provided for @tripNothingToDo.
  ///
  /// In en, this message translates to:
  /// **'Nothing to do yet'**
  String get tripNothingToDo;

  /// No description provided for @tripNothingToDoBody.
  ///
  /// In en, this message translates to:
  /// **'We tell you when a parcel is ready to collect.'**
  String get tripNothingToDoBody;

  /// No description provided for @tripLegOf.
  ///
  /// In en, this message translates to:
  /// **'Leg {index} of {total}'**
  String tripLegOf(int index, int total);

  /// No description provided for @tripYouEarn.
  ///
  /// In en, this message translates to:
  /// **'You earn {amount}'**
  String tripYouEarn(String amount);

  /// No description provided for @tripWithPerson.
  ///
  /// In en, this message translates to:
  /// **'I’m with {name}'**
  String tripWithPerson(String name);

  /// No description provided for @tripGiveParcel.
  ///
  /// In en, this message translates to:
  /// **'Give {parcel}'**
  String tripGiveParcel(String parcel);

  /// No description provided for @tripYouHaveIt.
  ///
  /// In en, this message translates to:
  /// **'You have it'**
  String get tripYouHaveIt;

  /// No description provided for @tripTimeAndPlace.
  ///
  /// In en, this message translates to:
  /// **'{time}, {place}'**
  String tripTimeAndPlace(String time, String place);

  /// No description provided for @tripPublishTicket.
  ///
  /// In en, this message translates to:
  /// **'Your ticket'**
  String get tripPublishTicket;

  /// No description provided for @tripsSeeAllParcels.
  ///
  /// In en, this message translates to:
  /// **'See all parcels'**
  String get tripsSeeAllParcels;

  /// No description provided for @tripHours.
  ///
  /// In en, this message translates to:
  /// **'{from} to {to}'**
  String tripHours(String from, String to);

  /// No description provided for @tripCardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No parcels yet'**
  String get tripCardEmpty;

  /// No description provided for @tripCardFindParcels.
  ///
  /// In en, this message translates to:
  /// **'Find parcels'**
  String get tripCardFindParcels;

  /// No description provided for @proofThreeThings.
  ///
  /// In en, this message translates to:
  /// **'Your photo must show these 3 things.'**
  String get proofThreeThings;

  /// No description provided for @proofShowsName.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get proofShowsName;

  /// No description provided for @proofShowsFlight.
  ///
  /// In en, this message translates to:
  /// **'Flight and date'**
  String get proofShowsFlight;

  /// No description provided for @proofShowsCrossing.
  ///
  /// In en, this message translates to:
  /// **'Ferry and date'**
  String get proofShowsCrossing;

  /// No description provided for @proofShowsAirports.
  ///
  /// In en, this message translates to:
  /// **'Both airports'**
  String get proofShowsAirports;

  /// No description provided for @proofShowsPorts.
  ///
  /// In en, this message translates to:
  /// **'Both ports'**
  String get proofShowsPorts;

  /// No description provided for @proofAnother.
  ///
  /// In en, this message translates to:
  /// **'Take another photo'**
  String get proofAnother;

  /// No description provided for @photoFromLibrary.
  ///
  /// In en, this message translates to:
  /// **'Choose from my photos'**
  String get photoFromLibrary;

  /// No description provided for @proofPhotoLabel.
  ///
  /// In en, this message translates to:
  /// **'The photo of your ticket'**
  String get proofPhotoLabel;

  /// No description provided for @kycPhotosLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Your photos are ready} =1{One photo to go} =2{Two photos to go} other{Three photos to go}}'**
  String kycPhotosLeft(int count);

  /// No description provided for @kycWhyShort.
  ///
  /// In en, this message translates to:
  /// **'People trust a verified traveler.'**
  String get kycWhyShort;

  /// No description provided for @kycSlotIdFront.
  ///
  /// In en, this message translates to:
  /// **'ID card, front'**
  String get kycSlotIdFront;

  /// No description provided for @kycSlotIdBack.
  ///
  /// In en, this message translates to:
  /// **'ID card, back'**
  String get kycSlotIdBack;

  /// No description provided for @kycSlotLicenceFront.
  ///
  /// In en, this message translates to:
  /// **'Driving licence, front'**
  String get kycSlotLicenceFront;

  /// No description provided for @kycSlotLicenceBack.
  ///
  /// In en, this message translates to:
  /// **'Driving licence, back'**
  String get kycSlotLicenceBack;

  /// No description provided for @kycSlotPassport.
  ///
  /// In en, this message translates to:
  /// **'Passport, photo page'**
  String get kycSlotPassport;

  /// No description provided for @kycSlotFace.
  ///
  /// In en, this message translates to:
  /// **'Your face'**
  String get kycSlotFace;

  /// No description provided for @kycSlotDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get kycSlotDone;

  /// No description provided for @kycSlotNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get kycSlotNow;

  /// No description provided for @kycSlotNext.
  ///
  /// In en, this message translates to:
  /// **'Then this one'**
  String get kycSlotNext;

  /// No description provided for @kycTakeFront.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of the front'**
  String get kycTakeFront;

  /// No description provided for @kycTakeBack.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of the back'**
  String get kycTakeBack;

  /// No description provided for @kycTakePassport.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of the page'**
  String get kycTakePassport;

  /// No description provided for @kycTakeFace.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of my face'**
  String get kycTakeFace;

  /// No description provided for @kycUseIdCard.
  ///
  /// In en, this message translates to:
  /// **'Use an ID card instead'**
  String get kycUseIdCard;

  /// No description provided for @kycUsePassport.
  ///
  /// In en, this message translates to:
  /// **'Use a passport instead'**
  String get kycUsePassport;

  /// No description provided for @kycUseLicence.
  ///
  /// In en, this message translates to:
  /// **'Use a driving licence instead'**
  String get kycUseLicence;

  /// No description provided for @kycPendingTitle.
  ///
  /// In en, this message translates to:
  /// **'We’re checking your photos'**
  String get kycPendingTitle;

  /// No description provided for @kycApprovedTitle.
  ///
  /// In en, this message translates to:
  /// **'You’re verified'**
  String get kycApprovedTitle;

  /// No description provided for @kycRejectedTitle.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t check you'**
  String get kycRejectedTitle;

  /// No description provided for @proofNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'No ticket needed'**
  String get proofNoneTitle;

  /// No description provided for @browseParcelsOnWay.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel on your way} other{{count} parcels on your way}}'**
  String browseParcelsOnWay(int count);

  /// No description provided for @browseFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get browseFilter;

  /// No description provided for @browseFilterCount.
  ///
  /// In en, this message translates to:
  /// **'Filter ({count})'**
  String browseFilterCount(int count);

  /// No description provided for @browseNoParcelsHere.
  ///
  /// In en, this message translates to:
  /// **'No parcels here yet'**
  String get browseNoParcelsHere;

  /// No description provided for @browseNoTripsHere.
  ///
  /// In en, this message translates to:
  /// **'No trips here yet'**
  String get browseNoTripsHere;

  /// No description provided for @browseCanTell.
  ///
  /// In en, this message translates to:
  /// **'We can tell you when someone posts one.'**
  String get browseCanTell;

  /// No description provided for @browseWillTell.
  ///
  /// In en, this message translates to:
  /// **'We’ll tell you when someone posts one.'**
  String get browseWillTell;

  /// No description provided for @browseTellMe.
  ///
  /// In en, this message translates to:
  /// **'Tell me'**
  String get browseTellMe;

  /// No description provided for @browseLookEverywhere.
  ///
  /// In en, this message translates to:
  /// **'Look everywhere'**
  String get browseLookEverywhere;

  /// No description provided for @previewYouEarn.
  ///
  /// In en, this message translates to:
  /// **'You earn'**
  String get previewYouEarn;

  /// No description provided for @previewCollectOn.
  ///
  /// In en, this message translates to:
  /// **'Collect {day}'**
  String previewCollectOn(String day);

  /// No description provided for @previewCollect.
  ///
  /// In en, this message translates to:
  /// **'Collect'**
  String get previewCollect;

  /// No description provided for @previewDeliverBy.
  ///
  /// In en, this message translates to:
  /// **'Deliver by {day}'**
  String previewDeliverBy(String day);

  /// No description provided for @previewDeliver.
  ///
  /// In en, this message translates to:
  /// **'Deliver'**
  String get previewDeliver;

  /// No description provided for @previewCityWhen.
  ///
  /// In en, this message translates to:
  /// **'{city}, {when}'**
  String previewCityWhen(String city, String when);

  /// No description provided for @previewSender.
  ///
  /// In en, this message translates to:
  /// **'The sender'**
  String get previewSender;

  /// No description provided for @browseByDay.
  ///
  /// In en, this message translates to:
  /// **'by {date}'**
  String browseByDay(String date);

  /// No description provided for @scheduleYouLeave.
  ///
  /// In en, this message translates to:
  /// **'You leave'**
  String get scheduleYouLeave;

  /// No description provided for @scheduleYouArrive.
  ///
  /// In en, this message translates to:
  /// **'You arrive'**
  String get scheduleYouArrive;

  /// No description provided for @scheduleOneMustAgree.
  ///
  /// In en, this message translates to:
  /// **'{name} must say yes'**
  String scheduleOneMustAgree(String name);

  /// No description provided for @scheduleCancelCounts.
  ///
  /// In en, this message translates to:
  /// **'If {name} cancels, it counts against you'**
  String scheduleCancelCounts(String name);

  /// No description provided for @scheduleCancelCountsAny.
  ///
  /// In en, this message translates to:
  /// **'If a sender cancels, it counts against you'**
  String get scheduleCancelCountsAny;

  /// No description provided for @scheduleTellWhy.
  ///
  /// In en, this message translates to:
  /// **'Tell {name} why (optional)'**
  String scheduleTellWhy(String name);

  /// No description provided for @scheduleAskName.
  ///
  /// In en, this message translates to:
  /// **'Ask {name}'**
  String scheduleAskName(String name);

  /// No description provided for @scheduleNewArrival.
  ///
  /// In en, this message translates to:
  /// **'New arrival {time}'**
  String scheduleNewArrival(String time);

  /// No description provided for @earningsOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'On its way to you'**
  String get earningsOnTheWay;

  /// No description provided for @earningsPaidSoFar.
  ///
  /// In en, this message translates to:
  /// **'Paid to you so far'**
  String get earningsPaidSoFar;

  /// No description provided for @earningsLineComing.
  ///
  /// In en, this message translates to:
  /// **'{amount} being sent'**
  String earningsLineComing(String amount);

  /// No description provided for @earningsLineProtected.
  ///
  /// In en, this message translates to:
  /// **'{amount} after the 48 hours'**
  String earningsLineProtected(String amount);

  /// No description provided for @earningsDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Your deliveries'**
  String get earningsDeliveries;

  /// No description provided for @earningsHowPaid.
  ///
  /// In en, this message translates to:
  /// **'How I get paid'**
  String get earningsHowPaid;

  /// No description provided for @earningsHeldUntil.
  ///
  /// In en, this message translates to:
  /// **'Held until {day}'**
  String earningsHeldUntil(String day);

  /// No description provided for @earningsPaidOn.
  ///
  /// In en, this message translates to:
  /// **'Paid {day}'**
  String earningsPaidOn(String day);

  /// No description provided for @earningsSentOn.
  ///
  /// In en, this message translates to:
  /// **'Sent {day}'**
  String earningsSentOn(String day);

  /// No description provided for @earningsNeedsCcp.
  ///
  /// In en, this message translates to:
  /// **'Needs a CCP account'**
  String get earningsNeedsCcp;

  /// No description provided for @payoutCurrencyEur.
  ///
  /// In en, this message translates to:
  /// **'Euros'**
  String get payoutCurrencyEur;

  /// No description provided for @payoutCurrencyDzd.
  ///
  /// In en, this message translates to:
  /// **'Dinars'**
  String get payoutCurrencyDzd;

  /// No description provided for @payoutEurViaStripe.
  ///
  /// In en, this message translates to:
  /// **'Stripe'**
  String get payoutEurViaStripe;

  /// No description provided for @payoutEurViaBank.
  ///
  /// In en, this message translates to:
  /// **'Bank transfer'**
  String get payoutEurViaBank;

  /// No description provided for @payoutAccountIn.
  ///
  /// In en, this message translates to:
  /// **'{way}, account in {country}'**
  String payoutAccountIn(String way, String country);

  /// No description provided for @payoutDzdVia.
  ///
  /// In en, this message translates to:
  /// **'CCP, for an account in Algeria'**
  String get payoutDzdVia;

  /// No description provided for @payoutMethodReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get payoutMethodReady;

  /// No description provided for @payoutMethodNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Not set up'**
  String get payoutMethodNotSetUp;

  /// No description provided for @payoutMethodChecking.
  ///
  /// In en, this message translates to:
  /// **'Being checked'**
  String get payoutMethodChecking;

  /// No description provided for @payoutMethodAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs a fix'**
  String get payoutMethodAttention;

  /// No description provided for @payoutMethodOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get payoutMethodOff;

  /// No description provided for @payoutMoneyWaiting.
  ///
  /// In en, this message translates to:
  /// **'{amount} is waiting for you'**
  String payoutMoneyWaiting(String amount);

  /// No description provided for @payoutMoneyWaitingCcp.
  ///
  /// In en, this message translates to:
  /// **'Add your CCP account to get it.'**
  String get payoutMoneyWaitingCcp;

  /// No description provided for @payoutMoneyWaitingEur.
  ///
  /// In en, this message translates to:
  /// **'Set up your account to get it.'**
  String get payoutMoneyWaitingEur;

  /// No description provided for @payoutMethodMore.
  ///
  /// In en, this message translates to:
  /// **'Show account details'**
  String get payoutMethodMore;

  /// No description provided for @collectPhotoFrom.
  ///
  /// In en, this message translates to:
  /// **'{name}’s photo'**
  String collectPhotoFrom(String name);

  /// No description provided for @collectPhotoProtects.
  ///
  /// In en, this message translates to:
  /// **'This photo protects you at customs and in a dispute.'**
  String get collectPhotoProtects;

  /// No description provided for @homeLookTravelers.
  ///
  /// In en, this message translates to:
  /// **'Find travelers'**
  String get homeLookTravelers;

  /// No description provided for @homeLookTravelersHint.
  ///
  /// In en, this message translates to:
  /// **'See who is leaving soon'**
  String get homeLookTravelersHint;

  /// No description provided for @homeLookTravelersFits.
  ///
  /// In en, this message translates to:
  /// **'Some fit your parcel'**
  String get homeLookTravelersFits;

  /// No description provided for @homeLookParcels.
  ///
  /// In en, this message translates to:
  /// **'Find parcels'**
  String get homeLookParcels;

  /// No description provided for @homeLookParcelsHint.
  ///
  /// In en, this message translates to:
  /// **'See what you could carry'**
  String get homeLookParcelsHint;

  /// No description provided for @homeLookParcelsFits.
  ///
  /// In en, this message translates to:
  /// **'Some fit your trip'**
  String get homeLookParcelsFits;

  /// No description provided for @browseForParcels.
  ///
  /// In en, this message translates to:
  /// **'For your parcels'**
  String get browseForParcels;

  /// No description provided for @browseForTrips.
  ///
  /// In en, this message translates to:
  /// **'For your trips'**
  String get browseForTrips;

  /// No description provided for @browseAllTravelers.
  ///
  /// In en, this message translates to:
  /// **'All travelers'**
  String get browseAllTravelers;

  /// No description provided for @browseAllParcels.
  ///
  /// In en, this message translates to:
  /// **'All parcels'**
  String get browseAllParcels;

  /// No description provided for @browseTravelersFit.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 traveler can take it} other{{count} travelers can take it}}'**
  String browseTravelersFit(int count);

  /// No description provided for @browseParcelsFit.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 parcel fits} other{{count} parcels fit}}'**
  String browseParcelsFit(int count);

  /// No description provided for @tripPersonGoing.
  ///
  /// In en, this message translates to:
  /// **'{name} is going to {city}'**
  String tripPersonGoing(String name, String city);

  /// No description provided for @browseTravelersFitMany.
  ///
  /// In en, this message translates to:
  /// **'Several travelers can take it'**
  String get browseTravelersFitMany;

  /// No description provided for @browseParcelsFitMany.
  ///
  /// In en, this message translates to:
  /// **'Several parcels fit'**
  String get browseParcelsFitMany;

  /// No description provided for @pushAskTitle.
  ///
  /// In en, this message translates to:
  /// **'Know when it moves'**
  String get pushAskTitle;

  /// No description provided for @pushAskBody.
  ///
  /// In en, this message translates to:
  /// **'This phone is silent right now.'**
  String get pushAskBody;

  /// No description provided for @pushAskSampleTitle.
  ///
  /// In en, this message translates to:
  /// **'Karim is in Paris'**
  String get pushAskSampleTitle;

  /// No description provided for @pushAskSampleBody.
  ///
  /// In en, this message translates to:
  /// **'Next, Nadia collects your T-shirts.'**
  String get pushAskSampleBody;

  /// No description provided for @pushAskParcel.
  ///
  /// In en, this message translates to:
  /// **'Your parcel'**
  String get pushAskParcel;

  /// No description provided for @pushAskParcelBody.
  ///
  /// In en, this message translates to:
  /// **'Picked up, landed, delivered'**
  String get pushAskParcelBody;

  /// No description provided for @pushAskMessagesBody.
  ///
  /// In en, this message translates to:
  /// **'When someone writes to you'**
  String get pushAskMessagesBody;

  /// No description provided for @pushAskMoney.
  ///
  /// In en, this message translates to:
  /// **'Money and safety'**
  String get pushAskMoney;

  /// No description provided for @pushAskMoneyBody.
  ///
  /// In en, this message translates to:
  /// **'Always on'**
  String get pushAskMoneyBody;

  /// No description provided for @pushAskOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get pushAskOn;

  /// No description provided for @supportTitle.
  ///
  /// In en, this message translates to:
  /// **'Wassla Support'**
  String get supportTitle;

  /// No description provided for @supportVerifiedLabel.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get supportVerifiedLabel;

  /// No description provided for @supportRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'A question? Write to us.'**
  String get supportRowSubtitle;

  /// No description provided for @supportHours.
  ///
  /// In en, this message translates to:
  /// **'Answers every day, 9:00 to 22:00'**
  String get supportHours;

  /// No description provided for @supportHoursAlgeria.
  ///
  /// In en, this message translates to:
  /// **'Every day, 9:00 to 22:00 (Algeria)'**
  String get supportHoursAlgeria;

  /// No description provided for @supportDisputeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'About your dispute, {title}'**
  String supportDisputeSubtitle(String title);

  /// No description provided for @supportGreeting.
  ///
  /// In en, this message translates to:
  /// **'Hello {name}! Tell us what’s wrong. A photo helps too.'**
  String supportGreeting(String name);

  /// No description provided for @supportGreetingNoName.
  ///
  /// In en, this message translates to:
  /// **'Hello! Tell us what’s wrong. A photo helps too.'**
  String get supportGreetingNoName;

  /// No description provided for @supportAboutDeliveryPrompt.
  ///
  /// In en, this message translates to:
  /// **'Is it about one of these?'**
  String get supportAboutDeliveryPrompt;

  /// No description provided for @supportSomethingElse.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get supportSomethingElse;

  /// No description provided for @supportSeeMore.
  ///
  /// In en, this message translates to:
  /// **'See more'**
  String get supportSeeMore;

  /// No description provided for @supportDealOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'On its way with {name}'**
  String supportDealOnTheWay(String name);

  /// No description provided for @supportDealYouCarry.
  ///
  /// In en, this message translates to:
  /// **'You carry it for {name}'**
  String supportDealYouCarry(String name);

  /// No description provided for @supportDealDeliveredWith.
  ///
  /// In en, this message translates to:
  /// **'Delivered with {name}'**
  String supportDealDeliveredWith(String name);

  /// No description provided for @supportDealDeliveredFor.
  ///
  /// In en, this message translates to:
  /// **'Delivered for {name}'**
  String supportDealDeliveredFor(String name);

  /// No description provided for @supportAttached.
  ///
  /// In en, this message translates to:
  /// **'Already attached'**
  String get supportAttached;

  /// No description provided for @supportRemoveDelivery.
  ///
  /// In en, this message translates to:
  /// **'Remove delivery'**
  String get supportRemoveDelivery;

  /// No description provided for @supportAboutDelivery.
  ///
  /// In en, this message translates to:
  /// **'About a delivery?'**
  String get supportAboutDelivery;

  /// No description provided for @supportRoute.
  ///
  /// In en, this message translates to:
  /// **'{from} → {to}'**
  String supportRoute(String from, String to);

  /// No description provided for @supportDeliveryLabel.
  ///
  /// In en, this message translates to:
  /// **'{title}, {route}'**
  String supportDeliveryLabel(String title, String route);

  /// No description provided for @supportStateReceivedTitle.
  ///
  /// In en, this message translates to:
  /// **'We got your message'**
  String get supportStateReceivedTitle;

  /// No description provided for @supportStateTodayBody.
  ///
  /// In en, this message translates to:
  /// **'We’ll answer today. You can close the app, we’ll notify you.'**
  String get supportStateTodayBody;

  /// No description provided for @supportStateTomorrowBody.
  ///
  /// In en, this message translates to:
  /// **'We’ll answer tomorrow. You can close the app, we’ll notify you.'**
  String get supportStateTomorrowBody;

  /// No description provided for @supportStateClosedTitle.
  ///
  /// In en, this message translates to:
  /// **'We’re back at 9:00'**
  String get supportStateClosedTitle;

  /// No description provided for @supportStateClosedBody.
  ///
  /// In en, this message translates to:
  /// **'Your message is first in line. We’ll notify you when we answer.'**
  String get supportStateClosedBody;

  /// No description provided for @supportStateLateTitle.
  ///
  /// In en, this message translates to:
  /// **'Sorry, this is taking longer'**
  String get supportStateLateTitle;

  /// No description provided for @supportStateLateBody.
  ///
  /// In en, this message translates to:
  /// **'You’re still in line, no need to write again. We’ll notify you.'**
  String get supportStateLateBody;

  /// No description provided for @supportDisputeTitle.
  ///
  /// In en, this message translates to:
  /// **'Damaged or missing?'**
  String get supportDisputeTitle;

  /// No description provided for @supportDisputeBody.
  ///
  /// In en, this message translates to:
  /// **'Open a dispute to pause {name}’s payment. Possible until {deadline}.'**
  String supportDisputeBody(String name, String deadline);

  /// No description provided for @supportDisputeBodyNoDeadline.
  ///
  /// In en, this message translates to:
  /// **'Open a dispute to pause {name}’s payment.'**
  String supportDisputeBodyNoDeadline(String name);

  /// No description provided for @supportPrivateBanner.
  ///
  /// In en, this message translates to:
  /// **'Private. {name} can’t see this chat.'**
  String supportPrivateBanner(String name);

  /// No description provided for @supportEvidenceTitle.
  ///
  /// In en, this message translates to:
  /// **'Add this photo to the evidence?'**
  String get supportEvidenceTitle;

  /// No description provided for @supportEvidenceBody.
  ///
  /// In en, this message translates to:
  /// **'{name} will see the photo, not your messages.'**
  String supportEvidenceBody(String name);

  /// No description provided for @supportEvidenceAdd.
  ///
  /// In en, this message translates to:
  /// **'Add it to the evidence'**
  String get supportEvidenceAdd;

  /// No description provided for @supportEvidenceKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep it private'**
  String get supportEvidenceKeep;

  /// No description provided for @supportEvidenceAdded.
  ///
  /// In en, this message translates to:
  /// **'Added to the evidence'**
  String get supportEvidenceAdded;

  /// No description provided for @supportEvidenceDeclined.
  ///
  /// In en, this message translates to:
  /// **'Kept private'**
  String get supportEvidenceDeclined;

  /// No description provided for @supportEvidenceDecided.
  ///
  /// In en, this message translates to:
  /// **'A decision was already made for this photo.'**
  String get supportEvidenceDecided;

  /// No description provided for @supportEvidenceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This photo can’t be added to the evidence.'**
  String get supportEvidenceUnavailable;

  /// No description provided for @supportPhotoUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The photo couldn’t be sent right now. Try again.'**
  String get supportPhotoUnavailable;

  /// No description provided for @supportMessageTooLong.
  ///
  /// In en, this message translates to:
  /// **'This message is too long.'**
  String get supportMessageTooLong;

  /// No description provided for @supportDeliveryUnknown.
  ///
  /// In en, this message translates to:
  /// **'That delivery is no longer available.'**
  String get supportDeliveryUnknown;

  /// No description provided for @supportIdempotencyConflict.
  ///
  /// In en, this message translates to:
  /// **'This message was already sent with different content.'**
  String get supportIdempotencyConflict;

  /// No description provided for @supportSolved.
  ///
  /// In en, this message translates to:
  /// **'Solved'**
  String get supportSolved;

  /// No description provided for @supportSolvedHint.
  ///
  /// In en, this message translates to:
  /// **'Not fixed? Just write again.'**
  String get supportSolvedHint;

  /// No description provided for @supportBtnAddEvidence.
  ///
  /// In en, this message translates to:
  /// **'Add a photo to the evidence'**
  String get supportBtnAddEvidence;

  /// No description provided for @supportBtnOpenDelivery.
  ///
  /// In en, this message translates to:
  /// **'Open the delivery'**
  String get supportBtnOpenDelivery;

  /// No description provided for @supportSafetyNote.
  ///
  /// In en, this message translates to:
  /// **'Wassla never asks for your secret code.'**
  String get supportSafetyNote;

  /// No description provided for @supportOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Please write to us by email'**
  String get supportOffTitle;

  /// No description provided for @supportOffBody.
  ///
  /// In en, this message translates to:
  /// **'The chat is closed for now. Your history stays here.'**
  String get supportOffBody;

  /// No description provided for @supportEmailAction.
  ///
  /// In en, this message translates to:
  /// **'Email us'**
  String get supportEmailAction;

  /// No description provided for @supportOtherPerson.
  ///
  /// In en, this message translates to:
  /// **'The other person'**
  String get supportOtherPerson;

  /// No description provided for @supportWriteTitle.
  ///
  /// In en, this message translates to:
  /// **'Write to Wassla Support'**
  String get supportWriteTitle;

  /// No description provided for @supportDeliveryAttached.
  ///
  /// In en, this message translates to:
  /// **'Your delivery is attached'**
  String get supportDeliveryAttached;

  /// No description provided for @supportOnlyWeRead.
  ///
  /// In en, this message translates to:
  /// **'Only we read it. {name} doesn\'t.'**
  String supportOnlyWeRead(String name);

  /// No description provided for @chatStaffCanReadTitle.
  ///
  /// In en, this message translates to:
  /// **'Wassla can read this chat'**
  String get chatStaffCanReadTitle;

  /// No description provided for @chatStaffCanReadBody.
  ///
  /// In en, this message translates to:
  /// **'Only this chat, and only while the dispute is open. {name} sees this notice too.'**
  String chatStaffCanReadBody(String name);

  /// No description provided for @disputeChatReadNotice.
  ///
  /// In en, this message translates to:
  /// **'While the dispute is open, Wassla can read your chat with {name}.'**
  String disputeChatReadNotice(String name);

  /// No description provided for @nameReserved.
  ///
  /// In en, this message translates to:
  /// **'This name can\'t be used. Please use your own name.'**
  String get nameReserved;

  /// No description provided for @findTravelersAsAsked.
  ///
  /// In en, this message translates to:
  /// **'{route}, as you asked.'**
  String findTravelersAsAsked(String route);

  /// No description provided for @findTravelersNewOnWassla.
  ///
  /// In en, this message translates to:
  /// **'New on Wassla'**
  String get findTravelersNewOnWassla;

  /// No description provided for @findTravelersCanTakeItTo.
  ///
  /// In en, this message translates to:
  /// **'{name} can take it to {city}'**
  String findTravelersCanTakeItTo(String name, String city);

  /// No description provided for @findTravelersCanTakeItFrom.
  ///
  /// In en, this message translates to:
  /// **'{name} can take it from {city}'**
  String findTravelersCanTakeItFrom(String name, String city);

  /// No description provided for @findTravelersCanTakeItOtherDates.
  ///
  /// In en, this message translates to:
  /// **'{name} can take it on other dates'**
  String findTravelersCanTakeItOtherDates(String name);

  /// No description provided for @findTravelersCanTakeItChanges.
  ///
  /// In en, this message translates to:
  /// **'{name} can take it with changes'**
  String findTravelersCanTakeItChanges(String name);

  /// No description provided for @findTravelersNoOneToYet.
  ///
  /// In en, this message translates to:
  /// **'No one goes to {city} yet.'**
  String findTravelersNoOneToYet(String city);

  /// No description provided for @findTravelersNoOneFitsYet.
  ///
  /// In en, this message translates to:
  /// **'No one fits exactly yet.'**
  String get findTravelersNoOneFitsYet;

  /// No description provided for @findTravelersToAnotherCity.
  ///
  /// In en, this message translates to:
  /// **'To another city'**
  String get findTravelersToAnotherCity;

  /// No description provided for @findTravelersWithChanges.
  ///
  /// In en, this message translates to:
  /// **'With changes'**
  String get findTravelersWithChanges;

  /// No description provided for @partialNotTitle.
  ///
  /// In en, this message translates to:
  /// **'{newCity}, not {oldCity}'**
  String partialNotTitle(String newCity, String oldCity);

  /// No description provided for @partialDeliveryApart.
  ///
  /// In en, this message translates to:
  /// **'{km} km apart. Your recipient collects it in {city}.'**
  String partialDeliveryApart(int km, String city);

  /// No description provided for @partialPickupApart.
  ///
  /// In en, this message translates to:
  /// **'{km} km apart. You hand it over in {city}.'**
  String partialPickupApart(int km, String city);

  /// No description provided for @findTravelersUpdateCaption.
  ///
  /// In en, this message translates to:
  /// **'Same price. {name} still has to say yes.'**
  String findTravelersUpdateCaption(String name);

  /// No description provided for @findTravelersOrWait.
  ///
  /// In en, this message translates to:
  /// **'Or wait for {city}'**
  String findTravelersOrWait(String city);

  /// No description provided for @findTravelersOrWaitBody.
  ///
  /// In en, this message translates to:
  /// **'We tell you when someone fits'**
  String get findTravelersOrWaitBody;

  /// No description provided for @findTravelersNobodyTitle.
  ///
  /// In en, this message translates to:
  /// **'No traveler yet'**
  String get findTravelersNobodyTitle;

  /// No description provided for @findTravelersNobodySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your parcel is posted. Nothing to do.'**
  String get findTravelersNobodySubtitle;

  /// No description provided for @findTravelersByDate.
  ///
  /// In en, this message translates to:
  /// **'by {date}'**
  String findTravelersByDate(String date);

  /// No description provided for @findTravelersAlertTitle.
  ///
  /// In en, this message translates to:
  /// **'Tell me if someone fits'**
  String get findTravelersAlertTitle;

  /// No description provided for @findTravelersAlertBody.
  ///
  /// In en, this message translates to:
  /// **'On this phone'**
  String get findTravelersAlertBody;

  /// No description provided for @findTravelersMoreTimeTitle.
  ///
  /// In en, this message translates to:
  /// **'Give it more time'**
  String get findTravelersMoreTimeTitle;

  /// No description provided for @findTravelersMoreTimeBody.
  ///
  /// In en, this message translates to:
  /// **'Later date, same price'**
  String get findTravelersMoreTimeBody;

  /// No description provided for @findTravelersRefundHint.
  ///
  /// In en, this message translates to:
  /// **'No one by {date}? Add time, or get all your money back.'**
  String findTravelersRefundHint(String date);

  /// No description provided for @findTravelersRefundHintNoDate.
  ///
  /// In en, this message translates to:
  /// **'No one yet? Add time, or get all your money back.'**
  String get findTravelersRefundHintNoDate;

  /// No description provided for @offerAgreeWhereWhen.
  ///
  /// In en, this message translates to:
  /// **'Now agree where and when to meet.'**
  String get offerAgreeWhereWhen;

  /// No description provided for @chatWith.
  ///
  /// In en, this message translates to:
  /// **'Chat with {name}'**
  String chatWith(String name);

  /// No description provided for @offerSeeDelivery.
  ///
  /// In en, this message translates to:
  /// **'See the delivery'**
  String get offerSeeDelivery;

  /// No description provided for @readyWithSender.
  ///
  /// In en, this message translates to:
  /// **'I’m with {name}, show my code'**
  String readyWithSender(String name);

  /// No description provided for @readyWithTraveler.
  ///
  /// In en, this message translates to:
  /// **'I’m with {name}, check the parcel'**
  String readyWithTraveler(String name);

  /// No description provided for @dealChatPill.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get dealChatPill;

  /// No description provided for @recipientStepEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'We email them a secret code'**
  String get recipientStepEmailTitle;

  /// No description provided for @recipientStepEmailBody.
  ///
  /// In en, this message translates to:
  /// **'30 minutes after {name} picks it up.'**
  String recipientStepEmailBody(String name);

  /// No description provided for @recipientStepCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'They check the parcel'**
  String get recipientStepCheckTitle;

  /// No description provided for @recipientStepCheckBody.
  ///
  /// In en, this message translates to:
  /// **'Then they give {name} the code.'**
  String recipientStepCheckBody(String name);

  /// No description provided for @recipientStepTypeTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} types the code'**
  String recipientStepTypeTitle(String name);

  /// No description provided for @recipientStepTypeBody.
  ///
  /// In en, this message translates to:
  /// **'Only then, {name} hands it over.'**
  String recipientStepTypeBody(String name);

  /// No description provided for @recipientNeverGiveToTraveler.
  ///
  /// In en, this message translates to:
  /// **'You see the code too, but never give it to {name}. With it, {name} could be paid without delivering.'**
  String recipientNeverGiveToTraveler(String name);

  /// No description provided for @deliveryKeepParcelTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep the parcel for now'**
  String get deliveryKeepParcelTitle;

  /// No description provided for @deliveryKeepParcelBody.
  ///
  /// In en, this message translates to:
  /// **'Give it only when the code is accepted.'**
  String get deliveryKeepParcelBody;

  /// No description provided for @deliveryStepCheck.
  ///
  /// In en, this message translates to:
  /// **'Let {name} check the parcel'**
  String deliveryStepCheck(String name);

  /// No description provided for @deliveryStepType.
  ///
  /// In en, this message translates to:
  /// **'Type the code {name} got by email'**
  String deliveryStepType(String name);

  /// No description provided for @deliveryStepGive.
  ///
  /// In en, this message translates to:
  /// **'Code accepted? Give the parcel'**
  String get deliveryStepGive;

  /// No description provided for @codeAcceptedTitle.
  ///
  /// In en, this message translates to:
  /// **'Code accepted'**
  String get codeAcceptedTitle;

  /// No description provided for @codeAcceptedGive.
  ///
  /// In en, this message translates to:
  /// **'Now give the parcel to {name}.'**
  String codeAcceptedGive(String name);

  /// No description provided for @homeCardOf.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String homeCardOf(int current, int total);

  /// No description provided for @homeParcelTo.
  ///
  /// In en, this message translates to:
  /// **'{parcel} to {city}'**
  String homeParcelTo(String parcel, String city);

  /// No description provided for @homeMustArriveBy.
  ///
  /// In en, this message translates to:
  /// **'Must arrive by {day}'**
  String homeMustArriveBy(String day);

  /// No description provided for @homeTripFlies.
  ///
  /// In en, this message translates to:
  /// **'{name} flies today at {time}'**
  String homeTripFlies(String name, String time);

  /// No description provided for @homeTripFliesOn.
  ///
  /// In en, this message translates to:
  /// **'{name} flies on {day} at {time}'**
  String homeTripFliesOn(String name, String day, String time);

  /// No description provided for @homeNoParcelYet.
  ///
  /// In en, this message translates to:
  /// **'No parcel yet'**
  String get homeNoParcelYet;

  /// No description provided for @homeFindOne.
  ///
  /// In en, this message translates to:
  /// **'Find one'**
  String get homeFindOne;

  /// No description provided for @homeLookAction.
  ///
  /// In en, this message translates to:
  /// **'Look'**
  String get homeLookAction;

  /// No description provided for @homeSeeAction.
  ///
  /// In en, this message translates to:
  /// **'See'**
  String get homeSeeAction;

  /// No description provided for @homeAgreeATime.
  ///
  /// In en, this message translates to:
  /// **'Agree a time'**
  String get homeAgreeATime;

  /// No description provided for @homeTravelersFit.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 traveler fits} other{{count} travelers fit}}'**
  String homeTravelersFit(int count);

  /// No description provided for @homeTravelersFitMany.
  ///
  /// In en, this message translates to:
  /// **'Several travelers fit'**
  String get homeTravelersFitMany;

  /// No description provided for @nextActionCheckNewPhoto.
  ///
  /// In en, this message translates to:
  /// **'Check the new photo'**
  String get nextActionCheckNewPhoto;

  /// No description provided for @situationNewPhoto.
  ///
  /// In en, this message translates to:
  /// **'A new photo was taken'**
  String get situationNewPhoto;

  /// No description provided for @situationNewPhotoNamed.
  ///
  /// In en, this message translates to:
  /// **'{name} took a new photo'**
  String situationNewPhotoNamed(String name);

  /// No description provided for @differentParcelSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'It’s different. What do you want to do?'**
  String get differentParcelSheetTitle;

  /// No description provided for @differentParcelTakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Take it anyway'**
  String get differentParcelTakeTitle;

  /// No description provided for @differentParcelTakeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'New photo, then {name} confirms'**
  String differentParcelTakeSubtitle(String name);

  /// No description provided for @differentParcelRefuseTitle.
  ///
  /// In en, this message translates to:
  /// **'Refuse it'**
  String get differentParcelRefuseTitle;

  /// No description provided for @differentParcelRefuseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Leave the parcel with {name}'**
  String differentParcelRefuseSubtitle(String name);

  /// No description provided for @differentParcelWarning.
  ///
  /// In en, this message translates to:
  /// **'Never take something forbidden, or a parcel you can’t open and look inside.'**
  String get differentParcelWarning;

  /// No description provided for @takeDifferentTitle.
  ///
  /// In en, this message translates to:
  /// **'What are you taking?'**
  String get takeDifferentTitle;

  /// No description provided for @takeDifferentTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get takeDifferentTakePhoto;

  /// No description provided for @takeDifferentRetakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Tap to retake photo'**
  String get takeDifferentRetakePhoto;

  /// No description provided for @takeDifferentYourPhotoAt.
  ///
  /// In en, this message translates to:
  /// **'Your photo, {time}'**
  String takeDifferentYourPhotoAt(String time);

  /// No description provided for @takeDifferentWhatsDifferent.
  ///
  /// In en, this message translates to:
  /// **'What’s different?'**
  String get takeDifferentWhatsDifferent;

  /// No description provided for @takeDifferentChipPackaging.
  ///
  /// In en, this message translates to:
  /// **'Packaging'**
  String get takeDifferentChipPackaging;

  /// No description provided for @takeDifferentChipItems.
  ///
  /// In en, this message translates to:
  /// **'Number of items'**
  String get takeDifferentChipItems;

  /// No description provided for @takeDifferentChipWeight.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get takeDifferentChipWeight;

  /// No description provided for @takeDifferentChipAnotherItem.
  ///
  /// In en, this message translates to:
  /// **'Another item'**
  String get takeDifferentChipAnotherItem;

  /// No description provided for @takeDifferentItemsLabel.
  ///
  /// In en, this message translates to:
  /// **'Items'**
  String get takeDifferentItemsLabel;

  /// No description provided for @takeDifferentWeightLabel.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get takeDifferentWeightLabel;

  /// No description provided for @takeDifferentCategoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Kind of item'**
  String get takeDifferentCategoryLabel;

  /// No description provided for @takeDifferentCategoryPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Choose what kind of item it is'**
  String get takeDifferentCategoryPlaceholder;

  /// No description provided for @takeDifferentAgreeLead.
  ///
  /// In en, this message translates to:
  /// **'I looked inside. I agree to carry this parcel as it is in my photo, and '**
  String get takeDifferentAgreeLead;

  /// No description provided for @takeDifferentAgreeBold.
  ///
  /// In en, this message translates to:
  /// **'I’m responsible for it until it’s delivered'**
  String get takeDifferentAgreeBold;

  /// No description provided for @takeDifferentAgreeEnd.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get takeDifferentAgreeEnd;

  /// No description provided for @takeDifferentSubmit.
  ///
  /// In en, this message translates to:
  /// **'Ask {name} to confirm'**
  String takeDifferentSubmit(String name);

  /// No description provided for @takeDifferentMissingPhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of the parcel first.'**
  String get takeDifferentMissingPhoto;

  /// No description provided for @takeDifferentMissingChange.
  ///
  /// In en, this message translates to:
  /// **'Select at least one thing that’s different.'**
  String get takeDifferentMissingChange;

  /// No description provided for @takeDifferentMissingItems.
  ///
  /// In en, this message translates to:
  /// **'Enter the number of items (1 to 999).'**
  String get takeDifferentMissingItems;

  /// No description provided for @takeDifferentMissingWeight.
  ///
  /// In en, this message translates to:
  /// **'Enter the parcel’s weight.'**
  String get takeDifferentMissingWeight;

  /// No description provided for @takeDifferentMissingCategory.
  ///
  /// In en, this message translates to:
  /// **'Choose what kind of item it is.'**
  String get takeDifferentMissingCategory;

  /// No description provided for @takeDifferentMissingAgree.
  ///
  /// In en, this message translates to:
  /// **'Tick the box to agree before sending.'**
  String get takeDifferentMissingAgree;

  /// No description provided for @takeDifferentErrorInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check what you entered and try again.'**
  String get takeDifferentErrorInvalid;

  /// No description provided for @takeDifferentErrorPhotoTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That photo is too large. Take it again and try once more.'**
  String get takeDifferentErrorPhotoTooLarge;

  /// No description provided for @takeDifferentErrorPhotoUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Photos could not be saved right now. Try again in a moment.'**
  String get takeDifferentErrorPhotoUnavailable;

  /// No description provided for @cannotTakeTitle.
  ///
  /// In en, this message translates to:
  /// **'You can’t take this one'**
  String get cannotTakeTitle;

  /// No description provided for @cannotTakeNeedsApproval.
  ///
  /// In en, this message translates to:
  /// **'This kind of item needs a check by Wassla before it travels. Leave it with {name}.'**
  String cannotTakeNeedsApproval(String name);

  /// No description provided for @cannotTakeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This kind of item is not allowed on this delivery. Leave it with {name}.'**
  String cannotTakeUnavailable(String name);

  /// No description provided for @cannotTakeTooHeavy.
  ///
  /// In en, this message translates to:
  /// **'This parcel is heavier than the {max} limit for this delivery. Leave it with {name}.'**
  String cannotTakeTooHeavy(String max, String name);

  /// No description provided for @cannotTakeTooHeavyGeneric.
  ///
  /// In en, this message translates to:
  /// **'This parcel is too heavy for this delivery. Leave it with {name}.'**
  String cannotTakeTooHeavyGeneric(String name);

  /// No description provided for @cannotTakeListTitle.
  ///
  /// In en, this message translates to:
  /// **'You can’t take'**
  String get cannotTakeListTitle;

  /// No description provided for @cannotTakeRuleForbidden.
  ///
  /// In en, this message translates to:
  /// **'Forbidden items'**
  String get cannotTakeRuleForbidden;

  /// No description provided for @cannotTakeRuleApproval.
  ///
  /// In en, this message translates to:
  /// **'Items Wassla must approve first'**
  String get cannotTakeRuleApproval;

  /// No description provided for @cannotTakeRuleWeight.
  ///
  /// In en, this message translates to:
  /// **'More than 1 kg heavier than posted'**
  String get cannotTakeRuleWeight;

  /// No description provided for @cannotTakeRefuseAction.
  ///
  /// In en, this message translates to:
  /// **'Refuse the parcel'**
  String get cannotTakeRefuseAction;

  /// No description provided for @waitingForPerson.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {name}'**
  String waitingForPerson(String name);

  /// No description provided for @waitingForPersonBody.
  ///
  /// In en, this message translates to:
  /// **'{name} is checking your photo on their phone. The code page opens by itself.'**
  String waitingForPersonBody(String name);

  /// No description provided for @waitingCodeLockedNote.
  ///
  /// In en, this message translates to:
  /// **'The pickup code doesn’t work until {name} says yes. Don’t leave with the parcel yet.'**
  String waitingCodeLockedNote(String name);

  /// No description provided for @waitingRefuseInstead.
  ///
  /// In en, this message translates to:
  /// **'Refuse it instead'**
  String get waitingRefuseInstead;

  /// No description provided for @differenceDeclinedNotice.
  ///
  /// In en, this message translates to:
  /// **'{name} said this is not their parcel. Refuse it, or take a new photo.'**
  String differenceDeclinedNotice(String name);

  /// No description provided for @confirmDifferenceTitle.
  ///
  /// In en, this message translates to:
  /// **'Is this your parcel?'**
  String get confirmDifferenceTitle;

  /// No description provided for @confirmDifferenceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{name} says it’s not the one in your photo, but will take it.'**
  String confirmDifferenceSubtitle(String name);

  /// No description provided for @confirmDifferenceYourPhoto.
  ///
  /// In en, this message translates to:
  /// **'Your photo'**
  String get confirmDifferenceYourPhoto;

  /// No description provided for @confirmDifferencePackagingChanged.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get confirmDifferencePackagingChanged;

  /// No description provided for @confirmDifferenceItemLabel.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get confirmDifferenceItemLabel;

  /// No description provided for @confirmDifferencePriceLabel.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get confirmDifferencePriceLabel;

  /// No description provided for @confirmDifferencePriceNoChange.
  ///
  /// In en, this message translates to:
  /// **'No change'**
  String get confirmDifferencePriceNoChange;

  /// No description provided for @differenceChangedA11y.
  ///
  /// In en, this message translates to:
  /// **'{label}: was {before}, now {after}'**
  String differenceChangedA11y(String label, String before, String after);

  /// No description provided for @confirmDifferenceCounts.
  ///
  /// In en, this message translates to:
  /// **'From now on, {name}’s photo is the one that counts.'**
  String confirmDifferenceCounts(String name);

  /// No description provided for @confirmDifferenceYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, show the pickup code'**
  String get confirmDifferenceYes;

  /// No description provided for @confirmDifferenceNo.
  ///
  /// In en, this message translates to:
  /// **'No, that’s wrong'**
  String get confirmDifferenceNo;

  /// No description provided for @confirmDifferenceWaitPhoto.
  ///
  /// In en, this message translates to:
  /// **'Wait for the new photo to load before confirming.'**
  String get confirmDifferenceWaitPhoto;

  /// No description provided for @confirmDifferenceClosedRefresh.
  ///
  /// In en, this message translates to:
  /// **'This changed meanwhile. Look at the latest state.'**
  String get confirmDifferenceClosedRefresh;

  /// No description provided for @confirmDifferenceDeclinedTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} has been told'**
  String confirmDifferenceDeclinedTitle(String name);

  /// No description provided for @confirmDifferenceDeclinedBody.
  ///
  /// In en, this message translates to:
  /// **'Bring the parcel in your photo so the pickup code works, or cancel the delivery.'**
  String get confirmDifferenceDeclinedBody;

  /// No description provided for @takenAsDifferentTitle.
  ///
  /// In en, this message translates to:
  /// **'Taken as different'**
  String get takenAsDifferentTitle;

  /// No description provided for @takenAsDifferentRowSubtitle.
  ///
  /// In en, this message translates to:
  /// **'See both photos and what changed'**
  String get takenAsDifferentRowSubtitle;

  /// No description provided for @takenAsDifferentBefore.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get takenAsDifferentBefore;

  /// No description provided for @takenAsDifferentAfter.
  ///
  /// In en, this message translates to:
  /// **'{name}, {time}'**
  String takenAsDifferentAfter(String name, String time);

  /// No description provided for @takenAsDifferentYouShort.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get takenAsDifferentYouShort;

  /// No description provided for @takenAsDifferentTravelerAgreed.
  ///
  /// In en, this message translates to:
  /// **'{name} took a new photo and agreed to carry it and be responsible'**
  String takenAsDifferentTravelerAgreed(String name);

  /// No description provided for @takenAsDifferentYouAgreed.
  ///
  /// In en, this message translates to:
  /// **'You took a new photo and agreed to carry it and be responsible'**
  String get takenAsDifferentYouAgreed;

  /// No description provided for @takenAsDifferentSenderConfirmed.
  ///
  /// In en, this message translates to:
  /// **'{name} confirmed it’s their parcel'**
  String takenAsDifferentSenderConfirmed(String name);

  /// No description provided for @takenAsDifferentYouConfirmed.
  ///
  /// In en, this message translates to:
  /// **'You confirmed it’s your parcel'**
  String get takenAsDifferentYouConfirmed;

  /// No description provided for @takenAsDifferentPickupEntered.
  ///
  /// In en, this message translates to:
  /// **'Pickup code entered'**
  String get takenAsDifferentPickupEntered;

  /// No description provided for @takenAsDifferentStaffNote.
  ///
  /// In en, this message translates to:
  /// **'Wassla staff see both photos and these times if there is a dispute.'**
  String get takenAsDifferentStaffNote;

  /// No description provided for @photoNoLongerKept.
  ///
  /// In en, this message translates to:
  /// **'This photo is no longer kept'**
  String get photoNoLongerKept;

  /// No description provided for @refuseParcelTitle.
  ///
  /// In en, this message translates to:
  /// **'Refuse the parcel'**
  String get refuseParcelTitle;

  /// No description provided for @refuseParcelSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Leave it with {name}. Don’t type the pickup code.'**
  String refuseParcelSubtitle(String name);

  /// No description provided for @refuseParcelWhy.
  ///
  /// In en, this message translates to:
  /// **'Why?'**
  String get refuseParcelWhy;

  /// No description provided for @refusalReasonAnotherItem.
  ///
  /// In en, this message translates to:
  /// **'It’s another item'**
  String get refusalReasonAnotherItem;

  /// No description provided for @refusalReasonTooBig.
  ///
  /// In en, this message translates to:
  /// **'Too big or heavy'**
  String get refusalReasonTooBig;

  /// No description provided for @refusalReasonForbidden.
  ///
  /// In en, this message translates to:
  /// **'Forbidden'**
  String get refusalReasonForbidden;

  /// No description provided for @refusalReasonCannotInspect.
  ///
  /// In en, this message translates to:
  /// **'I can’t look inside'**
  String get refusalReasonCannotInspect;

  /// No description provided for @refusalReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get refusalReasonOther;

  /// No description provided for @refuseParcelPhotoLabel.
  ///
  /// In en, this message translates to:
  /// **'Photo of the parcel'**
  String get refuseParcelPhotoLabel;

  /// No description provided for @refuseParcelPhotoCaption.
  ///
  /// In en, this message translates to:
  /// **'Only Wassla staff see it. It shows them that the parcel was different.'**
  String get refuseParcelPhotoCaption;

  /// No description provided for @refuseParcelNoPhotoNote.
  ///
  /// In en, this message translates to:
  /// **'Wassla can only pay you for coming if your photo shows the parcel was different.'**
  String get refuseParcelNoPhotoNote;

  /// No description provided for @refuseParcelNoteOptional.
  ///
  /// In en, this message translates to:
  /// **'Add a note (optional)'**
  String get refuseParcelNoteOptional;

  /// No description provided for @refuseParcelNoteRequired.
  ///
  /// In en, this message translates to:
  /// **'Add a note'**
  String get refuseParcelNoteRequired;

  /// No description provided for @refuseParcelNoteHint.
  ///
  /// In en, this message translates to:
  /// **'{name} can read it too.'**
  String refuseParcelNoteHint(String name);

  /// No description provided for @refuseParcelPickReason.
  ///
  /// In en, this message translates to:
  /// **'Choose a reason first.'**
  String get refuseParcelPickReason;

  /// No description provided for @refuseParcelOtherNeedsNote.
  ///
  /// In en, this message translates to:
  /// **'Write a short note explaining why.'**
  String get refuseParcelOtherNeedsNote;

  /// No description provided for @refuseParcelContinueWithoutPhoto.
  ///
  /// In en, this message translates to:
  /// **'Continue without photo'**
  String get refuseParcelContinueWithoutPhoto;

  /// No description provided for @refusedTravelerTitle.
  ///
  /// In en, this message translates to:
  /// **'You refused the parcel'**
  String get refusedTravelerTitle;

  /// No description provided for @refusedTravelerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{name} and Wassla have been told. The delivery is still open and nobody has been refunded.'**
  String refusedTravelerSubtitle(String name);

  /// No description provided for @refusedTravelerBringsTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} brings the right parcel'**
  String refusedTravelerBringsTitle(String name);

  /// No description provided for @refusedTravelerBringsBody.
  ///
  /// In en, this message translates to:
  /// **'Check it again. The same pickup code works.'**
  String get refusedTravelerBringsBody;

  /// No description provided for @refusedTravelerWasslaTitle.
  ///
  /// In en, this message translates to:
  /// **'Wassla checks your photo'**
  String get refusedTravelerWasslaTitle;

  /// No description provided for @refusedTravelerWasslaBody.
  ///
  /// In en, this message translates to:
  /// **'If the parcel was different, the delivery is cancelled and you get {amount} for coming.'**
  String refusedTravelerWasslaBody(String amount);

  /// No description provided for @refusedTravelerNoPhotoTitle.
  ///
  /// In en, this message translates to:
  /// **'No photo was sent'**
  String get refusedTravelerNoPhotoTitle;

  /// No description provided for @refusedTravelerNoPhotoBody.
  ///
  /// In en, this message translates to:
  /// **'Add a photo so Wassla can check it. Without one, you cannot be paid for coming.'**
  String get refusedTravelerNoPhotoBody;

  /// No description provided for @refusedAddPhotoAction.
  ///
  /// In en, this message translates to:
  /// **'Add a photo'**
  String get refusedAddPhotoAction;

  /// No description provided for @refusedTravelerCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Or you cancel'**
  String get refusedTravelerCancelTitle;

  /// No description provided for @refusedTravelerCancelFullRefund.
  ///
  /// In en, this message translates to:
  /// **'{name} gets a full refund and you are not paid. It is better to wait for Wassla’s check.'**
  String refusedTravelerCancelFullRefund(String name);

  /// No description provided for @refusedTravelerCancelGeneric.
  ///
  /// In en, this message translates to:
  /// **'Check the cancellation details before cancelling.'**
  String get refusedTravelerCancelGeneric;

  /// No description provided for @refusedSenderTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} refused the parcel'**
  String refusedSenderTitle(String name);

  /// No description provided for @refusedSenderSubtitleWithReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason, select, another_item{it’s another item} too_big{it’s too big or heavy} forbidden{it’s forbidden} cannot_inspect{it wasn’t possible to look inside} other{see the note below}}. You keep the parcel, and nothing has been refunded yet.'**
  String refusedSenderSubtitleWithReason(String reason);

  /// No description provided for @refusedSenderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'You keep the parcel, and nothing has been refunded yet.'**
  String get refusedSenderSubtitle;

  /// No description provided for @refusedSenderNoteFrom.
  ///
  /// In en, this message translates to:
  /// **'Note from {name}'**
  String refusedSenderNoteFrom(String name);

  /// No description provided for @refusedSenderBringTitle.
  ///
  /// In en, this message translates to:
  /// **'Bring the parcel in your photo'**
  String get refusedSenderBringTitle;

  /// No description provided for @refusedSenderBringBody.
  ///
  /// In en, this message translates to:
  /// **'{name} checks it again. Your pickup code still works.'**
  String refusedSenderBringBody(String name);

  /// No description provided for @refusedSenderCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Or cancel'**
  String get refusedSenderCancelTitle;

  /// No description provided for @refusedMoneyYouPaid.
  ///
  /// In en, this message translates to:
  /// **'You paid'**
  String get refusedMoneyYouPaid;

  /// No description provided for @refusedMoneyBackToYou.
  ///
  /// In en, this message translates to:
  /// **'Back to you'**
  String get refusedMoneyBackToYou;

  /// No description provided for @refusedMessagePerson.
  ///
  /// In en, this message translates to:
  /// **'Message {name}'**
  String refusedMessagePerson(String name);

  /// No description provided for @refusedCancelDelivery.
  ///
  /// In en, this message translates to:
  /// **'Cancel the delivery'**
  String get refusedCancelDelivery;

  /// No description provided for @refusedSeeWhatHappensNext.
  ///
  /// In en, this message translates to:
  /// **'See what happens next'**
  String get refusedSeeWhatHappensNext;

  /// Label for the total amount the sender has paid.
  ///
  /// In en, this message translates to:
  /// **'Total paid'**
  String get moneyTotalPaid;

  /// Label for the portion of the sender payment that is not refunded on a late cancellation.
  ///
  /// In en, this message translates to:
  /// **'Not refunded'**
  String get moneyNotRefunded;

  /// Shown to the traveler when a cancellation pays them compensation for coming.
  ///
  /// In en, this message translates to:
  /// **'You receive {amount} for coming.'**
  String cancelTravelerCompensation(String amount);

  /// Shown to the traveler when cancelling refunds the sender in full and pays the traveler nothing.
  ///
  /// In en, this message translates to:
  /// **'The sender gets a full refund and you are not paid.'**
  String get cancelTravelerFullRefund;

  /// Shown to the traveler when cancelling pays them nothing.
  ///
  /// In en, this message translates to:
  /// **'You are not paid for this delivery.'**
  String get cancelTravelerNoPay;

  /// Confirmation dialog title shown to the sender when accepting an offer.
  ///
  /// In en, this message translates to:
  /// **'Accept for {amount}?'**
  String offerAcceptSenderConfirmTitle(String amount);

  /// Confirmation dialog body shown to the sender when accepting an offer.
  ///
  /// In en, this message translates to:
  /// **'Once you accept, you can chat to arrange pickup.'**
  String get offerAcceptSenderBody;

  /// Plural currency word used inside a sentence.
  ///
  /// In en, this message translates to:
  /// **'{code, select, AED{dirhams} CAD{Canadian dollars} CHF{Swiss francs} CNY{yuan} GBP{pounds} MAD{dirhams} QAR{riyals} SAR{riyals} TRY{lira} USD{dollars} other{{code}}}'**
  String currencyWord(String code);

  /// An approximate local-currency amount.
  ///
  /// In en, this message translates to:
  /// **'about {amount}'**
  String moneyAbout(String amount);

  /// Screen reader announcement for an estimated local amount with canonical euros.
  ///
  /// In en, this message translates to:
  /// **'about {local}, {euros}'**
  String a11yMoneyEstimate(String local, String euros);

  /// Card payment rail name when the payer can pay in their own local currency.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get paymentProviderCard;

  /// Primary pay button label when Stripe takes the payer's local currency.
  ///
  /// In en, this message translates to:
  /// **'Pay by card'**
  String get paymentPayByCard;

  /// Line on the payment page when paying in a local currency.
  ///
  /// In en, this message translates to:
  /// **'The card page shows the exact amount in {currency}. It can differ a little. You can choose euros there too.'**
  String paymentCardExactAmount(String currency);

  /// Notice title on the payment page when the payer is in Algeria or Tunisia.
  ///
  /// In en, this message translates to:
  /// **'{country, select, DZ{You\'re in Algeria now} TN{You\'re in Tunisia now} other{}}'**
  String paymentPlaceNowTitle(String country);

  /// Notice body on the payment page when the payer is in Algeria or Tunisia.
  ///
  /// In en, this message translates to:
  /// **'{country, select, DZ{Payments made from Algeria are in euros.} TN{Payments made from Tunisia are in euros.} other{}}'**
  String paymentPlaceEurosBody(String country);

  /// Row title on a paid result showing the exact refund amount in the charged currency.
  ///
  /// In en, this message translates to:
  /// **'If you get a full refund'**
  String get payResultFullRefundTitle;

  /// Row subtitle on a paid result stating the exact refund amount in the charged currency.
  ///
  /// In en, this message translates to:
  /// **'You get {amount} back'**
  String payResultFullRefundBody(String amount);

  /// Subline under the local hero amount for a traveler paid manually in euros.
  ///
  /// In en, this message translates to:
  /// **'You\'re sent {amount}'**
  String earningsSentEuros(String amount);

  /// Note title on traveler money screen for manual euro bank transfers.
  ///
  /// In en, this message translates to:
  /// **'We send you euros'**
  String get earningsManualNoteTitle;

  /// Note body on traveler money screen for manual euro bank transfers.
  ///
  /// In en, this message translates to:
  /// **'Your bank changes them to {currency} at its own rate, so the amount can differ.'**
  String earningsManualNoteBody(String currency);

  /// Subline under the local hero amount for a traveler paid via Stripe in a non-euro currency.
  ///
  /// In en, this message translates to:
  /// **'From {amount}'**
  String earningsFromEuros(String amount);

  /// Note title on traveler money screen for Stripe accounts paid in a non-euro currency.
  ///
  /// In en, this message translates to:
  /// **'You\'re paid in {currency}'**
  String earningsStripeNoteTitle(String currency);

  /// Note body on traveler money screen for Stripe accounts paid in a non-euro currency.
  ///
  /// In en, this message translates to:
  /// **'Stripe changes the euros on the day we pay you, so the amount can move a little.'**
  String get earningsStripeNoteBody;
}

class _LDelegate extends LocalizationsDelegate<L> {
  const _LDelegate();

  @override
  Future<L> load(Locale locale) {
    return SynchronousFuture<L>(lookupL(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_LDelegate old) => false;
}

L lookupL(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return LAr();
    case 'en':
      return LEn();
    case 'fr':
      return LFr();
  }

  throw FlutterError(
    'L.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
