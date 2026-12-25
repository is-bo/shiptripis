// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class LAr extends L {
  LAr([String locale = 'ar']) : super(locale);

  @override
  String get payoutLegalCountryTitle => 'بلد حساب تحويل الأرباح';

  @override
  String get payoutLegalCountryBody =>
      'اختر البلد المسجّل فيه حسابك لدى Stripe قانونيًا.';

  @override
  String get appName => 'Wassla';

  @override
  String get actionContinue => 'متابعة';

  @override
  String get actionCancel => 'إلغاء';

  @override
  String get actionSave => 'حفظ';

  @override
  String get actionRetry => 'إعادة المحاولة';

  @override
  String get actionDone => 'تم';

  @override
  String get actionBack => 'رجوع';

  @override
  String get actionNext => 'التالي';

  @override
  String get actionConfirm => 'تأكيد';

  @override
  String get actionEdit => 'تعديل';

  @override
  String get actionCopy => 'نسخ';

  @override
  String get actionCopied => 'تم النسخ';

  @override
  String get actionRefresh => 'تحديث';

  @override
  String get actionGoBack => 'العودة';

  @override
  String get actionNotNow => 'ليس الآن';

  @override
  String get actionOpen => 'فتح';

  @override
  String get actionAdd => 'إضافة';

  @override
  String get actionSelect => 'اختيار';

  @override
  String get actionClear => 'مسح';

  @override
  String get actionStartOver => 'البدء من جديد';

  @override
  String get actionContactSupport => 'التواصل مع الدعم';

  @override
  String get navHome => 'الرئيسية';

  @override
  String get navNotifications => 'الإشعارات';

  @override
  String navNotificationsWithCount(int count) {
    return 'الإشعارات، $count غير مقروءة';
  }

  @override
  String get authSignIn => 'تسجيل الدخول';

  @override
  String get authSignUp => 'أنشئ حسابي';

  @override
  String get authSignOut => 'تسجيل الخروج';

  @override
  String get authEmail => 'البريد الإلكتروني';

  @override
  String get authPassword => 'كلمة المرور';

  @override
  String get authFullName => 'الاسم الكامل';

  @override
  String get authForgotPassword => 'نسيت كلمة المرور؟';

  @override
  String get authHaveAccount => 'لدي حساب بالفعل';

  @override
  String get authVerifyEmailTitle => 'أكّد بريدك الإلكتروني';

  @override
  String get authSignOutConfirmTitle => 'تسجيل الخروج؟';

  @override
  String get authSignOutConfirmBody =>
      'ستحتاج إلى تسجيل الدخول مرة أخرى لرؤية توصيلاتك.';

  @override
  String get validationRequired => 'هذا الحقل مطلوب';

  @override
  String get validationCodeSixDigits => 'يجب أن يتكون الرمز من 6 أرقام';

  @override
  String get validationCcpNumberDigits =>
      'يجب أن يحتوي رقم حساب CCP على رقم واحد إلى 10 رقمًا';

  @override
  String get validationCcpKeyDigits => 'يجب أن يتكون مفتاح CCP من رقمين بالضبط';

  @override
  String get validationRipDigits => 'يجب أن يتكون RIP من 20 رقمًا بالضبط';

  @override
  String get validationEmailInvalid => 'أدخل عنوان بريد إلكتروني صالحًا';

  @override
  String get validationPasswordTooShort => 'استخدم 8 أحرف على الأقل';

  @override
  String get validationNumberInvalid => 'أدخل رقمًا';

  @override
  String get validationMoneyPrecision => 'استخدم منزلتين عشريتين كحد أقصى';

  @override
  String get validationMustBePositive => 'أدخل رقمًا أكبر من صفر';

  @override
  String validationTooLong(int max) {
    return '$max حرفًا على الأكثر';
  }

  @override
  String get validationSelectOne => 'اختر واحدًا';

  @override
  String get validationDateInPast => 'اختر تاريخًا في المستقبل';

  @override
  String get validationDeadlineBeforeReady =>
      'يجب أن يكون آخر موعد للتسليم عند نهاية فترة الاستلام أو بعدها';

  @override
  String get stateOfflineTitle => 'أنت غير متصل بالإنترنت';

  @override
  String get stateOfflineBody => 'تحقق من اتصالك. سنُحمّل هذا فور عودتك.';

  @override
  String get stateTimeoutTitle => 'استغرق هذا وقتًا طويلاً';

  @override
  String get stateTimeoutBody =>
      'لم يستجب الخادم في الوقت المحدد. لم يُفقد أي شيء — أعد المحاولة.';

  @override
  String get stateServerErrorTitle => 'حدث خطأ من جانبنا';

  @override
  String get stateServerErrorBody => 'هذا ليس خطأك. أعد المحاولة بعد قليل.';

  @override
  String get stateMaintenanceTitle => 'يجري تحديث Wassla';

  @override
  String get stateMaintenanceBody =>
      'سيعود خلال دقائق قليلة. لم يُفقد أي شيء: أعد المحاولة بعد قليل.';

  @override
  String get stateNotFoundTitle => 'غير موجود';

  @override
  String get stateNotFoundBody =>
      'ربما تمت إزالة هذا، أو أنه لم يكن مخصصًا لك أصلاً.';

  @override
  String get stateForbiddenTitle => 'لا يمكنك فعل ذلك هنا';

  @override
  String get stateForbiddenBody => 'لا يملك حسابك صلاحية الوصول إلى هذا.';

  @override
  String get stateSessionExpiredTitle => 'يُرجى تسجيل الدخول مرة أخرى';

  @override
  String get stateSessionExpiredBody =>
      'انتهت جلستك. سجّل الدخول لمتابعة ما كنت تفعله.';

  @override
  String get stateRateLimitedTitle => 'عدد كبير جدًا من المحاولات';

  @override
  String get stateRateLimitedBody => 'انتظر قليلاً قبل إعادة المحاولة.';

  @override
  String get stateUnexpectedTitle => 'حدث أمر غير متوقع';

  @override
  String get stateUnexpectedBody =>
      'لم نتمكن من إتمام ذلك. أعد المحاولة، وأخبرنا إذا استمر حدوث هذا.';

  @override
  String get notFoundTitle => 'هذه الصفحة لم تعد موجودة';

  @override
  String get notFoundBody => 'ربما يكون الرابط قديمًا.';

  @override
  String get notFoundGoHome => 'الذهاب إلى الرئيسية';

  @override
  String get stateSessionNotSavedTitle => 'تعذّر على هذا الهاتف حفظ ذلك';

  @override
  String get stateSessionNotSavedBody =>
      'لم يتغيّر شيء. أعد المحاولة، وأعد تشغيل هاتفك إذا استمر ذلك.';

  @override
  String get stateAppOutdatedTitle => 'هذا الإصدار قديم';

  @override
  String get stateAppOutdatedBody =>
      'حدّث Wassla للمتابعة. لم يعد هذا الجزء من التطبيق يعمل مع هذا الإصدار.';

  @override
  String get staleTitle => 'تغيّر هذا';

  @override
  String get staleTryAgain => 'أعد تحميل هذه الشاشة ثم حاول مجددًا.';

  @override
  String get staleRequestNotOpen => 'لم يعد هذا الطلب مفتوحًا.';

  @override
  String get staleRequestAlreadyMatched =>
      'تمت مطابقة هذا الطلب بالفعل مع مسافر.';

  @override
  String get staleJourneyNotActive => 'لم تعد هذه الرحلة نشطة.';

  @override
  String get staleOfferNotPending => 'تمت الإجابة على هذا العرض بالفعل.';

  @override
  String get staleMatchNotPending => 'لم تعد هذه المطابقة بانتظار أحد.';

  @override
  String get staleCapacityExceeded => 'لم تعد هناك مساحة كافية في هذه الرحلة.';

  @override
  String get staleRouteChanged => 'تغيّرت تفاصيل المسار. لقد حدّثنا السعر.';

  @override
  String get staleKycInvalid =>
      'يحتاج التحقق من هويتك إلى الانتباه قبل أن تتمكن من فعل هذا.';

  @override
  String get staleTicketInvalid =>
      'تحتاج تذكرة في هذه الرحلة إلى الانتباه قبل أن تتمكن من المطابقة.';

  @override
  String get staleReservationExpired => 'انتهت صلاحية المساحة المحجوزة لك.';

  @override
  String get staleDealClosed => 'أُغلقت هذه الصفقة.';

  @override
  String get stalePayoutProfileInvalid =>
      'تغيّرت بيانات تحويل أرباحك أثناء وجودك في هذه الصفحة. اسحب إلى الأسفل للتحديث، ثم أعد المحاولة.';

  @override
  String get stalePayoutCountryUnsupported =>
      'تحويل الأرباح باليورو غير متاح في هذا البلد بعد. اختر بلدًا آخر أو استخدم التحويل بالدينار الجزائري.';

  @override
  String get staleStripeConnectUnavailable =>
      'إعداد تحويل الأرباح باليورو غير متاح مؤقتًا. بياناتك محفوظة. حاول مجددًا بعد قليل.';

  @override
  String get staleStripeConnectProviderError =>
      'تعذّر على Stripe إتمام الطلب. لم يتم تغيير أي شيء؛ حاول مجددًا بعد قليل.';

  @override
  String get stalePayoutSetupInvalid =>
      'تعذّر إعداد تحويل الأرباح. تحقّق من البيانات وأعد المحاولة.';

  @override
  String get stalePayoutSetupInProgress =>
      'جارٍ إنشاء حسابك لتحويل الأرباح باليورو لدى Stripe. أكمل الإعداد أولًا، ويمكنك بعد انتهائه تغيير البلد أو إيقاف تحويل الأرباح باليورو.';

  @override
  String get stalePayoutEvidenceUnavailable =>
      'المستند المُرسل لم يعد متاحًا. يرجى رفع الشيك المسطّر من جديد.';

  @override
  String get stalePayoutDocumentRefused =>
      'تعذّر قبول هذه الوثيقة. أرسل صورة واضحة أو ملف PDF بسيطًا بدون كلمة مرور.';

  @override
  String get stalePayoutDocumentTooLarge =>
      'يتجاوز حجم هذا الملف 8 ميغابايت. اختر ملفًا أصغر.';

  @override
  String get staleOfferExpired => 'لم يعد هذا العرض متاحًا.';

  @override
  String get moneyYouPay => 'المبلغ الذي تدفعه';

  @override
  String get moneyYouReceive => 'تحصل على';

  @override
  String get moneyYourEarnings => 'أرباحك';

  @override
  String get moneyTotalYouReceive => 'إجمالي ما تحصل عليه';

  @override
  String get moneyMinimumReward => 'الحد الأدنى للمكافأة';

  @override
  String get moneyTotal => 'الإجمالي';

  @override
  String get moneyDepositPaid => 'المدفوعات المطبّقة مسبقًا';

  @override
  String get moneyRemainingToPay => 'المتبقي للدفع';

  @override
  String get paymentPayWhatIsLeftTitle => 'ادفع المبلغ المتبقي';

  @override
  String get paymentLeftToPay => 'المتبقي للدفع';

  @override
  String paymentAlreadyPaidOfTotal(String paid, String total) {
    return 'تم دفع $paid من أصل $total';
  }

  @override
  String get moneyRefundToYou => 'المبلغ المسترد لك';

  @override
  String get moneyBreakdownTitle => 'كيف يُحسب هذا المبلغ';

  @override
  String get moneyDepositNotExtra =>
      'يُحتسب هذا من دفعتك النهائية. ليس تكلفة إضافية.';

  @override
  String get moneyAmountCharged => 'سيتم خصم';

  @override
  String moneyExchangeRate(String rate) {
    return 'سعر الصرف: $rate';
  }

  @override
  String get moneyChargedInDinars =>
      'يتم الدفع عبر Chargily بالدينار الجزائري. يبقى سعر التوصيل باليورو.';

  @override
  String get homeCreateRequest => 'أرسل طردًا';

  @override
  String get deliveriesTitle => 'التوصيلات';

  @override
  String get dealUnavailableTitle => 'الصفقة غير متاحة';

  @override
  String get dealUnavailableBody =>
      'هذه الصفقة غير متاحة لهذا الحساب. ربما تغيّرت أو انتهت صلاحية الرابط.';

  @override
  String get deliveriesFilterHistory => 'السجل';

  @override
  String get deliveriesJourneysSection => 'رحلاتي';

  @override
  String get requestStatusAwaitingDeposit => 'الدفع مطلوب';

  @override
  String get requestStatusOpen => 'جارٍ البحث عن مسافر';

  @override
  String get requestStatusMatched => 'تمت المطابقة';

  @override
  String get requestStatusInTransit => 'في الطريق';

  @override
  String get requestStatusDelivered => 'تم التوصيل';

  @override
  String get requestStatusCompleted => 'مكتمل';

  @override
  String get requestStatusCancelled => 'ملغى';

  @override
  String get requestStatusExpired => 'منتهي الصلاحية';

  @override
  String get dealStatusOfferAccepted => 'تم قبول العرض';

  @override
  String get dealStatusPaymentRequired => 'الدفع مطلوب';

  @override
  String get dealStatusFunded => 'مدفوع ومحمي';

  @override
  String get dealStatusPickupReady => 'جاهز للاستلام';

  @override
  String get dealStatusPickedUp => 'تم الاستلام';

  @override
  String get dealStatusInTransit => 'في الطريق';

  @override
  String get dealStatusDeliveryReady => 'جاهز للتوصيل';

  @override
  String get dealStatusDeliveryConfirmed => 'تم التوصيل';

  @override
  String get dealStatusProtection => 'الدفع محمي';

  @override
  String get dealStatusCompleted => 'مكتمل';

  @override
  String get dealStatusCancelled => 'ملغى';

  @override
  String get dealStatusDisputed => 'قيد النزاع';

  @override
  String get dealStatusRefunded => 'تم الاسترداد';

  @override
  String get dealStatusPartiallyRefunded => 'استرداد جزئي';

  @override
  String get dealStatusPaymentFailed => 'فشل الدفع';

  @override
  String get dealStatusExpired => 'منتهي الصلاحية';

  @override
  String get requestCreateTitle => 'أرسل طردًا';

  @override
  String get requestAlreadyOpen => 'لديك نموذج طرد مفتوح';

  @override
  String get requestOfferRoute =>
      'هل تريد استخدام هذا المسار لطردك؟ ستبقى بقية التفاصيل كما هي.';

  @override
  String get requestApplyRoute => 'استخدام المسار';

  @override
  String get requestKeepRoute => 'الاحتفاظ بالمسار الحالي';

  @override
  String get requestPickupLocation => 'الاستلام من';

  @override
  String get requestDeliveryLocation => 'التوصيل إلى';

  @override
  String get requestPickupHint => 'المكان الذي يستلم منه المسافر الطرد';

  @override
  String get requestDeliveryHint =>
      'المكان الذي يُسلَّم فيه الطرد إلى المستلِم';

  @override
  String get requestReadyFrom => 'متاح للاستلام من';

  @override
  String get requestDeadline => 'آخر موعد للتسليم';

  @override
  String get requestTitle => 'ماذا سترسل؟';

  @override
  String get requestTitleHint => 'مثلًا: سروالا جينز وسترة';

  @override
  String get requestCategory => 'الفئة';

  @override
  String get requestWeight => 'الوزن';

  @override
  String get requestWeightUnit => 'كغ';

  @override
  String get requestDimensions => 'الحجم';

  @override
  String get requestLength => 'الطول';

  @override
  String get requestWidth => 'العرض';

  @override
  String get requestHeight => 'الارتفاع';

  @override
  String get requestDimensionUnit => 'سم';

  @override
  String get requestSizeSmall => 'صغير';

  @override
  String get requestSizeMedium => 'متوسط';

  @override
  String get requestSizeExact => 'الحجم الدقيق';

  @override
  String get requestSizeSmallHelp => 'يدخل في علبة أحذية';

  @override
  String get requestSizeMediumHelp => 'حتى ‎40 × 30 × 20‎ سم';

  @override
  String get requestSizeExactHelp => 'سأقيسه';

  @override
  String get requestDeclaredValue => 'القيمة المصرح بها';

  @override
  String get parcelWorthLabel => 'القيمة';

  @override
  String get requestPhotos => 'الصور';

  @override
  String get requestHandlingNotes => 'هل هناك ما يجب أن يعرفه المسافر؟';

  @override
  String get requestHandlingNotesHint => 'مثلًا: يُحمل في وضع عمودي';

  @override
  String get requestHandlingNotesHintDocuments =>
      'مثلًا: لا يُطوى، ويُحفظ بعيدًا عن الماء';

  @override
  String get requestNoteLabel => 'ملاحظة';

  @override
  String get parcelNoteToTraveler => 'ملاحظتك للمسافر';

  @override
  String get requestFragile => 'قابل للكسر';

  @override
  String get requestAcknowledgementsTitle => 'ضع علامة أمام كل عبارة صحيحة';

  @override
  String get requestAckDescriptionAccurate => 'وصفي للطرد دقيق';

  @override
  String get requestAckItemLegal => 'إرساله واستلامه قانونيان';

  @override
  String get requestAckNoProhibited => 'لا يحتوي على أي ممنوعات';

  @override
  String get requestAckValueAccurate => 'القيمة المصرّح بها دقيقة';

  @override
  String get requestAckCustoms => 'أتحمل مسؤولية قواعد الجمارك';

  @override
  String get requestProhibitedItemsLink => 'ما الذي لا يمكن إرساله؟';

  @override
  String get requestSizeExplainer =>
      'الطرود الكبيرة تشغل مساحة أكبر في الأمتعة، لذا يُحسب السعر على الأكبر بين الوزن الفعلي والحجم.';

  @override
  String sizePricingCountsAs(String chargeable, String actual) {
    return 'يُحتسب $chargeable بسبب حجمه (الوزن الفعلي $actual)';
  }

  @override
  String get sizePricingWhy => 'الطرود الأكبر تشغل مساحة أكبر في الأمتعة.';

  @override
  String get requestCreated => 'تم النشر';

  @override
  String get requestAlreadyCreated =>
      'حُفظ طلبك السابق ولم تُطبَّق هذه التغييرات. راجع الطلب الأصلي قبل نشر طلب آخر.';

  @override
  String get depositRefundNote =>
      'يُرد المبلغ كاملاً إذا لم يأخذ أحد طردك أو إذا ألغيت قبل قبول مسافر.';

  @override
  String get pricingUpdating => 'جارٍ تحديث السعر';

  @override
  String get journeyTitle => 'الرحلة';

  @override
  String get journeyFrom => 'من';

  @override
  String get journeyTo => 'إلى';

  @override
  String get journeyModeFlight => 'طيران';

  @override
  String get journeyModeDrive => 'قيادة';

  @override
  String get journeyDeparts => 'المغادرة';

  @override
  String get journeyArrives => 'الوصول';

  @override
  String get journeyCapacity => 'المساحة التي يمكنك حملها';

  @override
  String get journeyFlightNumber => 'رقم الرحلة الجوية';

  @override
  String get journeyFlightNumberHint => 'مثال: AH1006';

  @override
  String get journeyPublish => 'نشر الرحلة';

  @override
  String get journeyCancel => 'إلغاء الرحلة';

  @override
  String get journeyStatusDraft => 'مسودة';

  @override
  String get journeyStatusPendingVerification => 'قيد التحقق';

  @override
  String get journeyStatusActive => 'منشورة';

  @override
  String get journeyStatusInProgress => 'جارية';

  @override
  String get journeyStatusCompleted => 'مكتملة';

  @override
  String get journeyStatusCancelled => 'ملغاة';

  @override
  String get journeyStatusExpired => 'منتهية الصلاحية';

  @override
  String get journeyEmptyLegsTitle => 'أضف مرحلتك الأولى';

  @override
  String get journeyEmptyLegsBody =>
      'تتكون الرحلة من مراحل. من باريس إلى الجزائر العاصمة بالطائرة، ثم من الجزائر العاصمة إلى جيجل بالطريق البري.';

  @override
  String get journeyRouteShape => 'مسارك';

  @override
  String get journeyModeLabel => 'طريقة سفرك';

  @override
  String get journeyChooseDateTime => 'اختر التاريخ والوقت';

  @override
  String get journeyMaxLegsReached =>
      'يمكن أن تحتوي الرحلة على 20 مرحلة كحد أقصى.';

  @override
  String get journeyCapacityInvalid =>
      'أدخل قيمة بين 0.01 و200 كغ، بدقة رقمين عشريين.';

  @override
  String get journeyLegDepartRequired => 'حدّد وقت مغادرة هذه المرحلة.';

  @override
  String get journeyLegDepartNotAfterPrevious =>
      'يجب أن تنطلق هذه المرحلة بعد المرحلة التي تسبقها.';

  @override
  String get journeyLegDepartBeforePreviousArrival =>
      'تنطلق هذه المرحلة قبل وصول المرحلة السابقة.';

  @override
  String get journeyLegArriveRequired => 'أضف وقت وصول هذه المرحلة.';

  @override
  String get journeyLegArriveBeforeDepart => 'يجب أن يكون الوصول بعد المغادرة.';

  @override
  String get journeyNotesLabel =>
      'أي معلومات ينبغي أن يعرفها المُرسِلون (اختياري)';

  @override
  String get journeyNotesHint => 'لا سوائل، طرود صغيرة فقط، اللقاء قرب المطار…';

  @override
  String get journeySaveDraft => 'نعم، احفظها';

  @override
  String get journeyDraftNextSteps =>
      'لا شيء مرئي للمُرسِلين بعد. انشرها عند الموافقة على إثبات رحلتك الجوية.';

  @override
  String get journeyDraftNextStepsAuto =>
      'لا شيء مرئي للمُرسِلين بعد. ستُنشر رحلتك تلقائيًا بعد الموافقة على كل شيء.';

  @override
  String get journeyPublishBlockedProof =>
      'تحتاج كل مرحلة بالطائرة أو الباخرة إلى تذكرة معتمدة قبل النشر.';

  @override
  String get journeyPublished =>
      'رحلتك منشورة الآن. يمكن للمُرسِلين المتجهين إلى وجهتك رؤيتها.';

  @override
  String get journeyErrorNotPublishable =>
      'لا يمكن نشر هذه الرحلة من حالتها الحالية.';

  @override
  String get journeyErrorNoLegs =>
      'لا تحتوي هذه الرحلة على أي مراحل، فلا يوجد ما يمكن نشره.';

  @override
  String get journeyErrorLegPositions =>
      'تم ترقيم المراحل بشكل خاطئ. ألغِ هذه الرحلة وأنشئها من جديد.';

  @override
  String get journeyErrorEndpointsMismatch =>
      'لا تتطابق المرحلتان الأولى والأخيرة مع نقطتي انطلاق الرحلة ووجهتها.';

  @override
  String get journeyErrorLegEndpoints =>
      'تبدأ إحدى المراحل أو تنتهي في مكان لا يمر به المسار.';

  @override
  String get journeyErrorLegTime => 'تصل إحدى المراحل قبل أن تنطلق.';

  @override
  String get journeyErrorLegArrivalRequired =>
      'يجب أن يكون لكل مرحلة وقت وصول قبل النشر. بدونه لا يمكن مطابقة أي مُرسِل مع هذه الرحلة.';

  @override
  String get journeyErrorLegsDisconnected =>
      'لا تتصل المراحل ببعضها لتشكّل مسارًا واحدًا.';

  @override
  String get journeyErrorLegTimeOrder => 'المراحل ليست مرتبة زمنيًا.';

  @override
  String get journeyErrorNotOwned => 'هذه الرحلة تخص شخصًا آخر.';

  @override
  String get journeyCancelConfirmTitle => 'إلغاء هذه الرحلة؟';

  @override
  String get journeyCancelConfirmBody =>
      'لن يراها المُرسِلون بعد الآن، وستُحرَّر أي مساحة كانوا يحجزونها. لا يمكن التراجع عن هذا.';

  @override
  String get journeyCancelled => 'تم إلغاء الرحلة.';

  @override
  String journeyReleasedAllocations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم تحرير $count مساحة محجوزة',
      many: 'تم تحرير $count مساحة محجوزة',
      few: 'تم تحرير $count مساحات محجوزة',
      two: 'تم تحرير مساحتين محجوزتين',
      one: 'تم تحرير مساحة محجوزة واحدة',
      zero: 'لم تكن هناك أي مساحة محجوزة',
    );
    return '$_temp0';
  }

  @override
  String get journeyErrorNotCancellable =>
      'لا يمكن إلغاء هذه الرحلة من حالتها الحالية.';

  @override
  String get journeyErrorHasFundedDeal =>
      'هناك صفقة مدفوعة تعتمد على هذه الرحلة. عالج تلك الصفقة أولًا.';

  @override
  String get journeyMatchesInfoTitle => 'المُرسِلون يبادرون أولاً';

  @override
  String get journeyMatchesInfoBody =>
      'لا يمكنك تقديم عرض على هذه الطرود. إذا اختارك أحد هؤلاء المُرسلين يصل طلبه هنا.';

  @override
  String get routeStopLabel => 'محطة';

  @override
  String get routeAddStopTitle => 'أين تتوقف؟';

  @override
  String get routeChangeStopTitle => 'تغيير هذه المحطة';

  @override
  String get routeRemoveStop => 'حذف هذه المحطة';

  @override
  String get routeMoveStopEarlier => 'نقل المحطة إلى الأمام';

  @override
  String get routeMoveStopLater => 'نقل المحطة إلى الخلف';

  @override
  String get routeStopSameAsPrevious =>
      'هذه نفس مدينة المحطة السابقة. اختر مدينة أخرى أو احذف إحداهما.';

  @override
  String routeSegmentBetween(String from, String to) {
    return '$from ← $to';
  }

  @override
  String get routeFlightAirportsRequired =>
      'الرحلة الجوية تبدأ وتنتهي في مطار. اختر المطار لكل طرف من هذا الجزء.';

  @override
  String get routeAirportNeededTitle => 'أي مطار؟';

  @override
  String routeAirportNeededBody(String stop) {
    return 'أنت تسافر جواً من $stop، لذا نحتاج إلى المطار. تبقى المحطة $stop، نحتاج فقط معرفة كيف تغادرها.';
  }

  @override
  String get routeChooseAirport => 'اختر المطار';

  @override
  String get routeChooseAirportTitle => 'أي مطار؟';

  @override
  String get routeChangeAirport => 'تغيير';

  @override
  String get routeErrorModeUnavailable =>
      'لا يمكن قطع هذا الجزء بالسيارة. لا يوجد طريق بري بين هذين البلدين، لذا يجب أن يكون رحلة جوية.';

  @override
  String get journeyEditTitle => 'تعديل الرحلة';

  @override
  String get journeyEditAction => 'تعديل';

  @override
  String get journeySaveChanges => 'حفظ التغييرات';

  @override
  String get journeyEditSaved => 'تم تحديث الرحلة.';

  @override
  String journeyEditSavedProofReset(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم تحديث الرحلة. أُعيد $count إثبات إلى المراجعة.',
      many: 'تم تحديث الرحلة. أُعيد $count إثباتاً إلى المراجعة.',
      few: 'تم تحديث الرحلة. أُعيدت $count إثباتات إلى المراجعة.',
      two: 'تم تحديث الرحلة. أُعيد إثباتا رحلتين إلى المراجعة.',
      one:
          'تم تحديث الرحلة. أُعيد إثبات رحلة واحدة إلى المراجعة لأن الرحلة تغيّرت.',
      zero: 'تم تحديث الرحلة.',
    );
    return '$_temp0';
  }

  @override
  String get journeyEditBlockedTitle => 'لا يمكن تعديل هذه الرحلة';

  @override
  String get journeyEditBlockedStatus =>
      'لا يمكن تعديل هذه الرحلة لأنها منشورة بالفعل. ألغِها وأنشئ رحلة جديدة إذا تغيّر المسار.';

  @override
  String get journeyEditBlockedDependent =>
      'لا يمكن تعديل هذه الرحلة لأن مُرسِلاً يعتمد بالفعل على هذا المسار.';

  @override
  String get journeyEditStaleRoute =>
      'تغيّر هذا المسار أثناء تعديله. أعد فتحه وحاول مرة أخرى.';

  @override
  String get journeyEditProofNotice =>
      'تغيير أماكن أو رقم أو مواعيد مرحلة بالطائرة أو الباخرة يعني أن تذكرتها لم تعد تثبت تلك الرحلة، لذلك سنراجعها من جديد.';

  @override
  String get journeyEditProofWarningTitle => 'ستُراجَع تذكرتك من جديد';

  @override
  String get journeyEditProofWarningBody =>
      'غيّرت مرحلة لها تذكرة بالفعل. لم تعد التذكرة تثبت هذه الرحلة، فتعود للمراجعة ولا يمكن نشر الرحلة قبل اعتمادها من جديد.';

  @override
  String get proofErrorStorageUnavailable =>
      'لم نتمكن من حفظ ملفك في الوقت الحالي.';

  @override
  String get proofRetryTitle => 'لم يكتمل الرفع';

  @override
  String get proofRetryFileKept => 'لا تزال صورتك محددة.';

  @override
  String get proofRetry => 'أعد المحاولة';

  @override
  String get proofTitle => 'أرنا تذكرتك';

  @override
  String get proofExplainerFlight =>
      'بطاقة الصعود أو تأكيد الحجز. نتحقق من المستند ثم يمكنك نشر رحلتك.';

  @override
  String get proofExplainerFlightAuto =>
      'بطاقة الصعود أو تأكيد الحجز. ستُنشر رحلتك تلقائيًا بعد الموافقة على كل شيء.';

  @override
  String get proofDriveNotRequired => 'تقود في هذه المرحلة، فلا شيء لإرساله.';

  @override
  String get proofUpload => 'أرسل تذكرتي';

  @override
  String get proofStatusMissing => 'لم يُرفع';

  @override
  String get proofStatusPending => 'قيد المراجعة';

  @override
  String get proofStatusApproved => 'معتمد';

  @override
  String get proofStatusRejected => 'غير مقبول';

  @override
  String proofRejectedReason(String reason) {
    return 'السبب: $reason';
  }

  @override
  String get proofKindLabel => 'ما هذا المستند؟';

  @override
  String get proofKindTicket => 'تذكرة';

  @override
  String get proofKindBoardingPass => 'بطاقة صعود الطائرة';

  @override
  String get proofKindBookingConfirmation => 'تأكيد الحجز';

  @override
  String get proofFileTooLarge =>
      'حجم هذه الصورة يتجاوز 10 ميغابايت. اختر صورة أصغر.';

  @override
  String get proofFileTypeNotAllowed => 'لا تُقبل إلا صور JPEG وPNG وWebP.';

  @override
  String get proofTakePhoto => 'التقط صورة';

  @override
  String get proofUploading => 'جارٍ رفع إثباتك…';

  @override
  String get proofUploaded => 'تم استلام الإثبات. سنراجعه قريبًا.';

  @override
  String get proofExistingTitle => 'ما أرسلته سابقًا';

  @override
  String get proofErrorUploadClosed =>
      'تجاوزت هذه الرحلة المرحلة التي يمكن فيها إضافة إثبات.';

  @override
  String proofLegLabel(int position, String from, String to) {
    return 'المرحلة $position: من $from إلى $to';
  }

  @override
  String get kycTitle => 'التحقق من الهوية';

  @override
  String get kycStatusNotStarted => 'لم يبدأ';

  @override
  String get kycStatusPending => 'قيد المراجعة';

  @override
  String get kycStatusApproved => 'تم التحقق';

  @override
  String get kycStatusRejected => 'غير معتمد';

  @override
  String get kycStartAction => 'ابدأ التحقق من الهوية';

  @override
  String get kycRetryAction => 'إعادة المحاولة';

  @override
  String get kycPendingBody => 'نراجع مستنداتك. يستغرق هذا عادةً أقل من يوم.';

  @override
  String get kycApprovedBody =>
      'تم التحقق من هويتك. يمكنك نشر الرحلات وحمل الطرود.';

  @override
  String get kycRejectedBody =>
      'تعذّر علينا التحقق من مستنداتك. يمكنك إعادة الإرسال.';

  @override
  String get kycRequiredForJourney =>
      'يجب أن يتم التحقق من هويتك قبل أن تتمكن من نشر رحلة.';

  @override
  String get discoveryTravelersTitle => 'المسافرون المناسبون لهذا الطرد';

  @override
  String get discoveryEmptyRequestsTitle => 'لا توجد طرود بعد';

  @override
  String get discoveryEmptyRequestsBody =>
      'لا شيء يطابق رحلتك الآن. سنُعلمك عندما يتوفر شيء.';

  @override
  String get findTravelersRouteFitExcellent => 'مسار مطابق ممتاز';

  @override
  String get findTravelersRouteFitGood => 'مسار مطابق جيد';

  @override
  String get findTravelersRouteFitCompatible => 'مسار متوافق';

  @override
  String get findTravelersTimingComfortable => 'يصل قبل الموعد بوقت كافٍ';

  @override
  String get findTravelersTimingFits => 'يناسب مهلة التسليم';

  @override
  String get findTravelersNewTraveller => 'جديد';

  @override
  String get findTravelersIneligibleAwaitingDeposit =>
      'ادفع لنشر هذا الطلب. لا يمكن للمسافرين رؤيته بعد.';

  @override
  String get findTravelersIneligibleAlreadyMatched =>
      'هذا الطرد لديه مسافر بالفعل.';

  @override
  String get findTravelersIneligibleClosed => 'هذا الطلب مغلق.';

  @override
  String get findTravelersIneligibleInProgress => 'هذا الطرد في الطريق بالفعل.';

  @override
  String get findTravelersDirectLeg => 'يُنقل في مرحلة واحدة';

  @override
  String get findTravelersWholeTripMatches => 'كامل هذه الرحلة هو مسارك';

  @override
  String get findTravelersIdentityVerified => 'الهوية موثّقة';

  @override
  String get findTravelersFlightProofApproved => 'تذكرة الطيران موثّقة';

  @override
  String get findTravelersSortBestMatch => 'الأنسب';

  @override
  String get findTravelersSortSoonest => 'أقرب رحلة';

  @override
  String get findTravelersShowMore => 'عرض مسافرين آخرين';

  @override
  String findTravelersStop(String city, String iata) {
    return '$city · $iata';
  }

  @override
  String findTravelersTransfers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تبديل',
      many: '$count تبديلًا',
      few: '$count تبديلات',
      two: 'تبديلان',
      one: 'تبديل واحد',
    );
    return '$_temp0';
  }

  @override
  String findTravelersPicksUpIn(String place) {
    return 'الاستلام في $place';
  }

  @override
  String findTravelersArrivesIn(String place) {
    return 'الوصول إلى $place';
  }

  @override
  String findTravelersArrivesBeforeDeadline(String arrival, String deadline) {
    return 'يصل $arrival، قبل موعدك $deadline';
  }

  @override
  String findTravelersHasRoomFor(String weight) {
    return 'يتسع لـ $weight كغ';
  }

  @override
  String findTravelersDeliveries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count توصيلة',
      many: '$count توصيلة',
      few: '$count توصيلات',
      two: 'توصيلتان',
      one: 'توصيلة واحدة',
      zero: 'لا توجد توصيلات بعد',
    );
    return '$_temp0';
  }

  @override
  String get discoveryDetourSmall => 'انحراف طفيف جدًا عن المسار';

  @override
  String get discoveryDetourModerate => 'انحراف بسيط عن المسار';

  @override
  String get discoveryDetourLarge => 'انحراف ملحوظ عن المسار';

  @override
  String get offerProposeTitle => 'طلب الحمل';

  @override
  String offerLoweredBoost(String amount) {
    return 'خفّض المُرسِل قيمة التعزيز. المجموع الجديد $amount.';
  }

  @override
  String get offerTravelerMustConfirm =>
      'يجب أن يؤكد المسافر المجموع الجديد أولاً.';

  @override
  String get offerAccept => 'قبول';

  @override
  String get offerDecline => 'رفض';

  @override
  String get offerWithdraw => 'سحب الطلب';

  @override
  String get offerAwaitingYou => 'دورك';

  @override
  String get offerStatusPending => 'بانتظار الرد';

  @override
  String get offerStatusAccepted => 'مقبول';

  @override
  String get offerStatusDeclined => 'مرفوض';

  @override
  String get offerStatusWithdrawn => 'مسحوب';

  @override
  String get offerStatusExpired => 'منتهي الصلاحية';

  @override
  String get offerDeclineConfirmTitle => 'رفض هذا الطلب؟';

  @override
  String get offerDeclineConfirmBody =>
      'سيتم إبلاغ الطرف الآخر. يُغلق هذا الطرد لهذه الرحلة.';

  @override
  String get offerAcceptTravelerBody =>
      'يُدفع لك بعد التسليم بـ48 ساعة. يمكنك المراسلة بعد القبول.';

  @override
  String offerAcceptTravelerConfirmTitle(String amount) {
    return 'هل تحصل على $amount مقابل هذا التوصيل؟';
  }

  @override
  String get offerPayoutCurrencyTitle => 'اختر طريقة تحويل أرباحك';

  @override
  String get offerPayoutCurrencyTraveler =>
      'قبل القبول، اختر العملة التي تريد استلام مستحقاتك بها. يمكنك إضافة بياناتك البنكية لاحقًا.';

  @override
  String get offerChoosePayoutCurrency => 'اختيار عملة التحويل';

  @override
  String get offerCannotAcceptTitle => 'لا يمكن قبول هذا العرض بعد';

  @override
  String get offerDepositRouteTraveler =>
      'لا تستطيع Wassla أن تدفع لك مقابل هذا الطرد وفق اختيارك الحالي للتحويل، لذا لا يمكن قبول هذا العرض بعد. راجع وسائل تحويل الأرباح أو تصفّح طرودًا أخرى.';

  @override
  String get offerPaymentsPaused =>
      'قبول العروض متوقف مؤقتًا أثناء إعداد المدفوعات. حاول مجددًا لاحقًا.';

  @override
  String get offerNoLongerFits => 'تغيّر الطرد أو الرحلة، ولم يعودا متوافقين.';

  @override
  String get offerEmptyTitle => 'لا يوجد طلب بعد';

  @override
  String get offerEmptyBody => 'سيظهر هنا طلب حمل الطرد.';

  @override
  String get paymentTitle => 'الدفع';

  @override
  String get paymentChooseProvider => 'كيف تريد الدفع؟';

  @override
  String get paymentProviderStripe => 'بطاقة، باليورو';

  @override
  String get paymentProviderStripeSubtitle => 'فيزا وماستركارد وبطاقات أخرى';

  @override
  String get paymentProviderChargily => 'بطاقة CIB أو الذهبية، بالدينار';

  @override
  String get paymentProviderChargilySubtitle =>
      'البطاقات الجزائرية — CIB وذهبية';

  @override
  String get paymentProviderUnavailable => 'غير متاح حاليًا';

  @override
  String get paymentProviderNotConfigured => 'غير متاح بعد';

  @override
  String get paymentProviderDisabled => 'معطّل مؤقتًا';

  @override
  String get paymentProviderConfigurationInvalid => 'غير جاهز بعد';

  @override
  String get paymentProviderAmountTooSmall =>
      'أقل من الحد الأدنى لطريقة الدفع هذه';

  @override
  String get paymentCheckoutFailedTitle => 'تعذّر بدء هذه الدفعة';

  @override
  String get paymentCheckoutFailedBody =>
      'رفض مزوّد الدفع فتح صفحة الدفع. لم يتم خصم أي مبلغ. جرّب الطريقة الأخرى أو عد بعد قليل.';

  @override
  String paymentRailEquivalent(String amount) {
    return 'ما يعادل $amount';
  }

  @override
  String paymentRailRate(String rate) {
    return '1 يورو = $rate دج';
  }

  @override
  String get paymentRailRateLocked =>
      'يُثبَّت سعر الصرف عند بدء الدفع. يبقى سعر التوصيل باليورو.';

  @override
  String a11yPaymentRailCharge(String provider, String amount) {
    return '$provider، يخصم $amount';
  }

  @override
  String get paymentNoProvidersTitle => 'لا توجد وسيلة دفع متاحة';

  @override
  String get paymentNoProvidersBody =>
      'الدفع غير متاح مؤقتًا. لم يتم خصم أي مبلغ ولم يتأثر توصيلك.';

  @override
  String paymentPayAction(String amount) {
    return 'ادفع $amount';
  }

  @override
  String get paymentOpeningProvider => 'جارٍ فتح صفحة الدفع الآمنة…';

  @override
  String get paymentFailedTitle => 'لم تكتمل عملية الدفع';

  @override
  String get paymentFailedBody => 'لم يُخصم أي مبلغ. يمكنك إعادة المحاولة.';

  @override
  String get paymentStatusRequired => 'الدفع مطلوب';

  @override
  String get paymentStatusPaid => 'مدفوع';

  @override
  String get paymentStatusRefundPending => 'الاسترداد في الطريق';

  @override
  String get paymentStatusPartiallyRefunded => 'استرداد جزئي';

  @override
  String get paymentStatusRefunded => 'تم الاسترداد';

  @override
  String get paymentRedirectNotProof =>
      'نؤكد كل عملية دفع مع مزود الخدمة قبل اعتبارها مدفوعة.';

  @override
  String get guestPayTitle => 'طلب دفع';

  @override
  String get guestPayAsked => 'يُطلب منك دفع';

  @override
  String get guestPayWith => 'الدفع عبر';

  @override
  String get guestPayNoAccount => 'لا حاجة إلى حساب.';

  @override
  String get guestPayPaidTitle => 'تم الدفع بالفعل';

  @override
  String get guestPayPaidBody =>
      'لا حاجة إلى أي إجراء آخر. يمكنك إغلاق هذه الصفحة.';

  @override
  String get guestPayLessThanHour => 'أقل من ساعة';

  @override
  String guestPayHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ساعة',
      many: '$count ساعة',
      few: '$count ساعات',
      two: 'ساعتين',
      one: 'ساعة واحدة',
      zero: 'أقل من ساعة',
    );
    return '$_temp0';
  }

  @override
  String guestPayDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count يوم',
      many: '$count يومًا',
      few: '$count أيام',
      two: 'يومين',
      one: 'يوم واحد',
      zero: 'أقل من يوم',
    );
    return '$_temp0';
  }

  @override
  String guestPayValidFor(String duration) {
    return 'هذا الرابط صالح لمدة $duration.';
  }

  @override
  String get guestPayPayerEmail => 'بريدك الإلكتروني لاستلام الإيصال';

  @override
  String get guestPayPayerEmailHelp =>
      'يُستخدم أيضًا إذا استحققت استردادًا. لن يُنشأ لك أي حساب.';

  @override
  String get guestPayInvalidTitle => 'لم يعد هذا الرابط صالحًا';

  @override
  String get guestPayInvalidBody =>
      'ربما انتهت صلاحيته أو أوقفه الشخص الذي أرسله. إن كان الدفع لا يزال مطلوبًا، اطلب منه رابطًا جديدًا.';

  @override
  String get recipientTitle => 'من سيستلمه؟';

  @override
  String get recipientName => 'الاسم';

  @override
  String get recipientEmail => 'البريد الإلكتروني';

  @override
  String get recipientEmailUnavailable =>
      'لا يمكن استخدام هذا البريد الإلكتروني. أدخل بريدًا آخر للمستلم.';

  @override
  String get recipientEmailConflictAfterPickup =>
      'لا يمكن استخدام بريد المستلم الإلكتروني. تواصل مع الدعم لتغييره.';

  @override
  String get recipientLanguage => 'اللغة';

  @override
  String get recipientPhone => 'الهاتف (اختياري)';

  @override
  String get recipientNote => 'ملاحظة للمستلِم (اختياري)';

  @override
  String get recipientSave => 'حفظ';

  @override
  String get recipientSaved => 'تم حفظ المستلِم';

  @override
  String get recipientRequiredBody => 'أضف المستلِم للحصول على رمز الاستلام.';

  @override
  String get recipientRecordedForTraveler => 'قدّم المُرسِل بيانات المستلِم.';

  @override
  String get pickupSenderReveal => 'أظهر رمزي';

  @override
  String get pickupSenderWarning => 'لا ترسل هذا الرمز في رسالة أبدًا';

  @override
  String get pickupTravelerExplainer =>
      'اطلب من المُرسِل رمز الاستلام عند تسليمه الطرد لك.';

  @override
  String get pickupCodeLabel => 'رمز الاستلام';

  @override
  String get pickupConfirmAction => 'تأكيد الاستلام';

  @override
  String get pickupConfirmedTitle => 'تم تأكيد الاستلام';

  @override
  String get pickupConfirmedBody => 'أنت تحمل هذا الطرد الآن.';

  @override
  String get pickupAwaitingTitle => 'بانتظار الاستلام';

  @override
  String get pickupAwaitingSenderBody =>
      'سيطلب منك المسافر رمز الاستلام عند اللقاء.';

  @override
  String get pickupAwaitingTravelerBody =>
      'قابل المُرسِل واطلب منه رمز الاستلام.';

  @override
  String get deliveryTravelerExplainer =>
      'دع المستلم يتفقد الطرد، اكتب رمزه، ثم سلّمه له.';

  @override
  String get deliveryCodeLabel => 'رمز التسليم';

  @override
  String get deliveryConfirmAction => 'تأكيد التوصيل';

  @override
  String get deliveryConfirmedTitle => 'تم تأكيد التوصيل';

  @override
  String get deliveryConfirmedTravelerBody =>
      'شكرًا لك. يجري تجهيز تحويل أرباحك.';

  @override
  String get deliveryConfirmedSenderBody =>
      'وصل طردك. تبقى دفعتك محمية لفترة قصيرة إضافية.';

  @override
  String get deliverySenderTitle => 'رمز التسليم';

  @override
  String get deliveryCodeLockedBody =>
      'لأسباب أمنية، يبقى رمز التسليم مقفلاً لمدة 30 دقيقة بعد الاستلام. كما لم يُرسل بعد بالبريد الإلكتروني إلى المستلِم.';

  @override
  String get deliveryCodeLockedWhy => 'لماذا هذا الانتظار؟';

  @override
  String get deliveryCodeLockedWhyBody =>
      'يعني هذا التوقف أنه لا يمكن تسليم الرمز في نفس لحظة تسليم الطرد. هذا ما يمنع تسجيل التوصيل كمكتمل قبل أن يحدث فعلاً.';

  @override
  String deliveryCodeSentToRecipient(String recipient) {
    return 'أرسلنا الرمز بالبريد الإلكتروني إلى $recipient.';
  }

  @override
  String get deliveryCodeReveal => 'إظهار رمز التسليم';

  @override
  String get deliveryCodeSenderWarning =>
      'أعطه للمستلم فقط، وليس للمسافر أبدًا.';

  @override
  String get deliveryCodeTravelerNever =>
      'الرمز لدى المستلم فقط. اطلبه منه وجهًا لوجه بعد أن يتفقد الطرد.';

  @override
  String codeAttemptsRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count محاولة متبقية',
      many: '$count محاولة متبقية',
      few: '$count محاولات متبقية',
      two: 'محاولتان متبقيتان',
      one: 'محاولة واحدة متبقية',
      zero: 'لا محاولات متبقية',
    );
    return '$_temp0';
  }

  @override
  String get codeIncorrect => 'هذا الرمز غير صحيح. تحقق منه وحاول مرة أخرى.';

  @override
  String get codeLockedTitle => 'عدد كبير جدًا من المحاولات الخاطئة';

  @override
  String codeLockedBody(String when) {
    return 'حاول مرة أخرى عند $when. إذا تعثرت، اطلب من المُرسِل إصدار رمز جديد.';
  }

  @override
  String get codeRotate => 'احصل على رمز جديد';

  @override
  String get codeRotated => 'تم إصدار رمز جديد. لم يعد الرمز القديم صالحًا.';

  @override
  String get codeRotateConfirmTitle => 'إصدار رمز جديد؟';

  @override
  String get codeRotateConfirmBody =>
      'سيتوقف الرمز الذي شاركته بالفعل عن العمل فورًا.';

  @override
  String get codeNotAvailableYet =>
      'هذا الرمز غير متاح بعد. انتظر انتهاء فترة الأمان ثم حاول مرة أخرى.';

  @override
  String get protectionTitle => 'الدفع محمي';

  @override
  String protectionSenderBody(String when) {
    return 'يُحتفظ بدفعتك حتى $when. إذا كان هناك خطأ في التوصيل، افتح نزاعًا قبل ذلك.';
  }

  @override
  String protectionTravelerBody(String when) {
    return 'تم التسليم. تُحوَّل أرباحك بعد $when، عند انتهاء فترة الحماية.';
  }

  @override
  String get protectionEnded => 'أُغلقت فترة الحماية';

  @override
  String get protectionExplainerBody =>
      'تُحتفظ الأموال حتى تأكيد التوصيل وخلال فترة الحماية البالغة 48 ساعة. لا يحررها Wassla إلا بعد انتهاء هذه الفترة إذا لم يكن هناك نزاع مفتوح.';

  @override
  String get payoutTitle => 'تحويل الأرباح';

  @override
  String get payoutStatusNotEligible => 'ليس بعد';

  @override
  String get payoutStatusEligible => 'جاهزة';

  @override
  String get payoutStatusScheduled => 'مجدولة';

  @override
  String get payoutStatusProcessing => 'في الطريق';

  @override
  String get payoutStatusPaid => 'مدفوعة';

  @override
  String get payoutStatusFailed => 'فشلت';

  @override
  String get payoutStatusCancelled => 'ملغاة';

  @override
  String get payoutStatusFrozen => 'معلّقة';

  @override
  String get payoutFrozenBody =>
      'هناك نزاع مفتوح بشأن هذا التوصيل. يبقى تحويل الأرباح معلّقًا حتى حلّ النزاع.';

  @override
  String get payoutEmptyTitle => 'لا توجد تحويلات أرباح بعد';

  @override
  String get payoutEmptyBody => 'أكمل توصيلاً وستظهر أرباحك هنا.';

  @override
  String get disputeOpenTitle => 'ما المشكلة؟';

  @override
  String get disputeReasonNotDelivered => 'لم يصل أبدًا';

  @override
  String get disputeReasonDamaged => 'وصل متضررًا';

  @override
  String get disputeReasonWrongItem => 'ليس الغرض المطلوب';

  @override
  String get disputeReasonLate => 'وصل متأخرًا جدًا';

  @override
  String disputeReasonNoShow(String name) {
    return 'لم يحضر $name';
  }

  @override
  String get disputeReasonPayment => 'مشكلة في المال';

  @override
  String disputeStopsMoneyTitle(String name) {
    return 'يتوقف الدفع إلى $name الآن';
  }

  @override
  String disputeOpenNoticeSender(String name) {
    return 'يُوقف الدفع مؤقتًا أثناء المراجعة. تستطيع Wassla قراءة محادثتك مع $name ما دام النزاع مفتوحًا. الاسترداد غير مضمون.';
  }

  @override
  String get disputeCheckingTitle => 'نحن نراجع الطلب';

  @override
  String get disputeWaitingProofTitle => 'أرسل لنا المزيد من الإثباتات';

  @override
  String get disputeStageYouTold => 'أخبرتنا';

  @override
  String disputeStageOtherTold(String name) {
    return 'أخبرنا $name';
  }

  @override
  String get disputeStageOpened => 'مفتوح';

  @override
  String get disputeStageWeCheck => 'نراجع';

  @override
  String get disputeStageWeDecide => 'نقرر';

  @override
  String disputeStaysWithUs(String amount) {
    return 'تبقى $amount لدينا';
  }

  @override
  String get disputeStaysWithUsBody =>
      'لا يُدفع لأي طرف حتى نقرر. الاسترداد غير مضمون.';

  @override
  String get disputeWhatYouSent => 'ما أرسلته';

  @override
  String get disputeWhatBothSent => 'ما أرسله الطرفان';

  @override
  String get disputeAddFewWords => 'أضف بضع كلمات';

  @override
  String disputeDetailsRowSubtitle(String reference) {
    return 'الملف $reference، التواريخ، السجل';
  }

  @override
  String disputeDetailsDecidedRowSubtitle(String reference) {
    return 'الملف $reference، الصور، السجل';
  }

  @override
  String get disputeDecidedRefundSenderTitle => 'تسترد المبلغ كاملًا';

  @override
  String get disputeDecidedRefundTravelerTitle => 'يسترد المرسل المبلغ';

  @override
  String disputeDecidedTravelerPaidSenderTitle(String name) {
    return 'دفعنا إلى $name';
  }

  @override
  String get disputeDecidedTravelerPaidTravelerTitle => 'تحصل على أجرك كاملًا';

  @override
  String get disputeDecidedSplitSenderTitle => 'تسترد جزءًا من المبلغ';

  @override
  String get disputeDecidedSplitTravelerTitle => 'تحصل على جزء من أجرك';

  @override
  String disputeFromName(String parcel, String name) {
    return '$parcel، من $name';
  }

  @override
  String disputeOfYouPaid(String amount) {
    return 'من أصل $amount دفعتها';
  }

  @override
  String disputeInsteadOf(String amount) {
    return 'بدلًا من $amount';
  }

  @override
  String get disputeWhyLabel => 'السبب';

  @override
  String get disputeBackHowPaidTitle => 'يُعاد بالطريقة التي دفعت بها';

  @override
  String get disputeDecisionNotReceiptShort =>
      'هذا قرارنا وليس إثباتًا لوصول المال بعد. تحقق من وسيلة الدفع.';

  @override
  String get disputeNoRefundSentTitle => 'لا يوجد استرداد';

  @override
  String get disputeNoPayoutSentTitle => 'لا يوجد أجر لهذا التوصيل';

  @override
  String get disputeSentLikeOtherPayTitle => 'يُرسل كباقي أرباحك';

  @override
  String get disputeFollowInYourMoney => 'تابعه في أموالك';

  @override
  String get disputeSeeDelivery => 'عرض التوصيل';

  @override
  String get disputeDescription => 'ماذا حدث؟';

  @override
  String get disputeDescriptionHint => 'ما كنت تتوقعه، وما حدث فعلاً';

  @override
  String get disputeSubmit => 'التالي: الصور';

  @override
  String get disputeStatusOpen => 'مفتوح';

  @override
  String get disputeStatusAwaitingEvidence => 'بانتظار الأدلة';

  @override
  String get disputeStatusUnderReview => 'قيد المراجعة';

  @override
  String get disputeStatusResolved => 'تمت التسوية';

  @override
  String get disputeStatusClosed => 'مغلق';

  @override
  String get disputeEvidenceTitle => 'الأدلة';

  @override
  String get disputeAddPhoto => 'أضف صورة';

  @override
  String get disputeAddNote => 'إضافة ملاحظة';

  @override
  String disputeUploading(int percent) {
    return 'جارٍ الرفع… $percent%';
  }

  @override
  String disputeFileTooLarge(String limit) {
    return 'هذا الملف كبير جدًا. الحد الأقصى هو $limit.';
  }

  @override
  String get disputeFileTypeNotAllowed =>
      'اختر صورة بتنسيق JPEG أو PNG أو WebP.';

  @override
  String get disputeEvidenceLimitReached => 'لقد أضفت الحد الأقصى من العناصر.';

  @override
  String get disputeResolutionTitle => 'القرار';

  @override
  String get disputeResolutionRefunded => 'تقرير استرداد المبلغ للمُرسِل';

  @override
  String get disputeResolutionTravelerPaid => 'تقرير صرف المبلغ للمسافر';

  @override
  String get disputeResolutionPartial => 'تقاسم بين الطرفين';

  @override
  String get disputeWindowClosedTitle => 'أُغلقت فترة النزاع';

  @override
  String get disputeWindowClosedBody =>
      'يمكن فتح النزاعات خلال 48 ساعة بعد التوصيل.';

  @override
  String get cancelTitle => 'إلغاء هذا التوصيل؟';

  @override
  String get cancelConfirmAction => 'إلغاء التوصيل';

  @override
  String get cancelKeepAction => 'الإبقاء عليه';

  @override
  String get cancelYouGetBack => 'تسترد';

  @override
  String cancelNotRefundedTitle(String amount) {
    return '$amount غير مستردة';
  }

  @override
  String cancelLateReason(String name) {
    return 'موعد الاستلام قريب. يغطي هذا وقت $name وخدمة Wassla.';
  }

  @override
  String cancelFreeUntil(String deadline) {
    return 'مجاني حتى $deadline';
  }

  @override
  String get cancelFullRefund => 'سيُسترجع لك المبلغ كاملاً.';

  @override
  String get cancelWithCompensation =>
      'لأن الوقت اقترب من الاستلام، لا يُسترد جزء من دفعتك. يغطي هذا الجزء وقت المسافر وخدمة Wassla.';

  @override
  String get cancelNotAllowedTitle => 'لا يمكن إلغاء هذا هنا';

  @override
  String get cancelAfterPickupBody =>
      'تم استلام الطرد بالفعل. إذا كان هناك خطأ ما، افتح نزاعًا بدلاً من ذلك.';

  @override
  String get cancelOutcomeTitle => 'ماذا سيحدث';

  @override
  String get cancelCancelledTitle => 'ملغى';

  @override
  String get cancelRefundOnWay => 'استردادك في الطريق.';

  @override
  String get ratingTitle => 'كيف كانت تجربتك؟';

  @override
  String ratingHowWas(String name) {
    return 'كيف كان $name؟';
  }

  @override
  String ratingBlindNoteNamed(String name) {
    return 'سيراه $name بعد أن يكتب كل منكما تقييمه، أو عند انتهاء المهلة.';
  }

  @override
  String get ratingSenderPrompt => 'قيّم المسافر';

  @override
  String get ratingTravelerPrompt => 'قيّم المُرسِل';

  @override
  String ratingScoreLabel(int score) {
    return '$score من 5';
  }

  @override
  String get ratingTagsLabel => 'ما الذي لفت انتباهك؟';

  @override
  String get ratingTagCommunication => 'تواصل جيد';

  @override
  String get ratingTagPunctual => 'في الموعد';

  @override
  String get ratingTagCarefulHandling => 'عناية بالطرد';

  @override
  String get ratingTagClearInstructions => 'تعليمات واضحة';

  @override
  String get ratingTagFriendly => 'تعامل ودود';

  @override
  String get ratingTagLate => 'تأخير';

  @override
  String get ratingTagPoorCommunication => 'تواصل ضعيف';

  @override
  String get ratingTagDamaged => 'طرد متضرر';

  @override
  String get ratingCommentLabel => 'أي شيء آخر؟ (اختياري)';

  @override
  String get ratingSubmit => 'إرسال تقييمي';

  @override
  String get ratingWaitingForOther =>
      'تم حفظ تقييمك. ستراه بمجرد أن يقيّمك الطرف الآخر أيضًا.';

  @override
  String get ratingHiddenUntilBoth => 'مخفي حتى تقيّما كلاكما';

  @override
  String get ratingWindowClosed => 'أُغلقت فترة التقييم.';

  @override
  String get ratingEmptyTitle => 'لا توجد تقييمات بعد';

  @override
  String get ratingEmptyBody => 'تظهر التقييمات بعد اكتمال التوصيل.';

  @override
  String get boostExplainer => 'يرى المسافرون طردك أولًا.';

  @override
  String get chatTitle => 'الرسائل';

  @override
  String get chatEmptyTitle => 'لا توجد محادثات';

  @override
  String get chatEmptyBody => 'تُفتح المحادثة بمجرد دفع التوصيل.';

  @override
  String get chatThreadEmptyTitle => 'ابدأ بالسلام';

  @override
  String get chatThreadEmptyBody => 'اتفقا على مكان اللقاء ووقته.';

  @override
  String get chatComposerHint => 'اكتب رسالة';

  @override
  String get chatSend => 'إرسال';

  @override
  String get chatSending => 'جارٍ الإرسال…';

  @override
  String get chatClosedTitle => 'هذه المحادثة مغلقة';

  @override
  String get chatClosedBody =>
      'لا يزال بإمكانك قراءتها، لكن لا يمكن إرسال رسائل جديدة.';

  @override
  String get chatUnavailableTitle => 'المحادثة غير متاحة بعد';

  @override
  String get chatUnavailableBody =>
      'تُفتح المحادثة لهذا التوصيل بمجرد تأكيد الدفع.';

  @override
  String get chatNeverShareCodes => 'لا ترسل رمزًا سريًا هنا أبدًا.';

  @override
  String get chatAddPhoto => 'إضافة صورة';

  @override
  String get chatPhotoSheetTitle => 'إرسال صورة';

  @override
  String get chatPhotoTake => 'التقاط صورة';

  @override
  String get chatPhotoChoose => 'اختيار من صورك';

  @override
  String get chatPhotoLimitHint => 'حتى 5 صور في المرة الواحدة';

  @override
  String chatPhotoPreviewTo(String name) {
    return 'إلى $name';
  }

  @override
  String get chatPhotoCaptionHint => 'أضف بضع كلمات';

  @override
  String get chatPhotoRemove => 'إزالة الصورة';

  @override
  String get chatPhotoAddMore => 'إضافة صور أخرى';

  @override
  String get chatPhotoExpired => 'لم تعد الصورة متاحة';

  @override
  String get chatPhotoTapToReload => 'اضغط للتحميل مرة أخرى';

  @override
  String get chatPhotoLastMessage => 'صورة';

  @override
  String chatPhotoFrom(String name, String time) {
    return 'صورة من $name، $time';
  }

  @override
  String chatPhotoMine(String time) {
    return 'صورتك، $time';
  }

  @override
  String chatPhotoFromNoTime(String name) {
    return 'صورة من $name';
  }

  @override
  String get chatPhotoMineNoTime => 'صورتك';

  @override
  String get chatPhotoCloseViewer => 'إغلاق الصورة';

  @override
  String get chatPhotoInvalid => 'تعذّر إرسال هذه الصورة. اختر صورة أخرى.';

  @override
  String get chatMessageNotSent => 'لم يُرسل، لكنه ما زال هنا.';

  @override
  String get chatTryAgain => 'إعادة المحاولة';

  @override
  String get chatDeletePending => 'حذف';

  @override
  String get chatOfflineBanner =>
      'لا يوجد إنترنت. ستُرسل رسائلك عند عودة الاتصال.';

  @override
  String get notificationsTitle => 'الإشعارات';

  @override
  String get notificationsMarkAllRead => 'تعليم الكل كمقروء';

  @override
  String get notificationsEmptyTitle => 'لا شيء جديد';

  @override
  String get notificationsEmptyBody =>
      'تظهر هنا العروض والمدفوعات وتحديثات التوصيل.';

  @override
  String get profileTitle => 'الحساب';

  @override
  String get profilePhotoTitle => 'الصورة الشخصية';

  @override
  String get profilePhotoHelpEmpty =>
      'أضف صورة ليتعرّف عليك الآخرون. الصورة اختيارية. كل من يرى اسمك الأول يرى صورتك أيضاً، بمن فيهم الزوّار.';

  @override
  String get profilePhotoHelpActive =>
      'كل من يرى اسمك الأول يرى هذه الصورة أيضاً، بمن فيهم الزوّار.';

  @override
  String get profilePhotoTake => 'التقاط صورة';

  @override
  String get profilePhotoChoose => 'اختيار من المعرض';

  @override
  String get profilePhotoRemove => 'إزالة الصورة';

  @override
  String get profilePhotoView => 'عرض الصورة';

  @override
  String get profilePhotoUploading => 'جارٍ رفع صورتك…';

  @override
  String get profilePhotoUpdated => 'تم تحديث الصورة';

  @override
  String get profilePhotoRemoved => 'تمت إزالة الصورة';

  @override
  String get profilePhotoRemoveTitle => 'إزالة صورتك؟';

  @override
  String get profilePhotoRemoveBody =>
      'سيرى الآخرون الحروف الأولى من اسمك بدلاً منها. يمكنك إضافة صورة جديدة في أي وقت.';

  @override
  String get profilePhotoWassla => 'أزالت Wassla صورتك';

  @override
  String get profilePhotoWasslaBody =>
      'لم تلتزم الصورة بقواعدنا. يمكنك إضافة صورة أخرى.';

  @override
  String profilePhotoWasslaReason(String reason) {
    return 'السبب: $reason';
  }

  @override
  String get profilePhotoDismiss => 'إغلاق';

  @override
  String get profilePhotoTooLarge =>
      'هذه الصورة كبيرة جداً. اختر صورة أقل من 10 ميغابايت.';

  @override
  String get profilePhotoTypeNotAllowed =>
      'نوع الملف غير مقبول. استخدم صورة JPEG أو PNG أو WebP.';

  @override
  String get profilePhotoAccountInactive =>
      'لا يمكن لحسابك إضافة صورة حالياً. تواصل مع الدعم إذا ظننت أن هذا خطأ.';

  @override
  String get profilePhotoStorageUnavailable =>
      'تخزين الصور غير متاح حالياً. ما زالت صورتك محدّدة. أعد المحاولة بعد قليل.';

  @override
  String get profilePhotoOffline =>
      'أنت غير متصل بالإنترنت. ما زالت صورتك محدّدة. أعد المحاولة عند عودة الاتصال.';

  @override
  String get profilePhotoFailed =>
      'لم يتم رفع صورتك. ما زالت محدّدة. أعد المحاولة.';

  @override
  String get profilePhotoChanged =>
      'تغيّرت صورتك منذ فتح هذه الصفحة. هذه هي الصورة الحالية: أعد المحاولة لاستبدالها.';

  @override
  String get profilePhotoPickFailed =>
      'تعذّر فتح الكاميرا أو الصور. تأكد من السماح لتطبيق Wassla باستخدامهما في إعدادات جهازك.';

  @override
  String get profilePhotoUnreadable =>
      'تعذّرت قراءة هذه الصورة. اخترها مرة أخرى.';

  @override
  String get photoPickBlocked =>
      'تعذّر فتح الكاميرا أو الصور بشكل آمن الآن. أعد المحاولة بعد قليل.';

  @override
  String get profilePhotoUncertain =>
      'لم نتأكد أن هذه هي الصورة التي اخترتها، لذلك لم تُستخدم. اخترها مرة أخرى.';

  @override
  String get profilePhotoPrepareFailed =>
      'تعذّر تجهيز هذه الصورة. أعد المحاولة أو اختر صورة أخرى.';

  @override
  String get profilePhotoDiscard => 'تجاهل هذه الصورة';

  @override
  String get profileVerification => 'التحقق من الهوية';

  @override
  String get profileNotificationSettings => 'الإشعارات';

  @override
  String get profileLanguage => 'اللغة';

  @override
  String get profileLanguageSystem => 'لغة الجهاز';

  @override
  String get profileAppLanguage => 'لغة التطبيق';

  @override
  String get profileAppLanguageHelp =>
      'ما تقرأه داخل Wassla. محفوظ على هذا الهاتف.';

  @override
  String get profileEmailLanguage => 'لغة الرسائل';

  @override
  String get profileEmailLanguageHelp =>
      'اللغة التي نراسلك بها: المدفوعات والتحقق والتوصيل والنزاعات وأمان الحساب. محفوظة في حسابك.';

  @override
  String get profileEmailLanguageSaved => 'تم تحديث لغة الرسائل';

  @override
  String get profileTerms => 'شروط الخدمة';

  @override
  String get profilePrivacy => 'سياسة الخصوصية';

  @override
  String get profileLinkOpenFailed =>
      'تعذّر علينا فتح هذه الصفحة. تأكد من تثبيت متصفح.';

  @override
  String get profileCurrency => 'العملة';

  @override
  String get currencyTitle => 'عملتك';

  @override
  String get currencyHelp =>
      'تظهر الأسعار بهذه العملة. نختارها في البداية حسب هاتفك.';

  @override
  String currencyName(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'EUR': 'يورو',
      'AED': 'درهم إماراتي',
      'USD': 'دولار أمريكي',
      'GBP': 'جنيه إسترليني',
      'CAD': 'دولار كندي',
      'CHF': 'فرنك سويسري',
      'MAD': 'درهم مغربي',
      'SAR': 'ريال سعودي',
      'QAR': 'ريال قطري',
      'TRY': 'ليرة تركية',
      'CNY': 'يوان صيني',
      'other': '$code',
    });
    return '$_temp0';
  }

  @override
  String get profileAppearance => 'فاتح أو داكن';

  @override
  String get profileAppearanceSystem => 'مطابقة الجهاز';

  @override
  String get profileAppearanceLight => 'فاتح';

  @override
  String get profileAppearanceDark => 'داكن';

  @override
  String get profileEmailVerified => 'تم التحقق من البريد الإلكتروني';

  @override
  String get profileEmailUnverified => 'لم يتم التحقق من البريد الإلكتروني';

  @override
  String profileMemberSince(String date) {
    return 'مع Wassla منذ $date';
  }

  @override
  String profileVersion(String version) {
    return 'الإصدار $version';
  }

  @override
  String get locationSearchTitle => 'اختر مكانًا';

  @override
  String get locationSearchHint => 'ابحث عن بلدية أو مطار';

  @override
  String get locationSearchStart => 'اكتب اسم بلدية أو مدينة أو مطار';

  @override
  String placeTierWilaya(String name) {
    return 'ولاية $name';
  }

  @override
  String placeTierDepartment(String name) {
    return 'مقاطعة $name';
  }

  @override
  String placeTierRegion(String name) {
    return 'منطقة $name';
  }

  @override
  String placeTierProvince(String name) {
    return 'إقليم $name';
  }

  @override
  String placeTierAutonomousCommunity(String name) {
    return 'منطقة $name ذاتية الحكم';
  }

  @override
  String placeTierState(String name) {
    return 'ولاية $name';
  }

  @override
  String placeTierDistrict(String name) {
    return 'دائرة $name';
  }

  @override
  String get locationTypeAirport => 'مطار';

  @override
  String locationAirportServesPlace(String place) {
    return 'يخدم $place';
  }

  @override
  String locationAirportNearPlace(String place) {
    return 'بالقرب من $place';
  }

  @override
  String locationAirportNearbyDistance(String distance) {
    return 'مطار قريب · $distance كم';
  }

  @override
  String get locationHiddenUntilFunded => 'العنوان الدقيق متاح بعد الدفع';

  @override
  String get locationSearchEmptyTitle => 'لا توجد نتائج';

  @override
  String get countryNameAlgeria => 'الجزائر';

  @override
  String get countryNameFrance => 'فرنسا';

  @override
  String get countryNameSpain => 'إسبانيا';

  @override
  String get countryNameGermany => 'ألمانيا';

  @override
  String get countryNameUnitedKingdom => 'المملكة المتحدة';

  @override
  String get countryNamePortugal => 'البرتغال';

  @override
  String get countryNameTurkiye => 'تركيا';

  @override
  String get countryNameUnitedArabEmirates => 'الإمارات العربية المتحدة';

  @override
  String get countryNameChina => 'الصين';

  @override
  String get countryNameQatar => 'قطر';

  @override
  String get countryNameSaudiArabia => 'المملكة العربية السعودية';

  @override
  String get countryNameCanada => 'كندا';

  @override
  String get countryNameUnitedStates => 'الولايات المتحدة';

  @override
  String get countryNameMorocco => 'المغرب';

  @override
  String get countryNameTunisia => 'تونس';

  @override
  String get countryNameBelgium => 'بلجيكا';

  @override
  String get countryNameNetherlands => 'هولندا';

  @override
  String get countryNameItaly => 'إيطاليا';

  @override
  String get countryNameSwitzerland => 'سويسرا';

  @override
  String get locationCountryQuestion => 'أي بلد؟';

  @override
  String get locationChangeCountry => 'تغيير';

  @override
  String get locationCountriesUnavailable =>
      'لا تتوفر أي بلدان في الوقت الحالي.';

  @override
  String get locationSelectCountryBody =>
      'اختر بلدًا في الأعلى، ثم ابحث عن المدينة أو البلدية أو المطار.';

  @override
  String get locationSearchReadyTitle => 'جاهز متى شئت';

  @override
  String get locationSearchHintAirports => 'ابحث عن مطار';

  @override
  String get locationSearchStartAirports =>
      'اكتب اسم المطار أو رمزه المكوّن من ثلاثة أحرف.';

  @override
  String get locationAirportsOnly =>
      'هذه المرحلة بالطائرة، لذا تُعرض المطارات فقط.';

  @override
  String locationAirportsForCity(String city) {
    return 'مطارات $city';
  }

  @override
  String locationNoAirportsForCity(String city) {
    return 'لم يُعثر على مطار في $city. ابحث عن أقرب مطار.';
  }

  @override
  String get locationCurrentSelection => 'المحدَّد حاليًا';

  @override
  String locationSearchNoMatch(String query) {
    return 'لا شيء هنا يطابق «$query». تحقّق من الإملاء، أو جرّب أقرب مدينة كبيرة.';
  }

  @override
  String locationSearchNoMatchAirports(String query) {
    return 'لا يوجد مطار هنا يطابق «$query». جرّب اسم المدينة، أو الرمز المكوّن من ثلاثة أحرف.';
  }

  @override
  String get timelineTitle => 'التقدّم';

  @override
  String get timelineDone => 'تم';

  @override
  String get a11yStatusPrefix => 'الحالة';

  @override
  String get a11yMoneyAmount => 'المبلغ';

  @override
  String get a11yRequiredField => 'مطلوب';

  @override
  String get a11yCloseSheet => 'إغلاق';

  @override
  String get a11yLoadingContent => 'جارٍ تحميل المحتوى';

  @override
  String get a11ySelected => 'محدد';

  @override
  String get a11yNotSelected => 'غير محدد';

  @override
  String get a11yExpandSection => 'توسيع';

  @override
  String get a11yCollapseSection => 'طيّ';

  @override
  String get disputeCategoryNotDelivered => 'لم يصل أبدًا';

  @override
  String get disputeCategoryDamaged => 'وصل تالفًا';

  @override
  String get disputeCategoryWrongItem => 'غرض خاطئ';

  @override
  String get disputeCategoryLate => 'وصل متأخرًا جدًا';

  @override
  String get disputeCategoryNotAsDescribed => 'الطرد ليس كما وُصِف';

  @override
  String get disputeCategoryNoShow => 'لم يحضر الطرف الآخر';

  @override
  String get disputeCategorySenderNoShow => 'لم يحضر المُرسِل';

  @override
  String get disputeCategoryPayment => 'هناك خطأ ما يتعلق بالمال';

  @override
  String get disputeCategoryOther => 'شيء آخر';

  @override
  String unitWeightKg(String value) {
    return '$value كغ';
  }

  @override
  String unitDimensions(String length, String width, String height) {
    return '$length × $width × $height سم';
  }

  @override
  String unitCapacityKg(String value) {
    return '$value كغ متاحة';
  }

  @override
  String unitDurationH(int hours) {
    return '$hours س';
  }

  @override
  String unitDurationHm(int hours, int minutes) {
    return '$hours س $minutes د';
  }

  @override
  String unitDurationM(int minutes) {
    return '$minutes د';
  }

  @override
  String distanceUnder(String max) {
    return 'أقل من $max كم';
  }

  @override
  String distanceBetween(String min, String max) {
    return '$min–$max كم';
  }

  @override
  String distanceOver(String min) {
    return 'أكثر من $min كم';
  }

  @override
  String get homeVerifyIdentityTitle => 'تحقق من هويتك';

  @override
  String get homeVerifyIdentityBody =>
      'يجب التحقق من هوية المسافرين قبل أن تصبح الرحلة منشورة.';

  @override
  String get homeAttentionOfferAwaiting => 'هناك عرض بانتظار ردك';

  @override
  String journeyLegCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مرحلة',
      many: '$count مرحلة',
      few: '$count مراحل',
      two: 'مرحلتان',
      one: 'مرحلة واحدة',
      zero: 'لا مراحل',
    );
    return '$_temp0';
  }

  @override
  String journeyProofNeeded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تذكرة تحتاج إلى التحقق',
      many: '$count تذكرة تحتاج إلى التحقق',
      few: '$count تذاكر تحتاج إلى التحقق',
      two: 'تذكرتان تحتاجان إلى التحقق',
      one: 'تذكرة واحدة تحتاج إلى التحقق',
      zero: 'لا تذاكر تحتاج إلى التحقق',
    );
    return '$_temp0';
  }

  @override
  String get onboardingGetStarted => 'إنشاء حساب';

  @override
  String onboardingPageOf(int current, int total) {
    return 'الصفحة $current من $total';
  }

  @override
  String get authInvalidCredentials =>
      'البريد الإلكتروني أو كلمة المرور غير صحيحة';

  @override
  String get authShowPassword => 'إظهار كلمة المرور';

  @override
  String get authHidePassword => 'إخفاء كلمة المرور';

  @override
  String get authPhone => 'الهاتف';

  @override
  String get authResetCodeSent =>
      'إذا كان هذا العنوان مرتبطًا بحساب، فقد أرسلنا إليه رمزًا مكونًا من ستة أرقام.';

  @override
  String get authChallengeTitle => 'تحقّق من بريدك الإلكتروني';

  @override
  String get authChallengeSignIn =>
      'إذا كان بريدك الإلكتروني وكلمة المرور صحيحين، فستتلقى رمزًا من ستة أرقام. إذا لم يصلك شيء، ارجع وتحقّق من بياناتك.';

  @override
  String get authChallengeReset =>
      'إذا كانت بيانات إعادة تعيين كلمة المرور صحيحة، فستتلقى رمزًا ثانيًا من ستة أرقام. أدخل الرمز الجديد هنا.';

  @override
  String get authChallengeCode => 'الرمز الجديد من البريد الإلكتروني';

  @override
  String get authChallengeInvalid =>
      'الرمز غير صحيح أو انتهت صلاحيته. حاول مجددًا أو اطلب رمزًا جديدًا.';

  @override
  String get authChallengeWait => 'يمكنك طلب رمز آخر بعد دقيقة واحدة.';

  @override
  String get authResetCodeLabel => 'رمز من ستة أرقام';

  @override
  String get authNewPassword => 'كلمة المرور الجديدة';

  @override
  String get authResetDone =>
      'تم تغيير كلمة المرور. تم تسجيل خروجك من كل مكان. سجّل الدخول بكلمة المرور الجديدة.';

  @override
  String get authSendCode => 'إرسال الرمز';

  @override
  String get authResendCode => 'إرسال رمز جديد';

  @override
  String get authVerifyDone => 'تم التحقق من البريد الإلكتروني';

  @override
  String get authTermsHeadline => 'خطوة أخيرة';

  @override
  String get authTermsBody =>
      'لمواصلة استخدام Wassla، أكّد أن عمرك 18 عامًا أو أكثر وأنك توافق على شروطنا.';

  @override
  String get authTermsAcceptPrefix => 'عمري 18 عامًا أو أكثر وأوافق على ';

  @override
  String get authTermsAcceptAnd => ' و';

  @override
  String get authTermsAcceptEnd => '.';

  @override
  String get authTermsAccept => 'أوافق وأتابع';

  @override
  String get authTermsRequired => 'حدّد المربع لقبول الشروط.';

  @override
  String get authVerifyNoCode =>
      'لم يصلك شيء؟ تحقق من مجلد الرسائل غير المرغوب فيها، ثم اطلب رمزًا جديدًا. الرمز في أحدث رسالة فقط هو الذي يعمل.';

  @override
  String get kycFileTooLarge =>
      'هذه الصورة كبيرة جدًا. يجب ألا يتجاوز حجم كل صورة 8 ميغابايت.';

  @override
  String get kycFileTypeNotAllowed => 'لا تُقبل إلا صور JPEG وPNG.';

  @override
  String get kycUploading => 'جارٍ إرسال مستنداتك…';

  @override
  String get kycSubmitAction => 'أرسل صوري';

  @override
  String get kycSubmitted => 'تم استلام المستندات. سنراجعها قريبًا.';

  @override
  String get kycSelfieHelp => 'صورة واضحة لوجهك تُلتقط الآن. نقارنها بمستندك.';

  @override
  String get kycUnavailable =>
      'التحقق غير متاح مؤقتًا. يُرجى إعادة المحاولة قريبًا.';

  @override
  String get chatBlockedPayAction => 'الذهاب إلى الدفع';

  @override
  String get paymentProviderNewCheckoutsDisabled =>
      'لا يتم قبول مدفوعات جديدة حاليًا';

  @override
  String get paymentProviderPickAnother => 'جرّب وسيلة دفع أخرى.';

  @override
  String get paymentContinueAction => 'متابعة الدفع';

  @override
  String get paymentWaitingTitle => 'دفعتك في انتظار الإتمام';

  @override
  String get paymentWaitingBody =>
      'بدأت هذه الدفعة ولم تُكملها. تابِع من حيث توقفت، أو ابدأ من جديد.';

  @override
  String get paymentOpenFailedTitle => 'تعذّر علينا فتح صفحة الدفع';

  @override
  String get paymentOpenFailedBody =>
      'لم يتم تأكيد دفعتك. أعد المحاولة، أو ابدأ من جديد بصفحة دفع جديدة.';

  @override
  String get paymentStartOver => 'البدء من جديد';

  @override
  String get paymentCopyLink => 'نسخ رابط الدفع';

  @override
  String get paymentPayAnotherWay => 'أو ادفع بطريقة أخرى';

  @override
  String get paymentCheckAgain => 'تحقق مرة أخرى';

  @override
  String get paymentNothingOutstandingTitle => 'لا يوجد ما يجب دفعه';

  @override
  String get paymentNothingOutstandingBody => 'تمت تسوية هذا بالفعل.';

  @override
  String get paymentOrderClosedTitle => 'لا يمكن دفع هذا الآن';

  @override
  String get paymentOrderClosedBody =>
      'تم إغلاق هذا الدفع أو استرداده، لذا لا يمكن فتح عملية دفع جديدة.';

  @override
  String get paymentProofRequiredTitle => 'أصبح الإثبات مطلوبًا الآن';

  @override
  String get paymentProofRequiredBody =>
      'تغيّر الإثبات المطلوب لهذه الشحنة بعد نشرها. ألغِ هذه الشحنة غير المدفوعة وانشرها من جديد مع الإثبات المطلوب.';

  @override
  String get requestReadyUntil => 'متاح للاستلام حتى';

  @override
  String get requestPickupToday => 'اليوم';

  @override
  String get requestPickupTomorrow => 'غدًا';

  @override
  String get requestPickupNext7 => 'الأيام السبعة القادمة';

  @override
  String get requestPickupChooseDates => 'اختر التواريخ';

  @override
  String get requestReadyWindow => 'فترة استلام الطرد';

  @override
  String get requestReadyWindowHelp =>
      'يمكن للمسافر استلام الطرد خلال هذه الفترة والمغادرة بعد انتهائها إذا أمكنه التسليم في الموعد المحدد.';

  @override
  String get requestDeadlineHelp =>
      'اختر آخر موعد للتسليم عند نهاية فترة الاستلام أو بعدها.';

  @override
  String get requestDeadlineSameDay => 'في اليوم نفسه';

  @override
  String get requestDeadlineNextDay => 'في اليوم التالي';

  @override
  String get requestDeadlineThreeDays => 'خلال 3 أيام';

  @override
  String get requestDeadlineChoose => 'اختر تاريخًا';

  @override
  String get requestCategoryDocuments => 'مستندات';

  @override
  String get requestCategorySmallBox => 'صندوق';

  @override
  String get requestCategoryElectronics => 'إلكترونيات';

  @override
  String get requestCategoryClothing => 'ملابس';

  @override
  String get requestCategoryMedicine => 'أدوية';

  @override
  String get requestCategoryFood => 'أغذية';

  @override
  String get requestCategoryBeautyCare => 'الجمال والعناية';

  @override
  String get requestCategoryOther => 'شيء آخر';

  @override
  String get requestReviewTitle => 'هل هذا صحيح؟';

  @override
  String get requestConfirmEmailFirst =>
      'أكّد بريدك الإلكتروني قبل نشر هذا الطرد. يمكنك فعل ذلك الآن ثم المتابعة هنا.';

  @override
  String get requestDraftKept => 'احتفظنا بما أدخلته في المرة السابقة.';

  @override
  String get requestPostAction => 'متابعة';

  @override
  String get requestDetailTitle => 'طلبك';

  @override
  String get requestRouteNotRecorded => 'لم يُسجَّل المسار';

  @override
  String get requestMatchesSection => 'من سألتهم';

  @override
  String get requestNotPublishedTitle => 'لم يُنشر بعد';

  @override
  String get requestAwaitingDepositNotice => 'يراه المسافرون بعد أن تدفع.';

  @override
  String get requestFindTravelers => 'ابحث عن مسافرين';

  @override
  String get requestCancelAction => 'إلغاء هذا الطرد';

  @override
  String get requestCancelConfirmTitle => 'إلغاء هذا الطلب؟';

  @override
  String get requestCancelConfirmBody =>
      'لن يظهر طردك للمسافرين. ستسترد المبلغ كاملًا بما في ذلك أي تعزيز مدفوع.';

  @override
  String get requestCancelled => 'تم إلغاء الطلب';

  @override
  String get requestCancelNotCancellableBody =>
      'تمت مطابقة مسافر مع هذا الطلب بالفعل، لذا لا يمكن إلغاؤه هنا.';

  @override
  String get requestCancelViaDealBody =>
      'أصبح هذا الطلب توصيلاً. ألغِه من صفحة التوصيل بدلاً من ذلك.';

  @override
  String requestPhotoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count صورة',
      many: '$count صورة',
      few: '$count صور',
      two: 'صورتان',
      one: 'صورة واحدة',
      zero: 'لا صور',
    );
    return '$_temp0';
  }

  @override
  String get requestNotFragile => 'لا';

  @override
  String get requestFragileYes => 'يُتعامل معه بحذر';

  @override
  String get requestTargetedNotice =>
      'لقد وجّهت هذا الطلب إلى مسافر واحد. لا يمكن لأي شخص آخر رؤيته.';

  @override
  String get discoveryProposeBlocked =>
      'تعذّر علينا تحديد أي جزء من هذه الرحلة يناسب طردك. حدّث الصفحة وأعد المحاولة.';

  @override
  String get discoveryViewOffer => 'مشاهدة العرض';

  @override
  String get discoveryDeclinedChooseAnother =>
      'رفض هذا المسافر هذا الطرد. اختر مسافرًا آخر.';

  @override
  String get discoveryOfferAlreadyPending =>
      'لقد طلبت من هذا المسافر حمل هذا الطرد بالفعل.';

  @override
  String get discoveryLegRangeMoved =>
      'تغيّر مسار هذا المسافر بينما كنت تتصفح. لقد حدّثناه.';

  @override
  String discoveryIncompatibleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'لم يعد هذا المسافر يناسب طردك، لـ$count سبب.',
      many: 'لم يعد هذا المسافر يناسب طردك، لـ$count سببًا.',
      few: 'لم يعد هذا المسافر يناسب طردك، لـ$count أسباب.',
      two: 'لم يعد هذا المسافر يناسب طردك، لسببين.',
      one: 'لم يعد هذا المسافر يناسب طردك، لسبب واحد.',
    );
    return '$_temp0';
  }

  @override
  String get boostCompatibilityNote =>
      'لا يراه إلا المسافرون القادرون على حمله. التعزيز لا يغيّر ذلك.';

  @override
  String get moneyBaseReward => 'مكافأة التوصيل الأساسية';

  @override
  String get moneyBoostBonus => 'مكافأة التعزيز';

  @override
  String get validationReadyWindowOrder =>
      'يجب أن تنتهي فترة الاستلام بعد بدايتها';

  @override
  String validationWeightRange(String min, String max) {
    return 'أدخل وزنًا بين $min و$max كغ';
  }

  @override
  String get dealStepAgreed => 'تم الاتفاق على الشروط';

  @override
  String get dealStepPaid => 'تم الاحتفاظ بالدفعة';

  @override
  String get dealStepRecipient => 'تمت إضافة المستلِم';

  @override
  String get dealStepPickedUp => 'تم استلام الطرد';

  @override
  String get dealStepDelivered => 'تم التوصيل';

  @override
  String get dealStepProtection => 'دفعة محمية';

  @override
  String get dealStepCompleted => 'مكتمل';

  @override
  String get dealOpenChat => 'مراسلة';

  @override
  String get dealActionPay => 'ادفع الآن';

  @override
  String get dealActionRecipient => 'إضافة مستلِم';

  @override
  String get dealActionPickup => 'الاستلام';

  @override
  String get dealActionDelivery => 'التوصيل';

  @override
  String get dealActionDispute => 'فتح نزاع';

  @override
  String get dealActionCancel => 'إلغاء هذا التوصيل';

  @override
  String get dealActionRate => 'إضافة تقييم';

  @override
  String dealFundingDeadline(String time) {
    return 'ادفع قبل $time وإلا سيتم تحرير المساحة';
  }

  @override
  String get dealTravelerAwaitingPayment =>
      'بانتظار دفع المرسل للمبلغ المتبقي.';

  @override
  String get dealTravelerPaymentFunded => 'تم تأكيد دفعة المُرسِل وهي محمية.';

  @override
  String get ratingBlindNote =>
      'لن يرى أي منكما تقييم الآخر حتى تتركا كلاكما تقييمًا، أو تُغلق الفترة.';

  @override
  String get ratingSubmittedTitle => 'تم حفظ التقييم';

  @override
  String get ratingClosedTitle => 'انتهت مدة التقييم';

  @override
  String get ratingTheirsTitle => 'تقييم الطرف الآخر';

  @override
  String get ratingRevealedNote =>
      'لقد قيّمتما بعضكما، لذلك أصبح التقييمان ظاهرين لكليكما.';

  @override
  String get pickupTitle => 'الاستلام';

  @override
  String get deliverySafetyWaitingTitle => 'فترة الأمان قيد الانتظار';

  @override
  String get deliverySafetyWaitingSenderBody =>
      'تم تأكيد الاستلام. يصبح تأكيد التوصيل متاحًا بعد فترة الأمان؛ وعندها يرسل Wassla رمز التسليم إلى المستلِم عبر البريد الإلكتروني.';

  @override
  String get deliverySafetyWaitingTravelerBody =>
      'تم تأكيد الاستلام. واصل الطريق إلى المستلم. بعد فترة الأمان، دعه يتفقد الطرد واطلب منه رمزه. لن يعرضه Wassla لك مطلقًا.';

  @override
  String get pickupNotFundedBody =>
      'لم يتأكد دفع ثمن هذا التسليم بعد. حاول مرة أخرى بعد تأكيده.';

  @override
  String get pickupNotReadyBody =>
      'هذا التسليم ليس جاهزًا للاستلام بعد. حاول مرة أخرى في وقت الاستلام.';

  @override
  String get pickupAlreadyConfirmedBody =>
      'تم تأكيد الاستلام بالفعل على هذا التسليم. تظهر الحالة المحدَّثة أدناه.';

  @override
  String get recipientRequiredTravelerBody =>
      'المُرسِل وحده يستطيع حل ذلك: عليه إضافة المستلِم أولًا.';

  @override
  String get codeRequiresNewCodeBody =>
      'لم يعد هذا الرمز صالحًا. اطلب من المُرسِل إصدار رمز جديد ثم حاول مرة أخرى.';

  @override
  String codeRateLimitedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'عدد كبير جدًا من المحاولات. انتظر $count ثانية وأعد المحاولة.',
      many: 'عدد كبير جدًا من المحاولات. انتظر $count ثانية وأعد المحاولة.',
      few: 'عدد كبير جدًا من المحاولات. انتظر $count ثوانٍ وأعد المحاولة.',
      two: 'عدد كبير جدًا من المحاولات. انتظر ثانيتين وأعد المحاولة.',
      one: 'عدد كبير جدًا من المحاولات. انتظر ثانية وأعد المحاولة.',
    );
    return '$_temp0';
  }

  @override
  String get deliveryTitle => 'التوصيل';

  @override
  String get deliverySenderExplainer =>
      'يتفقد المستلم الطرد، ثم يعطي هذا الرمز للمسافر.';

  @override
  String get deliveryCodeSentToRecipientUnknown =>
      'أرسلنا الرمز بالبريد الإلكتروني إلى المستلِم.';

  @override
  String get deliveryCodeBufferOpenBody =>
      'لا يزال رمز التسليم مقفلًا. انتظر انتهاء فترة الأمان ثم حاول مرة أخرى.';

  @override
  String get deliveryNotInCarriageBody =>
      'هذا التوصيل ليس في الطريق، لذا لا يمكن إصدار رمز جديد. حاول مرة أخرى بعد استلام الطرد.';

  @override
  String get deliveryAwaitingTitle => 'ليس بعد';

  @override
  String get deliveryAwaitingSenderBody =>
      'يظهر رمز التسليم هنا بمجرد استلام الطرد.';

  @override
  String get deliveryAwaitingTravelerBody =>
      'أكّد الاستلام أولًا. عند التسليم، دع المستلم يتفقد الطرد ثم اكتب رمزه.';

  @override
  String get protectionEndsInLabel => 'تنتهي خلال';

  @override
  String get payoutAmountLabel => 'المبلغ';

  @override
  String get payoutEligibleLabel => 'متوقعة';

  @override
  String get disputeViewAction => 'عرض النزاع';

  @override
  String get disputeOpened => 'تم فتح النزاع';

  @override
  String get disputeExistingOpenedBody =>
      'لديك بالفعل نزاع مفتوح على هذا التوصيل. لقد أخذناك إليه.';

  @override
  String get disputeFreezesPayoutBody =>
      'نستمع إلى الطرفين ثم نقرر. الاسترداد غير مضمون.';

  @override
  String get disputeNotAvailableTitle => 'لا يمكنك فتح نزاع بعد';

  @override
  String get disputeNotAvailableBody =>
      'يمكن فتح نزاع بمجرد استلام الطرد. قبل ذلك، ألغِ التوصيل بدلاً من ذلك.';

  @override
  String get disputeAlreadyResolvedBody =>
      'توجد بالفعل تسوية نزاع على هذا التوصيل.';

  @override
  String get disputeDetailTitle => 'النزاع';

  @override
  String get disputeReasonLabel => 'ما تم الإبلاغ عنه';

  @override
  String get disputeOpenedByLabel => 'فتحه';

  @override
  String get disputeOpenedBySender => 'المُرسِل';

  @override
  String get disputeOpenedByTraveler => 'المسافر';

  @override
  String get disputeOpenedAtLabel => 'تاريخ الفتح';

  @override
  String get disputeProtectionEndsLabel => 'تنتهي فترة الحماية';

  @override
  String get disputePayoutFrozenTitle => 'المال موقوف مؤقتًا';

  @override
  String get disputePayoutFrozenTravelerTitle => 'الدفع لك موقوف مؤقتًا';

  @override
  String get disputePayoutSettledBody => 'حُوِّلت الأرباح قبل فتح هذا النزاع.';

  @override
  String get disputeOutcomeTravelerPaidSender =>
      'قررت Wassla لصالح المسافر: يُدفع المبلغ إليه.';

  @override
  String get disputeOutcomeTravelerPaidTraveler =>
      'قررت Wassla لصالحك: يُدفع المبلغ إليك.';

  @override
  String get disputeOutcomeRefundedSender =>
      'قررت Wassla لصالحك: يُستردّ المبلغ إليك.';

  @override
  String get disputeOutcomeRefundedTraveler =>
      'قررت Wassla لصالح المُرسِل: يُستردّ المبلغ إليه.';

  @override
  String get disputeOutcomeSplitSender =>
      'قررت Wassla تقاسم المبلغ: يُستردّ لك جزء ويُدفع الجزء الآخر إلى المسافر.';

  @override
  String get disputeOutcomeSplitTraveler =>
      'قررت Wassla تقاسم المبلغ: يُدفع لك جزء ويُستردّ الجزء الآخر إلى المُرسِل.';

  @override
  String get disputeAmountsTitle => 'كيف تم تقرير المبالغ';

  @override
  String get disputeAmountsExplainer => 'هذه المبالغ هي قرار Wassla.';

  @override
  String get disputeResolutionNoteLabel => 'ملاحظة من Wassla';

  @override
  String get disputeTimelineTitle => 'ماذا حدث';

  @override
  String get disputeEventOpened => 'تم فتح النزاع';

  @override
  String disputeEventStatusChanged(String status) {
    return 'تغيّرت الحالة إلى $status';
  }

  @override
  String get disputeEventEvidenceAdded => 'تمت إضافة دليل';

  @override
  String get disputeEventResolved => 'تم اتخاذ القرار';

  @override
  String get disputeEventClosed => 'تم إغلاق النزاع';

  @override
  String get disputeEventPayoutFrozen => 'تم تعليق تحويل الأرباح';

  @override
  String get disputeEventNote => 'تمت إضافة ملاحظة';

  @override
  String get disputeEventOther => 'تحديث';

  @override
  String get disputeEvidenceNone => 'لم تُضف أي أدلة بعد';

  @override
  String get disputeEvidenceView => 'عرض';

  @override
  String get disputeEvidenceOpenFailed => 'تعذّر علينا فتح ذلك. أعد المحاولة.';

  @override
  String get disputeEvidenceKindText => 'ملاحظة';

  @override
  String get disputeEvidenceKindPhoto => 'صورة';

  @override
  String get disputeEvidenceKindVideo => 'فيديو';

  @override
  String disputeEvidenceCount(int count, int max) {
    return 'تمت إضافة $count من $max';
  }

  @override
  String get disputeEvidenceNoteHint => 'ما تريد أن نعرفه';

  @override
  String get disputeEvidenceAdded => 'تمت إضافة دليل';

  @override
  String get disputeEvidenceClosedBody =>
      'هذا النزاع مغلق، لذا لا يمكن إضافة المزيد.';

  @override
  String get disputeEvidenceTypeMismatchBody =>
      'لا يطابق هذا الملف النوع الذي اخترته.';

  @override
  String get disputeEvidenceContentMismatchBody =>
      'هذا الملف ليس كما يدّعي. جرّب ملفًا آخر.';

  @override
  String get disputeEvidenceTextRequiredBody => 'اكتب شيئًا قبل إضافة ملاحظة.';

  @override
  String get disputeEvidenceFileRequiredBody => 'اختر ملفًا أولاً.';

  @override
  String get benefitsChapterOneTitle => 'أرسل مع من يسافر إلى هناك';

  @override
  String get benefitsChapterOneBody => 'مسافر موثّق ينقل طردك ضمن أمتعته.';

  @override
  String get benefitsChapterTwoTitle => 'اكسب من رحلاتك المعتادة';

  @override
  String get benefitsChapterTwoBody =>
      'املأ الكيلوغرامات الفارغة. أنت تختار ما تنقله.';

  @override
  String get benefitsChapterThreeTitle => 'محمي من يد إلى يد';

  @override
  String get benefitsChapterThreeBody =>
      'يبقى المبلغ محفوظًا حتى مرور 48 ساعة على التسليم. يتفقد المستلم الطرد ويعطي الرمز قبل التسليم.';

  @override
  String get authSignInHeadline => 'مرحبًا بعودتك';

  @override
  String get authSignInSubhead => 'سجّل الدخول لمتابعة طرودك.';

  @override
  String get authSignUpHeadline => 'أهلًا بك';

  @override
  String get authForgotHeadline => 'استرجاع الدخول إلى حسابك';

  @override
  String stateRateLimitedWait(int seconds) {
    return 'انتظر نحو $seconds ثانية قبل المحاولة مجدداً.';
  }

  @override
  String get authForgotSubhead =>
      'أدخل البريد المرتبط بحسابك وسنرسل إليه رمزاً من ستة أرقام.';

  @override
  String get requestItemPhoto => 'صورة الغرض';

  @override
  String get requestItemPhotoHelp =>
      'أضف صورة واضحة لما ترسله. يقرّر المسافرون بناءً عليها.';

  @override
  String get requestItemPhotoHelpDocuments =>
      'تكفي صورة للظرف أو الملف مغلقًا. يقرّر المسافرون بناءً عليها.';

  @override
  String get requestItemPhotoChoose => 'اختر صورة';

  @override
  String get requestItemPhotoFromGallery => 'من المعرض';

  @override
  String get requestItemPhotoTakePhoto => 'التقاط صورة';

  @override
  String get requestItemPhotoReplace => 'أعد التصوير';

  @override
  String get requestItemPhotoRemove => 'إزالة الصورة';

  @override
  String get requestItemPhotoUploading => 'جارٍ رفع صورتك…';

  @override
  String get requestItemPhotoReady => 'تمت إضافة الصورة';

  @override
  String get requestItemPhotoRequired => 'صورة الغرض مطلوبة.';

  @override
  String get requestItemPhotoTooLarge =>
      'هذه الصورة كبيرة جداً. اختر صورة أقل من 10 ميغابايت.';

  @override
  String get requestItemPhotoTypeNotAllowed =>
      'نوع الملف غير مقبول. استخدم صورة JPEG أو PNG أو WebP.';

  @override
  String get requestItemPhotoUploadFailed =>
      'لم يتم رفع الصورة. ما زالت محدّدة — أعد المحاولة.';

  @override
  String get photoLoadFailed => 'تعذّر تحميل الصورة';

  @override
  String get requestItemPhotoStorageUnavailable =>
      'تخزين الصور غير متاح حالياً. أعد المحاولة بعد قليل.';

  @override
  String get requestItemPhotoPrivacy =>
      'لا يرى الصورة إلا المسافرون الذين يمكنهم رؤية هذا الطلب.';

  @override
  String get fieldOptional => 'اختياري';

  @override
  String get requestSizeRequired => 'اختر المقاس';

  @override
  String get requestDimensionsPartialFix =>
      'أدخل الطول والعرض والارتفاع معاً، أو امسح الثلاثة.';

  @override
  String get formFixBeforeContinuing => 'صحّح الحقل المحدّد قبل المتابعة.';

  @override
  String formFixCountBeforeContinuing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'صحّح $count حقل قبل المتابعة.',
      many: 'صحّح $count حقلًا قبل المتابعة.',
      few: 'صحّح $count حقول قبل المتابعة.',
      two: 'صحّح حقلين قبل المتابعة.',
      one: 'صحّح حقلًا واحدًا قبل المتابعة.',
    );
    return '$_temp0';
  }

  @override
  String get formServerRefusedOnStep =>
      'رفض الخادم هذا الطلب. المشكلة في هذه الخطوة، وهي موضّحة أدناه.';

  @override
  String get pushPermissionHeading => 'على هذا الهاتف';

  @override
  String get pushPermissionBody =>
      'احصل على تحديثات في وقتها حول العروض والمدفوعات والتسليم والرسائل والتحقق. يطلب Wassla الإذن مرة واحدة عند فتح التطبيق للمرة الأولى، ويمكنك تفعيل الإشعارات من هنا في أي وقت.';

  @override
  String get pushPermissionEnabled => 'الإشعارات مفعّلة.';

  @override
  String get pushPermissionEnabledGuest =>
      'الإشعارات مسموحة على هذا الهاتف. سجّل الدخول وسيبدأ Wassla بإرسالها إليك هنا.';

  @override
  String get pushGuestSignInNote =>
      'سجّل الدخول لتستلم إشعارات حسابك وتختار أنواعها.';

  @override
  String get pushPermissionDeniedRequestable =>
      'لا تزال الإشعارات متوقفة. اختر تفعيل الإشعارات ليطلبها Android مرة أخرى. يبقى صندوق الإشعارات داخل التطبيق متاحًا في كل الأحوال.';

  @override
  String get pushPermissionDeniedRequestableGuest =>
      'لا تزال الإشعارات متوقفة. اختر تفعيل الإشعارات ليطلبها Android مرة أخرى.';

  @override
  String get pushPermissionDenied =>
      'الإشعارات متوقفة على مستوى النظام. يمكنك تفعيلها من الإعدادات.';

  @override
  String get pushPermissionUnavailable =>
      'الإشعارات الفورية غير مضبوطة في هذا الإصدار. تظل إشعارات التطبيق متاحة.';

  @override
  String get pushPermissionInitializationFailed =>
      'تعذّر تشغيل الإشعارات الفورية على هذا الهاتف. تبقى إشعارات التطبيق متاحة؛ أعد فتح Wassla للمحاولة مرة أخرى.';

  @override
  String get pushPermissionUnavailableGuest =>
      'الإشعارات الفورية غير مضبوطة في هذا الإصدار.';

  @override
  String get pushPermissionInitializationFailedGuest =>
      'تعذّر تشغيل الإشعارات الفورية على هذا الهاتف. أعد فتح Wassla للمحاولة مرة أخرى.';

  @override
  String get pushEnableAction => 'تفعيل الإشعارات';

  @override
  String get pushOpenSettingsAction => 'فتح إعدادات الإشعارات';

  @override
  String get pushRegistrationPending =>
      'إذن إشعارات النظام مفعّل. يُكمل Wassla إعداد الإشعارات على هذا الهاتف.';

  @override
  String get pushRegistrationFailed =>
      'إذن إشعارات النظام مفعّل، لكن تعذّر على Wassla تسجيل هذا الهاتف. تحقق من اتصالك وحاول مرة أخرى.';

  @override
  String get pushRetryRegistrationAction => 'إعادة محاولة إعداد الإشعارات';

  @override
  String get pushPreferencesHeading => 'أنواع الإشعارات';

  @override
  String get pushPreferencesBody =>
      'تتحكم هذه الخيارات في الرسائل ونشاط السوق، ولا تغيّر إذن النظام على هذا الهاتف. تبقى تحديثات التوصيل والحساب الأساسية متاحة.';

  @override
  String get pushEssentialTitle => 'التحديثات الأساسية';

  @override
  String get pushEssentialBody =>
      'تبقى تحديثات الدفع والتسليم والنزاعات والتحقق وأمان الحساب مفعّلة.';

  @override
  String get pushMessagesTitle => 'الرسائل';

  @override
  String get pushMessagesBody => 'نشاط جديد في المحادثات.';

  @override
  String get pushMarketplaceTitle => 'نشاط السوق';

  @override
  String get pushMarketplaceBody => 'العروض والمطابقات والرحلات والطلبات.';

  @override
  String get payoutMethodsTitle => 'كيف تستلم أموالك';

  @override
  String get profilePayoutMethods => 'وسائل تحويل الأرباح';

  @override
  String get payoutPreferenceTitle => 'العملة التي يدفع بها المُرسلون';

  @override
  String get payoutPreferenceEurOnly => 'اليورو';

  @override
  String get payoutPreferenceDzdOnly => 'الدينار';

  @override
  String get payoutPreferenceBoth => 'كلاهما';

  @override
  String get payoutPreferenceBothExplainer =>
      'إن دُفع باليورو تستلم اليورو، وإن دُفع بالدينار تستلم الدينار.';

  @override
  String get payoutPreferenceScopeNote => 'لتوصيلاتك القادمة.';

  @override
  String get payoutEurNotConfiguredBody =>
      'اربط حسابك المصرفي عبر Stripe. أرباحك باليورو، ويتلقّاها البنك في المملكة المتحدة أو الولايات المتحدة أو كندا بعملته المحلية بعد أن يحوّلها Stripe.';

  @override
  String get payoutEurSetupRequiredBody =>
      'أكمل إعداد حسابك لدى Stripe لتفعيل تحويل الأرباح باليورو.';

  @override
  String get payoutEurPendingVerificationBody =>
      'تقوم Stripe حالياً بالتحقق من بيانات حسابك. سيتم إشعارك فور اعتمادها.';

  @override
  String get payoutEurReadyBody => 'حسابك باليورو معتمد وجاهز لتلقّي الأرباح.';

  @override
  String get payoutEurNeedsAttentionBody =>
      'يتطلب حسابك لدى Stripe مراجعة قبل تحويل الأرباح.';

  @override
  String get payoutActionSetupEur => 'أعدّ حساب اليورو';

  @override
  String get payoutActionResumeEur => 'متابعة الإعداد';

  @override
  String get payoutActionManageEur => 'إدارة الحساب على Stripe';

  @override
  String get payoutActionRefresh => 'تحديث الحالة';

  @override
  String get payoutEurManualTitle => 'حسابك البنكي';

  @override
  String get payoutEurManualSubtitle => 'نرسل لك اليورو عبر تحويل بنكي.';

  @override
  String get payoutEurManualNotConfiguredBody =>
      'أضف بياناتك البنكية ووثيقة الحساب لاستلام أرباحك باليورو عبر تحويل بنكي.';

  @override
  String get payoutEurManualSetupRequiredBody =>
      'أرسل بياناتك البنكية ووثيقة الحساب لتفعيل تحويل الأرباح باليورو.';

  @override
  String get payoutEurManualPendingReviewBody =>
      'يقوم فريقنا بمراجعة بياناتك البنكية ووثيقة الحساب.';

  @override
  String get payoutEurManualReadyBody =>
      'تم التحقق من حسابك البنكي وهو جاهز لاستلام الأرباح باليورو.';

  @override
  String get payoutEurManualNeedsAttentionBody =>
      'تحتاج بياناتك البنكية إلى انتباه قبل متابعة التحويلات.';

  @override
  String get payoutEurManualCorrectionBody =>
      'تحتاج بياناتك البنكية إلى تصحيح. أرسلها من جديد مع وثيقة حساب واضحة.';

  @override
  String get payoutEurManualRejectedBody =>
      'لم يُقبل هذا الحساب البنكي للتحويلات. أرسل حسابًا آخر باسمك.';

  @override
  String get payoutEurManualInactiveBody =>
      'التحويلات اليدوية باليورو غير مفعّلة حاليًا لحسابك.';

  @override
  String get payoutActionSetupEurManual => 'إعداد التحويل البنكي باليورو';

  @override
  String get payoutActionReplaceEurManual => 'تحديث البيانات البنكية';

  @override
  String get payoutEurBankCountryLabel => 'بلد البنك';

  @override
  String get payoutEurBankCountrySub => 'بلد بنكك';

  @override
  String get payoutEurManualIbanLabel => 'IBAN أو رقم الحساب';

  @override
  String get payoutEurManualIbanHint =>
      'IBAN، أو من 6 إلى 34 حرفًا ورقمًا إذا كان البلد لا يستخدم IBAN';

  @override
  String get payoutEurManualBicLabel => 'SWIFT/BIC';

  @override
  String get payoutEurManualBankShortLabel => 'البنك';

  @override
  String get payoutEurManualDocumentLabel => 'وثيقة الحساب البنكي';

  @override
  String get payoutEurManualDocumentTitle => 'كشف حساب بنكي';

  @override
  String get payoutEurManualDocumentSub =>
      'صورة أو ملف PDF يتضمن اسمك ورقم IBAN، بحد أقصى 8 ميغابايت';

  @override
  String get payoutEurManualDocumentReplace => 'استبدال الوثيقة';

  @override
  String get payoutEurManualPickPdf => 'اختر ملف PDF';

  @override
  String get payoutEurManualPdfSelected => 'تم اختيار ملف PDF';

  @override
  String get payoutEurManualPdfInvalid => 'اختر مستند PDF صالحًا.';

  @override
  String get payoutEurManualPdfTooLarge =>
      'اختر ملف PDF بحجم لا يتجاوز 8 ميغابايت.';

  @override
  String get payoutEurManualPdfFailed => 'تعذر فتح الملف. حاول مرة أخرى.';

  @override
  String get payoutEurManualHint =>
      'نراجعها قبل أول تحويل لك. تتحمل Wassla رسوم التحويل، وقد يفرض بنكك رسمًا بسيطًا. تنطبق على التحويلات المستقبلية فقط.';

  @override
  String get payoutEurManualSubmitAction => 'إرسال للتحقق';

  @override
  String get payoutEurManualSubmitSuccess =>
      'أُرسلت البيانات البنكية للمراجعة.';

  @override
  String get payoutEurManualRevisionChanged =>
      'تغيرت معلومات التحويل باليورو المحفوظة. راجع هذا النموذج قبل إرساله مجددًا.';

  @override
  String get payoutEurManualLastFourLabel => 'الحساب';

  @override
  String get payoutLegalCountryManualHint =>
      'البلدان التي لا تدعمها Stripe تستخدم التحويل البنكي اليدوي باليورو.';

  @override
  String get validationEurManualAccount =>
      'أدخل IBAN صحيحًا أو رقم حساب من 6 إلى 34 حرفًا ورقمًا.';

  @override
  String get validationEurManualBic => 'أدخل رمز SWIFT/BIC من 8 أو 11 حرفًا.';

  @override
  String get payoutDzdTitle => 'تحويل الأرباح بالدينار (CCP / بريدي موب)';

  @override
  String get payoutDzdNotConfiguredBody =>
      'أضف حساب CCP وشيكًا مُسطَّرًا لتلقّي أرباحك في الجزائر.';

  @override
  String get payoutDzdSetupRequiredBody =>
      'أرسل بيانات CCP والشيك المُسطَّر للمتابعة.';

  @override
  String get payoutDzdPendingReviewBody =>
      'بيانات CCP والشيك المُسطَّر قيد المراجعة لدى فريقنا.';

  @override
  String get payoutDzdReadyBody =>
      'حساب CCP معتمد وجاهز لتلقّي أرباحك بالدينار.';

  @override
  String get payoutDzdNeedsAttentionBody =>
      'يلزم التحقق من بيانات تحويل الأرباح أو تحديثها.';

  @override
  String get payoutDzdRejectedBody =>
      'لم يُقبل حساب CCP هذا لتحويل الأرباح. أرسل بيانات حساب آخر باسمك.';

  @override
  String get payoutDzdCorrectionBody =>
      'تحتاج بيانات تحويل الأرباح إلى تصحيح. أعد إرسالها مع صورة واضحة للشيك المُسطَّر كاملًا.';

  @override
  String get payoutDzdInactiveBody =>
      'تحويل الأرباح بالدينار غير مفعّل حاليًا لحسابك.';

  @override
  String get payoutActionSetupDzd => 'أضف حساب CCP';

  @override
  String get payoutActionReplaceDzd => 'تحديث بيانات تحويل الأرباح';

  @override
  String get payoutDzdCcpLabel => 'حساب CCP';

  @override
  String get payoutDzdRipLabel => 'RIP';

  @override
  String get dzdFormTitle => 'حساب CCP الخاص بك';

  @override
  String get dzdFormSubtitle => 'نراجعه مرة واحدة، ثم نحوّل إليك أرباحك عليه.';

  @override
  String get dzdFirstNameLabel => 'الاسم';

  @override
  String get dzdLastNameLabel => 'اللقب';

  @override
  String get dzdCcpNumberLabel => 'رقم حساب CCP';

  @override
  String get dzdCcpNumberHint => 'من 1 إلى 10 رقماً';

  @override
  String get dzdCcpKeyShortLabel => 'المفتاح';

  @override
  String get dzdCcpKeyHint => 'رقمان';

  @override
  String get dzdRipFieldLabel => 'رقم RIP (20 رقمًا)';

  @override
  String get dzdRipHint => '20 رقماً';

  @override
  String get dzdChequeProofLabel => 'صورة كاملة لشيك مُسطَّر';

  @override
  String get dzdChequeProofHelper => 'حمّل صورة واضحة وكاملة للشيك المُسطَّر.';

  @override
  String get dzdChequeReplacePhoto => 'تغيير الصورة';

  @override
  String get dzdPrivacyHint => 'فريقنا فقط يطّلع على هذه البيانات.';

  @override
  String get dzdSeparateChoiceHint =>
      'تختار قبول الدينار للدفعات القادمة بشكل مستقل.';

  @override
  String get dzdSubmitAction => 'إرسال للتحقق';

  @override
  String get dzdSubmitSuccess => 'أُرسل الشيك للمراجعة.';

  @override
  String get payoutReasonSetupRequired => 'يلزم إعداد وسيلة تحويل الأرباح';

  @override
  String get payoutReasonUnderReview => 'الملف قيد المراجعة';

  @override
  String get payoutReasonNeedsAttention => 'يلزم التحقق من الملف';

  @override
  String get payoutReasonOnHold => 'تحويل الأرباح معلّق مؤقتًا';

  @override
  String get payoutReasonDisputeActive => 'يوجد نزاع مفتوح على هذا الطلب';

  @override
  String get payoutReasonFailed => 'تعذّر تحويل الأرباح';

  @override
  String get payoutReasonReturned => 'أعاد المصرف مبلغ تحويل الأرباح';

  @override
  String get payoutReasonCountryUnsupported =>
      'Stripe لا يدعم تحويل الأرباح باليورو في هذا البلد';

  @override
  String payoutRateLabel(String rate) {
    return 'سعر الصرف المعتمد: $rate';
  }

  @override
  String get payoutDetailTitle => 'تفاصيل تحويل الأرباح';

  @override
  String get payoutDetailPaidLabel => 'تم تحويلها إليك';

  @override
  String payoutDetailFromSender(String name) {
    return 'من $name';
  }

  @override
  String get payoutToBank => 'إلى حسابك البنكي';

  @override
  String get payoutToCcp => 'إلى حساب CCP الخاص بك';

  @override
  String get payoutByStripe => 'عبر Stripe';

  @override
  String get payoutByWassla => 'عبر Wassla';

  @override
  String get payoutPaymentNumberHelp => 'رقم الدفعة، إن احتجت للسؤال عنها';

  @override
  String get payoutRailLabel => 'قناة تحويل الأرباح';

  @override
  String get payoutRailStripeEur => 'Stripe (يورو)';

  @override
  String get payoutRailManualDzd => 'تحويل CCP (دينار)';

  @override
  String get payoutRailManualEur => 'تحويل بنكي يدوي (يورو)';

  @override
  String get payoutRailUnavailable => 'غير متاح';

  @override
  String get payoutReferenceLabel => 'مرجع التحويل';

  @override
  String get payoutDeliveryLabel => 'الطلب المرتبط';

  @override
  String get payoutEligibleAtLabel => 'تاريخ الاستحقاق';

  @override
  String get payoutSentAtLabel => 'تاريخ الإرسال';

  @override
  String get payoutPaidAtLabel => 'تاريخ الدفع';

  @override
  String get payoutProtectionEndsAtLabel => 'نهاية فترة الحماية';

  @override
  String get payoutViewAction => 'عرض تفاصيل تحويل الأرباح';

  @override
  String get payoutViewHistoryAction => 'عرض المدفوعات السابقة';

  @override
  String get payoutOpenStripeError =>
      'تعذّر فتح رابط إعداد Stripe. يرجى المحاولة مجدداً.';

  @override
  String get payoutStatusAwaitingDelivery => 'بانتظار التسليم';

  @override
  String get payoutStatusProtectionActive => 'فترة الحماية';

  @override
  String get payoutStatusReleasePending => 'بانتظار إتاحة تحويل الأرباح';

  @override
  String get payoutStatusReady => 'تحويل الأرباح جاهز';

  @override
  String get payoutStatusSent => 'أُرسل تحويل الأرباح';

  @override
  String get payoutStatusNeedsAttention => 'يلزم اتخاذ إجراء';

  @override
  String get payoutFloorScheduledArrivalLabel =>
      'موعد الوصول المحدد لهذا التوصيل';

  @override
  String get payoutFloorExplanation =>
      'يبقى تحويل الأرباح مرتبطًا بنهاية فترة الحماية المحددة لهذا التوصيل حتى عند الوصول مبكرًا.';

  @override
  String get payoutFloorEligibleFromLabel => 'تحويل الأرباح متاح ابتداءً من';

  @override
  String get routeTitle => 'المسار';

  @override
  String get routeUnavailableFunded => 'لم يُسجَّل مسار الرحلة لهذا التوصيل.';

  @override
  String get routeUnavailableBeforeFunding =>
      'يظهر مسار الرحلة هنا بعد دفع تكلفة التوصيل.';

  @override
  String get routeFlightMode => 'رحلة طيران';

  @override
  String get routeDriveMode => 'مسار بري';

  @override
  String get routeBasisSnapshot => 'المسار المحجوز';

  @override
  String get routeBasisLive => 'المسار المباشر';

  @override
  String get boostSectionTitle => 'تعزيز هذا الطلب';

  @override
  String get boostPreset5 => '5 €';

  @override
  String get boostPreset10 => '10 €';

  @override
  String get boostPresetCustom => 'مبلغ آخر';

  @override
  String get boostCustomAmountLabel => 'إجمالي التعزيز';

  @override
  String boostCurrentActive(String amount) {
    return 'تعزيزك الحالي: $amount';
  }

  @override
  String get boostAddAction => 'أضف تعزيزًا';

  @override
  String get boostReview => 'عرض السعر';

  @override
  String get boostHigherRequired => 'أدخل إجماليًا أعلى من التعزيز الذي دفعته.';

  @override
  String boostAmountBelowMinimum(String amount) {
    return 'أدخل $amount على الأقل';
  }

  @override
  String get boostChangeQuote => 'تغيير التعزيز';

  @override
  String get boostRefresh => 'تحقّق من تعزيزك ودفعتك قبل المتابعة.';

  @override
  String get situationBalancePaymentNeeded => 'رصيد مستحق';

  @override
  String get boostHistoryTitle => 'تفاصيل التعزيز';

  @override
  String get boostNotEditable =>
      'لا يمكنك إضافة تعزيز أو رفعه على هذا الطرد الآن.';

  @override
  String get guestPaymentTitle => 'شخص آخر يدفع';

  @override
  String get guestPaymentSubtitle => 'لا يحتاج إلى حساب.';

  @override
  String get guestHeroLabel => 'يدفع';

  @override
  String guestWorksUntil(String date) {
    return 'يعمل الرابط حتى $date.';
  }

  @override
  String get guestTrustHint => 'أرسله فقط إلى شخص تثق به';

  @override
  String get guestNewLinkRow => 'إنشاء رابط جديد';

  @override
  String get guestNewLinkRowHint => 'سيتوقف الرابط القديم عن العمل';

  @override
  String get guestNewLinkConfirmTitle => 'إنشاء رابط دفع جديد؟';

  @override
  String get guestNewLinkConfirmBody =>
      'سيتوقف الرابط الحالي عن العمل فور جهوزية الرابط الجديد.';

  @override
  String get guestCreateAction => 'إنشاء رابط الدفع';

  @override
  String get guestShareAction => 'مشاركة الرابط';

  @override
  String get guestCopyAction => 'نسخ الرابط';

  @override
  String get guestCopiedAction => 'تم النسخ';

  @override
  String get guestLinkCopied => 'تم نسخ الرابط';

  @override
  String get guestShareSubject => 'طلب دفع عبر Wassla';

  @override
  String guestShareMessage(String amount, String link) {
    return 'هل يمكنك دفع $amount مقابل توصيلي عبر Wassla؟ هذا هو الرابط الآمن: $link';
  }

  @override
  String get guestLinkLabel => 'رابط الدفع';

  @override
  String get guestStatusPaying => 'هناك من يدفع الآن';

  @override
  String get guestStatusPayingBody =>
      'ستتحدّث هذه الصفحة تلقائيًا فور إتمام الدفع.';

  @override
  String get guestStatusExpired => 'انتهت صلاحية رابط الدفع هذا';

  @override
  String get guestStatusRevoked => 'رابط الدفع هذا لم يعد فعّالًا';

  @override
  String get guestStatusNewLinkBody =>
      'أنشئ رابطًا جديدًا إن كان على شخص آخر أن يدفع.';

  @override
  String get guestStatusHidden => 'رابطك السابق لا يزال يعمل';

  @override
  String get guestStatusHiddenBody =>
      'لأسباب أمنية لا يمكن عرضه مرة أخرى. أنشئ رابطًا جديدًا لمشاركته، وسيتوقف الرابط السابق عندها عن العمل.';

  @override
  String get guestStatusClosed => 'لم يعد بالإمكان دفع هذا المبلغ عبر رابط.';

  @override
  String get guestCreateNewAction => 'إنشاء رابط دفع جديد';

  @override
  String get guestMoreActions => 'خيارات إضافية';

  @override
  String get guestRevokeAction => 'إيقاف الرابط';

  @override
  String get guestRevokeConfirmTitle => 'إلغاء رابط الدفع هذا؟';

  @override
  String get guestRevokeConfirmBody =>
      'لن يتمكن أي شخص لديه هذا الرابط من الدفع به. يمكنك إنشاء رابط جديد لاحقًا.';

  @override
  String get guestRevokeKeep => 'الإبقاء على الرابط';

  @override
  String get guestRevokedDone => 'تم إلغاء الرابط';

  @override
  String get guestPaidTitle => 'تم استلام الدفع';

  @override
  String guestPaidBody(String amount) {
    return 'تمّ دفع $amount.';
  }

  @override
  String get guestPaidBodyPlain => 'تمّ استلام الدفع.';

  @override
  String get guestErrorLoad =>
      'تعذّر تحميل رابط الدفع. تحقّق من اتصالك وأعد المحاولة.';

  @override
  String get guestErrorBusy =>
      'هناك من يدفع برابطك الحالي الآن. أعد المحاولة بعد أن ينتهي.';

  @override
  String get guestErrorRevokeBusy =>
      'هناك من يدفع بهذا الرابط الآن، لذا لا يمكن إلغاؤه.';

  @override
  String get guestErrorRevoke => 'تعذّر إلغاء الرابط. أعد المحاولة.';

  @override
  String get guestErrorShare =>
      'المشاركة غير متاحة حاليًا. انسخ الرابط بدلًا من ذلك.';

  @override
  String get guestPurposeDeposit => 'دفع طلبك';

  @override
  String get guestPurposeRemaining => 'المبلغ المتبقي للتوصيل';

  @override
  String get guestPurposeDelivery => 'دفع التوصيل';

  @override
  String get guestPurposeBoost => 'دفع التعزيز';

  @override
  String get guestPurposeOther => 'دفعة عبر Wassla';

  @override
  String get guestPayingNowTitle => 'شخص آخر يدفع هذا المبلغ الآن';

  @override
  String get guestPayingNowBody =>
      'فتح هذا الشخص رابط الدفع الخاص بك. ستتحدّث الصفحة فور إتمام الدفع.';

  @override
  String get paymentInProgressTitle => 'هناك دفعة جارية بالفعل';

  @override
  String get paymentInProgressBody =>
      'يقوم أحدهم بالدفع الآن، وربما كنت أنت. أعد المحاولة بعد بضع دقائق.';

  @override
  String get paymentUnderReviewTitle => 'يجري التحقق من دفعة';

  @override
  String get paymentUnderReviewBody =>
      'يجري التحقق من دفعة لهذا الطلب. يُرجى عدم الدفع مرة أخرى. تحقّق مجددًا لمعرفة آخر المستجدات.';

  @override
  String get paymentStatusRefreshFailed =>
      'تعذّر تحديث حالة الدفع. تُعرض آخر حالة مؤكّدة.';

  @override
  String get guestPayPurposeDeposit => 'مقابل توصيل عبر Wassla';

  @override
  String get guestPayPurposeDelivery => 'مقابل توصيل عبر Wassla';

  @override
  String get guestPayPurposeBoost => 'مكافأة إضافية لتوصيل';

  @override
  String get guestPayHandoff =>
      'تُكمل الدفع على صفحة بطاقات آمنة. لا ترى Wassla بطاقتك أبدًا.';

  @override
  String get paymentSuccessAmountPaid => 'المبلغ المدفوع';

  @override
  String get paymentSuccessViewRequestAction => 'عرض الطلب';

  @override
  String get paymentSuccessViewDeliveryAction => 'عرض التوصيل';

  @override
  String get boostBreakdownTitle => 'التعزيز المدفوع';

  @override
  String get boostYourCostLabel => 'المبلغ المدفوع للتعزيز';

  @override
  String get boostAddsOnTop =>
      'تدفع قيمة الزيادة فقط. إذا مدّدت المهلة، تحتفظ بالتعزيز المدفوع دون تكلفة إضافية.';

  @override
  String boostAmountAboveMaximum(String amount) {
    return 'الحد الأقصى هو $amount';
  }

  @override
  String get boostHistoryReasonSenderSet => 'أضفت تعزيزًا';

  @override
  String get boostHistoryReasonSenderIncreased => 'رفعت قيمة التعزيز';

  @override
  String get boostLateRefundPending =>
      'وصل هذا الدفع متأخرًا جدًا لتعزيز طردك. بدأ استرداد المبلغ.';

  @override
  String get boostLateRefunded =>
      'وصل هذا الدفع متأخرًا جدًا لتعزيز طردك وقد تم استرداده.';

  @override
  String get boostHistoryReasonFrozen => 'تم تثبيته عند الاتفاق على التوصيل';

  @override
  String get boostHistoryReasonConsumed => 'مُدرج في دفعة التوصيل';

  @override
  String get boostHistoryReasonReleased => 'أُعيد عندما لم تكتمل المطابقة';

  @override
  String get boostHistoryReasonRequestClosed => 'انتهى بانتهاء الطلب';

  @override
  String get boostHistoryReasonOther => 'تم تحديث التعزيز';

  @override
  String get guestPaymentLinkFailed => 'تعذّر إنشاء رابط الدفع. حاول مرة أخرى.';

  @override
  String get findTravelersIneligibleUnknown =>
      'لا يمكن مطابقة هذا الطلب في الوقت الحالي.';

  @override
  String get findTravelersPayDeposit => 'ادفع للنشر';

  @override
  String get findTravelersTrustTitle => 'عمليات تحقق أجرتها Wassla';

  @override
  String get tripWhatPeopleSay => 'آراء الناس';

  @override
  String get journeyPostNew => 'انشر رحلة';

  @override
  String offerBoostLine(String amount) {
    return 'منها $amount تعزيز';
  }

  @override
  String offerBoostIncludedTraveler(String amount) {
    return 'يشمل مكافأة تعزيز بقيمة $amount. يُثبَّت المجموع عند قبولك.';
  }

  @override
  String get offerBoostIncludedSender =>
      'يشمل التعزيز المدفوع. يتحدّث هذا الطلب عند دفع قيمة الزيادة.';

  @override
  String get moneyTotalExcludingBoost => 'المجموع قبل أي تعزيز';

  @override
  String get staleOfferEconomicsChanged =>
      'تغيّرت مبالغ هذا العرض. راجع المبالغ الجديدة قبل القبول.';

  @override
  String get offerEconomicsUpdated => 'تم تحديث العرض. هذه أحدث المبالغ.';

  @override
  String get payResultAlreadyCompleteTitle => 'هذا الدفع مكتمل بالفعل';

  @override
  String get payResultCheckingTitle => 'نتحقّق من دفعك';

  @override
  String get payResultCheckingBody =>
      'إن أكملت الدفع فسيظهر هنا خلال لحظات. لا داعي للدفع مرة أخرى.';

  @override
  String get payResultStillCheckingTitle => 'ما زلنا نتحقّق من دفعك';

  @override
  String get payResultStillCheckingBody =>
      'يستغرق الأمر وقتًا أطول من المعتاد. إن تمّ الدفع فسيظهر هنا، ولن يُقتطع المبلغ مرتين.';

  @override
  String get payResultBackToPayment => 'العودة إلى الدفع';

  @override
  String get payResultCancelledTitle => 'أُلغي الدفع';

  @override
  String get payResultCancelledBody =>
      'لم يُسجَّل أي دفع مكتمل. يمكنك إعادة المحاولة متى شئت.';

  @override
  String payResultSomeoneElsePaid(String amount) {
    return 'دفع شخص آخر $amount عن هذا الدفع.';
  }

  @override
  String get payResultRequestPublished => 'طلبك منشور الآن';

  @override
  String get payResultPaidInFull => 'مدفوع بالكامل';

  @override
  String get payResultPaidNow => 'المدفوع الآن';

  @override
  String get payResultDeliveryTotal => 'إجمالي التوصيل';

  @override
  String get payResultRemaining => 'المتبقّي';

  @override
  String payResultRemainingNote(String amount) {
    return 'ادفع المبلغ المتبقّي $amount لتأكيد التوصيل. لا يمكن للمسافر استلام الطرد قبل ذلك.';
  }

  @override
  String get payResultDealNext =>
      'يبقى المال محفوظًا لدينا إلى حين التسليم. اتّبع خطوات التوصيل للمتابعة.';

  @override
  String get payResultNextTitle => 'الخطوة التالية';

  @override
  String get payResultBackHome => 'العودة إلى الرئيسية';

  @override
  String payResultPayRemaining(String amount) {
    return 'ادفع المتبقّي $amount';
  }

  @override
  String a11yPaymentResultAmount(String label, String amount, String purpose) {
    return '$label: $amount. $purpose';
  }

  @override
  String get guestPayHandoffTitle => 'أكمل الدفع على صفحة الدفع';

  @override
  String get guestPayHandoffBody =>
      'أكمل الدفع على الصفحة الآمنة لمزوّد الدفع لدينا. ستُظهر لك تلك الصفحة النتيجة، وسيراها الشخص الذي طلب منك الدفع في Wassla.';

  @override
  String get alertsTitle => 'التنبيهات';

  @override
  String get alertsIntro => 'رسالة واحدة على الأكثر لكل مسار كل بضع ساعات.';

  @override
  String get alertsEmptyTitle => 'لا توجد تنبيهات بعد';

  @override
  String get alertsEmptyBody =>
      'احصل على إشعار عند ظهور رحلة أو طرد على مسار يهمّك.';

  @override
  String get alertAdd => 'إضافة تنبيه';

  @override
  String get alertAddTitle => 'تنبيه مسار جديد';

  @override
  String get alertAddSubtitle =>
      'احصل على تنبيه بالإعلانات الجديدة بين هاتين المدينتين، في أي تاريخ.';

  @override
  String get alertCreate => 'إنشاء التنبيه';

  @override
  String get alertPickCity => 'اختر مدينة';

  @override
  String get alertWatchLabel => 'تابع';

  @override
  String get alertWatchesTrips => 'رحلات جديدة';

  @override
  String get alertWatchesRequests => 'طرود جديدة';

  @override
  String alertFollowing(String name) {
    return 'متابعة $name';
  }

  @override
  String alertRemoveA11y(String route) {
    return 'حذف التنبيه الخاص بـ $route';
  }

  @override
  String get alertRemoved => 'تم حذف التنبيه';

  @override
  String get alertSaved => 'تم حفظ تنبيه المسار';

  @override
  String get alertSwitchLabel => 'نبّهني بخصوص هذا المسار';

  @override
  String get alertTurnedOn => 'تم تفعيل التنبيه';

  @override
  String get alertTurnedOff => 'تم إيقاف التنبيه';

  @override
  String get alertLimitReached =>
      'وصلت إلى الحد الأقصى من التنبيهات النشطة. احذف تنبيهًا لإضافة آخر.';

  @override
  String get alertSameCity => 'اختر مدينتين مختلفتين.';

  @override
  String get alertSelf => 'لا يمكنك متابعة نفسك.';

  @override
  String get setupUsualRoutesTitle => 'أين تسافر عادةً؟';

  @override
  String get setupUsualRoutesBody =>
      'أضف إلى ملفك العام المسارات التي تسلكها كثيرًا.';

  @override
  String get setupAddRoutes => 'تعديل الملف الشخصي';

  @override
  String get setupTripsTitle => 'هل تريد متابعة هذا المسار؟';

  @override
  String get setupTripsBody =>
      'احصل على تنبيه عند نشر رحلة جديدة بين هاتين المدينتين، في أي تاريخ.';

  @override
  String get setupRequestsTitle => 'هل تريد متابعة هذا المسار؟';

  @override
  String get setupRequestsBody =>
      'احصل على تنبيه بالطرود الجديدة بين هاتين المدينتين، في أي تاريخ.';

  @override
  String get setupReviewAlert => 'إنشاء تنبيه';

  @override
  String get setupTravelerTitle => 'هل تخطط لنقل طرود؟';

  @override
  String get setupTravelerBody => 'تحقق من هويتك قبل نشر رحلة.';

  @override
  String get setupVerifyIdentity => 'تحقق من هويتي';

  @override
  String get updateOfferTitle => 'إصدار جديد متاح';

  @override
  String get updateOfferBody => 'حدّث Wassla للحصول على آخر التحسينات.';

  @override
  String get updateAction => 'تحديث';

  @override
  String get updateRequiredTitle => 'حدّث Wassla للمتابعة';

  @override
  String get updateRequiredBody =>
      'لم يعد هذا الإصدار يعمل. حسابك وطرودك ورحلاتك محفوظة وستجدها في الإصدار الجديد.';

  @override
  String get updateOpenFailed =>
      'تعذّر فتح Google Play. افتحه بنفسك وابحث عن Wassla.';

  @override
  String get browseTripsTitle => 'مسافرون ينطلقون قريبًا';

  @override
  String get browseRequestsTitle => 'طرود للنقل';

  @override
  String get browseTripsEmptyTitle => 'لا توجد رحلات حاليًا';

  @override
  String get browseTripsEmptyBody =>
      'تظهر الرحلات هنا بمجرد نشرها من المسافرين.';

  @override
  String get browseTripsEmptyAction => 'أرسل طردًا';

  @override
  String get browseRequestsEmptyTitle => 'لا توجد طرود للنقل حاليًا';

  @override
  String get browseRequestsEmptyBody =>
      'تظهر الطرود هنا بمجرد نشرها من المُرسِلين.';

  @override
  String get browseRequestsEmptyAction => 'انشر رحلة';

  @override
  String get browseNoMatchTitle => 'لا توجد نتائج';

  @override
  String get browseNoMatchBody =>
      'لا شيء يطابق عوامل التصفية. جرّب مدنًا أخرى أو تاريخًا آخر.';

  @override
  String get browseClearFilters => 'مسح عوامل التصفية';

  @override
  String browseClearFilter(String label) {
    return 'مسح $label';
  }

  @override
  String get browseFilterFrom => 'من';

  @override
  String get browseFilterTo => 'إلى';

  @override
  String get browseFilterDate => 'ابتداءً من';

  @override
  String get browseFilterPickupDate => 'الاستلام ابتداءً من';

  @override
  String get corridorAll => 'كل المسارات';

  @override
  String corridorA11y(String from, String to) {
    return 'من $from إلى $to';
  }

  @override
  String get discoveryListingsOffTitle => 'غير متاح حاليًا';

  @override
  String get discoveryListingsOff =>
      'تصفّح الرحلات والطرود متوقف مؤقتًا. تفقّد لاحقًا.';

  @override
  String get discoveryProfilesOffTitle => 'غير متاح حاليًا';

  @override
  String get discoveryProfilesOff =>
      'الملفات العامة متوقفة مؤقتًا. تفقّد لاحقًا.';

  @override
  String get discoveryProfileGone => 'هذا الملف لم يعد متاحًا.';

  @override
  String get discoveryShowingEarlier => 'نعرض ما حمّلناه سابقًا';

  @override
  String get requestCarryAction => 'يمكنني حمله';

  @override
  String get carryExplain =>
      'سنخبر المُرسل أنك تستطيع نقله، والقرار له. لا يُحجز شيء الآن.';

  @override
  String get carryChooseTrip => 'أي رحلة؟';

  @override
  String get carryChooseTripHint => 'اختر الرحلة التي ستحمله عليها.';

  @override
  String get carryPublishTrip => 'انشر رحلة لنقله';

  @override
  String get carrySentTitle => 'تم إشعار المُرسِل';

  @override
  String get carryAlreadySentTitle => 'أُرسل مسبقًا';

  @override
  String get carrySentBody => 'أبلغنا المُرسِل. يمكنه أن يطلب منك حمل الطرد.';

  @override
  String get carrySentPartialBody =>
      'أبلغنا المُرسِل. يمكنه تعديل طروده لتناسب رحلتك ثم أن يطلب منك حمله.';

  @override
  String partialPickupMoves(String city, int km) {
    return 'تنطلق هذه الرحلة من $city، على بُعد $km كم من مدينة الاستلام.';
  }

  @override
  String partialDeliveryMoves(String city, int km) {
    return 'تصل هذه الرحلة إلى $city، على بُعد $km كم من مدينة التسليم.';
  }

  @override
  String get partialPickupCityDiffers =>
      'الرحلة لا تنطلق من مدينة استلام الطرد.';

  @override
  String get partialDeliveryCityDiffers =>
      'الرحلة لا تصل إلى مدينة تسليم الطرد.';

  @override
  String get partialPickupDates => 'ستحتاج مواعيد الاستلام إلى تغيير.';

  @override
  String get partialDeadline => 'سيصل بعد الموعد النهائي للتسليم.';

  @override
  String get partialLabelNearbyPickupAndDelivery =>
      'مدينتا استلام وتسليم أخريان';

  @override
  String get partialLabelNearbyDelivery => 'مدينة تسليم أخرى';

  @override
  String get partialLabelNearbyPickup => 'مدينة استلام أخرى';

  @override
  String get partialLabelDates => 'مواعيد مختلفة';

  @override
  String get carryIncompatible => 'هذا الطرد لا يناسب تلك الرحلة:';

  @override
  String get carryDailyCap => 'بلغت الحد اليومي لـ «يمكنني حمله». حاول غدًا.';

  @override
  String get carryRequestGone => 'هذا الطرد لم يعد مفتوحًا.';

  @override
  String get carryJourneyGone => 'هذه الرحلة لم تعد متاحة.';

  @override
  String get rejectCapacity => 'لا توجد مساحة كافية على كل مرحلة.';

  @override
  String get rejectDeadline => 'سيصل بعد الموعد النهائي.';

  @override
  String get discoveryPickupTimePassed => 'انتهى وقت الاستلام';

  @override
  String get rejectPickupWindow => 'يتعذّر استلام الطرد خلال الفترة المحددة.';

  @override
  String get rejectPickupStop =>
      'هذه الرحلة لا تتوقف في مدينة أو بلد استلام الطرد.';

  @override
  String get rejectDeliveryStop =>
      'هذه الرحلة لا تتوقف في مدينة أو بلد تسليم الطرد.';

  @override
  String get rejectTiming =>
      'هذه الرحلة تسير في الاتجاه المعاكس أو بالترتيب الخطأ.';

  @override
  String get rejectTripTiming =>
      'غادرت هذه الرحلة مدينة الاستلام بالفعل، أو لم تعد تقبل الطرود فيها.';

  @override
  String get rejectRoute => 'الالتفاف عن المسار كبير جدًا.';

  @override
  String get rejectPlaceUnavailable => 'أحد الأماكن غير متاح للمطابقة الآن.';

  @override
  String get rejectClosed => 'أحدهما لم يعد مفتوحًا.';

  @override
  String get rejectVerification => 'لم يكتمل توثيق المسافر.';

  @override
  String get rejectItem => 'لا يمكن نقل هذا الغرض في هذه الرحلة.';

  @override
  String get rejectGeneric => 'الرحلة والطرد غير متطابقين.';

  @override
  String get focusTripMissingTitle => 'هذه الرحلة لا تناسب هذا الطرد';

  @override
  String get focusTripMissingBody =>
      'هذه الرحلة غير موجودة في قائمة المسافرين المناسبين.';

  @override
  String tripLeaves(String date) {
    return 'تنطلق في $date';
  }

  @override
  String get tripSpace => 'المساحة المتاحة';

  @override
  String tripSpaceLeft(String kg) {
    return 'متاح $kg كغ';
  }

  @override
  String get tripSpaceLeftUnderOne => 'متاح أقل من 1 كغ';

  @override
  String get tripPreviewSubtitle => 'لا يُحجز شيء قبل موافقة المسافر.';

  @override
  String get tripChooseParcel => 'اختر أحد طرودك';

  @override
  String get tripPostForRoute => 'انشر طردًا لهذا المسار';

  @override
  String requestCardDeadline(String date) {
    return 'قبل $date';
  }

  @override
  String get requestOfferedReward => 'المكافأة المعروضة';

  @override
  String publicRatingA11y(String rating) {
    return 'التقييم $rating من 5';
  }

  @override
  String get profileNoUsualRoutes => 'لا توجد مسارات معتادة';

  @override
  String get homePeopleSenderTitle => 'مسافرون على Wassla';

  @override
  String get homePeopleEmptyTitle => 'لا توجد ملفات عامة بعد';

  @override
  String get homePeopleEmptyBody =>
      'سيظهر هنا الأشخاص الذين يختارون عرض ملف عام.';

  @override
  String get optInTitle => 'كن ظاهرًا على Wassla';

  @override
  String get optInBody =>
      'اسمح للمرسلين والمسافرين بالعثور عليك. يظهر فقط اسمك الأول وشارات الثقة والمسارات التي تختارها.';

  @override
  String get optInPreviewLabel => 'هذا ما سيراه الآخرون';

  @override
  String get optInShow => 'إظهار ملفي';

  @override
  String get optInNotNow => 'ليس الآن';

  @override
  String get personTitle => 'الملف';

  @override
  String get personGoneTitle => 'الملف غير متاح';

  @override
  String get personUsualRoutes => 'المسارات المعتادة';

  @override
  String personAlertHint(String name) {
    return 'فعّل تنبيهًا لتعرف عندما ينشر $name على مسار.';
  }

  @override
  String personNoUsualRoutes(String name) {
    return 'لم يضف $name مسارات معتادة.';
  }

  @override
  String personRequests(String name) {
    return 'طرود $name';
  }

  @override
  String personNothingListed(String name) {
    return 'ليس لدى $name رحلات قائمة أو طرود مفتوحة حاليًا.';
  }

  @override
  String get publicShownTitle => 'ما يراه الآخرون';

  @override
  String get publicNeverTitle => 'خاص دائمًا';

  @override
  String get publicShowSwitch => 'إظهار ملفي';

  @override
  String get publicProfileOn => 'تم تفعيل ملفك العام';

  @override
  String get publicHiddenNotice => 'ملفك غير ظاهر للآخرين حاليًا.';

  @override
  String get publicRoutesTitle => 'رحلاتك المعتادة';

  @override
  String get publicRoutesLimit => 'يمكنك إظهار ثلاث رحلات كحد أقصى.';

  @override
  String get publicRouteAdd => 'أضف رحلة';

  @override
  String get publicRouteFrom => 'رحلتك المعتادة: من';

  @override
  String get publicRouteTo => 'رحلتك المعتادة: إلى';

  @override
  String publicRouteRemove(String route) {
    return 'حذف $route';
  }

  @override
  String get publicRouteDuplicate => 'هذا المسار موجود بالفعل في ملفك.';

  @override
  String get publicPreviewVisible => 'هذا ما يراه الآخرون الآن.';

  @override
  String get publicPreviewHidden => 'هذا ما سيراه الآخرون إن فعّلته.';

  @override
  String get journeyModeSea => 'باخرة';

  @override
  String get routeSeaMode => 'باخرة';

  @override
  String get routeSeaSwitchedOff => 'رحلات الباخرة متوقفة حاليًا.';

  @override
  String get routeSeaTicketNote =>
      'تحتاج رحلة الباخرة إلى التحقق من تذكرتك قبل نشر الرحلة. تضيف التذكرة بعد الحفظ.';

  @override
  String get routeSeaRefusedSwitchedOff =>
      'رحلات الباخرة متوقفة الآن. اختر وسيلة أخرى لهذا الجزء.';

  @override
  String get routeSeaRefusedNoCrossing =>
      'لا يوجد خط باخرة بين هاتين المدينتين في هذا الاتجاه حاليًا.';

  @override
  String get routeSeaRefusedNotPort =>
      'تربط الباخرة بين مدن الموانئ. اختر المدينة لا المطار عند كل طرف من هذا الجزء.';

  @override
  String get routeSeaLinesFailedTitle => 'تعذّر تحميل خطوط الباخرة';

  @override
  String get routeSeaLinesFailedBody =>
      'الرحلات الجوية والبرية تعمل كالمعتاد. أعد المحاولة لإضافة رحلة باخرة.';

  @override
  String get routeErrorSeaRefused =>
      'لا يمكن استخدام رحلة باخرة على مسارك الآن. السبب موضح عند ذلك الجزء.';

  @override
  String get journeyErrorStopInvalid =>
      'خيارات التسليم في إحدى محطاتك غير صالحة. راجع خيارات كل محطة.';

  @override
  String get journeyErrorRoutesInvalid =>
      'مسارات الاستلام والتسليم هذه غير صالحة. أبقِ مسارًا واحدًا مفعّلًا على الأقل وحاول مجددًا.';

  @override
  String get routeOfferedTitle => 'أين يمكنك حمل الطرود؟';

  @override
  String get routePresetAll => 'كل المسارات';

  @override
  String get routePresetInternational => 'الدولية فقط';

  @override
  String get routePresetFinalDestination => 'إلى وجهتي الأخيرة';

  @override
  String get routePresetCustom => 'مخصّص';

  @override
  String get routePairDomestic => 'داخلية';

  @override
  String get routePairInternational => 'دولية';

  @override
  String get routeLastPairLocked => 'يجب أن يبقى مسار واحد مفعّلًا على الأقل.';

  @override
  String routeSummaryOn(int on, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total مسار',
      many: '$total مسارًا',
      few: '$total مسارات',
      two: 'مسارين',
      one: 'مسار واحد',
      zero: 'لا مسارات',
    );
    return '$on من $_temp0 مفعّلة';
  }

  @override
  String get routeCapacityMore => 'خيارات سعة إضافية';

  @override
  String get routeCapacityMoreHelp => 'اختياري. اترك الحقل فارغًا لعدم وضع حد.';

  @override
  String get routeParcelsLabel => 'عدد الطرود (اختياري)';

  @override
  String get routeParcelsInvalid =>
      'أدخل عددًا صحيحًا من الطرود بين 1 و10,000.';

  @override
  String get routeHandoverWindowFrom => 'من';

  @override
  String get routeHandoverWindowTo => 'حتى';

  @override
  String get routeHandoverNoteLabel => 'ملاحظة (اختيارية)';

  @override
  String get routeHandoverNoteHint => 'مثال: نلتقي في المقهى قرب محطة الباخرة.';

  @override
  String get routeHandoverNoteSeen =>
      'لا يرى هذه الملاحظة سواك إلى أن تُدفع تكلفة توصيل يمر بهذه المحطة. عندها يراها مُرسِل الطرد أيضًا.';

  @override
  String get routeWindowIncomplete =>
      'حدّد البداية والنهاية معًا أو أزل الفترة.';

  @override
  String get routeWindowOrder => 'يجب أن تنتهي الفترة بعد بدايتها.';

  @override
  String get routeWindowOutside =>
      'يجب أن تقع الفترة بين وصولك إلى هذه المحطة ومغادرتك لها.';

  @override
  String get routeCarryTitle => 'ما تحمله';

  @override
  String get routeCarryHelp =>
      'أوقف ما لن تحمله. وسّع المجموعة لاختيار عناصرها. لا يجدك المُرسِلون إلا للطرود التي تقبلها.';

  @override
  String get routeCarryLastOne => 'يجب أن يبقى نوع واحد على الأقل مفعّلًا.';

  @override
  String routeCarryAcceptedCount(int accepted, int total) {
    return 'تم قبول $accepted من $total';
  }

  @override
  String get routeMaxParcelLabel => 'أكبر طرد أقبله';

  @override
  String get routeMaxParcelAny => 'أي حجم';

  @override
  String get routeMaxParcelAnyHelp => 'بلا حد للحجم';

  @override
  String get journeyStepRoute => 'المسار';

  @override
  String get journeyStepLegs => 'الوسيلة والأوقات';

  @override
  String get journeyStepCapacity => 'السعة';

  @override
  String get journeyStepReview => 'المراجعة';

  @override
  String get journeyRouteWhere => 'إلى أين تسافر؟';

  @override
  String get journeyCapacityTitle => 'كم كيلوغرامًا يمكنك أن تحمل؟';

  @override
  String get journeyCapacityHelp =>
      'سعة واحدة للرحلة كاملة. الطرد لا يشغل حيزًا إلا في المقاطع التي ينتقل فيها.';

  @override
  String get journeyCapacityPerLeg => 'سعتي مختلفة في بعض المقاطع';

  @override
  String get journeyPickupRolePickup => 'استلام';

  @override
  String get journeyPickupRoleDropoff => 'تسليم';

  @override
  String get journeyPickupRoleBoth => 'استلام وتسليم';

  @override
  String get journeyPickupOtherTimes => 'أوقات أخرى';

  @override
  String get journeyPickupNoWindow =>
      'لم يُحدَّد وقت: ستتفقان على موعد في المحادثة.';

  @override
  String get journeyPickupWindowRemove => 'إزالة';

  @override
  String journeyPickupWindowSameDay(
    String city,
    String from,
    String to,
    String date,
  ) {
    return 'يمكن للمرسلين مقابلتك في $city من $from إلى $to، $date (بتوقيت $city)';
  }

  @override
  String journeyPickupWindow(String city, String from, String to) {
    return 'يمكن للمرسلين مقابلتك في $city من $from إلى $to (بتوقيت $city)';
  }

  @override
  String get journeyReviewTitle => 'هل هذه رحلتك؟';

  @override
  String get journeyPauseAction => 'إيقاف الرحلة مؤقتًا';

  @override
  String get journeyPauseConfirmTitle => 'هل تريد إيقاف هذه الرحلة مؤقتًا؟';

  @override
  String get journeyPauseConfirmBody =>
      'يتوقف المُرسِلون عن العثور عليها ولا يمكن لأحد تقديم عرض جديد عليها. تستمر التوصيلات المدفوعة، ولا يمكن قبول عرض معلّق قبل الاستئناف.';

  @override
  String get journeyPaused => 'تم إيقاف الرحلة مؤقتًا.';

  @override
  String get journeyResumeAction => 'استئناف الرحلة';

  @override
  String get journeyResumed => 'تم استئناف الرحلة.';

  @override
  String get journeyPausedBannerTitle => 'هذه الرحلة متوقفة مؤقتًا';

  @override
  String get journeyPausedBannerBody =>
      'لا يجده المُرسِلون ولا يمكن قبول العروض عليه. تستمر التوصيلات المدفوعة كالمعتاد.';

  @override
  String get journeyPausedStaffBody =>
      'أوقفت Wassla هذه الرحلة مؤقتًا. تواصل مع الدعم لاستئنافها.';

  @override
  String get journeyErrorNotPausable =>
      'لا يمكن إيقاف هذه الرحلة مؤقتًا في حالتها الحالية.';

  @override
  String get journeyErrorPausedByStaff =>
      'أوقفت Wassla هذه الرحلة، لذلك لا يستطيع استئنافها إلا الدعم.';

  @override
  String journeyCapacityParcelsValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد',
      many: '$count طردًا',
      few: '$count طرود',
      two: 'طردان',
      one: 'طرد واحد',
      zero: 'لا طرود',
    );
    return '$_temp0';
  }

  @override
  String get journeyHandoverTitle => 'التسليم في محطاتك';

  @override
  String journeyHandoverWindow(String from, String to) {
    return 'بين $from و$to';
  }

  @override
  String get journeyCarryTitle => 'ما تحمله';

  @override
  String get journeyCarryAll => 'يقبل كل أنواع الأشياء';

  @override
  String journeyCarryRefuses(String items) {
    return 'لا يحمل: $items';
  }

  @override
  String get journeyCarryNoFragile => 'لا أشياء قابلة للكسر';

  @override
  String journeyCarriesRoutes(String routes) {
    return 'يحمل الطرود: $routes';
  }

  @override
  String journeyBiggestParcel(String size) {
    return 'أكبر طرد: $size';
  }

  @override
  String get proofExplainerSea =>
      'تذكرة العبّارة أو تأكيد الحجز. نتحقق من المستند ثم يمكنك نشر رحلتك.';

  @override
  String get proofExplainerSeaAuto =>
      'تذكرة العبّارة أو تأكيد الحجز. ستُنشر رحلتك تلقائيًا بعد الموافقة على كل شيء.';

  @override
  String get proofChecklistTitle => 'هل كل شيء واضح؟';

  @override
  String get proofChecklistFlight => 'اسمك والرحلة والتاريخ والمطاران.';

  @override
  String get proofChecklistSea => 'اسمك والعبّارة والتاريخ والميناءان.';

  @override
  String get rejectSea => 'خط باخرة في هذه الرحلة غير متاح حاليًا.';

  @override
  String get rejectPaused => 'أوقف المسافر هذه الرحلة مؤقتًا.';

  @override
  String get rejectHandover =>
      'لا يسلّم المسافر الطرود في الأماكن التي تحتاجها.';

  @override
  String get rejectNotAccepted => 'لا يقبل المسافر هذا النوع من الأشياء.';

  @override
  String get rejectVolume => 'لا توجد مساحة كافية لحجم هذا الطرد.';

  @override
  String get rejectParcelSlots => 'لم يتبقَّ للمسافر مكان لطرد آخر.';

  @override
  String get findTravelersSeaProofApproved => 'تم التحقق من تذكرة الباخرة';

  @override
  String get findTravelersCaveatVolume =>
      'يحدّد هذا المسافر الحجم وطلبك بلا أبعاد، فلم نستطع التحقق من أن طردك يتسع. هو من يقرر عند القبول.';

  @override
  String get staleJourneyPaused =>
      'هذه الرحلة متوقفة مؤقتًا، فلا يمكن قبول أي شيء عليها قبل استئنافها.';

  @override
  String get dealHandoverTitle => 'أين ومتى تلتقيان';

  @override
  String get dealHandoverPickup => 'الاستلام';

  @override
  String get dealHandoverDropoff => 'التسليم';

  @override
  String get trackingNumberLabel => 'رقم التتبع';

  @override
  String get trackingNumberCopy => 'نسخ رقم التتبع';

  @override
  String get trackingNumberCopied => 'تم نسخ رقم التتبع';

  @override
  String get progressTitle => 'تقدّم الرحلة';

  @override
  String get progressIntro =>
      'أخبر المُرسِلين كيف تسير رحلتك. يظهر لهم أنك أرسلت التحديث، ولا يؤثر في أي دفعة.';

  @override
  String get progressReportedAtPort => 'في الميناء';

  @override
  String get progressReportedDeparted => 'انطلقتَ';

  @override
  String get progressReportedArrived => 'وصلتَ';

  @override
  String get progressStepFlightDeparted => 'الصعود إلى الطائرة';

  @override
  String get progressStepFlightArrived => 'الهبوط';

  @override
  String get progressStepDriveDeparted => 'الانطلاق';

  @override
  String get progressStepDriveArrived => 'الوصول';

  @override
  String get progressStepSeaDeparted => 'مغادرة العبارة';

  @override
  String get progressStepSeaArrived => 'وصول العبارة';

  @override
  String progressAvailableFrom(String time) {
    return 'متاح بعد الساعة $time.';
  }

  @override
  String get progressNeedsNetwork =>
      'يتطلب اتصالًا بالإنترنت. لا يُحفظ شيء لوقت لاحق.';

  @override
  String get progressUndo => 'تراجع';

  @override
  String get progressUndoHint => 'يمكنك التراجع عن التحديث خلال 10 دقائق.';

  @override
  String get progressSent => 'تمت مشاركة التحديث مع المُرسِلين.';

  @override
  String get progressUndone => 'تمت إزالة التحديث.';

  @override
  String get progressErrorOffline =>
      'لا يوجد اتصال، لذلك لم يُرسل تحديثك. حاول مرة أخرى عند عودة الاتصال.';

  @override
  String get progressErrorTooEarly => 'الوقت مبكر جدًا للإبلاغ عن هذا.';

  @override
  String get progressErrorOutOfOrder =>
      'هذه الخطوة ليست التالية. اسحب للأسفل للتحديث.';

  @override
  String get progressErrorNotReportable =>
      'لا يمكن لهذه الرحلة استقبال تحديثات الآن.';

  @override
  String get progressErrorUndoClosed =>
      'انتهت الدقائق العشر المتاحة للتراجع عن هذا التحديث.';

  @override
  String get progressErrorHasFollowup =>
      'يعتمد عليه تحديث لاحق، لذلك لا يمكن التراجع عنه.';

  @override
  String progressQuestionDeparted(String place) {
    return 'هل انطلقت من $place؟';
  }

  @override
  String get progressQuestionDepartedBare => 'هل انطلقت؟';

  @override
  String progressQuestionArrived(String place) {
    return 'هل وصلت إلى $place؟';
  }

  @override
  String get progressQuestionArrivedBare => 'هل وصلت؟';

  @override
  String progressQuestionAtPort(String place) {
    return 'هل أنت في ميناء $place؟';
  }

  @override
  String get progressQuestionAtPortBare => 'هل أنت في الميناء؟';

  @override
  String progressQuestionFlightDeparted(String place) {
    return 'هل صعدت إلى طائرتك من $place؟';
  }

  @override
  String get progressQuestionFlightDepartedBare => 'هل أنت في الطائرة؟';

  @override
  String progressQuestionFlightArrived(String place) {
    return 'هل هبطت في $place؟';
  }

  @override
  String get progressQuestionFlightArrivedBare => 'هل هبطت؟';

  @override
  String progressQuestionDriveDeparted(String place) {
    return 'هل انطلقت من $place؟';
  }

  @override
  String get progressQuestionDriveDepartedBare => 'هل انطلقت؟';

  @override
  String progressQuestionDriveArrived(String place) {
    return 'هل وصلت إلى $place؟';
  }

  @override
  String get progressQuestionDriveArrivedBare => 'هل وصلت؟';

  @override
  String progressQuestionSeaDeparted(String place) {
    return 'هل غادرت العبارة $place؟';
  }

  @override
  String get progressQuestionSeaDepartedBare => 'هل غادرت العبارة؟';

  @override
  String progressQuestionSeaArrived(String place) {
    return 'هل وصلت العبارة إلى $place؟';
  }

  @override
  String get progressQuestionSeaArrivedBare => 'هل وصلت العبارة؟';

  @override
  String get progressYesDeparted => 'نعم، انطلقتُ';

  @override
  String get progressYesArrived => 'نعم، وصلتُ';

  @override
  String get progressYesAtPort => 'نعم، أنا هنا';

  @override
  String get progressYesFlightDeparted => 'نعم، أنا في الطائرة';

  @override
  String get progressYesFlightArrived => 'هبطتُ';

  @override
  String get progressYesDriveDeparted => 'نعم، انطلقت';

  @override
  String get progressYesDriveArrived => 'نعم، وصلت';

  @override
  String get progressYesSea => 'نعم';

  @override
  String progressEventConfirmed(String step, String time) {
    return '$step في $time';
  }

  @override
  String get progressEventConfirmedBy => 'أكّد ذلك المسافر';

  @override
  String get progressEventConfirmedByYou => 'تم التأكيد من طرفك';

  @override
  String progressEventEstimate(String time) {
    return 'يُتوقع الآن $time';
  }

  @override
  String progressEventEstimateNote(String scheduled) {
    return 'تقدير المسافر · المخطط $scheduled';
  }

  @override
  String progressEventEstimateNoteYou(String scheduled) {
    return 'تقديرك · المخطط $scheduled';
  }

  @override
  String progressEventDue(String time) {
    return 'كان الموعد $time';
  }

  @override
  String get progressEventDueNote => 'بانتظار تأكيد المسافر';

  @override
  String get progressEventDueNoteYou => 'بانتظار تأكيدك';

  @override
  String progressEventScheduled(String time) {
    return 'المقرر $time';
  }

  @override
  String progressEventNotReported(String step) {
    return '$step: لم يُبلَّغ عنه';
  }

  @override
  String progressCityTime(String time, String city) {
    return '$time بتوقيت $city';
  }

  @override
  String progressTimeScheduled(String time) {
    return 'المقرر $time';
  }

  @override
  String progressTimeEstimate(String time) {
    return 'تقديرك: $time';
  }

  @override
  String get progressQuestionNote => 'يُبلَّغ كل مُرسِل على هذه المرحلة.';

  @override
  String get progressAskLater => 'اسألني لاحقًا';

  @override
  String progressSnoozedUntil(String time) {
    return 'سنعيد سؤالك في $time';
  }

  @override
  String get progressRunningLate => 'أنا متأخر';

  @override
  String get reminderAnswerSent => 'تم. يمكن لمُرسِلي الطرود رؤية ذلك.';

  @override
  String reminderAnswerSnoozed(String time) {
    return 'سنسألك مجددًا عند $time.';
  }

  @override
  String get reminderAnswerAlready =>
      'تمت الإجابة مسبقًا. افتح Wassla لرؤية رحلتك.';

  @override
  String get reminderAnswerFailed =>
      'تعذّر إرسال إجابتك. اضغط للإجابة في Wassla.';

  @override
  String get progressDelayTitle => 'هل أنت متأخر؟';

  @override
  String get progressDelayQuestionBoard => 'متى تتوقع الصعود الآن؟';

  @override
  String get progressDelayQuestionLeave => 'متى تتوقع المغادرة الآن؟';

  @override
  String get progressDelayQuestionLand => 'متى تتوقع الهبوط الآن؟';

  @override
  String get progressDelayQuestionArrive => 'متى تتوقع الوصول الآن؟';

  @override
  String get progressDelayIn30 => 'بعد 30 دقيقة';

  @override
  String get progressDelayIn1Hour => 'بعد ساعة';

  @override
  String get progressDelayIn2Hours => 'بعد ساعتين';

  @override
  String get progressDelayLate30 => 'تأخير 30 دقيقة';

  @override
  String get progressDelayLate1Hour => 'تأخير ساعة';

  @override
  String get progressDelayLate2Hours => 'تأخير ساعتين';

  @override
  String get progressDelayOther => 'وقت آخر';

  @override
  String progressDelayNewTime(String time) {
    return 'الوقت الجديد: $time';
  }

  @override
  String get progressDelaySubmit => 'أبلغ مُرسِليّ';

  @override
  String get progressDelayNote =>
      'سيراه كل مُرسِل لديه طرد على هذه المرحلة، مع الإشارة إلى أنه تقديرك.';

  @override
  String get progressDelayChangeTimes => 'تعديل مواعيد الرحلة';

  @override
  String get progressErrorEstimateClosed =>
      'هذه الخطوة مكتملة بالفعل، لا يوجد ما يُعدَّل.';

  @override
  String get progressErrorEstimateInPast => 'اختر وقتًا في المستقبل.';

  @override
  String get progressErrorEstimateTooLate =>
      'هذا يتجاوز 48 ساعة بعد الموعد المخطط. عدّل مواعيد الرحلة بدلًا من ذلك.';

  @override
  String get progressErrorEstimateOrder => 'يجب أن يكون الوصول بعد المغادرة.';

  @override
  String get trackingTitle => 'أين طردك';

  @override
  String get trackingSubtitle =>
      'بتقرير من مسافرك، وليس عبر GPS. الأوقات بالتوقيت المحلي لكل مدينة. رمز المستلم وحده يعني التسليم.';

  @override
  String get trackingTitleTraveler => 'الطرد الذي تحمله';

  @override
  String get trackingSubtitleTraveler =>
      'الأوقات بالتوقيت المحلي لكل مدينة. أدخل رمز المستلم عند التسليم لتأكيد التسليم.';

  @override
  String get problemsTitle => 'المشكلات المبلَّغ عنها';

  @override
  String get problemReportAction => 'الإبلاغ عن مشكلة';

  @override
  String get problemSheetTitle => 'الإبلاغ عن مشكلة';

  @override
  String get problemSheetIntro => 'ما الذي حدث في هذا التوصيل؟';

  @override
  String get problemKindSenderUnavailable => 'المُرسِل لم يحضر';

  @override
  String get problemKindTravelerNoShow => 'المسافر لم يحضر';

  @override
  String get problemKindRecipientUnavailable => 'المستلم غير متاح';

  @override
  String get problemKindParcelMismatch => 'الطرد لا يطابق الوصف';

  @override
  String get problemKindParcelDamaged => 'الطرد تالف';

  @override
  String get problemKindPickupRefused => 'رُفض الطرد عند الاستلام';

  @override
  String get problemKindParcelLost => 'فُقد الطرد';

  @override
  String get problemKindParcelStolen => 'سُرق الطرد';

  @override
  String get problemKindParcelSeized => 'حُجز الطرد';

  @override
  String get problemKindParcelDelayed => 'تأخّر الطرد';

  @override
  String get problemKindNotDelivered => 'لم يُسلَّم الطرد';

  @override
  String get problemClaimLabel => 'قيمة المطالبة عن الطرد (اختياري)';

  @override
  String get problemClaimHelp =>
      'لا يطّلع على المطالبة سوى أنت وفريق وصلة. تقديم المطالبة لا يضمن التعويض.';

  @override
  String get problemClaimInvalid =>
      'أدخل مبلغًا موجبًا باليورو مع منزلتين عشريتين كحد أقصى.';

  @override
  String get problemClaimPending => 'المطالبة قيد المراجعة';

  @override
  String get problemClaimRecorded => 'سُجّلت المطالبة';

  @override
  String get problemClaimDeclined => 'رُفضت المطالبة';

  @override
  String get problemBeforePickup => 'قبل الاستلام';

  @override
  String get problemInTransit => 'أثناء النقل';

  @override
  String get problemDelivered => 'بعد التسليم';

  @override
  String get problemPhotoIntro =>
      'صورة اختيارية لفريق وصلة فقط. بصيغة JPEG أو PNG وحجم لا يتجاوز 10 ميغابايت.';

  @override
  String get problemPhotoReadyTitle => 'تم حفظ البلاغ';

  @override
  String get problemSendPhoto => 'إرسال الصورة';

  @override
  String get problemPhotoReady => 'تم اختيار الصورة';

  @override
  String get problemPhotoAttached => 'أُرسلت الصورة إلى فريق وصلة';

  @override
  String get problemPhotoPartial =>
      'حُفظ بلاغك، لكن لم تُرسَل الصورة. أعد محاولة إرسال الصورة فقط.';

  @override
  String get problemPhotoInvalid =>
      'اختر صورة JPEG أو PNG بحجم لا يتجاوز 10 ميغابايت.';

  @override
  String get problemPhotoClosed =>
      'حُفظ بلاغك. لم يعد بإمكانك إضافة صورة إليه.';

  @override
  String get problemDuplicate => 'يوجد بلاغ سابق. راجعه في تفاصيل التوصيل.';

  @override
  String get problemKindTripDisrupted => 'الرحلة أُلغيت أو تأخرت';

  @override
  String get problemKindCustomsDelay => 'الطرد محتجز في الجمارك';

  @override
  String get problemKindOther => 'شيء آخر';

  @override
  String get problemNoteLabel => 'ماذا حدث؟ (اختياري)';

  @override
  String get problemNoteHint =>
      'يمكن للطرفين قراءة هذه الملاحظة. لا تذكر معلومات خاصة.';

  @override
  String get problemNextBody =>
      'يسجّل هذا البلاغ المشكلة لتراجعها Wassla. وهو لا يلغي التسليم ولا يسترد أي مبلغ من تلقاء نفسه.';

  @override
  String get problemPhotoOnlyStaff => 'فريقنا فقط يراها';

  @override
  String get problemDoesNotStopMoney =>
      'البلاغ لا يوقف المال. افتح نزاعًا لذلك.';

  @override
  String get problemSendAction => 'إرسال البلاغ';

  @override
  String get problemReportedByYou => 'أبلغتَ عنها';

  @override
  String get problemReportedByOther => 'أبلغ عنها الطرف الآخر';

  @override
  String get problemStatusOpen => 'أُرسل';

  @override
  String get problemStatusEscalated => 'لدى فريق Wassla';

  @override
  String get problemStatusAcknowledged => 'قيد المراجعة';

  @override
  String get problemStatusClosed => 'مغلق';

  @override
  String get problemErrorOffline =>
      'لا يوجد اتصال. لم يُرسل شيء. حاول مرة أخرى عند عودة الاتصال.';

  @override
  String get problemErrorNoShowClosed =>
      'لا يمكن الإبلاغ الآن. قد لا يكون وقت التسليم قد حان، أو أن الطرد استُلم بالفعل.';

  @override
  String get problemErrorNotAllowed =>
      'لا يمكن تقديم بلاغ عن هذا التوصيل الآن.';

  @override
  String get problemErrorNoteTooLong =>
      'الملاحظة طويلة جدًا. اجعلها أقل من 1000 حرف.';

  @override
  String get noShowActionSender => 'المُرسِل لم يحضر';

  @override
  String get noShowActionTraveler => 'المسافر لم يحضر';

  @override
  String get noShowSheetIntro => 'أخبرنا إذا لم يحضر الطرف الآخر للتسليم.';

  @override
  String get noShowNextBody =>
      'سيراجع فريق Wassla البلاغ. لم يُلغَ أو يُسترد أي شيء حتى الآن.';

  @override
  String get noShowSendAction => 'إرسال إلى Wassla';

  @override
  String get noShowReportedSender => 'أبلغتَ بأن المُرسِل لم يحضر';

  @override
  String get noShowReportedTraveler => 'أبلغتَ بأن المسافر لم يحضر';

  @override
  String get noShowMessageInChat => 'مراسلة في المحادثة';

  @override
  String get noShowReplyInChat => 'الرد في المحادثة';

  @override
  String get noShowAgainstSenderTitle => 'المسافر يقول إنك لم تحضر';

  @override
  String get noShowAgainstSenderBody =>
      'إذا كان هناك سوء فهم، أخبره في المحادثة. سيراجع فريق Wassla الأمر. لم يُلغَ أو يُسترد أي شيء حتى الآن.';

  @override
  String get noShowAgainstTravelerTitle => 'المُرسِل يقول إنك لم تحضر';

  @override
  String get noShowAgainstTravelerBody =>
      'إذا كان هناك سوء فهم، أخبره في المحادثة. سيراجع فريق Wassla الأمر. لم يُلغَ أو يُسترد أي شيء حتى الآن.';

  @override
  String get scheduleDeparture => 'المغادرة';

  @override
  String get scheduleArrival => 'الوصول';

  @override
  String get schedulePickup => 'استلام الطرد';

  @override
  String get scheduleParcelFallback => 'طرد';

  @override
  String get scheduleReasonDeadline => 'الوصول الجديد بعد موعدك النهائي.';

  @override
  String get scheduleReasonShift => 'يتغير وقت الوصول بأكثر من الحد المسموح.';

  @override
  String get scheduleReasonPickup => 'يتغير وقت استلام الطرد.';

  @override
  String scheduleWaitingPill(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'بانتظار $count مُرسِل',
      many: 'بانتظار $count مُرسِلًا',
      few: 'بانتظار $count مُرسِلين',
      two: 'بانتظار مُرسِلَين',
      one: 'بانتظار مُرسِل واحد',
      zero: 'لا أحد بانتظار الموافقة',
    );
    return '$_temp0';
  }

  @override
  String get scheduleWaitingBody =>
      'تبقى مواعيد رحلتك كما هي إلى أن يرد كل مُرسِل مطلوب موافقته.';

  @override
  String get scheduleSendersTitle => 'المُرسِلون المطلوب ردهم';

  @override
  String get scheduleConsentPending => 'بالانتظار';

  @override
  String get scheduleConsentAccepted => 'وافق';

  @override
  String get scheduleConsentDeclined => 'رفض';

  @override
  String get scheduleWithdrawAction => 'سحب المواعيد الجديدة';

  @override
  String get scheduleWithdrawn => 'تم سحب المواعيد الجديدة.';

  @override
  String get scheduleWithdrawnByYou =>
      'سحبتَ آخر مواعيد جديدة. تبقى رحلتك بمواعيدها السابقة.';

  @override
  String get scheduleWithdrawnNoLongerValid =>
      'أُلغيت آخر مواعيد جديدة لأن الرحلة تقدمت. تبقى رحلتك بمواعيدها الحالية.';

  @override
  String get scheduleChangeTitle => 'تغيير المواعيد';

  @override
  String get scheduleChangeIntro =>
      'اختر الأوقات الجديدة. سترى من يتأثر قبل إرسال أي شيء.';

  @override
  String get scheduleStopsNote =>
      'يمكن تغيير المواعيد فقط في رحلة قائمة. لإضافة محطة أو إزالتها، ألغِ الرحلة وأنشئ رحلة جديدة.';

  @override
  String get scheduleReviewAction => 'التالي';

  @override
  String get scheduleReviewTitle => 'أوقاتك الجديدة';

  @override
  String get scheduleEditTimes => 'تغيير الأوقات';

  @override
  String get scheduleSendAction => 'اطلب موافقة المُرسلين';

  @override
  String get scheduleApplyAction => 'احفظ الأوقات الجديدة';

  @override
  String get scheduleAppliesAtOnceTitle => 'لا تلزم أي موافقة';

  @override
  String get scheduleAppliesAtOnceBody =>
      'تسري الأوقات الجديدة عند حفظها، ونخبر المُرسلين المعنيين.';

  @override
  String scheduleWaitsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'يلزم أن يوافق $count مُرسلًا',
      few: 'يلزم أن يوافق $count مُرسلين',
      two: 'يلزم أن يوافق المُرسلان',
      one: 'يلزم أن يوافق المُرسل',
    );
    return '$_temp0';
  }

  @override
  String get scheduleWaitsBody => 'حتى ذلك الحين لا يتغير شيء.';

  @override
  String get scheduleNoParcelsAffected => 'لا يتأثر أي طرد بهذه المواعيد.';

  @override
  String get scheduleMustAgreeTitle => 'من تلزم موافقته';

  @override
  String get scheduleToldTitle => 'من سنخبره';

  @override
  String get scheduleReasonLabel => 'أخبرهم بالسبب (اختياري)';

  @override
  String get scheduleReasonHint => 'تأخرت رحلتي.';

  @override
  String scheduleSentToSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم الإرسال. بانتظار $count مُرسِل.',
      many: 'تم الإرسال. بانتظار $count مُرسِلًا.',
      few: 'تم الإرسال. بانتظار $count مُرسِلين.',
      two: 'تم الإرسال. بانتظار مُرسِلَين.',
      one: 'تم الإرسال. بانتظار مُرسِل واحد.',
      zero: 'تم الإرسال.',
    );
    return '$_temp0';
  }

  @override
  String get scheduleApplied =>
      'تم حفظ المواعيد الجديدة وإبلاغ المُرسِلين المتأثرين.';

  @override
  String get scheduleErrorOffline =>
      'لا يوجد اتصال. لم يتغير شيء. حاول مرة أخرى عند عودة الاتصال.';

  @override
  String get scheduleErrorNotReschedulable =>
      'لا يمكن تغيير المواعيد إلا في رحلة منشورة وغير منتهية.';

  @override
  String get scheduleErrorEmpty =>
      'هذه هي المواعيد الحالية. غيّر موعدًا واحدًا على الأقل.';

  @override
  String get scheduleErrorPending =>
      'هناك مواعيد جديدة بانتظار المُرسِلين. اسحبها أولًا لإرسال غيرها.';

  @override
  String get scheduleErrorLegArrived => 'لا يمكن تغيير مرحلة وصلت بالفعل.';

  @override
  String get scheduleErrorLegDeparted =>
      'المرحلة التي غادرت بالفعل تحتفظ بموعد مغادرتها. يمكن تغيير وصولها فقط.';

  @override
  String get scheduleErrorDepartureInPast =>
      'لا يمكن أن يكون موعد المغادرة في الماضي.';

  @override
  String get scheduleErrorNotWaiting =>
      'لم تعد هذه المواعيد بالانتظار. تم تحديث الشاشة.';

  @override
  String get scheduleAnswerTitle => 'مواعيد جديدة';

  @override
  String get scheduleNoneTitle => 'لا تغيير في المواعيد';

  @override
  String get scheduleNoneBody => 'لم يغيّر المسافر مواعيد هذا التوصيل.';

  @override
  String get scheduleAskedHeadline => 'غيّر المسافر المواعيد';

  @override
  String get scheduleYouAcceptedHeadline => 'وافقتَ على المواعيد الجديدة';

  @override
  String get scheduleYouDeclinedHeadline => 'رفضتَ المواعيد الجديدة';

  @override
  String get scheduleAppliedHeadline => 'المواعيد الجديدة سارية';

  @override
  String get scheduleAppliedBody =>
      'تسير رحلة المسافر الآن وفق المواعيد أدناه.';

  @override
  String get scheduleWithdrawnHeadline => 'تم سحب المواعيد الجديدة';

  @override
  String get scheduleWithdrawnBody =>
      'لا يتغير شيء في توصيلك. تبقى المواعيد السابقة سارية.';

  @override
  String get scheduleInformedHeadline => 'تغيّرت مواعيد المسافر';

  @override
  String get scheduleInformedBody =>
      'تم استلام طردك بالفعل، لذا لا يُطلب موافقتك. يبقى موعد الوصول الذي اتفقتَ عليه عند الدفع يحميك. إذا حدث خطأ يمكنك الإبلاغ عن مشكلة أو فتح نزاع.';

  @override
  String get scheduleLegsTitle => 'المراحل المتغيّرة';

  @override
  String get scheduleAcceptAction => 'نعم، يناسبني';

  @override
  String get scheduleAcceptInstead => 'قبول المواعيد الجديدة بدلًا من ذلك';

  @override
  String get scheduleDeclineAction => 'لا';

  @override
  String get scheduleDeclineInstead => 'رفض بدلًا من ذلك';

  @override
  String get scheduleDeclineKeep => 'رجوع';

  @override
  String get scheduleDeclineConfirmTitle => 'رفض المواعيد الجديدة؟';

  @override
  String get scheduleDeclineConfirmBody =>
      'لن يُلغى شيء. بعدها يمكنك إلغاء هذا التوصيل، ولأن المسافر هو من غيّر المواعيد لا يُحتسب الإلغاء عليك. يمكنك تغيير رأيك ما دام المسافر لم يقرر بعد.';

  @override
  String get scheduleAcceptedSnack => 'وافقتَ على المواعيد الجديدة.';

  @override
  String get scheduleDeclinedSnack => 'رفضتَ المواعيد الجديدة.';

  @override
  String get scheduleIfYouCancelTitle => 'إذا ألغيتَ الآن';

  @override
  String get scheduleCancelCountsAsTraveler =>
      'يُحتسب كإلغاء من المسافر لأنه هو من غيّر المواعيد.';

  @override
  String get scheduleCancelNotAvailable => 'لا يمكن إلغاء هذا التوصيل الآن.';

  @override
  String get scheduleInformedActionsTitle => 'إذا حدث خطأ';

  @override
  String get scheduleErrorNoAnswerNeeded => 'لا حاجة إلى ردّ لهذا التوصيل.';

  @override
  String get scheduleViewAction => 'عرض';

  @override
  String get scheduleDealAskedBody =>
      'راجع المواعيد الجديدة وأخبرنا إن كانت مناسبة لك.';

  @override
  String get scheduleDealDeclinedBody =>
      'يمكنك إلغاء هذا التوصيل ولن يُحتسب عليك.';

  @override
  String get scheduleDealAcceptedBody =>
      'وافقتَ على المواعيد الجديدة. بانتظار المُرسِلين الآخرين.';

  @override
  String get scheduleDealInformedBody =>
      'تغيّرت مواعيد المسافر بعد استلام الطرد. اطّلع على المواعيد القديمة والجديدة.';

  @override
  String offerAnswerBy(String when) {
    return 'أجب قبل $when';
  }

  @override
  String offerWaitingUntil(String when) {
    return 'بانتظار الرد حتى $when';
  }

  @override
  String offerAnswerWithin(String time) {
    return 'أجب خلال $time';
  }

  @override
  String offerWaitingWithin(String time) {
    return 'بانتظار الرد، تبقّى $time';
  }

  @override
  String offerMinutesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count دقيقة',
      many: '$count دقيقة',
      few: '$count دقائق',
      two: 'دقيقتين',
      one: 'دقيقة واحدة',
      zero: 'أقل من دقيقة',
    );
    return '$_temp0';
  }

  @override
  String get offerDeadlinePassed => 'انتهت مهلة الرد';

  @override
  String offerExpiredOn(String when) {
    return 'انتهت الصلاحية في $when';
  }

  @override
  String get offerExpiredTitle => 'انتهت صلاحية هذا الطلب';

  @override
  String get offerExpiredBodySender =>
      'لم تصل إجابة في الوقت المحدد. لم يُخصم أي مبلغ إضافي، وما زال طردك متاحًا لمسافرين آخرين.';

  @override
  String get offerExpiredBodyTraveler =>
      'لم يصل رد في الوقت المناسب. لم يُحجز أو يُخصم شيء. قد تناسب رحلتك طرود أخرى.';

  @override
  String get offerExpiredActionSender => 'ابحث عن مسافر آخر';

  @override
  String get offerExpiredActionTraveler => 'تصفّح الطرود';

  @override
  String requestFitsTripHint(String route) {
    return 'مقترح لرحلتك $route';
  }

  @override
  String get discoveryFocusGoneRequestTitle => 'هذا الطرد لم يعد متاحًا';

  @override
  String get discoveryFocusGoneRequestBody =>
      'ربما تم قبوله أو سحبه. هذه هي الطرود المتاحة الآن.';

  @override
  String get discoveryFocusGoneTripTitle => 'هذه الرحلة لم تعد معروضة';

  @override
  String get discoveryFocusGoneTripBody => 'هذه هي الرحلات المعروضة الآن.';

  @override
  String get reviewsTitle => 'التقييمات';

  @override
  String reviewsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تقييم',
      many: '$count تقييمًا',
      few: '$count تقييمات',
      two: 'تقييمان',
      one: 'تقييم واحد',
    );
    return '$_temp0';
  }

  @override
  String reviewsRatingA11y(String rating, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تقييم',
      many: '$count تقييمًا',
      few: '$count تقييمات',
      two: 'تقييمان',
      one: 'تقييم واحد',
    );
    return 'التقييم $rating من 5، $_temp0. يفتح التقييمات.';
  }

  @override
  String get reviewsEmptyTitle => 'لا توجد تقييمات بعد';

  @override
  String get reviewsEmptyBody =>
      'يظهر التقييم هنا بعد تقييم التوصيل وفتح التقييم للطرفين.';

  @override
  String get reviewsOffTitle => 'التقييمات غير متاحة';

  @override
  String get reviewsOffBody => 'التقييمات متوقفة حاليًا. يُرجى العودة لاحقًا.';

  @override
  String get reviewsGoneTitle => 'لم يعد هذا متاحًا';

  @override
  String get reviewsGoneBody =>
      'لم يعد هذا الشخص أو الرحلة معروضًا، لذا لا يمكن عرض تقييماته.';

  @override
  String get reviewsFromSender => 'من مُرسِل';

  @override
  String get reviewsFromTraveler => 'من مسافر';

  @override
  String get reviewsCommentRemoved => 'أزالت Wassla التعليق';

  @override
  String get reviewsMenuLabel => 'خيارات التقييم';

  @override
  String get reviewsReportAction => 'إبلاغ';

  @override
  String get reviewsReportReceived => 'لقد أبلغتَ عن هذا التقييم. وصلنا بلاغك.';

  @override
  String get reviewsReportReviewed => 'لقد أبلغتَ عن هذا التقييم. راجعناه.';

  @override
  String get reviewReportSheetTitle => 'الإبلاغ عن هذا التقييم';

  @override
  String get reviewReportSheetIntro =>
      'أخبرنا بما هو خاطئ. سنراجعه، ولن يُبلَّغ الشخص بأنك أبلغت عنه.';

  @override
  String get reviewReasonOffensive => 'مسيء أو مهين';

  @override
  String get reviewReasonPersonalInformation => 'يكشف معلومات شخصية';

  @override
  String get reviewReasonUnrelated => 'لا علاقة له بالتوصيل';

  @override
  String get reviewReasonUntrue => 'غير صحيح';

  @override
  String get reviewReasonOther => 'سبب آخر';

  @override
  String get reviewReportNoteLabel => 'ملاحظة (اختيارية)';

  @override
  String get reviewReportNoteHint => 'أي شيء يساعدنا على الفهم';

  @override
  String get reviewReportSend => 'إرسال البلاغ';

  @override
  String get reviewReportThanks => 'شكرًا، سنراجعه';

  @override
  String get reviewReportOwn => 'لا يمكنك الإبلاغ عن تقييمك.';

  @override
  String get reviewReportRemoved => 'أزالت Wassla هذا التقييم بالفعل.';

  @override
  String get reviewReportGone => 'لم يعد هذا التقييم متاحًا.';

  @override
  String get ratingRemovedByWassla => 'أزالته Wassla، ولا يُحتسب';

  @override
  String get ratingCommentHiddenByWassla =>
      'أخفت Wassla التعليق عن الآخرين. ما زالت الدرجة محتسبة.';

  @override
  String get supportEmailSubject => 'مساعدة بخصوص Wassla';

  @override
  String supportEmailFailed(String email) {
    return 'لم يُفتح أي تطبيق بريد. اكتب إلى $email.';
  }

  @override
  String get authVerifyResent =>
      'أرسلنا رمزًا جديدًا. استخدم الرمز في أحدث رسالة.';

  @override
  String get authVerifyResend => 'إرسال الرمز مرة أخرى';

  @override
  String get profileVerifyEmail => 'تأكيد البريد الإلكتروني';

  @override
  String get accountGateEmail => 'المتابعة بالبريد الإلكتروني';

  @override
  String get accountGateHaveAccount => 'لدي حساب بالفعل';

  @override
  String get accountReasonPostRequestTitle => 'أنشئ حسابك\nلإرسال طردك.';

  @override
  String get accountReasonPostRequestBody =>
      'يرى المسافرون مَن يرسل الطرد. يبقى مبلغ الدفع محفوظًا لدينا، وتُحوَّل أرباح المسافر بعد 48 ساعة من التسليم.';

  @override
  String get accountReasonPostTripTitle => 'أنشئ حسابك\nلنشر رحلتك.';

  @override
  String get accountReasonPostTripBody =>
      'يختار المُرسِلون مسافرين يثقون بهم. يعرض حسابك حالة التحقق من هويتك وتقييماتك.';

  @override
  String get accountReasonCarryTitle => 'أنشئ حسابك\nلحمل هذا الطرد.';

  @override
  String get accountReasonCarryBody =>
      'يرى المُرسِل مَن أبدى استعداده لحمل الطرد. تُحوَّل أرباحك إلى حسابك بعد 48 ساعة من التسليم.';

  @override
  String get accountReasonAlertTitle => 'أنشئ حسابك\nلتلقّي تنبيهات المسار.';

  @override
  String get accountReasonAlertBody =>
      'نُعلمك عندما تتوافق رحلة أو طرد مع هذا المسار.';

  @override
  String get accountReasonReportTitle => 'أنشئ حسابك\nللإبلاغ عن هذا المحتوى.';

  @override
  String get accountReasonReportBody =>
      'يُرسل الأعضاء البلاغات كي نتمكن من مراجعتها معهم.';

  @override
  String get accountReasonDeliveriesTitle => 'أنشئ حسابك\nلمتابعة التوصيلات.';

  @override
  String get accountReasonDeliveriesBody =>
      'تظهر الطرود التي ترسلها وتحملها كلها في مكان واحد.';

  @override
  String get accountReasonChatTitle => 'أنشئ حسابك\nلبدء المحادثة.';

  @override
  String get accountReasonChatBody =>
      'تُتاح المحادثة بين المُرسِل والمسافر بعد دفع تكلفة التوصيل.';

  @override
  String get accountReasonNotificationsTitle => 'أنشئ حسابك\nلتلقّي الإشعارات.';

  @override
  String get accountReasonNotificationsBody =>
      'تظهر هنا العروض والرسائل وتحديثات التوصيل.';

  @override
  String get accountReasonGenericTitle => 'أنشئ حسابك\nلتبدأ.';

  @override
  String get accountReasonGenericBody =>
      'أرسل طردًا، أو احمل طردًا في رحلة تخطط لها بالفعل.';

  @override
  String get guestSignedOutNotice => 'تم تسجيل خروجك. سجّل الدخول مجددًا.';

  @override
  String get guestNoticeDismiss => 'إغلاق';

  @override
  String get guestHowItWorks => 'كيف تعمل Wassla؟';

  @override
  String get guestAccountAction => 'سجّل الدخول أو أنشئ حسابًا';

  @override
  String get guestChatTitle => 'تظهر محادثاتك هنا';

  @override
  String get guestChatBody =>
      'تُتاح المحادثة بين المُرسِل والمسافر بعد دفع تكلفة التوصيل.';

  @override
  String get guestProfileTitle => 'أنت تتصفّح بصفتك ضيفًا';

  @override
  String get guestProfileBody =>
      'أنشئ حسابًا لإرسال طرد أو حمله. يستغرق ذلك دقيقتين.';

  @override
  String get socialContinueWithApple => 'المتابعة باستخدام Apple';

  @override
  String get socialContinueWithGoogle => 'المتابعة باستخدام Google';

  @override
  String get socialOr => 'أو';

  @override
  String get socialGoogleFailed =>
      'تعذّر تسجيل دخولك عبر Google. أعد المحاولة.';

  @override
  String socialProviderReason(String reason) {
    return 'السبب الذي ذكرته Google: $reason';
  }

  @override
  String get socialAppleFailed => 'تعذّر تسجيل دخولك عبر Apple. أعد المحاولة.';

  @override
  String get socialGoogleUnavailable =>
      'تسجيل الدخول عبر Google غير متاح حاليًا.';

  @override
  String get socialAppleUnavailable =>
      'تسجيل الدخول عبر Apple غير متاح حاليًا.';

  @override
  String get socialAccountDisabled =>
      'هذا الحساب موقوف. تواصل مع الدعم إذا كنت تعتقد أن هناك خطأ.';

  @override
  String get accountNameTitle => 'بأي اسم نناديك؟';

  @override
  String get accountNameBody =>
      'لم تُضف اسمًا إلى حسابك بعد. يظهر اسمك في عروضك وتوصيلاتك للأشخاص الذين ترسل الطرود أو تحملها معهم.';

  @override
  String get accountNameLabel => 'اسمك';

  @override
  String get chatSafetySubtitle => 'للإبلاغ عن رسالة، اضغط عليها مطوّلًا.';

  @override
  String get chatBlockAction => 'حظر';

  @override
  String get chatBlockActionDetail =>
      'لا رسائل ولا توصيلات جديدة بينكما بعد الآن.';

  @override
  String get chatUnblockAction => 'إلغاء الحظر';

  @override
  String get chatUnblockActionDetail => 'يمكنكما تبادل الرسائل من جديد.';

  @override
  String get chatBlockConfirmTitle => 'حظر هذا العضو؟';

  @override
  String get chatBlockConfirmBody =>
      'لن يتمكن أيّ منكما من إرسال رسائل هنا، ولا من بدء توصيل جديد مع الآخر. يستمر التوصيل المدفوع مسبقًا كما اتُّفق عليه. يمكنك إلغاء الحظر في أي وقت من الملف الشخصي.';

  @override
  String get chatBlockDone => 'حظرت هذا العضو.';

  @override
  String get chatUnblockDone => 'ألغيت حظر هذا العضو.';

  @override
  String get chatBlockedByMeTitle => 'حظرت هذا العضو';

  @override
  String get chatBlockedByMeBody =>
      'لا يمكن لأيّ منكما إرسال رسائل هنا. يستمر التوصيل المدفوع مسبقًا كما اتُّفق عليه.';

  @override
  String get chatBlockedTitle => 'المراسلة متوقفة';

  @override
  String get chatBlockedBody =>
      'لم يعد بإمكانك إرسال رسائل في هذه المحادثة. يستمر التوصيل المدفوع مسبقًا كما اتُّفق عليه.';

  @override
  String get chatBlockedPill => 'محظور';

  @override
  String get chatReportTitle => 'الإبلاغ عن هذه الرسالة';

  @override
  String get chatReportSubtitle =>
      'يراجع فريق Wassla كل بلاغ خلال يوم واحد. لا يُخبَر صاحب الرسالة بمن أبلغ عنها.';

  @override
  String get chatReportReasonLabel => 'ما المشكلة فيها؟';

  @override
  String get chatReportReasonSpam => 'رسائل مزعجة أو إعلانات';

  @override
  String get chatReportReasonHarassment => 'تحرّش أو تهديد';

  @override
  String get chatReportReasonScam => 'احتيال، أو طلب الدفع خارج Wassla';

  @override
  String get chatReportReasonInappropriate => 'مسيء أو غير لائق';

  @override
  String get chatReportReasonOther => 'شيء آخر';

  @override
  String get chatReportChooseReason => 'اختر سببًا.';

  @override
  String get chatReportNoteLabel => 'هل تريد إضافة شيء؟ (اختياري)';

  @override
  String get chatReportAlsoBlock => 'حظر هذا العضو أيضًا';

  @override
  String get chatReportAlsoBlockDetail =>
      'لن يتمكن أيّ منكما من إرسال رسائل هنا بعد الآن.';

  @override
  String get chatReportSend => 'إرسال البلاغ';

  @override
  String get chatReportSent => 'شكرًا. سيراجعه فريق Wassla.';

  @override
  String get listingSafetyMenu => 'الإبلاغ أو الحظر';

  @override
  String get listingReportProfileTitle => 'الإبلاغ عن هذا الملف';

  @override
  String get listingReportTripTitle => 'الإبلاغ عن هذه الرحلة';

  @override
  String get listingReportRequestTitle => 'الإبلاغ عن هذا الطلب';

  @override
  String get listingReportSubtitle =>
      'يراجع فريق Wassla كل بلاغ خلال يوم واحد. لا يُخبَر صاحب المحتوى بمن أبلغ عنه.';

  @override
  String get listingReportReasonProhibited => 'مادة محظورة أو خطرة';

  @override
  String get listingReportReasonFake => 'مزيف أو مضلّل';

  @override
  String get listingReportAlsoBlockDetail =>
      'لن يرى أحدكما رحلات الآخر أو طلباته أو ملفه، ولن تتمكنا من بدء توصيل جديد معًا.';

  @override
  String listingBlockConfirmTitle(String name) {
    return 'هل تريد حظر $name؟';
  }

  @override
  String get listingBlockConfirmBody =>
      'لن يرى أحدكما رحلات الآخر أو طلباته أو ملفه، ولن تتمكنا من بدء توصيل جديد معًا. يستمر التوصيل المدفوع مسبقًا. يمكنك إلغاء الحظر من الملف > الأشخاص المحظورون.';

  @override
  String get listingOwnContent => 'لا يمكنك الإبلاغ عن إعلانك أو حظره.';

  @override
  String get listingGone => 'هذا الإعلان لم يعد متاحًا.';

  @override
  String get chatMessageRemoved => 'أزالتها Wassla';

  @override
  String get chatDeletedAccount => 'حساب محذوف';

  @override
  String get partyBlockedTitle => 'غير ممكن مع هذا العضو';

  @override
  String get partyBlockedBody =>
      'حظر أحدكما الآخر، لذا لا يمكن لأيّ منكما بدء توصيل مع الآخر. تجد الأشخاص الذين تحظرهم في الملف الشخصي.';

  @override
  String get blockedPeopleTitle => 'الأشخاص المحظورون';

  @override
  String get blockedPeopleBody =>
      'لا يمكنك أنت وهؤلاء الأشخاص تبادل الرسائل ولا بدء توصيل جديد معًا. إلغاء الحظر يعيد الأمرين.';

  @override
  String get blockedPeopleEmptyTitle => 'لم تحظر أحدًا';

  @override
  String get blockedPeopleEmptyBody => 'عندما تحظر شخصًا من محادثة، يظهر هنا.';

  @override
  String blockedPeopleSince(String date) {
    return 'محظور منذ $date';
  }

  @override
  String get profileDeleteAccount => 'حذف الحساب';

  @override
  String get deleteAccountTitle => 'حذف حسابك';

  @override
  String get deleteAccountSubtitle => 'لا يمكنك استعادته.';

  @override
  String deleteAccountBlockersTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count أمر يجب إنهاؤها أولًا',
      many: '$count أمرًا يجب إنهاؤها أولًا',
      few: '$count أمور يجب إنهاؤها أولًا',
      two: 'أمران يجب إنهاؤهما أولًا',
      one: 'أمر واحد يجب إنهاؤه أولًا',
      zero: 'لا يوجد ما يجب إنهاؤه',
    );
    return '$_temp0';
  }

  @override
  String get deleteAccountFinishAfter =>
      'أكّد الآن وسيُحذف حسابك تلقائيًا بعد ذلك.';

  @override
  String deleteAccountListPair(String first, String second) {
    return '$first و$second';
  }

  @override
  String deleteAccountListLast(String items, String last) {
    return '$items، و$last';
  }

  @override
  String get deleteAccountBlockerShortDeliveries => 'توصيل';

  @override
  String get deleteAccountBlockerShortDisputes => 'نزاع مفتوح';

  @override
  String get deleteAccountBlockerShortProblems => 'بلاغ قيد المراجعة';

  @override
  String get deleteAccountBlockerShortPayouts => 'تحويل أرباح في الطريق';

  @override
  String get deleteAccountBlockerShortRefunds => 'استرداد في الطريق';

  @override
  String get deleteAccountBlockerShortPayments =>
      'دفعة قيد التسوية أو الاعتراض';

  @override
  String get deleteAccountBlockerShortRequests => 'طلب إرسال مفتوح';

  @override
  String get deleteAccountBlockerShortJourneys => 'رحلة نشطة';

  @override
  String get deleteAccountBlockerShortPreservation =>
      'سجلات يجب الاحتفاظ بها حاليًا';

  @override
  String get deleteAccountBlockerShortOther => 'أمر لا يزال مفتوحًا';

  @override
  String get deleteAccountRightAwayTitle => 'فورًا';

  @override
  String get deleteAccountRightAwayBody =>
      'يختفي ملفك الشخصي، ولا يمكنك تسجيل الدخول مجددًا، ولا يمكن بدء أي شيء جديد. تُلغى الطرود التي لم يقبلها أحد، وتُسترد المدفوعة بالكامل. تُلغى الرحلات التي لا تتضمن توصيلًا. يجب إنهاء التوصيلات الجارية أولًا.';

  @override
  String get deleteAccountEraseTitle => 'نمحي';

  @override
  String get deleteAccountEraseBody =>
      'اسمك وبريدك الإلكتروني ورقم هاتفك وطرق تسجيل الدخول والإشعارات والتنبيهات وملفك العام.';

  @override
  String get deleteAccountKeepTitle => 'علينا الاحتفاظ بـ';

  @override
  String get deleteAccountKeepBody =>
      'دون بيانات التواصل الخاصة بك: التوصيلات السابقة والمدفوعات وتحويلات الأرباح وقرارات التحقق من الهوية والتقييمات والنزاعات ورسائل المحادثة. إذا سبق أن دفعت أو تلقيت أموالًا، يبقى اسمك مقفلًا مع سجلات الدفع هذه لمدة عشر سنوات.';

  @override
  String get deleteAccountBeingDeletedTitle => 'جارٍ حذف حسابك';

  @override
  String get deleteAccountHomeNoticeBody =>
      'ملفك الشخصي مخفي ولا يمكنك بدء أي شيء جديد. يُحذف حسابك تلقائيًا بعد انتهاء كل ما هو مفتوح.';

  @override
  String get deleteAccountViewDetails => 'عرض الحالة';

  @override
  String get deleteAccountRestrictedBody =>
      'جارٍ حذف حسابك، لذا لا يمكنك بدء أي شيء جديد.';

  @override
  String deleteAccountConfirmedNotice(String reference, String date) {
    return 'بدأ في $date.\nالمرجع: $reference';
  }

  @override
  String get deleteAccountFinishingSoon =>
      'انتهى كل شيء. سيُحذف حسابك خلال ساعة.';

  @override
  String get deleteAccountCopyReference => 'نسخ المرجع';

  @override
  String get deleteAccountReferenceCopied => 'تم نسخ المرجع';

  @override
  String get deleteAccountBlockerDeliveries => 'توصيل لم ينتهِ بعد';

  @override
  String get deleteAccountBlockerDeliveriesStep =>
      'أنهِه أو ألغِه من طرودي أو رحلاتي.';

  @override
  String get deleteAccountBlockerDisputes => 'نزاع لا يزال مفتوحًا';

  @override
  String get deleteAccountBlockerDisputesStep => 'بانتظار إغلاقه من فريقنا.';

  @override
  String get deleteAccountBlockerProblems => 'بلاغ يراجعه فريقنا';

  @override
  String get deleteAccountBlockerProblemsStep =>
      'بانتظار انتهاء فريقنا من مراجعته.';

  @override
  String get deleteAccountBlockerPayouts => 'تحويل أرباح لم يصلك بعد';

  @override
  String get deleteAccountBlockerPayoutsStep => 'بانتظار وصوله إلى حسابك.';

  @override
  String get deleteAccountBlockerRefunds => 'استرداد لم يصلك بعد';

  @override
  String get deleteAccountBlockerRefundsStep => 'بانتظار إتمامه.';

  @override
  String get deleteAccountBlockerPayments => 'دفعة قيد التسوية أو محل اعتراض';

  @override
  String get deleteAccountBlockerPaymentsStep =>
      'بانتظار تسويتها من مزود الدفع.';

  @override
  String get deleteAccountBlockerRequests => 'طلب إرسال طرد لا يزال مفتوحًا';

  @override
  String get deleteAccountBlockerRequestsStep => 'ألغِه من طرودي.';

  @override
  String get deleteAccountBlockerJourneys => 'رحلة منشورة أو جارية';

  @override
  String get deleteAccountBlockerJourneysStep => 'ألغِها أو أنهِها من رحلاتي.';

  @override
  String get deleteAccountBlockerPreservation =>
      'علينا الاحتفاظ بسجلاتك حاليًا';

  @override
  String get deleteAccountBlockerPreservationStep =>
      'تواصل مع الدعم إذا كانت لديك أسئلة.';

  @override
  String get deleteAccountBlockerOther => 'شيء لا يزال مفتوحًا في حسابك';

  @override
  String get deleteAccountBlockerOtherStep =>
      'تواصل مع الدعم إذا كنت بحاجة إلى مساعدة.';

  @override
  String get deleteAccountCheckAgain => 'التحقق من جديد';

  @override
  String get deleteAccountGoogleNote =>
      'لتأكيد الحذف، سجّل الدخول مجددًا بحساب Google الذي تستخدمه في وصلة.';

  @override
  String get deleteAccountAppleNote =>
      'تستخدم تسجيل الدخول عبر Apple. ستطلب Apple تأكيدك، ثم تتوقف Wassla عن استخدام معرّف Apple الخاص بك.';

  @override
  String get deleteAccountAppleElsewhereTitle => 'احذفه من جهاز iPhone';

  @override
  String get deleteAccountAppleElsewhereBody =>
      'يستخدم حسابك تسجيل الدخول عبر Apple، ولا يمكن تأكيد حذفه إلا عبر Apple. افتح Wassla على iPhone أو iPad لحذفه، أو راسل الدعم.';

  @override
  String get deleteAccountPasswordLabel => 'كلمة المرور';

  @override
  String get deleteAccountPasswordMissing => 'أدخل كلمة المرور.';

  @override
  String get deleteAccountPasswordIncorrect => 'كلمة المرور غير صحيحة.';

  @override
  String get deleteAccountAction => 'حذف حسابي';

  @override
  String get deleteAccountConfirmTitle => 'حذف حسابك؟';

  @override
  String get deleteAccountConfirmBody =>
      'لا يمكن التراجع عن ذلك. سيُسجَّل خروجك من كل أجهزتك.';

  @override
  String get deleteAccountConfirmOpenBody =>
      'لا يمكن التراجع عن ذلك. يُقيَّد وصولك الآن، وسيُحذف حسابك بعد انتهاء كل ما هو مفتوح.';

  @override
  String get deleteAccountConfirm => 'حذف';

  @override
  String get deleteAccountChanged =>
      'تغيّر شيء في حسابك. راجع القائمة من جديد.';

  @override
  String get deleteAccountAppleRefused =>
      'لم تؤكد Apple. لم يُحذف شيء. حاول مجددًا.';

  @override
  String get deleteAccountAppleUnavailable =>
      'تعذّر الوصول إلى Apple. لم يُحذف شيء. حاول مجددًا بعد بضع دقائق.';

  @override
  String get deleteAccountStaff =>
      'يُغلق حساب الفريق من قِبل المشرف العام، لا من التطبيق.';

  @override
  String get deleteAccountDone => 'حُذف حسابك.';

  @override
  String get payoutHistoryLoadMore => 'عرض المزيد من التحويلات';

  @override
  String get payoutSetupUnavailable => 'إعداد التحويلات غير متاح حاليًا.';

  @override
  String get payoutSetupTravelerRequired =>
      'فعّل دور المسافر في ملفك الشخصي لإعداد التحويلات.';

  @override
  String get payoutSetupEmailRequired =>
      'أكّد عنوان بريدك الإلكتروني لإعداد التحويلات.';

  @override
  String get payoutSetupVerifyEmail => 'تأكيد البريد الإلكتروني';

  @override
  String get payoutEurConnectOff => 'إعداد Stripe غير متاح حاليًا.';

  @override
  String get payoutEurNoCountries => 'إعداد Stripe غير متاح حاليًا في أي بلد.';

  @override
  String get payoutEurCountryMismatch => 'حسابك على Stripe مسجّل في بلد آخر.';

  @override
  String get payoutEurSetupInProgress =>
      'بدأ إعداد حسابك على Stripe. تابع على Stripe لإكماله.';

  @override
  String get payoutDzdChoiceOff =>
      'لا يمكن حاليًا اختيار الدينار الجزائري عملةً جديدة للدفع.';

  @override
  String get payoutDzdEvidenceUnavailable =>
      'رفع الشيك غير متاح حاليًا. يمكنك إدارة تفضيل العملات بشكل مستقل.';

  @override
  String get payoutPreferenceUnavailable => 'هذا الخيار غير متاح حاليًا.';

  @override
  String get payoutEurChooseBeforeSetup =>
      'لبدء إعداد Stripe، اختر أولًا تفضيلًا للتحويل يتضمن اليورو.';

  @override
  String get payoutDzdConsentAction => 'قبول الدينار للدفعات القادمة';

  @override
  String get payoutDzdConsentBody =>
      'يمكنك قبول الدينار للدفعات القادمة بشكل مستقل عن مراجعة الشيك.';

  @override
  String get payoutDzdConsentKeepEur =>
      'سيظل اختيارك لليورو ساريًا للدفعات القادمة.';

  @override
  String get payoutRevisionChanged =>
      'تغيّرت إعدادات التحويل. راجعها قبل إعادة المحاولة.';

  @override
  String get payoutDzdRevisionChanged =>
      'تغيّرت معلومات التحويل بالدينار المحفوظة. راجع هذا النموذج قبل إرساله مجددًا.';

  @override
  String get payoutDzdReviewApproved => 'تم اعتماد الشيك';

  @override
  String get payoutDestinationUnderReview => 'قيد المراجعة';

  @override
  String payoutDestinationQuestion(String account) {
    return 'تغيّر حساب استلام أرباحك. هل تريد تحويل هذه الدفعة إلى $account؟';
  }

  @override
  String payoutDestinationReview(String account) {
    return 'أكّدت اختيار الحساب $account. سيراجع فريقنا المالي هذا التغيير.';
  }

  @override
  String get payoutDetailSetupScope =>
      'تبقى أي وجهة محفوظة لهذا التحويل كما هي. تحقّق من حالته هنا بعد الإعداد.';

  @override
  String get paymentPayoutPreferenceRequired =>
      'يمكن بدء الدفع بعد أن يختار المسافر عملة التحويل.';

  @override
  String get paymentPayoutProfilesDisabled =>
      'توقّف الدفع لهذه التوصيلة مؤقتًا إلى أن يتاح إعداد التحويلات.';

  @override
  String get paymentCurrencyNotAccepted =>
      'عملات الدفع المتاحة لا تتوافق مع عملة التحويل التي اختارها المسافر.';

  @override
  String get paymentFundingRouteUnavailable =>
      'لا توجد حاليًا طريقة دفع متاحة لهذه التوصيلة.';

  @override
  String get guestShareUnavailable => 'مشاركة رابط الدفع غير متاحة حاليًا.';

  @override
  String get guestManagePaymentLink => 'إدارة رابط الدفع';

  @override
  String get guestPaymentUnavailable =>
      'لا تتوفر حاليًا طريقة دفع لهذا الرابط.';

  @override
  String get updateParcelTitle => 'حدّث طردك لهذه الرحلة';

  @override
  String updateParcelDeliveryTo(String city) {
    return 'التسليم في $city بدلًا من ذلك';
  }

  @override
  String updateParcelPickupTo(String city) {
    return 'التسليم للمسافر في $city بدلًا من ذلك';
  }

  @override
  String get updateParcelDates => 'تغيير تواريخ طردي';

  @override
  String get updateDatesTitle => 'تواريخ جديدة';

  @override
  String get updateDatesSubtitle => 'يبقى السعر كما هو.';

  @override
  String get updateDatesWindowLabel => 'يمكن للمسافر استلامه';

  @override
  String updateDatesFromValue(String when) {
    return 'من $when';
  }

  @override
  String updateDatesUntilValue(String when) {
    return 'حتى $when';
  }

  @override
  String get updateDatesFromEmpty => 'اختر تاريخ البدء';

  @override
  String get updateDatesUntilEmpty => 'اختر تاريخ الانتهاء';

  @override
  String get updateDatesArriveLabel => 'يجب أن يصل';

  @override
  String updateDatesByValue(String when) {
    return 'قبل $when';
  }

  @override
  String get updateDatesSave => 'حفظ التواريخ الجديدة';

  @override
  String get updateParcelToFit => 'تحديث طردي ليتوافق';

  @override
  String get updateParcelOffersNote => 'يُسحب أي عرض أرسلته لهذا الطرد.';

  @override
  String get updateParcelPriceStays =>
      'يبقى سعرك كما هو تمامًا. لا تكلفة إضافية.';

  @override
  String updateParcelHandOver(String pickupCity, String deliveryCity) {
    return 'تسلّم الطرد في $pickupCity، ويستلمه المستلم في $deliveryCity.';
  }

  @override
  String get updateParcelConfirm => 'تحديث الطرد';

  @override
  String get updateParcelDone => 'تم تحديث الطرد.';

  @override
  String get updateParcelNotAllowed => 'لم يعد من الممكن تغيير هذا الطرد.';

  @override
  String get updateParcelStale =>
      'هذه التغييرات لم تعد ممكنة. حدّث القائمة وحاول مرة أخرى.';

  @override
  String journeyLocalTime(String city) {
    return 'الوقت المحلي في $city';
  }

  @override
  String get routeLeavesAfterArriving => 'المغادرة بعد الوصول';

  @override
  String get routeTransferOnArrival => 'عند الوصول';

  @override
  String get routeJourneyTime => 'مدة الرحلة';

  @override
  String get routeRecalculateAction => 'أعد الحساب من وقت الوصول';

  @override
  String routeRecalculateDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم تحديث توقيت $count مرحلة',
      many: 'تم تحديث توقيت $count مرحلة',
      few: 'تم تحديث توقيت $count مراحل',
      two: 'تم تحديث توقيت مرحلتين',
      one: 'تم تحديث توقيت مرحلة واحدة',
      zero: 'لم يتغيّر أي توقيت',
    );
    return '$_temp0';
  }

  @override
  String get routeContinueTrip => 'تابع الرحلة';

  @override
  String routeTimeHere(String duration) {
    return 'المدة هنا: $duration';
  }

  @override
  String get routeOther => 'أخرى';

  @override
  String get routeHoursLabel => 'الساعات';

  @override
  String get routeMinutesLabel => 'الدقائق';

  @override
  String get tripDetailsTitle => 'تفاصيل الرحلة';

  @override
  String itineraryDepartureAt(String time) {
    return 'المغادرة في $time';
  }

  @override
  String itineraryArrivalAt(String time) {
    return 'الوصول في $time';
  }

  @override
  String itineraryFinalArrivalAt(String time) {
    return 'الوصول النهائي في $time';
  }

  @override
  String itineraryTransferTime(String duration) {
    return 'مدة التوقف: $duration';
  }

  @override
  String get itineraryLocalTimes => 'الأوقات بالتوقيت المحلي لكل مدينة';

  @override
  String get itineraryStartsEarlier => 'تبدأ الرحلة قبل ذلك';

  @override
  String get itineraryContinuesAfter => 'تستمر الرحلة بعد ذلك';

  @override
  String get itineraryParcelPickup => 'يستلم المسافر طردك هنا';

  @override
  String get itineraryParcelDropoff => 'يسلّم المسافر طردك هنا';

  @override
  String get tripYourParcel => 'طردك';

  @override
  String get postingPaymentTitle => 'الدفع مطلوب';

  @override
  String get postingPaymentFullPriceNote =>
      'هذا هو السعر الكامل يُدفع الآن. يُرد إليك كاملاً إذا لم يأخذ أحد طردك أو إذا ألغيت قبل قبول مسافر.';

  @override
  String get postingPaymentNoneTitle => 'لا شيء للدفع';

  @override
  String get postingPaymentNoneBody => 'لا يوجد دفع مطلوب لهذا الطلب.';

  @override
  String postingPaymentPayAction(String amount) {
    return 'ادفع $amount للنشر';
  }

  @override
  String get postingPaymentPayActionGeneric => 'ادفع للنشر';

  @override
  String get requestFixedPriceCaption =>
      'هذا هو السعر الثابت الذي دفعته عند النشر.';

  @override
  String get requestDeadlinePassedTitle => 'لم ينقله أحد في الموعد';

  @override
  String requestDeadlineAutoRefund(String date) {
    return 'إن لم تفعل شيئًا نعيد لك المبلغ في $date.';
  }

  @override
  String get requestExtendDeadlineAction => 'واصل البحث';

  @override
  String get requestFullRefundAction => 'احصل على استرداد كامل';

  @override
  String get requestRefundConfirmTitle => 'هل تريد استرداد المبلغ كاملاً؟';

  @override
  String requestRefundConfirmBody(String amount) {
    return 'ستسترد $amount بما في ذلك أي تعزيز مدفوع. تُردّ مدفوعات البطاقة تلقائيًا وتتولى وصلة ردّ المدفوعات بالدينار.';
  }

  @override
  String get payResultPaymentCoversTotal =>
      'دفعت سعر التوصيل كاملًا. يمكنك دفع قيمة تعزيز اختياري بشكل منفصل.';

  @override
  String get payResultPaymentNext => 'ابحث عن مسافر في طريقك واطلب منه حمله.';

  @override
  String get offerPaymentCurrencyTitle =>
      'لا يمكنك استلام مستحقاتك بهذه العملة بعد';

  @override
  String get offerPaymentCurrencyTraveler =>
      'دُفع ثمن هذا الطرد بعملة لا يمكنك استلام مستحقاتك بها بعد. يمكنك حمله عندما تتمكن من استلام مستحقاتك بتلك العملة: أضفها في طرق استلام الأموال.';

  @override
  String get offerPaymentCurrencySender =>
      'لا يمكن دفع مستحقات هذا المسافر بالعملة التي دفعت بها. اختر مسافرًا آخر.';

  @override
  String offerTravelerHeading(String name) {
    return 'يطلب منك $name حمل هذا الطرد';
  }

  @override
  String discoveryAskToCarry(String name) {
    return 'اطلب من $name حمله';
  }

  @override
  String get situationPaymentNeeded => 'الدفع مطلوب';

  @override
  String get situationRecipientNeeded => 'أضِف من سيستلم الطرد';

  @override
  String get situationWaitingSenderPayment => 'بانتظار دفع المرسل';

  @override
  String get situationWaitingRecipient => 'في انتظار بيانات المستلِم';

  @override
  String get situationReadyForPickup => 'جاهز للتسليم إلى المسافر';

  @override
  String situationMeetTraveler(String name) {
    return 'قابِل $name وسلِّمه طردك';
  }

  @override
  String get situationToCollect => 'جاهز للاستلام';

  @override
  String situationCollectFrom(String name) {
    return 'استلِم طرد $name';
  }

  @override
  String get situationOnTheWay => 'تم استلامه وهو في الطريق';

  @override
  String get situationHandToRecipient => 'دع المستلم يتفقد الطرد، ثم اكتب رمزه';

  @override
  String get situationInYourCare => 'في عهدتك';

  @override
  String get situationCompleted => 'مكتمل';

  @override
  String get situationDelivered => 'تم التسليم';

  @override
  String get situationDeliveredPayoutPending =>
      'تم التسليم · يُدفع بعد فترة الحماية';

  @override
  String get situationProblemReported => 'مشكلة قيد المراجعة';

  @override
  String get situationClosed => 'مغلق';

  @override
  String get nextActionPay => 'دفع المبلغ المتبقي';

  @override
  String get nextActionAddRecipient => 'أضِف المستلِم';

  @override
  String get nextActionShowPickupCode => 'رمز الاستلام';

  @override
  String get nextActionConfirmCollection => 'أكِّد الاستلام';

  @override
  String get nextActionShowDeliveryCode => 'رمز التسليم';

  @override
  String get nextActionConfirmDelivery => 'أكِّد التسليم';

  @override
  String get nextActionViewIssue => 'عرض المشكلة';

  @override
  String get nextActionRate => 'اترك تقييمًا';

  @override
  String get parcelFallbackName => 'طرد';

  @override
  String get perspectiveSending => 'أنا المُرسل';

  @override
  String get perspectiveCarrying => 'أنا المسافر';

  @override
  String get profileButtonLabel => 'الملف الشخصي';

  @override
  String get homeNeedsAttention => 'مطلوب منك';

  @override
  String homeViewAllAttention(int count) {
    return 'عرض الكل ($count)';
  }

  @override
  String get homeSendParcelHint => 'اعثر على شخص يحمله';

  @override
  String get homeTravelAction => 'أنا مسافر';

  @override
  String get homeTravelHint => 'اكسب من رحلتك القادمة';

  @override
  String get homePayToPublish => 'ادفع للنشر';

  @override
  String get homeDeadlinePassedSituation => 'تجاوز طردك الموعد النهائي';

  @override
  String get homeDeadlinePassedAction => 'مدّ الموعد أو استرداد المبلغ';

  @override
  String homeCounterparty(String name) {
    return 'مع $name';
  }

  @override
  String homeTripParcelsToCollect(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد للاستلام',
      many: '$count طردًا للاستلام',
      few: '$count طرود للاستلام',
      two: 'طردان للاستلام',
      one: 'طرد واحد للاستلام',
      zero: 'لا طرود للاستلام',
    );
    return '$_temp0';
  }

  @override
  String get navParcels => 'طرودي';

  @override
  String get navTrips => 'رحلاتي';

  @override
  String get guestParcelsTitle => 'تظهر طرودك هنا';

  @override
  String get guestParcelsBody => 'سجّل الدخول لمتابعة الطرود التي ترسلها.';

  @override
  String get guestTripsTitle => 'تظهر رحلاتك هنا';

  @override
  String get guestTripsBody =>
      'سجّل الدخول لنشر الرحلات ومتابعة الطرود التي تحملها.';

  @override
  String get parcelsEmptyTitle => 'أرسل طردك الأول';

  @override
  String get parcelsEmptyBody => 'انشر طردًا واعثر على مسافر يسلك هذا الطريق.';

  @override
  String get parcelsHistoryEmptyBody =>
      'تبقى هنا الطرود المكتملة والملغاة والمنتهية.';

  @override
  String get listHistoryEmptyTitle => 'لا يوجد سجل بعد';

  @override
  String get tripsEmptyTitle => 'انشر رحلتك القادمة';

  @override
  String get tripsEmptyBody => 'أخبرنا إلى أين تذهب وما يمكنك حمله.';

  @override
  String get tripsHistoryEmptyBody => 'تبقى الرحلات المنتهية هنا.';

  @override
  String get parcelStatusDeadlinePassed => 'انتهت المهلة';

  @override
  String parcelStatusWaitingForAnswer(String name) {
    return 'بانتظار رد $name';
  }

  @override
  String get parcelActionExtendOrRefund => 'مدّد المهلة أو استرد المبلغ';

  @override
  String parcelCardTraveler(String name) {
    return 'المسافر: $name';
  }

  @override
  String tripCardBooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد محجوز',
      many: '$count طردًا محجوزًا',
      few: '$count طرود محجوزة',
      two: 'طردان محجوزان',
      one: 'طرد واحد محجوز',
      zero: 'لا طرود محجوزة',
    );
    return '$_temp0';
  }

  @override
  String tripCardInCare(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد في عهدتك',
      many: '$count طردًا في عهدتك',
      few: '$count طرود في عهدتك',
      two: 'طردان في عهدتك',
      one: 'طرد واحد في عهدتك',
      zero: 'لا طرود في عهدتك',
    );
    return '$_temp0';
  }

  @override
  String tripCardAsksWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طلبًا في الانتظار',
      few: '$count طلبات في الانتظار',
      two: 'طلبان في الانتظار',
      one: 'طلب واحد في الانتظار',
    );
    return '$_temp0';
  }

  @override
  String get tripNeedsIdentityCheck => 'يلزم التحقق من الهوية';

  @override
  String get tripNeedsFlightTicket => 'يلزم تذكرة الطيران';

  @override
  String get tripNeedsFerryTicket => 'يلزم تذكرة العبّارة';

  @override
  String get tripsUnlinkedParcelsTitle => 'طرود تحملها دون رحلة';

  @override
  String get tripTabOffers => 'الطلبات';

  @override
  String get tripTabDetails => 'تفاصيل الرحلة';

  @override
  String get tripYouWillEarn => 'ستربح';

  @override
  String tripParcelsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد',
      many: '$count طردًا',
      few: '$count طرود',
      two: 'طردان',
      one: 'طرد واحد',
      zero: 'لا توجد طرود بعد',
    );
    return '$_temp0';
  }

  @override
  String tripCollectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مستلَم',
      many: '$count مستلَمًا',
      few: '$count مستلَمة',
      two: '2 مستلَمان',
      one: '1 مستلَم',
      zero: '0 مستلَم',
    );
    return '$_temp0';
  }

  @override
  String tripDeliveredCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مسلَّم',
      many: '$count مسلَّمًا',
      few: '$count مسلَّمة',
      two: '2 مسلَّمان',
      one: '1 مسلَّم',
      zero: '0 مسلَّم',
    );
    return '$_temp0';
  }

  @override
  String get tripTellSendersTitle => 'أخبر المرسلين بمكانك';

  @override
  String tripLastUpdate(String step, String when) {
    return 'آخر تحديث: $step، $when';
  }

  @override
  String get tripChangeTimesTitle => 'تغيير مواعيدي';

  @override
  String get tripChangeTimesSubtitle => 'نخبر المرسلين المعنيين';

  @override
  String get tripPauseRowSubtitle => 'تستمر طرودك المدفوعة';

  @override
  String get tripGroupAwaitingConfirmation => 'بانتظار التأكيد';

  @override
  String get tripGroupDelivered => 'المسلّمة';

  @override
  String tripGroupHeader(String label, int count) {
    return '$label · $count';
  }

  @override
  String get tripDeliveriesStopEmpty => 'لا توجد تسليمات في هذه المحطة.';

  @override
  String get tripStopAll => 'الكل';

  @override
  String tripDeliveryFrom(String name) {
    return 'من $name';
  }

  @override
  String get tripOffersCompatibleTitle => 'طرود يمكنك حملها';

  @override
  String tripProgressInCare(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد في عهدتك',
      many: '$count طردًا في عهدتك',
      few: '$count طرود في عهدتك',
      two: 'طردان في عهدتك',
      one: 'طرد واحد في عهدتك',
      zero: 'لا طرود في عهدتك',
    );
    return '$_temp0';
  }

  @override
  String get journeyStatusPaused => 'متوقفة مؤقتًا';

  @override
  String parcelContextSender(String name) {
    return 'المُرسِل: $name';
  }

  @override
  String get dealViewTrip => 'عرض الرحلة';

  @override
  String dealDeliveryConfirmationOpensAt(String time) {
    return 'يُفتح تأكيد التسليم في $time';
  }

  @override
  String get dealAwaitingTravelerUpdate => 'بانتظار تحديث من مسافرك';

  @override
  String get dealExplainPay => 'ادفع المبلغ المتبقي لتأكيد هذا التوصيل.';

  @override
  String get dealExplainMeetTraveler =>
      'اعرض رمز الاستلام فقط عند تسليم الطرد.';

  @override
  String get dealExplainInTransit => 'الطرد مع المسافر.';

  @override
  String get dealExplainLocked =>
      'تم تأكيد الاستلام. يُفتح رمز التسليم بعد 30 دقيقة من الاستلام.';

  @override
  String get dealExplainCarrying => 'احتفظ بالطرد معك حتى يُقبل رمز المستلم.';

  @override
  String get dealExplainCompleted => 'اكتمل هذا التسليم.';

  @override
  String get dealExplainClosed => 'تم إغلاق هذا التسليم.';

  @override
  String get dealExplainOpenProblem =>
      'تم الإبلاغ عن مشكلة في هذا التسليم. تابعها أدناه.';

  @override
  String get dealHavingProblem => 'هل لديك مشكلة؟';

  @override
  String get recipientSectionTitle => 'المستلِم';

  @override
  String requestBookedWith(String name) {
    return 'تم الحجز مع $name';
  }

  @override
  String get requestOpenExplain => 'تم نشر طردك.';

  @override
  String get requestBookedExplain =>
      'دفعتك محمية. تابع التسليم للاطلاع على الاستلام والطريق والتسليم.';

  @override
  String get requestOpenTitle => 'نبحث عن مسافر';

  @override
  String get offerSenderTitle => 'طلبك';

  @override
  String offerWaitingForAnswer(String name) {
    return 'بانتظار رد $name';
  }

  @override
  String get offerYouEarn => 'ستحصل على';

  @override
  String get offerYouPaid => 'لقد دفعت';

  @override
  String get offerAcceptedTitle => 'تم الحجز.';

  @override
  String get offerIdentityTitle => 'أكمل التحقق من هويتك';

  @override
  String get offerIdentityTraveler =>
      'لم يعد التحقق من هويتك صالحًا، لذا لا يمكن قبول هذا الطلب. أكمله للمتابعة.';

  @override
  String get offerHistoryTitle => 'السجل';

  @override
  String get offerHistoryRequestSent => 'تم إرسال الطلب';

  @override
  String get publishedTitle => 'تم نشر طردك';

  @override
  String get publishedBody => 'أصبح الآن ظاهرًا للمسافرين على هذا المسار.';

  @override
  String get publishedViewParcelAction => 'عرض طردي';

  @override
  String get paymentSummaryAlreadyPaid => 'مدفوع بالفعل';

  @override
  String get paymentExpiredTitle => 'انتهت صلاحية هذا الدفع';

  @override
  String get paymentExpiredBody =>
      'لم يعد هذا الدفع متاحًا. لم يتم خصم أي مبلغ.';

  @override
  String get paymentRefundPendingBody =>
      'تتم معالجة استرداد مبلغك. سيعود إلى وسيلة الدفع الأصلية.';

  @override
  String get paymentRefundedBody => 'تم استرداد هذا المبلغ.';

  @override
  String get situationWaitingSenderRecipient =>
      'بانتظار أن يضيف المُرسِل المستلِم';

  @override
  String pickupSenderInstruction(String name) {
    return 'فقط عندما يكون الطرد في يد $name.';
  }

  @override
  String pickupTravelerInstruction(String name) {
    return 'الرمز على هاتف $name. اكتبه هنا.';
  }

  @override
  String get pickupCollectedTitle => 'تم استلام الطرد';

  @override
  String get pickupCollectedTravelerBody => 'هذا الطرد الآن في عهدتك.';

  @override
  String pickupCollectedDeliveryFrom(String time) {
    return 'يمكنك تأكيد التسليم بدءًا من $time';
  }

  @override
  String get pickupCollectedSenderBody =>
      'سيصل رمز التسليم إلى المستلِم عبر البريد الإلكتروني.';

  @override
  String get handoverBackToTripAction => 'العودة إلى رحلتي';

  @override
  String get handoverViewDeliveryAction => 'عرض التسليم';

  @override
  String get deliveryConfirmedBody => 'الطرد الآن مع مستلِمه.';

  @override
  String deliveryPayoutAfterProtection(String when) {
    return 'لك في $when بعد 48 ساعة من الحماية، إن لم يُبلَّغ عن مشكلة.';
  }

  @override
  String get deliveryPayoutAfterProtectionPending =>
      'لك بعد 48 ساعة من الحماية، إن لم يُبلَّغ عن مشكلة.';

  @override
  String get chatMenuTitle => 'خيارات المحادثة';

  @override
  String get chatViewDelivery => 'عرض التوصيل';

  @override
  String get chatViewOffer => 'عرض العرض';

  @override
  String get chatViewProfile => 'عرض الملف الشخصي';

  @override
  String get chatReportPersonTitle => 'الإبلاغ عن هذا الشخص';

  @override
  String get chatGetHelp => 'الحصول على مساعدة بشأن هذا التوصيل';

  @override
  String get chatNoPublicProfile => 'لم ينشر هذا الشخص ملفًا عامًا.';

  @override
  String get chatReportUnavailable =>
      'لا توجد رسالة من هذا الشخص يمكن الإبلاغ عنها بعد.';

  @override
  String get notificationActionNeeded => 'إجراء مطلوب';

  @override
  String get profileNoReviewsYet => 'لا توجد تقييمات بعد';

  @override
  String get profileRatingsAndReviews => 'تقييماتي';

  @override
  String get profileEarnings => 'أرباحي';

  @override
  String get profilePublicAndRoutes => 'ما يراه الآخرون';

  @override
  String get identityNotVerified => 'الهوية غير موثّقة';

  @override
  String usualRoutePair(String origin, String destination) {
    return '$origin ↔ $destination';
  }

  @override
  String get publicHiddenEffect =>
      'عند إيقاف ملفك العام، لا يظهر لك أحد في الاكتشاف ولا يمكن للآخرين فتح ملفك العام أو متابعة مساراتك. لا تتأثر عمليات التسليم التي تشارك فيها.';

  @override
  String get earningsTitle => 'أموالك';

  @override
  String get earningsExpected => 'عن الطرود التي معك الآن';

  @override
  String get earningsExpectedNote => 'لم تكسبها بعد';

  @override
  String get ratingScreenTitle => 'تقييم';

  @override
  String get ratingReviewSubmitted => 'تم إرسال التقييم';

  @override
  String get ratingSubmittedBlindBody =>
      'شكرًا لك. يظهر تقييمك عندما يكتب الطرف الآخر تقييمه أيضًا أو عند انتهاء فترة التقييم.';

  @override
  String findTravelersAskSent(String name, String deadline) {
    return 'أُرسل الطلب · بانتظار رد $name قبل $deadline';
  }

  @override
  String findTravelersAskSentNoDeadline(String name) {
    return 'أُرسل الطلب · بانتظار رد $name';
  }

  @override
  String get tripPublishChecklistTitle => 'أكمل رحلتك';

  @override
  String get tripPublishChecklistBody =>
      'تم حفظ رحلتك. أكمل هذه الخطوات ثم انشرها.';

  @override
  String get tripAutoPublishTitle => 'النشر التلقائي';

  @override
  String get tripAutoPublishOn =>
      'تظهر رحلتك للمُرسِلين فور الموافقة على كل شيء، وسنُعلمك بذلك.';

  @override
  String get tripAutoPublishOff => 'تنشرها بنفسك بعد الموافقة على كل شيء.';

  @override
  String get tripAutoPublishChecklistBody =>
      'تم حفظ رحلتك. ستُنشر تلقائيًا بعد الموافقة على هذه الخطوات.';

  @override
  String get tripPublishTripDetails => 'تفاصيل الرحلة';

  @override
  String get tripPublishDone => 'تم';

  @override
  String get tripPublishIdentityCheck => 'التحقق من الهوية';

  @override
  String get tripPublishTicketAction => 'فتح التذكرة';

  @override
  String get tripPublishedTitle => 'تم نشر رحلتك';

  @override
  String get tripPublishedBody =>
      'يمكن للمُرسِلين على هذا المسار العثور عليك الآن وطلب حمل طرودهم.';

  @override
  String get tripPublishedManage => 'إدارة رحلتي';

  @override
  String get deliveryHelpLost => 'فُقد الطرد';

  @override
  String get deliveryHelpLate => 'تأخر الطرد';

  @override
  String get deliveryHelpDisputeSubtitle => 'يُوقف المال مؤقتًا أثناء المراجعة';

  @override
  String get deliveryHelpCancelSubtitle => 'اطّلع أولًا على ما ستسترده';

  @override
  String deliveryHelpReportPersonNamed(String name) {
    return 'الإبلاغ عن $name';
  }

  @override
  String get deliveryHelpReportPersonSubtitle => 'من أجل سلامتك';

  @override
  String get deliveryHelpNothing =>
      'لا يوجد ما يمكن الإبلاغ عنه في هذا التسليم حاليًا.';

  @override
  String get problemReportedTitle => 'تم الإبلاغ عن المشكلة';

  @override
  String get problemReportedBody => 'تم استلام بلاغك.';

  @override
  String get problemStatusLabel => 'الحالة';

  @override
  String get problemConfirmationNote =>
      'يمكنك متابعة هذا البلاغ من صفحة التسليم.';

  @override
  String get problemBackToDelivery => 'العودة إلى التسليم';

  @override
  String get disputeCaseReference => 'مرجع الملف';

  @override
  String get disputeViewDelivery => 'عرض التسليم';

  @override
  String get disputeWhatHappensNext => 'ما الخطوة التالية';

  @override
  String get disputeNextOpen =>
      'استلمت Wassla هذا النزاع، ولم تتم مراجعته بعد.';

  @override
  String get disputeNextAwaitingEvidence =>
      'تحتاج Wassla إلى مزيد من المعلومات. أضف ملاحظة أو صورة أدناه.';

  @override
  String get disputeNextUnderReview =>
      'تراجع Wassla المعلومات المقدّمة من الطرفين.';

  @override
  String get disputeNextResolved =>
      'اتخذت Wassla قرارًا. اطّلع على القرار والمبالغ أدناه.';

  @override
  String get disputeNextClosed => 'تم إغلاق هذا النزاع.';

  @override
  String get disputeNextUnknown => 'لا يوجد تحديث جديد بعد.';

  @override
  String get disputeRequiredActions => 'الإجراءات المطلوبة';

  @override
  String get disputeActionAddEvidence =>
      'أضف أدناه المعلومات التي طلبتها Wassla.';

  @override
  String get disputeNoActionNeeded => 'لا يلزمك اتخاذ أي إجراء حاليًا.';

  @override
  String get disputeDecidedTitle => 'صدر القرار';

  @override
  String get disputeDecisionNotReceipt =>
      'هذا قرار Wassla، ولا يؤكد أن المبلغ وصل إليك بالفعل؛ تحقّق من حالة العملية لدى وسيلة الدفع.';

  @override
  String get disputeNotAllowedReportHint =>
      'يمكنك رغم ذلك الإبلاغ عن مشكلة لدى Wassla أو التواصل مع الدعم.';

  @override
  String get disputeExistingBody => 'لديك بالفعل نزاع على هذا التسليم.';

  @override
  String get parcelProducts => 'المنتجات';

  @override
  String get parcelQuantity => 'الكمية';

  @override
  String get parcelLineWeight => 'الوزن الإجمالي';

  @override
  String get parcelLineValue => 'القيمة الإجمالية';

  @override
  String get parcelLineTotalsHelp =>
      'الوزن والقيمة يشملان جميع الوحدات في هذا السطر.';

  @override
  String get parcelProductDescription => 'وصف المنتج (اختياري)';

  @override
  String get parcelProductDescriptionHint => 'مثال: قميص قطني أزرق';

  @override
  String get parcelChooseCategory => 'اختر فئة';

  @override
  String get parcelChooseSubcategory => 'اختر النوع';

  @override
  String get parcelAddProduct => 'أضف غرضًا آخر';

  @override
  String get parcelRemoveProduct => 'إزالة المنتج';

  @override
  String get parcelChangeProduct => 'تغيير المنتج';

  @override
  String get parcelCategoryUnavailable =>
      'لم تعد هذه الفئة متاحة. اختر فئة أخرى.';

  @override
  String get parcelMedicineWarning =>
      'الأدوية: تحقّق من العبوة الأصلية والوصفة الطبية وقيود بلد الوجهة.';

  @override
  String get parcelPerfumesWarning =>
      'العطور سوائل قابلة للاشتعال. تحقّق من قيود الناقل.';

  @override
  String get parcelApprovalNotice =>
      'تراجع Wassla هذا الطرد بعد الدفع وقبل نشره. إذا رُفض الطلب، تُسترد الأموال كاملة.';

  @override
  String get parcelApprovalPostPaymentBody =>
      'تراجع Wassla هذا الطرد قبل نشره. إذا رُفض الطلب، تُسترد الأموال كاملة.';

  @override
  String get parcelAwaitingApproval => 'بانتظار الموافقة';

  @override
  String get parcelRejected => 'مرفوض';

  @override
  String get parcelRejectedTitle => 'تم رفض هذا الطرد';

  @override
  String get parcelRejectedBody =>
      'لم تتمكن Wassla من الموافقة عليه، لذا لم يُنشر ولا يمكن للمسافرين رؤيته.';

  @override
  String get parcelRefundPending => 'الاسترداد في الطريق';

  @override
  String get parcelRefunded => 'تم الاسترداد';

  @override
  String get parcelQuantityRange => 'أدخل عددًا صحيحًا من 1 إلى 999';

  @override
  String get parcelLineValueRange => 'أدخل مبلغًا حتى 1,000,000 €';

  @override
  String get parcelTotalWeightExceeded =>
      'لا يجوز أن يتجاوز الوزن الإجمالي لجميع المنتجات 100 كغ.';

  @override
  String get parcelTotalValueExceeded =>
      'لا يجوز أن تتجاوز القيمة الإجمالية لجميع المنتجات 1,000,000 €.';

  @override
  String get parcelEnvelopeOnce =>
      'لا يمكن الإعلان عن أكثر من مغلف واحد لكل طرد.';

  @override
  String parcelEnvelopeWeight(String weight) {
    return 'وزن المغلف: $weight';
  }

  @override
  String get parcelProofRequired => 'ارفع الإثبات المطلوب لهذا المنتج.';

  @override
  String get parcelOptionalType => 'اختياري: اختر النوع';

  @override
  String get parcelProofPrivacy => 'مرئي لمراجعي Wassla فقط';

  @override
  String get parcelProofFormatRule => 'JPEG أو PNG أو PDF، حتى 10 ميغابايت.';

  @override
  String get parcelProofChooseFile => 'اختر ملفًا';

  @override
  String get parcelProofReplace => 'استبدال';

  @override
  String get parcelProofTakePhoto => 'التقاط صورة';

  @override
  String get parcelProofUploading => 'جارٍ رفع الإثبات…';

  @override
  String get parcelProofReady => 'تمت إضافة الإثبات';

  @override
  String get parcelProofUploadFailed => 'لم يتم رفع الإثبات. أعد المحاولة.';

  @override
  String get parcelProofTooLarge =>
      'حجم هذا الملف يتجاوز 10 ميغابايت. اختر ملفًا أصغر.';

  @override
  String get parcelProofTypeNotAllowed =>
      'اختر صورة JPEG أو PNG أو ملف PDF عاديًا، ثم أعد رفعه.';

  @override
  String get parcelProofOneFile => 'أرسل ملفًا واحدًا في كل مرة.';

  @override
  String get parcelProofPickFailed => 'تعذّر فتح هذا العنصر. أعد المحاولة.';

  @override
  String get splashTagline => 'هناك من يسافر إلى هناك.';

  @override
  String get benefitsExampleParcel => 'قميصان';

  @override
  String get benefitsExampleFrom => 'جيجل';

  @override
  String get benefitsExampleTo => 'باريس';

  @override
  String benefitsExampleEarn(String amount) {
    return 'اكسب $amount';
  }

  @override
  String get actionSkip => 'تخطي';

  @override
  String get parcelRailPosted => 'نُشر';

  @override
  String get parcelRailTravelerFound => 'وُجد مسافر';

  @override
  String get parcelRailSearching => 'جارٍ البحث';

  @override
  String get parcelRailOnTheWay => 'في الطريق';

  @override
  String get parcelRailDelivered => 'سُلّم';

  @override
  String get parcelNoTravelerYet => 'لا يوجد مسافر بعد';

  @override
  String get parcelActionFollow => 'تتبّع';

  @override
  String get homeQuestion => 'إلى أين يذهب طردك؟';

  @override
  String get homeHowPostTitle => 'انشر وادفع';

  @override
  String get homeHowPostBody => 'نحتفظ بمالك ولا نرسله إلى المسافر.';

  @override
  String get homeHowCarryTitle => 'مسافر موثّق ينقل طردك';

  @override
  String get homeHowCarryBody => 'تتابع كل مرحلة من الرحلة.';

  @override
  String get homeHowCodeTitle => 'رمز يؤكد التسليم';

  @override
  String get homeHowCodeBody =>
      'يتفقد المستلم الطرد ويعطي الرمز. عندها يسلّمه المسافر ويُدفع له بعد 48 ساعة.';

  @override
  String get homeParcelOnItsWay => 'طردك في الطريق';

  @override
  String homeParcelNamedOnItsWay(String name) {
    return '$name، في الطريق';
  }

  @override
  String homeTripLeaves(String name, String time) {
    return 'انطلاق $name على الساعة $time';
  }

  @override
  String homeTripLeavesOn(String name, String day, String time) {
    return 'انطلاق $name يوم $day على الساعة $time';
  }

  @override
  String homeTripArrives(String mode, String name, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'هبوط $name نحو $time',
      'other': 'وصول $name نحو $time',
    });
    return '$_temp0';
  }

  @override
  String homeTripArrivesOn(String mode, String name, String day, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'هبوط $name يوم $day نحو $time',
      'other': 'وصول $name يوم $day نحو $time',
    });
    return '$_temp0';
  }

  @override
  String homeTripDue(String time) {
    return 'كان الوصول مقررًا على الساعة $time';
  }

  @override
  String homeTripThere(String name, String city) {
    return '$name في $city';
  }

  @override
  String homeYouTravel(String mode, String city) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'أنت في الطريق إلى $city',
      'other': 'أنت في الطريق إلى $city',
    });
    return '$_temp0';
  }

  @override
  String homeYourTrip(String city) {
    return 'رحلتك إلى $city';
  }

  @override
  String homeYouAreIn(String city) {
    return 'أنت في $city';
  }

  @override
  String homeYouLeave(String time) {
    return 'الانطلاق اليوم على الساعة $time';
  }

  @override
  String homeYouLeaveOn(String day, String time) {
    return 'الانطلاق يوم $day على الساعة $time';
  }

  @override
  String homeYouArrive(String mode, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'الهبوط نحو $time',
      'other': 'الوصول نحو $time',
    });
    return '$_temp0';
  }

  @override
  String homeYouArriveOn(String mode, String day, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'الهبوط يوم $day نحو $time',
      'other': 'الوصول يوم $day نحو $time',
    });
    return '$_temp0';
  }

  @override
  String get homeWhatsNext => 'الخطوة التالية';

  @override
  String get homePressWhenLanded => 'اضغط عند الهبوط';

  @override
  String get homePressWhenArrived => 'اضغط عند الوصول';

  @override
  String get homePressWhenBoarded => 'اضغط عند الصعود';

  @override
  String get homePressWhenLeft => 'اضغط عند الانطلاق';

  @override
  String get homePressWhenAtPort => 'اضغط عند وصولك إلى الميناء';

  @override
  String homeWeTellSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'سنخبر $count مُرسلًا',
      few: 'سنخبر $count مُرسلين',
      two: 'سنخبر المُرسلَين',
      one: 'سنخبر المُرسل',
    );
    return '$_temp0';
  }

  @override
  String homeParcelsToGive(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طردًا للتسليم',
      few: '$count طرود للتسليم',
      two: 'طردان للتسليم',
      one: 'طرد واحد للتسليم',
    );
    return '$_temp0';
  }

  @override
  String homeParcelsToGiveIn(String city) {
    return 'في $city';
  }

  @override
  String get homeIveLanded => 'هبطتُ';

  @override
  String get homeIveArrived => 'وصلتُ';

  @override
  String get homeImOnBoard => 'أنا على متن الطائرة';

  @override
  String get homeIveLeft => 'انطلقتُ';

  @override
  String get homeImAtPort => 'أنا في الميناء';

  @override
  String get authSignUpTitle => 'إنشاء حساب';

  @override
  String authVerifySent(String email) {
    return 'أرسلنا رمزًا من ستة أرقام إلى $email.';
  }

  @override
  String get notificationsEarlier => 'سابقًا';

  @override
  String get notificationSeeAndReply => 'اطّلع وأجب';

  @override
  String get notificationSeeIt => 'عرض';

  @override
  String notificationYouEarn(String amount) {
    return 'تكسب $amount';
  }

  @override
  String notificationToday(String time) {
    return 'اليوم، $time';
  }

  @override
  String personAsk(Object name) {
    return 'اطلب من $name';
  }

  @override
  String personSeeAllReviews(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'عرض $count تقييم',
      many: 'عرض $count تقييمًا',
      few: 'عرض $count تقييمات',
      two: 'عرض التقييمين',
      one: 'عرض التقييم',
    );
    return '$_temp0';
  }

  @override
  String get publicTitleOn => 'يمكن للناس إيجادك';

  @override
  String get publicTitleOff => 'لا يمكن للناس إيجادك';

  @override
  String get publicShownBody =>
      'يرى الآخرون اسمك الأول وصورتك وتقييماتك وتوصيلاتك، وهل هويتك موثّقة، وشهر انضمامك، وهذه الرحلات.';

  @override
  String get publicNeverBody => 'لقبك وبيانات الاتصال ومكانك الدقيق.';

  @override
  String get publicPreviewAction => 'عرض ما يراه الآخرون';

  @override
  String alertsWatchingTitle(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'نراقب $count مسار لك',
      many: 'نراقب $count مسارًا لك',
      few: 'نراقب $count مسارات لك',
      two: 'نراقب مسارين لك',
      one: 'نراقب مسارًا لك',
    );
    return '$_temp0';
  }

  @override
  String get alertWatchAnother => 'راقب مسارًا آخر';

  @override
  String get requestWhereWhenTitle => 'أين ومتى؟';

  @override
  String get requestFromLabel => 'من';

  @override
  String get requestToLabel => 'إلى';

  @override
  String get requestReadyQuestion => 'متى يكون جاهزًا؟';

  @override
  String get requestReadyToday => 'جاهز اليوم';

  @override
  String get requestReadyTomorrow => 'جاهز غدًا';

  @override
  String requestReadyOn(String date) {
    return 'جاهز يوم $date';
  }

  @override
  String requestTimeSpan(String from, String to) {
    return 'من $from إلى $to';
  }

  @override
  String requestDateSpan(String from, String to) {
    return 'من $from إلى $to';
  }

  @override
  String requestReadyUntilShort(String when) {
    return 'حتى $when';
  }

  @override
  String get requestMustArrive => 'يجب أن يصل';

  @override
  String requestArriveBy(String when) {
    return 'بحلول $when';
  }

  @override
  String get requestCityOnlyNote =>
      'لا يرى الآخرون سوى المدينة حتى يوافق مسافر.';

  @override
  String get requestTypesTitle => 'ماذا بداخله؟';

  @override
  String get requestItemTitle => 'طردك';

  @override
  String get requestItemPhotoAdd => 'أضف صورة';

  @override
  String get requestFactWeight => 'الوزن';

  @override
  String get requestFactWorth => 'القيمة';

  @override
  String get requestFactItems => 'الأغراض';

  @override
  String get requestEditItem => 'تعديل هذا الغرض';

  @override
  String get requestAddNote => 'أضف ملاحظة للمسافر';

  @override
  String get requestSizeTitle => 'ما حجمه؟';

  @override
  String get requestSizeSubtitle => 'بعد التغليف.';

  @override
  String get requestFragileHelp => 'سيرى المسافرون ذلك';

  @override
  String requestTicksLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'بقيت $count علامة',
      few: 'بقيت $count علامات',
      two: 'بقيت علامتان',
      one: 'بقيت علامة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get requestDetails => 'التفاصيل';

  @override
  String get payStoryYouPay => 'أنت تدفع';

  @override
  String get payStoryWeHold => 'نحتفظ بالمال';

  @override
  String get payStoryDelivered => 'يتم التسليم';

  @override
  String get payStoryPaidLater => 'يُدفع للمسافر بعد التسليم بـ48 ساعة.';

  @override
  String get payStoryRefund => 'لا يوجد مسافر؟ تسترد كامل المبلغ.';

  @override
  String get guestPaymentHint => 'عبر رابط، دون حساب';

  @override
  String get boostAddTitle => 'إضافة تعزيز؟';

  @override
  String get boostRaiseTitle => 'رفع التعزيز؟';

  @override
  String get boostOnlyUp =>
      'بعد الدفع يمكن رفع التعزيز، لا خفضه. وإن لم ينقل أحد طردك تسترده.';

  @override
  String get boostAsSoonAsYouPay => 'يرى المسافرون طردك أولًا فور الدفع.';

  @override
  String boostGoesUp(String from, String to) {
    return 'يرتفع تعزيزك من $from إلى $to.';
  }

  @override
  String get boostPaidTitle => 'طردك في المقدمة';

  @override
  String get boostPaidBody => 'يرى المسافرون طردك قبل الطرود الأخرى.';

  @override
  String get boostIfNoOne => 'إن لم ينقله أحد';

  @override
  String get boostYouGetItBack => 'تسترد المبلغ';

  @override
  String get boostSeeParcel => 'عرض طردي';

  @override
  String get requestFindTraveler => 'ابحث عن مسافر';

  @override
  String requestFromDay(String day) {
    return 'من $day';
  }

  @override
  String requestByDay(String day) {
    return 'بحلول $day';
  }

  @override
  String requestHeld(String amount) {
    return '$amount محفوظة لدى Wassla';
  }

  @override
  String get boostSeenFirst => 'اظهر أولًا';

  @override
  String get boostSeenFirstNow => 'في المقدمة';

  @override
  String requestIfNoOne(String day, String amount) {
    return 'إن لم يقبله أحد بحلول $day، مدّد المهلة أو استرد $amount. وإن لم تفعل شيئًا نعيد لك المبلغ.';
  }

  @override
  String requestIfNoOnePlain(String day) {
    return 'إن لم يقبله أحد بحلول $day، مدّد المهلة أو استرد مالك.';
  }

  @override
  String get parcelApprovalTitle => 'Wassla تراجعه';

  @override
  String requestHadToArriveBy(String day) {
    return 'كان آخر موعد $day. ماذا تريد أن تفعل؟';
  }

  @override
  String requestGetAmountBack(String amount) {
    return 'استرداد $amount';
  }

  @override
  String get requestAllOfIt => 'كامل المبلغ';

  @override
  String get requestKeepLookingHint => 'تاريخ جديد بالسعر نفسه';

  @override
  String get boostKeptOrRefunded =>
      'يبقى تعزيزك إن واصلت البحث، ويُعاد مع المبلغ المسترد.';

  @override
  String offerSaidYes(String name) {
    return 'وصلت موافقة $name';
  }

  @override
  String get offerYes => 'نعم، سأنقله';

  @override
  String get offerNo => 'لا';

  @override
  String offerCollectIn(String place) {
    return 'الاستلام في $place';
  }

  @override
  String offerDeliverIn(String place) {
    return 'التسليم في $place';
  }

  @override
  String get offerAlreadyPaid => 'المبلغ مدفوع';

  @override
  String findTravelersCanTakeIt(String name) {
    return 'بإمكان $name نقله';
  }

  @override
  String findTravelersAsk(String name) {
    return 'اطلب من $name';
  }

  @override
  String get findTravelersAlso => 'خيار آخر';

  @override
  String get findTravelersSort => 'ترتيب';

  @override
  String findTravelersYouNeed(String weight) {
    return 'تحتاج $weight كغ';
  }

  @override
  String get findTravelersRoomTitle => 'يوجد متسع لطردك';

  @override
  String get parcelsNow => 'الآن';

  @override
  String get parcelsFinished => 'المنتهية';

  @override
  String get parcelsSeeAllTravelers => 'عرض كل المسافرين';

  @override
  String get parcelNotPaidYet => 'لم تدفع بعد، لذلك لا يراه أحد';

  @override
  String get parcelPayToPost => 'ادفع لنشره';

  @override
  String parcelDeliverBy(String day) {
    return 'التسليم بحلول $day';
  }

  @override
  String parcelMeetBy(String time) {
    return 'اللقاء قبل $time';
  }

  @override
  String get parcelActionFindTravelers => 'ابحث عن مسافر';

  @override
  String get dealTheTraveler => 'المسافر';

  @override
  String get dealTheSender => 'المُرسل';

  @override
  String get dealTheRecipient => 'المستلم';

  @override
  String get dealYourTraveler => 'المسافر';

  @override
  String get dealYourSender => 'المُرسل';

  @override
  String get dealDetails => 'التفاصيل';

  @override
  String get dealRailPaid => 'مدفوع';

  @override
  String get dealRailPickedUp => 'تم الاستلام';

  @override
  String dealRailPaidBy(String name) {
    return 'دفع $name';
  }

  @override
  String get dealRailMoneyToYou => 'المبلغ لك';

  @override
  String dealRecipientReceives(String name) {
    return '$name يستلمه';
  }

  @override
  String get dealYouGet => 'ستستلم';

  @override
  String dealYouGetOn(String when) {
    return 'في $when، إذا لم يُبلَّغ عن أي مشكلة.';
  }

  @override
  String get dealSenderHeldCaption =>
      'نحتفظ به حتى 48 ساعة على الأقل بعد التسليم.';

  @override
  String dealPayoutPaidOn(String when) {
    return 'دُفع في $when.';
  }

  @override
  String get dealYourTrip => 'رحلتك';

  @override
  String get dealTheParcel => 'الطرد';

  @override
  String get dealTheParcelSubtitle => 'المحتوى وتفاصيل التسليم';

  @override
  String get dealAllSteps => 'كل الخطوات';

  @override
  String get dealAllStepsSubtitle => 'مع تواريخها';

  @override
  String get wayMapOpen => 'عرض المسار على الخريطة';

  @override
  String wayMapHow(String name) {
    return 'نقدّره مما يخبرنا به $name وليس عبر GPS.';
  }

  @override
  String get wayMapHowYou => 'نقدّره مما تؤكده أنت وليس عبر GPS.';

  @override
  String wayWhenTime(String time) {
    return 'على الساعة $time';
  }

  @override
  String wayWhenDate(String date, String time) {
    return 'يوم $date على الساعة $time';
  }

  @override
  String wayHasParcel(String name) {
    return 'طردك مع $name';
  }

  @override
  String wayBoarded(String name) {
    return '$name في الطائرة';
  }

  @override
  String wayLate(String name) {
    return 'رحلة $name متأخرة';
  }

  @override
  String wayAskLeft(String mode, String name) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'هل بدأت رحلة $name؟',
      'drive': 'هل بدأت رحلة $name؟',
      'sea': 'هل بدأت رحلة $name؟',
      'other': 'هل بدأت رحلة $name؟',
    });
    return '$_temp0';
  }

  @override
  String wayAskArrived(String mode, String name) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'هل هبطت رحلة $name؟',
      'drive': 'هل وصلت رحلة $name؟',
      'sea': 'هل وصلت رحلة $name؟',
      'other': 'هل وصلت رحلة $name؟',
    });
    return '$_temp0';
  }

  @override
  String wayWaitingConfirm(String name) {
    return 'في انتظار تأكيد $name';
  }

  @override
  String wayArrived(String name, String city) {
    return '$name في $city';
  }

  @override
  String wayNext(String name, String recipient) {
    return 'التالي: لقاء $name و$recipient';
  }

  @override
  String wayLeaves(String mode, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'لا شيء مطلوب. تقلع الرحلة $when.',
      'drive': 'لا شيء مطلوب. تنطلق السيارة $when.',
      'sea': 'لا شيء مطلوب. تغادر العبّارة $when.',
      'other': 'لا شيء مطلوب. تنطلق السيارة $when.',
    });
    return '$_temp0';
  }

  @override
  String wayMoving(String mode, String city) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'في الطائرة إلى $city',
      'drive': 'في الطريق إلى $city',
      'sea': 'في العبّارة إلى $city',
      'other': 'في الطريق إلى $city',
    });
    return '$_temp0';
  }

  @override
  String wayUntil(String time) {
    return 'لا شيء مطلوب حتى $time تقريبًا.';
  }

  @override
  String wayLeg(String city, int part, int total) {
    return 'المرحلة $part من $total، ثم $city';
  }

  @override
  String get wayYouHaveParcel => 'الطرد معك';

  @override
  String get wayYouBoarded => 'أنت في الطائرة';

  @override
  String get wayYouLate => 'رحلتك متأخرة';

  @override
  String get wayYouAskLeft => 'هل بدأت رحلتك؟';

  @override
  String wayYouAskArrived(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'هل هبطت رحلتك؟',
      'drive': 'هل وصلت؟',
      'sea': 'هل وصلت؟',
      'other': 'هل وصلت؟',
    });
    return '$_temp0';
  }

  @override
  String get wayYouConfirm => 'أكّد ذلك في رحلتك';

  @override
  String wayYouArrived(String city) {
    return 'أنت في $city';
  }

  @override
  String wayYouNext(String recipient) {
    return 'التالي: لقاء $recipient';
  }

  @override
  String get wayChipPicked => 'مع المسافر';

  @override
  String get wayChipBoarded => 'على متن الطائرة';

  @override
  String wayChipMoving(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'في الجو',
      'drive': 'على الطريق',
      'sea': 'في البحر',
      'other': 'على الطريق',
    });
    return '$_temp0';
  }

  @override
  String get wayChipLate => 'متأخرة';

  @override
  String get wayChipWaiting => 'في الانتظار';

  @override
  String wayChipArrived(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'هبطت',
      'drive': 'وصلت',
      'sea': 'وصلت',
      'other': 'وصلت',
    });
    return '$_temp0';
  }

  @override
  String wayCodeOf(String name) {
    return 'رمز $name السري';
  }

  @override
  String get wayCodeOfRecipient => 'رمز المستلم السري';

  @override
  String get wayCodeAtDelivery => 'يُعرض عند التسليم';

  @override
  String get wayCodeAsk => 'اطلبه عند التسليم';

  @override
  String wayCodeOpens(String time) {
    return 'يُفتح على الساعة $time للأمان';
  }

  @override
  String readyGive(String name) {
    return 'سلّمه إلى $name';
  }

  @override
  String readyWindow(String date, String from, String to) {
    return '$date، من $from إلى $to';
  }

  @override
  String get readyToday => 'اليوم';

  @override
  String get readyAgreeTime => 'لم يُتفق على وقت بعد';

  @override
  String get readyAgreePlace => 'اتفقا على المكان الدقيق أيضًا';

  @override
  String readyLeaves(String mode, String name, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'رحلة $name $when',
      'drive': 'رحلة $name $when',
      'sea': 'تغادر العبّارة $when',
      'other': 'رحلة $name $when',
    });
    return '$_temp0';
  }

  @override
  String readyYouLeave(String mode, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'رحلتك $when',
      'drive': 'رحلتك $when',
      'sea': 'عبّارتك $when',
      'other': 'رحلتك $when',
    });
    return '$_temp0';
  }

  @override
  String readyMoney(String amount) {
    return 'يبقى مبلغ $amount لدينا حتى مرور 48 ساعة على التسليم.';
  }

  @override
  String readyEarn(String amount) {
    return '$amount لك بعد 48 ساعة من التسليم.';
  }

  @override
  String pickupShowTo(String name) {
    return 'اعرض هذا على $name';
  }

  @override
  String pickupTurnsGreen(String name) {
    return 'بعد إدخال الرمز على هاتف $name، تصبح هذه الصفحة خضراء.';
  }

  @override
  String pickupDoneToday(String time) {
    return 'تم اليوم على الساعة $time';
  }

  @override
  String pickupDoneOn(String date, String time) {
    return 'تم يوم $date على الساعة $time';
  }

  @override
  String get pickupFollowTrip => 'تتبّع الرحلة';

  @override
  String get collectTitle => 'هل هو نفسه؟';

  @override
  String collectBody(String name) {
    return 'افتح الطرد مع $name وتفقّده.';
  }

  @override
  String get collectYes => 'نعم، أدخل الرمز';

  @override
  String get collectNo => 'لا، إنه مختلف';

  @override
  String collectItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'غرض',
      many: 'غرضًا',
      few: 'أغراض',
      two: 'غرضان',
      one: 'غرض',
    );
    return '$_temp0';
  }

  @override
  String get collectWeight => 'الوزن';

  @override
  String codeAskFor(String name) {
    return 'اطلب الرمز من $name';
  }

  @override
  String codeMoreToType(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'بقيت $count خانة',
      few: 'بقيت $count خانات',
      two: 'بقيت خانتان',
      one: 'بقيت خانة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get arrivedTitle => 'وصل طردك';

  @override
  String arrivedGiven(String name, String recipient, String date, String time) {
    return 'من $name إلى $recipient يوم $date، $time.';
  }

  @override
  String arrivedGivenTo(String recipient) {
    return 'سُلّم إلى $recipient';
  }

  @override
  String arrivedHow(String name) {
    return 'كيف كانت تجربتك مع $name؟';
  }

  @override
  String arrivedWellDone(String name) {
    return 'أحسنت يا $name';
  }

  @override
  String get arrivedWellDoneNoName => 'أحسنت';

  @override
  String arrivedHasIt(String recipient) {
    return 'الطرد مع $recipient.';
  }

  @override
  String get recipientMore => 'هاتف أو ملاحظة، إن أردت';

  @override
  String scheduleNeedsNewTime(String name) {
    return 'طلب وقت جديد من $name';
  }

  @override
  String scheduleQuote(String words) {
    return '«$words»';
  }

  @override
  String scheduleLeaves(String name) {
    return 'مغادرة $name';
  }

  @override
  String get scheduleArrives => 'الوصول';

  @override
  String get scheduleStillOnTime => 'ما زال ضمن موعدك';

  @override
  String get scheduleTooLate => 'سيصل بعد موعدك';

  @override
  String scheduleYouNeedIt(String when) {
    return 'تحتاجه بحلول $when.';
  }

  @override
  String get scheduleIfYouSayNo =>
      'إن رفضت يبقى الحجز قائمًا، ويمكنك تغيير رأيك.';

  @override
  String disputeAbout(String parcel, String name) {
    return '$parcel، مع $name';
  }

  @override
  String disputePauses(String name) {
    return 'يتوقف الدفع إلى $name أثناء المراجعة. الاسترداد غير مضمون.';
  }

  @override
  String get disputePausesYours =>
      'يبقى الدفع لك متوقفًا أثناء مراجعة الطرفين.';

  @override
  String disputePossibleUntil(String deadline) {
    return 'متاح حتى $deadline';
  }

  @override
  String get disputeShowTitle => 'أرنا ما حدث';

  @override
  String get disputeShowBody => 'الصور وبضع كلمات تساعدنا على القرار.';

  @override
  String get disputeSent => 'أُرسلت';

  @override
  String get scheduleDeclineConfirmAction => 'رفض';

  @override
  String get routeAddStop => 'أضف محطة';

  @override
  String get journeyChooseCity => 'اختر مدينة';

  @override
  String get journeyChooseStart => 'اختر مدينة الانطلاق';

  @override
  String get journeyChooseEnd => 'اختر مدينة الوصول';

  @override
  String get journeySwapEnds => 'بدّل المدينتين';

  @override
  String get journeyEarlierRoutes => 'رحلاتك السابقة';

  @override
  String get journeyWhenFly => 'متى تسافر؟';

  @override
  String get journeyWhenLeave => 'متى تنطلق؟';

  @override
  String journeyLeaves(String city) {
    return 'المغادرة من $city';
  }

  @override
  String journeyLands(String city) {
    return 'الهبوط في $city';
  }

  @override
  String journeyArrivesIn(String city) {
    return 'الوصول إلى $city';
  }

  @override
  String get journeyHowLongFlight => 'كم تدوم الرحلة؟';

  @override
  String get journeyHowLongDrive => 'كم تستغرق الطريق؟';

  @override
  String get journeyHowLongSea => 'كم يستغرق العبور؟';

  @override
  String get journeyChooseDuration => 'اختر';

  @override
  String get journeyShorter => 'نصف ساعة أقل';

  @override
  String get journeyLonger => 'نصف ساعة أكثر';

  @override
  String journeyHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ساعة',
      few: '$count ساعات',
      two: 'ساعتان',
      one: 'ساعة',
    );
    return '$_temp0';
  }

  @override
  String get journeyLocalTimes => 'الأوقات بالتوقيت المحلي لكل مدينة.';

  @override
  String get journeyTakeAnything => 'أقبل كل شيء';

  @override
  String get journeyAnyKindAnySize => 'كل الأنواع والأحجام';

  @override
  String get journeyFragileToo => 'حتى القابل للكسر';

  @override
  String get journeyWeightLess => 'كيلو أقل';

  @override
  String get journeyWeightMore => 'كيلو أكثر';

  @override
  String get journeyMeetInChat => 'المواعيد عبر الرسائل';

  @override
  String get journeyMeetTimesSet => 'مواعيد اللقاء بك';

  @override
  String get journeyMeetTitle => 'متى يمكن اللقاء بك؟';

  @override
  String get journeyMeetBeforeFlight => 'قبل الرحلة';

  @override
  String get journeyMeetAfterLanding => 'بعد الهبوط';

  @override
  String journeyMeetBeforeLeaving(String city) {
    return 'قبل مغادرة $city';
  }

  @override
  String journeyMeetAfterArriving(String city) {
    return 'بعد الوصول إلى $city';
  }

  @override
  String journeyMeetHoursBefore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ساعة',
      few: '$count ساعات',
      two: 'ساعتان',
      one: 'ساعة',
    );
    return '$_temp0';
  }

  @override
  String journeyMeetForHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ساعة',
      few: '$count ساعات',
      two: 'ساعتان',
      one: 'ساعة',
    );
    return '$_temp0';
  }

  @override
  String journeyMeetSpan(String from, String to) {
    return 'من $from إلى $to';
  }

  @override
  String get journeyMeetEndsHourBefore => 'تنتهي قبلها بساعة';

  @override
  String get journeyMeetEndsNextDay => 'تنتهي في اليوم التالي';

  @override
  String get journeyAddNote => 'أضف ملاحظة';

  @override
  String get journeyNextTicket => 'التالي: صورة تذكرتك';

  @override
  String get tripFindParcels => 'ابحث عن طرود';

  @override
  String get tripToday => 'اليوم';

  @override
  String get tripBoarding => 'الصعود';

  @override
  String get tripInTheAir => 'في الجو';

  @override
  String get tripOnTheRoad => 'على الطريق';

  @override
  String get tripAtSea => 'في البحر';

  @override
  String tripWeTellSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'سنخبر $count مُرسلًا.',
      few: 'سنخبر $count مُرسلين.',
      two: 'سنخبر المُرسلَين.',
      one: 'سنخبر المُرسل.',
    );
    return '$_temp0';
  }

  @override
  String get tripFinishedTitle => 'انتهت الرحلة';

  @override
  String tripToCollectTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طردًا للاستلام',
      few: '$count طرود للاستلام',
      two: 'طردان للاستلام',
      one: 'طرد واحد للاستلام',
    );
    return '$_temp0';
  }

  @override
  String tripToGiveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طردًا للتسليم',
      few: '$count طرود للتسليم',
      two: 'طردان للتسليم',
      one: 'طرد واحد للتسليم',
    );
    return '$_temp0';
  }

  @override
  String tripYouHaveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'بحوزتك $count طردًا',
      few: 'بحوزتك $count طرود',
      two: 'بحوزتك طردان',
      one: 'بحوزتك طرد واحد',
    );
    return '$_temp0';
  }

  @override
  String get tripGoodFlight => 'رحلة سعيدة';

  @override
  String get tripGoodTrip => 'رحلة موفقة';

  @override
  String tripNothingUntilLanding(String time) {
    return 'لا شيء مطلوب حتى الهبوط، نحو $time.';
  }

  @override
  String tripNothingUntilArrival(String time) {
    return 'لا شيء مطلوب حتى الوصول، نحو $time.';
  }

  @override
  String get tripAllDelivered => 'تم تسليم كل شيء';

  @override
  String get tripNoParcelsTitle => 'لا طرود بعد';

  @override
  String get tripNoParcelsBody =>
      'يمكن للمُرسلين على طريقك أن يرسلوا إليك طلبًا، ويمكنك أيضًا البحث عن طرود.';

  @override
  String get tripNothingToDo => 'لا شيء مطلوب الآن';

  @override
  String get tripNothingToDoBody => 'سنخبرك عندما يصبح طرد جاهزًا للاستلام.';

  @override
  String tripLegOf(int index, int total) {
    return 'المرحلة $index من $total';
  }

  @override
  String tripYouEarn(String amount) {
    return 'تكسب $amount';
  }

  @override
  String tripWithPerson(String name) {
    return 'أنا مع $name';
  }

  @override
  String tripGiveParcel(String parcel) {
    return 'سلّم $parcel';
  }

  @override
  String get tripYouHaveIt => 'بحوزتك';

  @override
  String tripTimeAndPlace(String time, String place) {
    return '$time‏، ‏$place';
  }

  @override
  String get tripPublishTicket => 'تذكرتك';

  @override
  String get tripsSeeAllParcels => 'عرض كل الطرود';

  @override
  String tripHours(String from, String to) {
    return 'من $from إلى $to';
  }

  @override
  String get tripCardEmpty => 'لا طرود بعد';

  @override
  String get tripCardFindParcels => 'ابحث عن طرود';

  @override
  String get proofThreeThings => 'يجب أن تُظهر الصورة هذه المعلومات الثلاث.';

  @override
  String get proofShowsName => 'اسمك';

  @override
  String get proofShowsFlight => 'الرحلة والتاريخ';

  @override
  String get proofShowsCrossing => 'العبّارة والتاريخ';

  @override
  String get proofShowsAirports => 'المطاران';

  @override
  String get proofShowsPorts => 'الميناءان';

  @override
  String get proofAnother => 'التقط صورة أخرى';

  @override
  String get photoFromLibrary => 'اختر من صوري';

  @override
  String get proofPhotoLabel => 'صورة تذكرتك';

  @override
  String kycPhotosLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'بقيت ثلاث صور',
      two: 'بقيت صورتان',
      one: 'بقيت صورة واحدة',
      zero: 'صورك جاهزة',
    );
    return '$_temp0';
  }

  @override
  String get kycWhyShort => 'يثق الناس بالمسافر الموثّق.';

  @override
  String get kycSlotIdFront => 'وجه بطاقة الهوية';

  @override
  String get kycSlotIdBack => 'ظهر بطاقة الهوية';

  @override
  String get kycSlotLicenceFront => 'وجه رخصة القيادة';

  @override
  String get kycSlotLicenceBack => 'ظهر رخصة القيادة';

  @override
  String get kycSlotPassport => 'صفحة الصورة في الجواز';

  @override
  String get kycSlotFace => 'وجهك';

  @override
  String get kycSlotDone => 'تم';

  @override
  String get kycSlotNow => 'الآن';

  @override
  String get kycSlotNext => 'بعد ذلك';

  @override
  String get kycTakeFront => 'صوّر وجه البطاقة';

  @override
  String get kycTakeBack => 'صوّر ظهر البطاقة';

  @override
  String get kycTakePassport => 'صوّر صفحة الجواز';

  @override
  String get kycTakeFace => 'صوّر وجهي';

  @override
  String get kycUseIdCard => 'استخدم بطاقة الهوية بدلًا منه';

  @override
  String get kycUsePassport => 'استخدم جواز السفر بدلًا منها';

  @override
  String get kycUseLicence => 'استخدم رخصة القيادة بدلًا منها';

  @override
  String get kycPendingTitle => 'نتحقق من صورك';

  @override
  String get kycApprovedTitle => 'تم التحقق من هويتك';

  @override
  String get kycRejectedTitle => 'تعذّر التحقق من هويتك';

  @override
  String get proofNoneTitle => 'لا حاجة إلى تذكرة';

  @override
  String browseParcelsOnWay(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد على طريقك',
      many: '$count طردًا على طريقك',
      few: '$count طرود على طريقك',
      two: 'طردان على طريقك',
      one: 'طرد واحد على طريقك',
    );
    return '$_temp0';
  }

  @override
  String get browseFilter => 'تصفية';

  @override
  String browseFilterCount(int count) {
    return 'تصفية ($count)';
  }

  @override
  String get browseNoParcelsHere => 'لا طرود هنا بعد';

  @override
  String get browseNoTripsHere => 'لا رحلات هنا بعد';

  @override
  String get browseCanTell => 'يمكننا إخبارك عند نشر إعلان جديد.';

  @override
  String get browseWillTell => 'سنخبرك عند نشر إعلان جديد.';

  @override
  String get browseTellMe => 'نبّهني';

  @override
  String get browseLookEverywhere => 'ابحث في كل مكان';

  @override
  String get previewYouEarn => 'تكسب';

  @override
  String previewCollectOn(String day) {
    return 'الاستلام $day';
  }

  @override
  String get previewCollect => 'الاستلام';

  @override
  String previewDeliverBy(String day) {
    return 'التسليم بحلول $day';
  }

  @override
  String get previewDeliver => 'التسليم';

  @override
  String previewCityWhen(String city, String when) {
    return '$city‏، ‏$when';
  }

  @override
  String get previewSender => 'المُرسل';

  @override
  String browseByDay(String date) {
    return 'بحلول $date';
  }

  @override
  String get scheduleYouLeave => 'المغادرة';

  @override
  String get scheduleYouArrive => 'الوصول';

  @override
  String scheduleOneMustAgree(String name) {
    return 'تلزم موافقة $name';
  }

  @override
  String scheduleCancelCounts(String name) {
    return 'أي إلغاء من $name يُحسب عليك';
  }

  @override
  String get scheduleCancelCountsAny => 'إن ألغى أحد المُرسلين يُحسب ذلك عليك';

  @override
  String scheduleTellWhy(String name) {
    return 'أخبر $name بالسبب (اختياري)';
  }

  @override
  String scheduleAskName(String name) {
    return 'اطلب موافقة $name';
  }

  @override
  String scheduleNewArrival(String time) {
    return 'الوصول الجديد $time';
  }

  @override
  String get earningsOnTheWay => 'في طريقها إليك';

  @override
  String get earningsPaidSoFar => 'ما استلمته حتى الآن';

  @override
  String earningsLineComing(String amount) {
    return '$amount قيد الإرسال';
  }

  @override
  String earningsLineProtected(String amount) {
    return '$amount بعد مهلة 48 ساعة';
  }

  @override
  String get earningsDeliveries => 'توصيلاتك';

  @override
  String get earningsHowPaid => 'كيف أستلم أموالي';

  @override
  String earningsHeldUntil(String day) {
    return 'محفوظ حتى $day';
  }

  @override
  String earningsPaidOn(String day) {
    return 'دُفع في $day';
  }

  @override
  String earningsSentOn(String day) {
    return 'أُرسل في $day';
  }

  @override
  String get earningsNeedsCcp => 'يلزم حساب CCP';

  @override
  String get payoutCurrencyEur => 'اليورو';

  @override
  String get payoutCurrencyDzd => 'الدينار';

  @override
  String get payoutEurViaStripe => 'Stripe';

  @override
  String get payoutEurViaBank => 'تحويل بنكي';

  @override
  String payoutAccountIn(String way, String country) {
    return '$way، حساب في $country';
  }

  @override
  String get payoutDzdVia => 'CCP، لحساب في الجزائر';

  @override
  String get payoutMethodReady => 'جاهز';

  @override
  String get payoutMethodNotSetUp => 'يحتاج إلى إعداد';

  @override
  String get payoutMethodChecking => 'قيد التحقق';

  @override
  String get payoutMethodAttention => 'يحتاج إلى تصحيح';

  @override
  String get payoutMethodOff => 'متوقف';

  @override
  String payoutMoneyWaiting(String amount) {
    return '$amount في انتظارك';
  }

  @override
  String get payoutMoneyWaitingCcp => 'أضف حساب CCP لاستلامها.';

  @override
  String get payoutMoneyWaitingEur => 'أعدّ حسابك لاستلامها.';

  @override
  String get payoutMethodMore => 'عرض تفاصيل الحساب';

  @override
  String collectPhotoFrom(String name) {
    return 'صورة $name';
  }

  @override
  String get collectPhotoProtects =>
      'هذه الصورة تحميك في الجمارك وفي حال النزاع.';

  @override
  String get homeLookTravelers => 'ابحث عن مسافرين';

  @override
  String get homeLookTravelersHint => 'شاهد من يسافر قريبًا';

  @override
  String get homeLookTravelersFits => 'بعضهم يناسب طردك';

  @override
  String get homeLookParcels => 'ابحث عن طرود';

  @override
  String get homeLookParcelsHint => 'شاهد ما يمكنك نقله';

  @override
  String get homeLookParcelsFits => 'بعضها يناسب رحلتك';

  @override
  String get browseForParcels => 'لطرودك';

  @override
  String get browseForTrips => 'لرحلاتك';

  @override
  String get browseAllTravelers => 'كل المسافرين';

  @override
  String get browseAllParcels => 'كل الطرود';

  @override
  String browseTravelersFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مسافر يمكنهم نقله',
      many: '$count مسافرًا يمكنهم نقله',
      few: '$count مسافرين يمكنهم نقله',
      two: 'مسافران يمكنهما نقله',
      one: 'مسافر واحد يمكنه نقله',
    );
    return '$_temp0';
  }

  @override
  String browseParcelsFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طرد يناسبها',
      many: '$count طردًا يناسبها',
      few: '$count طرود تناسبها',
      two: 'طردان يناسبانها',
      one: 'طرد واحد يناسبها',
    );
    return '$_temp0';
  }

  @override
  String tripPersonGoing(String name, String city) {
    return 'رحلة $name إلى $city';
  }

  @override
  String get browseTravelersFitMany => 'عدة مسافرين يمكنهم نقله';

  @override
  String get browseParcelsFitMany => 'عدة طرود تناسبها';

  @override
  String get pushAskTitle => 'اعرف متى يتحرك طردك';

  @override
  String get pushAskBody => 'هذا الهاتف صامت الآن.';

  @override
  String get pushAskSampleTitle => 'كريم في باريس';

  @override
  String get pushAskSampleBody => 'ستستلم نادية قمصانك.';

  @override
  String get pushAskParcel => 'طردك';

  @override
  String get pushAskParcelBody => 'استُلم، هبط، سُلّم';

  @override
  String get pushAskMessagesBody => 'عندما يراسلك أحد';

  @override
  String get pushAskMoney => 'المال والأمان';

  @override
  String get pushAskMoneyBody => 'مفعّل دائمًا';

  @override
  String get pushAskOn => 'تفعيل';

  @override
  String get supportTitle => 'دعم Wassla';

  @override
  String get supportVerifiedLabel => 'موثّق';

  @override
  String get supportRowSubtitle => 'هل لديك سؤال؟ راسلنا.';

  @override
  String get supportHours => 'نرد كل يوم من 9:00 إلى 22:00';

  @override
  String get supportHoursAlgeria => 'كل يوم من 9:00 إلى 22:00 (الجزائر)';

  @override
  String supportDisputeSubtitle(String title) {
    return 'بخصوص نزاعك، $title';
  }

  @override
  String supportGreeting(String name) {
    return 'مرحبًا $name! أخبرنا بما حدث. الصورة تساعد أيضًا.';
  }

  @override
  String get supportGreetingNoName =>
      'مرحبًا! أخبرنا بما حدث. الصورة تساعد أيضًا.';

  @override
  String get supportAboutDeliveryPrompt => 'هل الأمر بخصوص أحد هذه؟';

  @override
  String get supportSomethingElse => 'شيء آخر';

  @override
  String get supportSeeMore => 'عرض المزيد';

  @override
  String supportDealOnTheWay(String name) {
    return 'في الطريق مع $name';
  }

  @override
  String supportDealYouCarry(String name) {
    return 'تنقله لـ $name';
  }

  @override
  String supportDealDeliveredWith(String name) {
    return 'تم التسليم مع $name';
  }

  @override
  String supportDealDeliveredFor(String name) {
    return 'تم التسليم لـ $name';
  }

  @override
  String get supportAttached => 'مرفق بالفعل';

  @override
  String get supportRemoveDelivery => 'إزالة الطلب';

  @override
  String get supportAboutDelivery => 'بخصوص طلب؟';

  @override
  String supportRoute(String from, String to) {
    return 'من $from إلى $to';
  }

  @override
  String supportDeliveryLabel(String title, String route) {
    return '$title، $route';
  }

  @override
  String get supportStateReceivedTitle => 'وصلتنا رسالتك';

  @override
  String get supportStateTodayBody =>
      'سنجيبك اليوم. يمكنك إغلاق التطبيق وسنُعلمك بالرد.';

  @override
  String get supportStateTomorrowBody =>
      'سنجيبك غدًا. يمكنك إغلاق التطبيق وسنُعلمك بالرد.';

  @override
  String get supportStateClosedTitle => 'نعود الساعة 9:00';

  @override
  String get supportStateClosedBody =>
      'رسالتك الأولى في القائمة. سنُعلمك عند الرد.';

  @override
  String get supportStateLateTitle => 'عذرًا، الأمر يستغرق وقتًا أطول';

  @override
  String get supportStateLateBody =>
      'ما زلت في القائمة، لا حاجة للكتابة مرة أخرى. سنُعلمك.';

  @override
  String get supportDisputeTitle => 'الطرد تالف أو مفقود؟';

  @override
  String supportDisputeBody(String name, String deadline) {
    return 'افتح نزاعًا لإيقاف دفع $name مؤقتًا. متاح حتى $deadline.';
  }

  @override
  String supportDisputeBodyNoDeadline(String name) {
    return 'افتح نزاعًا لإيقاف دفع $name مؤقتًا.';
  }

  @override
  String supportPrivateBanner(String name) {
    return 'محادثة خاصة. لا يراها $name.';
  }

  @override
  String get supportEvidenceTitle => 'إضافة هذه الصورة إلى الأدلة؟';

  @override
  String supportEvidenceBody(String name) {
    return 'سيرى $name الصورة، لا رسائلك.';
  }

  @override
  String get supportEvidenceAdd => 'أضفها إلى الأدلة';

  @override
  String get supportEvidenceKeep => 'أبقها خاصة';

  @override
  String get supportEvidenceAdded => 'أُضيفت إلى الأدلة';

  @override
  String get supportEvidenceDeclined => 'أُبقيت خاصة';

  @override
  String get supportEvidenceDecided => 'تم اتخاذ قرار بشأن هذه الصورة بالفعل.';

  @override
  String get supportEvidenceUnavailable =>
      'لا يمكن إضافة هذه الصورة إلى الأدلة.';

  @override
  String get supportPhotoUnavailable =>
      'تعذر إرسال الصورة الآن. حاول مرة أخرى.';

  @override
  String get supportMessageTooLong => 'هذه الرسالة طويلة جدًا.';

  @override
  String get supportDeliveryUnknown => 'لم يعد هذا الطرد متاحًا.';

  @override
  String get supportIdempotencyConflict =>
      'أُرسلت هذه الرسالة سابقًا بمحتوى مختلف.';

  @override
  String get supportSolved => 'تم الحل';

  @override
  String get supportSolvedHint => 'لم تُحل المشكلة؟ اكتب لنا من جديد.';

  @override
  String get supportBtnAddEvidence => 'أضف صورة إلى الأدلة';

  @override
  String get supportBtnOpenDelivery => 'افتح الطلب';

  @override
  String get supportSafetyNote => 'لا تطلب منك Wassla رمزك السري أبدًا.';

  @override
  String get supportOffTitle => 'اكتب لنا عبر البريد الإلكتروني';

  @override
  String get supportOffBody => 'المحادثة متوقفة حاليًا. يبقى سجل محادثاتك هنا.';

  @override
  String get supportEmailAction => 'راسلنا بالبريد';

  @override
  String get supportOtherPerson => 'الطرف الآخر';

  @override
  String get supportWriteTitle => 'اكتب إلى دعم Wassla';

  @override
  String get supportDeliveryAttached => 'توصيلك مرفق';

  @override
  String supportOnlyWeRead(String name) {
    return 'نحن فقط من يقرأ هذه المحادثة، ولا تظهر لـ $name.';
  }

  @override
  String get chatStaffCanReadTitle => 'تستطيع Wassla قراءة هذه المحادثة';

  @override
  String chatStaffCanReadBody(String name) {
    return 'هذه المحادثة فقط، وما دام النزاع مفتوحًا فقط. يظهر هذا التنبيه لـ $name أيضًا.';
  }

  @override
  String disputeChatReadNotice(String name) {
    return 'ما دام النزاع مفتوحًا، تستطيع Wassla قراءة محادثتك مع $name.';
  }

  @override
  String get nameReserved => 'لا يمكن استخدام هذا الاسم. استخدم اسمك الخاص.';

  @override
  String findTravelersAsAsked(String route) {
    return '$route، كما طلبت.';
  }

  @override
  String get findTravelersNewOnWassla => 'جديد على Wassla';

  @override
  String findTravelersCanTakeItTo(String name, String city) {
    return 'بإمكان $name نقله إلى $city';
  }

  @override
  String findTravelersCanTakeItFrom(String name, String city) {
    return 'بإمكان $name أخذه من $city';
  }

  @override
  String findTravelersCanTakeItOtherDates(String name) {
    return 'بإمكان $name نقله في تواريخ أخرى';
  }

  @override
  String findTravelersCanTakeItChanges(String name) {
    return 'بإمكان $name نقله مع تغييرات';
  }

  @override
  String findTravelersNoOneToYet(String city) {
    return 'لا أحد يتجه إلى $city بعد.';
  }

  @override
  String get findTravelersNoOneFitsYet => 'لا يوجد تطابق تام بعد.';

  @override
  String get findTravelersToAnotherCity => 'إلى مدينة أخرى';

  @override
  String get findTravelersWithChanges => 'مع تغييرات';

  @override
  String partialNotTitle(String newCity, String oldCity) {
    return '$newCity، وليس $oldCity';
  }

  @override
  String partialDeliveryApart(int km, String city) {
    return 'على بعد $km كم. يستلمه المستلم في $city.';
  }

  @override
  String partialPickupApart(int km, String city) {
    return 'على بعد $km كم. تسلّمه في $city.';
  }

  @override
  String findTravelersUpdateCaption(String name) {
    return 'نفس السعر. لا يزال على $name الموافقة.';
  }

  @override
  String findTravelersOrWait(String city) {
    return 'أو انتظر رحلة إلى $city';
  }

  @override
  String get findTravelersOrWaitBody => 'نخبرك فور توفر مسافر مناسب';

  @override
  String get findTravelersNobodyTitle => 'لا يوجد مسافر بعد';

  @override
  String get findTravelersNobodySubtitle => 'طردك منشور. لا شيء عليك فعله.';

  @override
  String findTravelersByDate(String date) {
    return 'قبل $date';
  }

  @override
  String get findTravelersAlertTitle => 'أخبرني إذا وُجد مسافر مناسب';

  @override
  String get findTravelersAlertBody => 'على هذا الهاتف';

  @override
  String get findTravelersMoreTimeTitle => 'امنحه وقتًا أطول';

  @override
  String get findTravelersMoreTimeBody => 'تاريخ لاحق، نفس السعر';

  @override
  String findTravelersRefundHint(String date) {
    return 'لا أحد قبل $date؟ أضف وقتًا أو استرد كامل مبلغك.';
  }

  @override
  String get findTravelersRefundHintNoDate =>
      'لا أحد بعد؟ أضف وقتًا أو استرد كامل مبلغك.';

  @override
  String get offerAgreeWhereWhen => 'اتفقا الآن على مكان وزمان اللقاء.';

  @override
  String chatWith(String name) {
    return 'الدردشة مع $name';
  }

  @override
  String get offerSeeDelivery => 'عرض التوصيل';

  @override
  String readyWithSender(String name) {
    return 'أنا مع $name، عرض رمزي';
  }

  @override
  String readyWithTraveler(String name) {
    return 'أنا مع $name، تفقد الطرد';
  }

  @override
  String get dealChatPill => 'دردشة';

  @override
  String get recipientStepEmailTitle =>
      'نرسل له رمزًا سريًا بالبريد الإلكتروني';

  @override
  String recipientStepEmailBody(String name) {
    return 'بعد 30 دقيقة من استلام $name للطرد.';
  }

  @override
  String get recipientStepCheckTitle => 'يتفقد الطرد';

  @override
  String recipientStepCheckBody(String name) {
    return 'ثم يعطي الرمز إلى $name.';
  }

  @override
  String recipientStepTypeTitle(String name) {
    return '$name يكتب الرمز';
  }

  @override
  String recipientStepTypeBody(String name) {
    return 'عندها فقط يسلّمه $name.';
  }

  @override
  String recipientNeverGiveToTraveler(String name) {
    return 'ترى الرمز أيضًا، لكن لا تعطه أبدًا إلى $name. به يمكن أن يتقاضى $name أجره دون تسليم.';
  }

  @override
  String get deliveryKeepParcelTitle => 'احتفظ بالطرد الآن';

  @override
  String get deliveryKeepParcelBody => 'لا تسلّمه إلا عند قبول الرمز.';

  @override
  String deliveryStepCheck(String name) {
    return 'دع $name يتفقد الطرد';
  }

  @override
  String deliveryStepType(String name) {
    return 'اكتب الرمز الذي وصل إلى $name بالبريد الإلكتروني';
  }

  @override
  String get deliveryStepGive => 'تم قبول الرمز؟ سلّم الطرد';

  @override
  String get codeAcceptedTitle => 'تم قبول الرمز';

  @override
  String codeAcceptedGive(String name) {
    return 'سلّم الطرد الآن إلى $name.';
  }

  @override
  String homeCardOf(int current, int total) {
    return '$current من $total';
  }

  @override
  String homeParcelTo(String parcel, String city) {
    return '$parcel إلى $city';
  }

  @override
  String homeMustArriveBy(String day) {
    return 'يجب أن يصل بحلول $day';
  }

  @override
  String homeTripFlies(String name, String time) {
    return 'تغادر رحلة $name اليوم على الساعة $time';
  }

  @override
  String homeTripFliesOn(String name, String day, String time) {
    return 'تغادر رحلة $name يوم $day على الساعة $time';
  }

  @override
  String get homeNoParcelYet => 'لا يوجد طرد بعد';

  @override
  String get homeFindOne => 'ابحث';

  @override
  String get homeLookAction => 'ابحث';

  @override
  String get homeSeeAction => 'عرض';

  @override
  String get homeAgreeATime => 'اتفقا على الوقت';

  @override
  String homeTravelersFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count مسافر مناسب',
      many: '$count مسافرًا مناسبًا',
      few: '$count مسافرين مناسبين',
      two: 'مسافران مناسبان',
      one: 'مسافر واحد مناسب',
      zero: 'لا يوجد مسافرون مناسبون',
    );
    return '$_temp0';
  }

  @override
  String get homeTravelersFitMany => 'عدة مسافرين مناسبين';

  @override
  String get nextActionCheckNewPhoto => 'التحقق من الصورة الجديدة';

  @override
  String get situationNewPhoto => 'توجد صورة جديدة للطرد';

  @override
  String situationNewPhotoNamed(String name) {
    return 'صورة جديدة من $name';
  }

  @override
  String get differentParcelSheetTitle => 'الطرد مختلف. ماذا تريد أن تفعل؟';

  @override
  String get differentParcelTakeTitle => 'أخذه رغم ذلك';

  @override
  String differentParcelTakeSubtitle(String name) {
    return 'صورة جديدة، ثم تأكيد من $name';
  }

  @override
  String get differentParcelRefuseTitle => 'رفض الطرد';

  @override
  String differentParcelRefuseSubtitle(String name) {
    return 'اترك الطرد لدى $name';
  }

  @override
  String get differentParcelWarning =>
      'لا تأخذ أبدًا شيئًا ممنوعًا، ولا طردًا لا يمكنك فتحه ومعاينة ما بداخله.';

  @override
  String get takeDifferentTitle => 'ماذا ستأخذ؟';

  @override
  String get takeDifferentTakePhoto => 'التقاط صورة';

  @override
  String get takeDifferentRetakePhoto => 'اضغط لإعادة التقاط الصورة';

  @override
  String takeDifferentYourPhotoAt(String time) {
    return 'صورتك، $time';
  }

  @override
  String get takeDifferentWhatsDifferent => 'ما المختلف؟';

  @override
  String get takeDifferentChipPackaging => 'التغليف';

  @override
  String get takeDifferentChipItems => 'عدد القطع';

  @override
  String get takeDifferentChipWeight => 'الوزن';

  @override
  String get takeDifferentChipAnotherItem => 'غرض آخر';

  @override
  String get takeDifferentItemsLabel => 'القطع';

  @override
  String get takeDifferentWeightLabel => 'الوزن';

  @override
  String get takeDifferentCategoryLabel => 'نوع الغرض';

  @override
  String get takeDifferentCategoryPlaceholder => 'اختر نوع الغرض';

  @override
  String get takeDifferentAgreeLead =>
      'عاينت ما بداخل الطرد. أوافق على نقل هذا الطرد كما يظهر في صورتي، ';

  @override
  String get takeDifferentAgreeBold => 'وأنا مسؤول عنه حتى تسليمه';

  @override
  String get takeDifferentAgreeEnd => '.';

  @override
  String takeDifferentSubmit(String name) {
    return 'طلب التأكيد من $name';
  }

  @override
  String get takeDifferentMissingPhoto => 'التقط صورة للطرد أولًا.';

  @override
  String get takeDifferentMissingChange => 'اختر اختلافًا واحدًا على الأقل.';

  @override
  String get takeDifferentMissingItems => 'أدخل عدد القطع (من 1 إلى 999).';

  @override
  String get takeDifferentMissingWeight => 'أدخل وزن الطرد.';

  @override
  String get takeDifferentMissingCategory => 'اختر نوع الغرض.';

  @override
  String get takeDifferentMissingAgree => 'فعّل مربع الموافقة قبل الإرسال.';

  @override
  String get takeDifferentErrorInvalid => 'تحقّق مما أدخلته ثم حاول مجددًا.';

  @override
  String get takeDifferentErrorPhotoTooLarge =>
      'حجم الصورة كبير جدًا. التقطها مجددًا وحاول مرة أخرى.';

  @override
  String get takeDifferentErrorPhotoUnavailable =>
      'تعذّر حفظ الصورة الآن. حاول مجددًا بعد قليل.';

  @override
  String get cannotTakeTitle => 'لا يمكنك أخذ هذا الطرد';

  @override
  String cannotTakeNeedsApproval(String name) {
    return 'هذا النوع من الأغراض يحتاج إلى موافقة Wassla قبل السفر. اتركه لدى $name.';
  }

  @override
  String cannotTakeUnavailable(String name) {
    return 'هذا النوع من الأغراض غير مسموح به في هذا التوصيل. اتركه لدى $name.';
  }

  @override
  String cannotTakeTooHeavy(String max, String name) {
    return 'وزن هذا الطرد يتجاوز الحد المسموح به ($max) لهذا التوصيل. اتركه لدى $name.';
  }

  @override
  String cannotTakeTooHeavyGeneric(String name) {
    return 'هذا الطرد أثقل من المسموح به لهذا التوصيل. اتركه لدى $name.';
  }

  @override
  String get cannotTakeListTitle => 'لا يمكنك أخذ';

  @override
  String get cannotTakeRuleForbidden => 'الأغراض الممنوعة';

  @override
  String get cannotTakeRuleApproval =>
      'الأغراض التي تتطلب موافقة Wassla مسبقًا';

  @override
  String get cannotTakeRuleWeight => 'أثقل بأكثر من 1 كغ من الوزن المعلن';

  @override
  String get cannotTakeRefuseAction => 'رفض الطرد';

  @override
  String waitingForPerson(String name) {
    return 'بانتظار $name';
  }

  @override
  String waitingForPersonBody(String name) {
    return 'جاري التحقق من صورتك على هاتف $name. ستفتح صفحة الرمز تلقائيًا.';
  }

  @override
  String waitingCodeLockedNote(String name) {
    return 'لا يعمل رمز الاستلام قبل موافقة $name. لا تغادر مع الطرد بعد.';
  }

  @override
  String get waitingRefuseInstead => 'رفض الطرد بدلًا من ذلك';

  @override
  String differenceDeclinedNotice(String name) {
    return 'لم يتم التأكيد من $name: هذا ليس الطرد المطلوب. يمكنك رفضه أو التقاط صورة جديدة.';
  }

  @override
  String get confirmDifferenceTitle => 'هل هذا طردك؟';

  @override
  String confirmDifferenceSubtitle(String name) {
    return 'إشعار من $name: الطرد يختلف عن صورتك، مع الاستعداد لنقله.';
  }

  @override
  String get confirmDifferenceYourPhoto => 'صورتك';

  @override
  String get confirmDifferencePackagingChanged => 'تغيّر';

  @override
  String get confirmDifferenceItemLabel => 'الغرض';

  @override
  String get confirmDifferencePriceLabel => 'السعر';

  @override
  String get confirmDifferencePriceNoChange => 'بدون تغيير';

  @override
  String differenceChangedA11y(String label, String before, String after) {
    return '$label: كان $before، والآن $after';
  }

  @override
  String confirmDifferenceCounts(String name) {
    return 'من الآن فصاعدًا، صورة $name هي المعتمدة.';
  }

  @override
  String get confirmDifferenceYes => 'نعم، عرض رمز الاستلام';

  @override
  String get confirmDifferenceNo => 'لا، هذا غير صحيح';

  @override
  String get confirmDifferenceWaitPhoto =>
      'انتظر تحميل الصورة الجديدة قبل التأكيد.';

  @override
  String get confirmDifferenceClosedRefresh =>
      'تغيّرت الحالة في الأثناء. إليك الوضع الحالي.';

  @override
  String confirmDifferenceDeclinedTitle(String name) {
    return 'تم إبلاغ $name';
  }

  @override
  String get confirmDifferenceDeclinedBody =>
      'أحضِر الطرد الموجود في صورتك ليعمل رمز الاستلام، أو ألغِ التوصيل.';

  @override
  String get takenAsDifferentTitle => 'أُخذ كطرد مختلف';

  @override
  String get takenAsDifferentRowSubtitle => 'عرض الصورتين وما تغيّر';

  @override
  String get takenAsDifferentBefore => 'قبل';

  @override
  String takenAsDifferentAfter(String name, String time) {
    return '$name، $time';
  }

  @override
  String get takenAsDifferentYouShort => 'أنت';

  @override
  String takenAsDifferentTravelerAgreed(String name) {
    return 'التقاط صورة جديدة وموافقة $name على نقل الطرد وتحمّل مسؤوليته';
  }

  @override
  String get takenAsDifferentYouAgreed =>
      'التقطت صورة جديدة ووافقت على نقل الطرد وتحمّل مسؤوليته';

  @override
  String takenAsDifferentSenderConfirmed(String name) {
    return 'تأكيد $name لصحة الطرد';
  }

  @override
  String get takenAsDifferentYouConfirmed => 'أكدت أن هذا طردك';

  @override
  String get takenAsDifferentPickupEntered => 'إدخال رمز الاستلام';

  @override
  String get takenAsDifferentStaffNote =>
      'يطلع فريق Wassla على الصورتين وهذه الأوقات في حال حدوث نزاع.';

  @override
  String get photoNoLongerKept => 'لم تعد هذه الصورة محفوظة';

  @override
  String get refuseParcelTitle => 'رفض الطرد';

  @override
  String refuseParcelSubtitle(String name) {
    return 'اتركه لدى $name. لا تُدخل رمز الاستلام.';
  }

  @override
  String get refuseParcelWhy => 'لماذا؟';

  @override
  String get refusalReasonAnotherItem => 'غرض مختلف';

  @override
  String get refusalReasonTooBig => 'كبير جدًا أو ثقيل';

  @override
  String get refusalReasonForbidden => 'ممنوع';

  @override
  String get refusalReasonCannotInspect => 'لا يمكنني معاينة ما بداخله';

  @override
  String get refusalReasonOther => 'سبب آخر';

  @override
  String get refuseParcelPhotoLabel => 'صورة الطرد';

  @override
  String get refuseParcelPhotoCaption =>
      'يطلع عليها فريق Wassla فقط، لإثبات أن الطرد كان مختلفًا.';

  @override
  String get refuseParcelNoPhotoNote =>
      'لا يمكن لـ Wassla تعويضك عن الحضور إلا إذا أثبتت صورتك أن الطرد كان مختلفًا.';

  @override
  String get refuseParcelNoteOptional => 'إضافة ملاحظة (اختياري)';

  @override
  String get refuseParcelNoteRequired => 'إضافة ملاحظة';

  @override
  String refuseParcelNoteHint(String name) {
    return 'يمكن لـ $name قراءتها أيضًا.';
  }

  @override
  String get refuseParcelPickReason => 'اختر سببًا أولًا.';

  @override
  String get refuseParcelOtherNeedsNote => 'اكتب ملاحظة قصيرة توضح السبب.';

  @override
  String get refuseParcelContinueWithoutPhoto => 'المتابعة بدون صورة';

  @override
  String get refusedTravelerTitle => 'رفضت الطرد';

  @override
  String refusedTravelerSubtitle(String name) {
    return 'تم إبلاغ $name وWassla. التوصيل ما زال مفتوحًا ولم يُسترد أي مبلغ.';
  }

  @override
  String refusedTravelerBringsTitle(String name) {
    return 'إحضار الطرد الصحيح من $name';
  }

  @override
  String get refusedTravelerBringsBody =>
      'افحصه مجددًا. نفس رمز الاستلام يعمل.';

  @override
  String get refusedTravelerWasslaTitle => 'تراجع Wassla صورتك';

  @override
  String refusedTravelerWasslaBody(String amount) {
    return 'إذا ثبت أن الطرد مختلف، يُلغى التوصيل وتحصل على $amount مقابل الحضور.';
  }

  @override
  String get refusedTravelerNoPhotoTitle => 'لم تُرسل صورة';

  @override
  String get refusedTravelerNoPhotoBody =>
      'أضف صورة ليتمكن فريق Wassla من مراجعتها. بدون صورة لا يمكن تعويضك عن الحضور.';

  @override
  String get refusedAddPhotoAction => 'إضافة صورة';

  @override
  String get refusedTravelerCancelTitle => 'أو تلغي التوصيل';

  @override
  String refusedTravelerCancelFullRefund(String name) {
    return 'استرداد كامل المبلغ لـ $name ولا تحصل على تعويض. من الأفضل انتظار مراجعة Wassla.';
  }

  @override
  String get refusedTravelerCancelGeneric =>
      'راجع تفاصيل الإلغاء قبل المتابعة.';

  @override
  String refusedSenderTitle(String name) {
    return 'رفض $name الطرد';
  }

  @override
  String refusedSenderSubtitleWithReason(String reason) {
    String _temp0 = intl.Intl.selectLogic(reason, {
      'another_item': 'غرض مختلف',
      'too_big': 'كبير جدًا أو ثقيل',
      'forbidden': 'غرض ممنوع',
      'cannot_inspect': 'تعذّرت معاينة ما بداخله',
      'other': 'انظر الملاحظة أدناه',
    });
    return 'السبب: $_temp0. يبقى الطرد لديك ولم يُسترد أي مبلغ بعد.';
  }

  @override
  String get refusedSenderSubtitle => 'يبقى الطرد لديك ولم يُسترد أي مبلغ بعد.';

  @override
  String refusedSenderNoteFrom(String name) {
    return 'ملاحظة من $name';
  }

  @override
  String get refusedSenderBringTitle => 'أحضِر الطرد الموجود في صورتك';

  @override
  String refusedSenderBringBody(String name) {
    return 'تتم إعادة الفحص لدى $name. رمز الاستلام ما زال يعمل.';
  }

  @override
  String get refusedSenderCancelTitle => 'أو الإلغاء';

  @override
  String get refusedMoneyYouPaid => 'ما دفعته';

  @override
  String get refusedMoneyBackToYou => 'يُعاد إليك';

  @override
  String refusedMessagePerson(String name) {
    return 'مراسلة $name';
  }

  @override
  String get refusedCancelDelivery => 'إلغاء التوصيل';

  @override
  String get refusedSeeWhatHappensNext => 'معرفة الخطوة التالية';

  @override
  String get moneyTotalPaid => 'إجمالي المدفوع';

  @override
  String get moneyNotRefunded => 'غير مسترد';

  @override
  String cancelTravelerCompensation(String amount) {
    return 'تحصل على $amount مقابل الحضور.';
  }

  @override
  String get cancelTravelerFullRefund =>
      'يسترد المُرسِل المبلغ كاملًا ولا يُدفع لك شيء.';

  @override
  String get cancelTravelerNoPay => 'لا يُدفع لك شيء عن هذا التوصيل.';

  @override
  String offerAcceptSenderConfirmTitle(String amount) {
    return 'القبول مقابل $amount؟';
  }

  @override
  String get offerAcceptSenderBody =>
      'بعد القبول، يمكنك المراسلة لترتيب التسليم.';

  @override
  String currencyWord(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'AED': 'بالدرهم',
      'CAD': 'بالدولار الكندي',
      'CHF': 'بالفرنك السويسري',
      'CNY': 'باليوان',
      'GBP': 'بالجنيه الإسترليني',
      'MAD': 'بالدرهم',
      'QAR': 'بالريال',
      'SAR': 'بالريال',
      'TRY': 'بالليرة التركية',
      'USD': 'بالدولار',
      'other': '$code',
    });
    return '$_temp0';
  }

  @override
  String moneyAbout(String amount) {
    return 'نحو $amount';
  }

  @override
  String a11yMoneyEstimate(String local, String euros) {
    return 'نحو $local، $euros';
  }

  @override
  String get paymentProviderCard => 'بطاقة بنكية';

  @override
  String get paymentPayByCard => 'ادفع بالبطاقة';

  @override
  String paymentCardExactAmount(String currency) {
    return 'تعرض صفحة البطاقة المبلغ الدقيق $currency. قد يختلف قليلًا. يمكنك أيضًا اختيار اليورو هناك.';
  }

  @override
  String paymentPlaceNowTitle(String country) {
    String _temp0 = intl.Intl.selectLogic(country, {
      'DZ': 'أنت في الجزائر الآن',
      'TN': 'أنت في تونس الآن',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String paymentPlaceEurosBody(String country) {
    String _temp0 = intl.Intl.selectLogic(country, {
      'DZ': 'الدفع من الجزائر باليورو.',
      'TN': 'الدفع من تونس باليورو.',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String get payResultFullRefundTitle => 'عند الاسترداد الكامل';

  @override
  String payResultFullRefundBody(String amount) {
    return 'يعود إليك $amount';
  }

  @override
  String earningsSentEuros(String amount) {
    return 'نُرسل إليك $amount';
  }

  @override
  String get earningsManualNoteTitle => 'نُرسل إليك باليورو';

  @override
  String earningsManualNoteBody(String currency) {
    return 'يصرفها بنكك $currency بسعره الخاص، لذا قد يختلف المبلغ.';
  }

  @override
  String earningsFromEuros(String amount) {
    return 'محوّل من $amount';
  }

  @override
  String earningsStripeNoteTitle(String currency) {
    return 'يُدفع لك $currency';
  }

  @override
  String get earningsStripeNoteBody =>
      'يحوّل Stripe اليورو في يوم الدفع، لذا قد يتغيّر المبلغ قليلًا.';
}
