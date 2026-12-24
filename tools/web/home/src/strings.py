"""Every word on the page: French, English, Arabic, side by side.

Words inside the phone are the app's own (mobile/lib/l10n/app_{fr,en,ar}.arb); the key is named
after `#`. A non-breaking space is written as ~. {name}, {to}, {pay}... follow the visitor's trip:
home.js fills them (facts), so an amount or a city is never written here.
"""

LANGS = ('fr', 'en', 'ar')

T = {
    # The page itself -----------------------------------------------------------------
    'title': ('Wassla, envoyez un colis avec un voyageur', 'Wassla, send a parcel with a traveler', 'Wassla، أرسل طردك مع مسافر'),
    'description': (
        'Une personne qui fait déjà le trajet emporte votre colis, entre 19 pays. Voyez le prix tout de suite et l’application, étape par étape. Et si vous voyagez, voyez ce que vous gagnez.',
        'Someone already making the trip carries your parcel, between 19 countries. See the price at once, and the app step by step. Traveling? See what you would earn.',
        'ينقل طردك شخص مسافر أصلًا، بين 19 دولة. اعرف السعر فورًا وشاهد التطبيق خطوة بخطوة. وإذا كنت مسافرًا، فاعرف كم تكسب.'),
    'skip': ('Aller au contenu', 'Skip to content', 'انتقل إلى المحتوى'),
    'home': ('Wassla, accueil', 'Wassla, home', 'Wassla، الصفحة الرئيسية'),
    'language': ('Langue', 'Language', 'اللغة'),

    # The Earth -----------------------------------------------------------------------
    'from': ('De', 'From', 'من'),  # browseFilterFrom, browseFilterTo
    'to': ('Vers', 'To', 'إلى'),
    'lands': ('Pays', 'Country', 'الدولة'),
    'example': (  # shown without a script only
        '{what}, {kg}, {of_from} à {to}. Vous payez {pay}, le voyageur reçoit {get}.',
        '{what}, {kg}, from {from} to {to}. You pay {pay}, the traveler receives {get}.',
        '{what}، {kg}، من {from} إلى {to}. تدفع {pay} ويحصل المسافر على {get}.'),
    'film': ('Un envoi, étape par étape', 'One delivery, step by step', 'إرسال طرد خطوة بخطوة'),
    'side': ('Vous envoyez ou vous voyagez', 'You send or you travel', 'ترسل أو تسافر'),
    'choose': ('Choisir mon trajet', 'Choose my route', 'اختر مسارك'),
    'dock': ('Votre colis', 'Your parcel', 'طردك'),
    'mode_send': ('J’envoie', 'I send', 'أرسل طردًا'),
    'mode_travel': ('Je voyage', 'I travel', 'أسافر'),
    'mode_earn': (' et je gagne', ' and earn', ' وأكسب'),  # left out where there is no room
    'enough': ('C’est bon', 'Done', 'تم'),
    'swap': ('Inverser le sens', 'Swap direction', 'اعكس الاتجاه'),
    'weight': ('Poids du colis', 'Parcel weight', 'وزن الطرد'),
    'pay': ('Vous payez', 'You pay', 'تدفع'),
    'follow': ('Comment ça marche', 'How it works', 'كيف تعمل Wassla؟'),
    'note': ('Exemple. L’application donne le prix exact.', 'Example. The app gives the exact price.', 'مثال. السعر الدقيق في التطبيق.'),

    'pause': ('Pause', 'Pause', 'إيقاف مؤقت'),

    # The app, scene by scene: what the page says (c) and what a screen reader hears (d) ------
    'c1': ('Prix fixe, argent~mis~de~côté', 'Fixed price, money~set~aside', 'سعر ثابت، والمال~محفوظ'),
    'c2': ('Un~voyageur vérifié~dit~oui', 'A~verified~traveler says~yes', 'مسافر موثّق يوافق'),
    'c3': ('Vous~retrouvez {name}', 'You~meet {name}', 'لقاؤك~مع {name}'),
    'c4': ('Un code secret à~la~remise', 'A secret code at~handover', 'رمز سري لتسليم الطرد'),
    'c5': ('Vous suivez chaque~étape', 'You follow every~step', 'تتابع كل مرحلة'),
    'c6': ('Et c’est livré', 'And it’s delivered', 'وتم التسليم'),
    'c7': ('Le voyageur est payé 48~h~après', 'The traveler is paid 48~hours~later', 'يُدفع للمسافر بعد~48~ساعة'),
    'c8': ('Vous voyagez~? Gagnez ', 'Traveling? Earn ', 'أنت مسافر؟ اكسب '),
    'd1': ('Dans l’application, vous voyez le prix et vous payez. L’argent est mis de côté jusqu’à 48 heures après la livraison. Sans voyageur, tout vous est rendu.', 'In the app, you see the price and you pay. The money is set aside until 48 hours after delivery. With no traveler, you get it all back.', 'في التطبيق، ترى السعر وتدفع. ويبقى المال محفوظًا حتى مرور 48 ساعة على التسليم. وإذا لم يوجد مسافر، تسترد كامل المبلغ.'),
    'd2': ('Le voyageur accepte, avec ses heures de départ et d’arrivée.', 'The traveler accepts, with departure and arrival times.', 'يوافق المسافر، مع وقتي الانطلاق والوصول.'),
    'd3': ('L’heure et le lieu du rendez-vous. Le paiement reste chez Wassla jusqu’à 48 heures après la livraison.', 'The meeting time and place. The payment stays with Wassla until 48 hours after delivery.', 'وقت اللقاء ومكانه. يبقى المبلغ لدى Wassla حتى مرور 48 ساعة على التسليم.'),
    'd4': ('Vous montrez un code de huit caractères quand le voyageur tient le colis. Il le saisit et la page devient verte.', 'You show an eight-character code once the traveler holds the parcel. They type it and the page turns green.', 'تعرض رمزًا من ثماني خانات عندما يكون الطرد في يد المسافر. يكتبه فتصبح الصفحة خضراء.'),
    'd5': ('Le départ, le trajet, l’arrivée~: chaque étape s’affiche.', 'Leaving, on the way, there: each step shows.', 'الانطلاق، الطريق، الوصول: تظهر كل مرحلة.'),
    'd6': ('Le colis est remis à son destinataire.', 'The parcel is handed to its recipient.', 'سُلّم الطرد إلى المستلم.'),
    'd7': ('Le voyageur voit son argent, puis le versement.', 'The traveler sees their money, then the payout.', 'يرى المسافر أمواله ثم تحويلها.'),
    'd8': ('Des colis à transporter et ce que chacun rapporte. Touchez ceux que vous prendriez.', 'Parcels to carry and what each one earns. Touch the ones you would take.', 'طرود للنقل وما تكسبه من كل واحد. المس ما قد تأخذه منها.'),
    # The same scenes for someone who said "I'm traveling": `_v` takes the place of the word above it.
    'c8_v': ('Au total, ', 'In total, ', 'المجموع: '),
    'c2_v': ('Vous dites oui~ou~non', 'You say yes~or~no', 'تقبل الطرد أو~ترفضه'),
    'c4_v': ('Un code secret à~la~remise', 'A secret code at~handover', 'رمز سري لاستلام الطرد'),
    'c5_v': ('Le colis voyage avec~vous', 'The parcel travels with~you', 'الطرد يسافر~معك'),
    'c7_v': ('Votre argent, 48~h~après', 'Your money, 48~hours~later', 'أموالك بعد~48~ساعة'),
    'd2_v': ('L’expéditeur vous demande de transporter son colis. Vous voyez ce que vous gagnez, puis vous répondez.', 'The sender asks you to carry the parcel. You see what you earn, then you answer.', 'يطلب منك المُرسِل حمل طرده. ترى ما ستكسبه ثم تجيب.'),
    'd4_v': ('L’expéditeur vous montre un code de huit caractères. Vous le saisissez et le colis est avec vous.', 'The sender shows you an eight-character code. You type it and the parcel is with you.', 'يعرض عليك المُرسِل رمزًا من ثماني خانات. تكتبه فيصبح الطرد معك.'),
    'd6_v': ('Vous remettez le colis à son destinataire.', 'You hand the parcel to its recipient.', 'تسلّم الطرد إلى المستلم.'),
    'd7_v': ('Vous voyez votre argent, puis le versement.', 'You see your money, then the payout.', 'ترى أموالك ثم تحويلها.'),

    # The end -------------------------------------------------------------------------
    'end_soon': ('Bientôt sur Android, puis~sur~iPhone', 'Coming soon to Android, then~iPhone', 'قريبًا على Android ثم~iPhone'),
    'know': ('Bon à savoir', 'Good to know', 'معلومات مهمة'),
    'k1': ('Le prix est fixé par Wassla. Les frais s’ajoutent à ce que reçoit le voyageur.', 'Wassla sets the price. The fee is added on top of what the traveler receives.', 'تحدد Wassla السعر. تُضاف الرسوم إلى ما يحصل عليه المسافر.'),
    'k2': ('Si personne ne prend votre colis à temps, vous prolongez ou tout vous est rendu, frais compris.', 'If nobody takes your parcel in time, you extend the date or get everything back, fee included.', 'إذا لم يأخذ أحد طردك في الوقت المحدد، تمدد المهلة أو تسترد المبلغ كاملًا مع الرسوم.'),
    'k3': ('Un problème signalé dans les 48~h suspend le versement.', 'A problem reported within 48~hours puts the payout on hold.', 'الإبلاغ عن مشكلة خلال 48 ساعة يعلّق الدفع للمسافر.'),
    'k4': ('Une personne contrôle l’identité de chaque voyageur. Chaque vol demande un billet vérifié.', 'A person checks every traveler’s identity. Every flight needs a checked ticket.', 'يراجع شخص هوية كل مسافر. وكل رحلة جوية تتطلب تذكرة موثّقة.'),
    'k5': ('L’expéditeur déclare ce qu’il envoie.', 'The sender declares what they send.', 'المُرسِل مسؤول عن التصريح بما يرسله.'),
    'k5_l': ('Voir les articles interdits', 'See prohibited items', 'اطّلع على الأغراض الممنوعة'),

    # Footer --------------------------------------------------------------------------
    'samples': ('Les personnes, les colis et les prix montrés sur cette page sont des exemples.', 'The people, parcels and prices shown on this page are examples.', 'الأشخاص والطرود والأسعار الظاهرة في هذه الصفحة أمثلة فقط.'),
    'f_terms': ('Conditions d’utilisation', 'Terms of Service', 'شروط الخدمة'),
    'f_privacy': ('Confidentialité', 'Privacy Policy', 'سياسة الخصوصية'),
    'f_items': ('Articles interdits', 'Prohibited items', 'الأغراض الممنوعة'),
    'f_support': ('Support et contact', 'Support and contact', 'الدعم والتواصل'),
    'f_delete': ('Supprimer votre compte', 'Delete your account', 'حذف حسابك'),
    'f_draft': (
        'Les pages produit et juridiques sont des brouillons, en attente de la relecture juridique française, européenne et algérienne. Les pages juridiques sont publiées en anglais pour l’instant.',
        'Product and policy pages are drafts pending final French, EU and Algerian legal review.',
        'صفحات المنتج والصفحات القانونية مسوّدات بانتظار المراجعة القانونية الفرنسية والأوروبية والجزائرية. والصفحات القانونية منشورة بالإنجليزية في الوقت الحالي.'),

    # The app's words, inside the phone -------------------------------------------------
    'what_t': ('{what}',) * 3, 'kg_t': ('{kg}',) * 3, 'initial_t': ('{initial}',) * 3, 'sender_first': ('{sender_initial}',) * 3, 'mark_from': ('{flag_from}',) * 3, 'mark_to': ('{flag_to}',) * 3, 'name_t': ('{name}',) * 3, 'get_t': ('{get}',) * 3, 'sender_t': ('{sender}',) * 3,
    'way_only_t': ('{from}{arrow}{to}',) * 3,
    'way_kg_t': ('{from}{arrow}{to} · {kg}',) * 3,
    'pay_t': ('{pay}',) * 3, 'older_t': ('{older}',) * 3,
    'split_t': ('{get} voyageur + {fee} Wassla', '{get} traveler + {fee} Wassla', '{get} للمسافر + {fee} لـ Wassla'),  # moneySplit
    'story1': ('Vous payez', 'You pay', 'أنت تدفع'),  # payStoryYouPay
    'story2': ('Argent mis de~côté', 'We hold it', 'نحتفظ بالمال'),  # payStoryWeHold
    'story3': ('C’est livré', 'It’s delivered', 'يتم التسليم'),  # payStoryDelivered
    'story_later': ('Voyageur payé 48~h après la livraison.', 'Traveler paid 48~h after delivery.', 'يُدفع للمسافر بعد التسليم بـ48~ساعة.'),  # payStoryPaidLater
    'story_refund': ('Pas de voyageur~? Tout vous est rendu.', 'No traveler? You get it all back.', 'لا يوجد مسافر؟ تسترد كامل المبلغ.'),  # payStoryRefund
    'pay_button': ('Payer {pay} pour publier', 'Pay {pay} to post', 'ادفع {pay} للنشر'),  # postingPaymentPayAction
    'r4': ('Livré', 'Delivered', 'سُلّم'),  # parcelRailDelivered
    'said_yes': ('{name} a dit oui', '{name} said yes', 'وصلت موافقة {name}'),  # offerSaidYes
    'leaves_t': ('Votre colis part le {day_off} à~{leaves}.', 'Your parcel leaves {day_off} at~{leaves}.', 'طردك ينطلق يوم {day_off} على الساعة~{leaves}.'),  # offerParcelLeaves
    'times_t': ('<i>{flag_from}{from}<b>{leaves}</b></i><i>{flag_to}{to}<b>{lands}</b>{next_day}</i>',) * 3,
    'times2_t': ('<i>{flag_from}{from}<b>{leaves}</b></i><i>{flag_to}{to}<b>{landed}</b>{next_day}</i>',) * 3,
    'between': ('{ic_line}',) * 3,
    'see_when': ('Voir quand se retrouver', 'See when to meet', 'اعرف موعد اللقاء'),  # offerAcceptedOpenAction
    'trouble': ('Un souci~?', 'Something wrong?', 'هل لديك مشكلة؟'),  # dealHavingProblem
    'give_t': ('Donnez-le à {name}', 'Give it to {name}', 'سلّمه إلى {name}'),  # readyGive
    'id_ok': ('Identité vérifiée', 'Identity verified', 'الهوية موثّقة'),  # findTravelersIdentityVerified
    'today_at': ('Aujourd’hui à {meet}', 'Today at {meet}', 'اليوم على الساعة {meet}'),  # readyToday, wayWhenTime
    'takes_off': ('{w_takes_off}',) * 3,  # readyLeaves
    'airport_t': ('{w_airport_t}',) * 3,
    'entrance': ('{w_entrance}',) * 3,
    'money_t': ('Vos {pay} restent chez nous jusqu’à 48~h après la livraison.', 'Your {pay} stays with us until 48~hours after delivery.', 'يبقى مبلغ {pay} لدينا حتى مرور 48~ساعة على التسليم.'),  # readyMoney
    'with_t': ('Je suis avec {name}', 'I’m with {name}', 'أنا مع {name}'),  # readyWith
    'code_next': ('Ensuite, votre code secret.', 'Your secret code comes next.', 'بعدها يظهر رمزك السري.'),  # readyCodeNext
    'show_t': ('Montrez ceci à {name}', 'Show this to {name}', 'اعرض هذا على {name}'),  # pickupShowTo
    'only_t': ('Seulement quand {name} tient le colis.', 'Only when {name} is holding the parcel.', 'فقط عندما يكون الطرد في يد {name}.'),  # pickupSenderInstruction
    'green_t': ('{name} saisit le code. Puis cette page devient verte.', '{name} types it in. Then this page turns green.', 'بعد إدخال الرمز على هاتف {name}، تصبح هذه الصفحة خضراء.'),  # pickupTurnsGreen
    'never': ('N’envoyez jamais ce code par message', 'Never send this code in a message', 'لا ترسل هذا الرمز في رسالة أبدًا'),  # pickupSenderWarning
    'has_t': ('{name} a votre colis', '{name} has your parcel', 'طردك مع {name}'),  # wayHasParcel
    'done_today': ('Fait aujourd’hui à {met}', 'Done today at {met}', 'تم اليوم على الساعة {met}'),  # pickupDoneToday
    'follow_trip': ('Suivre le trajet', 'Follow the trip', 'تتبّع الرحلة'),  # pickupFollowTrip
    'on_board': ('{w_on_board}',) * 3,  # wayChipBoarded
    'in_air': ('{ic_chip}{w_in_air}',) * 3,  # wayChipMoving
    'arrived_chip': ('{w_arrived_chip}',) * 3,  # wayChipArrived
    'boarded_t': ('{w_boarded_t}',) * 3,  # wayBoarded
    'nothing1': ('{w_nothing1}',) * 3,  # wayLeaves
    'flying_t': ('{w_flying_t}',) * 3,  # wayMoving
    'nothing2': ('Rien à faire avant {lands} environ.', 'Nothing to do until about {lands}.', 'لا شيء مطلوب حتى {lands} تقريبًا.'),  # wayUntil
    'is_in': ('{name} est à {to}', '{name} is in {to}', '{name} في {to}'),  # wayArrived
    'next_t': ('Ensuite~: {name} retrouve {recipient}', 'Next: {name} meets {recipient}', 'التالي: لقاء {name} و{recipient}'),  # wayNext
    'code_of': ('Code secret pour {recipient}', '{recipient}’s secret code', 'رمز {recipient} السري'),  # wayCodeOf
    'at_delivery': ('À montrer à la livraison', 'Shown at delivery', 'يُعرض عند التسليم'),  # wayCodeAtDelivery
    'details': ('Détails', 'Details', 'التفاصيل'),  # dealDetails
    'flight_day': ('{ic_head}{day_off}',) * 3,
    'arrived': ('Colis arrivé', 'It arrived', 'وصل طردك'),  # arrivedTitle
    'given_t': ('{name} l’a remis à {recipient} le {day_in} à~{given}.', '{name} gave it to {recipient} on {day_in} at~{given}.', 'من {name} إلى {recipient} يوم {day_in}، {given}.'),  # arrivedGiven
    'given_to': ('Remis à {recipient}', 'Given to {recipient}', 'سُلّم إلى {recipient}'),  # arrivedGivenTo
    'done': ('Terminé', 'Done', 'تم'),  # actionDone
    'coming': ('Bientôt à vous', 'On its way to you', 'في طريقها إليك'),  # earningsOnTheWay
    'after48': ('{get} après les 48 heures', '{get} after the 48 hours', '{get} بعد مهلة 48 ساعة'),  # earningsLineProtected
    'deliveries': ('Vos livraisons', 'Your deliveries', 'توصيلاتك'),  # earningsDeliveries
    'held_until': ('De côté jusqu’au {day_out}', 'Held until {day_out}', 'محفوظ حتى {day_out}'),  # earningsHeldUntil
    'your_money': ('Votre argent', 'Your money', 'أموالك'),  # earningsTitle
    'paid_on': ('Versé le {day_paid}', 'Paid {day_paid}', 'دُفع في {day_paid}'),  # earningsPaidOn
    'paid_so_far': ('Déjà versé', 'Paid to you so far', 'ما استلمته حتى الآن'),  # earningsPaidSoFar
    # A traveler's own words for the same screens, and the two screens only a traveler sees
    'asks_t': ('{sender} vous demande de transporter ce colis', '{sender} asks you to carry this parcel', '{asks} منك {sender} حمل هذا الطرد'),  # offerTravelerHeading; in Arabic the verb follows the person
    'prepaid': ('A déjà payé', 'Already paid', 'المبلغ مدفوع'),  # offerAlreadyPaid
    'collect_t': ('À récupérer à {from}', 'Collect in {from}', 'الاستلام في {from}'),  # offerCollectIn
    'deliver_t': ('À livrer à {to}', 'Deliver in {to}', 'التسليم في {to}'),  # offerDeliverIn
    'you_earn': ('Vous gagnez', 'You earn', 'ستحصل على'),  # offerYouEarn
    'terms': ('Paiement 48~h après la livraison. Vous pourrez lui écrire après avoir dit oui.', 'You’re paid 48~hours after delivery. You can chat once you say yes.', 'يُدفع لك بعد التسليم بـ48~ساعة. يمكنك المراسلة بعد القبول.'),  # offerAcceptTravelerBody
    'offer_yes': ('Oui, je le prends', 'Yes, I’ll take it', 'نعم، سأنقله'),  # offerYes
    'offer_no': ('Non', 'No', 'لا'),  # offerNo
    'said_yes_v': ('Réservé.', 'Booked.', 'تم الحجز.'),  # offerAcceptedTitle
    'initial_t_v': ('{sender_initial}',) * 3, 'name_t_v': ('{sender}',) * 3,
    'id_ok_v': ('Expéditeur', 'Sender', 'المُرسل'),  # dealYourSender
    'ask_code_t': ('Demandez le code à~{sender}', 'Ask {sender} for the code', 'اطلب الرمز من {sender}'),  # codeAskFor
    'type_it_t': ('{sender} l’a sur son téléphone. <span class="whole">Saisissez-le ici.</span>', '{sender} has it on the phone. Type it here.', 'الرمز على هاتف {sender}. اكتبه هنا.'),  # pickupTravelerInstruction
    'code_label': ('Code de remise', 'Pickup code', 'رمز الاستلام'),  # pickupCodeLabel
    'confirm': ('Confirmer la récupération', 'Confirm collection', 'تأكيد الاستلام'),  # pickupConfirmAction
    'collected': ('Colis récupéré', 'Parcel collected', 'تم استلام الطرد'),  # pickupCollectedTitle
    'in_care': ('Ce colis est désormais sous votre garde.', 'This parcel is now in your care.', 'هذا الطرد الآن في عهدتك.'),  # pickupCollectedTravelerBody
    'back_trip': ('Retour à mon trajet', 'Back to my trip', 'العودة إلى رحلتي'),  # handoverBackToTripAction
    'boarded_t_v': ('{w_boarded_t_v}',) * 3,
    'is_in_v': ('Vous êtes à {to}', 'You’re in {to}', 'أنت في {to}'),  # wayYouArrived
    'next_t_v': ('Ensuite~: retrouvez {recipient}', 'Next: meet {recipient}', 'التالي: لقاء {recipient}'),  # wayYouNext
    'at_delivery_v': ('À demander à la livraison', 'Ask for it at delivery', 'اطلبه عند التسليم'),  # wayCodeAsk
    'arrived_v': ('Bravo', 'Well done', 'أحسنت'),  # arrivedWellDoneNoName
    'given_t_v': ('{recipient} a le colis.', '{recipient} has the parcel.', 'الطرد مع {recipient}.'),  # arrivedHasIt
    'yours_t': ('À vous le {day_out} à~{given}, après 48~h de protection, si aucun problème n’est signalé.', 'Yours on {day_out} at~{given}, after 48~hours of protection, if no problem is reported.', 'لك في {day_out} على الساعة~{given} بعد 48 ساعة من الحماية، إن لم يُبلَّغ عن مشكلة.'),  # deliveryPayoutAfterProtection
    'done_v': ('Retour à mon trajet', 'Back to my trip', 'العودة إلى رحلتي'),
    'older_name': ('{older_name}',) * 3,
    'older_paid': ('Versé le 6~janv.', 'Paid Jan~6', 'دُفع في 6 جانفي'),  # earningsPaidOn
    'how_paid': ('Comment on me paie', 'How I get paid', 'كيف أستلم أموالي'),  # earningsHowPaid
    'filter': ('Filtrer', 'Filter', 'تصفية'),  # browseFilter
    'to_carry': ('Colis à transporter', 'Parcels to carry', 'طرود للنقل'),  # browseRequestsTitle
    'all_routes': ('Tous les itinéraires', 'All routes', 'كل المسارات'),  # corridorAll
    'corridor_t': ('{land_from}{arrow}{land_to}',) * 3,
    'by1': ('d’ici au 20~janv.', 'by Jan~20', 'بحلول 20 جانفي'),  # browseByDay
    'by2': ('d’ici au 22~janv.', 'by Jan~22', 'بحلول 22 جانفي'),
    'by3': ('d’ici au 25~janv.', 'by Jan~25', 'بحلول 25 جانفي'),
    'by4': ('d’ici au 27~janv.', 'by Jan~27', 'بحلول 27 جانفي'),
}

