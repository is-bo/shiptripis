// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class LFr extends L {
  LFr([String locale = 'fr']) : super(locale);

  @override
  String get payoutLegalCountryTitle => 'Pays du compte de versement';

  @override
  String get payoutLegalCountryBody =>
      'Sélectionnez le pays dans lequel votre compte Stripe est légalement établi.';

  @override
  String get appName => 'Wassla';

  @override
  String get actionContinue => 'Continuer';

  @override
  String get actionCancel => 'Annuler';

  @override
  String get actionSave => 'Enregistrer';

  @override
  String get actionRetry => 'Réessayer';

  @override
  String get actionDone => 'Terminé';

  @override
  String get actionBack => 'Retour';

  @override
  String get actionNext => 'Suivant';

  @override
  String get actionConfirm => 'Confirmer';

  @override
  String get actionEdit => 'Modifier';

  @override
  String get actionCopy => 'Copier';

  @override
  String get actionCopied => 'Copié';

  @override
  String get actionRefresh => 'Actualiser';

  @override
  String get actionGoBack => 'Retour';

  @override
  String get actionNotNow => 'Pas maintenant';

  @override
  String get actionOpen => 'Ouvrir';

  @override
  String get actionAdd => 'Ajouter';

  @override
  String get actionSelect => 'Sélectionner';

  @override
  String get actionClear => 'Effacer';

  @override
  String get actionStartOver => 'Recommencer';

  @override
  String get actionContactSupport => 'Contacter le support';

  @override
  String get navHome => 'Accueil';

  @override
  String get navNotifications => 'Notifications';

  @override
  String navNotificationsWithCount(int count) {
    return 'Notifications, $count non lues';
  }

  @override
  String get authSignIn => 'Se connecter';

  @override
  String get authSignUp => 'Créer mon compte';

  @override
  String get authSignOut => 'Se déconnecter';

  @override
  String get authEmail => 'E-mail';

  @override
  String get authPassword => 'Mot de passe';

  @override
  String get authFullName => 'Nom complet';

  @override
  String get authForgotPassword => 'Mot de passe oublié ?';

  @override
  String get authHaveAccount => 'J’ai déjà un compte';

  @override
  String get authVerifyEmailTitle => 'Confirmez votre e-mail';

  @override
  String get authSignOutConfirmTitle => 'Se déconnecter ?';

  @override
  String get authSignOutConfirmBody =>
      'Vous devrez vous reconnecter pour voir vos livraisons.';

  @override
  String get validationRequired => 'Ce champ est obligatoire';

  @override
  String get validationCodeSixDigits => 'Le code doit contenir 6 chiffres';

  @override
  String get validationCcpNumberDigits =>
      'Le numéro de compte CCP doit contenir de 1 à 10 chiffres';

  @override
  String get validationCcpKeyDigits =>
      'La clé CCP doit contenir exactement 2 chiffres';

  @override
  String get validationRipDigits =>
      'Le RIP doit contenir exactement 20 chiffres';

  @override
  String get validationEmailInvalid => 'Saisissez une adresse e-mail valide';

  @override
  String get validationPasswordTooShort => 'Utilisez au moins 8 caractères';

  @override
  String get validationNumberInvalid => 'Saisissez un nombre';

  @override
  String get validationMoneyPrecision => 'Utilisez au maximum 2 décimales';

  @override
  String get validationMustBePositive => 'Saisissez un nombre supérieur à zéro';

  @override
  String validationTooLong(int max) {
    return '$max caractères au maximum';
  }

  @override
  String get validationSelectOne => 'Choisissez une option';

  @override
  String get validationDateInPast => 'Choisissez une date future';

  @override
  String get validationDeadlineBeforeReady =>
      'La date limite de livraison doit coïncider avec la fin du créneau de récupération ou la suivre';

  @override
  String get stateOfflineTitle => 'Vous êtes hors ligne';

  @override
  String get stateOfflineBody =>
      'Vérifiez votre connexion. Nous chargerons ceci dès que vous serez de retour en ligne.';

  @override
  String get stateTimeoutTitle => 'Cela a pris trop de temps';

  @override
  String get stateTimeoutBody =>
      'Le serveur n’a pas répondu à temps. Rien n’a été perdu — réessayez.';

  @override
  String get stateServerErrorTitle => 'Une erreur est survenue de notre côté';

  @override
  String get stateServerErrorBody =>
      'Ce n’est pas de votre faute. Réessayez dans un instant.';

  @override
  String get stateMaintenanceTitle => 'Wassla est en cours de mise à jour';

  @override
  String get stateMaintenanceBody =>
      'Nous serons de retour dans quelques minutes. Rien n’a été perdu : réessayez sous peu.';

  @override
  String get stateNotFoundTitle => 'Introuvable';

  @override
  String get stateNotFoundBody =>
      'Cette page n’existe plus, ou elle ne vous est pas destinée.';

  @override
  String get stateForbiddenTitle => 'Vous ne pouvez pas faire cela ici';

  @override
  String get stateForbiddenBody =>
      'Votre compte n’a pas accès à cette fonctionnalité.';

  @override
  String get stateSessionExpiredTitle => 'Veuillez vous reconnecter';

  @override
  String get stateSessionExpiredBody =>
      'Votre session a expiré. Connectez-vous pour reprendre là où vous en étiez.';

  @override
  String get stateRateLimitedTitle => 'Trop de tentatives';

  @override
  String get stateRateLimitedBody => 'Attendez un instant avant de réessayer.';

  @override
  String get stateUnexpectedTitle => 'Un problème inattendu est survenu';

  @override
  String get stateUnexpectedBody =>
      'Nous n’avons pas pu terminer cette action. Réessayez, et signalez-le si cela persiste.';

  @override
  String get notFoundTitle => 'Cette page n’existe plus';

  @override
  String get notFoundBody => 'Le lien est peut-être ancien.';

  @override
  String get notFoundGoHome => 'Aller à l’accueil';

  @override
  String get stateSessionNotSavedTitle =>
      'Ce téléphone n’a pas pu l’enregistrer';

  @override
  String get stateSessionNotSavedBody =>
      'Rien n’a changé. Réessayez, et redémarrez votre téléphone si cela persiste.';

  @override
  String get stateAppOutdatedTitle => 'Cette version n’est plus à jour';

  @override
  String get stateAppOutdatedBody =>
      'Mettez à jour Wassla pour continuer. Cette partie de l’application ne fonctionne plus sur cette version.';

  @override
  String get staleTitle => 'Ceci a changé';

  @override
  String get staleTryAgain => 'Rechargez cet écran et réessayez.';

  @override
  String get staleRequestNotOpen => 'Cette demande n’est plus ouverte.';

  @override
  String get staleRequestAlreadyMatched =>
      'Cette demande a déjà été associée à un voyageur.';

  @override
  String get staleJourneyNotActive => 'Ce trajet n’est plus actif.';

  @override
  String get staleOfferNotPending => 'Cette offre a déjà reçu une réponse.';

  @override
  String get staleMatchNotPending =>
      'Cette correspondance n’attend plus de réponse.';

  @override
  String get staleCapacityExceeded =>
      'Il ne reste plus assez de place sur ce trajet.';

  @override
  String get staleRouteChanged =>
      'Les détails du trajet ont changé. Nous avons actualisé le prix.';

  @override
  String get staleKycInvalid =>
      'Votre vérification d’identité doit être réglée avant de pouvoir faire cela.';

  @override
  String get staleTicketInvalid =>
      'Un billet de ce trajet doit être réglé avant qu’il puisse être mis en correspondance.';

  @override
  String get staleReservationExpired => 'Votre réservation d’espace a expiré.';

  @override
  String get staleDealClosed => 'Cette livraison est clôturée.';

  @override
  String get stalePayoutProfileInvalid =>
      'Vos informations de paiement ont changé pendant que vous étiez sur cette page. Tirez vers le bas pour actualiser, puis réessayez.';

  @override
  String get stalePayoutCountryUnsupported =>
      'Les paiements en EUR ne sont pas encore disponibles dans ce pays. Choisissez un autre pays ou utilisez les paiements en DZD.';

  @override
  String get staleStripeConnectUnavailable =>
      'La configuration des paiements en EUR est momentanément indisponible. Vos informations sont inchangées — réessayez dans un instant.';

  @override
  String get staleStripeConnectProviderError =>
      'Stripe n’a pas pu traiter la demande. Rien n’a été modifié ; réessayez dans un instant.';

  @override
  String get stalePayoutSetupInvalid =>
      'Cette configuration de paiement n’a pas pu être finalisée. Vérifiez les informations et réessayez.';

  @override
  String get stalePayoutSetupInProgress =>
      'Votre compte Stripe pour les paiements en EUR est en cours de création. Poursuivez d’abord la configuration ; vous pourrez changer de pays ou désactiver les paiements en EUR une fois celle-ci terminée.';

  @override
  String get stalePayoutEvidenceUnavailable =>
      'Le document envoyé n’est plus disponible. Veuillez téléverser de nouveau le chèque barré.';

  @override
  String get stalePayoutDocumentRefused =>
      'Impossible d’accepter ce document. Envoyez une photo nette ou un PDF simple sans mot de passe.';

  @override
  String get stalePayoutDocumentTooLarge =>
      'Ce fichier dépasse 8 Mo. Choisissez un fichier plus petit.';

  @override
  String get staleOfferExpired => 'Cette offre n’est plus disponible.';

  @override
  String get moneyYouPay => 'Vous payez';

  @override
  String get moneyYouReceive => 'Vous recevez';

  @override
  String get moneyYourEarnings => 'Vos gains';

  @override
  String get moneyTotalYouReceive => 'Total que vous recevez';

  @override
  String get moneyMinimumReward => 'Rémunération minimale';

  @override
  String get moneyTotal => 'Total';

  @override
  String get moneyDepositPaid => 'Paiements déjà appliqués';

  @override
  String get moneyRemainingToPay => 'Reste à payer';

  @override
  String get paymentPayWhatIsLeftTitle => 'Payer le reste';

  @override
  String get paymentLeftToPay => 'Reste à payer';

  @override
  String paymentAlreadyPaidOfTotal(String paid, String total) {
    return '$paid sur $total sont déjà payés';
  }

  @override
  String get moneyRefundToYou => 'Montant remboursé';

  @override
  String get moneyBreakdownTitle => 'Détail du calcul';

  @override
  String get moneyDepositNotExtra =>
      'Ce montant est déduit de votre paiement final. Ce n’est pas un coût supplémentaire.';

  @override
  String get moneyAmountCharged => 'Montant débité';

  @override
  String moneyExchangeRate(String rate) {
    return 'Taux : $rate';
  }

  @override
  String get moneyChargedInDinars =>
      'Chargily facture en dinars algériens. Le prix de la livraison reste en euros.';

  @override
  String get homeCreateRequest => 'Envoyer un colis';

  @override
  String get deliveriesTitle => 'Livraisons';

  @override
  String get dealUnavailableTitle => 'Livraison indisponible';

  @override
  String get dealUnavailableBody =>
      'Cette livraison n’est pas disponible pour ce compte. Elle a peut-être changé ou le lien n’est plus à jour.';

  @override
  String get deliveriesFilterHistory => 'Historique';

  @override
  String get deliveriesJourneysSection => 'Mes trajets';

  @override
  String get requestStatusAwaitingDeposit => 'Paiement requis';

  @override
  String get requestStatusOpen => 'Recherche d’un voyageur';

  @override
  String get requestStatusMatched => 'Associé';

  @override
  String get requestStatusInTransit => 'En chemin';

  @override
  String get requestStatusDelivered => 'Livré';

  @override
  String get requestStatusCompleted => 'Terminé';

  @override
  String get requestStatusCancelled => 'Annulé';

  @override
  String get requestStatusExpired => 'Expiré';

  @override
  String get dealStatusOfferAccepted => 'Offre acceptée';

  @override
  String get dealStatusPaymentRequired => 'Paiement dû';

  @override
  String get dealStatusFunded => 'Payé et protégé';

  @override
  String get dealStatusPickupReady => 'Prêt pour la remise';

  @override
  String get dealStatusPickedUp => 'Récupéré';

  @override
  String get dealStatusInTransit => 'En chemin';

  @override
  String get dealStatusDeliveryReady => 'Prêt à livrer';

  @override
  String get dealStatusDeliveryConfirmed => 'Livré';

  @override
  String get dealStatusProtection => 'Paiement protégé';

  @override
  String get dealStatusCompleted => 'Terminé';

  @override
  String get dealStatusCancelled => 'Annulé';

  @override
  String get dealStatusDisputed => 'En litige';

  @override
  String get dealStatusRefunded => 'Remboursé';

  @override
  String get dealStatusPartiallyRefunded => 'Partiellement remboursé';

  @override
  String get dealStatusPaymentFailed => 'Échec du paiement';

  @override
  String get dealStatusExpired => 'Expiré';

  @override
  String get requestCreateTitle => 'Envoyer un colis';

  @override
  String get requestAlreadyOpen => 'Un formulaire de colis est déjà ouvert';

  @override
  String get requestOfferRoute =>
      'Utiliser ce trajet pour votre colis ? Les autres informations seront conservées.';

  @override
  String get requestApplyRoute => 'Appliquer ce trajet';

  @override
  String get requestKeepRoute => 'Garder le trajet actuel';

  @override
  String get requestPickupLocation => 'Remise depuis';

  @override
  String get requestDeliveryLocation => 'Livraison à';

  @override
  String get requestPickupHint => 'Où le voyageur récupère le colis';

  @override
  String get requestDeliveryHint => 'Où le colis est remis au destinataire';

  @override
  String get requestReadyFrom => 'Retrait possible à partir du';

  @override
  String get requestDeadline => 'À livrer au plus tard le';

  @override
  String get requestTitle => 'Qu’envoyez-vous ?';

  @override
  String get requestTitleHint => 'Par exemple : 2 jeans et une veste';

  @override
  String get requestCategory => 'Catégorie';

  @override
  String get requestWeight => 'Poids';

  @override
  String get requestWeightUnit => 'kg';

  @override
  String get requestDimensions => 'Taille';

  @override
  String get requestLength => 'Longueur';

  @override
  String get requestWidth => 'Largeur';

  @override
  String get requestHeight => 'Hauteur';

  @override
  String get requestDimensionUnit => 'cm';

  @override
  String get requestSizeSmall => 'Petit';

  @override
  String get requestSizeMedium => 'Moyen';

  @override
  String get requestSizeExact => 'Taille exacte';

  @override
  String get requestSizeSmallHelp => 'Tient dans une boîte à chaussures';

  @override
  String get requestSizeMediumHelp => 'Max. 40 × 30 × 20 cm';

  @override
  String get requestSizeExactHelp => 'Je le mesure';

  @override
  String get requestDeclaredValue => 'Valeur déclarée';

  @override
  String get parcelWorthLabel => 'Valeur';

  @override
  String get requestPhotos => 'Photos';

  @override
  String get requestHandlingNotes =>
      'Quelque chose que le voyageur doit savoir ?';

  @override
  String get requestHandlingNotesHint =>
      'Par exemple : à garder à la verticale';

  @override
  String get requestHandlingNotesHintDocuments =>
      'Par exemple : ne pas plier, garder au sec';

  @override
  String get requestNoteLabel => 'Note';

  @override
  String get parcelNoteToTraveler => 'Votre note au voyageur';

  @override
  String get requestFragile => 'Fragile';

  @override
  String get requestAcknowledgementsTitle => 'Cochez si c’est vrai';

  @override
  String get requestAckDescriptionAccurate => 'Ma description est exacte';

  @override
  String get requestAckItemLegal => 'L’envoi et la réception sont légaux';

  @override
  String get requestAckNoProhibited => 'Il ne contient rien d’interdit';

  @override
  String get requestAckValueAccurate => 'La valeur déclarée est exacte';

  @override
  String get requestAckCustoms => 'Je suis responsable des règles douanières';

  @override
  String get requestProhibitedItemsLink => 'Qu’est-ce qui est interdit ?';

  @override
  String get requestSizeExplainer =>
      'Un colis volumineux prend plus de place dans les bagages : le prix retient le plus grand du poids réel et de la taille.';

  @override
  String sizePricingCountsAs(String chargeable, String actual) {
    return 'Compté comme $chargeable à cause de sa taille (poids réel $actual)';
  }

  @override
  String get sizePricingWhy =>
      'Un colis plus grand prend plus de place dans les bagages.';

  @override
  String get requestCreated => 'Publié';

  @override
  String get requestAlreadyCreated =>
      'Votre première demande a été enregistrée. Ces modifications n’ont pas été appliquées. Consultez la demande initiale avant d’en publier une autre.';

  @override
  String get depositRefundNote =>
      'Il est intégralement remboursé si personne ne prend votre colis ou si vous annulez avant qu’un voyageur accepte.';

  @override
  String get pricingUpdating => 'Mise à jour du prix';

  @override
  String get journeyTitle => 'Trajet';

  @override
  String get journeyFrom => 'De';

  @override
  String get journeyTo => 'À';

  @override
  String get journeyModeFlight => 'Avion';

  @override
  String get journeyModeDrive => 'Voiture';

  @override
  String get journeyDeparts => 'Départ';

  @override
  String get journeyArrives => 'Arrivée';

  @override
  String get journeyCapacity => 'Espace que vous pouvez transporter';

  @override
  String get journeyFlightNumber => 'Numéro de vol';

  @override
  String get journeyFlightNumberHint => 'ex. AH1006';

  @override
  String get journeyPublish => 'Publier le trajet';

  @override
  String get journeyCancel => 'Annuler le trajet';

  @override
  String get journeyStatusDraft => 'Brouillon';

  @override
  String get journeyStatusPendingVerification => 'En cours de vérification';

  @override
  String get journeyStatusActive => 'En ligne';

  @override
  String get journeyStatusInProgress => 'En cours';

  @override
  String get journeyStatusCompleted => 'Terminé';

  @override
  String get journeyStatusCancelled => 'Annulé';

  @override
  String get journeyStatusExpired => 'Expiré';

  @override
  String get journeyEmptyLegsTitle => 'Ajoutez votre première étape';

  @override
  String get journeyEmptyLegsBody =>
      'Un trajet est composé d’étapes. Paris-Alger en avion, puis Alger-Jijel par la route.';

  @override
  String get journeyRouteShape => 'Votre trajet';

  @override
  String get journeyModeLabel => 'Comment vous voyagez';

  @override
  String get journeyChooseDateTime => 'Choisissez la date et l’heure';

  @override
  String get journeyMaxLegsReached =>
      'Un trajet peut contenir au maximum 20 étapes.';

  @override
  String get journeyCapacityInvalid =>
      'Saisissez entre 0,01 et 200 kg, avec deux décimales.';

  @override
  String get journeyLegDepartRequired => 'Indiquez quand cette étape part.';

  @override
  String get journeyLegDepartNotAfterPrevious =>
      'Cette étape doit partir après l’étape précédente.';

  @override
  String get journeyLegDepartBeforePreviousArrival =>
      'Cette étape part avant que la précédente n’atterrisse.';

  @override
  String get journeyLegArriveRequired =>
      'Indiquez l’heure d’arrivée de cette étape.';

  @override
  String get journeyLegArriveBeforeDepart =>
      'L’arrivée doit être après le départ.';

  @override
  String get journeyNotesLabel =>
      'Ce que les expéditeurs doivent savoir (facultatif)';

  @override
  String get journeyNotesHint =>
      'Pas de liquides, petits colis uniquement, rendez-vous près du terminal…';

  @override
  String get journeySaveDraft => 'Oui, enregistrer';

  @override
  String get journeyDraftNextSteps =>
      'Rien n’est encore visible pour les expéditeurs. Publiez-le une fois votre justificatif de vol approuvé.';

  @override
  String get journeyDraftNextStepsAuto =>
      'Rien n’est encore visible pour les expéditeurs. Votre trajet est mis en ligne automatiquement une fois que tout est approuvé.';

  @override
  String get journeyPublishBlockedProof =>
      'Chaque tronçon en avion ou en ferry doit avoir un billet approuvé avant la mise en ligne.';

  @override
  String get journeyPublished =>
      'Votre trajet est en ligne. Les expéditeurs qui vont dans votre direction peuvent le voir.';

  @override
  String get journeyErrorNotPublishable =>
      'Ce trajet ne peut pas être publié dans son état actuel.';

  @override
  String get journeyErrorNoLegs =>
      'Ce trajet n’a aucune étape, il n’y a donc rien à publier.';

  @override
  String get journeyErrorLegPositions =>
      'Les étapes sont mal numérotées. Annulez ce trajet et recréez-le.';

  @override
  String get journeyErrorEndpointsMismatch =>
      'La première et la dernière étape ne correspondent pas au départ et à la destination du trajet.';

  @override
  String get journeyErrorLegEndpoints =>
      'Une étape commence ou se termine à un endroit que le trajet ne traverse pas.';

  @override
  String get journeyErrorLegTime => 'Une étape arrive avant de partir.';

  @override
  String get journeyErrorLegArrivalRequired =>
      'Chaque étape doit avoir une heure d’arrivée avant publication. Sans elle, aucun expéditeur ne peut être associé à ce trajet.';

  @override
  String get journeyErrorLegsDisconnected =>
      'Les étapes ne forment pas un trajet continu.';

  @override
  String get journeyErrorLegTimeOrder =>
      'Les étapes ne sont pas dans l’ordre chronologique.';

  @override
  String get journeyErrorNotOwned =>
      'Ce trajet appartient à quelqu’un d’autre.';

  @override
  String get journeyCancelConfirmTitle => 'Annuler ce trajet ?';

  @override
  String get journeyCancelConfirmBody =>
      'Les expéditeurs ne le verront plus et tout espace réservé sera libéré. Cette action est irréversible.';

  @override
  String get journeyCancelled => 'Trajet annulé.';

  @override
  String journeyReleasedAllocations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count espaces réservés ont été libérés.',
      one: '1 espace réservé a été libéré.',
      zero: 'Aucun espace réservé n’était en attente.',
    );
    return '$_temp0';
  }

  @override
  String get journeyErrorNotCancellable =>
      'Ce trajet ne peut pas être annulé dans son état actuel.';

  @override
  String get journeyErrorHasFundedDeal =>
      'Une livraison payée dépend de ce trajet. Réglez d’abord cette livraison.';

  @override
  String get journeyMatchesInfoTitle => 'Les expéditeurs font le premier pas';

  @override
  String get journeyMatchesInfoBody =>
      'Vous ne pouvez pas faire d’offre sur ces colis. Si l’un de ces expéditeurs vous choisit, sa demande arrive ici.';

  @override
  String get routeStopLabel => 'Arrêt';

  @override
  String get routeAddStopTitle => 'Où vous arrêtez-vous ?';

  @override
  String get routeChangeStopTitle => 'Changer cet arrêt';

  @override
  String get routeRemoveStop => 'Supprimer cet arrêt';

  @override
  String get routeMoveStopEarlier => 'Déplacer cet arrêt plus tôt';

  @override
  String get routeMoveStopLater => 'Déplacer cet arrêt plus tard';

  @override
  String get routeStopSameAsPrevious =>
      'C’est la même ville que l’arrêt précédent. Choisissez-en une autre ou supprimez l’un des deux.';

  @override
  String routeSegmentBetween(String from, String to) {
    return '$from → $to';
  }

  @override
  String get routeFlightAirportsRequired =>
      'Un vol part et arrive dans un aéroport. Choisissez l’aéroport à chaque extrémité.';

  @override
  String get routeAirportNeededTitle => 'Quel aéroport ?';

  @override
  String routeAirportNeededBody(String stop) {
    return 'Vous décollez de $stop : indiquez l’aéroport. L’arrêt reste $stop, il nous faut seulement savoir comment vous en partez.';
  }

  @override
  String get routeChooseAirport => 'Choisir l’aéroport';

  @override
  String get routeChooseAirportTitle => 'Quel aéroport ?';

  @override
  String get routeChangeAirport => 'Modifier';

  @override
  String get routeErrorModeUnavailable =>
      'Cette partie du trajet ne peut pas se faire en voiture : il n’y a pas de route entre ces deux pays, ce doit être un vol.';

  @override
  String get journeyEditTitle => 'Modifier le trajet';

  @override
  String get journeyEditAction => 'Modifier';

  @override
  String get journeySaveChanges => 'Enregistrer';

  @override
  String get journeyEditSaved => 'Trajet mis à jour.';

  @override
  String journeyEditSavedProofReset(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Trajet mis à jour. $count justificatifs de vol repassent en vérification car ces vols ont changé.',
      one:
          'Trajet mis à jour. Un justificatif de vol repasse en vérification car ce vol a changé.',
    );
    return '$_temp0';
  }

  @override
  String get journeyEditBlockedTitle => 'Ce trajet ne peut plus être modifié';

  @override
  String get journeyEditBlockedStatus =>
      'Ce trajet ne peut plus être modifié car il est déjà publié. Annulez-le et créez-en un nouveau si l’itinéraire a changé.';

  @override
  String get journeyEditBlockedDependent =>
      'Ce trajet ne peut plus être modifié car un expéditeur compte déjà sur cet itinéraire.';

  @override
  String get journeyEditStaleRoute =>
      'Cet itinéraire a changé pendant votre modification. Rouvrez-le et réessayez.';

  @override
  String get journeyEditProofNotice =>
      'Modifier les lieux, le numéro ou les horaires d’un tronçon en avion ou en ferry signifie que son billet ne correspond plus : nous le vérifierons à nouveau.';

  @override
  String get journeyEditProofWarningTitle =>
      'Votre billet sera vérifié à nouveau';

  @override
  String get journeyEditProofWarningBody =>
      'Vous avez modifié un tronçon qui a déjà un billet. Ce billet ne correspond plus : il repart en vérification et le trajet ne peut pas être mis en ligne avant son approbation.';

  @override
  String get proofErrorStorageUnavailable =>
      'Nous n’avons pas pu enregistrer votre fichier pour l’instant.';

  @override
  String get proofRetryTitle => 'L’envoi n’a pas abouti';

  @override
  String get proofRetryFileKept => 'Votre image est toujours sélectionnée.';

  @override
  String get proofRetry => 'Réessayer';

  @override
  String get proofTitle => 'Montrez votre billet';

  @override
  String get proofExplainerFlight =>
      'Carte d’embarquement ou réservation. On vérifie, puis vous pouvez publier votre trajet.';

  @override
  String get proofExplainerFlightAuto =>
      'Carte d’embarquement ou réservation. Une fois que tout est approuvé, votre trajet est mis en ligne automatiquement.';

  @override
  String get proofDriveNotRequired =>
      'Vous conduisez sur cette étape, donc il n’y a rien à envoyer.';

  @override
  String get proofUpload => 'Envoyer mon billet';

  @override
  String get proofStatusMissing => 'Non téléversé';

  @override
  String get proofStatusPending => 'En cours d’examen';

  @override
  String get proofStatusApproved => 'Approuvé';

  @override
  String get proofStatusRejected => 'Non accepté';

  @override
  String proofRejectedReason(String reason) {
    return 'Motif : $reason';
  }

  @override
  String get proofKindLabel => 'De quoi s’agit-il ?';

  @override
  String get proofKindTicket => 'Billet';

  @override
  String get proofKindBoardingPass => 'Carte d’embarquement';

  @override
  String get proofKindBookingConfirmation => 'Réservation';

  @override
  String get proofFileTooLarge =>
      'Cette image dépasse 10 Mo. Choisissez-en une plus petite.';

  @override
  String get proofFileTypeNotAllowed =>
      'Seules les images JPEG, PNG et WebP sont acceptées.';

  @override
  String get proofTakePhoto => 'Prendre une photo';

  @override
  String get proofUploading => 'Téléversement de votre justificatif…';

  @override
  String get proofUploaded =>
      'Justificatif reçu. Nous l’examinerons prochainement.';

  @override
  String get proofExistingTitle => 'Ce que vous avez déjà envoyé';

  @override
  String get proofErrorUploadClosed =>
      'Ce trajet a dépassé le stade où un justificatif peut être ajouté.';

  @override
  String proofLegLabel(int position, String from, String to) {
    return 'Étape $position : $from à $to';
  }

  @override
  String get kycTitle => 'Vérification d’identité';

  @override
  String get kycStatusNotStarted => 'Non commencé';

  @override
  String get kycStatusPending => 'En cours d’examen';

  @override
  String get kycStatusApproved => 'Vérifié';

  @override
  String get kycStatusRejected => 'Non approuvé';

  @override
  String get kycStartAction => 'Commencer la vérification';

  @override
  String get kycRetryAction => 'Réessayer';

  @override
  String get kycPendingBody =>
      'Nous examinons vos documents. Cela prend généralement moins d’une journée.';

  @override
  String get kycApprovedBody =>
      'Votre identité est vérifiée. Vous pouvez publier des trajets et transporter des colis.';

  @override
  String get kycRejectedBody =>
      'Nous n’avons pas pu vérifier vos documents. Vous pouvez les soumettre à nouveau.';

  @override
  String get kycRequiredForJourney =>
      'Faites vérifier votre identité avant de publier un trajet.';

  @override
  String get discoveryTravelersTitle => 'Voyageurs pour ce colis';

  @override
  String get discoveryEmptyRequestsTitle => 'Aucun colis pour le moment';

  @override
  String get discoveryEmptyRequestsBody =>
      'Rien ne correspond à votre trajet pour le moment. Nous vous préviendrons dès que ce sera le cas.';

  @override
  String get findTravelersRouteFitExcellent => 'Itinéraire idéal';

  @override
  String get findTravelersRouteFitGood => 'Bon itinéraire';

  @override
  String get findTravelersRouteFitCompatible => 'Itinéraire compatible';

  @override
  String get findTravelersTimingComfortable => 'Arrive largement à temps';

  @override
  String get findTravelersTimingFits => 'Respecte votre délai de livraison';

  @override
  String get findTravelersNewTraveller => 'Nouveau';

  @override
  String get findTravelersIneligibleAwaitingDeposit =>
      'Payez pour publier cette demande. Les voyageurs ne peuvent pas encore la voir.';

  @override
  String get findTravelersIneligibleAlreadyMatched =>
      'Ce colis a déjà un voyageur.';

  @override
  String get findTravelersIneligibleClosed => 'Cette demande est clôturée.';

  @override
  String get findTravelersIneligibleInProgress => 'Ce colis est déjà en route.';

  @override
  String get findTravelersDirectLeg => 'Transporté en un seul tronçon';

  @override
  String get findTravelersWholeTripMatches =>
      'Tout ce trajet correspond à votre itinéraire';

  @override
  String get findTravelersIdentityVerified => 'Identité vérifiée';

  @override
  String get findTravelersFlightProofApproved => 'Billet d’avion vérifié';

  @override
  String get findTravelersSortBestMatch => 'Le plus adapté';

  @override
  String get findTravelersSortSoonest => 'Trajet le plus proche';

  @override
  String get findTravelersShowMore => 'Afficher plus de voyageurs';

  @override
  String findTravelersStop(String city, String iata) {
    return '$city · $iata';
  }

  @override
  String findTravelersTransfers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count correspondances',
      one: '1 correspondance',
    );
    return '$_temp0';
  }

  @override
  String findTravelersPicksUpIn(String place) {
    return 'Récupération à $place';
  }

  @override
  String findTravelersArrivesIn(String place) {
    return 'Arrivée à $place';
  }

  @override
  String findTravelersArrivesBeforeDeadline(String arrival, String deadline) {
    return 'Arrive le $arrival, avant votre échéance du $deadline';
  }

  @override
  String findTravelersHasRoomFor(String weight) {
    return 'Peut prendre $weight kg';
  }

  @override
  String findTravelersDeliveries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count livraisons',
      one: '1 livraison',
      zero: 'Aucune livraison',
    );
    return '$_temp0';
  }

  @override
  String get discoveryDetourSmall => 'Détour minime';

  @override
  String get discoveryDetourModerate => 'Petit détour';

  @override
  String get discoveryDetourLarge => 'Détour notable';

  @override
  String get offerProposeTitle => 'Demande de transport';

  @override
  String offerLoweredBoost(String amount) {
    return 'L’expéditeur a réduit le Boost. Votre nouveau total est de $amount.';
  }

  @override
  String get offerTravelerMustConfirm =>
      'Le voyageur doit d’abord confirmer le nouveau total.';

  @override
  String get offerAccept => 'Accepter';

  @override
  String get offerDecline => 'Refuser';

  @override
  String get offerWithdraw => 'Retirer la demande';

  @override
  String get offerAwaitingYou => 'À vous de jouer';

  @override
  String get offerStatusPending => 'En attente';

  @override
  String get offerStatusAccepted => 'Acceptée';

  @override
  String get offerStatusDeclined => 'Refusée';

  @override
  String get offerStatusWithdrawn => 'Retirée';

  @override
  String get offerStatusExpired => 'Expirée';

  @override
  String get offerDeclineConfirmTitle => 'Refuser cette demande ?';

  @override
  String get offerDeclineConfirmBody =>
      'L’autre partie sera prévenue. Ce colis se ferme pour ce trajet.';

  @override
  String get offerAcceptTravelerBody =>
      'Paiement 48 h après la livraison. Vous pourrez lui écrire après avoir dit oui.';

  @override
  String offerAcceptTravelerConfirmTitle(String amount) {
    return 'Recevoir $amount pour cette livraison ?';
  }

  @override
  String get offerPayoutCurrencyTitle => 'Choisissez votre devise de paiement';

  @override
  String get offerPayoutCurrencyTraveler =>
      'Avant d’accepter, choisissez la devise que vous voulez recevoir. Vos coordonnées bancaires peuvent attendre.';

  @override
  String get offerChoosePayoutCurrency => 'Choisir la devise de versement';

  @override
  String get offerCannotAcceptTitle =>
      'Cette offre ne peut pas encore être acceptée';

  @override
  String get offerDepositRouteTraveler =>
      'Wassla ne peut pas vous payer pour ce colis avec votre choix de versement actuel : cette offre ne peut donc pas encore être acceptée. Vérifiez vos moyens de versement ou regardez d’autres colis.';

  @override
  String get offerPaymentsPaused =>
      'L’acceptation des offres est suspendue pendant la mise en place des paiements. Réessayez plus tard.';

  @override
  String get offerNoLongerFits =>
      'Le colis ou le trajet a changé, et ils ne correspondent plus.';

  @override
  String get offerEmptyTitle => 'Aucune demande pour le moment';

  @override
  String get offerEmptyBody => 'Une demande de transport s’affichera ici.';

  @override
  String get paymentTitle => 'Paiement';

  @override
  String get paymentChooseProvider => 'Comment souhaitez-vous payer ?';

  @override
  String get paymentProviderStripe => 'Carte, en euros';

  @override
  String get paymentProviderStripeSubtitle =>
      'Visa, Mastercard et autres cartes';

  @override
  String get paymentProviderChargily => 'Carte CIB ou Edahabia, en dinars';

  @override
  String get paymentProviderChargilySubtitle =>
      'Cartes algériennes — CIB et Edahabia';

  @override
  String get paymentProviderUnavailable => 'Indisponible pour le moment';

  @override
  String get paymentProviderNotConfigured => 'Pas encore disponible';

  @override
  String get paymentProviderDisabled => 'Temporairement désactivé';

  @override
  String get paymentProviderConfigurationInvalid => 'Pas encore prêt';

  @override
  String get paymentProviderAmountTooSmall =>
      'Inférieur au minimum de ce moyen de paiement';

  @override
  String get paymentCheckoutFailedTitle => 'Impossible de démarrer ce paiement';

  @override
  String get paymentCheckoutFailedBody =>
      'Le prestataire de paiement a refusé d’ouvrir la page de paiement. Rien n’a été débité. Essayez l’autre moyen, ou revenez dans un instant.';

  @override
  String paymentRailEquivalent(String amount) {
    return 'Équivaut à $amount';
  }

  @override
  String paymentRailRate(String rate) {
    return '1 € = $rate DA';
  }

  @override
  String get paymentRailRateLocked =>
      'Le taux est fixé au moment où vous démarrez le paiement. Le prix de la livraison reste en euros.';

  @override
  String a11yPaymentRailCharge(String provider, String amount) {
    return '$provider, débite $amount';
  }

  @override
  String get paymentNoProvidersTitle => 'Aucun moyen de paiement disponible';

  @override
  String get paymentNoProvidersBody =>
      'Le paiement est temporairement indisponible. Rien n’a été débité et votre livraison n’est pas affectée.';

  @override
  String paymentPayAction(String amount) {
    return 'Payer $amount';
  }

  @override
  String get paymentOpeningProvider => 'Ouverture du paiement sécurisé…';

  @override
  String get paymentFailedTitle => 'Le paiement n’a pas abouti';

  @override
  String get paymentFailedBody => 'Rien n’a été débité. Vous pouvez réessayer.';

  @override
  String get paymentStatusRequired => 'Paiement requis';

  @override
  String get paymentStatusPaid => 'Payé';

  @override
  String get paymentStatusRefundPending => 'Remboursement en cours';

  @override
  String get paymentStatusPartiallyRefunded => 'Partiellement remboursé';

  @override
  String get paymentStatusRefunded => 'Remboursé';

  @override
  String get paymentRedirectNotProof =>
      'Nous confirmons chaque paiement auprès du prestataire avant de le marquer comme payé.';

  @override
  String get guestPayTitle => 'Demande de paiement';

  @override
  String get guestPayAsked => 'On vous demande de payer';

  @override
  String get guestPayWith => 'Payer par';

  @override
  String get guestPayNoAccount => 'Aucun compte n’est nécessaire.';

  @override
  String get guestPayPaidTitle => 'C’est déjà payé';

  @override
  String get guestPayPaidBody =>
      'Vous n’avez plus rien à faire. Vous pouvez fermer cette page.';

  @override
  String get guestPayLessThanHour => 'moins d’une heure';

  @override
  String guestPayHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count heures',
      one: '1 heure',
    );
    return '$_temp0';
  }

  @override
  String guestPayDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count jours',
      one: '1 jour',
    );
    return '$_temp0';
  }

  @override
  String guestPayValidFor(String duration) {
    return 'Ce lien fonctionne encore $duration.';
  }

  @override
  String get guestPayPayerEmail => 'E-mail pour votre reçu';

  @override
  String get guestPayPayerEmailHelp =>
      'Sert aussi en cas de remboursement. Aucun compte n’est créé.';

  @override
  String get guestPayInvalidTitle => 'Ce lien n’est plus actif';

  @override
  String get guestPayInvalidBody =>
      'Il a peut-être expiré ou été désactivé par la personne qui l’a envoyé. Si un paiement est encore nécessaire, demandez-lui un nouveau lien.';

  @override
  String get recipientTitle => 'Qui reçoit le colis ?';

  @override
  String get recipientName => 'Nom';

  @override
  String get recipientEmail => 'E-mail';

  @override
  String get recipientEmailUnavailable =>
      'Cette adresse e-mail ne peut pas être utilisée. Saisissez une autre adresse pour le destinataire.';

  @override
  String get recipientEmailConflictAfterPickup =>
      'Cette adresse e-mail ne peut pas être utilisée. Contactez l’assistance pour la modifier.';

  @override
  String get recipientLanguage => 'Langue';

  @override
  String get recipientPhone => 'Téléphone (facultatif)';

  @override
  String get recipientNote => 'Note pour le destinataire (facultatif)';

  @override
  String get recipientSave => 'Enregistrer';

  @override
  String get recipientSaved => 'Destinataire enregistré';

  @override
  String get recipientRequiredBody =>
      'Ajoutez le destinataire pour obtenir votre code de remise.';

  @override
  String get recipientRecordedForTraveler =>
      'L’expéditeur a fourni les coordonnées du destinataire.';

  @override
  String get pickupSenderReveal => 'Afficher mon code';

  @override
  String get pickupSenderWarning => 'N’envoyez jamais ce code par message';

  @override
  String get pickupTravelerExplainer =>
      'Demandez à l’expéditeur son code de remise lorsqu’il vous confie le colis.';

  @override
  String get pickupCodeLabel => 'Code de remise';

  @override
  String get pickupConfirmAction => 'Confirmer la récupération';

  @override
  String get pickupConfirmedTitle => 'Remise confirmée';

  @override
  String get pickupConfirmedBody => 'Vous transportez maintenant ce colis.';

  @override
  String get pickupAwaitingTitle => 'En attente de la remise';

  @override
  String get pickupAwaitingSenderBody =>
      'Le voyageur vous demandera votre code de remise lors de votre rencontre.';

  @override
  String get pickupAwaitingTravelerBody =>
      'Rencontrez l’expéditeur et demandez-lui son code de remise.';

  @override
  String get deliveryTravelerExplainer =>
      'Laissez le destinataire vérifier le colis, saisissez son code, puis remettez-le.';

  @override
  String get deliveryCodeLabel => 'Code de livraison';

  @override
  String get deliveryConfirmAction => 'Confirmer la livraison';

  @override
  String get deliveryConfirmedTitle => 'Livraison confirmée';

  @override
  String get deliveryConfirmedTravelerBody =>
      'Merci. Votre versement est en cours de préparation.';

  @override
  String get deliveryConfirmedSenderBody =>
      'Votre colis est arrivé. Votre paiement reste protégé encore un peu.';

  @override
  String get deliverySenderTitle => 'Code de livraison';

  @override
  String get deliveryCodeLockedBody =>
      'Par sécurité, le code de livraison reste verrouillé pendant 30 minutes après la remise. Le destinataire n’a pas encore reçu d’e-mail non plus.';

  @override
  String get deliveryCodeLockedWhy => 'Pourquoi cette attente ?';

  @override
  String get deliveryCodeLockedWhyBody =>
      'Cette pause empêche qu’un code soit transmis au même moment que le colis. C’est ce qui empêche qu’une livraison soit marquée terminée avant d’avoir réellement eu lieu.';

  @override
  String deliveryCodeSentToRecipient(String recipient) {
    return 'Nous avons envoyé le code par e-mail à $recipient.';
  }

  @override
  String get deliveryCodeReveal => 'Afficher le code de livraison';

  @override
  String get deliveryCodeSenderWarning =>
      'Donnez-le uniquement au destinataire, jamais au voyageur.';

  @override
  String get deliveryCodeTravelerNever =>
      'Seul le destinataire a ce code. Demandez-le-lui en personne après qu’il a vérifié le colis.';

  @override
  String codeAttemptsRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tentatives restantes',
      one: '1 tentative restante',
    );
    return '$_temp0';
  }

  @override
  String get codeIncorrect =>
      'Ce code n’est pas correct. Vérifiez-le et réessayez.';

  @override
  String get codeLockedTitle => 'Trop de tentatives incorrectes';

  @override
  String codeLockedBody(String when) {
    return 'Réessayez à $when. En cas de blocage, demandez à l’expéditeur d’émettre un nouveau code.';
  }

  @override
  String get codeRotate => 'Obtenir un nouveau code';

  @override
  String get codeRotated => 'Nouveau code émis. L’ancien ne fonctionne plus.';

  @override
  String get codeRotateConfirmTitle => 'Émettre un nouveau code ?';

  @override
  String get codeRotateConfirmBody =>
      'Le code que vous avez déjà partagé cessera de fonctionner immédiatement.';

  @override
  String get codeNotAvailableYet =>
      'Ce code n’est pas encore disponible. Attendez la fin de la période de sécurité, puis réessayez.';

  @override
  String get protectionTitle => 'Paiement protégé';

  @override
  String protectionSenderBody(String when) {
    return 'Votre paiement est conservé jusqu’au $when. En cas de problème avec la livraison, ouvrez un litige avant cette date.';
  }

  @override
  String protectionTravelerBody(String when) {
    return 'Livré. Votre versement est débloqué après le $when, une fois la période de protection terminée.';
  }

  @override
  String get protectionEnded => 'Période de protection terminée';

  @override
  String get protectionExplainerBody =>
      'Les fonds sont conservés jusqu’à la confirmation de la livraison et pendant la période de protection de 48 heures. Wassla ne les débloque qu’à la fin de cette période si aucun litige n’est ouvert.';

  @override
  String get payoutTitle => 'Versement';

  @override
  String get payoutStatusNotEligible => 'Pas encore';

  @override
  String get payoutStatusEligible => 'Prêt';

  @override
  String get payoutStatusScheduled => 'Programmé';

  @override
  String get payoutStatusProcessing => 'En cours';

  @override
  String get payoutStatusPaid => 'Payé';

  @override
  String get payoutStatusFailed => 'Échoué';

  @override
  String get payoutStatusCancelled => 'Annulé';

  @override
  String get payoutStatusFrozen => 'En attente';

  @override
  String get payoutFrozenBody =>
      'Un litige est ouvert sur cette livraison, le versement est donc gelé jusqu’à sa résolution.';

  @override
  String get payoutEmptyTitle => 'Aucun versement pour le moment';

  @override
  String get payoutEmptyBody =>
      'Terminez une livraison et vos gains apparaîtront ici.';

  @override
  String get disputeOpenTitle => 'Que s’est-il passé ?';

  @override
  String get disputeReasonNotDelivered => 'Il n’est jamais arrivé';

  @override
  String get disputeReasonDamaged => 'Il est abîmé';

  @override
  String get disputeReasonWrongItem => 'Ce n’est pas le bon colis';

  @override
  String get disputeReasonLate => 'Il est arrivé trop tard';

  @override
  String disputeReasonNoShow(String name) {
    return '$name n’est pas venu';
  }

  @override
  String get disputeReasonPayment => 'Un problème d’argent';

  @override
  String disputeStopsMoneyTitle(String name) {
    return 'Paiement en pause pour $name';
  }

  @override
  String disputeOpenNoticeSender(String name) {
    return 'Le paiement est en pause pendant l’examen. Wassla peut lire votre discussion avec $name tant que le litige est ouvert. Le remboursement n’est pas garanti.';
  }

  @override
  String get disputeCheckingTitle => 'Nous vérifions';

  @override
  String get disputeWaitingProofTitle => 'Envoyez-nous plus de preuves';

  @override
  String get disputeStageYouTold => 'Vous nous prévenez';

  @override
  String disputeStageOtherTold(String name) {
    return '$name nous a prévenus';
  }

  @override
  String get disputeStageOpened => 'Ouvert';

  @override
  String get disputeStageWeCheck => 'Nous vérifions';

  @override
  String get disputeStageWeDecide => 'Nous décidons';

  @override
  String disputeStaysWithUs(String amount) {
    return 'Vos $amount restent avec nous';
  }

  @override
  String get disputeStaysWithUsBody =>
      'Personne n’est payé avant notre décision. Le remboursement n’est pas garanti.';

  @override
  String get disputeWhatYouSent => 'Ce que vous avez envoyé';

  @override
  String get disputeWhatBothSent => 'Ce que vous avez envoyé tous les deux';

  @override
  String get disputeAddFewWords => 'Ajouter quelques mots';

  @override
  String disputeDetailsRowSubtitle(String reference) {
    return 'Dossier $reference, dates, historique';
  }

  @override
  String disputeDetailsDecidedRowSubtitle(String reference) {
    return 'Dossier $reference, photos, historique';
  }

  @override
  String get disputeDecidedRefundSenderTitle => 'Tout vous est remboursé';

  @override
  String get disputeDecidedRefundTravelerTitle => 'L’expéditeur est remboursé';

  @override
  String disputeDecidedTravelerPaidSenderTitle(String name) {
    return 'Nous avons payé $name';
  }

  @override
  String get disputeDecidedTravelerPaidTravelerTitle =>
      'Vous recevez tout votre paiement';

  @override
  String get disputeDecidedSplitSenderTitle => 'Une partie vous est remboursée';

  @override
  String get disputeDecidedSplitTravelerTitle => 'Vous recevez une partie';

  @override
  String disputeFromName(String parcel, String name) {
    return '$parcel, avec $name';
  }

  @override
  String disputeOfYouPaid(String amount) {
    return 'sur les $amount payés';
  }

  @override
  String disputeInsteadOf(String amount) {
    return 'au lieu de $amount';
  }

  @override
  String get disputeWhyLabel => 'Pourquoi';

  @override
  String get disputeBackHowPaidTitle => 'Remboursé par le même moyen';

  @override
  String get disputeDecisionNotReceiptShort =>
      'C’est notre décision, pas la preuve que l’argent est arrivé. Vérifiez votre moyen de paiement.';

  @override
  String get disputeNoRefundSentTitle => 'Aucun remboursement envoyé';

  @override
  String get disputeNoPayoutSentTitle => 'Aucun paiement pour cette livraison';

  @override
  String get disputeSentLikeOtherPayTitle =>
      'Envoyé comme vos autres paiements';

  @override
  String get disputeFollowInYourMoney => 'Suivez-le dans Votre argent';

  @override
  String get disputeSeeDelivery => 'Voir la livraison';

  @override
  String get disputeDescription => 'Racontez-nous';

  @override
  String get disputeDescriptionHint =>
      'Ce que vous attendiez, et ce qui s’est réellement passé';

  @override
  String get disputeSubmit => 'Ensuite : les photos';

  @override
  String get disputeStatusOpen => 'Ouvert';

  @override
  String get disputeStatusAwaitingEvidence => 'En attente de preuves';

  @override
  String get disputeStatusUnderReview => 'En cours d’examen';

  @override
  String get disputeStatusResolved => 'Résolu';

  @override
  String get disputeStatusClosed => 'Clôturé';

  @override
  String get disputeEvidenceTitle => 'Preuves';

  @override
  String get disputeAddPhoto => 'Ajouter une photo';

  @override
  String get disputeAddNote => 'Ajouter une note';

  @override
  String disputeUploading(int percent) {
    return 'Téléversement… $percent %';
  }

  @override
  String disputeFileTooLarge(String limit) {
    return 'Ce fichier est trop volumineux. La limite est de $limit.';
  }

  @override
  String get disputeFileTypeNotAllowed =>
      'Choisissez une photo au format JPEG, PNG ou WebP.';

  @override
  String get disputeEvidenceLimitReached =>
      'Vous avez ajouté le nombre maximal d’éléments.';

  @override
  String get disputeResolutionTitle => 'Décision';

  @override
  String get disputeResolutionRefunded =>
      'Remboursement décidé pour l’expéditeur';

  @override
  String get disputeResolutionTravelerPaid =>
      'Versement décidé pour le voyageur';

  @override
  String get disputeResolutionPartial => 'Partagé entre les deux parties';

  @override
  String get disputeWindowClosedTitle => 'La période de litige est terminée';

  @override
  String get disputeWindowClosedBody =>
      'Les litiges peuvent être ouverts pendant 48 heures après la livraison.';

  @override
  String get cancelTitle => 'Annuler cette livraison ?';

  @override
  String get cancelConfirmAction => 'Annuler la livraison';

  @override
  String get cancelKeepAction => 'Conserver';

  @override
  String get cancelYouGetBack => 'Vous récupérez';

  @override
  String cancelNotRefundedTitle(String amount) {
    return '$amount non remboursés';
  }

  @override
  String cancelLateReason(String name) {
    return 'La remise est proche. Cela couvre le temps pris par $name et le service de Wassla.';
  }

  @override
  String cancelFreeUntil(String deadline) {
    return 'Gratuit jusqu’au $deadline';
  }

  @override
  String get cancelFullRefund => 'Vous recevrez un remboursement intégral.';

  @override
  String get cancelWithCompensation =>
      'Comme la remise est proche, une partie de votre paiement n’est pas remboursée. Elle couvre le temps du voyageur et le service de Wassla.';

  @override
  String get cancelNotAllowedTitle => 'Ceci ne peut pas être annulé ici';

  @override
  String get cancelAfterPickupBody =>
      'Le colis a déjà été récupéré. En cas de problème, ouvrez plutôt un litige.';

  @override
  String get cancelOutcomeTitle => 'Ce qui se passe';

  @override
  String get cancelCancelledTitle => 'Annulé';

  @override
  String get cancelRefundOnWay => 'Votre remboursement est en cours.';

  @override
  String get ratingTitle => 'Comment s’est passée votre expérience ?';

  @override
  String ratingHowWas(String name) {
    return 'Comment était $name ?';
  }

  @override
  String ratingBlindNoteNamed(String name) {
    return '$name le verra quand vous aurez tous les deux laissé un avis, ou à la fin du délai.';
  }

  @override
  String get ratingSenderPrompt => 'Évaluer le voyageur';

  @override
  String get ratingTravelerPrompt => 'Évaluer l’expéditeur';

  @override
  String ratingScoreLabel(int score) {
    return '$score sur 5';
  }

  @override
  String get ratingTagsLabel => 'Qu’avez-vous retenu ?';

  @override
  String get ratingTagCommunication => 'Bonne communication';

  @override
  String get ratingTagPunctual => 'À l’heure';

  @override
  String get ratingTagCarefulHandling => 'Colis traité avec soin';

  @override
  String get ratingTagClearInstructions => 'Consignes claires';

  @override
  String get ratingTagFriendly => 'Sympathique';

  @override
  String get ratingTagLate => 'En retard';

  @override
  String get ratingTagPoorCommunication => 'Communication difficile';

  @override
  String get ratingTagDamaged => 'Colis endommagé';

  @override
  String get ratingCommentLabel => 'Autre chose ? (facultatif)';

  @override
  String get ratingSubmit => 'Envoyer mon avis';

  @override
  String get ratingWaitingForOther =>
      'Votre évaluation est enregistrée. Vous verrez la leur une fois qu’ils vous auront aussi évalué.';

  @override
  String get ratingHiddenUntilBoth =>
      'Masqué tant que vous n’avez pas tous les deux évalué';

  @override
  String get ratingWindowClosed => 'La période d’évaluation est terminée.';

  @override
  String get ratingEmptyTitle => 'Aucune évaluation pour le moment';

  @override
  String get ratingEmptyBody =>
      'Les évaluations apparaissent une fois la livraison terminée.';

  @override
  String get boostExplainer =>
      'Votre colis est vu en premier par les voyageurs.';

  @override
  String get chatTitle => 'Messages';

  @override
  String get chatEmptyTitle => 'Aucune conversation';

  @override
  String get chatEmptyBody => 'Le chat s’ouvre une fois la livraison payée.';

  @override
  String get chatThreadEmptyTitle => 'Dites bonjour';

  @override
  String get chatThreadEmptyBody =>
      'Convenez d’un lieu et d’une heure de rendez-vous.';

  @override
  String get chatComposerHint => 'Écrivez un message';

  @override
  String get chatSend => 'Envoyer';

  @override
  String get chatSending => 'Envoi en cours…';

  @override
  String get chatClosedTitle => 'Cette conversation est close';

  @override
  String get chatClosedBody =>
      'Vous pouvez toujours la consulter, mais l’envoi de nouveaux messages n’est plus possible.';

  @override
  String get chatUnavailableTitle => 'Le chat n’est pas encore disponible';

  @override
  String get chatUnavailableBody =>
      'Le chat s’ouvre pour cette livraison une fois le paiement confirmé.';

  @override
  String get chatNeverShareCodes => 'N’envoyez jamais de code secret ici.';

  @override
  String get chatAddPhoto => 'Ajouter une photo';

  @override
  String get chatPhotoSheetTitle => 'Envoyer une photo';

  @override
  String get chatPhotoTake => 'Prendre une photo';

  @override
  String get chatPhotoChoose => 'Choisir dans vos photos';

  @override
  String get chatPhotoLimitHint => 'Jusqu’à 5 à la fois';

  @override
  String chatPhotoPreviewTo(String name) {
    return 'À $name';
  }

  @override
  String get chatPhotoCaptionHint => 'Ajouter quelques mots';

  @override
  String get chatPhotoRemove => 'Retirer la photo';

  @override
  String get chatPhotoAddMore => 'Ajouter d’autres photos';

  @override
  String get chatPhotoExpired => 'Cette photo n’est plus disponible';

  @override
  String get chatPhotoTapToReload => 'Appuyez pour recharger';

  @override
  String get chatPhotoLastMessage => 'Photo';

  @override
  String chatPhotoFrom(String name, String time) {
    return 'Photo de $name, $time';
  }

  @override
  String chatPhotoMine(String time) {
    return 'Votre photo, $time';
  }

  @override
  String chatPhotoFromNoTime(String name) {
    return 'Photo de $name';
  }

  @override
  String get chatPhotoMineNoTime => 'Votre photo';

  @override
  String get chatPhotoCloseViewer => 'Fermer la photo';

  @override
  String get chatPhotoInvalid =>
      'Cette photo n’a pas pu être envoyée. Choisissez-en une autre.';

  @override
  String get chatMessageNotSent => 'Non envoyé, mais toujours ici.';

  @override
  String get chatTryAgain => 'Réessayer';

  @override
  String get chatDeletePending => 'Supprimer';

  @override
  String get chatOfflineBanner =>
      'Pas de connexion Internet. Vos messages seront envoyés dès votre retour en ligne.';

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get notificationsMarkAllRead => 'Tout marquer comme lu';

  @override
  String get notificationsEmptyTitle => 'Rien de nouveau';

  @override
  String get notificationsEmptyBody =>
      'Les offres, paiements et mises à jour de livraison apparaissent ici.';

  @override
  String get profileTitle => 'Profil';

  @override
  String get profilePhotoTitle => 'Photo de profil';

  @override
  String get profilePhotoHelpEmpty =>
      'Ajoutez une photo pour qu’on vous reconnaisse. C’est facultatif. Toute personne qui voit votre prénom voit aussi votre photo, les visiteurs compris.';

  @override
  String get profilePhotoHelpActive =>
      'Toute personne qui voit votre prénom voit aussi cette photo, les visiteurs compris.';

  @override
  String get profilePhotoTake => 'Prendre une photo';

  @override
  String get profilePhotoChoose => 'Choisir dans la photothèque';

  @override
  String get profilePhotoRemove => 'Retirer la photo';

  @override
  String get profilePhotoView => 'Voir la photo';

  @override
  String get profilePhotoUploading => 'Envoi de votre photo…';

  @override
  String get profilePhotoUpdated => 'Photo mise à jour';

  @override
  String get profilePhotoRemoved => 'Photo retirée';

  @override
  String get profilePhotoRemoveTitle => 'Retirer votre photo ?';

  @override
  String get profilePhotoRemoveBody =>
      'Vos initiales s’afficheront à la place. Vous pourrez ajouter une nouvelle photo à tout moment.';

  @override
  String get profilePhotoWassla => 'Wassla a retiré votre photo';

  @override
  String get profilePhotoWasslaBody =>
      'Elle ne respectait pas nos règles. Vous pouvez ajouter une autre photo.';

  @override
  String profilePhotoWasslaReason(String reason) {
    return 'Motif : $reason';
  }

  @override
  String get profilePhotoDismiss => 'Fermer';

  @override
  String get profilePhotoTooLarge =>
      'Cette image est trop lourde. Choisissez-en une de moins de 10 Mo.';

  @override
  String get profilePhotoTypeNotAllowed =>
      'Ce type de fichier n’est pas accepté. Utilisez une image JPEG, PNG ou WebP.';

  @override
  String get profilePhotoAccountInactive =>
      'Votre compte ne peut pas ajouter de photo pour le moment. Contactez le support si vous pensez à une erreur.';

  @override
  String get profilePhotoStorageUnavailable =>
      'Le stockage des photos est indisponible. Votre photo est toujours sélectionnée. Réessayez dans un instant.';

  @override
  String get profilePhotoOffline =>
      'Vous êtes hors ligne. Votre photo est toujours sélectionnée. Réessayez une fois connecté.';

  @override
  String get profilePhotoFailed =>
      'Votre photo n’a pas été envoyée. Elle est toujours sélectionnée. Réessayez.';

  @override
  String get profilePhotoChanged =>
      'Votre photo a changé depuis l’ouverture de cette page. Voici la photo actuelle : réessayez pour la remplacer.';

  @override
  String get profilePhotoPickFailed =>
      'Impossible d’ouvrir votre appareil photo ou vos photos. Vérifiez que Wassla y est autorisée dans les réglages de votre appareil.';

  @override
  String get profilePhotoUnreadable =>
      'Impossible de lire cette photo. Choisissez-la de nouveau.';

  @override
  String get photoPickBlocked =>
      'Impossible d’ouvrir votre appareil photo ou vos photos en toute sécurité pour le moment. Réessayez dans un instant.';

  @override
  String get profilePhotoUncertain =>
      'Nous ne pouvons pas être sûrs que cette photo est celle que vous avez choisie, elle n’a donc pas été utilisée. Choisissez-la de nouveau.';

  @override
  String get profilePhotoPrepareFailed =>
      'Impossible de préparer cette photo. Réessayez ou choisissez une autre photo.';

  @override
  String get profilePhotoDiscard => 'Ignorer cette photo';

  @override
  String get profileVerification => 'Vérification d’identité';

  @override
  String get profileNotificationSettings => 'Notifications';

  @override
  String get profileLanguage => 'Langue';

  @override
  String get profileLanguageSystem => 'Langue de l’appareil';

  @override
  String get profileAppLanguage => 'Langue de l’application';

  @override
  String get profileAppLanguageHelp =>
      'Ce que vous lisez dans Wassla. Enregistré sur ce téléphone.';

  @override
  String get profileEmailLanguage => 'Langue des e-mails';

  @override
  String get profileEmailLanguageHelp =>
      'La langue dans laquelle nous vous écrivons : paiements, vérification, livraisons, litiges et sécurité du compte. Enregistrée sur votre compte.';

  @override
  String get profileEmailLanguageSaved => 'Langue des e-mails mise à jour';

  @override
  String get profileTerms => 'Conditions d’utilisation';

  @override
  String get profilePrivacy => 'Politique de confidentialité';

  @override
  String get profileLinkOpenFailed =>
      'Nous n’avons pas pu ouvrir cette page. Vérifiez qu’un navigateur est installé.';

  @override
  String get profileCurrency => 'Devise';

  @override
  String get currencyTitle => 'Votre devise';

  @override
  String get currencyHelp =>
      'Les prix s’affichent dans cette devise. Au départ, nous la choisissons d’après votre téléphone.';

  @override
  String currencyName(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'EUR': 'Euro',
      'AED': 'Dirham des Émirats',
      'USD': 'Dollar américain',
      'GBP': 'Livre sterling',
      'CAD': 'Dollar canadien',
      'CHF': 'Franc suisse',
      'MAD': 'Dirham marocain',
      'SAR': 'Riyal saoudien',
      'QAR': 'Riyal qatari',
      'TRY': 'Livre turque',
      'CNY': 'Yuan chinois',
      'other': '$code',
    });
    return '$_temp0';
  }

  @override
  String get profileAppearance => 'Clair ou sombre';

  @override
  String get profileAppearanceSystem => 'Suivre l’appareil';

  @override
  String get profileAppearanceLight => 'Clair';

  @override
  String get profileAppearanceDark => 'Sombre';

  @override
  String get profileEmailVerified => 'E-mail vérifié';

  @override
  String get profileEmailUnverified => 'E-mail non vérifié';

  @override
  String profileMemberSince(String date) {
    return 'Sur Wassla depuis $date';
  }

  @override
  String profileVersion(String version) {
    return 'Version $version';
  }

  @override
  String get locationSearchTitle => 'Choisir un lieu';

  @override
  String get locationSearchHint => 'Rechercher une localité ou un aéroport';

  @override
  String get locationSearchStart =>
      'Saisissez une localité, commune ou un aéroport';

  @override
  String placeTierWilaya(String name) {
    return '$name (wilaya)';
  }

  @override
  String placeTierDepartment(String name) {
    return '$name (département)';
  }

  @override
  String placeTierRegion(String name) {
    return '$name (région)';
  }

  @override
  String placeTierProvince(String name) {
    return '$name (province)';
  }

  @override
  String placeTierAutonomousCommunity(String name) {
    return '$name (communauté autonome)';
  }

  @override
  String placeTierState(String name) {
    return '$name (Land)';
  }

  @override
  String placeTierDistrict(String name) {
    return '$name (district)';
  }

  @override
  String get locationTypeAirport => 'Aéroport';

  @override
  String locationAirportServesPlace(String place) {
    return 'Dessert $place';
  }

  @override
  String locationAirportNearPlace(String place) {
    return 'Près de $place';
  }

  @override
  String locationAirportNearbyDistance(String distance) {
    return 'Aéroport à proximité · $distance km';
  }

  @override
  String get locationHiddenUntilFunded =>
      'Adresse exacte disponible après paiement';

  @override
  String get locationSearchEmptyTitle => 'Aucun résultat';

  @override
  String get countryNameAlgeria => 'Algérie';

  @override
  String get countryNameFrance => 'France';

  @override
  String get countryNameSpain => 'Espagne';

  @override
  String get countryNameGermany => 'Allemagne';

  @override
  String get countryNameUnitedKingdom => 'Royaume-Uni';

  @override
  String get countryNamePortugal => 'Portugal';

  @override
  String get countryNameTurkiye => 'Turquie';

  @override
  String get countryNameUnitedArabEmirates => 'Émirats arabes unis';

  @override
  String get countryNameChina => 'Chine';

  @override
  String get countryNameQatar => 'Qatar';

  @override
  String get countryNameSaudiArabia => 'Arabie saoudite';

  @override
  String get countryNameCanada => 'Canada';

  @override
  String get countryNameUnitedStates => 'États-Unis';

  @override
  String get countryNameMorocco => 'Maroc';

  @override
  String get countryNameTunisia => 'Tunisie';

  @override
  String get countryNameBelgium => 'Belgique';

  @override
  String get countryNameNetherlands => 'Pays-Bas';

  @override
  String get countryNameItaly => 'Italie';

  @override
  String get countryNameSwitzerland => 'Suisse';

  @override
  String get locationCountryQuestion => 'Quel pays ?';

  @override
  String get locationChangeCountry => 'Changer';

  @override
  String get locationCountriesUnavailable =>
      'Aucun pays n’est disponible pour le moment.';

  @override
  String get locationSelectCountryBody =>
      'Choisissez un pays ci-dessus, puis cherchez la ville, la commune ou l’aéroport.';

  @override
  String get locationSearchReadyTitle => 'Prêt quand vous l’êtes';

  @override
  String get locationSearchHintAirports => 'Rechercher un aéroport';

  @override
  String get locationSearchStartAirports =>
      'Saisissez le nom d’un aéroport ou son code à trois lettres.';

  @override
  String get locationAirportsOnly =>
      'Ce segment se fait en avion : seuls les aéroports sont proposés.';

  @override
  String locationAirportsForCity(String city) {
    return 'Aéroports de $city';
  }

  @override
  String locationNoAirportsForCity(String city) {
    return 'Aucun aéroport trouvé pour $city. Cherchez le plus proche.';
  }

  @override
  String get locationCurrentSelection => 'Sélection actuelle';

  @override
  String locationSearchNoMatch(String query) {
    return 'Rien ici ne correspond à « $query ». Vérifiez l’orthographe, ou essayez la ville importante la plus proche.';
  }

  @override
  String locationSearchNoMatchAirports(String query) {
    return 'Aucun aéroport ici ne correspond à « $query ». Essayez le nom de la ville, ou le code à trois lettres.';
  }

  @override
  String get timelineTitle => 'Progression';

  @override
  String get timelineDone => 'Terminé';

  @override
  String get a11yStatusPrefix => 'Statut';

  @override
  String get a11yMoneyAmount => 'Montant';

  @override
  String get a11yRequiredField => 'Obligatoire';

  @override
  String get a11yCloseSheet => 'Fermer';

  @override
  String get a11yLoadingContent => 'Chargement du contenu';

  @override
  String get a11ySelected => 'Sélectionné';

  @override
  String get a11yNotSelected => 'Non sélectionné';

  @override
  String get a11yExpandSection => 'Développer';

  @override
  String get a11yCollapseSection => 'Réduire';

  @override
  String get disputeCategoryNotDelivered => 'Jamais arrivé';

  @override
  String get disputeCategoryDamaged => 'Arrivé endommagé';

  @override
  String get disputeCategoryWrongItem => 'Mauvais article';

  @override
  String get disputeCategoryLate => 'Arrivé trop tard';

  @override
  String get disputeCategoryNotAsDescribed =>
      'Le colis n’est pas ce qui était décrit';

  @override
  String get disputeCategoryNoShow => 'L’autre personne ne s’est pas présentée';

  @override
  String get disputeCategorySenderNoShow =>
      'L’expéditeur ne s’est pas présenté';

  @override
  String get disputeCategoryPayment => 'Il y a un problème avec l’argent';

  @override
  String get disputeCategoryOther => 'Autre chose';

  @override
  String unitWeightKg(String value) {
    return '$value kg';
  }

  @override
  String unitDimensions(String length, String width, String height) {
    return '$length × $width × $height cm';
  }

  @override
  String unitCapacityKg(String value) {
    return '$value kg disponibles';
  }

  @override
  String unitDurationH(int hours) {
    return '$hours h';
  }

  @override
  String unitDurationHm(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String unitDurationM(int minutes) {
    return '$minutes min';
  }

  @override
  String distanceUnder(String max) {
    return 'Moins de $max km';
  }

  @override
  String distanceBetween(String min, String max) {
    return '$min–$max km';
  }

  @override
  String distanceOver(String min) {
    return 'Plus de $min km';
  }

  @override
  String get homeVerifyIdentityTitle => 'Vérifiez votre identité';

  @override
  String get homeVerifyIdentityBody =>
      'Les voyageurs doivent être vérifiés avant qu’un trajet puisse être publié.';

  @override
  String get homeAttentionOfferAwaiting => 'Une offre attend votre réponse';

  @override
  String journeyLegCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count étapes',
      one: '1 étape',
    );
    return '$_temp0';
  }

  @override
  String journeyProofNeeded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count billets à vérifier',
      one: '1 billet à vérifier',
    );
    return '$_temp0';
  }

  @override
  String get onboardingGetStarted => 'Créer un compte';

  @override
  String onboardingPageOf(int current, int total) {
    return 'Page $current sur $total';
  }

  @override
  String get authInvalidCredentials => 'E-mail ou mot de passe incorrect';

  @override
  String get authShowPassword => 'Afficher le mot de passe';

  @override
  String get authHidePassword => 'Masquer le mot de passe';

  @override
  String get authPhone => 'Téléphone';

  @override
  String get authResetCodeSent =>
      'Si cette adresse est associée à un compte, nous lui avons envoyé un code à six chiffres.';

  @override
  String get authChallengeTitle => 'Consultez vos e-mails';

  @override
  String get authChallengeSignIn =>
      'Si votre adresse et votre mot de passe sont corrects, vous recevrez un code à six chiffres. Si rien n’arrive, revenez en arrière et vérifiez vos informations.';

  @override
  String get authChallengeReset =>
      'Si vos informations de réinitialisation sont correctes, vous recevrez un deuxième code à six chiffres. Saisissez ce nouveau code ici.';

  @override
  String get authChallengeCode => 'Nouveau code reçu par e-mail';

  @override
  String get authChallengeInvalid =>
      'Ce code est incorrect ou a expiré. Réessayez ou demandez un nouveau code.';

  @override
  String get authChallengeWait =>
      'Vous pouvez demander un autre code au bout d’une minute.';

  @override
  String get authResetCodeLabel => 'Code à six chiffres';

  @override
  String get authNewPassword => 'Nouveau mot de passe';

  @override
  String get authResetDone =>
      'Mot de passe modifié. Tous vos appareils ont été déconnectés. Connectez-vous avec le nouveau mot de passe.';

  @override
  String get authSendCode => 'Envoyer le code';

  @override
  String get authResendCode => 'Envoyer un nouveau code';

  @override
  String get authVerifyDone => 'E-mail vérifié';

  @override
  String get authTermsHeadline => 'Une dernière étape';

  @override
  String get authTermsBody =>
      'Pour continuer à utiliser Wassla, confirmez que vous avez 18 ans ou plus et acceptez nos Conditions.';

  @override
  String get authTermsAcceptPrefix => 'J’ai 18 ans ou plus et j’accepte les ';

  @override
  String get authTermsAcceptAnd => ' et la ';

  @override
  String get authTermsAcceptEnd => '.';

  @override
  String get authTermsAccept => 'J’accepte et je continue';

  @override
  String get authTermsRequired =>
      'Cochez la case pour accepter les Conditions.';

  @override
  String get authVerifyNoCode =>
      'Rien reçu ? Vérifiez votre dossier spam, puis demandez un nouveau code. Seul le code du dernier e-mail fonctionne.';

  @override
  String get kycFileTooLarge =>
      'Cette image est trop volumineuse. Chaque photo doit faire moins de 8 Mo.';

  @override
  String get kycFileTypeNotAllowed =>
      'Seules les photos JPEG et PNG sont acceptées.';

  @override
  String get kycUploading => 'Envoi de vos documents…';

  @override
  String get kycSubmitAction => 'Envoyer mes photos';

  @override
  String get kycSubmitted =>
      'Documents reçus. Nous les examinerons prochainement.';

  @override
  String get kycSelfieHelp =>
      'Une photo nette de votre visage, prise maintenant. On la compare à votre document.';

  @override
  String get kycUnavailable =>
      'La vérification est temporairement indisponible. Veuillez réessayer prochainement.';

  @override
  String get chatBlockedPayAction => 'Aller au paiement';

  @override
  String get paymentProviderNewCheckoutsDisabled =>
      'N’accepte pas de nouveaux paiements pour le moment';

  @override
  String get paymentProviderPickAnother =>
      'Essayez un autre moyen de paiement.';

  @override
  String get paymentContinueAction => 'Continuer le paiement';

  @override
  String get paymentWaitingTitle => 'Votre paiement est en attente';

  @override
  String get paymentWaitingBody =>
      'Vous avez commencé ce paiement sans le terminer. Reprenez là où vous en étiez, ou recommencez.';

  @override
  String get paymentOpenFailedTitle =>
      'Nous n’avons pas pu ouvrir la page de paiement';

  @override
  String get paymentOpenFailedBody =>
      'Votre paiement n’a pas été confirmé. Réessayez, ou recommencez avec une nouvelle page de paiement.';

  @override
  String get paymentStartOver => 'Recommencer';

  @override
  String get paymentCopyLink => 'Copier le lien de paiement';

  @override
  String get paymentPayAnotherWay => 'Ou payez autrement';

  @override
  String get paymentCheckAgain => 'Vérifier à nouveau';

  @override
  String get paymentNothingOutstandingTitle => 'Plus rien à payer';

  @override
  String get paymentNothingOutstandingBody => 'Ceci a déjà été réglé.';

  @override
  String get paymentOrderClosedTitle => 'Ceci ne peut plus être payé';

  @override
  String get paymentOrderClosedBody =>
      'Ce paiement a été clôturé ou remboursé, aucun nouveau paiement ne peut donc être ouvert.';

  @override
  String get paymentProofRequiredTitle =>
      'Un justificatif est désormais requis';

  @override
  String get paymentProofRequiredBody =>
      'Le justificatif demandé pour ce colis a changé après sa publication. Annulez ce colis impayé et publiez-le à nouveau avec le justificatif requis.';

  @override
  String get requestReadyUntil => 'Retrait possible jusqu’au';

  @override
  String get requestPickupToday => 'Aujourd’hui';

  @override
  String get requestPickupTomorrow => 'Demain';

  @override
  String get requestPickupNext7 => '7 prochains jours';

  @override
  String get requestPickupChooseDates => 'Choisir les dates';

  @override
  String get requestReadyWindow => 'Créneau de récupération';

  @override
  String get requestReadyWindowHelp =>
      'Le voyageur peut récupérer le colis pendant ce créneau et partir après, s’il peut le livrer à temps.';

  @override
  String get requestDeadlineHelp =>
      'Choisissez une date limite de livraison à la fin du créneau de récupération ou après.';

  @override
  String get requestDeadlineSameDay => 'Le jour même';

  @override
  String get requestDeadlineNextDay => 'Le lendemain';

  @override
  String get requestDeadlineThreeDays => 'Dans 3 jours';

  @override
  String get requestDeadlineChoose => 'Choisir une date';

  @override
  String get requestCategoryDocuments => 'Documents';

  @override
  String get requestCategorySmallBox => 'Boîte';

  @override
  String get requestCategoryElectronics => 'Électronique';

  @override
  String get requestCategoryClothing => 'Vêtements';

  @override
  String get requestCategoryMedicine => 'Médicaments';

  @override
  String get requestCategoryFood => 'Alimentation';

  @override
  String get requestCategoryBeautyCare => 'Beauté et soins';

  @override
  String get requestCategoryOther => 'Autre chose';

  @override
  String get requestReviewTitle => 'Tout est correct ?';

  @override
  String get requestConfirmEmailFirst =>
      'Confirmez votre adresse e-mail avant de publier ce colis. Vous pouvez le faire maintenant, puis continuer ici.';

  @override
  String get requestDraftKept =>
      'Nous avons conservé ce que vous avez saisi la dernière fois.';

  @override
  String get requestPostAction => 'Continuer';

  @override
  String get requestDetailTitle => 'Votre demande';

  @override
  String get requestRouteNotRecorded => 'Trajet non enregistré';

  @override
  String get requestMatchesSection => 'Déjà contactés';

  @override
  String get requestNotPublishedTitle => 'Pas encore publié';

  @override
  String get requestAwaitingDepositNotice =>
      'Les voyageurs le verront après votre paiement.';

  @override
  String get requestFindTravelers => 'Trouver des voyageurs';

  @override
  String get requestCancelAction => 'Annuler ce colis';

  @override
  String get requestCancelConfirmTitle => 'Annuler cette demande ?';

  @override
  String get requestCancelConfirmBody =>
      'Votre colis ne sera plus visible. Vous recevrez un remboursement intégral, y compris tout Boost payé.';

  @override
  String get requestCancelled => 'Demande annulée';

  @override
  String get requestCancelNotCancellableBody =>
      'Un voyageur est déjà associé à cette demande, elle ne peut donc pas être annulée ici.';

  @override
  String get requestCancelViaDealBody =>
      'Cette demande est devenue une livraison. Annulez-la depuis la livraison à la place.';

  @override
  String requestPhotoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos',
      one: '1 photo',
      zero: 'Aucune photo',
    );
    return '$_temp0';
  }

  @override
  String get requestNotFragile => 'Non';

  @override
  String get requestFragileYes => 'Fragile, à manipuler avec précaution';

  @override
  String get requestTargetedNotice =>
      'Vous avez adressé cette demande à un seul voyageur. Personne d’autre ne peut la voir.';

  @override
  String get discoveryProposeBlocked =>
      'Nous n’arrivons pas à déterminer quelle partie de ce trajet correspond à votre colis. Actualisez et réessayez.';

  @override
  String get discoveryViewOffer => 'Voir l’offre';

  @override
  String get discoveryDeclinedChooseAnother =>
      'Ce voyageur a refusé ce colis. Choisissez un autre voyageur.';

  @override
  String get discoveryOfferAlreadyPending =>
      'Vous avez déjà demandé à ce voyageur de transporter ce colis.';

  @override
  String get discoveryLegRangeMoved =>
      'Le trajet de ce voyageur a changé pendant que vous consultiez la page. Nous l’avons actualisé.';

  @override
  String discoveryIncompatibleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Ce voyageur ne correspond plus à votre colis, pour $count raisons.',
      one: 'Ce voyageur ne correspond plus à votre colis, pour 1 raison.',
    );
    return '$_temp0';
  }

  @override
  String get boostCompatibilityNote =>
      'Seuls les voyageurs qui peuvent prendre votre colis le voient. Un Boost n’y change rien.';

  @override
  String get moneyBaseReward => 'Rémunération de base';

  @override
  String get moneyBoostBonus => 'Bonus Boost';

  @override
  String get validationReadyWindowOrder =>
      'Le créneau de récupération doit se terminer après son début';

  @override
  String validationWeightRange(String min, String max) {
    return 'Saisissez un poids entre $min et $max kg';
  }

  @override
  String get dealStepAgreed => 'Conditions convenues';

  @override
  String get dealStepPaid => 'Paiement conservé';

  @override
  String get dealStepRecipient => 'Destinataire ajouté';

  @override
  String get dealStepPickedUp => 'Colis récupéré';

  @override
  String get dealStepDelivered => 'Livré';

  @override
  String get dealStepProtection => 'Paiement protégé';

  @override
  String get dealStepCompleted => 'Terminé';

  @override
  String get dealOpenChat => 'Message';

  @override
  String get dealActionPay => 'Payer maintenant';

  @override
  String get dealActionRecipient => 'Ajouter le destinataire';

  @override
  String get dealActionPickup => 'Remise';

  @override
  String get dealActionDelivery => 'Livraison';

  @override
  String get dealActionDispute => 'Ouvrir un litige';

  @override
  String get dealActionCancel => 'Annuler cette livraison';

  @override
  String get dealActionRate => 'Laisser une évaluation';

  @override
  String dealFundingDeadline(String time) {
    return 'Payez avant le $time ou l’espace sera libéré';
  }

  @override
  String get dealTravelerAwaitingPayment =>
      'En attente du paiement du solde par l’expéditeur.';

  @override
  String get dealTravelerPaymentFunded =>
      'Le paiement de l’expéditeur est confirmé et protégé.';

  @override
  String get ratingBlindNote =>
      'Aucun de vous ne voit l’évaluation de l’autre tant que vous n’avez pas tous les deux évalué, ou que la période n’est pas terminée.';

  @override
  String get ratingSubmittedTitle => 'Évaluation enregistrée';

  @override
  String get ratingClosedTitle => 'Évaluation close';

  @override
  String get ratingTheirsTitle => 'Son évaluation';

  @override
  String get ratingRevealedNote =>
      'Vous vous êtes évalués tous les deux : vos évaluations sont désormais visibles.';

  @override
  String get pickupTitle => 'Remise';

  @override
  String get deliverySafetyWaitingTitle => 'Période de sécurité en cours';

  @override
  String get deliverySafetyWaitingSenderBody =>
      'La remise est confirmée. La confirmation de livraison sera disponible après la période de sécurité ; Wassla enverra alors le code de livraison à votre destinataire.';

  @override
  String get deliverySafetyWaitingTravelerBody =>
      'La remise est confirmée. Continuez jusqu’au destinataire. Après la période de sécurité, laissez-le vérifier le colis et demandez-lui son code. Wassla ne vous l’affiche jamais.';

  @override
  String get pickupNotFundedBody =>
      'Le paiement de cette livraison n’est pas encore confirmé. Réessayez une fois qu’il le sera.';

  @override
  String get pickupNotReadyBody =>
      'Cette livraison n’est pas encore prête pour la remise. Réessayez au moment du retrait.';

  @override
  String get pickupAlreadyConfirmedBody =>
      'La remise est déjà confirmée sur cette livraison. L’état à jour s’affiche ci-dessous.';

  @override
  String get recipientRequiredTravelerBody =>
      'Seul l’expéditeur peut régler ce point : il doit d’abord ajouter le destinataire.';

  @override
  String get codeRequiresNewCodeBody =>
      'Ce code ne peut plus être utilisé. Demandez à l’expéditeur d’en émettre un nouveau, puis réessayez.';

  @override
  String codeRateLimitedBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Trop de tentatives. Attendez $count secondes et réessayez.',
      one: 'Trop de tentatives. Attendez une seconde et réessayez.',
    );
    return '$_temp0';
  }

  @override
  String get deliveryTitle => 'Livraison';

  @override
  String get deliverySenderExplainer =>
      'Votre destinataire vérifie le colis, puis donne ce code au voyageur.';

  @override
  String get deliveryCodeSentToRecipientUnknown =>
      'Nous avons envoyé le code par e-mail à votre destinataire.';

  @override
  String get deliveryCodeBufferOpenBody =>
      'Le code de livraison est encore verrouillé. Attendez la fin de la période de sécurité, puis réessayez.';

  @override
  String get deliveryNotInCarriageBody =>
      'Cette livraison n’est pas en cours d’acheminement, un nouveau code ne peut donc pas être émis. Réessayez une fois le colis récupéré.';

  @override
  String get deliveryAwaitingTitle => 'Pas encore';

  @override
  String get deliveryAwaitingSenderBody =>
      'Le code de livraison apparaît ici une fois le colis récupéré.';

  @override
  String get deliveryAwaitingTravelerBody =>
      'Confirmez d’abord la remise. À la livraison, laissez le destinataire vérifier le colis, puis saisissez son code.';

  @override
  String get protectionEndsInLabel => 'Se termine dans';

  @override
  String get payoutAmountLabel => 'Montant';

  @override
  String get payoutEligibleLabel => 'Prévu';

  @override
  String get disputeViewAction => 'Voir le litige';

  @override
  String get disputeOpened => 'Litige ouvert';

  @override
  String get disputeExistingOpenedBody =>
      'Vous avez déjà un litige ouvert sur cette livraison. Nous vous y avons redirigé.';

  @override
  String get disputeFreezesPayoutBody =>
      'On écoute les deux parties, puis on décide. Remboursement non garanti.';

  @override
  String get disputeNotAvailableTitle =>
      'Vous ne pouvez pas encore ouvrir de litige';

  @override
  String get disputeNotAvailableBody =>
      'Un litige peut être ouvert une fois le colis récupéré. Avant cela, annulez plutôt la livraison.';

  @override
  String get disputeAlreadyResolvedBody =>
      'Il existe déjà un litige résolu sur cette livraison.';

  @override
  String get disputeDetailTitle => 'Litige';

  @override
  String get disputeReasonLabel => 'Ce qui a été signalé';

  @override
  String get disputeOpenedByLabel => 'Ouvert par';

  @override
  String get disputeOpenedBySender => 'L’expéditeur';

  @override
  String get disputeOpenedByTraveler => 'Le voyageur';

  @override
  String get disputeOpenedAtLabel => 'Ouvert le';

  @override
  String get disputeProtectionEndsLabel => 'Fin de la période de protection';

  @override
  String get disputePayoutFrozenTitle => 'L’argent est en pause';

  @override
  String get disputePayoutFrozenTravelerTitle => 'Votre paiement est en pause';

  @override
  String get disputePayoutSettledBody =>
      'Le versement avait déjà été effectué avant l’ouverture de ce litige.';

  @override
  String get disputeOutcomeTravelerPaidSender =>
      'Wassla a décidé en faveur du voyageur : le versement lui revient.';

  @override
  String get disputeOutcomeTravelerPaidTraveler =>
      'Wassla a décidé en votre faveur : le versement vous revient.';

  @override
  String get disputeOutcomeRefundedSender =>
      'Wassla a décidé en votre faveur : un remboursement vous revient.';

  @override
  String get disputeOutcomeRefundedTraveler =>
      'Wassla a décidé en faveur de l’expéditeur : un remboursement lui revient.';

  @override
  String get disputeOutcomeSplitSender =>
      'Wassla a décidé un partage : une partie vous est remboursée et une partie revient au voyageur.';

  @override
  String get disputeOutcomeSplitTraveler =>
      'Wassla a décidé un partage : une partie vous revient et une partie est remboursée à l’expéditeur.';

  @override
  String get disputeAmountsTitle => 'Décision sur les montants';

  @override
  String get disputeAmountsExplainer => 'Ces montants sont décidés par Wassla.';

  @override
  String get disputeResolutionNoteLabel => 'Note de Wassla';

  @override
  String get disputeTimelineTitle => 'Ce qui s’est passé';

  @override
  String get disputeEventOpened => 'Litige ouvert';

  @override
  String disputeEventStatusChanged(String status) {
    return 'Statut changé en $status';
  }

  @override
  String get disputeEventEvidenceAdded => 'Preuve ajoutée';

  @override
  String get disputeEventResolved => 'Décision rendue';

  @override
  String get disputeEventClosed => 'Litige clôturé';

  @override
  String get disputeEventPayoutFrozen => 'Versement gelé';

  @override
  String get disputeEventNote => 'Note ajoutée';

  @override
  String get disputeEventOther => 'Mise à jour';

  @override
  String get disputeEvidenceNone => 'Rien ajouté pour le moment';

  @override
  String get disputeEvidenceView => 'Voir';

  @override
  String get disputeEvidenceOpenFailed =>
      'Nous n’avons pas pu ouvrir ceci. Réessayez.';

  @override
  String get disputeEvidenceKindText => 'Note';

  @override
  String get disputeEvidenceKindPhoto => 'Photo';

  @override
  String get disputeEvidenceKindVideo => 'Vidéo';

  @override
  String disputeEvidenceCount(int count, int max) {
    return '$count sur $max ajoutés';
  }

  @override
  String get disputeEvidenceNoteHint => 'Ce que vous voulez nous faire savoir';

  @override
  String get disputeEvidenceAdded => 'Preuve ajoutée';

  @override
  String get disputeEvidenceClosedBody =>
      'Ce litige est clôturé, rien ne peut plus être ajouté.';

  @override
  String get disputeEvidenceTypeMismatchBody =>
      'Ce fichier ne correspond pas au type choisi.';

  @override
  String get disputeEvidenceContentMismatchBody =>
      'Ce fichier n’est pas ce qu’il prétend être. Essayez-en un autre.';

  @override
  String get disputeEvidenceTextRequiredBody =>
      'Écrivez quelque chose avant d’ajouter une note.';

  @override
  String get disputeEvidenceFileRequiredBody =>
      'Choisissez d’abord un fichier.';

  @override
  String get benefitsChapterOneTitle => 'Envoyez avec quelqu’un qui y va déjà';

  @override
  String get benefitsChapterOneBody =>
      'Un voyageur vérifié transporte votre colis dans ses bagages.';

  @override
  String get benefitsChapterTwoTitle => 'Gagnez sur vos trajets habituels';

  @override
  String get benefitsChapterTwoBody =>
      'Remplissez vos kilos libres. Vous choisissez ce que vous transportez.';

  @override
  String get benefitsChapterThreeTitle => 'Protégé de main en main';

  @override
  String get benefitsChapterThreeBody =>
      'Votre paiement est gardé jusqu’à 48 h après la livraison. Le destinataire vérifie le colis et donne un code avant la remise.';

  @override
  String get authSignInHeadline => 'Ravis de vous revoir';

  @override
  String get authSignInSubhead => 'Connectez-vous pour suivre vos livraisons.';

  @override
  String get authSignUpHeadline => 'Ravis de vous rencontrer';

  @override
  String get authForgotHeadline => 'Retrouvons votre accès';

  @override
  String stateRateLimitedWait(int seconds) {
    return 'Patientez environ $seconds secondes avant de réessayer.';
  }

  @override
  String get authForgotSubhead =>
      'Indiquez l’adresse de votre compte et nous y enverrons un code à six chiffres.';

  @override
  String get requestItemPhoto => 'Photo de l’objet';

  @override
  String get requestItemPhotoHelp =>
      'Ajoutez une photo nette de ce que vous envoyez. Les voyageurs décident sur cette base.';

  @override
  String get requestItemPhotoHelpDocuments =>
      'Une photo de l’enveloppe ou de la pochette fermée suffit. Les voyageurs décident sur cette base.';

  @override
  String get requestItemPhotoChoose => 'Choisir une photo';

  @override
  String get requestItemPhotoFromGallery => 'Depuis la galerie';

  @override
  String get requestItemPhotoTakePhoto => 'Prendre une photo';

  @override
  String get requestItemPhotoReplace => 'Reprendre';

  @override
  String get requestItemPhotoRemove => 'Retirer la photo';

  @override
  String get requestItemPhotoUploading => 'Envoi de votre photo…';

  @override
  String get requestItemPhotoReady => 'Photo ajoutée';

  @override
  String get requestItemPhotoRequired =>
      'Une photo de l’objet est obligatoire.';

  @override
  String get requestItemPhotoTooLarge =>
      'Cette image est trop lourde. Choisissez-en une de moins de 10 Mo.';

  @override
  String get requestItemPhotoTypeNotAllowed =>
      'Ce type de fichier n’est pas accepté. Utilisez une image JPEG, PNG ou WebP.';

  @override
  String get requestItemPhotoUploadFailed =>
      'La photo n’a pas été envoyée. Elle est toujours sélectionnée — réessayez.';

  @override
  String get photoLoadFailed => 'Impossible de charger la photo';

  @override
  String get requestItemPhotoStorageUnavailable =>
      'Le stockage des photos est indisponible. Réessayez dans un instant.';

  @override
  String get requestItemPhotoPrivacy =>
      'Seuls les voyageurs qui voient cette demande voient la photo.';

  @override
  String get fieldOptional => 'Facultatif';

  @override
  String get requestSizeRequired => 'Choisissez une taille';

  @override
  String get requestDimensionsPartialFix =>
      'Saisissez longueur, largeur et hauteur ensemble, ou effacez les trois.';

  @override
  String get formFixBeforeContinuing =>
      'Corrigez le champ signalé avant de continuer.';

  @override
  String formFixCountBeforeContinuing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Corrigez $count champs avant de continuer.',
      one: 'Corrigez 1 champ avant de continuer.',
    );
    return '$_temp0';
  }

  @override
  String get formServerRefusedOnStep =>
      'Le serveur a refusé cette demande. Le problème est à cette étape, signalé ci-dessous.';

  @override
  String get pushPermissionHeading => 'Sur ce téléphone';

  @override
  String get pushPermissionBody =>
      'Recevez à temps les nouvelles concernant les offres, paiements, livraisons, messages et vérifications. Wassla demande l’autorisation une seule fois, à la première ouverture de l’application, et vous pouvez activer les notifications ici à tout moment.';

  @override
  String get pushPermissionEnabled => 'Les notifications sont activées.';

  @override
  String get pushPermissionEnabledGuest =>
      'Les notifications sont autorisées sur ce téléphone. Connectez-vous et Wassla commencera à vous en envoyer ici.';

  @override
  String get pushGuestSignInNote =>
      'Connectez-vous pour recevoir les notifications de votre compte et choisir lesquelles vous recevez.';

  @override
  String get pushPermissionDeniedRequestable =>
      'Les notifications sont toujours désactivées. Choisissez Activer les notifications pour les redemander à Android. La boîte de réception de l’application reste disponible dans tous les cas.';

  @override
  String get pushPermissionDeniedRequestableGuest =>
      'Les notifications sont toujours désactivées. Choisissez Activer les notifications pour les redemander à Android.';

  @override
  String get pushPermissionDenied =>
      'Les notifications sont désactivées dans le système. Vous pouvez les activer dans les réglages.';

  @override
  String get pushPermissionUnavailable =>
      'Les notifications push ne sont pas configurées dans cette version. Les notifications dans l’application restent disponibles.';

  @override
  String get pushPermissionInitializationFailed =>
      'Les notifications push n’ont pas pu démarrer sur ce téléphone. Les notifications dans l’application restent disponibles ; rouvrez Wassla pour réessayer.';

  @override
  String get pushPermissionUnavailableGuest =>
      'Les notifications push ne sont pas configurées dans cette version.';

  @override
  String get pushPermissionInitializationFailedGuest =>
      'Les notifications push n’ont pas pu démarrer sur ce téléphone. Rouvrez Wassla pour réessayer.';

  @override
  String get pushEnableAction => 'Activer les notifications';

  @override
  String get pushOpenSettingsAction => 'Ouvrir les réglages de notification';

  @override
  String get pushRegistrationPending =>
      'L’autorisation système des notifications est active. Wassla termine la configuration sur ce téléphone.';

  @override
  String get pushRegistrationFailed =>
      'L’autorisation système des notifications est active, mais Wassla n’a pas pu enregistrer ce téléphone. Vérifiez votre connexion et réessayez.';

  @override
  String get pushRetryRegistrationAction => 'Réessayer la configuration';

  @override
  String get pushPreferencesHeading => 'Types de notifications';

  @override
  String get pushPreferencesBody =>
      'Ces choix contrôlent les messages et l’activité de la place de marché. Ils ne modifient pas l’autorisation système de ce téléphone, et les mises à jour essentielles de livraison et de compte restent disponibles.';

  @override
  String get pushEssentialTitle => 'Mises à jour essentielles';

  @override
  String get pushEssentialBody =>
      'Les mises à jour de paiement, livraison, litige, vérification et sécurité du compte restent activées.';

  @override
  String get pushMessagesTitle => 'Messages';

  @override
  String get pushMessagesBody => 'Nouvelle activité dans les discussions.';

  @override
  String get pushMarketplaceTitle => 'Activité de la place de marché';

  @override
  String get pushMarketplaceBody =>
      'Offres, correspondances, trajets et demandes.';

  @override
  String get payoutMethodsTitle => 'Comment on vous paie';

  @override
  String get profilePayoutMethods => 'Moyens de versement';

  @override
  String get payoutPreferenceTitle => 'Monnaies que vous acceptez';

  @override
  String get payoutPreferenceEurOnly => 'Euros';

  @override
  String get payoutPreferenceDzdOnly => 'Dinars';

  @override
  String get payoutPreferenceBoth => 'Les deux';

  @override
  String get payoutPreferenceBothExplainer =>
      'Paiement en euros : vous recevez des euros. Paiement en dinars : vous recevez des dinars.';

  @override
  String get payoutPreferenceScopeNote => 'Pour vos prochaines livraisons.';

  @override
  String get payoutEurNotConfiguredBody =>
      'Connectez votre compte bancaire avec Stripe. Vos gains sont en euros ; une banque au Royaume-Uni, aux États-Unis ou au Canada les reçoit dans sa propre devise, convertis par Stripe.';

  @override
  String get payoutEurSetupRequiredBody =>
      'Complétez votre dossier sur Stripe pour activer les versements en EUR.';

  @override
  String get payoutEurPendingVerificationBody =>
      'Stripe vérifie actuellement vos informations. On vous prévient dès validation.';

  @override
  String get payoutEurReadyBody =>
      'Votre compte EUR est vérifié et prêt à recevoir des versements.';

  @override
  String get payoutEurNeedsAttentionBody =>
      'Votre compte Stripe nécessite une action avant de pouvoir effectuer des versements.';

  @override
  String get payoutActionSetupEur => 'Configurer mon compte en euros';

  @override
  String get payoutActionResumeEur => 'Reprendre la configuration';

  @override
  String get payoutActionManageEur => 'Gérer sur Stripe';

  @override
  String get payoutActionRefresh => 'Actualiser le statut';

  @override
  String get payoutEurManualTitle => 'Votre compte bancaire';

  @override
  String get payoutEurManualSubtitle =>
      'Nous vous envoyons des euros par virement.';

  @override
  String get payoutEurManualNotConfiguredBody =>
      'Ajoutez vos coordonnées bancaires et un justificatif pour recevoir vos versements en EUR par virement bancaire.';

  @override
  String get payoutEurManualSetupRequiredBody =>
      'Envoyez vos coordonnées bancaires et un justificatif pour activer les versements en EUR.';

  @override
  String get payoutEurManualPendingReviewBody =>
      'Vos coordonnées bancaires et votre justificatif sont en cours de vérification par notre équipe.';

  @override
  String get payoutEurManualReadyBody =>
      'Votre compte bancaire est vérifié et prêt pour les versements en EUR.';

  @override
  String get payoutEurManualNeedsAttentionBody =>
      'Vos coordonnées bancaires demandent une vérification avant de poursuivre les versements.';

  @override
  String get payoutEurManualCorrectionBody =>
      'Vos coordonnées bancaires doivent être corrigées. Envoyez-les à nouveau avec un justificatif lisible.';

  @override
  String get payoutEurManualRejectedBody =>
      'Ce compte bancaire n’a pas été accepté pour les versements. Envoyez un autre compte à votre nom.';

  @override
  String get payoutEurManualInactiveBody =>
      'Les versements manuels en EUR sont actuellement inactifs pour votre compte.';

  @override
  String get payoutActionSetupEurManual => 'Configurer le virement EUR';

  @override
  String get payoutActionReplaceEurManual =>
      'Modifier les coordonnées bancaires';

  @override
  String get payoutEurBankCountryLabel => 'Pays de la banque';

  @override
  String get payoutEurBankCountrySub => 'Pays de votre banque';

  @override
  String get payoutEurManualIbanLabel => 'IBAN ou numéro de compte';

  @override
  String get payoutEurManualIbanHint =>
      'IBAN, ou 6 à 34 lettres et chiffres si le pays n’utilise pas d’IBAN';

  @override
  String get payoutEurManualBicLabel => 'SWIFT/BIC';

  @override
  String get payoutEurManualBankShortLabel => 'Banque';

  @override
  String get payoutEurManualDocumentLabel => 'Justificatif de compte bancaire';

  @override
  String get payoutEurManualDocumentTitle => 'Relevé bancaire';

  @override
  String get payoutEurManualDocumentSub =>
      'Photo ou PDF avec votre nom et IBAN, 8 Mo max.';

  @override
  String get payoutEurManualDocumentReplace => 'Remplacer le justificatif';

  @override
  String get payoutEurManualPickPdf => 'Choisir un PDF';

  @override
  String get payoutEurManualPdfSelected => 'PDF sélectionné';

  @override
  String get payoutEurManualPdfInvalid => 'Choisissez un document PDF valide.';

  @override
  String get payoutEurManualPdfTooLarge => 'Choisissez un PDF de 8 Mo maximum.';

  @override
  String get payoutEurManualPdfFailed =>
      'Impossible d’ouvrir le fichier. Réessayez.';

  @override
  String get payoutEurManualHint =>
      'Nous le vérifions avant votre premier versement. Wassla paie le virement ; votre banque peut prélever de petits frais. S’applique aux futurs versements uniquement.';

  @override
  String get payoutEurManualSubmitAction => 'Envoyer pour vérification';

  @override
  String get payoutEurManualSubmitSuccess =>
      'Coordonnées bancaires envoyées pour vérification.';

  @override
  String get payoutEurManualRevisionChanged =>
      'Vos informations de versement EUR enregistrées ont changé. Vérifiez ce formulaire avant de l’envoyer à nouveau.';

  @override
  String get payoutEurManualLastFourLabel => 'Compte';

  @override
  String get payoutLegalCountryManualHint =>
      'Les pays sans versements Stripe utilisent le virement bancaire manuel en euros.';

  @override
  String get validationEurManualAccount =>
      'Saisissez un IBAN valide ou un numéro de compte de 6 à 34 lettres et chiffres.';

  @override
  String get validationEurManualBic =>
      'Saisissez un code SWIFT/BIC de 8 ou 11 caractères.';

  @override
  String get payoutDzdTitle => 'Versements en DZD (CCP / BaridiMob)';

  @override
  String get payoutDzdNotConfiguredBody =>
      'Renseignez votre compte CCP et votre chèque barré pour recevoir vos versements en Algérie.';

  @override
  String get payoutDzdSetupRequiredBody =>
      'Transmettez vos coordonnées CCP et votre chèque barré pour continuer.';

  @override
  String get payoutDzdPendingReviewBody =>
      'Vos coordonnées CCP et votre chèque barré sont en cours d’examen par notre équipe.';

  @override
  String get payoutDzdReadyBody =>
      'Votre compte CCP est vérifié et prêt pour les versements en DZD.';

  @override
  String get payoutDzdNeedsAttentionBody =>
      'Votre profil de versement nécessite une vérification ou une mise à jour.';

  @override
  String get payoutDzdRejectedBody =>
      'Ce compte CCP n’a pas été accepté pour les paiements. Envoyez un autre compte à votre nom.';

  @override
  String get payoutDzdCorrectionBody =>
      'Vos coordonnées de paiement doivent être corrigées. Renvoyez-les avec une photo nette du chèque barré complet.';

  @override
  String get payoutDzdInactiveBody =>
      'Les versements en DZD sont actuellement inactifs sur votre compte.';

  @override
  String get payoutActionSetupDzd => 'Ajouter mon CCP';

  @override
  String get payoutActionReplaceDzd => 'Mettre à jour les informations';

  @override
  String get payoutDzdCcpLabel => 'Compte CCP';

  @override
  String get payoutDzdRipLabel => 'RIP';

  @override
  String get dzdFormTitle => 'Votre compte CCP';

  @override
  String get dzdFormSubtitle =>
      'Nous le vérifions une fois, puis nous vous versons dessus.';

  @override
  String get dzdFirstNameLabel => 'Prénom';

  @override
  String get dzdLastNameLabel => 'Nom';

  @override
  String get dzdCcpNumberLabel => 'Numéro de compte CCP';

  @override
  String get dzdCcpNumberHint => '1 à 10 chiffres';

  @override
  String get dzdCcpKeyShortLabel => 'Clé';

  @override
  String get dzdCcpKeyHint => '2 chiffres';

  @override
  String get dzdRipFieldLabel => 'RIP, 20 chiffres';

  @override
  String get dzdRipHint => '20 chiffres';

  @override
  String get dzdChequeProofLabel => 'Photo du chèque barré complet';

  @override
  String get dzdChequeProofHelper =>
      'Téléversez une photo claire du chèque barré complet.';

  @override
  String get dzdChequeReplacePhoto => 'Changer la photo';

  @override
  String get dzdPrivacyHint => 'Seule notre équipe voit ces informations.';

  @override
  String get dzdSeparateChoiceHint =>
      'Vous choisissez séparément d’accepter le dinar pour les futurs paiements.';

  @override
  String get dzdSubmitAction => 'Envoyer pour vérification';

  @override
  String get dzdSubmitSuccess => 'Chèque envoyé pour examen.';

  @override
  String get payoutReasonSetupRequired => 'Configuration du versement requise';

  @override
  String get payoutReasonUnderReview => 'Dossier en cours d’examen';

  @override
  String get payoutReasonNeedsAttention => 'Action requise sur votre profil';

  @override
  String get payoutReasonOnHold => 'Versement en attente';

  @override
  String get payoutReasonDisputeActive => 'Litige en cours sur cette livraison';

  @override
  String get payoutReasonFailed => 'Échec du versement';

  @override
  String get payoutReasonReturned => 'Le versement bancaire a été retourné';

  @override
  String get payoutReasonCountryUnsupported =>
      'Pays non supporté pour les versements Stripe EUR';

  @override
  String payoutRateLabel(String rate) {
    return 'Taux figé : $rate';
  }

  @override
  String get payoutDetailTitle => 'Détail du versement';

  @override
  String get payoutDetailPaidLabel => 'Versé sur votre compte';

  @override
  String payoutDetailFromSender(String name) {
    return 'De $name';
  }

  @override
  String get payoutToBank => 'Vers votre compte bancaire';

  @override
  String get payoutToCcp => 'Vers votre compte CCP';

  @override
  String get payoutByStripe => 'Par Stripe';

  @override
  String get payoutByWassla => 'Par Wassla';

  @override
  String get payoutPaymentNumberHelp =>
      'Numéro du versement, en cas de question';

  @override
  String get payoutRailLabel => 'Méthode de versement';

  @override
  String get payoutRailStripeEur => 'Stripe EUR';

  @override
  String get payoutRailManualDzd => 'Virement CCP (DZD)';

  @override
  String get payoutRailManualEur => 'Virement bancaire manuel (EUR)';

  @override
  String get payoutRailUnavailable => 'Non disponible';

  @override
  String get payoutReferenceLabel => 'Référence du versement';

  @override
  String get payoutDeliveryLabel => 'Livraison associée';

  @override
  String get payoutEligibleAtLabel => 'Éligible le';

  @override
  String get payoutSentAtLabel => 'Envoyé le';

  @override
  String get payoutPaidAtLabel => 'Payé le';

  @override
  String get payoutProtectionEndsAtLabel => 'Fin de protection';

  @override
  String get payoutViewAction => 'Voir le versement';

  @override
  String get payoutViewHistoryAction => 'Voir les versements passés';

  @override
  String get payoutOpenStripeError =>
      'Impossible d’ouvrir le lien Stripe. Veuillez réessayer.';

  @override
  String get payoutStatusAwaitingDelivery => 'En attente de livraison';

  @override
  String get payoutStatusProtectionActive => 'Période de protection';

  @override
  String get payoutStatusReleasePending => 'En attente de déblocage';

  @override
  String get payoutStatusReady => 'Versement prêt';

  @override
  String get payoutStatusSent => 'Versement envoyé';

  @override
  String get payoutStatusNeedsAttention => 'Action requise';

  @override
  String get payoutFloorScheduledArrivalLabel =>
      'Arrivée prévue pour cette livraison';

  @override
  String get payoutFloorExplanation =>
      'Arriver en avance ne rend pas le versement disponible plus tôt que la date de protection prévue pour cette livraison.';

  @override
  String get payoutFloorEligibleFromLabel => 'Versement éligible à partir du';

  @override
  String get routeTitle => 'Itinéraire';

  @override
  String get routeUnavailableFunded =>
      'L’itinéraire de voyage n’a pas été enregistré pour cette livraison.';

  @override
  String get routeUnavailableBeforeFunding =>
      'L’itinéraire de voyage apparaît ici une fois la livraison financée.';

  @override
  String get routeFlightMode => 'Vol';

  @override
  String get routeDriveMode => 'Trajet routier';

  @override
  String get routeBasisSnapshot => 'Figé à la réservation';

  @override
  String get routeBasisLive => 'Trajet en direct';

  @override
  String get boostSectionTitle => 'Booster cette demande';

  @override
  String get boostPreset5 => '5 €';

  @override
  String get boostPreset10 => '10 €';

  @override
  String get boostPresetCustom => 'Autre';

  @override
  String get boostCustomAmountLabel => 'Boost total';

  @override
  String boostCurrentActive(String amount) {
    return 'Votre Boost actuel : $amount';
  }

  @override
  String get boostAddAction => 'Ajouter un Boost';

  @override
  String get boostReview => 'Voir le prix';

  @override
  String get boostHigherRequired =>
      'Indiquez un total supérieur au Boost déjà payé.';

  @override
  String boostAmountBelowMinimum(String amount) {
    return 'Saisissez au moins $amount';
  }

  @override
  String get boostChangeQuote => 'Changer le Boost';

  @override
  String get boostRefresh =>
      'Vérifiez votre Boost et votre paiement avant de continuer.';

  @override
  String get situationBalancePaymentNeeded => 'Solde à payer';

  @override
  String get boostHistoryTitle => 'Détails du Boost';

  @override
  String get boostNotEditable =>
      'Vous ne pouvez pas ajouter ni augmenter un Boost sur ce colis pour le moment.';

  @override
  String get guestPaymentTitle => 'Quelqu’un d’autre paie';

  @override
  String get guestPaymentSubtitle => 'Aucun compte nécessaire.';

  @override
  String get guestHeroLabel => 'Montant à payer';

  @override
  String guestWorksUntil(String date) {
    return 'Le lien fonctionne jusqu’au $date.';
  }

  @override
  String get guestTrustHint =>
      'Envoyez-le uniquement à une personne de confiance';

  @override
  String get guestNewLinkRow => 'Créer un nouveau lien';

  @override
  String get guestNewLinkRowHint => 'L’ancien ne fonctionnera plus';

  @override
  String get guestNewLinkConfirmTitle => 'Créer un nouveau lien de paiement ?';

  @override
  String get guestNewLinkConfirmBody =>
      'Le lien actuel cessera de fonctionner dès que le nouveau sera prêt.';

  @override
  String get guestCreateAction => 'Créer le lien de paiement';

  @override
  String get guestShareAction => 'Partager le lien';

  @override
  String get guestCopyAction => 'Copier le lien';

  @override
  String get guestCopiedAction => 'Copié';

  @override
  String get guestLinkCopied => 'Lien copié';

  @override
  String get guestShareSubject => 'Demande de paiement Wassla';

  @override
  String guestShareMessage(String amount, String link) {
    return 'Pourriez-vous régler $amount pour ma livraison Wassla ? Voici le lien sécurisé : $link';
  }

  @override
  String get guestLinkLabel => 'Lien de paiement';

  @override
  String get guestStatusPaying => 'Un paiement est en cours';

  @override
  String get guestStatusPayingBody =>
      'Cet écran se met à jour dès que le paiement aboutit.';

  @override
  String get guestStatusExpired => 'Ce lien de paiement a expiré';

  @override
  String get guestStatusRevoked => 'Ce lien de paiement n’est plus actif';

  @override
  String get guestStatusNewLinkBody =>
      'Créez un nouveau lien si quelqu’un d’autre doit encore payer.';

  @override
  String get guestStatusHidden => 'Votre lien précédent fonctionne toujours';

  @override
  String get guestStatusHiddenBody =>
      'Par sécurité, il ne peut plus être affiché. Créez un nouveau lien à partager — le précédent cessera alors de fonctionner.';

  @override
  String get guestStatusClosed =>
      'Ce paiement ne peut plus être réglé par lien.';

  @override
  String get guestCreateNewAction => 'Créer un nouveau lien de paiement';

  @override
  String get guestMoreActions => 'Plus d’options';

  @override
  String get guestRevokeAction => 'Désactiver le lien';

  @override
  String get guestRevokeConfirmTitle => 'Désactiver ce lien de paiement ?';

  @override
  String get guestRevokeConfirmBody =>
      'Personne ne pourra plus payer avec ce lien. Vous pourrez en créer un nouveau ensuite.';

  @override
  String get guestRevokeKeep => 'Garder le lien';

  @override
  String get guestRevokedDone => 'Lien désactivé';

  @override
  String get guestPaidTitle => 'Paiement reçu';

  @override
  String guestPaidBody(String amount) {
    return 'Le paiement de $amount a bien été reçu.';
  }

  @override
  String get guestPaidBodyPlain => 'Le paiement a bien été reçu.';

  @override
  String get guestErrorLoad =>
      'Impossible de charger votre lien de paiement. Vérifiez votre connexion et réessayez.';

  @override
  String get guestErrorBusy =>
      'Quelqu’un paie avec votre lien actuel. Réessayez une fois le paiement terminé.';

  @override
  String get guestErrorRevokeBusy =>
      'Un paiement est en cours avec ce lien : il ne peut pas être désactivé.';

  @override
  String get guestErrorRevoke => 'Impossible de désactiver le lien. Réessayez.';

  @override
  String get guestErrorShare =>
      'Le partage n’est pas disponible pour le moment. Copiez plutôt le lien.';

  @override
  String get guestPurposeDeposit => 'Paiement pour votre demande';

  @override
  String get guestPurposeRemaining => 'Reste à payer pour la livraison';

  @override
  String get guestPurposeDelivery => 'Paiement de la livraison';

  @override
  String get guestPurposeBoost => 'Paiement du boost';

  @override
  String get guestPurposeOther => 'Paiement Wassla';

  @override
  String get guestPayingNowTitle => 'Quelqu’un d’autre est en train de payer';

  @override
  String get guestPayingNowBody =>
      'Cette personne a ouvert votre lien de paiement. Cet écran se met à jour dès que le paiement aboutit.';

  @override
  String get paymentInProgressTitle => 'Un paiement est déjà en cours';

  @override
  String get paymentInProgressBody =>
      'Quelqu’un, peut-être vous, est déjà en train de payer. Réessayez dans quelques minutes.';

  @override
  String get paymentUnderReviewTitle =>
      'Un paiement est en cours de vérification';

  @override
  String get paymentUnderReviewBody =>
      'Un paiement pour cette commande est en cours de vérification. Ne payez pas une seconde fois. Vérifiez à nouveau pour connaître son état.';

  @override
  String get paymentStatusRefreshFailed =>
      'Le statut du paiement n’a pas pu être actualisé. Le dernier statut confirmé reste affiché.';

  @override
  String get guestPayPurposeDeposit => 'Pour une livraison Wassla';

  @override
  String get guestPayPurposeDelivery => 'Pour une livraison Wassla';

  @override
  String get guestPayPurposeBoost => 'Bonus pour une livraison';

  @override
  String get guestPayHandoff =>
      'Vous terminez sur une page de carte sécurisée. Wassla ne voit jamais votre carte.';

  @override
  String get paymentSuccessAmountPaid => 'Montant payé';

  @override
  String get paymentSuccessViewRequestAction => 'Voir la demande';

  @override
  String get paymentSuccessViewDeliveryAction => 'Voir la livraison';

  @override
  String get boostBreakdownTitle => 'Boost payé';

  @override
  String get boostYourCostLabel => 'Montant payé pour le Boost';

  @override
  String get boostAddsOnTop =>
      'Vous ne payez que la hausse. Prolonger le délai conserve votre Boost payé sans coût supplémentaire.';

  @override
  String boostAmountAboveMaximum(String amount) {
    return 'Le maximum est de $amount';
  }

  @override
  String get boostHistoryReasonSenderSet => 'Vous avez ajouté un Boost';

  @override
  String get boostHistoryReasonSenderIncreased => 'Vous avez augmenté le Boost';

  @override
  String get boostLateRefundPending =>
      'Ce paiement est arrivé trop tard pour booster votre colis. Le remboursement a commencé.';

  @override
  String get boostLateRefunded =>
      'Ce paiement est arrivé trop tard pour booster votre colis et a été remboursé.';

  @override
  String get boostHistoryReasonFrozen =>
      'Verrouillé lors de la conclusion de la livraison';

  @override
  String get boostHistoryReasonConsumed =>
      'Inclus dans le paiement de la livraison';

  @override
  String get boostHistoryReasonReleased =>
      'Libéré lorsque l’accord n’a pas abouti';

  @override
  String get boostHistoryReasonRequestClosed => 'Terminé avec la demande';

  @override
  String get boostHistoryReasonOther => 'Boost mis à jour';

  @override
  String get guestPaymentLinkFailed =>
      'Impossible de créer le lien de paiement. Réessayez.';

  @override
  String get findTravelersIneligibleUnknown =>
      'Cette demande ne peut pas être mise en relation pour le moment.';

  @override
  String get findTravelersPayDeposit => 'Payer pour publier';

  @override
  String get findTravelersTrustTitle => 'Vérifications faites par Wassla';

  @override
  String get tripWhatPeopleSay => 'Ce que disent les gens';

  @override
  String get journeyPostNew => 'Publier un trajet';

  @override
  String offerBoostLine(String amount) {
    return 'dont $amount de Boost';
  }

  @override
  String offerBoostIncludedTraveler(String amount) {
    return 'Inclut un bonus Boost de $amount. Le total est fixé au moment où vous acceptez.';
  }

  @override
  String get offerBoostIncludedSender =>
      'Votre Boost payé est inclus. Payer une hausse met à jour cette demande.';

  @override
  String get moneyTotalExcludingBoost => 'Total hors Boost';

  @override
  String get staleOfferEconomicsChanged =>
      'Les montants de cette offre ont changé. Vérifiez les nouveaux montants avant d’accepter.';

  @override
  String get offerEconomicsUpdated =>
      'Offre mise à jour. Ces montants sont les plus récents.';

  @override
  String get payResultAlreadyCompleteTitle => 'Ce paiement est déjà effectué';

  @override
  String get payResultCheckingTitle => 'Vérification de votre paiement';

  @override
  String get payResultCheckingBody =>
      'Si vous avez terminé le paiement, il s’affichera ici dans un instant. Inutile de payer une seconde fois.';

  @override
  String get payResultStillCheckingTitle =>
      'Nous vérifions toujours votre paiement';

  @override
  String get payResultStillCheckingBody =>
      'C’est plus long que d’habitude. Si le paiement est passé, il apparaîtra ici, et vous ne serez pas débité deux fois.';

  @override
  String get payResultBackToPayment => 'Retour au paiement';

  @override
  String get payResultCancelledTitle => 'Paiement annulé';

  @override
  String get payResultCancelledBody =>
      'Aucun paiement n’a été enregistré. Vous pouvez réessayer quand vous le souhaitez.';

  @override
  String payResultSomeoneElsePaid(String amount) {
    return 'Quelqu’un d’autre a réglé $amount pour ce paiement.';
  }

  @override
  String get payResultRequestPublished => 'Votre demande est publiée';

  @override
  String get payResultPaidInFull => 'Payé intégralement';

  @override
  String get payResultPaidNow => 'Payé maintenant';

  @override
  String get payResultDeliveryTotal => 'Total de la livraison';

  @override
  String get payResultRemaining => 'Reste à payer';

  @override
  String payResultRemainingNote(String amount) {
    return 'Réglez les $amount restants pour confirmer la livraison. Le voyageur ne peut pas récupérer le colis avant.';
  }

  @override
  String get payResultDealNext =>
      'Votre argent est mis de côté jusqu’à la livraison. Suivez les étapes de la livraison pour continuer.';

  @override
  String get payResultNextTitle => 'La suite';

  @override
  String get payResultBackHome => 'Retour à l’accueil';

  @override
  String payResultPayRemaining(String amount) {
    return 'Payer les $amount restants';
  }

  @override
  String a11yPaymentResultAmount(String label, String amount, String purpose) {
    return '$label : $amount. $purpose';
  }

  @override
  String get guestPayHandoffTitle => 'Terminez sur la page de paiement';

  @override
  String get guestPayHandoffBody =>
      'Finalisez le paiement sur la page sécurisée de notre prestataire de paiement. Elle vous indiquera le résultat, et la personne qui vous l’a demandé le verra dans Wassla.';

  @override
  String get alertsTitle => 'Alertes';

  @override
  String get alertsIntro =>
      'Pour un même trajet, au moins quelques heures entre deux messages.';

  @override
  String get alertsEmptyTitle => 'Aucune alerte pour l’instant';

  @override
  String get alertsEmptyBody =>
      'Recevez une notification quand un trajet ou un colis apparaît sur un itinéraire qui vous intéresse.';

  @override
  String get alertAdd => 'Ajouter une alerte';

  @override
  String get alertAddTitle => 'Nouvelle alerte d’itinéraire';

  @override
  String get alertAddSubtitle =>
      'Recevez une alerte pour les nouvelles annonces entre ces villes, à toute date.';

  @override
  String get alertCreate => 'Créer l’alerte';

  @override
  String get alertPickCity => 'Choisir une ville';

  @override
  String get alertWatchLabel => 'Surveiller';

  @override
  String get alertWatchesTrips => 'Nouveaux trajets';

  @override
  String get alertWatchesRequests => 'Nouveaux colis';

  @override
  String alertFollowing(String name) {
    return 'Suit $name';
  }

  @override
  String alertRemoveA11y(String route) {
    return 'Supprimer l’alerte pour $route';
  }

  @override
  String get alertRemoved => 'Alerte supprimée';

  @override
  String get alertSaved => 'Alerte d’itinéraire enregistrée';

  @override
  String get alertSwitchLabel => 'M’alerter sur cet itinéraire';

  @override
  String get alertTurnedOn => 'Alerte activée';

  @override
  String get alertTurnedOff => 'Alerte désactivée';

  @override
  String get alertLimitReached =>
      'Vous avez atteint le nombre maximal d’alertes actives. Supprimez-en une pour en ajouter une autre.';

  @override
  String get alertSameCity => 'Choisissez deux villes différentes.';

  @override
  String get alertSelf => 'Vous ne pouvez pas vous suivre vous-même.';

  @override
  String get setupUsualRoutesTitle => 'Où voyagez-vous d’habitude ?';

  @override
  String get setupUsualRoutesBody =>
      'Ajoutez à votre profil public les trajets que vous faites souvent.';

  @override
  String get setupAddRoutes => 'Modifier mon profil';

  @override
  String get setupTripsTitle => 'Suivre ce trajet ?';

  @override
  String get setupTripsBody =>
      'Recevez une alerte quand quelqu’un publie un nouveau trajet entre ces villes, à toute date.';

  @override
  String get setupRequestsTitle => 'Suivre cet itinéraire ?';

  @override
  String get setupRequestsBody =>
      'Recevez une alerte quand de nouveaux colis sont publiés entre ces villes, à toute date.';

  @override
  String get setupReviewAlert => 'Créer une alerte';

  @override
  String get setupTravelerTitle => 'Vous prévoyez de transporter des colis ?';

  @override
  String get setupTravelerBody =>
      'Vérifiez votre identité avant de publier un trajet.';

  @override
  String get setupVerifyIdentity => 'Vérifier mon identité';

  @override
  String get updateOfferTitle => 'Une nouvelle version est disponible';

  @override
  String get updateOfferBody =>
      'Mettez Wassla à jour pour profiter des dernières améliorations.';

  @override
  String get updateAction => 'Mettre à jour';

  @override
  String get updateRequiredTitle => 'Mettez Wassla à jour pour continuer';

  @override
  String get updateRequiredBody =>
      'Cette version ne fonctionne plus. Votre compte, vos colis et vos trajets vous attendent dans la nouvelle.';

  @override
  String get updateOpenFailed =>
      'Google Play ne s’est pas ouvert. Ouvrez-le et cherchez Wassla.';

  @override
  String get browseTripsTitle => 'Voyageurs au départ';

  @override
  String get browseRequestsTitle => 'Colis à transporter';

  @override
  String get browseTripsEmptyTitle => 'Aucun trajet pour le moment';

  @override
  String get browseTripsEmptyBody =>
      'Les trajets apparaissent ici dès que les voyageurs les publient.';

  @override
  String get browseTripsEmptyAction => 'Envoyer un colis';

  @override
  String get browseRequestsEmptyTitle =>
      'Aucun colis à transporter pour le moment';

  @override
  String get browseRequestsEmptyBody =>
      'Les colis apparaissent ici dès que les expéditeurs les publient.';

  @override
  String get browseRequestsEmptyAction => 'Publier un trajet';

  @override
  String get browseNoMatchTitle => 'Aucun résultat';

  @override
  String get browseNoMatchBody =>
      'Rien ne correspond à ces filtres. Essayez d’autres villes ou une autre date.';

  @override
  String get browseClearFilters => 'Effacer les filtres';

  @override
  String browseClearFilter(String label) {
    return 'Effacer $label';
  }

  @override
  String get browseFilterFrom => 'De';

  @override
  String get browseFilterTo => 'Vers';

  @override
  String get browseFilterDate => 'À partir du';

  @override
  String get browseFilterPickupDate => 'Récupération à partir du';

  @override
  String get corridorAll => 'Tous les itinéraires';

  @override
  String corridorA11y(String from, String to) {
    return 'De $from vers $to';
  }

  @override
  String get discoveryListingsOffTitle => 'Indisponible pour le moment';

  @override
  String get discoveryListingsOff =>
      'La consultation des trajets et des colis est suspendue pour le moment. Revenez plus tard.';

  @override
  String get discoveryProfilesOffTitle => 'Indisponible pour le moment';

  @override
  String get discoveryProfilesOff =>
      'Les profils publics sont suspendus pour le moment. Revenez plus tard.';

  @override
  String get discoveryProfileGone => 'Ce profil n’est plus disponible.';

  @override
  String get discoveryShowingEarlier =>
      'Affichage de ce qui a été chargé plus tôt';

  @override
  String get requestCarryAction => 'Je peux le transporter';

  @override
  String get carryExplain =>
      'On prévient l’expéditeur, et c’est lui qui décide. Rien n’est encore réservé.';

  @override
  String get carryChooseTrip => 'Quel trajet ?';

  @override
  String get carryChooseTripHint =>
      'Choisissez le trajet sur lequel vous le transporteriez.';

  @override
  String get carryPublishTrip => 'Publier un trajet pour le transporter';

  @override
  String get carrySentTitle => 'Expéditeur prévenu';

  @override
  String get carryAlreadySentTitle => 'Déjà envoyé';

  @override
  String get carrySentBody =>
      'Nous avons prévenu l’expéditeur. Il peut vous demander de transporter ce colis.';

  @override
  String get carrySentPartialBody =>
      'Nous avons prévenu l’expéditeur. Il peut modifier son colis pour l’adapter à votre trajet, puis vous demander de le transporter.';

  @override
  String partialPickupMoves(String city, int km) {
    return 'Ce trajet part de $city, à $km km de votre ville de retrait.';
  }

  @override
  String partialDeliveryMoves(String city, int km) {
    return 'Ce trajet arrive à $city, à $km km de votre ville de livraison.';
  }

  @override
  String get partialPickupCityDiffers =>
      'Le trajet ne part pas de la ville de retrait du colis.';

  @override
  String get partialDeliveryCityDiffers =>
      'Le trajet n’arrive pas dans la ville de livraison du colis.';

  @override
  String get partialPickupDates => 'Les dates de retrait devraient changer.';

  @override
  String get partialDeadline => 'Arriverait après la date limite de livraison.';

  @override
  String get partialLabelNearbyPickupAndDelivery =>
      'Autres villes de retrait et de livraison';

  @override
  String get partialLabelNearbyDelivery => 'Autre ville de livraison';

  @override
  String get partialLabelNearbyPickup => 'Autre ville de retrait';

  @override
  String get partialLabelDates => 'Dates différentes';

  @override
  String get carryIncompatible => 'Ce colis ne correspond pas à ce trajet :';

  @override
  String get carryDailyCap =>
      'Vous avez atteint la limite du jour pour « Je peux le transporter ». Réessayez demain.';

  @override
  String get carryRequestGone => 'Ce colis n’est plus ouvert.';

  @override
  String get carryJourneyGone => 'Ce trajet n’est plus disponible.';

  @override
  String get rejectCapacity =>
      'Il ne reste pas assez de place sur chaque tronçon.';

  @override
  String get rejectDeadline => 'Il arriverait après la date limite.';

  @override
  String get discoveryPickupTimePassed => 'Heure de retrait dépassée';

  @override
  String get rejectPickupWindow =>
      'Le colis ne peut pas être récupéré pendant le créneau prévu.';

  @override
  String get rejectPickupStop =>
      'Ce trajet ne s’arrête pas dans la ville ou le pays de retrait du colis.';

  @override
  String get rejectDeliveryStop =>
      'Ce trajet ne s’arrête pas dans la ville ou le pays de livraison du colis.';

  @override
  String get rejectTiming =>
      'Ce trajet va dans l’autre sens ou dans le mauvais ordre.';

  @override
  String get rejectTripTiming =>
      'Ce trajet a déjà quitté la ville de retrait du colis, ou n’y prend plus de colis.';

  @override
  String get rejectRoute =>
      'Le détour par rapport à l’itinéraire est trop important.';

  @override
  String get rejectPlaceUnavailable =>
      'Un des lieux n’est pas disponible pour la mise en relation pour le moment.';

  @override
  String get rejectClosed => 'L’un des deux n’est plus ouvert.';

  @override
  String get rejectVerification =>
      'La vérification du voyageur n’est pas terminée.';

  @override
  String get rejectItem =>
      'Cet objet ne peut pas être transporté sur ce trajet.';

  @override
  String get rejectGeneric => 'Le trajet et le colis ne correspondent pas.';

  @override
  String get focusTripMissingTitle => 'Ce trajet ne convient pas à ce colis';

  @override
  String get focusTripMissingBody =>
      'Ce trajet ne figure pas dans votre liste de voyageurs compatibles.';

  @override
  String tripLeaves(String date) {
    return 'Part le $date';
  }

  @override
  String get tripSpace => 'Place disponible';

  @override
  String tripSpaceLeft(String kg) {
    return 'Il reste $kg kg';
  }

  @override
  String get tripSpaceLeftUnderOne => 'Il reste moins de 1 kg';

  @override
  String get tripPreviewSubtitle =>
      'Rien n’est réservé sans l’accord du voyageur.';

  @override
  String get tripChooseParcel => 'Choisissez l’un de vos colis';

  @override
  String get tripPostForRoute => 'Publier un colis pour cet itinéraire';

  @override
  String requestCardDeadline(String date) {
    return 'Avant le $date';
  }

  @override
  String get requestOfferedReward => 'Rémunération proposée';

  @override
  String publicRatingA11y(String rating) {
    return 'Noté $rating sur 5';
  }

  @override
  String get profileNoUsualRoutes => 'Aucun itinéraire habituel affiché';

  @override
  String get homePeopleSenderTitle => 'Voyageurs sur Wassla';

  @override
  String get homePeopleEmptyTitle => 'Aucun profil public pour l’instant';

  @override
  String get homePeopleEmptyBody =>
      'Les personnes qui choisissent d’afficher un profil public apparaîtront ici.';

  @override
  String get optInTitle => 'Soyez visible sur Wassla';

  @override
  String get optInBody =>
      'Laissez les expéditeurs et les voyageurs vous trouver. Seuls votre prénom, vos badges de confiance et les itinéraires que vous choisissez sont affichés.';

  @override
  String get optInPreviewLabel => 'Voici ce que les autres verraient';

  @override
  String get optInShow => 'Afficher mon profil';

  @override
  String get optInNotNow => 'Pas maintenant';

  @override
  String get personTitle => 'Profil';

  @override
  String get personGoneTitle => 'Profil indisponible';

  @override
  String get personUsualRoutes => 'Itinéraires habituels';

  @override
  String personAlertHint(String name) {
    return 'Activez une alerte pour être prévenu quand $name publie sur un itinéraire.';
  }

  @override
  String personNoUsualRoutes(String name) {
    return '$name n’a pas ajouté d’itinéraires habituels.';
  }

  @override
  String personRequests(String name) {
    return 'Colis proposés par $name';
  }

  @override
  String personNothingListed(String name) {
    return '$name n’a aucun trajet en cours ni colis ouvert pour le moment.';
  }

  @override
  String get publicShownTitle => 'Ce que les autres voient';

  @override
  String get publicNeverTitle => 'Toujours privé';

  @override
  String get publicShowSwitch => 'Profil visible';

  @override
  String get publicProfileOn => 'Votre profil public est activé';

  @override
  String get publicHiddenNotice =>
      'Votre profil n’est actuellement pas visible par les autres.';

  @override
  String get publicRoutesTitle => 'Vos trajets habituels';

  @override
  String get publicRoutesLimit => 'Vous pouvez montrer trois trajets au plus.';

  @override
  String get publicRouteAdd => 'Ajouter un trajet';

  @override
  String get publicRouteFrom => 'Trajet habituel : départ';

  @override
  String get publicRouteTo => 'Trajet habituel : arrivée';

  @override
  String publicRouteRemove(String route) {
    return 'Supprimer $route';
  }

  @override
  String get publicRouteDuplicate =>
      'Cet itinéraire figure déjà sur votre profil.';

  @override
  String get publicPreviewVisible =>
      'Voici ce que les autres voient actuellement.';

  @override
  String get publicPreviewHidden =>
      'Voici ce que les autres verraient si vous l’activiez.';

  @override
  String get journeyModeSea => 'Ferry';

  @override
  String get routeSeaMode => 'Ferry';

  @override
  String get routeSeaSwitchedOff =>
      'Les traversées en ferry sont désactivées pour le moment.';

  @override
  String get routeSeaTicketNote =>
      'Une traversée en ferry doit être justifiée par votre billet avant la mise en ligne du trajet. Vous l’ajoutez après l’enregistrement.';

  @override
  String get routeSeaRefusedSwitchedOff =>
      'Les traversées en ferry sont désactivées en ce moment. Choisissez un autre moyen pour ce tronçon.';

  @override
  String get routeSeaRefusedNoCrossing =>
      'Aucune ligne de ferry ne relie ces deux villes dans ce sens pour le moment.';

  @override
  String get routeSeaRefusedNotPort =>
      'Un ferry relie des villes portuaires. Choisissez la ville, pas un aéroport, pour chaque extrémité de ce tronçon.';

  @override
  String get routeSeaLinesFailedTitle =>
      'Les lignes de ferry n’ont pas pu être chargées';

  @override
  String get routeSeaLinesFailedBody =>
      'Les vols et les trajets en voiture fonctionnent normalement. Réessayez pour ajouter une traversée en ferry.';

  @override
  String get routeErrorSeaRefused =>
      'Une traversée en ferry de votre trajet n’est pas utilisable pour le moment. Le motif est indiqué sur ce tronçon.';

  @override
  String get journeyErrorStopInvalid =>
      'Les options de remise d’un de vos arrêts ne sont pas valides. Vérifiez les options de chaque arrêt.';

  @override
  String get journeyErrorRoutesInvalid =>
      'Ces trajets de prise en charge et de remise ne sont pas valides. Gardez au moins un trajet activé et réessayez.';

  @override
  String get routeOfferedTitle => 'Où pouvez-vous transporter des colis ?';

  @override
  String get routePresetAll => 'Tous les trajets';

  @override
  String get routePresetInternational => 'International uniquement';

  @override
  String get routePresetFinalDestination => 'Vers ma destination finale';

  @override
  String get routePresetCustom => 'Personnalisé';

  @override
  String get routePairDomestic => 'National';

  @override
  String get routePairInternational => 'International';

  @override
  String get routeLastPairLocked => 'Au moins un trajet doit rester activé.';

  @override
  String routeSummaryOn(int on, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total trajets activés',
      one: '1 trajet activé',
    );
    return '$on sur $_temp0';
  }

  @override
  String get routeCapacityMore => 'Plus d’options de capacité';

  @override
  String get routeCapacityMoreHelp =>
      'Facultatif. Laissez un champ vide pour ne fixer aucune limite.';

  @override
  String get routeParcelsLabel => 'Nombre de colis (facultatif)';

  @override
  String get routeParcelsInvalid =>
      'Saisissez un nombre entier de colis entre 1 et 10 000.';

  @override
  String get routeHandoverWindowFrom => 'De';

  @override
  String get routeHandoverWindowTo => 'Jusqu’à';

  @override
  String get routeHandoverNoteLabel => 'Note (facultatif)';

  @override
  String get routeHandoverNoteHint =>
      'Par exemple : rendez-vous au café près du terminal des ferries.';

  @override
  String get routeHandoverNoteSeen =>
      'Vous seul le voyez, jusqu’à ce qu’une livraison passant par cet arrêt soit payée. L’expéditeur de cette livraison le voit alors aussi.';

  @override
  String get routeWindowIncomplete =>
      'Indiquez un début et une fin, ou supprimez la plage.';

  @override
  String get routeWindowOrder => 'La plage doit se terminer après son début.';

  @override
  String get routeWindowOutside =>
      'La plage doit se situer entre votre arrivée à cet arrêt et votre départ.';

  @override
  String get routeCarryTitle => 'Ce que vous transportez';

  @override
  String get routeCarryHelp =>
      'Désactivez ce que vous refusez. Développez un groupe pour choisir ses articles. Les expéditeurs ne vous trouvent que pour les colis que vous acceptez.';

  @override
  String get routeCarryLastOne =>
      'Au moins un type d’objet doit rester activé.';

  @override
  String routeCarryAcceptedCount(int accepted, int total) {
    return '$accepted sur $total acceptés';
  }

  @override
  String get routeMaxParcelLabel => 'Colis le plus grand que j’accepte';

  @override
  String get routeMaxParcelAny => 'Toutes tailles';

  @override
  String get routeMaxParcelAnyHelp => 'Aucune limite de taille';

  @override
  String get journeyStepRoute => 'Trajet';

  @override
  String get journeyStepLegs => 'Transport et horaires';

  @override
  String get journeyStepCapacity => 'Capacité';

  @override
  String get journeyStepReview => 'Vérification';

  @override
  String get journeyRouteWhere => 'Où allez-vous ?';

  @override
  String get journeyCapacityTitle => 'Combien de kilos pouvez-vous prendre ?';

  @override
  String get journeyCapacityHelp =>
      'Une seule capacité pour tout le trajet. Un colis n’occupe de la place que sur les étapes qu’il parcourt.';

  @override
  String get journeyCapacityPerLeg =>
      'Ma capacité diffère sur certaines étapes';

  @override
  String get journeyPickupRolePickup => 'Prise en charge';

  @override
  String get journeyPickupRoleDropoff => 'Remise';

  @override
  String get journeyPickupRoleBoth => 'Prise en charge et remise';

  @override
  String get journeyPickupOtherTimes => 'Autres horaires';

  @override
  String get journeyPickupNoWindow =>
      'Aucun horaire : vous conviendrez d’un moment dans le chat.';

  @override
  String get journeyPickupWindowRemove => 'Retirer';

  @override
  String journeyPickupWindowSameDay(
    String city,
    String from,
    String to,
    String date,
  ) {
    return 'Les expéditeurs peuvent vous retrouver à $city de $from à $to, le $date (heure de $city)';
  }

  @override
  String journeyPickupWindow(String city, String from, String to) {
    return 'Les expéditeurs peuvent vous retrouver à $city du $from au $to (heure de $city)';
  }

  @override
  String get journeyReviewTitle => 'C’est bien votre trajet ?';

  @override
  String get journeyPauseAction => 'Mettre en pause';

  @override
  String get journeyPauseConfirmTitle => 'Mettre ce trajet en pause ?';

  @override
  String get journeyPauseConfirmBody =>
      'Les expéditeurs ne le trouvent plus et personne ne peut y faire de nouvelle offre. Les livraisons déjà payées continuent, et une offre en attente ne peut pas être acceptée avant la reprise.';

  @override
  String get journeyPaused => 'Trajet mis en pause.';

  @override
  String get journeyResumeAction => 'Reprendre le trajet';

  @override
  String get journeyResumed => 'Trajet repris.';

  @override
  String get journeyPausedBannerTitle => 'Ce trajet est en pause';

  @override
  String get journeyPausedBannerBody =>
      'Les expéditeurs ne le trouvent pas et les offres ne peuvent pas être acceptées. Les livraisons déjà payées continuent normalement.';

  @override
  String get journeyPausedStaffBody =>
      'Wassla a mis ce trajet en pause. Contactez l’assistance pour le faire reprendre.';

  @override
  String get journeyErrorNotPausable =>
      'Ce trajet ne peut pas être mis en pause dans son état actuel.';

  @override
  String get journeyErrorPausedByStaff =>
      'Wassla a mis ce trajet en pause : seule l’assistance peut le reprendre.';

  @override
  String journeyCapacityParcelsValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis',
      one: '1 colis',
    );
    return '$_temp0';
  }

  @override
  String get journeyHandoverTitle => 'Remise à vos arrêts';

  @override
  String journeyHandoverWindow(String from, String to) {
    return 'Entre le $from et le $to';
  }

  @override
  String get journeyCarryTitle => 'Ce que vous transportez';

  @override
  String get journeyCarryAll => 'Accepte tous les types d’objets';

  @override
  String journeyCarryRefuses(String items) {
    return 'Refuse : $items';
  }

  @override
  String get journeyCarryNoFragile => 'Pas d’objets fragiles';

  @override
  String journeyCarriesRoutes(String routes) {
    return 'Transporte des colis : $routes';
  }

  @override
  String journeyBiggestParcel(String size) {
    return 'Colis le plus grand : $size';
  }

  @override
  String get proofExplainerSea =>
      'Billet de ferry ou réservation. On vérifie, puis vous pouvez publier votre trajet.';

  @override
  String get proofExplainerSeaAuto =>
      'Billet de ferry ou réservation. Une fois que tout est approuvé, votre trajet est mis en ligne automatiquement.';

  @override
  String get proofChecklistTitle => 'Tout est lisible ?';

  @override
  String get proofChecklistFlight =>
      'Votre nom, le vol, la date et les deux aéroports.';

  @override
  String get proofChecklistSea =>
      'Votre nom, le ferry, la date et les deux ports.';

  @override
  String get rejectSea =>
      'Une ligne de ferry de ce trajet n’est pas disponible pour le moment.';

  @override
  String get rejectPaused => 'Le voyageur a mis ce trajet en pause.';

  @override
  String get rejectHandover =>
      'Le voyageur ne fait pas de remise aux endroits dont vous avez besoin.';

  @override
  String get rejectNotAccepted => 'Le voyageur n’accepte pas ce type d’objet.';

  @override
  String get rejectVolume =>
      'Il ne reste pas assez de place pour la taille de ce colis.';

  @override
  String get rejectParcelSlots =>
      'Le voyageur n’a plus de place pour un colis.';

  @override
  String get findTravelersSeaProofApproved => 'Billet de ferry vérifié';

  @override
  String get findTravelersCaveatVolume =>
      'Ce voyageur limite le volume et votre demande n’a pas de dimensions : nous n’avons pas pu vérifier que votre colis tient. Il décide à l’acceptation.';

  @override
  String get staleJourneyPaused =>
      'Ce trajet est en pause : rien ne peut y être accepté avant sa reprise.';

  @override
  String get dealHandoverTitle => 'Où et quand se retrouver';

  @override
  String get dealHandoverPickup => 'Prise en charge';

  @override
  String get dealHandoverDropoff => 'Remise';

  @override
  String get trackingNumberLabel => 'Numéro de suivi';

  @override
  String get trackingNumberCopy => 'Copier le numéro de suivi';

  @override
  String get trackingNumberCopied => 'Numéro de suivi copié';

  @override
  String get progressTitle => 'Avancement du trajet';

  @override
  String get progressIntro =>
      'Dites aux expéditeurs comment se passe votre trajet. Ils voient votre information indiquée comme signalée par vous. Elle ne déclenche jamais de paiement.';

  @override
  String get progressReportedAtPort => 'Au port';

  @override
  String get progressReportedDeparted => 'Parti';

  @override
  String get progressReportedArrived => 'Arrivé';

  @override
  String get progressStepFlightDeparted => 'Embarqué';

  @override
  String get progressStepFlightArrived => 'Atterri';

  @override
  String get progressStepDriveDeparted => 'Parti';

  @override
  String get progressStepDriveArrived => 'Arrivé';

  @override
  String get progressStepSeaDeparted => 'Départ du ferry';

  @override
  String get progressStepSeaArrived => 'Arrivée du ferry';

  @override
  String progressAvailableFrom(String time) {
    return 'Disponible après $time.';
  }

  @override
  String get progressNeedsNetwork =>
      'Nécessite une connexion. Rien n’est enregistré pour plus tard.';

  @override
  String get progressUndo => 'Annuler';

  @override
  String get progressUndoHint =>
      'Vous pouvez annuler une information pendant 10 minutes.';

  @override
  String get progressSent => 'Information transmise aux expéditeurs.';

  @override
  String get progressUndone => 'Information retirée.';

  @override
  String get progressErrorOffline =>
      'Pas de connexion : votre information n’a pas été envoyée. Réessayez une fois reconnecté.';

  @override
  String get progressErrorTooEarly => 'C’est trop tôt pour le signaler.';

  @override
  String get progressErrorOutOfOrder =>
      'Cette étape ne vient pas maintenant. Tirez vers le bas pour actualiser.';

  @override
  String get progressErrorNotReportable =>
      'Ce trajet ne peut pas recevoir d’informations pour le moment.';

  @override
  String get progressErrorUndoClosed =>
      'Les 10 minutes pour annuler cette information sont écoulées.';

  @override
  String get progressErrorHasFollowup =>
      'Une information plus récente en dépend, elle ne peut donc pas être annulée.';

  @override
  String progressQuestionDeparted(String place) {
    return 'Avez-vous quitté $place ?';
  }

  @override
  String get progressQuestionDepartedBare => 'Vous êtes en route ?';

  @override
  String progressQuestionArrived(String place) {
    return 'Vous êtes à $place ?';
  }

  @override
  String get progressQuestionArrivedBare => 'Vous êtes sur place ?';

  @override
  String progressQuestionAtPort(String place) {
    return 'Êtes-vous au port de $place ?';
  }

  @override
  String get progressQuestionAtPortBare => 'Êtes-vous au port ?';

  @override
  String progressQuestionFlightDeparted(String place) {
    return 'Avez-vous embarqué dans votre vol depuis $place ?';
  }

  @override
  String get progressQuestionFlightDepartedBare => 'Vous êtes dans l’avion ?';

  @override
  String progressQuestionFlightArrived(String place) {
    return 'Avez-vous atterri à $place ?';
  }

  @override
  String get progressQuestionFlightArrivedBare => 'Avez-vous atterri ?';

  @override
  String progressQuestionDriveDeparted(String place) {
    return 'Avez-vous quitté $place ?';
  }

  @override
  String get progressQuestionDriveDepartedBare => 'Vous êtes en route ?';

  @override
  String progressQuestionDriveArrived(String place) {
    return 'Vous êtes à $place ?';
  }

  @override
  String get progressQuestionDriveArrivedBare => 'Vous êtes sur place ?';

  @override
  String progressQuestionSeaDeparted(String place) {
    return 'Votre ferry a-t-il quitté $place ?';
  }

  @override
  String get progressQuestionSeaDepartedBare => 'Votre ferry est-il parti ?';

  @override
  String progressQuestionSeaArrived(String place) {
    return 'Votre ferry est-il arrivé à $place ?';
  }

  @override
  String get progressQuestionSeaArrivedBare => 'Votre ferry est-il arrivé ?';

  @override
  String get progressYesDeparted => 'Oui, je suis parti';

  @override
  String get progressYesArrived => 'Oui, je suis arrivé';

  @override
  String get progressYesAtPort => 'Oui, je suis là';

  @override
  String get progressYesFlightDeparted => 'Oui, je suis à bord';

  @override
  String get progressYesFlightArrived => 'J’ai atterri';

  @override
  String get progressYesDriveDeparted => 'Oui, je suis parti';

  @override
  String get progressYesDriveArrived => 'Oui, je suis arrivé';

  @override
  String get progressYesSea => 'Oui';

  @override
  String progressEventConfirmed(String step, String time) {
    return '$step le $time';
  }

  @override
  String get progressEventConfirmedBy => 'Confirmé par le voyageur';

  @override
  String get progressEventConfirmedByYou => 'Confirmé par vous';

  @override
  String progressEventEstimate(String time) {
    return 'Désormais prévu le $time';
  }

  @override
  String progressEventEstimateNote(String scheduled) {
    return 'Estimation du voyageur · prévu le $scheduled';
  }

  @override
  String progressEventEstimateNoteYou(String scheduled) {
    return 'Votre estimation · prévu le $scheduled';
  }

  @override
  String progressEventDue(String time) {
    return 'Attendu le $time';
  }

  @override
  String get progressEventDueNote =>
      'En attente de la confirmation du voyageur';

  @override
  String get progressEventDueNoteYou => 'En attente de votre confirmation';

  @override
  String progressEventScheduled(String time) {
    return 'Prévu le $time';
  }

  @override
  String progressEventNotReported(String step) {
    return '$step : non signalé';
  }

  @override
  String progressCityTime(String time, String city) {
    return '$time, heure locale à $city';
  }

  @override
  String progressTimeScheduled(String time) {
    return 'Prévu à $time';
  }

  @override
  String progressTimeEstimate(String time) {
    return 'Votre estimation : $time';
  }

  @override
  String get progressQuestionNote =>
      'Tous les expéditeurs de cette étape sont informés.';

  @override
  String get progressAskLater => 'Plus tard';

  @override
  String progressSnoozedUntil(String time) {
    return 'Nous vous le demanderons à nouveau à $time';
  }

  @override
  String get progressRunningLate => 'Je suis en retard';

  @override
  String get reminderAnswerSent =>
      'C’est fait. Vos expéditeurs peuvent le voir.';

  @override
  String reminderAnswerSnoozed(String time) {
    return 'Nous vous redemanderons à $time.';
  }

  @override
  String get reminderAnswerAlready =>
      'Déjà répondu. Ouvrez Wassla pour voir votre trajet.';

  @override
  String get reminderAnswerFailed =>
      'Votre réponse n’a pas pu être envoyée. Touchez pour répondre dans Wassla.';

  @override
  String get progressDelayTitle => 'En retard ?';

  @override
  String get progressDelayQuestionBoard =>
      'À quelle heure pensez-vous embarquer maintenant ?';

  @override
  String get progressDelayQuestionLeave =>
      'À quelle heure pensez-vous partir maintenant ?';

  @override
  String get progressDelayQuestionLand =>
      'À quelle heure pensez-vous atterrir maintenant ?';

  @override
  String get progressDelayQuestionArrive =>
      'À quelle heure pensez-vous arriver maintenant ?';

  @override
  String get progressDelayIn30 => 'Dans 30 minutes';

  @override
  String get progressDelayIn1Hour => 'Dans 1 heure';

  @override
  String get progressDelayIn2Hours => 'Dans 2 heures';

  @override
  String get progressDelayLate30 => '30 minutes de retard';

  @override
  String get progressDelayLate1Hour => '1 heure de retard';

  @override
  String get progressDelayLate2Hours => '2 heures de retard';

  @override
  String get progressDelayOther => 'Autre heure';

  @override
  String progressDelayNewTime(String time) {
    return 'Nouvelle heure : $time';
  }

  @override
  String get progressDelaySubmit => 'Prévenir mes expéditeurs';

  @override
  String get progressDelayNote =>
      'Tous les expéditeurs ayant un colis sur cette étape le verront, indiqué comme votre estimation.';

  @override
  String get progressDelayChangeTimes => 'Modifier les horaires du trajet';

  @override
  String get progressErrorEstimateClosed =>
      'Cette étape est déjà faite, il n’y a rien à modifier.';

  @override
  String get progressErrorEstimateInPast => 'Choisissez une heure future.';

  @override
  String get progressErrorEstimateTooLate =>
      'Cela dépasse 48 heures après l’heure prévue. Modifiez plutôt les horaires du trajet.';

  @override
  String get progressErrorEstimateOrder =>
      'L’arrivée doit être après le départ.';

  @override
  String get trackingTitle => 'Où est votre colis';

  @override
  String get trackingSubtitle =>
      'Signalé par votre voyageur, pas par GPS. Heures locales de chaque ville. Seul le code du destinataire marque la livraison.';

  @override
  String get trackingTitleTraveler => 'Le colis que vous transportez';

  @override
  String get trackingSubtitleTraveler =>
      'Heures locales de chaque ville. Saisissez le code du destinataire à la livraison pour marquer le colis comme livré.';

  @override
  String get problemsTitle => 'Problèmes signalés';

  @override
  String get problemReportAction => 'Signaler un problème';

  @override
  String get problemSheetTitle => 'Signaler un problème';

  @override
  String get problemSheetIntro =>
      'Qu’est-ce qui ne va pas avec cette livraison ?';

  @override
  String get problemKindSenderUnavailable => 'L’expéditeur n’est pas venu';

  @override
  String get problemKindTravelerNoShow => 'Le voyageur n’est pas venu';

  @override
  String get problemKindRecipientUnavailable =>
      'Le destinataire n’est pas disponible';

  @override
  String get problemKindParcelMismatch =>
      'Le colis ne correspond pas à la description';

  @override
  String get problemKindParcelDamaged => 'Le colis est abîmé';

  @override
  String get problemKindPickupRefused => 'Colis refusé au retrait';

  @override
  String get problemKindParcelLost => 'Le colis est perdu';

  @override
  String get problemKindParcelStolen => 'Le colis a été volé';

  @override
  String get problemKindParcelSeized => 'Le colis a été saisi';

  @override
  String get problemKindParcelDelayed => 'Le colis est en retard';

  @override
  String get problemKindNotDelivered => 'Le colis n’a pas été livré';

  @override
  String get problemClaimLabel => 'Montant réclamé pour le colis (facultatif)';

  @override
  String get problemClaimHelp =>
      'Seuls vous et Wassla y avez accès. L’indemnisation n’est pas garantie.';

  @override
  String get problemClaimInvalid =>
      'Saisissez un montant positif en euros, avec deux décimales au maximum.';

  @override
  String get problemClaimPending => 'Demande à l’étude';

  @override
  String get problemClaimRecorded => 'Demande enregistrée';

  @override
  String get problemClaimDeclined => 'Demande refusée';

  @override
  String get problemBeforePickup => 'Avant le retrait';

  @override
  String get problemInTransit => 'En cours de livraison';

  @override
  String get problemDelivered => 'Après la livraison';

  @override
  String get problemPhotoIntro =>
      'Photo facultative réservée à l’équipe Wassla. JPEG ou PNG, 10 Mo maximum.';

  @override
  String get problemPhotoReadyTitle => 'Signalement enregistré';

  @override
  String get problemSendPhoto => 'Envoyer la photo';

  @override
  String get problemPhotoReady => 'Photo sélectionnée';

  @override
  String get problemPhotoAttached => 'Photo transmise à l’équipe Wassla';

  @override
  String get problemPhotoPartial =>
      'Signalement enregistré, mais la photo n’a pas été envoyée. Réessayez d’envoyer uniquement la photo.';

  @override
  String get problemPhotoInvalid =>
      'Choisissez une photo JPEG ou PNG de 10 Mo maximum.';

  @override
  String get problemPhotoClosed =>
      'Signalement enregistré. Il n’est plus possible d’ajouter une photo.';

  @override
  String get problemDuplicate =>
      'Un signalement existe déjà. Consultez-le dans les détails de la livraison.';

  @override
  String get problemKindTripDisrupted => 'Le trajet est annulé ou retardé';

  @override
  String get problemKindCustomsDelay => 'Retenu à la douane';

  @override
  String get problemKindOther => 'Autre chose';

  @override
  String get problemNoteLabel => 'Que s’est-il passé ? (facultatif)';

  @override
  String get problemNoteHint =>
      'Les deux parties verront cette note. Évitez les informations privées.';

  @override
  String get problemNextBody =>
      'Cela enregistre le problème pour que Wassla l’examine. Cela n’annule pas la livraison et ne rembourse personne à soi seul.';

  @override
  String get problemPhotoOnlyStaff => 'Seule notre équipe la voit';

  @override
  String get problemDoesNotStopMoney =>
      'Un signalement n’arrête pas le paiement. Ouvrez un litige pour cela.';

  @override
  String get problemSendAction => 'Envoyer le signalement';

  @override
  String get problemReportedByYou => 'Signalé par vous';

  @override
  String get problemReportedByOther => 'Signalé par l’autre personne';

  @override
  String get problemStatusOpen => 'Envoyé';

  @override
  String get problemStatusEscalated => 'Chez l’équipe Wassla';

  @override
  String get problemStatusAcknowledged => 'En cours d’examen';

  @override
  String get problemStatusClosed => 'Clos';

  @override
  String get problemErrorOffline =>
      'Pas de connexion. Rien n’a été envoyé. Réessayez une fois en ligne.';

  @override
  String get problemErrorNoShowClosed =>
      'Impossible de le signaler pour le moment. L’heure de remise n’est peut-être pas encore arrivée, ou le colis est déjà récupéré.';

  @override
  String get problemErrorNotAllowed =>
      'Cette livraison ne peut pas recevoir de signalement pour le moment.';

  @override
  String get problemErrorNoteTooLong =>
      'La note est trop longue. Gardez moins de 1 000 caractères.';

  @override
  String get noShowActionSender => 'L’expéditeur n’est pas venu';

  @override
  String get noShowActionTraveler => 'Le voyageur n’est pas venu';

  @override
  String get noShowSheetIntro =>
      'Dites-nous si l’autre personne ne s’est pas présentée pour la remise.';

  @override
  String get noShowNextBody =>
      'L’équipe Wassla va l’examiner. Rien n’est annulé ni remboursé pour le moment.';

  @override
  String get noShowSendAction => 'Envoyer à Wassla';

  @override
  String get noShowReportedSender =>
      'Vous avez signalé que l’expéditeur n’est pas venu';

  @override
  String get noShowReportedTraveler =>
      'Vous avez signalé que le voyageur n’est pas venu';

  @override
  String get noShowMessageInChat => 'Écrire dans la discussion';

  @override
  String get noShowReplyInChat => 'Répondre dans la discussion';

  @override
  String get noShowAgainstSenderTitle =>
      'Le voyageur dit que vous n’êtes pas venu';

  @override
  String get noShowAgainstSenderBody =>
      'En cas de malentendu, écrivez-lui dans la discussion. L’équipe Wassla va l’examiner. Rien n’est annulé ni remboursé pour le moment.';

  @override
  String get noShowAgainstTravelerTitle =>
      'L’expéditeur dit que vous n’êtes pas venu';

  @override
  String get noShowAgainstTravelerBody =>
      'En cas de malentendu, écrivez-lui dans la discussion. L’équipe Wassla va l’examiner. Rien n’est annulé ni remboursé pour le moment.';

  @override
  String get scheduleDeparture => 'Départ';

  @override
  String get scheduleArrival => 'Arrivée';

  @override
  String get schedulePickup => 'Remise du colis';

  @override
  String get scheduleParcelFallback => 'Un colis';

  @override
  String get scheduleReasonDeadline =>
      'La nouvelle arrivée est après votre date limite.';

  @override
  String get scheduleReasonShift =>
      'L’arrivée se décale de plus que la marge autorisée.';

  @override
  String get scheduleReasonPickup => 'L’heure de remise change.';

  @override
  String scheduleWaitingPill(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'En attente de $count expéditeurs',
      one: 'En attente d’1 expéditeur',
    );
    return '$_temp0';
  }

  @override
  String get scheduleWaitingBody =>
      'Votre trajet garde ses horaires actuels tant que chaque expéditeur concerné n’a pas répondu.';

  @override
  String get scheduleSendersTitle => 'Expéditeurs sollicités';

  @override
  String get scheduleConsentPending => 'En attente';

  @override
  String get scheduleConsentAccepted => 'D’accord';

  @override
  String get scheduleConsentDeclined => 'Refusé';

  @override
  String get scheduleWithdrawAction => 'Retirer les nouveaux horaires';

  @override
  String get scheduleWithdrawn => 'Les nouveaux horaires ont été retirés.';

  @override
  String get scheduleWithdrawnByYou =>
      'Vous avez retiré les derniers nouveaux horaires. Votre trajet garde ses horaires précédents.';

  @override
  String get scheduleWithdrawnNoLongerValid =>
      'Les derniers nouveaux horaires ont été abandonnés car le trajet a avancé. Votre trajet garde ses horaires actuels.';

  @override
  String get scheduleChangeTitle => 'Changer les horaires';

  @override
  String get scheduleChangeIntro =>
      'Choisissez les nouveaux horaires. Vous verrez qui est concerné avant tout envoi.';

  @override
  String get scheduleStopsNote =>
      'Seuls les horaires peuvent changer sur un trajet en cours. Pour ajouter ou retirer une étape, annulez le trajet et créez-en un nouveau.';

  @override
  String get scheduleReviewAction => 'Suivant';

  @override
  String get scheduleReviewTitle => 'Vos nouveaux horaires';

  @override
  String get scheduleEditTimes => 'Changer les horaires';

  @override
  String get scheduleSendAction => 'Demander aux expéditeurs';

  @override
  String get scheduleApplyAction => 'Enregistrer les horaires';

  @override
  String get scheduleAppliesAtOnceTitle => 'Personne n’a à dire oui';

  @override
  String get scheduleAppliesAtOnceBody =>
      'Les nouveaux horaires s’appliquent dès l’enregistrement. On prévient les expéditeurs concernés.';

  @override
  String scheduleWaitsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count expéditeurs doivent dire oui',
      one: 'L’expéditeur doit dire oui',
    );
    return '$_temp0';
  }

  @override
  String get scheduleWaitsBody => 'D’ici là, rien ne change.';

  @override
  String get scheduleNoParcelsAffected =>
      'Aucun colis n’est concerné par ces horaires.';

  @override
  String get scheduleMustAgreeTitle => 'Qui doit dire oui';

  @override
  String get scheduleToldTitle => 'Qui sera prévenu';

  @override
  String get scheduleReasonLabel => 'Expliquez pourquoi (facultatif)';

  @override
  String get scheduleReasonHint => 'Mon vol est retardé.';

  @override
  String scheduleSentToSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Envoyé. En attente de $count expéditeurs.',
      one: 'Envoyé. En attente d’1 expéditeur.',
    );
    return '$_temp0';
  }

  @override
  String get scheduleApplied =>
      'Nouveaux horaires enregistrés. Les expéditeurs concernés sont prévenus.';

  @override
  String get scheduleErrorOffline =>
      'Pas de connexion. Rien n’a été modifié. Réessayez une fois en ligne.';

  @override
  String get scheduleErrorNotReschedulable =>
      'Les horaires ne peuvent changer que sur un trajet publié et non terminé.';

  @override
  String get scheduleErrorEmpty =>
      'Ce sont déjà les horaires en vigueur. Modifiez-en au moins un.';

  @override
  String get scheduleErrorPending =>
      'De nouveaux horaires attendent déjà les expéditeurs. Retirez-les d’abord pour en envoyer d’autres.';

  @override
  String get scheduleErrorLegArrived =>
      'Une étape déjà arrivée ne peut plus changer.';

  @override
  String get scheduleErrorLegDeparted =>
      'Une étape déjà partie garde son départ. Seule son arrivée peut changer.';

  @override
  String get scheduleErrorDepartureInPast =>
      'Un départ ne peut pas être dans le passé.';

  @override
  String get scheduleErrorNotWaiting =>
      'Ces nouveaux horaires ne sont plus en attente. L’écran a été actualisé.';

  @override
  String get scheduleAnswerTitle => 'Nouveaux horaires';

  @override
  String get scheduleNoneTitle => 'Aucun changement d’horaires';

  @override
  String get scheduleNoneBody =>
      'Le voyageur n’a pas changé les horaires de cette livraison.';

  @override
  String get scheduleAskedHeadline => 'Le voyageur a changé les horaires';

  @override
  String get scheduleYouAcceptedHeadline =>
      'Vous avez accepté les nouveaux horaires';

  @override
  String get scheduleYouDeclinedHeadline =>
      'Vous avez refusé les nouveaux horaires';

  @override
  String get scheduleAppliedHeadline => 'Les nouveaux horaires sont en vigueur';

  @override
  String get scheduleAppliedBody =>
      'Le trajet du voyageur suit désormais les horaires ci-dessous.';

  @override
  String get scheduleWithdrawnHeadline =>
      'Les nouveaux horaires ont été retirés';

  @override
  String get scheduleWithdrawnBody =>
      'Rien ne change pour votre livraison. Les horaires précédents restent valables.';

  @override
  String get scheduleInformedHeadline => 'Les horaires du voyageur ont changé';

  @override
  String get scheduleInformedBody =>
      'Votre colis a déjà été récupéré, votre accord n’est donc pas demandé. L’arrivée convenue au paiement continue de vous protéger. En cas de souci, vous pouvez signaler un problème ou ouvrir un litige.';

  @override
  String get scheduleLegsTitle => 'Étapes modifiées';

  @override
  String get scheduleAcceptAction => 'Oui, ça me va';

  @override
  String get scheduleAcceptInstead =>
      'Accepter finalement les nouveaux horaires';

  @override
  String get scheduleDeclineAction => 'Non';

  @override
  String get scheduleDeclineInstead => 'Refuser finalement';

  @override
  String get scheduleDeclineKeep => 'Revenir';

  @override
  String get scheduleDeclineConfirmTitle => 'Refuser les nouveaux horaires ?';

  @override
  String get scheduleDeclineConfirmBody =>
      'Rien n’est annulé. Vous pourrez ensuite annuler cette livraison, et comme le voyageur a changé les horaires, cette annulation ne vous est pas imputée. Vous pouvez encore changer d’avis tant que le voyageur n’a pas décidé.';

  @override
  String get scheduleAcceptedSnack =>
      'Vous avez accepté les nouveaux horaires.';

  @override
  String get scheduleDeclinedSnack => 'Vous avez refusé les nouveaux horaires.';

  @override
  String get scheduleIfYouCancelTitle => 'Si vous annulez maintenant';

  @override
  String get scheduleCancelCountsAsTraveler =>
      'Compté comme une annulation du voyageur, car il a changé les horaires.';

  @override
  String get scheduleCancelNotAvailable =>
      'Cette livraison ne peut pas être annulée pour le moment.';

  @override
  String get scheduleInformedActionsTitle => 'En cas de souci';

  @override
  String get scheduleErrorNoAnswerNeeded =>
      'Aucune réponse n’est nécessaire pour cette livraison.';

  @override
  String get scheduleViewAction => 'Voir';

  @override
  String get scheduleDealAskedBody =>
      'Vérifiez les nouveaux horaires et dites-nous s’ils vous conviennent.';

  @override
  String get scheduleDealDeclinedBody =>
      'Vous pouvez annuler cette livraison, et elle ne vous sera pas imputée.';

  @override
  String get scheduleDealAcceptedBody =>
      'Vous avez accepté les nouveaux horaires. Nous attendons les autres expéditeurs.';

  @override
  String get scheduleDealInformedBody =>
      'Les horaires du voyageur ont changé après la remise. Voir les anciens et nouveaux horaires.';

  @override
  String offerAnswerBy(String when) {
    return 'Répondez avant le $when';
  }

  @override
  String offerWaitingUntil(String when) {
    return 'En attente d’une réponse jusqu’au $when';
  }

  @override
  String offerAnswerWithin(String time) {
    return 'Répondez dans les $time';
  }

  @override
  String offerWaitingWithin(String time) {
    return 'En attente d’une réponse, encore $time';
  }

  @override
  String offerMinutesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes',
      one: '1 minute',
      zero: 'moins d’une minute',
    );
    return '$_temp0';
  }

  @override
  String get offerDeadlinePassed => 'Le délai de réponse est écoulé';

  @override
  String offerExpiredOn(String when) {
    return 'Expirée le $when';
  }

  @override
  String get offerExpiredTitle => 'Cette demande a expiré';

  @override
  String get offerExpiredBodySender =>
      'Aucune réponse n’est arrivée à temps. Rien de plus n’a été facturé et votre colis reste ouvert aux autres voyageurs.';

  @override
  String get offerExpiredBodyTraveler =>
      'Aucune réponse n’est arrivée à temps. Rien n’a été réservé ni débité. D’autres colis peuvent convenir à votre trajet.';

  @override
  String get offerExpiredActionSender => 'Trouver un autre voyageur';

  @override
  String get offerExpiredActionTraveler => 'Parcourir les colis';

  @override
  String requestFitsTripHint(String route) {
    return 'Proposé pour votre trajet $route';
  }

  @override
  String get discoveryFocusGoneRequestTitle => 'Ce colis n’est plus ouvert';

  @override
  String get discoveryFocusGoneRequestBody =>
      'Il a peut-être été pris ou retiré. Voici les colis ouverts en ce moment.';

  @override
  String get discoveryFocusGoneTripTitle => 'Ce trajet n’est plus listé';

  @override
  String get discoveryFocusGoneTripBody =>
      'Voici les trajets listés en ce moment.';

  @override
  String get reviewsTitle => 'Avis';

  @override
  String reviewsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count avis',
      one: '1 avis',
    );
    return '$_temp0';
  }

  @override
  String reviewsRatingA11y(String rating, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count avis',
      one: '1 avis',
    );
    return 'Noté $rating sur 5, $_temp0. Ouvre les avis.';
  }

  @override
  String get reviewsEmptyTitle => 'Pas encore d’avis';

  @override
  String get reviewsEmptyBody =>
      'Un avis apparaît ici une fois la livraison notée et l’avis ouvert aux deux parties.';

  @override
  String get reviewsOffTitle => 'Les avis ne sont pas disponibles';

  @override
  String get reviewsOffBody =>
      'Les avis sont désactivés pour le moment. Revenez plus tard.';

  @override
  String get reviewsGoneTitle => 'Ce n’est plus disponible';

  @override
  String get reviewsGoneBody =>
      'Cette personne ou ce trajet n’est plus listé, ses avis ne peuvent donc pas être affichés.';

  @override
  String get reviewsFromSender => 'D’un expéditeur';

  @override
  String get reviewsFromTraveler => 'D’un voyageur';

  @override
  String get reviewsCommentRemoved => 'Commentaire retiré par Wassla';

  @override
  String get reviewsMenuLabel => 'Options de l’avis';

  @override
  String get reviewsReportAction => 'Signaler';

  @override
  String get reviewsReportReceived => 'Vous l’avez signalé. Nous l’avons reçu.';

  @override
  String get reviewsReportReviewed =>
      'Vous l’avez signalé. Nous l’avons examiné.';

  @override
  String get reviewReportSheetTitle => 'Signaler cet avis';

  @override
  String get reviewReportSheetIntro =>
      'Dites-nous ce qui ne va pas. Nous l’examinerons, et la personne n’est pas informée de votre signalement.';

  @override
  String get reviewReasonOffensive => 'Offensant ou injurieux';

  @override
  String get reviewReasonPersonalInformation =>
      'Partage des informations personnelles';

  @override
  String get reviewReasonUnrelated => 'Sans rapport avec la livraison';

  @override
  String get reviewReasonUntrue => 'Faux';

  @override
  String get reviewReasonOther => 'Autre chose';

  @override
  String get reviewReportNoteLabel => 'Note (facultative)';

  @override
  String get reviewReportNoteHint => 'Tout ce qui nous aide à comprendre';

  @override
  String get reviewReportSend => 'Envoyer le signalement';

  @override
  String get reviewReportThanks => 'Merci, nous allons l’examiner';

  @override
  String get reviewReportOwn =>
      'Vous ne pouvez pas signaler votre propre avis.';

  @override
  String get reviewReportRemoved => 'Wassla a déjà retiré cet avis.';

  @override
  String get reviewReportGone => 'Cet avis n’est plus disponible.';

  @override
  String get ratingRemovedByWassla => 'Retiré par Wassla, non compté';

  @override
  String get ratingCommentHiddenByWassla =>
      'Wassla a masqué le commentaire pour les autres. La note compte toujours.';

  @override
  String get supportEmailSubject => 'Aide avec Wassla';

  @override
  String supportEmailFailed(String email) {
    return 'Aucune application de messagerie ne s’est ouverte. Écrivez à $email.';
  }

  @override
  String get authVerifyResent =>
      'Nous avons envoyé un nouveau code. Utilisez le code du dernier e-mail.';

  @override
  String get authVerifyResend => 'Renvoyer le code';

  @override
  String get profileVerifyEmail => 'Vérifier l’e-mail';

  @override
  String get accountGateEmail => 'Continuer avec l’e-mail';

  @override
  String get accountGateHaveAccount => 'J’ai déjà un compte';

  @override
  String get accountReasonPostRequestTitle =>
      'Créez votre compte\npour envoyer votre colis.';

  @override
  String get accountReasonPostRequestBody =>
      'Les voyageurs voient qui envoie. Votre paiement est mis de côté, puis versé au voyageur 48 heures après la livraison.';

  @override
  String get accountReasonPostTripTitle =>
      'Créez votre compte\npour publier votre trajet.';

  @override
  String get accountReasonPostTripBody =>
      'Les expéditeurs choisissent des voyageurs de confiance : votre compte porte votre vérification d’identité et vos avis.';

  @override
  String get accountReasonCarryTitle =>
      'Créez votre compte\npour transporter ce colis.';

  @override
  String get accountReasonCarryBody =>
      'L’expéditeur voit qui propose de le transporter. Le paiement arrive sur votre compte 48 heures après la livraison.';

  @override
  String get accountReasonAlertTitle =>
      'Créez votre compte\npour recevoir des alertes.';

  @override
  String get accountReasonAlertBody =>
      'Nous vous prévenons quand un trajet ou un colis correspond à cet itinéraire.';

  @override
  String get accountReasonReportTitle =>
      'Créez votre compte\npour signaler ce contenu.';

  @override
  String get accountReasonReportBody =>
      'Les signalements viennent des membres, pour que nous puissions les examiner avec vous.';

  @override
  String get accountReasonDeliveriesTitle =>
      'Créez votre compte\npour suivre vos livraisons.';

  @override
  String get accountReasonDeliveriesBody =>
      'Les colis que vous envoyez et ceux que vous transportez apparaissent au même endroit.';

  @override
  String get accountReasonChatTitle => 'Créez votre compte\npour discuter.';

  @override
  String get accountReasonChatBody =>
      'Le chat s’ouvre entre l’expéditeur et le voyageur une fois la livraison payée.';

  @override
  String get accountReasonNotificationsTitle =>
      'Créez votre compte\npour recevoir des notifications.';

  @override
  String get accountReasonNotificationsBody =>
      'Les offres, les messages et le suivi des livraisons vous arrivent ici.';

  @override
  String get accountReasonGenericTitle => 'Créez votre compte\npour commencer.';

  @override
  String get accountReasonGenericBody =>
      'Envoyez un colis, ou transportez-en un sur un trajet que vous faites déjà.';

  @override
  String get guestSignedOutNotice =>
      'Votre session est fermée. Reconnectez-vous.';

  @override
  String get guestNoticeDismiss => 'Fermer';

  @override
  String get guestHowItWorks => 'Comment fonctionne Wassla';

  @override
  String get guestAccountAction => 'Se connecter ou créer un compte';

  @override
  String get guestChatTitle => 'Vos conversations apparaissent ici';

  @override
  String get guestChatBody =>
      'Le chat s’ouvre entre l’expéditeur et le voyageur une fois la livraison payée.';

  @override
  String get guestProfileTitle => 'Vous visitez sans compte';

  @override
  String get guestProfileBody =>
      'Créez un compte pour envoyer un colis ou en transporter un. Cela prend deux minutes.';

  @override
  String get socialContinueWithApple => 'Continuer avec Apple';

  @override
  String get socialContinueWithGoogle => 'Continuer avec Google';

  @override
  String get socialOr => 'ou';

  @override
  String get socialGoogleFailed =>
      'La connexion avec Google n’a pas abouti. Réessayez.';

  @override
  String socialProviderReason(String reason) {
    return 'Motif donné par Google : $reason';
  }

  @override
  String get socialAppleFailed =>
      'La connexion avec Apple n’a pas abouti. Réessayez.';

  @override
  String get socialGoogleUnavailable =>
      'La connexion avec Google n’est pas disponible pour le moment.';

  @override
  String get socialAppleUnavailable =>
      'La connexion avec Apple n’est pas disponible pour le moment.';

  @override
  String get socialAccountDisabled =>
      'Ce compte est désactivé. Contactez le support si vous pensez qu’il s’agit d’une erreur.';

  @override
  String get accountNameTitle => 'Comment devons-nous vous appeler ?';

  @override
  String get accountNameBody =>
      'Votre compte n’a pas encore de nom. Les personnes avec qui vous envoyez ou transportez le voient sur vos offres et vos livraisons.';

  @override
  String get accountNameLabel => 'Votre nom';

  @override
  String get chatSafetySubtitle =>
      'Pour signaler un message, appuyez longuement dessus.';

  @override
  String get chatBlockAction => 'Bloquer';

  @override
  String get chatBlockActionDetail =>
      'Plus de messages ni de nouvelles livraisons entre vous.';

  @override
  String get chatUnblockAction => 'Débloquer';

  @override
  String get chatUnblockActionDetail => 'Vous pourrez de nouveau vous écrire.';

  @override
  String get chatBlockConfirmTitle => 'Bloquer ce membre ?';

  @override
  String get chatBlockConfirmBody =>
      'Aucun de vous deux ne pourra plus envoyer de message ici, ni commencer une nouvelle livraison avec l’autre. Une livraison déjà payée continue comme convenu. Vous pouvez le débloquer à tout moment depuis votre profil.';

  @override
  String get chatBlockDone => 'Vous avez bloqué ce membre.';

  @override
  String get chatUnblockDone => 'Vous avez débloqué ce membre.';

  @override
  String get chatBlockedByMeTitle => 'Vous avez bloqué ce membre';

  @override
  String get chatBlockedByMeBody =>
      'Aucun de vous deux ne peut envoyer de message ici. Une livraison déjà payée continue comme convenu.';

  @override
  String get chatBlockedTitle => 'Messagerie désactivée';

  @override
  String get chatBlockedBody =>
      'Vous ne pouvez plus envoyer de message dans cette conversation. Une livraison déjà payée continue comme convenu.';

  @override
  String get chatBlockedPill => 'Bloqué';

  @override
  String get chatReportTitle => 'Signaler ce message';

  @override
  String get chatReportSubtitle =>
      'L’équipe Wassla examine chaque signalement sous 24 heures. L’expéditeur du message ne sait pas qui l’a signalé.';

  @override
  String get chatReportReasonLabel => 'Quel est le problème ?';

  @override
  String get chatReportReasonSpam => 'Spam ou publicité';

  @override
  String get chatReportReasonHarassment => 'Harcèlement ou menaces';

  @override
  String get chatReportReasonScam =>
      'Une arnaque, ou une demande de paiement hors de Wassla';

  @override
  String get chatReportReasonInappropriate => 'Offensant ou inapproprié';

  @override
  String get chatReportReasonOther => 'Autre chose';

  @override
  String get chatReportChooseReason => 'Choisissez un motif.';

  @override
  String get chatReportNoteLabel => 'Quelque chose à ajouter ? (facultatif)';

  @override
  String get chatReportAlsoBlock => 'Bloquer aussi ce membre';

  @override
  String get chatReportAlsoBlockDetail =>
      'Aucun de vous deux ne pourra plus envoyer de message ici.';

  @override
  String get chatReportSend => 'Envoyer le signalement';

  @override
  String get chatReportSent => 'Merci. L’équipe Wassla va l’examiner.';

  @override
  String get listingSafetyMenu => 'Signaler ou bloquer';

  @override
  String get listingReportProfileTitle => 'Signaler ce profil';

  @override
  String get listingReportTripTitle => 'Signaler ce trajet';

  @override
  String get listingReportRequestTitle => 'Signaler cette demande';

  @override
  String get listingReportSubtitle =>
      'L’équipe Wassla examine chaque signalement sous 24 heures. La personne ne sait pas qui l’a signalée.';

  @override
  String get listingReportReasonProhibited => 'Objet interdit ou dangereux';

  @override
  String get listingReportReasonFake => 'Faux ou trompeur';

  @override
  String get listingReportAlsoBlockDetail =>
      'Vous ne verrez plus les trajets, demandes ni le profil de l’autre, et vous ne pouvez plus commencer une nouvelle livraison ensemble.';

  @override
  String listingBlockConfirmTitle(String name) {
    return 'Bloquer $name ?';
  }

  @override
  String get listingBlockConfirmBody =>
      'Vous ne verrez plus les trajets, demandes ni le profil de l’autre, et vous ne pouvez plus commencer une nouvelle livraison ensemble. Les livraisons déjà payées continuent. Vous pouvez débloquer depuis Profil > Personnes bloquées.';

  @override
  String get listingOwnContent =>
      'Vous ne pouvez ni signaler ni bloquer votre propre annonce.';

  @override
  String get listingGone => 'Cette annonce n’est plus disponible.';

  @override
  String get chatMessageRemoved => 'Supprimé par Wassla';

  @override
  String get chatDeletedAccount => 'Compte supprimé';

  @override
  String get partyBlockedTitle => 'Impossible avec ce membre';

  @override
  String get partyBlockedBody =>
      'L’un de vous a bloqué l’autre : aucun de vous deux ne peut commencer une livraison avec l’autre. Les personnes que vous bloquez sont dans votre profil.';

  @override
  String get blockedPeopleTitle => 'Personnes bloquées';

  @override
  String get blockedPeopleBody =>
      'Vous et ces personnes ne pouvez ni vous écrire ni commencer une nouvelle livraison ensemble. Débloquer rétablit les deux.';

  @override
  String get blockedPeopleEmptyTitle => 'Vous n’avez bloqué personne';

  @override
  String get blockedPeopleEmptyBody =>
      'Quand vous bloquez quelqu’un depuis une conversation, il apparaît ici.';

  @override
  String blockedPeopleSince(String date) {
    return 'Bloqué le $date';
  }

  @override
  String get profileDeleteAccount => 'Supprimer le compte';

  @override
  String get deleteAccountTitle => 'Supprimer votre compte';

  @override
  String get deleteAccountSubtitle => 'Vous ne pourrez pas le récupérer.';

  @override
  String deleteAccountBlockersTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count choses à terminer d’abord',
      one: 'Une chose à terminer d’abord',
    );
    return '$_temp0';
  }

  @override
  String get deleteAccountFinishAfter =>
      'Confirmez maintenant et votre compte se supprimera après.';

  @override
  String deleteAccountListPair(String first, String second) {
    return '$first et $second';
  }

  @override
  String deleteAccountListLast(String items, String last) {
    return '$items et $last';
  }

  @override
  String get deleteAccountBlockerShortDeliveries => 'une livraison';

  @override
  String get deleteAccountBlockerShortDisputes => 'un litige ouvert';

  @override
  String get deleteAccountBlockerShortProblems => 'un signalement en cours';

  @override
  String get deleteAccountBlockerShortPayouts => 'un versement en route';

  @override
  String get deleteAccountBlockerShortRefunds => 'un remboursement en route';

  @override
  String get deleteAccountBlockerShortPayments =>
      'un paiement en cours ou contesté';

  @override
  String get deleteAccountBlockerShortRequests => 'une demande d’envoi ouverte';

  @override
  String get deleteAccountBlockerShortJourneys => 'un trajet actif';

  @override
  String get deleteAccountBlockerShortPreservation => 'des données à conserver';

  @override
  String get deleteAccountBlockerShortOther => 'un élément encore ouvert';

  @override
  String get deleteAccountRightAwayTitle => 'Tout de suite';

  @override
  String get deleteAccountRightAwayBody =>
      'Votre profil disparaît, vous ne pouvez plus vous connecter et rien de nouveau ne peut être commencé. Les colis que personne n’a acceptés sont annulés et les payés sont remboursés intégralement. Les trajets sans livraison sont annulés. Les livraisons en cours doivent être terminées.';

  @override
  String get deleteAccountEraseTitle => 'Nous effaçons';

  @override
  String get deleteAccountEraseBody =>
      'Votre nom, e-mail, téléphone, moyens de connexion, notifications, alertes et profil public.';

  @override
  String get deleteAccountKeepTitle => 'Nous devons garder';

  @override
  String get deleteAccountKeepBody =>
      'Sans vos coordonnées : livraisons passées, paiements, versements, décisions de vérification d’identité, avis, litiges et messages. Si vous avez déjà payé ou été payé, votre nom reste verrouillé avec ces données de paiement pendant dix ans.';

  @override
  String get deleteAccountBeingDeletedTitle =>
      'Votre compte est en cours de suppression';

  @override
  String get deleteAccountHomeNoticeBody =>
      'Votre profil est masqué et vous ne pouvez rien commencer de nouveau. Votre compte se supprime dès que tout ce qui est en cours est terminé.';

  @override
  String get deleteAccountViewDetails => 'Voir l’état';

  @override
  String get deleteAccountRestrictedBody =>
      'Votre compte est en cours de suppression, vous ne pouvez donc rien commencer de nouveau.';

  @override
  String deleteAccountConfirmedNotice(String reference, String date) {
    return 'Lancée le $date.\nRéférence : $reference';
  }

  @override
  String get deleteAccountFinishingSoon =>
      'Tout est terminé. Votre compte sera supprimé dans l’heure.';

  @override
  String get deleteAccountCopyReference => 'Copier la référence';

  @override
  String get deleteAccountReferenceCopied => 'Référence copiée';

  @override
  String get deleteAccountBlockerDeliveries =>
      'Une livraison qui n’est pas terminée';

  @override
  String get deleteAccountBlockerDeliveriesStep =>
      'Terminez-la ou annulez-la depuis Mes colis ou Mes trajets.';

  @override
  String get deleteAccountBlockerDisputes => 'Un litige encore ouvert';

  @override
  String get deleteAccountBlockerDisputesStep =>
      'En attente de sa clôture par notre équipe.';

  @override
  String get deleteAccountBlockerProblems =>
      'Un signalement examiné par notre équipe';

  @override
  String get deleteAccountBlockerProblemsStep =>
      'En attente de la fin de l’examen par notre équipe.';

  @override
  String get deleteAccountBlockerPayouts =>
      'Un versement qui ne vous est pas encore parvenu';

  @override
  String get deleteAccountBlockerPayoutsStep =>
      'En attente de son arrivée sur votre compte.';

  @override
  String get deleteAccountBlockerRefunds =>
      'Un remboursement qui ne vous est pas encore parvenu';

  @override
  String get deleteAccountBlockerRefundsStep => 'En attente de sa validation.';

  @override
  String get deleteAccountBlockerPayments =>
      'Un paiement en cours de règlement ou contesté';

  @override
  String get deleteAccountBlockerPaymentsStep =>
      'En attente du règlement par le prestataire de paiement.';

  @override
  String get deleteAccountBlockerRequests =>
      'Une demande d’envoi encore ouverte';

  @override
  String get deleteAccountBlockerRequestsStep => 'Annulez-la depuis Mes colis.';

  @override
  String get deleteAccountBlockerJourneys => 'Un trajet publié ou en cours';

  @override
  String get deleteAccountBlockerJourneysStep =>
      'Annulez-le ou terminez-le depuis Mes trajets.';

  @override
  String get deleteAccountBlockerPreservation =>
      'Nous devons conserver vos données pour le moment';

  @override
  String get deleteAccountBlockerPreservationStep =>
      'Contactez l’assistance si vous avez des questions.';

  @override
  String get deleteAccountBlockerOther =>
      'Quelque chose encore en cours sur votre compte';

  @override
  String get deleteAccountBlockerOtherStep =>
      'Contactez l’assistance si vous avez besoin d’aide.';

  @override
  String get deleteAccountCheckAgain => 'Vérifier à nouveau';

  @override
  String get deleteAccountGoogleNote =>
      'Pour confirmer la suppression, reconnectez-vous avec le compte Google que vous utilisez pour Wassla.';

  @override
  String get deleteAccountAppleNote =>
      'Vous utilisez Se connecter avec Apple. Apple vous demandera de confirmer, puis Wassla cessera d’utiliser votre identifiant Apple.';

  @override
  String get deleteAccountAppleElsewhereTitle =>
      'Supprimez-le depuis un iPhone';

  @override
  String get deleteAccountAppleElsewhereBody =>
      'Votre compte utilise Se connecter avec Apple, et seul Apple peut en confirmer la suppression. Ouvrez Wassla sur un iPhone ou un iPad pour le supprimer, ou écrivez au support.';

  @override
  String get deleteAccountPasswordLabel => 'Votre mot de passe';

  @override
  String get deleteAccountPasswordMissing => 'Saisissez votre mot de passe.';

  @override
  String get deleteAccountPasswordIncorrect =>
      'Ce mot de passe n’est pas le bon.';

  @override
  String get deleteAccountAction => 'Supprimer mon compte';

  @override
  String get deleteAccountConfirmTitle => 'Supprimer votre compte ?';

  @override
  String get deleteAccountConfirmBody =>
      'C’est irréversible. Tous vos appareils seront déconnectés.';

  @override
  String get deleteAccountConfirmOpenBody =>
      'C’est irréversible. Votre accès est limité dès maintenant, et votre compte sera supprimé dès que tout ce qui est en cours sera terminé.';

  @override
  String get deleteAccountConfirm => 'Supprimer';

  @override
  String get deleteAccountChanged =>
      'Quelque chose a changé sur votre compte. Vérifiez à nouveau la liste.';

  @override
  String get deleteAccountAppleRefused =>
      'Apple n’a pas confirmé. Rien n’a été supprimé. Réessayez.';

  @override
  String get deleteAccountAppleUnavailable =>
      'Impossible de joindre Apple. Rien n’a été supprimé. Réessayez dans quelques minutes.';

  @override
  String get deleteAccountStaff =>
      'Un compte de l’équipe est fermé par un super administrateur, pas depuis l’application.';

  @override
  String get deleteAccountDone => 'Votre compte est supprimé.';

  @override
  String get payoutHistoryLoadMore => 'Afficher plus de versements';

  @override
  String get payoutSetupUnavailable =>
      'La configuration des versements est actuellement indisponible.';

  @override
  String get payoutSetupTravelerRequired =>
      'Pour configurer vos versements, activez le rôle de voyageur dans votre profil.';

  @override
  String get payoutSetupEmailRequired =>
      'Confirmez votre adresse e-mail pour configurer vos versements.';

  @override
  String get payoutSetupVerifyEmail => 'Confirmer mon adresse e-mail';

  @override
  String get payoutEurConnectOff =>
      'La configuration Stripe est actuellement indisponible.';

  @override
  String get payoutEurNoCountries =>
      'La configuration Stripe est indisponible, car aucun pays de compte n’est ouvert.';

  @override
  String get payoutEurCountryMismatch =>
      'Votre compte Stripe est enregistré dans un autre pays.';

  @override
  String get payoutEurSetupInProgress =>
      'La configuration de votre compte Stripe a commencé. Poursuivez sur Stripe pour la terminer.';

  @override
  String get payoutDzdChoiceOff =>
      'Le dinar algérien est actuellement indisponible comme nouveau choix de paiement.';

  @override
  String get payoutDzdEvidenceUnavailable =>
      'Le téléversement du chèque est actuellement indisponible. Le choix des devises se fait séparément.';

  @override
  String get payoutPreferenceUnavailable =>
      'Ce choix est actuellement indisponible.';

  @override
  String get payoutEurChooseBeforeSetup =>
      'Pour configurer Stripe, choisissez d’abord une préférence de versement qui inclut l’euro.';

  @override
  String get payoutDzdConsentAction =>
      'Accepter le dinar pour les futurs paiements';

  @override
  String get payoutDzdConsentBody =>
      'Vous pouvez accepter le dinar pour les futurs paiements indépendamment de l’examen de votre chèque.';

  @override
  String get payoutDzdConsentKeepEur =>
      'Votre choix de recevoir des paiements en euros reste valable.';

  @override
  String get payoutRevisionChanged =>
      'Vos paramètres de versement ont changé. Vérifiez-les avant de réessayer.';

  @override
  String get payoutDzdRevisionChanged =>
      'Vos informations de versement en dinars ont changé. Vérifiez ce formulaire avant de le renvoyer.';

  @override
  String get payoutDzdReviewApproved => 'Chèque approuvé';

  @override
  String get payoutDestinationUnderReview => 'En vérification';

  @override
  String payoutDestinationQuestion(String account) {
    return 'Votre compte de versement a changé. Envoyer ce versement vers $account ?';
  }

  @override
  String payoutDestinationReview(String account) {
    return 'Vous avez confirmé $account. Notre équipe financière va vérifier ce changement.';
  }

  @override
  String get payoutDetailSetupScope =>
      'La destination déjà enregistrée pour ce versement est conservée. Après la configuration, vérifiez son statut ici.';

  @override
  String get paymentPayoutPreferenceRequired =>
      'Le paiement pourra commencer dès que le voyageur aura choisi une devise de versement.';

  @override
  String get paymentPayoutProfilesDisabled =>
      'Les paiements pour cette livraison sont suspendus tant que la configuration des versements est indisponible.';

  @override
  String get paymentCurrencyNotAccepted =>
      'Les devises disponibles ne correspondent pas au choix de versement du voyageur.';

  @override
  String get paymentFundingRouteUnavailable =>
      'Aucun moyen de paiement ne peut être utilisé pour cette livraison actuellement.';

  @override
  String get guestShareUnavailable =>
      'Ce lien de paiement ne peut pas être partagé actuellement.';

  @override
  String get guestManagePaymentLink => 'Gérer le lien de paiement';

  @override
  String get guestPaymentUnavailable =>
      'Aucun moyen de paiement n’est actuellement disponible pour ce lien.';

  @override
  String get updateParcelTitle => 'Mettre à jour votre colis pour ce trajet';

  @override
  String updateParcelDeliveryTo(String city) {
    return 'Livrer à $city à la place';
  }

  @override
  String updateParcelPickupTo(String city) {
    return 'Remettre à $city à la place';
  }

  @override
  String get updateParcelDates => 'Changer les dates de mon colis';

  @override
  String get updateDatesTitle => 'Nouvelles dates';

  @override
  String get updateDatesSubtitle => 'Le prix reste le même.';

  @override
  String get updateDatesWindowLabel => 'Un voyageur peut le récupérer';

  @override
  String updateDatesFromValue(String when) {
    return 'À partir du $when';
  }

  @override
  String updateDatesUntilValue(String when) {
    return 'Jusqu’au $when';
  }

  @override
  String get updateDatesFromEmpty => 'Choisir la date de début';

  @override
  String get updateDatesUntilEmpty => 'Choisir la date de fin';

  @override
  String get updateDatesArriveLabel => 'Il doit arriver';

  @override
  String updateDatesByValue(String when) {
    return 'Avant le $when';
  }

  @override
  String get updateDatesSave => 'Enregistrer les nouvelles dates';

  @override
  String get updateParcelToFit =>
      'Mettre à jour mon colis pour qu’il corresponde';

  @override
  String get updateParcelOffersNote =>
      'Toute offre déjà envoyée pour ce colis est retirée.';

  @override
  String get updateParcelPriceStays =>
      'Votre prix reste le même. Aucun coût supplémentaire.';

  @override
  String updateParcelHandOver(String pickupCity, String deliveryCity) {
    return 'Vous remettez le colis à $pickupCity, et votre destinataire le récupère à $deliveryCity.';
  }

  @override
  String get updateParcelConfirm => 'Mettre à jour le colis';

  @override
  String get updateParcelDone => 'Colis mis à jour.';

  @override
  String get updateParcelNotAllowed => 'Ce colis ne peut plus être modifié.';

  @override
  String get updateParcelStale =>
      'Ces changements ne sont plus possibles. Actualisez la liste et réessayez.';

  @override
  String journeyLocalTime(String city) {
    return 'Heure locale à $city';
  }

  @override
  String get routeLeavesAfterArriving => 'Part après l’arrivée';

  @override
  String get routeTransferOnArrival => 'À l’arrivée';

  @override
  String get routeJourneyTime => 'Durée du trajet';

  @override
  String get routeRecalculateAction => 'Recalculer à partir de l’arrivée';

  @override
  String routeRecalculateDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Horaires mis à jour sur $count trajets',
      one: 'Horaires mis à jour sur un trajet',
    );
    return '$_temp0';
  }

  @override
  String get routeContinueTrip => 'Poursuivre le voyage';

  @override
  String routeTimeHere(String duration) {
    return 'Temps sur place : $duration';
  }

  @override
  String get routeOther => 'Autre';

  @override
  String get routeHoursLabel => 'Heures';

  @override
  String get routeMinutesLabel => 'Minutes';

  @override
  String get tripDetailsTitle => 'Détails du trajet';

  @override
  String itineraryDepartureAt(String time) {
    return 'Départ à $time';
  }

  @override
  String itineraryArrivalAt(String time) {
    return 'Arrivée à $time';
  }

  @override
  String itineraryFinalArrivalAt(String time) {
    return 'Arrivée finale à $time';
  }

  @override
  String itineraryTransferTime(String duration) {
    return 'Correspondance : $duration';
  }

  @override
  String get itineraryLocalTimes => 'Heures locales de chaque ville';

  @override
  String get itineraryStartsEarlier => 'Le trajet commence plus tôt';

  @override
  String get itineraryContinuesAfter => 'Le trajet continue ensuite';

  @override
  String get itineraryParcelPickup => 'Votre colis monte ici';

  @override
  String get itineraryParcelDropoff => 'Votre colis descend ici';

  @override
  String get tripYourParcel => 'Votre colis';

  @override
  String get postingPaymentTitle => 'Paiement requis';

  @override
  String get postingPaymentFullPriceNote =>
      'C’est le prix complet, payé maintenant. Il est intégralement remboursé si personne ne prend votre colis ou si vous annulez avant qu’un voyageur accepte.';

  @override
  String get postingPaymentNoneTitle => 'Rien à payer';

  @override
  String get postingPaymentNoneBody =>
      'Il n’y a aucun paiement à effectuer pour cette demande.';

  @override
  String postingPaymentPayAction(String amount) {
    return 'Payer $amount pour publier';
  }

  @override
  String get postingPaymentPayActionGeneric => 'Payer pour publier';

  @override
  String get requestFixedPriceCaption =>
      'C’est le prix fixe que vous avez payé lors de la publication.';

  @override
  String get requestDeadlinePassedTitle => 'Personne ne l’a pris à temps';

  @override
  String requestDeadlineAutoRefund(String date) {
    return 'Si vous ne faites rien, on vous rembourse le $date.';
  }

  @override
  String get requestExtendDeadlineAction => 'Continuer à chercher';

  @override
  String get requestFullRefundAction => 'Obtenir un remboursement intégral';

  @override
  String get requestRefundConfirmTitle => 'Obtenir un remboursement intégral ?';

  @override
  String requestRefundConfirmBody(String amount) {
    return 'Vous récupérez $amount, y compris tout Boost payé. Les remboursements par carte sont automatiques. Wassla traite ceux en dinars.';
  }

  @override
  String get payResultPaymentCoversTotal =>
      'Le prix de la livraison est réglé en totalité. Vous pouvez payer un Boost facultatif séparément.';

  @override
  String get payResultPaymentNext =>
      'Trouvez un voyageur qui va dans votre direction et demandez-lui de le transporter.';

  @override
  String get offerPaymentCurrencyTitle =>
      'Vous ne pouvez pas encore recevoir cette devise';

  @override
  String get offerPaymentCurrencyTraveler =>
      'Ce colis a été payé dans une devise que vous ne pouvez pas encore recevoir. Pour le transporter, ajoutez-la dans vos méthodes de versement.';

  @override
  String get offerPaymentCurrencySender =>
      'Ce voyageur ne peut pas recevoir la devise que vous avez utilisée. Choisissez un autre voyageur.';

  @override
  String offerTravelerHeading(String name) {
    return '$name vous demande de transporter ce colis';
  }

  @override
  String discoveryAskToCarry(String name) {
    return 'Demander à $name de le transporter';
  }

  @override
  String get situationPaymentNeeded => 'Paiement requis';

  @override
  String get situationRecipientNeeded => 'Indiquez qui reçoit le colis';

  @override
  String get situationWaitingSenderPayment =>
      'En attente du paiement de l’expéditeur';

  @override
  String get situationWaitingRecipient =>
      'En attente des coordonnées du destinataire';

  @override
  String get situationReadyForPickup => 'Prêt pour la remise';

  @override
  String situationMeetTraveler(String name) {
    return 'Retrouvez $name et remettez-lui votre colis';
  }

  @override
  String get situationToCollect => 'Prêt à récupérer';

  @override
  String situationCollectFrom(String name) {
    return '$name doit vous remettre le colis';
  }

  @override
  String get situationOnTheWay => 'Récupéré et en route';

  @override
  String get situationHandToRecipient =>
      'Laissez le destinataire vérifier le colis, puis saisissez son code';

  @override
  String get situationInYourCare => 'Sous votre garde';

  @override
  String get situationCompleted => 'Terminé';

  @override
  String get situationDelivered => 'Livré';

  @override
  String get situationDeliveredPayoutPending =>
      'Livré · versé après la période de protection';

  @override
  String get situationProblemReported => 'Problème en cours d’examen';

  @override
  String get situationClosed => 'Clôturé';

  @override
  String get nextActionPay => 'Payer le solde';

  @override
  String get nextActionAddRecipient => 'Ajouter le destinataire';

  @override
  String get nextActionShowPickupCode => 'Voir le code';

  @override
  String get nextActionConfirmCollection => 'Confirmer la récupération';

  @override
  String get nextActionShowDeliveryCode => 'Code de livraison';

  @override
  String get nextActionConfirmDelivery => 'Confirmer la livraison';

  @override
  String get nextActionViewIssue => 'Voir le problème';

  @override
  String get nextActionRate => 'Laisser un avis';

  @override
  String get parcelFallbackName => 'Colis';

  @override
  String get perspectiveSending => 'J’envoie';

  @override
  String get perspectiveCarrying => 'Je transporte';

  @override
  String get profileButtonLabel => 'Profil';

  @override
  String get homeNeedsAttention => 'À faire';

  @override
  String homeViewAllAttention(int count) {
    return 'Voir tout ($count)';
  }

  @override
  String get homeSendParcelHint => 'Trouvez quelqu’un pour le transporter';

  @override
  String get homeTravelAction => 'Je voyage';

  @override
  String get homeTravelHint => 'Gagnez sur votre prochain trajet';

  @override
  String get homePayToPublish => 'Payer pour publier';

  @override
  String get homeDeadlinePassedSituation =>
      'Le délai de votre colis est dépassé';

  @override
  String get homeDeadlinePassedAction => 'Prolonger ou récupérer mon argent';

  @override
  String homeCounterparty(String name) {
    return 'Avec $name';
  }

  @override
  String homeTripParcelsToCollect(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis à récupérer',
      one: '1 colis à récupérer',
    );
    return '$_temp0';
  }

  @override
  String get navParcels => 'Mes colis';

  @override
  String get navTrips => 'Mes trajets';

  @override
  String get guestParcelsTitle => 'Vos colis apparaissent ici';

  @override
  String get guestParcelsBody =>
      'Connectez-vous pour suivre les colis que vous envoyez.';

  @override
  String get guestTripsTitle => 'Vos trajets apparaissent ici';

  @override
  String get guestTripsBody =>
      'Connectez-vous pour publier des trajets et suivre les colis que vous transportez.';

  @override
  String get parcelsEmptyTitle => 'Envoyez votre premier colis';

  @override
  String get parcelsEmptyBody =>
      'Publiez un colis et trouvez un voyageur qui fait déjà ce trajet.';

  @override
  String get parcelsHistoryEmptyBody =>
      'Les colis terminés, annulés ou expirés restent ici.';

  @override
  String get listHistoryEmptyTitle => 'Aucun historique pour le moment';

  @override
  String get tripsEmptyTitle => 'Publiez votre prochain trajet';

  @override
  String get tripsEmptyBody =>
      'Indiquez où vous allez et ce que vous pouvez transporter.';

  @override
  String get tripsHistoryEmptyBody => 'Les trajets terminés restent ici.';

  @override
  String get parcelStatusDeadlinePassed => 'Délai dépassé';

  @override
  String parcelStatusWaitingForAnswer(String name) {
    return '$name doit encore répondre';
  }

  @override
  String get parcelActionExtendOrRefund => 'Prolonger ou rembourser';

  @override
  String parcelCardTraveler(String name) {
    return 'Voyageur : $name';
  }

  @override
  String tripCardBooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis réservés',
      one: '1 colis réservé',
    );
    return '$_temp0';
  }

  @override
  String tripCardInCare(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count en votre garde',
      one: '1 en votre garde',
    );
    return '$_temp0';
  }

  @override
  String tripCardAsksWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count demandes en attente',
      one: '1 demande en attente',
    );
    return '$_temp0';
  }

  @override
  String get tripNeedsIdentityCheck => 'Vérification d’identité requise';

  @override
  String get tripNeedsFlightTicket => 'Billet d’avion requis';

  @override
  String get tripNeedsFerryTicket => 'Billet de ferry requis';

  @override
  String get tripsUnlinkedParcelsTitle => 'Colis transportés sans trajet';

  @override
  String get tripTabOffers => 'Demandes';

  @override
  String get tripTabDetails => 'Détails du trajet';

  @override
  String get tripYouWillEarn => 'Vous gagnerez';

  @override
  String tripParcelsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis',
      one: '1 colis',
      zero: 'Aucun colis pour l’instant',
    );
    return '$_temp0';
  }

  @override
  String tripCollectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count récupérés',
      one: '1 récupéré',
      zero: '0 récupéré',
    );
    return '$_temp0';
  }

  @override
  String tripDeliveredCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count livrés',
      one: '1 livré',
      zero: '0 livré',
    );
    return '$_temp0';
  }

  @override
  String get tripTellSendersTitle => 'Dites à vos expéditeurs où vous êtes';

  @override
  String tripLastUpdate(String step, String when) {
    return 'Dernière : $step, $when';
  }

  @override
  String get tripChangeTimesTitle => 'Modifier mes horaires';

  @override
  String get tripChangeTimesSubtitle =>
      'Nous prévenons les expéditeurs concernés';

  @override
  String get tripPauseRowSubtitle => 'Vos colis payés continuent';

  @override
  String get tripGroupAwaitingConfirmation => 'En attente de confirmation';

  @override
  String get tripGroupDelivered => 'Livrés';

  @override
  String tripGroupHeader(String label, int count) {
    return '$label · $count';
  }

  @override
  String get tripDeliveriesStopEmpty => 'Aucune livraison à cet arrêt.';

  @override
  String get tripStopAll => 'Tous';

  @override
  String tripDeliveryFrom(String name) {
    return 'Envoyé par $name';
  }

  @override
  String get tripOffersCompatibleTitle => 'Colis que vous pourriez transporter';

  @override
  String tripProgressInCare(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis en votre garde.',
      one: '1 colis en votre garde.',
      zero: 'Aucun colis en votre garde.',
    );
    return '$_temp0';
  }

  @override
  String get journeyStatusPaused => 'En pause';

  @override
  String parcelContextSender(String name) {
    return 'Expéditeur : $name';
  }

  @override
  String get dealViewTrip => 'Voir le trajet';

  @override
  String dealDeliveryConfirmationOpensAt(String time) {
    return 'La confirmation de livraison ouvre à $time';
  }

  @override
  String get dealAwaitingTravelerUpdate =>
      'En attente d’une mise à jour de votre voyageur';

  @override
  String get dealExplainPay =>
      'Réglez le solde pour confirmer cette livraison.';

  @override
  String get dealExplainMeetTraveler =>
      'N’affichez votre code de remise qu’au moment de remettre le colis.';

  @override
  String get dealExplainInTransit =>
      'Le colis est entre les mains du voyageur.';

  @override
  String get dealExplainLocked =>
      'Récupération confirmée. Le code de livraison se déverrouille 30 minutes après.';

  @override
  String get dealExplainCarrying =>
      'Gardez le colis avec vous jusqu’à ce que le code du destinataire soit accepté.';

  @override
  String get dealExplainCompleted => 'Cette livraison est terminée.';

  @override
  String get dealExplainClosed => 'Cette livraison est clôturée.';

  @override
  String get dealExplainOpenProblem =>
      'Un problème a été signalé sur cette livraison. Suivez-le ci-dessous.';

  @override
  String get dealHavingProblem => 'Un souci ?';

  @override
  String get recipientSectionTitle => 'Destinataire';

  @override
  String requestBookedWith(String name) {
    return 'Réservé avec $name';
  }

  @override
  String get requestOpenExplain => 'Votre colis est publié.';

  @override
  String get requestBookedExplain =>
      'Votre paiement est protégé. Suivez la livraison pour la récupération, le trajet et la livraison.';

  @override
  String get requestOpenTitle => 'On cherche un voyageur';

  @override
  String get offerSenderTitle => 'Votre demande';

  @override
  String offerWaitingForAnswer(String name) {
    return '$name doit encore répondre';
  }

  @override
  String get offerYouEarn => 'Vous gagnez';

  @override
  String get offerYouPaid => 'Vous avez payé';

  @override
  String get offerAcceptedTitle => 'Réservé.';

  @override
  String get offerIdentityTitle => 'Terminez votre vérification d’identité';

  @override
  String get offerIdentityTraveler =>
      'Votre vérification d’identité n’est plus valide, cette demande ne peut pas être acceptée. Terminez-la pour continuer.';

  @override
  String get offerHistoryTitle => 'Historique';

  @override
  String get offerHistoryRequestSent => 'Demande envoyée';

  @override
  String get publishedTitle => 'Votre colis est publié';

  @override
  String get publishedBody =>
      'Il est maintenant visible par les voyageurs sur ce trajet.';

  @override
  String get publishedViewParcelAction => 'Voir mon colis';

  @override
  String get paymentSummaryAlreadyPaid => 'Déjà payé';

  @override
  String get paymentExpiredTitle => 'Ce paiement a expiré';

  @override
  String get paymentExpiredBody =>
      'Ce paiement n’est plus ouvert. Rien n’a été débité.';

  @override
  String get paymentRefundPendingBody =>
      'Votre remboursement est en cours de traitement. Il sera reversé sur votre moyen de paiement d’origine.';

  @override
  String get paymentRefundedBody => 'Ce paiement a été remboursé.';

  @override
  String get situationWaitingSenderRecipient =>
      'En attente de l’ajout du destinataire par l’expéditeur';

  @override
  String pickupSenderInstruction(String name) {
    return 'Seulement quand $name tient le colis.';
  }

  @override
  String pickupTravelerInstruction(String name) {
    return '$name l’a sur son téléphone. Saisissez-le ici.';
  }

  @override
  String get pickupCollectedTitle => 'Colis récupéré';

  @override
  String get pickupCollectedTravelerBody =>
      'Ce colis est désormais sous votre garde.';

  @override
  String pickupCollectedDeliveryFrom(String time) {
    return 'Vous pourrez confirmer la livraison à partir de $time';
  }

  @override
  String get pickupCollectedSenderBody =>
      'Votre destinataire recevra le code de livraison par e-mail.';

  @override
  String get handoverBackToTripAction => 'Retour à mon trajet';

  @override
  String get handoverViewDeliveryAction => 'Voir la livraison';

  @override
  String get deliveryConfirmedBody =>
      'Le colis est entre les mains de son destinataire.';

  @override
  String deliveryPayoutAfterProtection(String when) {
    return 'À vous le $when, après 48 h de protection, si aucun problème n’est signalé.';
  }

  @override
  String get deliveryPayoutAfterProtectionPending =>
      'À vous après 48 h de protection, si aucun problème n’est signalé.';

  @override
  String get chatMenuTitle => 'Options de la conversation';

  @override
  String get chatViewDelivery => 'Voir la livraison';

  @override
  String get chatViewOffer => 'Voir l’offre';

  @override
  String get chatViewProfile => 'Voir le profil';

  @override
  String get chatReportPersonTitle => 'Signaler cette personne';

  @override
  String get chatGetHelp => 'Obtenir de l’aide pour cette livraison';

  @override
  String get chatNoPublicProfile =>
      'Cette personne n’a pas rendu son profil public.';

  @override
  String get chatReportUnavailable =>
      'Aucun message de cette personne n’est encore signalable.';

  @override
  String get notificationActionNeeded => 'Action requise';

  @override
  String get profileNoReviewsYet => 'Aucun avis pour le moment';

  @override
  String get profileRatingsAndReviews => 'Mes avis';

  @override
  String get profileEarnings => 'Mes gains';

  @override
  String get profilePublicAndRoutes => 'Mon profil public';

  @override
  String get identityNotVerified => 'Identité non vérifiée';

  @override
  String usualRoutePair(String origin, String destination) {
    return '$origin ↔ $destination';
  }

  @override
  String get publicHiddenEffect =>
      'Tant que votre profil est désactivé, vous n’apparaissez pas dans la découverte, personne ne peut ouvrir votre profil public ni suivre vos itinéraires. Les livraisons auxquelles vous participez ne sont pas concernées.';

  @override
  String get earningsTitle => 'Votre argent';

  @override
  String get earningsExpected => 'Pour vos colis en cours';

  @override
  String get earningsExpectedNote => 'Pas encore gagné';

  @override
  String get ratingScreenTitle => 'Avis';

  @override
  String get ratingReviewSubmitted => 'Avis envoyé';

  @override
  String get ratingSubmittedBlindBody =>
      'Merci. Il devient visible lorsque l’autre personne laisse aussi son avis ou quand la période d’avis se termine.';

  @override
  String findTravelersAskSent(String name, String deadline) {
    return 'Demande envoyée · $name peut répondre avant le $deadline';
  }

  @override
  String findTravelersAskSentNoDeadline(String name) {
    return 'Demande envoyée · $name doit encore répondre';
  }

  @override
  String get tripPublishChecklistTitle => 'Finalisez votre trajet';

  @override
  String get tripPublishChecklistBody =>
      'Votre trajet est enregistré. Terminez ces étapes, puis publiez-le.';

  @override
  String get tripAutoPublishTitle => 'Mettre en ligne automatiquement';

  @override
  String get tripAutoPublishOn =>
      'Dès que tout est approuvé, les expéditeurs voient votre trajet. Nous vous prévenons.';

  @override
  String get tripAutoPublishOff =>
      'Vous le publiez vous-même une fois que tout est approuvé.';

  @override
  String get tripAutoPublishChecklistBody =>
      'Votre trajet est enregistré. Une fois ces étapes approuvées, il est mis en ligne automatiquement.';

  @override
  String get tripPublishTripDetails => 'Détails du trajet';

  @override
  String get tripPublishDone => 'Terminé';

  @override
  String get tripPublishIdentityCheck => 'Vérification d’identité';

  @override
  String get tripPublishTicketAction => 'Ouvrir le billet';

  @override
  String get tripPublishedTitle => 'Votre trajet est publié';

  @override
  String get tripPublishedBody =>
      'Les expéditeurs sur cet itinéraire peuvent désormais vous trouver et vous demander de transporter leur colis.';

  @override
  String get tripPublishedManage => 'Gérer mon trajet';

  @override
  String get deliveryHelpLost => 'Il est perdu';

  @override
  String get deliveryHelpLate => 'Il est en retard';

  @override
  String get deliveryHelpDisputeSubtitle =>
      'L’argent est mis en pause pendant l’examen';

  @override
  String get deliveryHelpCancelSubtitle =>
      'Voyez d’abord ce que vous récupérez';

  @override
  String deliveryHelpReportPersonNamed(String name) {
    return 'Signaler $name';
  }

  @override
  String get deliveryHelpReportPersonSubtitle => 'Pour votre sécurité';

  @override
  String get deliveryHelpNothing =>
      'Rien à signaler sur cette livraison pour le moment.';

  @override
  String get problemReportedTitle => 'Problème signalé';

  @override
  String get problemReportedBody => 'Votre signalement a bien été reçu.';

  @override
  String get problemStatusLabel => 'Statut';

  @override
  String get problemConfirmationNote =>
      'Vous pouvez suivre ce signalement depuis la livraison.';

  @override
  String get problemBackToDelivery => 'Retour à la livraison';

  @override
  String get disputeCaseReference => 'Référence du dossier';

  @override
  String get disputeViewDelivery => 'Voir la livraison';

  @override
  String get disputeWhatHappensNext => 'Et ensuite ?';

  @override
  String get disputeNextOpen =>
      'Wassla a reçu ce litige. Il n’a pas encore été examiné.';

  @override
  String get disputeNextAwaitingEvidence =>
      'Wassla a besoin de plus d’informations. Ajoutez une note ou une photo ci-dessous.';

  @override
  String get disputeNextUnderReview =>
      'Wassla examine les informations des deux parties.';

  @override
  String get disputeNextResolved =>
      'Wassla a rendu une décision. Consultez la décision et les montants ci-dessous.';

  @override
  String get disputeNextClosed => 'Ce litige est clôturé.';

  @override
  String get disputeNextUnknown =>
      'Aucune nouvelle mise à jour pour le moment.';

  @override
  String get disputeRequiredActions => 'Actions requises';

  @override
  String get disputeActionAddEvidence =>
      'Ajoutez ci-dessous les informations demandées par Wassla.';

  @override
  String get disputeNoActionNeeded =>
      'Aucune action n’est requise de votre part pour le moment.';

  @override
  String get disputeDecidedTitle => 'Décision rendue';

  @override
  String get disputeDecisionNotReceipt =>
      'Ceci est la décision de Wassla. Elle ne confirme pas que l’argent vous est déjà parvenu ; consultez votre moyen de paiement pour connaître son statut.';

  @override
  String get disputeNotAllowedReportHint =>
      'Vous pouvez toujours signaler un problème à Wassla ou contacter l’assistance.';

  @override
  String get disputeExistingBody =>
      'Vous avez déjà un litige sur cette livraison.';

  @override
  String get parcelProducts => 'Produits';

  @override
  String get parcelQuantity => 'Quantité';

  @override
  String get parcelLineWeight => 'Poids total';

  @override
  String get parcelLineValue => 'Valeur totale';

  @override
  String get parcelLineTotalsHelp =>
      'Le poids et la valeur couvrent toutes les unités de cette ligne.';

  @override
  String get parcelProductDescription => 'Description du produit (facultatif)';

  @override
  String get parcelProductDescriptionHint => 'ex. Chemise en coton bleue';

  @override
  String get parcelChooseCategory => 'Choisissez une catégorie';

  @override
  String get parcelChooseSubcategory => 'Choisissez un type';

  @override
  String get parcelAddProduct => 'Ajouter un article';

  @override
  String get parcelRemoveProduct => 'Retirer le produit';

  @override
  String get parcelChangeProduct => 'Changer de produit';

  @override
  String get parcelCategoryUnavailable =>
      'Cette catégorie n’est plus disponible. Choisissez-en une autre.';

  @override
  String get parcelMedicineWarning =>
      'Médicaments : vérifiez l’emballage d’origine, l’ordonnance et les restrictions à destination.';

  @override
  String get parcelPerfumesWarning =>
      'Les parfums sont des liquides inflammables. Vérifiez les restrictions du transporteur.';

  @override
  String get parcelApprovalNotice =>
      'Wassla vérifie ce colis après le paiement et avant sa publication. S’il est refusé, vous recevez un remboursement intégral.';

  @override
  String get parcelApprovalPostPaymentBody =>
      'Wassla vérifie ce colis avant de le publier. S’il est refusé, vous recevez un remboursement intégral.';

  @override
  String get parcelAwaitingApproval => 'En attente d’approbation';

  @override
  String get parcelRejected => 'Refusé';

  @override
  String get parcelRejectedTitle => 'Ce colis a été refusé';

  @override
  String get parcelRejectedBody =>
      'Wassla n’a pas pu l’approuver : il n’a donc pas été publié et les voyageurs ne peuvent pas le voir.';

  @override
  String get parcelRefundPending => 'Remboursement en attente';

  @override
  String get parcelRefunded => 'Remboursé';

  @override
  String get parcelQuantityRange => 'Saisissez un nombre entier de 1 à 999';

  @override
  String get parcelLineValueRange => 'Saisissez un montant jusqu’à 1 000 000 €';

  @override
  String get parcelTotalWeightExceeded =>
      'Le poids total de tous les produits ne peut pas dépasser 100 kg.';

  @override
  String get parcelTotalValueExceeded =>
      'La valeur totale de tous les produits ne peut pas dépasser 1 000 000 €.';

  @override
  String get parcelEnvelopeOnce =>
      'Une seule enveloppe peut être déclarée par colis.';

  @override
  String parcelEnvelopeWeight(String weight) {
    return 'Poids de l’enveloppe : $weight';
  }

  @override
  String get parcelProofRequired =>
      'Téléversez le justificatif demandé pour ce produit.';

  @override
  String get parcelOptionalType => 'Facultatif : choisissez un type';

  @override
  String get parcelProofPrivacy =>
      'Visible uniquement par les réviseurs Wassla';

  @override
  String get parcelProofFormatRule => 'JPEG, PNG ou PDF, jusqu’à 10 Mo.';

  @override
  String get parcelProofChooseFile => 'Choisir un fichier';

  @override
  String get parcelProofReplace => 'Remplacer';

  @override
  String get parcelProofTakePhoto => 'Prendre une photo';

  @override
  String get parcelProofUploading => 'Envoi de votre justificatif…';

  @override
  String get parcelProofReady => 'Justificatif ajouté';

  @override
  String get parcelProofUploadFailed =>
      'Le justificatif n’a pas été envoyé. Réessayez.';

  @override
  String get parcelProofTooLarge =>
      'Ce fichier dépasse 10 Mo. Choisissez-en un plus petit.';

  @override
  String get parcelProofTypeNotAllowed =>
      'Choisissez une photo JPEG ou PNG, ou un PDF simple, puis renvoyez-le.';

  @override
  String get parcelProofOneFile => 'Envoyez un seul fichier à la fois.';

  @override
  String get parcelProofPickFailed =>
      'Impossible d’ouvrir cet élément. Réessayez.';

  @override
  String get splashTagline => 'Quelqu’un y va déjà.';

  @override
  String get benefitsExampleParcel => 'Deux T-shirts';

  @override
  String get benefitsExampleFrom => 'Jijel';

  @override
  String get benefitsExampleTo => 'Paris';

  @override
  String benefitsExampleEarn(String amount) {
    return 'Gagnez $amount';
  }

  @override
  String get actionSkip => 'Passer';

  @override
  String get parcelRailPosted => 'Publié';

  @override
  String get parcelRailTravelerFound => 'Voyageur trouvé';

  @override
  String get parcelRailSearching => 'Recherche';

  @override
  String get parcelRailOnTheWay => 'En route';

  @override
  String get parcelRailDelivered => 'Livré';

  @override
  String get parcelNoTravelerYet => 'Pas encore de voyageur';

  @override
  String get parcelActionFollow => 'Suivre';

  @override
  String get homeQuestion => 'Où va votre colis ?';

  @override
  String get homeHowPostTitle => 'Publiez et payez';

  @override
  String get homeHowPostBody =>
      'Votre argent est mis de côté, pas envoyé au voyageur.';

  @override
  String get homeHowCarryTitle => 'Un voyageur vérifié transporte le colis';

  @override
  String get homeHowCarryBody => 'Vous voyez chaque étape du trajet.';

  @override
  String get homeHowCodeTitle => 'Un code confirme la livraison';

  @override
  String get homeHowCodeBody =>
      'Le destinataire vérifie le colis et donne le code. Le voyageur le remet ensuite et est payé 48 h plus tard.';

  @override
  String get homeParcelOnItsWay => 'Votre colis est en route';

  @override
  String homeParcelNamedOnItsWay(String name) {
    return '$name, en route';
  }

  @override
  String homeTripLeaves(String name, String time) {
    return '$name part à $time';
  }

  @override
  String homeTripLeavesOn(String name, String day, String time) {
    return '$name part le $day à $time';
  }

  @override
  String homeTripArrives(String mode, String name, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name atterrit vers $time',
      'other': '$name arrive vers $time',
    });
    return '$_temp0';
  }

  @override
  String homeTripArrivesOn(String mode, String name, String day, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name atterrit le $day vers $time',
      'other': '$name arrive le $day vers $time',
    });
    return '$_temp0';
  }

  @override
  String homeTripDue(String time) {
    return 'Arrivée prévue à $time';
  }

  @override
  String homeTripThere(String name, String city) {
    return '$name est à $city';
  }

  @override
  String homeYouTravel(String mode, String city) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'En vol vers $city',
      'other': 'En route vers $city',
    });
    return '$_temp0';
  }

  @override
  String homeYourTrip(String city) {
    return 'Votre trajet vers $city';
  }

  @override
  String homeYouAreIn(String city) {
    return 'Vous êtes à $city';
  }

  @override
  String homeYouLeave(String time) {
    return 'Départ aujourd’hui à $time';
  }

  @override
  String homeYouLeaveOn(String day, String time) {
    return 'Départ le $day à $time';
  }

  @override
  String homeYouArrive(String mode, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Arrivée vers $time',
      'other': 'Arrivée vers $time',
    });
    return '$_temp0';
  }

  @override
  String homeYouArriveOn(String mode, String day, String time) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Arrivée le $day vers $time',
      'other': 'Arrivée le $day vers $time',
    });
    return '$_temp0';
  }

  @override
  String get homeWhatsNext => 'La suite';

  @override
  String get homePressWhenLanded => 'Appuyez à l’atterrissage';

  @override
  String get homePressWhenArrived => 'Appuyez à l’arrivée';

  @override
  String get homePressWhenBoarded => 'Appuyez une fois à bord';

  @override
  String get homePressWhenLeft => 'Appuyez au départ';

  @override
  String get homePressWhenAtPort => 'Appuyez une fois au port';

  @override
  String homeWeTellSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'On prévient vos $count expéditeurs',
      one: 'On prévient votre expéditeur',
    );
    return '$_temp0';
  }

  @override
  String homeParcelsToGive(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis à remettre',
      one: '1 colis à remettre',
    );
    return '$_temp0';
  }

  @override
  String homeParcelsToGiveIn(String city) {
    return 'À $city';
  }

  @override
  String get homeIveLanded => 'J’ai atterri';

  @override
  String get homeIveArrived => 'J’y suis';

  @override
  String get homeImOnBoard => 'Je suis à bord';

  @override
  String get homeIveLeft => 'Je suis en route';

  @override
  String get homeImAtPort => 'Je suis au port';

  @override
  String get authSignUpTitle => 'Créer un compte';

  @override
  String authVerifySent(String email) {
    return 'Nous avons envoyé un code à six chiffres à $email.';
  }

  @override
  String get notificationsEarlier => 'Plus tôt';

  @override
  String get notificationSeeAndReply => 'Voir et répondre';

  @override
  String get notificationSeeIt => 'Voir';

  @override
  String notificationYouEarn(String amount) {
    return 'Vous gagnez $amount';
  }

  @override
  String notificationToday(String time) {
    return 'Aujourd’hui, $time';
  }

  @override
  String personAsk(Object name) {
    return 'Demander à $name';
  }

  @override
  String personSeeAllReviews(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Voir les $count avis',
      one: 'Voir l’avis',
    );
    return '$_temp0';
  }

  @override
  String get publicTitleOn => 'On peut vous trouver';

  @override
  String get publicTitleOff => 'On ne peut pas vous trouver';

  @override
  String get publicShownBody =>
      'Les autres voient votre prénom, votre photo, vos avis, vos livraisons, la vérification de votre identité, votre mois d’inscription et ces trajets.';

  @override
  String get publicNeverBody =>
      'Votre nom de famille, vos coordonnées et votre adresse exacte.';

  @override
  String get publicPreviewAction => 'Voir ce que voient les autres';

  @override
  String alertsWatchingTitle(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'On surveille $count itinéraires',
      one: 'On surveille 1 itinéraire',
    );
    return '$_temp0';
  }

  @override
  String get alertWatchAnother => 'Surveiller un autre trajet';

  @override
  String get requestWhereWhenTitle => 'Où et quand ?';

  @override
  String get requestFromLabel => 'Départ';

  @override
  String get requestToLabel => 'Arrivée';

  @override
  String get requestReadyQuestion => 'Quand le colis sera-t-il prêt ?';

  @override
  String get requestReadyToday => 'Prêt aujourd’hui';

  @override
  String get requestReadyTomorrow => 'Prêt demain';

  @override
  String requestReadyOn(String date) {
    return 'Prêt le $date';
  }

  @override
  String requestTimeSpan(String from, String to) {
    return '$from à $to';
  }

  @override
  String requestDateSpan(String from, String to) {
    return 'Du $from au $to';
  }

  @override
  String requestReadyUntilShort(String when) {
    return 'Jusqu’au $when';
  }

  @override
  String get requestMustArrive => 'Le colis doit arriver';

  @override
  String requestArriveBy(String when) {
    return 'D’ici au $when';
  }

  @override
  String get requestCityOnlyNote =>
      'Tant que personne n’a dit oui, seule la ville est visible.';

  @override
  String get requestTypesTitle => 'Que contient le colis ?';

  @override
  String get requestItemTitle => 'Votre colis';

  @override
  String get requestItemPhotoAdd => 'Ajouter une photo';

  @override
  String get requestFactWeight => 'poids';

  @override
  String get requestFactWorth => 'valeur';

  @override
  String get requestFactItems => 'articles';

  @override
  String get requestEditItem => 'Modifier cet article';

  @override
  String get requestAddNote => 'Ajouter une note pour le voyageur';

  @override
  String get requestSizeTitle => 'Quelle taille ?';

  @override
  String get requestSizeSubtitle => 'Une fois emballé.';

  @override
  String get requestFragileHelp => 'Vu par les voyageurs';

  @override
  String requestTicksLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Encore $count à cocher',
      one: 'Encore 1 à cocher',
    );
    return '$_temp0';
  }

  @override
  String get requestDetails => 'Détails';

  @override
  String get payStoryYouPay => 'Vous payez';

  @override
  String get payStoryWeHold => 'Argent mis de côté';

  @override
  String get payStoryDelivered => 'C’est livré';

  @override
  String get payStoryPaidLater => 'Voyageur payé 48 h après la livraison.';

  @override
  String get payStoryRefund => 'Pas de voyageur ? Tout vous est rendu.';

  @override
  String get guestPaymentHint => 'Par lien, sans compte';

  @override
  String get boostAddTitle => 'Ajouter un Boost ?';

  @override
  String get boostRaiseTitle => 'Augmenter votre Boost ?';

  @override
  String get boostOnlyUp =>
      'Une fois payé, il ne peut qu’augmenter. Si personne ne prend le colis, le Boost est remboursé.';

  @override
  String get boostAsSoonAsYouPay =>
      'Les voyageurs voient votre colis en premier dès votre paiement.';

  @override
  String boostGoesUp(String from, String to) {
    return 'Votre Boost passe de $from à $to.';
  }

  @override
  String get boostPaidTitle => 'Votre colis est en tête';

  @override
  String get boostPaidBody => 'Votre colis passe avant les autres.';

  @override
  String get boostIfNoOne => 'Si personne ne le prend';

  @override
  String get boostYouGetItBack => 'Remboursé';

  @override
  String get boostSeeParcel => 'Voir mon colis';

  @override
  String get requestFindTraveler => 'Trouver un voyageur';

  @override
  String requestFromDay(String day) {
    return 'Dès le $day';
  }

  @override
  String requestByDay(String day) {
    return 'D’ici au $day';
  }

  @override
  String requestHeld(String amount) {
    return '$amount mis de côté par Wassla';
  }

  @override
  String get boostSeenFirst => 'Être vu en premier';

  @override
  String get boostSeenFirstNow => 'Vu en premier';

  @override
  String requestIfNoOne(String day, String amount) {
    return 'Personne d’ici au $day ? Prolongez le délai ou récupérez vos $amount. Si vous ne faites rien, on vous rembourse.';
  }

  @override
  String requestIfNoOnePlain(String day) {
    return 'Personne d’ici au $day ? Prolongez le délai ou récupérez votre argent.';
  }

  @override
  String get parcelApprovalTitle => 'Wassla le vérifie';

  @override
  String requestHadToArriveBy(String day) {
    return 'Il devait arriver le $day au plus tard. Que voulez-vous faire ?';
  }

  @override
  String requestGetAmountBack(String amount) {
    return 'Récupérer mes $amount';
  }

  @override
  String get requestAllOfIt => 'En totalité';

  @override
  String get requestKeepLookingHint => 'Nouvelle date, même prix';

  @override
  String get boostKeptOrRefunded =>
      'Votre Boost reste si vous continuez, et vous est rendu en cas de remboursement.';

  @override
  String offerSaidYes(String name) {
    return '$name a dit oui';
  }

  @override
  String get offerYes => 'Oui, je le prends';

  @override
  String get offerNo => 'Non';

  @override
  String offerCollectIn(String place) {
    return 'À récupérer à $place';
  }

  @override
  String offerDeliverIn(String place) {
    return 'À livrer à $place';
  }

  @override
  String get offerAlreadyPaid => 'A déjà payé';

  @override
  String findTravelersCanTakeIt(String name) {
    return '$name peut le prendre';
  }

  @override
  String findTravelersAsk(String name) {
    return 'Demander à $name';
  }

  @override
  String get findTravelersAlso => 'Aussi possible';

  @override
  String get findTravelersSort => 'Trier';

  @override
  String findTravelersYouNeed(String weight) {
    return 'Il vous faut $weight kg';
  }

  @override
  String get findTravelersRoomTitle => 'Assez de place';

  @override
  String get parcelsNow => 'En cours';

  @override
  String get parcelsFinished => 'Terminés';

  @override
  String get parcelsSeeAllTravelers => 'Voir tous les voyageurs';

  @override
  String get parcelNotPaidYet => 'Pas encore payé, donc invisible';

  @override
  String get parcelPayToPost => 'Payer pour publier';

  @override
  String parcelDeliverBy(String day) {
    return 'À livrer d’ici au $day';
  }

  @override
  String parcelMeetBy(String time) {
    return 'RDV avant le $time';
  }

  @override
  String get parcelActionFindTravelers => 'Trouver';

  @override
  String get dealTheTraveler => 'le voyageur';

  @override
  String get dealTheSender => 'l’expéditeur';

  @override
  String get dealTheRecipient => 'le destinataire';

  @override
  String get dealYourTraveler => 'Votre voyageur';

  @override
  String get dealYourSender => 'Expéditeur';

  @override
  String get dealDetails => 'Détails';

  @override
  String get dealRailPaid => 'Payé';

  @override
  String get dealRailPickedUp => 'Récupéré';

  @override
  String dealRailPaidBy(String name) {
    return 'Payé par $name';
  }

  @override
  String get dealRailMoneyToYou => 'Paiement versé';

  @override
  String dealRecipientReceives(String name) {
    return '$name le reçoit';
  }

  @override
  String get dealYouGet => 'Vous recevez';

  @override
  String dealYouGetOn(String when) {
    return 'Le $when, si aucun problème n’est signalé.';
  }

  @override
  String get dealSenderHeldCaption =>
      'Nous le gardons au moins 48 heures après la livraison.';

  @override
  String dealPayoutPaidOn(String when) {
    return 'Payé le $when.';
  }

  @override
  String get dealYourTrip => 'Votre trajet';

  @override
  String get dealTheParcel => 'Le colis';

  @override
  String get dealTheParcelSubtitle => 'Contenu, infos de remise';

  @override
  String get dealAllSteps => 'Toutes les étapes';

  @override
  String get dealAllStepsSubtitle => 'Avec leurs dates';

  @override
  String get wayMapOpen => 'Voir le trajet sur la carte';

  @override
  String wayMapHow(String name) {
    return 'Estimé d’après ce que $name nous dit. Ce n’est pas une position GPS.';
  }

  @override
  String get wayMapHowYou =>
      'Estimé d’après ce que vous confirmez. Ce n’est pas une position GPS.';

  @override
  String wayWhenTime(String time) {
    return 'à $time';
  }

  @override
  String wayWhenDate(String date, String time) {
    return 'le $date à $time';
  }

  @override
  String wayHasParcel(String name) {
    return '$name a votre colis';
  }

  @override
  String wayBoarded(String name) {
    return '$name est dans l’avion';
  }

  @override
  String wayLate(String name) {
    return '$name a du retard';
  }

  @override
  String wayAskLeft(String mode, String name) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name a décollé ?',
      'drive': '$name a pris la route ?',
      'sea': '$name a pris la mer ?',
      'other': '$name a pris la route ?',
    });
    return '$_temp0';
  }

  @override
  String wayAskArrived(String mode, String name) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name a atterri ?',
      'drive': '$name est sur place ?',
      'sea': '$name est sur place ?',
      'other': '$name est sur place ?',
    });
    return '$_temp0';
  }

  @override
  String wayWaitingConfirm(String name) {
    return '$name doit encore confirmer';
  }

  @override
  String wayArrived(String name, String city) {
    return '$name est à $city';
  }

  @override
  String wayNext(String name, String recipient) {
    return 'Ensuite : $name retrouve $recipient';
  }

  @override
  String wayLeaves(String mode, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Rien à faire. Le vol part $when.',
      'drive': 'Rien à faire. Départ en voiture $when.',
      'sea': 'Rien à faire. Le ferry part $when.',
      'other': 'Rien à faire. Départ en voiture $when.',
    });
    return '$_temp0';
  }

  @override
  String wayMoving(String mode, String city) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'En vol vers $city',
      'drive': 'En route vers $city',
      'sea': 'En mer vers $city',
      'other': 'En route vers $city',
    });
    return '$_temp0';
  }

  @override
  String wayUntil(String time) {
    return 'Rien à faire avant $time environ.';
  }

  @override
  String wayLeg(String city, int part, int total) {
    return 'Étape $part sur $total, puis $city';
  }

  @override
  String get wayYouHaveParcel => 'Vous avez le colis';

  @override
  String get wayYouBoarded => 'Vous êtes dans l’avion';

  @override
  String get wayYouLate => 'Vous avez du retard';

  @override
  String get wayYouAskLeft => 'Vous êtes en route ?';

  @override
  String wayYouAskArrived(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Vous avez atterri ?',
      'drive': 'Vous êtes sur place ?',
      'sea': 'Vous êtes sur place ?',
      'other': 'Vous êtes sur place ?',
    });
    return '$_temp0';
  }

  @override
  String get wayYouConfirm => 'Confirmez-le dans votre trajet';

  @override
  String wayYouArrived(String city) {
    return 'Vous êtes à $city';
  }

  @override
  String wayYouNext(String recipient) {
    return 'Ensuite : retrouvez $recipient';
  }

  @override
  String get wayChipPicked => 'Récupéré';

  @override
  String get wayChipBoarded => 'À bord';

  @override
  String wayChipMoving(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'En vol',
      'drive': 'Sur la route',
      'sea': 'En mer',
      'other': 'Sur la route',
    });
    return '$_temp0';
  }

  @override
  String get wayChipLate => 'En retard';

  @override
  String get wayChipWaiting => 'En attente';

  @override
  String wayChipArrived(String mode) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Arrivé',
      'drive': 'Arrivé',
      'sea': 'Arrivé',
      'other': 'Arrivé',
    });
    return '$_temp0';
  }

  @override
  String wayCodeOf(String name) {
    return 'Code secret pour $name';
  }

  @override
  String get wayCodeOfRecipient => 'Code secret du destinataire';

  @override
  String get wayCodeAtDelivery => 'À montrer à la livraison';

  @override
  String get wayCodeAsk => 'À demander à la livraison';

  @override
  String wayCodeOpens(String time) {
    return 'Disponible à $time, par sécurité';
  }

  @override
  String readyGive(String name) {
    return 'Donnez-le à $name';
  }

  @override
  String readyWindow(String date, String from, String to) {
    return '$date, de $from à $to';
  }

  @override
  String get readyToday => 'Aujourd’hui';

  @override
  String get readyAgreeTime => 'Aucune heure convenue';

  @override
  String get readyAgreePlace => 'Convenez aussi du lieu exact';

  @override
  String readyLeaves(String mode, String name, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': '$name décolle $when',
      'drive': '$name part $when',
      'sea': 'Le ferry part $when',
      'other': '$name part $when',
    });
    return '$_temp0';
  }

  @override
  String readyYouLeave(String mode, String when) {
    String _temp0 = intl.Intl.selectLogic(mode, {
      'flight': 'Vous décollez $when',
      'drive': 'Vous partez $when',
      'sea': 'Votre ferry part $when',
      'other': 'Vous partez $when',
    });
    return '$_temp0';
  }

  @override
  String readyMoney(String amount) {
    return 'Vos $amount restent chez nous jusqu’à 48 h après la livraison.';
  }

  @override
  String readyEarn(String amount) {
    return '$amount pour vous, 48 h après la livraison.';
  }

  @override
  String pickupShowTo(String name) {
    return 'Montrez ceci à $name';
  }

  @override
  String pickupTurnsGreen(String name) {
    return '$name saisit le code. Puis cette page devient verte.';
  }

  @override
  String pickupDoneToday(String time) {
    return 'Fait aujourd’hui à $time';
  }

  @override
  String pickupDoneOn(String date, String time) {
    return 'Fait le $date à $time';
  }

  @override
  String get pickupFollowTrip => 'Suivre le trajet';

  @override
  String get collectTitle => 'C’est bien ça ?';

  @override
  String collectBody(String name) {
    return 'Ouvrez le colis avec $name et regardez.';
  }

  @override
  String get collectYes => 'Oui, saisir le code';

  @override
  String get collectNo => 'Non, c’est différent';

  @override
  String collectItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'articles',
      one: 'article',
    );
    return '$_temp0';
  }

  @override
  String get collectWeight => 'poids';

  @override
  String codeAskFor(String name) {
    return 'Demandez le code à $name';
  }

  @override
  String codeMoreToType(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Encore $count caractères',
      one: 'Encore 1 caractère',
    );
    return '$_temp0';
  }

  @override
  String get arrivedTitle => 'Colis arrivé';

  @override
  String arrivedGiven(String name, String recipient, String date, String time) {
    return '$name l’a remis à $recipient le $date à $time.';
  }

  @override
  String arrivedGivenTo(String recipient) {
    return 'Remis à $recipient';
  }

  @override
  String arrivedHow(String name) {
    return 'Tout s’est bien passé avec $name ?';
  }

  @override
  String arrivedWellDone(String name) {
    return 'Bravo, $name';
  }

  @override
  String get arrivedWellDoneNoName => 'Bravo';

  @override
  String arrivedHasIt(String recipient) {
    return '$recipient a le colis.';
  }

  @override
  String get recipientMore => 'Téléphone ou note, si vous voulez';

  @override
  String scheduleNeedsNewTime(String name) {
    return '$name doit changer l’heure';
  }

  @override
  String scheduleQuote(String words) {
    return '« $words »';
  }

  @override
  String scheduleLeaves(String name) {
    return '$name part';
  }

  @override
  String get scheduleArrives => 'Le colis arrive';

  @override
  String get scheduleStillOnTime => 'Toujours dans les temps';

  @override
  String get scheduleTooLate => 'Le colis arriverait après votre date';

  @override
  String scheduleYouNeedIt(String when) {
    return 'Il vous le faut d’ici au $when.';
  }

  @override
  String get scheduleIfYouSayNo =>
      'Si vous dites non, la livraison reste prévue. Vous pourrez changer d’avis.';

  @override
  String disputeAbout(String parcel, String name) {
    return '$parcel, avec $name';
  }

  @override
  String disputePauses(String name) {
    return 'Le paiement pour $name sera en pause pendant l’examen. Le remboursement n’est pas garanti.';
  }

  @override
  String get disputePausesYours =>
      'Votre paiement reste en pause pendant qu’on écoute les deux parties.';

  @override
  String disputePossibleUntil(String deadline) {
    return 'Possible jusqu’au $deadline';
  }

  @override
  String get disputeShowTitle => 'Montrez-nous';

  @override
  String get disputeShowBody =>
      'Des photos et quelques mots nous aident à décider.';

  @override
  String get disputeSent => 'Envoyée';

  @override
  String get scheduleDeclineConfirmAction => 'Dire non';

  @override
  String get routeAddStop => 'Ajouter un arrêt';

  @override
  String get journeyChooseCity => 'Choisir une ville';

  @override
  String get journeyChooseStart => 'Choisir le départ';

  @override
  String get journeyChooseEnd => 'Choisir l’arrivée';

  @override
  String get journeySwapEnds => 'Inverser les deux villes';

  @override
  String get journeyEarlierRoutes => 'Vos derniers trajets';

  @override
  String get journeyWhenFly => 'Quand partez-vous ?';

  @override
  String get journeyWhenLeave => 'Quand partez-vous ?';

  @override
  String journeyLeaves(String city) {
    return 'Départ : $city';
  }

  @override
  String journeyLands(String city) {
    return 'Arrivée : $city';
  }

  @override
  String journeyArrivesIn(String city) {
    return 'Arrivée : $city';
  }

  @override
  String get journeyHowLongFlight => 'Combien de temps dure le vol ?';

  @override
  String get journeyHowLongDrive => 'Combien de temps dure la route ?';

  @override
  String get journeyHowLongSea => 'Combien de temps dure la traversée ?';

  @override
  String get journeyChooseDuration => 'Choisir';

  @override
  String get journeyShorter => 'Une demi-heure de moins';

  @override
  String get journeyLonger => 'Une demi-heure de plus';

  @override
  String journeyHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count heures',
      one: '1 heure',
    );
    return '$_temp0';
  }

  @override
  String get journeyLocalTimes => 'Heure locale de chaque ville.';

  @override
  String get journeyTakeAnything => 'Je prends tout';

  @override
  String get journeyAnyKindAnySize => 'Tous types, toutes tailles';

  @override
  String get journeyFragileToo => 'Le fragile aussi';

  @override
  String get journeyWeightLess => 'Un kilo de moins';

  @override
  String get journeyWeightMore => 'Un kilo de plus';

  @override
  String get journeyMeetInChat => 'RDV à fixer par message';

  @override
  String get journeyMeetTimesSet => 'Vos horaires de rendez-vous';

  @override
  String get journeyMeetTitle => 'Quand peut-on vous retrouver ?';

  @override
  String get journeyMeetBeforeFlight => 'Avant le vol';

  @override
  String get journeyMeetAfterLanding => 'À l’arrivée';

  @override
  String journeyMeetBeforeLeaving(String city) {
    return 'Avant de quitter $city';
  }

  @override
  String journeyMeetAfterArriving(String city) {
    return 'Après votre arrivée à $city';
  }

  @override
  String journeyMeetHoursBefore(int count) {
    return '$count h avant';
  }

  @override
  String journeyMeetForHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count heures',
      one: '1 heure',
    );
    return '$_temp0';
  }

  @override
  String journeyMeetSpan(String from, String to) {
    return '$from – $to';
  }

  @override
  String get journeyMeetEndsHourBefore => 'Fin 1 h avant le départ';

  @override
  String get journeyMeetEndsNextDay => 'Fin le lendemain';

  @override
  String get journeyAddNote => 'Ajouter une note';

  @override
  String get journeyNextTicket => 'Ensuite : la photo de votre billet';

  @override
  String get tripFindParcels => 'Trouver des colis';

  @override
  String get tripToday => 'Aujourd’hui';

  @override
  String get tripBoarding => 'Embarquement';

  @override
  String get tripInTheAir => 'En vol';

  @override
  String get tripOnTheRoad => 'Sur la route';

  @override
  String get tripAtSea => 'En mer';

  @override
  String tripWeTellSenders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'On prévient vos $count expéditeurs.',
      one: 'On prévient votre expéditeur.',
    );
    return '$_temp0';
  }

  @override
  String get tripFinishedTitle => 'Trajet terminé';

  @override
  String tripToCollectTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis à récupérer',
      one: '1 colis à récupérer',
    );
    return '$_temp0';
  }

  @override
  String tripToGiveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis à remettre',
      one: '1 colis à remettre',
    );
    return '$_temp0';
  }

  @override
  String tripYouHaveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Vous avez $count colis',
      one: 'Vous avez 1 colis',
    );
    return '$_temp0';
  }

  @override
  String get tripGoodFlight => 'Bon vol';

  @override
  String get tripGoodTrip => 'Bonne route';

  @override
  String tripNothingUntilLanding(String time) {
    return 'Rien à faire avant l’arrivée, vers $time.';
  }

  @override
  String tripNothingUntilArrival(String time) {
    return 'Rien à faire avant l’arrivée, vers $time.';
  }

  @override
  String get tripAllDelivered => 'Tout est livré';

  @override
  String get tripNoParcelsTitle => 'Pas encore de colis';

  @override
  String get tripNoParcelsBody =>
      'Les expéditeurs sur votre route peuvent vous envoyer une demande. Vous pouvez aussi chercher des colis.';

  @override
  String get tripNothingToDo => 'Rien à faire pour l’instant';

  @override
  String get tripNothingToDoBody =>
      'On vous prévient dès qu’un colis est prêt.';

  @override
  String tripLegOf(int index, int total) {
    return 'Étape $index sur $total';
  }

  @override
  String tripYouEarn(String amount) {
    return 'Vous gagnez $amount';
  }

  @override
  String tripWithPerson(String name) {
    return 'Je suis avec $name';
  }

  @override
  String tripGiveParcel(String parcel) {
    return 'Remettre $parcel';
  }

  @override
  String get tripYouHaveIt => 'Vous l’avez';

  @override
  String tripTimeAndPlace(String time, String place) {
    return '$time, $place';
  }

  @override
  String get tripPublishTicket => 'Votre billet';

  @override
  String get tripsSeeAllParcels => 'Voir tous les colis';

  @override
  String tripHours(String from, String to) {
    return '$from à $to';
  }

  @override
  String get tripCardEmpty => 'Aucun colis';

  @override
  String get tripCardFindParcels => 'En trouver';

  @override
  String get proofThreeThings => 'La photo doit montrer ces 3 infos.';

  @override
  String get proofShowsName => 'Votre nom';

  @override
  String get proofShowsFlight => 'Vol et date';

  @override
  String get proofShowsCrossing => 'Ferry et date';

  @override
  String get proofShowsAirports => 'Les deux aéroports';

  @override
  String get proofShowsPorts => 'Les deux ports';

  @override
  String get proofAnother => 'Prendre une autre photo';

  @override
  String get photoFromLibrary => 'Choisir dans mes photos';

  @override
  String get proofPhotoLabel => 'La photo de votre billet';

  @override
  String kycPhotosLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Encore trois photos',
      two: 'Encore deux photos',
      one: 'Encore une photo',
      zero: 'Vos photos sont prêtes',
    );
    return '$_temp0';
  }

  @override
  String get kycWhyShort => 'Un voyageur vérifié inspire confiance.';

  @override
  String get kycSlotIdFront => 'Carte d’identité, recto';

  @override
  String get kycSlotIdBack => 'Carte d’identité, verso';

  @override
  String get kycSlotLicenceFront => 'Permis, recto';

  @override
  String get kycSlotLicenceBack => 'Permis, verso';

  @override
  String get kycSlotPassport => 'Passeport, page photo';

  @override
  String get kycSlotFace => 'Votre visage';

  @override
  String get kycSlotDone => 'Fait';

  @override
  String get kycSlotNow => 'Maintenant';

  @override
  String get kycSlotNext => 'Ensuite';

  @override
  String get kycTakeFront => 'Photographier le recto';

  @override
  String get kycTakeBack => 'Photographier le verso';

  @override
  String get kycTakePassport => 'Photographier la page';

  @override
  String get kycTakeFace => 'Photographier mon visage';

  @override
  String get kycUseIdCard => 'Utiliser une carte d’identité';

  @override
  String get kycUsePassport => 'Utiliser un passeport';

  @override
  String get kycUseLicence => 'Utiliser un permis de conduire';

  @override
  String get kycPendingTitle => 'On vérifie vos photos';

  @override
  String get kycApprovedTitle => 'Identité vérifiée';

  @override
  String get kycRejectedTitle => 'Vérification impossible';

  @override
  String get proofNoneTitle => 'Pas besoin de billet';

  @override
  String browseParcelsOnWay(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis sur votre route',
      one: '1 colis sur votre route',
    );
    return '$_temp0';
  }

  @override
  String get browseFilter => 'Filtrer';

  @override
  String browseFilterCount(int count) {
    return 'Filtrer ($count)';
  }

  @override
  String get browseNoParcelsHere => 'Pas encore de colis';

  @override
  String get browseNoTripsHere => 'Pas encore de trajet';

  @override
  String get browseCanTell => 'On peut vous prévenir dès qu’il y en a un.';

  @override
  String get browseWillTell => 'On vous préviendra dès qu’il y en aura un.';

  @override
  String get browseTellMe => 'Prévenez-moi';

  @override
  String get browseLookEverywhere => 'Chercher partout';

  @override
  String get previewYouEarn => 'Vous gagnez';

  @override
  String previewCollectOn(String day) {
    return 'À récupérer le $day';
  }

  @override
  String get previewCollect => 'À récupérer';

  @override
  String previewDeliverBy(String day) {
    return 'À livrer d’ici au $day';
  }

  @override
  String get previewDeliver => 'À livrer';

  @override
  String previewCityWhen(String city, String when) {
    return '$city, $when';
  }

  @override
  String get previewSender => 'L’expéditeur';

  @override
  String browseByDay(String date) {
    return 'd’ici au $date';
  }

  @override
  String get scheduleYouLeave => 'Vous partez';

  @override
  String get scheduleYouArrive => 'Vous arrivez';

  @override
  String scheduleOneMustAgree(String name) {
    return '$name doit dire oui';
  }

  @override
  String scheduleCancelCounts(String name) {
    return 'Si $name annule, cela jouera contre vous';
  }

  @override
  String get scheduleCancelCountsAny =>
      'Si un expéditeur annule, cela jouera contre vous';

  @override
  String scheduleTellWhy(String name) {
    return 'Expliquez à $name (facultatif)';
  }

  @override
  String scheduleAskName(String name) {
    return 'Demander à $name';
  }

  @override
  String scheduleNewArrival(String time) {
    return 'Nouvelle arrivée : $time';
  }

  @override
  String get earningsOnTheWay => 'Bientôt à vous';

  @override
  String get earningsPaidSoFar => 'Déjà versé';

  @override
  String earningsLineComing(String amount) {
    return '$amount en cours d’envoi';
  }

  @override
  String earningsLineProtected(String amount) {
    return '$amount après les 48 heures';
  }

  @override
  String get earningsDeliveries => 'Vos livraisons';

  @override
  String get earningsHowPaid => 'Comment on me paie';

  @override
  String earningsHeldUntil(String day) {
    return 'De côté jusqu’au $day';
  }

  @override
  String earningsPaidOn(String day) {
    return 'Versé le $day';
  }

  @override
  String earningsSentOn(String day) {
    return 'Envoyé le $day';
  }

  @override
  String get earningsNeedsCcp => 'Il faut un compte CCP';

  @override
  String get payoutCurrencyEur => 'Euros';

  @override
  String get payoutCurrencyDzd => 'Dinars';

  @override
  String get payoutEurViaStripe => 'Stripe';

  @override
  String get payoutEurViaBank => 'Virement bancaire';

  @override
  String payoutAccountIn(String way, String country) {
    return '$way, compte : $country';
  }

  @override
  String get payoutDzdVia => 'CCP, pour un compte en Algérie';

  @override
  String get payoutMethodReady => 'Prêt';

  @override
  String get payoutMethodNotSetUp => 'À configurer';

  @override
  String get payoutMethodChecking => 'En vérification';

  @override
  String get payoutMethodAttention => 'À corriger';

  @override
  String get payoutMethodOff => 'Désactivé';

  @override
  String payoutMoneyWaiting(String amount) {
    return '$amount vous attendent';
  }

  @override
  String get payoutMoneyWaitingCcp => 'Ajoutez votre CCP pour les recevoir.';

  @override
  String get payoutMoneyWaitingEur =>
      'Configurez votre compte pour les recevoir.';

  @override
  String get payoutMethodMore => 'Afficher les détails du compte';

  @override
  String collectPhotoFrom(String name) {
    return 'Photo envoyée par $name';
  }

  @override
  String get collectPhotoProtects =>
      'Cette photo vous protège à la douane et en cas de litige.';

  @override
  String get homeLookTravelers => 'Trouver des voyageurs';

  @override
  String get homeLookTravelersHint => 'Voyez qui part bientôt';

  @override
  String get homeLookTravelersFits => 'Il y en a pour votre colis';

  @override
  String get homeLookParcels => 'Trouver des colis';

  @override
  String get homeLookParcelsHint => 'Voyez les colis à transporter';

  @override
  String get homeLookParcelsFits => 'Il y en a pour votre trajet';

  @override
  String get browseForParcels => 'Pour vos colis';

  @override
  String get browseForTrips => 'Pour vos trajets';

  @override
  String get browseAllTravelers => 'Tous les voyageurs';

  @override
  String get browseAllParcels => 'Tous les colis';

  @override
  String browseTravelersFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count voyageurs peuvent le prendre',
      one: '1 voyageur peut le prendre',
    );
    return '$_temp0';
  }

  @override
  String browseParcelsFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count colis conviennent',
      one: '1 colis convient',
    );
    return '$_temp0';
  }

  @override
  String tripPersonGoing(String name, String city) {
    return '$name va à $city';
  }

  @override
  String get browseTravelersFitMany => 'Plusieurs voyageurs peuvent le prendre';

  @override
  String get browseParcelsFitMany => 'Plusieurs colis conviennent';

  @override
  String get pushAskTitle => 'Suivez votre colis';

  @override
  String get pushAskBody => 'Ce téléphone est muet pour l’instant.';

  @override
  String get pushAskSampleTitle => 'Karim est à Paris';

  @override
  String get pushAskSampleBody => 'Nadia va récupérer vos T-shirts.';

  @override
  String get pushAskParcel => 'Votre colis';

  @override
  String get pushAskParcelBody => 'Récupéré, arrivé, livré';

  @override
  String get pushAskMessagesBody => 'Quand on vous écrit';

  @override
  String get pushAskMoney => 'Argent et sécurité';

  @override
  String get pushAskMoneyBody => 'Toujours activé';

  @override
  String get pushAskOn => 'Activer';

  @override
  String get supportTitle => 'Support Wassla';

  @override
  String get supportVerifiedLabel => 'Vérifié';

  @override
  String get supportRowSubtitle => 'Une question ? Écrivez-nous.';

  @override
  String get supportHours => 'Répond chaque jour, 9 h à 22 h';

  @override
  String get supportHoursAlgeria => 'Chaque jour, 9 h à 22 h (Algérie)';

  @override
  String supportDisputeSubtitle(String title) {
    return 'À propos de votre litige, $title';
  }

  @override
  String supportGreeting(String name) {
    return 'Bonjour $name ! Dites-nous ce qui ne va pas. Une photo aide aussi.';
  }

  @override
  String get supportGreetingNoName =>
      'Bonjour ! Dites-nous ce qui ne va pas. Une photo aide aussi.';

  @override
  String get supportAboutDeliveryPrompt => 'C’est à propos de l’un d’eux ?';

  @override
  String get supportSomethingElse => 'Autre chose';

  @override
  String get supportSeeMore => 'Voir plus';

  @override
  String supportDealOnTheWay(String name) {
    return 'En route avec $name';
  }

  @override
  String supportDealYouCarry(String name) {
    return 'Vous le transportez pour $name';
  }

  @override
  String supportDealDeliveredWith(String name) {
    return 'Livré avec $name';
  }

  @override
  String supportDealDeliveredFor(String name) {
    return 'Livré pour $name';
  }

  @override
  String get supportAttached => 'Déjà joint';

  @override
  String get supportRemoveDelivery => 'Retirer la livraison';

  @override
  String get supportAboutDelivery => 'À propos d’une livraison ?';

  @override
  String supportRoute(String from, String to) {
    return '$from → $to';
  }

  @override
  String supportDeliveryLabel(String title, String route) {
    return '$title, $route';
  }

  @override
  String get supportStateReceivedTitle => 'Message bien reçu';

  @override
  String get supportStateTodayBody =>
      'Nous répondrons aujourd’hui. Vous pouvez fermer l’application, nous vous préviendrons.';

  @override
  String get supportStateTomorrowBody =>
      'Nous répondrons demain. Vous pouvez fermer l’application, nous vous préviendrons.';

  @override
  String get supportStateClosedTitle => 'Nous revenons à 9 h';

  @override
  String get supportStateClosedBody =>
      'Votre message est en première position. Nous vous préviendrons dès que nous répondons.';

  @override
  String get supportStateLateTitle => 'Désolé, cela prend plus de temps';

  @override
  String get supportStateLateBody =>
      'Vous êtes toujours dans la file, inutile d’écrire à nouveau. Nous vous préviendrons.';

  @override
  String get supportDisputeTitle => 'Colis abîmé ou perdu ?';

  @override
  String supportDisputeBody(String name, String deadline) {
    return 'Ouvrez un litige pour suspendre le paiement de $name. Possible jusqu’au $deadline.';
  }

  @override
  String supportDisputeBodyNoDeadline(String name) {
    return 'Ouvrez un litige pour suspendre le paiement de $name.';
  }

  @override
  String supportPrivateBanner(String name) {
    return 'Privé. $name ne voit pas cette discussion.';
  }

  @override
  String get supportEvidenceTitle => 'Ajouter cette photo aux preuves ?';

  @override
  String supportEvidenceBody(String name) {
    return '$name verra la photo, pas vos messages.';
  }

  @override
  String get supportEvidenceAdd => 'L’ajouter aux preuves';

  @override
  String get supportEvidenceKeep => 'La garder privée';

  @override
  String get supportEvidenceAdded => 'Ajoutée aux preuves';

  @override
  String get supportEvidenceDeclined => 'Gardée privée';

  @override
  String get supportEvidenceDecided =>
      'Une décision a déjà été prise pour cette photo.';

  @override
  String get supportEvidenceUnavailable =>
      'Cette photo ne peut pas être ajoutée aux preuves.';

  @override
  String get supportPhotoUnavailable =>
      'La photo n’a pas pu être envoyée pour le moment. Réessayez.';

  @override
  String get supportMessageTooLong => 'Ce message est trop long.';

  @override
  String get supportDeliveryUnknown => 'Cette livraison n’est plus disponible.';

  @override
  String get supportIdempotencyConflict =>
      'Ce message a déjà été envoyé avec un autre contenu.';

  @override
  String get supportSolved => 'Résolu';

  @override
  String get supportSolvedHint => 'Pas résolu ? Écrivez-nous à nouveau.';

  @override
  String get supportBtnAddEvidence => 'Ajouter une photo aux preuves';

  @override
  String get supportBtnOpenDelivery => 'Ouvrir la livraison';

  @override
  String get supportSafetyNote => 'Wassla ne demande jamais votre code secret.';

  @override
  String get supportOffTitle => 'Écrivez-nous par e-mail';

  @override
  String get supportOffBody =>
      'La discussion est fermée pour le moment. Votre historique reste ici.';

  @override
  String get supportEmailAction => 'Nous écrire';

  @override
  String get supportOtherPerson => 'L’autre personne';

  @override
  String get supportWriteTitle => 'Écrire au support Wassla';

  @override
  String get supportDeliveryAttached => 'Votre livraison est jointe';

  @override
  String supportOnlyWeRead(String name) {
    return 'Nous seuls la lisons. $name ne la voit pas.';
  }

  @override
  String get chatStaffCanReadTitle => 'Wassla peut lire cette discussion';

  @override
  String chatStaffCanReadBody(String name) {
    return 'Cette discussion seulement, et seulement pendant que le litige est ouvert. $name voit aussi ce message.';
  }

  @override
  String disputeChatReadNotice(String name) {
    return 'Pendant que le litige est ouvert, Wassla peut lire votre discussion avec $name.';
  }

  @override
  String get nameReserved =>
      'Ce nom ne peut pas être utilisé. Utilisez votre propre nom.';

  @override
  String findTravelersAsAsked(String route) {
    return '$route, comme demandé.';
  }

  @override
  String get findTravelersNewOnWassla => 'Nouveau sur Wassla';

  @override
  String findTravelersCanTakeItTo(String name, String city) {
    return '$name peut le livrer à $city';
  }

  @override
  String findTravelersCanTakeItFrom(String name, String city) {
    return '$name peut le prendre à $city';
  }

  @override
  String findTravelersCanTakeItOtherDates(String name) {
    return '$name peut le prendre à d’autres dates';
  }

  @override
  String findTravelersCanTakeItChanges(String name) {
    return '$name peut le prendre avec des changements';
  }

  @override
  String findTravelersNoOneToYet(String city) {
    return 'Personne ne va à $city pour l’instant.';
  }

  @override
  String get findTravelersNoOneFitsYet =>
      'Personne ne correspond encore exactement.';

  @override
  String get findTravelersToAnotherCity => 'Vers une autre ville';

  @override
  String get findTravelersWithChanges => 'Avec des changements';

  @override
  String partialNotTitle(String newCity, String oldCity) {
    return '$newCity, pas $oldCity';
  }

  @override
  String partialDeliveryApart(int km, String city) {
    return '$km km d’écart. Votre destinataire le récupère à $city.';
  }

  @override
  String partialPickupApart(int km, String city) {
    return '$km km d’écart. Vous le remettez à $city.';
  }

  @override
  String findTravelersUpdateCaption(String name) {
    return 'Même prix. $name doit encore dire oui.';
  }

  @override
  String findTravelersOrWait(String city) {
    return 'Ou attendre un trajet vers $city';
  }

  @override
  String get findTravelersOrWaitBody =>
      'Nous vous prévenons dès que quelqu’un correspond';

  @override
  String get findTravelersNobodyTitle => 'Pas encore de voyageur';

  @override
  String get findTravelersNobodySubtitle =>
      'Votre colis est publié. Rien à faire.';

  @override
  String findTravelersByDate(String date) {
    return 'avant le $date';
  }

  @override
  String get findTravelersAlertTitle => 'Me prévenir si quelqu’un correspond';

  @override
  String get findTravelersAlertBody => 'Sur ce téléphone';

  @override
  String get findTravelersMoreTimeTitle => 'Laisser plus de temps';

  @override
  String get findTravelersMoreTimeBody => 'Date plus tardive, même prix';

  @override
  String findTravelersRefundHint(String date) {
    return 'Personne avant le $date ? Ajoutez du temps ou récupérez tout votre argent.';
  }

  @override
  String get findTravelersRefundHintNoDate =>
      'Personne encore ? Ajoutez du temps ou récupérez tout votre argent.';

  @override
  String get offerAgreeWhereWhen =>
      'Convenez maintenant du lieu et de l’heure.';

  @override
  String chatWith(String name) {
    return 'Discuter avec $name';
  }

  @override
  String get offerSeeDelivery => 'Voir la livraison';

  @override
  String readyWithSender(String name) {
    return 'Avec $name : montrer mon code';
  }

  @override
  String readyWithTraveler(String name) {
    return 'Avec $name : vérifier le colis';
  }

  @override
  String get dealChatPill => 'Discuter';

  @override
  String get recipientStepEmailTitle =>
      'Nous lui envoyons un code secret par e-mail';

  @override
  String recipientStepEmailBody(String name) {
    return '30 minutes après la prise en charge par $name.';
  }

  @override
  String get recipientStepCheckTitle => 'Il vérifie le colis';

  @override
  String recipientStepCheckBody(String name) {
    return 'Puis il donne le code à $name.';
  }

  @override
  String recipientStepTypeTitle(String name) {
    return '$name saisit le code';
  }

  @override
  String recipientStepTypeBody(String name) {
    return 'Seulement alors, $name le remet.';
  }

  @override
  String recipientNeverGiveToTraveler(String name) {
    return 'Vous voyez aussi le code, mais ne le donnez jamais à $name. Avec ce code, $name pourrait recevoir l’argent sans livrer.';
  }

  @override
  String get deliveryKeepParcelTitle => 'Gardez le colis pour l’instant';

  @override
  String get deliveryKeepParcelBody =>
      'Ne le donnez que lorsque le code est accepté.';

  @override
  String deliveryStepCheck(String name) {
    return 'Laissez $name vérifier le colis';
  }

  @override
  String deliveryStepType(String name) {
    return 'Saisissez le code que $name a reçu par e-mail';
  }

  @override
  String get deliveryStepGive => 'Code accepté ? Donnez le colis';

  @override
  String get codeAcceptedTitle => 'Code accepté';

  @override
  String codeAcceptedGive(String name) {
    return 'Donnez maintenant le colis à $name.';
  }

  @override
  String homeCardOf(int current, int total) {
    return '$current sur $total';
  }

  @override
  String homeParcelTo(String parcel, String city) {
    return '$parcel vers $city';
  }

  @override
  String homeMustArriveBy(String day) {
    return 'Doit arriver d’ici au $day';
  }

  @override
  String homeTripFlies(String name, String time) {
    return '$name décolle aujourd’hui à $time';
  }

  @override
  String homeTripFliesOn(String name, String day, String time) {
    return '$name décolle le $day à $time';
  }

  @override
  String get homeNoParcelYet => 'Pas encore de colis';

  @override
  String get homeFindOne => 'En chercher';

  @override
  String get homeLookAction => 'Chercher';

  @override
  String get homeSeeAction => 'Voir';

  @override
  String get homeAgreeATime => 'Convenez d’un horaire';

  @override
  String homeTravelersFit(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count voyageurs conviennent',
      one: '1 voyageur convient',
    );
    return '$_temp0';
  }

  @override
  String get homeTravelersFitMany => 'Plusieurs voyageurs conviennent';

  @override
  String get nextActionCheckNewPhoto => 'Vérifier la nouvelle photo';

  @override
  String get situationNewPhoto => 'Une nouvelle photo a été prise';

  @override
  String situationNewPhotoNamed(String name) {
    return '$name a pris une nouvelle photo';
  }

  @override
  String get differentParcelSheetTitle =>
      'C’est différent. Que voulez-vous faire ?';

  @override
  String get differentParcelTakeTitle => 'Le prendre quand même';

  @override
  String differentParcelTakeSubtitle(String name) {
    return 'Nouvelle photo, puis $name confirme';
  }

  @override
  String get differentParcelRefuseTitle => 'Le refuser';

  @override
  String differentParcelRefuseSubtitle(String name) {
    return 'Laissez le colis à $name';
  }

  @override
  String get differentParcelWarning =>
      'Ne prenez jamais un objet interdit, ni un colis que vous ne pouvez pas ouvrir et vérifier.';

  @override
  String get takeDifferentTitle => 'Que prenez-vous ?';

  @override
  String get takeDifferentTakePhoto => 'Prendre une photo';

  @override
  String get takeDifferentRetakePhoto => 'Appuyez pour reprendre la photo';

  @override
  String takeDifferentYourPhotoAt(String time) {
    return 'Votre photo, $time';
  }

  @override
  String get takeDifferentWhatsDifferent => 'Qu’est-ce qui change ?';

  @override
  String get takeDifferentChipPackaging => 'Emballage';

  @override
  String get takeDifferentChipItems => 'Nombre d’articles';

  @override
  String get takeDifferentChipWeight => 'Poids';

  @override
  String get takeDifferentChipAnotherItem => 'Un autre objet';

  @override
  String get takeDifferentItemsLabel => 'Articles';

  @override
  String get takeDifferentWeightLabel => 'Poids';

  @override
  String get takeDifferentCategoryLabel => 'Type d’objet';

  @override
  String get takeDifferentCategoryPlaceholder => 'Choisissez le type d’objet';

  @override
  String get takeDifferentAgreeLead =>
      'J’ai regardé à l’intérieur. J’accepte de transporter ce colis tel qu’il est sur ma photo, et ';

  @override
  String get takeDifferentAgreeBold =>
      'j’en suis responsable jusqu’à la livraison';

  @override
  String get takeDifferentAgreeEnd => '.';

  @override
  String takeDifferentSubmit(String name) {
    return 'Demander à $name de confirmer';
  }

  @override
  String get takeDifferentMissingPhoto => 'Prenez d’abord une photo du colis.';

  @override
  String get takeDifferentMissingChange =>
      'Sélectionnez au moins un élément différent.';

  @override
  String get takeDifferentMissingItems =>
      'Indiquez le nombre d’articles (1 à 999).';

  @override
  String get takeDifferentMissingWeight => 'Indiquez le poids du colis.';

  @override
  String get takeDifferentMissingCategory => 'Choisissez le type d’objet.';

  @override
  String get takeDifferentMissingAgree =>
      'Cochez la case pour confirmer avant d’envoyer.';

  @override
  String get takeDifferentErrorInvalid =>
      'Vérifiez les informations saisies et réessayez.';

  @override
  String get takeDifferentErrorPhotoTooLarge =>
      'Cette photo est trop lourde. Reprenez-la et réessayez.';

  @override
  String get takeDifferentErrorPhotoUnavailable =>
      'Impossible d’enregistrer la photo pour le moment. Réessayez dans un instant.';

  @override
  String get cannotTakeTitle => 'Vous ne pouvez pas le prendre';

  @override
  String cannotTakeNeedsApproval(String name) {
    return 'Ce type d’objet doit être vérifié par Wassla avant de voyager. Laissez-le à $name.';
  }

  @override
  String cannotTakeUnavailable(String name) {
    return 'Ce type d’objet n’est pas autorisé pour cette livraison. Laissez-le à $name.';
  }

  @override
  String cannotTakeTooHeavy(String max, String name) {
    return 'Ce colis dépasse la limite de $max pour cette livraison. Laissez-le à $name.';
  }

  @override
  String cannotTakeTooHeavyGeneric(String name) {
    return 'Ce colis est trop lourd pour cette livraison. Laissez-le à $name.';
  }

  @override
  String get cannotTakeListTitle => 'Vous ne pouvez pas prendre';

  @override
  String get cannotTakeRuleForbidden => 'Les objets interdits';

  @override
  String get cannotTakeRuleApproval =>
      'Les objets que Wassla doit approuver d’abord';

  @override
  String get cannotTakeRuleWeight =>
      'Plus de 1 kg de plus que le poids annoncé';

  @override
  String get cannotTakeRefuseAction => 'Refuser le colis';

  @override
  String waitingForPerson(String name) {
    return 'En attente de $name';
  }

  @override
  String waitingForPersonBody(String name) {
    return '$name vérifie votre photo sur son téléphone. La page du code s’ouvrira toute seule.';
  }

  @override
  String waitingCodeLockedNote(String name) {
    return 'Le code de retrait ne fonctionne pas tant que $name n’a pas dit oui. Ne partez pas encore avec le colis.';
  }

  @override
  String get waitingRefuseInstead => 'Le refuser plutôt';

  @override
  String differenceDeclinedNotice(String name) {
    return '$name a indiqué que ce n’est pas son colis. Refusez-le ou prenez une nouvelle photo.';
  }

  @override
  String get confirmDifferenceTitle => 'Est-ce bien votre colis ?';

  @override
  String confirmDifferenceSubtitle(String name) {
    return '$name indique qu’il diffère de votre photo, mais accepte de le prendre.';
  }

  @override
  String get confirmDifferenceYourPhoto => 'Votre photo';

  @override
  String get confirmDifferencePackagingChanged => 'Modifié';

  @override
  String get confirmDifferenceItemLabel => 'Objet';

  @override
  String get confirmDifferencePriceLabel => 'Prix';

  @override
  String get confirmDifferencePriceNoChange => 'Inchangé';

  @override
  String differenceChangedA11y(String label, String before, String after) {
    return '$label : avant $before, maintenant $after';
  }

  @override
  String confirmDifferenceCounts(String name) {
    return 'Désormais, c’est la photo de $name qui fait foi.';
  }

  @override
  String get confirmDifferenceYes => 'Oui, afficher le code de retrait';

  @override
  String get confirmDifferenceNo => 'Non, ce n’est pas ça';

  @override
  String get confirmDifferenceWaitPhoto =>
      'Attendez le chargement de la nouvelle photo avant de confirmer.';

  @override
  String get confirmDifferenceClosedRefresh =>
      'La situation a changé entre-temps. Voici l’état actuel.';

  @override
  String confirmDifferenceDeclinedTitle(String name) {
    return 'Nous avons prévenu $name';
  }

  @override
  String get confirmDifferenceDeclinedBody =>
      'Apportez le colis de votre photo pour que le code fonctionne, ou annulez la livraison.';

  @override
  String get takenAsDifferentTitle => 'Pris malgré la différence';

  @override
  String get takenAsDifferentRowSubtitle =>
      'Voir les deux photos et ce qui a changé';

  @override
  String get takenAsDifferentBefore => 'Avant';

  @override
  String takenAsDifferentAfter(String name, String time) {
    return '$name, $time';
  }

  @override
  String get takenAsDifferentYouShort => 'Vous';

  @override
  String takenAsDifferentTravelerAgreed(String name) {
    return '$name a pris une nouvelle photo et accepté de le transporter et d’en être responsable';
  }

  @override
  String get takenAsDifferentYouAgreed =>
      'Vous avez pris une nouvelle photo et accepté de le transporter et d’en être responsable';

  @override
  String takenAsDifferentSenderConfirmed(String name) {
    return '$name a confirmé que c’est son colis';
  }

  @override
  String get takenAsDifferentYouConfirmed =>
      'Vous avez confirmé que c’est votre colis';

  @override
  String get takenAsDifferentPickupEntered => 'Code de retrait saisi';

  @override
  String get takenAsDifferentStaffNote =>
      'L’équipe Wassla voit les deux photos et ces horaires en cas de litige.';

  @override
  String get photoNoLongerKept => 'Cette photo n’est plus conservée';

  @override
  String get refuseParcelTitle => 'Refuser le colis';

  @override
  String refuseParcelSubtitle(String name) {
    return 'Laissez-le à $name. Ne saisissez pas le code de retrait.';
  }

  @override
  String get refuseParcelWhy => 'Pourquoi ?';

  @override
  String get refusalReasonAnotherItem => 'C’est un autre objet';

  @override
  String get refusalReasonTooBig => 'Trop grand ou trop lourd';

  @override
  String get refusalReasonForbidden => 'Interdit';

  @override
  String get refusalReasonCannotInspect => 'Je ne peux pas regarder dedans';

  @override
  String get refusalReasonOther => 'Autre';

  @override
  String get refuseParcelPhotoLabel => 'Photo du colis';

  @override
  String get refuseParcelPhotoCaption =>
      'Seule l’équipe Wassla la voit. Elle montre que le colis était différent.';

  @override
  String get refuseParcelNoPhotoNote =>
      'Wassla ne peut vous verser une indemnité pour le déplacement que si votre photo montre que le colis était différent.';

  @override
  String get refuseParcelNoteOptional => 'Ajouter une note (facultatif)';

  @override
  String get refuseParcelNoteRequired => 'Ajouter une note';

  @override
  String refuseParcelNoteHint(String name) {
    return '$name peut aussi la lire.';
  }

  @override
  String get refuseParcelPickReason => 'Choisissez d’abord une raison.';

  @override
  String get refuseParcelOtherNeedsNote =>
      'Écrivez une courte note pour expliquer pourquoi.';

  @override
  String get refuseParcelContinueWithoutPhoto => 'Continuer sans photo';

  @override
  String get refusedTravelerTitle => 'Vous avez refusé le colis';

  @override
  String refusedTravelerSubtitle(String name) {
    return '$name et Wassla ont été prévenus. La livraison reste ouverte et personne n’a été remboursé.';
  }

  @override
  String refusedTravelerBringsTitle(String name) {
    return '$name apporte le bon colis';
  }

  @override
  String get refusedTravelerBringsBody =>
      'Vérifiez-le à nouveau. Le même code de retrait fonctionne.';

  @override
  String get refusedTravelerWasslaTitle => 'Wassla vérifie votre photo';

  @override
  String refusedTravelerWasslaBody(String amount) {
    return 'Si le colis était différent, la livraison est annulée et vous recevez $amount pour le déplacement.';
  }

  @override
  String get refusedTravelerNoPhotoTitle => 'Aucune photo n’a été envoyée';

  @override
  String get refusedTravelerNoPhotoBody =>
      'Ajoutez une photo pour que Wassla puisse vérifier. Sans photo, pas d’indemnité pour le déplacement.';

  @override
  String get refusedAddPhotoAction => 'Ajouter une photo';

  @override
  String get refusedTravelerCancelTitle => 'Ou vous annulez';

  @override
  String refusedTravelerCancelFullRefund(String name) {
    return '$name reçoit un remboursement intégral et vous ne recevez rien. Mieux vaut attendre la vérification de Wassla.';
  }

  @override
  String get refusedTravelerCancelGeneric =>
      'Consultez les conditions avant d’annuler.';

  @override
  String refusedSenderTitle(String name) {
    return '$name a refusé le colis';
  }

  @override
  String refusedSenderSubtitleWithReason(String reason) {
    String _temp0 = intl.Intl.selectLogic(reason, {
      'another_item': 'c’est un autre objet',
      'too_big': 'trop grand ou trop lourd',
      'forbidden': 'objet interdit',
      'cannot_inspect': 'impossible de regarder à l’intérieur',
      'other': 'voir la note ci-dessous',
    });
    return 'Raison : $_temp0. Vous gardez le colis et rien n’a encore été remboursé.';
  }

  @override
  String get refusedSenderSubtitle =>
      'Vous gardez le colis et rien n’a encore été remboursé.';

  @override
  String refusedSenderNoteFrom(String name) {
    return 'Note de $name';
  }

  @override
  String get refusedSenderBringTitle => 'Apportez le colis de votre photo';

  @override
  String refusedSenderBringBody(String name) {
    return '$name le vérifie à nouveau. Votre code de retrait fonctionne toujours.';
  }

  @override
  String get refusedSenderCancelTitle => 'Ou annuler';

  @override
  String get refusedMoneyYouPaid => 'Vous avez payé';

  @override
  String get refusedMoneyBackToYou => 'Remboursé';

  @override
  String refusedMessagePerson(String name) {
    return 'Écrire à $name';
  }

  @override
  String get refusedCancelDelivery => 'Annuler la livraison';

  @override
  String get refusedSeeWhatHappensNext => 'Voir la suite';

  @override
  String get moneyTotalPaid => 'Total payé';

  @override
  String get moneyNotRefunded => 'Non remboursé';

  @override
  String cancelTravelerCompensation(String amount) {
    return 'Vous recevez $amount pour le déplacement.';
  }

  @override
  String get cancelTravelerFullRefund =>
      'L’expéditeur reçoit un remboursement intégral et vous n’êtes pas payé.';

  @override
  String get cancelTravelerNoPay =>
      'Vous n’êtes pas payé pour cette livraison.';

  @override
  String offerAcceptSenderConfirmTitle(String amount) {
    return 'Accepter pour $amount ?';
  }

  @override
  String get offerAcceptSenderBody =>
      'Une fois accepté, vous pourrez discuter pour organiser la remise.';

  @override
  String currencyWord(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'AED': 'dirhams',
      'CAD': 'dollars canadiens',
      'CHF': 'francs suisses',
      'CNY': 'yuans',
      'GBP': 'livres sterling',
      'MAD': 'dirhams',
      'QAR': 'riyals',
      'SAR': 'riyals',
      'TRY': 'livres turques',
      'USD': 'dollars',
      'other': '$code',
    });
    return '$_temp0';
  }

  @override
  String moneyAbout(String amount) {
    return 'environ $amount';
  }

  @override
  String a11yMoneyEstimate(String local, String euros) {
    return 'environ $local, $euros';
  }

  @override
  String get paymentProviderCard => 'Carte bancaire';

  @override
  String get paymentPayByCard => 'Payer par carte';

  @override
  String paymentCardExactAmount(String currency) {
    return 'La page de carte affiche le montant exact en $currency. Il peut varier un peu. Vous pouvez aussi y choisir l’euro.';
  }

  @override
  String paymentPlaceNowTitle(String country) {
    String _temp0 = intl.Intl.selectLogic(country, {
      'DZ': 'Vous êtes en Algérie actuellement',
      'TN': 'Vous êtes en Tunisie actuellement',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String paymentPlaceEurosBody(String country) {
    String _temp0 = intl.Intl.selectLogic(country, {
      'DZ': 'Les paiements faits depuis l’Algérie sont en euros.',
      'TN': 'Les paiements faits depuis la Tunisie sont en euros.',
      'other': '',
    });
    return '$_temp0';
  }

  @override
  String get payResultFullRefundTitle => 'En cas de remboursement intégral';

  @override
  String payResultFullRefundBody(String amount) {
    return 'Vous récupérez $amount';
  }

  @override
  String earningsSentEuros(String amount) {
    return 'Nous vous envoyons $amount';
  }

  @override
  String get earningsManualNoteTitle => 'Nous vous envoyons des euros';

  @override
  String earningsManualNoteBody(String currency) {
    return 'Votre banque les convertit en $currency à son propre taux, le montant peut donc varier.';
  }

  @override
  String earningsFromEuros(String amount) {
    return 'Converti depuis $amount';
  }

  @override
  String earningsStripeNoteTitle(String currency) {
    return 'Vous êtes payé en $currency';
  }

  @override
  String get earningsStripeNoteBody =>
      'Stripe convertit les euros le jour du versement, le montant peut donc varier un peu.';
}