# What home.js needs by itself.
WORDS = {
    'fr': dict(
        title=('Envoyez un\u00a0colis avec\u00a0un\u00a0voyageur', 'Gagnez de\u00a0l’argent sur\u00a0votre\u00a0trajet'),
        line=('Il fait déjà le trajet, entre 19\u00a0pays.', 'Emportez un colis, entre 19\u00a0pays.'),
        pay='Vous payez', earn='Ce colis vous rapporte', follow='Comment ça marche', pick='Choisir des colis',
        pause='Pause', play='Lire', next='Étape suivante', again='Revoir',
        steps=dict(price='Prix fixe', yes='Voyageur vérifié', held='Rendez-vous', code='Code secret', way='En route', given='Livré',
                   carry_v='Vos colis', yes_v='Votre accord', code_v='Code secret', way_v='En route', given_v='Livré', paid_v='Payé'),
        day='{n}\xa0janv.',
        flight=dict(takes_off='{name} décolle à {leaves}', airport_t='Aéroport {of_air}', entrance='Entrée principale', on_board='À bord', in_air='En vol', arrived_chip='Arrivé', boarded_t='{name} est dans l’avion', boarded_t_v='Vous êtes dans l’avion', nothing1='Rien à faire. Le vol part à {leaves}.', flying_t='En vol vers {to}'),  # the app's words for a flight, then for a drive
        road=dict(takes_off='{name} part à {leaves}', airport_t='{from}', entrance='Convenez du lieu exact par message', on_board='Récupéré', in_air='Sur la route', arrived_chip='Arrivé', boarded_t='{name} a votre colis', boarded_t_v='Vous avez le colis', nothing1='Rien à faire. Départ en voiture à {leaves}.', flying_t='En route vers {to}'),
        things=dict(glasses='Lunettes', phones='Casque audio', shirts='Deux T-shirts', burnous='Burnous', coffee='Cafetière', shoes='Chaussures', baby='Vêtements de bébé', books='Livres', diploma='Diplôme', djellaba='Djellaba', coat='Manteau', tea='Service à thé')),
    'en': dict(
        title=('Send a\u00a0parcel with\u00a0a\u00a0traveler', 'Earn money on\u00a0your\u00a0trip'),
        line=('Already going there, between 19\u00a0countries.', 'Carry a parcel, between 19 countries.'),
        pay='You pay', earn='This parcel earns you', follow='How it works', pick='Pick parcels',
        pause='Pause', play='Play', next='Next step', again='Play again',
        steps=dict(price='Fixed price', yes='Verified traveler', held='Meeting', code='Secret code', way='On the way', given='Delivered',
                   carry_v='Your parcels', yes_v='You accept', code_v='Secret code', way_v='On the way', given_v='Delivered', paid_v='Paid'),
        day='Jan\xa0{n}',
        flight=dict(takes_off='{name} flies at {leaves}', airport_t='{air} airport', entrance='Main entrance', on_board='On board', in_air='In the air', arrived_chip='Landed', boarded_t='{name} is on the plane', boarded_t_v='You’re on the plane', nothing1='Nothing to do. The flight leaves at {leaves}.', flying_t='Flying to {to}'),  # the app's words for a flight, then for a drive
        road=dict(takes_off='{name} leaves at {leaves}', airport_t='{from}', entrance='Agree the exact spot in chat', on_board='Picked up', in_air='On the road', arrived_chip='Arrived', boarded_t='{name} has your parcel', boarded_t_v='You have the parcel', nothing1='Nothing to do. The drive starts at {leaves}.', flying_t='On the road to {to}'),
        things=dict(glasses='Glasses', phones='Headphones', shirts='Two T-shirts', burnous='Burnous', coffee='Coffee maker', shoes='Shoes', baby='Baby clothes', books='Books', diploma='Diploma', djellaba='Djellaba', coat='Coat', tea='Tea set')),
    'ar': dict(
        title=('أرسل\u00a0طردك مع\u00a0مسافر', 'اكسب\u00a0المال من\u00a0رحلتك'),
        line=('يسافر أصلًا، بين 19\u00a0دولة.', 'خذ معك طردًا، بين 19\u00a0دولة.'),
        pay='تدفع', earn='تكسب من هذا الطرد', follow='كيف تعمل Wassla؟', pick='اختر الطرود',
        pause='إيقاف مؤقت', play='تشغيل', next='الخطوة التالية', again='شاهد مرة أخرى',
        steps=dict(price='سعر ثابت', yes='مسافر موثّق', held='اللقاء', code='رمز سري', way='في الطريق', given='تم التسليم',
                   carry_v='طرودك', yes_v='موافقتك', code_v='رمز سري', way_v='في الطريق', given_v='تم التسليم', paid_v='دُفع لك'),
        day='{n} جانفي',
        flight=dict(takes_off='رحلة {name} على الساعة {leaves}', airport_t='مطار {air}', entrance='المدخل الرئيسي', on_board='على متن الطائرة', in_air='في الجو', arrived_chip='هبطت', boarded_t='{name} في الطائرة', boarded_t_v='أنت في الطائرة', nothing1='لا شيء مطلوب. تقلع الرحلة على الساعة {leaves}.', flying_t='في الطائرة إلى {to}'),  # the app's words for a flight, then for a drive
        road=dict(takes_off='رحلة {name} على الساعة {leaves}', airport_t='{from}', entrance='اتفقا على المكان بالضبط عبر الرسائل', on_board='مع المسافر', in_air='على الطريق', arrived_chip='وصلت', boarded_t='طردك مع {name}', boarded_t_v='الطرد معك', nothing1='لا شيء مطلوب. تنطلق السيارة على الساعة {leaves}.', flying_t='في الطريق إلى {to}'),
        things=dict(glasses='نظارة', phones='سماعات', shirts='قميصان', burnous='برنوس', coffee='آلة قهوة', shoes='أحذية', baby='ملابس رضّع', books='كتب', diploma='شهادة', djellaba='جلابة', coat='معطف', tea='طقم شاي')),
}
