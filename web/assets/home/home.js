// Wassla's home page. A price that answers at once, and the app itself playing one delivery step by
// step along the trip's own line, over the app's Earth. A tap on a city's name turns the Earth to the
// countries; a tap on a country brings its cities near.
//
// Everything seen is worked out from the film's clock and what the visitor chose. build.py puts the
// data in and runs this same file in node for the words the page is served with; so do the tests.
// Nothing is sent, nothing is stored.
(function () {
  'use strict';

  var CITIES = {"algiers":{"land":"dz","lat":36.76816,"lon":3.04043,"h":1,"fr":"Alger","en":"Algiers","ar":"الجزائر العاصمة"},"oran":{"land":"dz","lat":35.6372,"lon":-0.6482,"h":1,"fr":"Oran","en":"Oran","ar":"وهران"},"constantine":{"land":"dz","lat":36.3539,"lon":6.50739,"h":1,"fr":"Constantine","en":"Constantine","ar":"قسنطينة"},"annaba":{"land":"dz","lat":36.91841,"lon":7.67524,"h":1,"fr":"Annaba","en":"Annaba","ar":"عنابة"},"paris":{"land":"fr","lat":48.8564,"lon":2.3525,"h":1,"fr":"Paris","en":"Paris","ar":"باريس"},"marseille":{"land":"fr","lat":43.2965,"lon":5.3698,"h":1,"fr":"Marseille","en":"Marseille","ar":"مرسيليا"},"lyon":{"land":"fr","lat":45.7676,"lon":4.835,"h":1,"fr":"Lyon","en":"Lyon","ar":"ليون"},"lille":{"land":"fr","lat":50.6304,"lon":3.071,"h":1,"fr":"Lille","en":"Lille","ar":"ليل"},"madrid":{"land":"es","lat":40.46528,"lon":-3.69646,"h":1,"fr":"Madrid","en":"Madrid","ar":"مدريد"},"barcelona":{"land":"es","lat":41.40041,"lon":2.15294,"h":1,"fr":"Barcelone","en":"Barcelona","ar":"برشلونة"},"valencia":{"land":"es","lat":39.41596,"lon":-0.34113,"h":1,"fr":"Valence","en":"Valencia","ar":"فالنسيا","long":{"fr":"Valence, Espagne"}},"seville":{"land":"es","lat":37.39281,"lon":-5.95588,"h":1,"fr":"Séville","en":"Seville","ar":"إشبيلية"},"berlin":{"land":"de","lat":52.51767,"lon":13.40554,"h":1,"fr":"Berlin","en":"Berlin","ar":"برلين"},"frankfurt":{"land":"de","lat":50.11088,"lon":8.68243,"h":1,"fr":"Francfort","en":"Frankfurt","ar":"فرانكفورت"},"munich":{"land":"de","lat":48.13768,"lon":11.576,"h":1,"fr":"Munich","en":"Munich","ar":"ميونخ"},"hamburg":{"land":"de","lat":53.55068,"lon":9.99697,"h":1,"fr":"Hambourg","en":"Hamburg","ar":"هامبورغ"},"london":{"land":"gb","lat":51.50853,"lon":-0.12574,"h":0,"fr":"Londres","en":"London","ar":"لندن"},"manchester":{"land":"gb","lat":53.48095,"lon":-2.23743,"h":0,"fr":"Manchester","en":"Manchester","ar":"مانشستر"},"birmingham":{"land":"gb","lat":52.48142,"lon":-1.89983,"h":0,"fr":"Birmingham","en":"Birmingham","ar":"برمنغهام"},"glasgow":{"land":"gb","lat":55.86515,"lon":-4.25763,"h":0,"fr":"Glasgow","en":"Glasgow","ar":"غلاسكو"},"lisbon":{"land":"pt","lat":38.72509,"lon":-9.1498,"h":0,"fr":"Lisbonne","en":"Lisbon","ar":"لشبونة"},"porto":{"land":"pt","lat":41.1485,"lon":-8.61097,"h":0,"fr":"Porto","en":"Porto","ar":"بورتو"},"faro":{"land":"pt","lat":37.01869,"lon":-7.92716,"h":0,"fr":"Faro","en":"Faro","ar":"فارو"},"istanbul":{"land":"tr","lat":41.01384,"lon":28.94966,"h":3,"fr":"Istanbul","en":"Istanbul","ar":"إسطنبول"},"ankara":{"land":"tr","lat":39.91987,"lon":32.85427,"h":3,"fr":"Ankara","en":"Ankara","ar":"أنقرة"},"izmir":{"land":"tr","lat":38.41273,"lon":27.13838,"h":3,"fr":"Izmir","en":"Izmir","ar":"إزمير"},"antalya":{"land":"tr","lat":36.90812,"lon":30.69556,"h":3,"fr":"Antalya","en":"Antalya","ar":"أنطاليا"},"dubai":{"land":"ae","lat":25.07725,"lon":55.30927,"h":4,"fr":"Dubaï","en":"Dubai","ar":"دبي"},"abudhabi":{"land":"ae","lat":24.45118,"lon":54.39696,"h":4,"fr":"Abou Dabi","en":"Abu Dhabi","ar":"أبو ظبي"},"sharjah":{"land":"ae","lat":25.3342,"lon":55.41221,"h":4,"fr":"Charjah","en":"Sharjah","ar":"الشارقة"},"beijing":{"land":"cn","lat":39.9075,"lon":116.39723,"h":8,"fr":"Pékin","en":"Beijing","ar":"بكين"},"shanghai":{"land":"cn","lat":31.22222,"lon":121.45806,"h":8,"fr":"Shanghai","en":"Shanghai","ar":"شنغهاي"},"guangzhou":{"land":"cn","lat":23.11667,"lon":113.25,"h":8,"fr":"Canton","en":"Guangzhou","ar":"غوانغتشو"},"shenzhen":{"land":"cn","lat":22.54554,"lon":114.0683,"h":8,"fr":"Shenzhen","en":"Shenzhen","ar":"شنتشن"},"doha":{"land":"qa","lat":25.28545,"lon":51.53096,"h":3,"fr":"Doha","en":"Doha","ar":"الدوحة"},"alwakrah":{"land":"qa","lat":25.17151,"lon":51.60337,"h":3,"fr":"Al Wakrah","en":"Al Wakrah","ar":"الوكرة","air":"doha"},"alkhor":{"land":"qa","lat":25.68389,"lon":51.50583,"h":3,"fr":"Al Khor","en":"Al Khor","ar":"الخور","air":"doha"},"riyadh":{"land":"sa","lat":24.68773,"lon":46.72185,"h":3,"fr":"Riyad","en":"Riyadh","ar":"الرياض"},"jeddah":{"land":"sa","lat":21.49012,"lon":39.18624,"h":3,"fr":"Djeddah","en":"Jeddah","ar":"جدة"},"dammam":{"land":"sa","lat":26.43442,"lon":50.10326,"h":3,"fr":"Dammam","en":"Dammam","ar":"الدمام"},"medina":{"land":"sa","lat":24.46861,"lon":39.61417,"h":3,"fr":"Médine","en":"Medina","ar":"المدينة المنورة"},"montreal":{"land":"ca","lat":45.50884,"lon":-73.58781,"h":-5,"fr":"Montréal","en":"Montreal","ar":"مونتريال"},"toronto":{"land":"ca","lat":43.70643,"lon":-79.39864,"h":-5,"fr":"Toronto","en":"Toronto","ar":"تورنتو"},"vancouver":{"land":"ca","lat":49.24966,"lon":-123.11934,"h":-7,"fr":"Vancouver","en":"Vancouver","ar":"فانكوفر"},"ottawa":{"land":"ca","lat":45.41117,"lon":-75.69812,"h":-5,"fr":"Ottawa","en":"Ottawa","ar":"أوتاوا"},"newyork":{"land":"us","lat":40.71427,"lon":-74.00597,"h":-5,"fr":"New York","en":"New York","ar":"نيويورك"},"losangeles":{"land":"us","lat":34.05223,"lon":-118.24368,"h":-8,"fr":"Los Angeles","en":"Los Angeles","ar":"لوس أنجلوس"},"chicago":{"land":"us","lat":41.85003,"lon":-87.65005,"h":-6,"fr":"Chicago","en":"Chicago","ar":"شيكاغو"},"miami":{"land":"us","lat":25.77427,"lon":-80.19366,"h":-5,"fr":"Miami","en":"Miami","ar":"ميامي"},"casablanca":{"land":"ma","lat":33.58831,"lon":-7.61138,"h":0,"fr":"Casablanca","en":"Casablanca","ar":"الدار البيضاء"},"rabat":{"land":"ma","lat":34.01325,"lon":-6.83255,"h":0,"fr":"Rabat","en":"Rabat","ar":"الرباط"},"marrakesh":{"land":"ma","lat":31.63416,"lon":-7.99994,"h":0,"fr":"Marrakech","en":"Marrakesh","ar":"مراكش"},"tangier":{"land":"ma","lat":35.76727,"lon":-5.79975,"h":0,"fr":"Tanger","en":"Tangier","ar":"طنجة"},"tunis":{"land":"tn","lat":36.81897,"lon":10.16579,"h":1,"fr":"Tunis","en":"Tunis","ar":"تونس"},"sfax":{"land":"tn","lat":34.74056,"lon":10.76028,"h":1,"fr":"Sfax","en":"Sfax","ar":"صفاقس"},"sousse":{"land":"tn","lat":35.82539,"lon":10.63699,"h":1,"fr":"Sousse","en":"Sousse","ar":"سوسة","air":{"fr":"Monastir","en":"Monastir","ar":"المنستير"}},"brussels":{"land":"be","lat":50.85045,"lon":4.34878,"h":1,"fr":"Bruxelles","en":"Brussels","ar":"بروكسل"},"antwerp":{"land":"be","lat":51.22047,"lon":4.40026,"h":1,"fr":"Anvers","en":"Antwerp","ar":"أنتويرب","air":"brussels"},"liege":{"land":"be","lat":50.63373,"lon":5.56749,"h":1,"fr":"Liège","en":"Liège","ar":"لييج","air":"brussels"},"amsterdam":{"land":"nl","lat":52.37403,"lon":4.88969,"h":1,"fr":"Amsterdam","en":"Amsterdam","ar":"أمستردام"},"rotterdam":{"land":"nl","lat":51.9225,"lon":4.47917,"h":1,"fr":"Rotterdam","en":"Rotterdam","ar":"روتردام"},"hague":{"land":"nl","lat":52.07667,"lon":4.29861,"h":1,"fr":"La Haye","en":"The Hague","ar":"لاهاي","air":"rotterdam"},"rome":{"land":"it","lat":41.89193,"lon":12.51133,"h":1,"fr":"Rome","en":"Rome","ar":"روما"},"milan":{"land":"it","lat":45.46427,"lon":9.18951,"h":1,"fr":"Milan","en":"Milan","ar":"ميلانو"},"naples":{"land":"it","lat":40.85216,"lon":14.26811,"h":1,"fr":"Naples","en":"Naples","ar":"نابولي"},"turin":{"land":"it","lat":45.07049,"lon":7.68682,"h":1,"fr":"Turin","en":"Turin","ar":"تورينو"},"geneva":{"land":"ch","lat":46.20222,"lon":6.14569,"h":1,"fr":"Genève","en":"Geneva","ar":"جنيف"},"zurich":{"land":"ch","lat":47.36667,"lon":8.55,"h":1,"fr":"Zurich","en":"Zurich","ar":"زيورخ"},"basel":{"land":"ch","lat":47.55839,"lon":7.57327,"h":1,"fr":"Bâle","en":"Basel","ar":"بازل"},"lausanne":{"land":"ch","lat":46.516,"lon":6.63282,"h":1,"fr":"Lausanne","en":"Lausanne","ar":"لوزان","air":"geneva"}};
  var LANDS = {"us":{"fr":"États-Unis","en":"United States","ar":"الولايات المتحدة","lat":39.5,"lon":-98.0,"people":[["Renée","رينيه",1],["Wesley","ويسلي"],["Leah","ليا",1],["Marcus","ماركوس"]]},"ca":{"fr":"Canada","en":"Canada","ar":"كندا","lat":53.0,"lon":-99.0,"people":[["Maude","مود",1],["Étienne","إتيان"],["Joanie","جواني",1],["Graeme","غرايم"]]},"pt":{"fr":"Portugal","en":"Portugal","ar":"البرتغال","lat":39.7,"lon":-8.2,"people":[["Inês","إينيس",1],["Duarte","دوارتي"],["Lurdes","لورديس",1],["Nuno","نونو"],["Marta","مارتا",1],["Rui","روي"]]},"ma":{"fr":"Maroc","en":"Morocco","ar":"المغرب","lat":32.2,"lon":-6.2,"people":[["Hafsa","حفصة",1],["Younes","يونس"],["Ghizlane","غزلان",1],["Reda","رضا"],["Ikram","إكرام",1],["Othmane","عثمان"]]},"es":{"fr":"Espagne","en":"Spain","ar":"إسبانيا","lat":40.0,"lon":-3.7,"people":[["Nuria","نوريا",1],["Gonzalo","غونزالو"],["Rocío","روسيو",1],["Íñigo","إنييغو"]]},"gb":{"fr":"Royaume-Uni","en":"United Kingdom","ar":"المملكة المتحدة","lat":53.3,"lon":-1.7,"people":[["Imogen","إيموجين",1],["Callum","كالوم"],["Bethan","بيثان",1],["Gareth","غاريث"]]},"fr":{"fr":"France","en":"France","ar":"فرنسا","lat":46.9,"lon":2.3,"people":[["Margaux","مارغو",1],["Bastien","باستيان"],["Solène","سولين",1],["Gaël","غايل"]]},"dz":{"fr":"Algérie","en":"Algeria","ar":"الجزائر","lat":32.6,"lon":2.8,"people":[["Meriem","مريم",1],["Rafik","رفيق"],["Lynda","ليندة",1],["Hocine","حسين"],["Kahina","كهينة",1],["Fouad","فؤاد"],["Zineb","زينب",1],["Lotfi","لطفي"]]},"be":{"fr":"Belgique","en":"Belgium","ar":"بلجيكا","lat":50.7,"lon":4.6,"people":[["Lore","لوري",1],["Thibault","تيبو"],["Maëlle","مايل",1],["Wout","ووت"]]},"nl":{"fr":"Pays-Bas","en":"Netherlands","ar":"هولندا","lat":52.4,"lon":5.6,"people":[["Femke","فمكه",1],["Joris","يوريس"],["Marloes","مارلوس",1],["Sander","ساندر"]]},"ch":{"fr":"Suisse","en":"Switzerland","ar":"سويسرا","lat":46.8,"lon":8.2,"people":[["Noémie","نويمي",1],["Reto","ريتو"],["Aline","ألين",1],["Urs","أورس"]]},"de":{"fr":"Allemagne","en":"Germany","ar":"ألمانيا","lat":51.2,"lon":10.3,"people":[["Wiebke","فيبكه",1],["Jannik","يانيك"],["Anke","أنكه",1],["Moritz","موريتس"]]},"tn":{"fr":"Tunisie","en":"Tunisia","ar":"تونس","lat":34.6,"lon":9.5,"people":[["Emna","آمنة",1],["Skander","إسكندر"],["Rim","ريم",1],["Nizar","نزار"],["Olfa","ألفة",1],["Wajdi","وجدي"]]},"it":{"fr":"Italie","en":"Italy","ar":"إيطاليا","lat":42.9,"lon":12.6,"people":[["Chiara","كيارا",1],["Davide","دافيدي"],["Ilaria","إيلاريا",1],["Matteo","ماتيو"]]},"tr":{"fr":"Turquie","en":"Türkiye","ar":"تركيا","lat":39.1,"lon":34.4,"people":[["Elif","أليف",1],["Kerem","كرم"],["Nurcan","نورجان",1],["Ozan","أوزان"],["Gizem","غيزم",1],["Tolga","تولغا"]]},"sa":{"fr":"Arabie saoudite","en":"Saudi Arabia","ar":"السعودية","lat":24.2,"lon":44.6,"people":[["Abeer","عبير",1],["Turki","تركي"],["Nouf","نوف",1],["Fahad","فهد"]]},"qa":{"fr":"Qatar","en":"Qatar","ar":"قطر","lat":25.3,"lon":51.2,"people":[["Hessa","حصة",1],["Jassim","جاسم"],["Dana","دانة",1],["Nasser","ناصر"]]},"ae":{"fr":"Émirats arabes unis","en":"United Arab Emirates","ar":"الإمارات","lat":24.0,"lon":54.0,"people":[["Shamma","شمّا",1],["Saif","سيف"],["Mahra","مهرة",1],["Hamdan","حمدان"]]},"cn":{"fr":"Chine","en":"China","ar":"الصين","lat":34.0,"lon":106.0,"people":[["Yuting","يوتينغ",1],["Haoran","هاوران"],["Jiayi","جيايي",1],["Zhiwei","تشيوي"],["Lan","لان",1],["Peng","بنغ"]]}}; // the app's countries, west to east, with where each name stands on the Earth
  var TRIPS = [{"from":"istanbul","to":"algiers","kg":1.5,"what":"shirts"},{"from":"casablanca","to":"brussels","kg":1.7,"what":"djellaba"},{"from":"dubai","to":"london","kg":0.9,"what":"phones"},{"from":"montreal","to":"algiers","kg":2.3,"what":"baby"},{"from":"lisbon","to":"geneva","kg":3.2,"what":"books"},{"from":"newyork","to":"rome","kg":1.4,"what":"shoes"},{"from":"tunis","to":"frankfurt","kg":0.4,"what":"diploma"},{"from":"shanghai","to":"paris","kg":2.1,"what":"tea"}];
  var WORDS = {"fr":{"title":["Envoyez un colis avec un voyageur","Gagnez de l’argent sur votre trajet"],"line":["Il fait déjà le trajet, entre 19 pays.","Emportez un colis, entre 19 pays."],"pay":"Vous payez","earn":"Ce colis vous rapporte","follow":"Comment ça marche","pick":"Choisir des colis","pause":"Pause","play":"Lire","next":"Étape suivante","again":"Revoir","steps":{"price":"Prix fixe","yes":"Voyageur vérifié","held":"Rendez-vous","code":"Code secret","way":"En route","given":"Livré","carry_v":"Vos colis","yes_v":"Votre accord","code_v":"Code secret","way_v":"En route","given_v":"Livré","paid_v":"Payé"},"day":"{n} janv.","flight":{"takes_off":"{name} décolle à {leaves}","airport_t":"Aéroport {of_air}","entrance":"Entrée principale","on_board":"À bord","in_air":"En vol","arrived_chip":"Arrivé","boarded_t":"{name} est dans l’avion","boarded_t_v":"Vous êtes dans l’avion","nothing1":"Rien à faire. Le vol part à {leaves}.","flying_t":"En vol vers {to}"},"road":{"takes_off":"{name} part à {leaves}","airport_t":"{from}","entrance":"Convenez du lieu exact par message","on_board":"Récupéré","in_air":"Sur la route","arrived_chip":"Arrivé","boarded_t":"{name} a votre colis","boarded_t_v":"Vous avez le colis","nothing1":"Rien à faire. Départ en voiture à {leaves}.","flying_t":"En route vers {to}"},"things":{"glasses":"Lunettes","phones":"Casque audio","shirts":"Deux T-shirts","burnous":"Burnous","coffee":"Cafetière","shoes":"Chaussures","baby":"Vêtements de bébé","books":"Livres","diploma":"Diplôme","djellaba":"Djellaba","coat":"Manteau","tea":"Service à thé"}},"en":{"title":["Send a parcel with a traveler","Earn money on your trip"],"line":["Already going there, between 19 countries.","Carry a parcel, between 19 countries."],"pay":"You pay","earn":"This parcel earns you","follow":"How it works","pick":"Pick parcels","pause":"Pause","play":"Play","next":"Next step","again":"Play again","steps":{"price":"Fixed price","yes":"Verified traveler","held":"Meeting","code":"Secret code","way":"On the way","given":"Delivered","carry_v":"Your parcels","yes_v":"You accept","code_v":"Secret code","way_v":"On the way","given_v":"Delivered","paid_v":"Paid"},"day":"Jan {n}","flight":{"takes_off":"{name} flies at {leaves}","airport_t":"{air} airport","entrance":"Main entrance","on_board":"On board","in_air":"In the air","arrived_chip":"Landed","boarded_t":"{name} is on the plane","boarded_t_v":"You’re on the plane","nothing1":"Nothing to do. The flight leaves at {leaves}.","flying_t":"Flying to {to}"},"road":{"takes_off":"{name} leaves at {leaves}","airport_t":"{from}","entrance":"Agree the exact spot in chat","on_board":"Picked up","in_air":"On the road","arrived_chip":"Arrived","boarded_t":"{name} has your parcel","boarded_t_v":"You have the parcel","nothing1":"Nothing to do. The drive starts at {leaves}.","flying_t":"On the road to {to}"},"things":{"glasses":"Glasses","phones":"Headphones","shirts":"Two T-shirts","burnous":"Burnous","coffee":"Coffee maker","shoes":"Shoes","baby":"Baby clothes","books":"Books","diploma":"Diploma","djellaba":"Djellaba","coat":"Coat","tea":"Tea set"}},"ar":{"title":["أرسل طردك مع مسافر","اكسب المال من رحلتك"],"line":["يسافر أصلًا، بين 19 دولة.","خذ معك طردًا، بين 19 دولة."],"pay":"تدفع","earn":"تكسب من هذا الطرد","follow":"كيف تعمل Wassla؟","pick":"اختر الطرود","pause":"إيقاف مؤقت","play":"تشغيل","next":"الخطوة التالية","again":"شاهد مرة أخرى","steps":{"price":"سعر ثابت","yes":"مسافر موثّق","held":"اللقاء","code":"رمز سري","way":"في الطريق","given":"تم التسليم","carry_v":"طرودك","yes_v":"موافقتك","code_v":"رمز سري","way_v":"في الطريق","given_v":"تم التسليم","paid_v":"دُفع لك"},"day":"{n} جانفي","flight":{"takes_off":"رحلة {name} على الساعة {leaves}","airport_t":"مطار {air}","entrance":"المدخل الرئيسي","on_board":"على متن الطائرة","in_air":"في الجو","arrived_chip":"هبطت","boarded_t":"{name} في الطائرة","boarded_t_v":"أنت في الطائرة","nothing1":"لا شيء مطلوب. تقلع الرحلة على الساعة {leaves}.","flying_t":"في الطائرة إلى {to}"},"road":{"takes_off":"رحلة {name} على الساعة {leaves}","airport_t":"{from}","entrance":"اتفقا على المكان بالضبط عبر الرسائل","on_board":"مع المسافر","in_air":"على الطريق","arrived_chip":"وصلت","boarded_t":"طردك مع {name}","boarded_t_v":"الطرد معك","nothing1":"لا شيء مطلوب. تنطلق السيارة على الساعة {leaves}.","flying_t":"في الطريق إلى {to}"},"things":{"glasses":"نظارة","phones":"سماعات","shirts":"قميصان","burnous":"برنوس","coffee":"آلة قهوة","shoes":"أحذية","baby":"ملابس رضّع","books":"كتب","diploma":"شهادة","djellaba":"جلابة","coat":"معطف","tea":"طقم شاي"}}};
  var ICONS = {"glasses":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 3l8 4v9.8L12 21l-8-4.2V7z\"/><path d=\"M4.2 7.2l7.8 4 7.8-4M12 11.4v9.4\"/></g><g fill=\"#FFCD28\"><path d=\"M13.4 13q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","phones":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M4 12.5a8 8.5 0 0 1 16 0\"/><rect x=\"3\" y=\"12.6\" width=\"4.4\" height=\"7.4\" rx=\"1.8\"/><rect x=\"16.6\" y=\"12.6\" width=\"4.4\" height=\"7.4\" rx=\"1.8\"/></g><g fill=\"#FFCD28\"><path d=\"M9.2 14.6q.36 4.14 5.4 4.68-2.7-2.16-5.4-4.68\"/></g></svg>","shirts":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M8.6 4 4 6.2 2.8 11l3.6.6v8.8h11.2v-8.8l3.6-.6L20 6.2 15.4 4\"/><path d=\"M8.6 4q3.4 4.4 6.8 0\"/></g><g fill=\"#FFCD28\"><path d=\"M11 14.4q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","burnous":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M8.6 4 4 6.2 2.8 11l3.6.6v8.8h11.2v-8.8l3.6-.6L20 6.2 15.4 4\"/><path d=\"M8.6 4q3.4 4.4 6.8 0\"/></g><g fill=\"#FFCD28\"><path d=\"M11 14.4q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","coffee":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 3l8 4v9.8L12 21l-8-4.2V7z\"/><path d=\"M4.2 7.2l7.8 4 7.8-4M12 11.4v9.4\"/></g><g fill=\"#FFCD28\"><path d=\"M13.4 13q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","shoes":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 3l8 4v9.8L12 21l-8-4.2V7z\"/><path d=\"M4.2 7.2l7.8 4 7.8-4M12 11.4v9.4\"/></g><g fill=\"#FFCD28\"><path d=\"M13.4 13q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","baby":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M8.6 4 4 6.2 2.8 11l3.6.6v8.8h11.2v-8.8l3.6-.6L20 6.2 15.4 4\"/><path d=\"M8.6 4q3.4 4.4 6.8 0\"/></g><g fill=\"#FFCD28\"><path d=\"M11 14.4q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","books":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 3l8 4v9.8L12 21l-8-4.2V7z\"/><path d=\"M4.2 7.2l7.8 4 7.8-4M12 11.4v9.4\"/></g><g fill=\"#FFCD28\"><path d=\"M13.4 13q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","diploma":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"currentColor\"><path d=\"M8 16h8v2H8zm0-4h8v2H8zm6-10H6c-1.1 0-2 .9-2 2v16c0 1.1.9 2 2 2h12c1.1 0 2-.9 2-2V8zm4 18H6V4h7v5h5z\"/></g></svg>","djellaba":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M8.6 4 4 6.2 2.8 11l3.6.6v8.8h11.2v-8.8l3.6-.6L20 6.2 15.4 4\"/><path d=\"M8.6 4q3.4 4.4 6.8 0\"/></g><g fill=\"#FFCD28\"><path d=\"M11 14.4q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","coat":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M8.6 4 4 6.2 2.8 11l3.6.6v8.8h11.2v-8.8l3.6-.6L20 6.2 15.4 4\"/><path d=\"M8.6 4q3.4 4.4 6.8 0\"/></g><g fill=\"#FFCD28\"><path d=\"M11 14.4q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","tea":"<svg class=\"ic i28\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 3l8 4v9.8L12 21l-8-4.2V7z\"/><path d=\"M4.2 7.2l7.8 4 7.8-4M12 11.4v9.4\"/></g><g fill=\"#FFCD28\"><path d=\"M13.4 13q.38 4.37 5.7 4.94-2.85-2.28-5.7-4.94\"/></g></svg>","held":"<svg class=\"ic i17\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"#0B5D4B\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 2.9l7.6 2.8v5.7c0 4.8-3.2 8.2-7.6 9.8-4.4-1.6-7.6-5-7.6-9.8V5.7z\"/><path d=\"M8.4 11.6l2.6 2.6 4.6-5\"/></g></svg>","done":"<svg class=\"ic i17\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"#0B5D4B\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M6 12.5l4 4L18.5 8\"/></g></svg>","flag_dz":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#fff\" d=\"M0 0h20v14h-20z\"/><path fill=\"#0B6B3A\" d=\"M0 0h10v14h-10z\"/><path fill=\"#D21034\" d=\"M12.1 9.9a3.5 3.5 0 1 1 0-5.8 2.9 2.9 0 1 0 0 5.8zM9.5 7L10.74 6.6L10.74 5.29L11.51 6.35L12.76 5.94L11.99 7L12.76 8.06L11.51 7.65L10.74 8.71L10.74 7.4z\"/></svg>","flag_fr":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#21468B\" d=\"M0 0h6.67v14h-6.67z\"/><path fill=\"#fff\" d=\"M6.67 0h6.67v14h-6.67z\"/><path fill=\"#E1222F\" d=\"M13.33 0h6.67v14h-6.67z\"/></svg>","flag_es":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#AA151B\" d=\"M0 0h20v14h-20z\"/><path fill=\"#F1BF00\" d=\"M0 3.5h20v7h-20z\"/></svg>","flag_de":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#000\" d=\"M0 0h20v4.67h-20z\"/><path fill=\"#D00\" d=\"M0 4.67h20v4.67h-20z\"/><path fill=\"#FFCE00\" d=\"M0 9.33h20v4.67h-20z\"/></svg>","flag_gb":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#012169\" d=\"M0 0h20v14h-20z\"/><path fill=\"#fff\" d=\"M20 10.43L20 13.57L0 3.57L0 .43zM20 .43L20 3.57L0 13.57L0 10.43z\"/><path fill=\"#C8102E\" d=\"M10 7L7.91 7L0 3.04L0 2zM10 7L10 8.04L0 13.04L0 12zM20 .96L20 2L10 7L10 5.96zM20 10.96L20 12L10 7L12.09 7z\"/><path fill=\"#fff\" d=\"M7.67 0h4.67v14h-4.67z\"/><path fill=\"#fff\" d=\"M0 4.67h20v4.67h-20z\"/><path fill=\"#C8102E\" d=\"M8.6 0h2.8v14h-2.8z\"/><path fill=\"#C8102E\" d=\"M0 5.6h20v2.8h-20z\"/></svg>","flag_tr":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#E30A17\" d=\"M0 0h20v14h-20z\"/><circle cx=\"7\" cy=\"7\" r=\"3.5\" fill=\"#fff\"/><circle cx=\"7.88\" cy=\"7\" r=\"2.8\" fill=\"#E30A17\"/><path fill=\"#fff\" d=\"M9.74 7L10.95 6.61L10.95 5.34L11.7 6.36L12.91 5.97L12.16 7L12.91 8.03L11.7 7.64L10.95 8.66L10.95 7.39z\"/></svg>","flag_ae":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#00732F\" d=\"M0 0h20v4.67h-20z\"/><path fill=\"#fff\" d=\"M0 4.67h20v4.67h-20z\"/><path fill=\"#000\" d=\"M0 9.33h20v4.67h-20z\"/><path fill=\"#F00\" d=\"M0 0h5v14h-5z\"/></svg>","flag_cn":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#EE1C25\" d=\"M0 0h20v14h-20z\"/><path fill=\"#FF0\" d=\"M3.5 1.4L3.97 2.85L5.5 2.85L4.26 3.75L4.73 5.2L3.5 4.3L2.27 5.2L2.74 3.75L1.5 2.85L3.03 2.85zM6.4 1.76L6.73 1.38L6.47 .94L6.94 1.14L7.27 .76L7.23 1.26L7.7 1.46L7.2 1.58L7.16 2.08L6.9 1.65zM7.71 2.9L8.16 2.68L8.09 2.17L8.45 2.54L8.9 2.31L8.66 2.76L9.02 3.13L8.52 3.04L8.28 3.49L8.21 2.99zM7.73 4.71L8.24 4.69L8.37 4.2L8.55 4.68L9.06 4.66L8.66 4.97L8.83 5.45L8.41 5.17L8.01 5.48L8.15 4.99zM6.45 5.86L6.93 6.04L7.25 5.65L7.22 6.15L7.7 6.33L7.21 6.47L7.19 6.98L6.91 6.55L6.42 6.68L6.73 6.29z\"/></svg>","flag_qa":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#8A1538\" d=\"M0 0h20v14h-20z\"/><path fill=\"#fff\" d=\"M0 0L5.6 0L7.7 .78L5.6 1.56L7.7 2.33L5.6 3.11L7.7 3.89L5.6 4.67L7.7 5.44L5.6 6.22L7.7 7L5.6 7.78L7.7 8.56L5.6 9.33L7.7 10.11L5.6 10.89L7.7 11.67L5.6 12.44L7.7 13.22L5.6 14L0 14z\"/></svg>","flag_ca":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#fff\" d=\"M0 0h20v14h-20z\"/><path fill=\"#D52B1E\" d=\"M0 0h3.8v14h-3.8z\"/><path fill=\"#D52B1E\" d=\"M16.2 0h3.8v14h-3.8z\"/><path fill=\"#D52B1E\" transform=\"translate(10 7) scale(0.00292)\" d=\"m-90 2030 45-863a95 95 0 0 0-111-98l-859 151 116-320a65 65 0 0 0-20-73l-941-762 212-99a65 65 0 0 0 34-79l-186-572 542 115a65 65 0 0 0 73-38l105-247 423 454a65 65 0 0 0 111-57l-204-1052 327 189a65 65 0 0 0 91-27l332-652 332 652a65 65 0 0 0 91 27l327-189-204 1052a65 65 0 0 0 111 57l423-454 105 247a65 65 0 0 0 73 38l542-115-186 572a65 65 0 0 0 34 79l212 99-941 762a65 65 0 0 0-20 73l116 320-859-151a95 95 0 0 0-111 98l45 863z\"/></svg>","flag_us":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#fff\" d=\"M0 0h20v14h-20z\"/><path fill=\"#B31942\" d=\"M0 0h20v1.08H0zM0 2.15h20v1.08H0zM0 4.31h20v1.08H0zM0 6.46h20v1.08H0zM0 8.62h20v1.08H0zM0 10.77h20v1.08H0zM0 12.92h20v1.08H0z\"/><path fill=\"#0A3161\" d=\"M0 0h10.64v7.54h-10.64z\"/><path fill=\"#fff\" d=\"M.89 .32L.98 .62L1.3 .62L1.04 .8L1.14 1.1L.89 .92L.63 1.1L.73 .8L.48 .62L.79 .62zM2.66 .32L2.76 .62L3.07 .62L2.82 .8L2.91 1.1L2.66 .92L2.41 1.1L2.5 .8L2.25 .62L2.56 .62zM4.43 .32L4.53 .62L4.84 .62L4.59 .8L4.69 1.1L4.43 .92L4.18 1.1L4.28 .8L4.02 .62L4.34 .62zM6.21 .32L6.3 .62L6.62 .62L6.36 .8L6.46 1.1L6.21 .92L5.95 1.1L6.05 .8L5.8 .62L6.11 .62zM7.98 .32L8.08 .62L8.39 .62L8.14 .8L8.23 1.1L7.98 .92L7.73 1.1L7.82 .8L7.57 .62L7.88 .62zM9.75 .32L9.85 .62L10.16 .62L9.91 .8L10.01 1.1L9.75 .92L9.5 1.1L9.6 .8L9.34 .62L9.66 .62zM1.77 1.08L1.87 1.37L2.18 1.37L1.93 1.56L2.03 1.86L1.77 1.67L1.52 1.86L1.62 1.56L1.36 1.37L1.68 1.37zM3.55 1.08L3.64 1.37L3.96 1.37L3.7 1.56L3.8 1.86L3.55 1.67L3.29 1.86L3.39 1.56L3.14 1.37L3.45 1.37zM5.32 1.08L5.42 1.37L5.73 1.37L5.48 1.56L5.57 1.86L5.32 1.67L5.07 1.86L5.16 1.56L4.91 1.37L5.22 1.37zM7.09 1.08L7.19 1.37L7.5 1.37L7.25 1.56L7.35 1.86L7.09 1.67L6.84 1.86L6.94 1.56L6.68 1.37L7 1.37zM8.87 1.08L8.96 1.37L9.28 1.37L9.02 1.56L9.12 1.86L8.87 1.67L8.61 1.86L8.71 1.56L8.46 1.37L8.77 1.37zM.89 1.83L.98 2.13L1.3 2.13L1.04 2.31L1.14 2.61L.89 2.43L.63 2.61L.73 2.31L.48 2.13L.79 2.13zM2.66 1.83L2.76 2.13L3.07 2.13L2.82 2.31L2.91 2.61L2.66 2.43L2.41 2.61L2.5 2.31L2.25 2.13L2.56 2.13zM4.43 1.83L4.53 2.13L4.84 2.13L4.59 2.31L4.69 2.61L4.43 2.43L4.18 2.61L4.28 2.31L4.02 2.13L4.34 2.13zM6.21 1.83L6.3 2.13L6.62 2.13L6.36 2.31L6.46 2.61L6.21 2.43L5.95 2.61L6.05 2.31L5.8 2.13L6.11 2.13zM7.98 1.83L8.08 2.13L8.39 2.13L8.14 2.31L8.23 2.61L7.98 2.43L7.73 2.61L7.82 2.31L7.57 2.13L7.88 2.13zM9.75 1.83L9.85 2.13L10.16 2.13L9.91 2.31L10.01 2.61L9.75 2.43L9.5 2.61L9.6 2.31L9.34 2.13L9.66 2.13zM1.77 2.58L1.87 2.88L2.18 2.88L1.93 3.07L2.03 3.36L1.77 3.18L1.52 3.36L1.62 3.07L1.36 2.88L1.68 2.88zM3.55 2.58L3.64 2.88L3.96 2.88L3.7 3.07L3.8 3.36L3.55 3.18L3.29 3.36L3.39 3.07L3.14 2.88L3.45 2.88zM5.32 2.58L5.42 2.88L5.73 2.88L5.48 3.07L5.57 3.36L5.32 3.18L5.07 3.36L5.16 3.07L4.91 2.88L5.22 2.88zM7.09 2.58L7.19 2.88L7.5 2.88L7.25 3.07L7.35 3.36L7.09 3.18L6.84 3.36L6.94 3.07L6.68 2.88L7 2.88zM8.87 2.58L8.96 2.88L9.28 2.88L9.02 3.07L9.12 3.36L8.87 3.18L8.61 3.36L8.71 3.07L8.46 2.88L8.77 2.88zM.89 3.34L.98 3.64L1.3 3.64L1.04 3.82L1.14 4.12L.89 3.93L.63 4.12L.73 3.82L.48 3.64L.79 3.64zM2.66 3.34L2.76 3.64L3.07 3.64L2.82 3.82L2.91 4.12L2.66 3.93L2.41 4.12L2.5 3.82L2.25 3.64L2.56 3.64zM4.43 3.34L4.53 3.64L4.84 3.64L4.59 3.82L4.69 4.12L4.43 3.93L4.18 4.12L4.28 3.82L4.02 3.64L4.34 3.64zM6.21 3.34L6.3 3.64L6.62 3.64L6.36 3.82L6.46 4.12L6.21 3.93L5.95 4.12L6.05 3.82L5.8 3.64L6.11 3.64zM7.98 3.34L8.08 3.64L8.39 3.64L8.14 3.82L8.23 4.12L7.98 3.93L7.73 4.12L7.82 3.82L7.57 3.64L7.88 3.64zM9.75 3.34L9.85 3.64L10.16 3.64L9.91 3.82L10.01 4.12L9.75 3.93L9.5 4.12L9.6 3.82L9.34 3.64L9.66 3.64zM1.77 4.09L1.87 4.39L2.18 4.39L1.93 4.57L2.03 4.87L1.77 4.69L1.52 4.87L1.62 4.57L1.36 4.39L1.68 4.39zM3.55 4.09L3.64 4.39L3.96 4.39L3.7 4.57L3.8 4.87L3.55 4.69L3.29 4.87L3.39 4.57L3.14 4.39L3.45 4.39zM5.32 4.09L5.42 4.39L5.73 4.39L5.48 4.57L5.57 4.87L5.32 4.69L5.07 4.87L5.16 4.57L4.91 4.39L5.22 4.39zM7.09 4.09L7.19 4.39L7.5 4.39L7.25 4.57L7.35 4.87L7.09 4.69L6.84 4.87L6.94 4.57L6.68 4.39L7 4.39zM8.87 4.09L8.96 4.39L9.28 4.39L9.02 4.57L9.12 4.87L8.87 4.69L8.61 4.87L8.71 4.57L8.46 4.39L8.77 4.39zM.89 4.85L.98 5.14L1.3 5.14L1.04 5.33L1.14 5.63L.89 5.44L.63 5.63L.73 5.33L.48 5.14L.79 5.14zM2.66 4.85L2.76 5.14L3.07 5.14L2.82 5.33L2.91 5.63L2.66 5.44L2.41 5.63L2.5 5.33L2.25 5.14L2.56 5.14zM4.43 4.85L4.53 5.14L4.84 5.14L4.59 5.33L4.69 5.63L4.43 5.44L4.18 5.63L4.28 5.33L4.02 5.14L4.34 5.14zM6.21 4.85L6.3 5.14L6.62 5.14L6.36 5.33L6.46 5.63L6.21 5.44L5.95 5.63L6.05 5.33L5.8 5.14L6.11 5.14zM7.98 4.85L8.08 5.14L8.39 5.14L8.14 5.33L8.23 5.63L7.98 5.44L7.73 5.63L7.82 5.33L7.57 5.14L7.88 5.14zM9.75 4.85L9.85 5.14L10.16 5.14L9.91 5.33L10.01 5.63L9.75 5.44L9.5 5.63L9.6 5.33L9.34 5.14L9.66 5.14zM1.77 5.6L1.87 5.9L2.18 5.9L1.93 6.08L2.03 6.38L1.77 6.2L1.52 6.38L1.62 6.08L1.36 5.9L1.68 5.9zM3.55 5.6L3.64 5.9L3.96 5.9L3.7 6.08L3.8 6.38L3.55 6.2L3.29 6.38L3.39 6.08L3.14 5.9L3.45 5.9zM5.32 5.6L5.42 5.9L5.73 5.9L5.48 6.08L5.57 6.38L5.32 6.2L5.07 6.38L5.16 6.08L4.91 5.9L5.22 5.9zM7.09 5.6L7.19 5.9L7.5 5.9L7.25 6.08L7.35 6.38L7.09 6.2L6.84 6.38L6.94 6.08L6.68 5.9L7 5.9zM8.87 5.6L8.96 5.9L9.28 5.9L9.02 6.08L9.12 6.38L8.87 6.2L8.61 6.38L8.71 6.08L8.46 5.9L8.77 5.9zM.89 6.35L.98 6.65L1.3 6.65L1.04 6.84L1.14 7.13L.89 6.95L.63 7.13L.73 6.84L.48 6.65L.79 6.65zM2.66 6.35L2.76 6.65L3.07 6.65L2.82 6.84L2.91 7.13L2.66 6.95L2.41 7.13L2.5 6.84L2.25 6.65L2.56 6.65zM4.43 6.35L4.53 6.65L4.84 6.65L4.59 6.84L4.69 7.13L4.43 6.95L4.18 7.13L4.28 6.84L4.02 6.65L4.34 6.65zM6.21 6.35L6.3 6.65L6.62 6.65L6.36 6.84L6.46 7.13L6.21 6.95L5.95 7.13L6.05 6.84L5.8 6.65L6.11 6.65zM7.98 6.35L8.08 6.65L8.39 6.65L8.14 6.84L8.23 7.13L7.98 6.95L7.73 7.13L7.82 6.84L7.57 6.65L7.88 6.65zM9.75 6.35L9.85 6.65L10.16 6.65L9.91 6.84L10.01 7.13L9.75 6.95L9.5 7.13L9.6 6.84L9.34 6.65L9.66 6.65z\"/></svg>","flag_ma":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#C1272D\" d=\"M0 0h20v14h-20z\"/><path fill=\"none\" stroke=\"#006233\" stroke-width=\".85\" d=\"M10 3.14L12.39 10.48L6.14 5.95L13.86 5.95L7.61 10.48z\"/></svg>","flag_tn":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#E70013\" d=\"M0 0h20v14h-20z\"/><circle cx=\"10\" cy=\"7\" r=\"3.5\" fill=\"#fff\"/><circle cx=\"10\" cy=\"7\" r=\"2.62\" fill=\"#E70013\"/><circle cx=\"10.7\" cy=\"7\" r=\"2.1\" fill=\"#fff\"/><path fill=\"#E70013\" d=\"M9.12 7L11.97 6.07L10.21 8.5L10.21 5.5L11.97 7.93z\"/></svg>","flag_be":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#2D2926\" d=\"M0 0h6.67v14h-6.67z\"/><path fill=\"#FFCD00\" d=\"M6.67 0h6.67v14h-6.67z\"/><path fill=\"#C8102E\" d=\"M13.33 0h6.67v14h-6.67z\"/></svg>","flag_nl":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#AD1D25\" d=\"M0 0h20v4.67h-20z\"/><path fill=\"#fff\" d=\"M0 4.67h20v4.67h-20z\"/><path fill=\"#1E4785\" d=\"M0 9.33h20v4.67h-20z\"/></svg>","flag_it":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#008C45\" d=\"M0 0h6.67v14h-6.67z\"/><path fill=\"#F4F9FF\" d=\"M6.67 0h6.67v14h-6.67z\"/><path fill=\"#CD212A\" d=\"M13.33 0h6.67v14h-6.67z\"/></svg>","flag_ch":"<svg class=\"flag\" viewBox=\"0 0 20 14\" aria-hidden=\"true\"><path fill=\"#DA291C\" d=\"M0 0h20v14h-20z\"/><path fill=\"#fff\" d=\"M8.69 2.62h2.62v3.06h3.06v2.62h-3.06v3.06h-2.62v-3.06h-3.06v-2.62h3.06z\"/></svg>","arrow":"<svg class=\"ic i17 flip arr\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M4.5 12h15M13.5 6l6 6-6 6\"/></g></svg>","pin":"<svg class=\"ic i26\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"none\" stroke=\"#0E1F2C\" stroke-width=\"1.9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 21.3c-3.8-4.3-6.7-8-6.7-11.5a6.7 6.7 0 0 1 13.4 0c0 3.5-2.9 7.2-6.7 11.5z\"/><circle cx=\"12\" cy=\"9.7\" r=\"2.2\"/></g></svg>","chip_air":"<svg class=\"ic i16\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"#0B5D4B\"><path d=\"M21.5 15.2c0-.5-.3-1-.7-1.3L13.5 9.3V3.5a1.5 1.5 0 0 0-3 0v5.8l-7.3 4.6c-.4.3-.7.8-.7 1.3 0 .6.6 1 1.2.8l6.8-2.1v5.1l-1.7 1.3a.8.8 0 0 0 1 1.1L12 20.8l2.2.6a.8.8 0 0 0 .7-1.1L13.5 19v-5.1l6.8 2.1c.6.2 1.2-.2 1.2-.8z\"/></g></svg>","line_air":"<svg class=\"ic i21 turn\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"#0E1F2C\"><path d=\"M21.5 15.2c0-.5-.3-1-.7-1.3L13.5 9.3V3.5a1.5 1.5 0 0 0-3 0v5.8l-7.3 4.6c-.4.3-.7.8-.7 1.3 0 .6.6 1 1.2.8l6.8-2.1v5.1l-1.7 1.3a.8.8 0 0 0 1 1.1L12 20.8l2.2.6a.8.8 0 0 0 .7-1.1L13.5 19v-5.1l6.8 2.1c.6.2 1.2-.2 1.2-.8z\"/></g></svg>","head_air":"<svg class=\"ic i22 flip\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"#FFCD28\"><path d=\"M3.5 19h17a1 1 0 0 1 0 2h-17a1 1 0 0 1 0-2zM22.07 9.64c-.21-.8-1.04-1.28-1.84-1.06L14.92 10 9 4.48c-.4-.4-1-.5-1.5-.4-.9.2-1.4 1.2-.9 2l3.1 5.2L4.77 12.6 3.3 11.45c-.3-.2-.6-.3-.9-.2-.5.1-.8.7-.5 1.2l1.9 3.2c.3.5.8.7 1.3.6L21 11.49c.81-.23 1.28-1.05 1.07-1.85z\"/></g></svg>","chip_road":"<svg class=\"ic i16\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"#0B5D4B\"><path d=\"M18.92 6.01C18.72 5.42 18.16 5 17.5 5h-11c-.66 0-1.21.42-1.42 1.01L3 12v8c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-1h12v1c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-8zM6.5 16c-.83 0-1.5-.67-1.5-1.5S5.67 13 6.5 13s1.5.67 1.5 1.5S7.33 16 6.5 16zm11 0c-.83 0-1.5-.67-1.5-1.5s.67-1.5 1.5-1.5 1.5.67 1.5 1.5-.67 1.5-1.5 1.5zM5 11l1.5-4.5h11L19 11z\"/></g></svg>","line_road":"<svg class=\"ic i21\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"#0E1F2C\"><path d=\"M18.92 6.01C18.72 5.42 18.16 5 17.5 5h-11c-.66 0-1.21.42-1.42 1.01L3 12v8c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-1h12v1c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-8zM6.5 16c-.83 0-1.5-.67-1.5-1.5S5.67 13 6.5 13s1.5.67 1.5 1.5S7.33 16 6.5 16zm11 0c-.83 0-1.5-.67-1.5-1.5s.67-1.5 1.5-1.5 1.5.67 1.5 1.5-.67 1.5-1.5 1.5zM5 11l1.5-4.5h11L19 11z\"/></g></svg>","head_road":"<svg class=\"ic i22\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><g fill=\"#FFCD28\"><path d=\"M18.92 6.01C18.72 5.42 18.16 5 17.5 5h-11c-.66 0-1.21.42-1.42 1.01L3 12v8c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-1h12v1c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-8zM6.5 16c-.83 0-1.5-.67-1.5-1.5S5.67 13 6.5 13s1.5.67 1.5 1.5S7.33 16 6.5 16zm11 0c-.83 0-1.5-.67-1.5-1.5s.67-1.5 1.5-1.5 1.5.67 1.5 1.5-.67 1.5-1.5 1.5zM5 11l1.5-4.5h11L19 11z\"/></g></svg>"};
  var LAND = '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'; // the app's own land, mobile/lib/design/earth_land.dart
  var PLANE = 'M21.5 15.2c0-.5-.3-1-.7-1.3L13.5 9.3V3.5a1.5 1.5 0 0 0-3 0v5.8l-7.3 4.6c-.4.3-.7.8-.7 1.3 0 .6.6 1 1.2.8l6.8-2.1v5.1l-1.7 1.3a.8.8 0 0 0 1 1.1L12 20.8l2.2.6a.8.8 0 0 0 .7-1.1L13.5 19v-5.1l6.8 2.1c.6.2 1.2-.2 1.2-.8z', CAR = 'M18.92 6.01C18.72 5.42 18.16 5 17.5 5h-11c-.66 0-1.21.42-1.42 1.01L3 12v8c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-1h12v1c0 .55.45 1 1 1h1c.55 0 1-.45 1-1v-8zM6.5 16c-.83 0-1.5-.67-1.5-1.5S5.67 13 6.5 13s1.5.67 1.5 1.5S7.33 16 6.5 16zm11 0c-.83 0-1.5-.67-1.5-1.5s.67-1.5 1.5-1.5 1.5.67 1.5 1.5-.67 1.5-1.5 1.5zM5 11l1.5-4.5h11L19 11z';

  var RAD = Math.PI / 180, BOW = 0.12, POINTS = 48;

  function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
  function mix(a, b, t) { return a + (b - a) * t; }
  function part(v, a, b) { return clamp((v - a) / (b - a), 0, 1); }
  function soft(t) { return t * t * (3 - 2 * t); }
  function out(t) { return 1 - Math.pow(1 - t, 3); }
  function pop(t) { var u = t - 1; return t <= 0 ? 0 : t >= 1 ? 1 : 1 + 2.4 * u * u * u + 1.4 * u * u; }

  // The price ------------------------------------------------------------------------------
  // Same steps as the app's server (matching/pricing.py), in whole cents. A deadline within
  // three days adds a little there; the page says that the app has the exact price.
  var BANDS = [[100000, 400], [300000, 600], [750000, 900], [1500000, 1200], [3000000, 1600], [5000000, 2000], [Infinity, 2400]];

  function meters(from, to) {
    var a = CITIES[from], b = CITIES[to];
    var v = Math.pow(Math.sin((b.lat - a.lat) * RAD / 2), 2) +
      Math.cos(a.lat * RAD) * Math.cos(b.lat * RAD) * Math.pow(Math.sin((b.lon - a.lon) * RAD / 2), 2);
    return Math.round(2 * 6371008.8 * Math.asin(Math.min(1, Math.sqrt(v))));
  }

  function price(from, to, kg) {
    var far = meters(from, to), i = 0;
    while (far > BANDS[i][0]) i += 1;
    var least = Math.max(700, BANDS[i][1] + Math.ceil(kg * 2) * 125);
    var reward = Math.ceil(Math.ceil(least * 12 / 10) / 50) * 50;
    var fee = Math.ceil(reward / 4);
    return { reward: reward, fee: fee, total: reward + fee };
  }

  // The words ------------------------------------------------------------------------------
  function money(cents, lang) {
    var whole = String(Math.floor(cents / 100)), rest = String(cents % 100 + 100).slice(1);
    return '<bdi dir="ltr">' + (lang === 'en' ? '€' + whole + '.' + rest : whole + ',' + rest + '\u00a0€') + '</bdi>';
  }
  function weight(kg, lang) {
    return String(kg).replace('.', lang === 'en' ? '.' : ',') + '\u00a0' + (lang === 'ar' ? 'كغ' : 'kg');
  }
  function clock(minutes) {
    minutes = (minutes + 2880) % 1440;
    return Math.floor(minutes / 60) + ':' + String(minutes % 60 + 100).slice(1);
  }
  // What a parcel of this weight could be, while the slider moves; some things only leave from home.
  function thing(kg, land) {
    var name = 'books', warm = { dz: 'burnous', ma: 'djellaba' }[land] || 'coat';
    [[0.5, 'glasses'], [1, 'phones'], [1.5, 'shirts'], [2.5, warm], [4, 'coffee'], [7, 'shoes'], [10, 'baby']].some(function (row) {
      return kg <= row[0] && (name = row[1]);
    });
    return name;
  }

  // Who takes part. Families live at both ends of these trips: where one country has its people abroad
  // (HOME, in this order), names come from there on both sides and for the traveler. Between two others,
  // each end has its own, and the traveler is from the Gulf or from the western one. A person belongs to a place: swapping the trip swaps sender and recipient.
  var HOME = ['dz', 'ma', 'tn', 'tr', 'pt', 'cn'], ORDER = Object.keys(LANDS);
  function people(from, to) {
    var a = CITIES[from].land, b = CITIES[to].land;
    function rank(land) { var i = HOME.indexOf(land); return i >= 0 ? i : /sa|qa|ae/.test(land) ? 8 : 9; }
    var first = rank(a) < rank(b) || (rank(a) === rank(b) && ORDER.indexOf(a) < ORDER.indexOf(b)) ? a : b, other = first === a ? b : a;
    var seed = ORDER.indexOf(first) * 5 + ORDER.indexOf(other) * 3, apart = rank(other) === 8 && rank(first) > 3, abroad = rank(first) < 8 && rank(other) >= 8 && !apart ? first : other;
    function one(land, n) { var list = LANDS[land].people; return list[(seed + n) % list.length]; }
    var here = one(first, 0), there = one(abroad, 2);
    return { by: one(apart ? other : first, apart ? 3 : 1), older: one(first, 3), from: first === a ? here : there, to: first === a ? there : here };
  }

  // When. Two near cities on one road network (trips/transport_rules.py) are driven, all others flown.
  // How long follows from how far; each hour is told in the clock of its own city, in January.
  var ROADS = { dz: 1, tn: 1, fr: 2, es: 2, de: 2, pt: 2, be: 2, nl: 2, it: 2, ch: 2, us: 3, ca: 3, sa: 4, qa: 4, ae: 4 };
  function times(from, to) {
    var a = CITIES[from], b = CITIES[to], km = meters(from, to) / 1000, road = !!ROADS[a.land] && ROADS[a.land] === ROADS[b.land] && km < 500;
    var lasts = Math.round((road ? km * 1.28 / 1.4 + 20 : km / 14 + 40) / 5) * 5, ahead = (b.h - a.h) * 60;
    // The departure nearest to a usual hour that lands by day: nobody hands a parcel over at three in the morning.
    var usual = road ? 560 : 925, leaves = usual, i, on;
    for (i = 0; i < 48; i += 1) {
      leaves = usual + (i % 2 ? -1 : 1) * Math.ceil(i / 2) * 35;
      on = (leaves + lasts + ahead + 2880) % 1440;
      if (leaves >= (road ? 450 : 570) && leaves <= (road ? 1080 : 1360) && on >= 400 && on <= 1260) break;
    }
    return { road: road, lasts: lasts, ahead: ahead, leaves: leaves, lands: leaves + lasts + ahead, meet: leaves - (road ? 25 : 135) };
  }

  // The parcels to carry: a traveler finds the one of the first screen on top.
  function carried(trip, travel) {
    var list = [['glasses', 0.5], ['phones', 0.9], [thing(2.4, CITIES[trip.from].land), 2.4], ['coffee', 3.8]].filter(function (item) { return !travel || item[0] !== trip.what; });
    return travel ? [[trip.what, trip.kg]].concat(list.slice(-3)) : list;
  }
  // Every word that follows the trip: the phone tells the visitor's own parcel.
  function facts(trip, lang, travel) {
    var w = WORDS[lang], from = trip.from, to = trip.to, a = CITIES[from], b = CITIES[to];
    var said = price(from, to, trip.kg), older = price(from, to, 0.5).reward, t = times(from, to), who = people(from, to);
    var list = carried(trip, travel);
    function of(name) { return lang !== 'fr' ? name : (/^[AEIOUYÉ]/.test(name) ? 'd’' : 'de ') + name; }
    function name(person) { return person[lang === 'ar' ? 1 : 0]; }
    function day(minutes, more) { return fill(w.day, { n: 16 + Math.floor(minutes / 1440) + (more || 0) }); }
    var given = t.lands + (t.road ? 30 : 80), air = CITIES[a.air] ? CITIES[a.air][lang] : (a.air || a)[lang];
    var home = travel ? 0 : t.ahead; // the sender's phone keeps the sender's clock
    var all = {
      from: a[lang], to: b[lang], of_from: of(a[lang]), of_air: of(air), air: air,
      land_from: LANDS[a.land][lang], land_to: LANDS[b.land][lang],
      flag_from: ICONS['flag_' + a.land] || '', flag_to: ICONS['flag_' + b.land] || '', mark_from: ICONS['flag_' + a.land] || ICONS.pin, mark_to: ICONS['flag_' + b.land] || ICONS.pin,
      asks: who.from[2] ? 'تطلب' : 'يطلب', name: name(who.by), recipient: name(who.to), sender: name(who.from), older_name: name(who.older),
      initial: name(who.by).charAt(0), sender_initial: name(who.from).charAt(0), arrow: ICONS.arrow,
      what: w.things[trip.what], icon: ICONS[trip.what], kg: weight(trip.kg, lang),
      pay: money(said.total, lang), get: money(said.reward, lang), fee: money(said.fee, lang),
      leaves: clock(t.leaves), lands: clock(t.lands), landed: clock(t.lands + 6), given: clock(given),
      bar_meet: clock(t.meet - 8), meet: clock(t.meet), bar_type: clock(t.meet + 3), met: clock(t.meet + 4), bar_landed: clock(t.lands + 6 - home), bar_given: clock(given - home),
      day_off: day(0), day_in: day(given), day_out: day(given, 2), day_paid: day(given, 3),
      next_day: t.lands >= 1440 ? '<small>' + day(t.lands) + '</small>' : '',
      older: money(older, lang), sofar: money(said.reward + older, lang), cents: said, paid: older,
      off: t.leaves, lasts: t.lasts, road: t.road, rewards: list.map(function (item) { return price(from, to, item[1]).reward; })
    };
    list.forEach(function (item, i) {
      all['item' + (i + 1)] = w.things[item[0]]; all['icon' + (i + 1)] = ICONS[item[0]]; all['kg' + (i + 1)] = weight(item[1], lang); all['get' + (i + 1)] = money(all.rewards[i], lang);
    });
    ['chip', 'line', 'head'].forEach(function (kind) { all['ic_' + kind] = ICONS[kind + (t.road ? '_road' : '_air')]; });
    var way = w[t.road ? 'road' : 'flight'];
    for (var key in way) all['w_' + key] = fill(way[key], all);
    return all;
  }
  function fill(text, all) {
    return text.replace(/\{(\w+)\}/g, function (whole, name) { return name in all ? all[name] : whole; });
  }

  // The sphere -----------------------------------------------------------------------------
  // A camera looks at a place (lat, lon) that stands at x, y on the page with its north straight up; the
  // ball's middle lies [low] radii under that place. [rim]: where the ball's top edge is cut when it would
  // stand higher, so that a near view still ends in a round horizon. [fine]: how dense the dots are.
  function unit(lat, lon) {
    var a = lat * RAD, b = lon * RAD;
    return [Math.cos(a) * Math.cos(b), Math.cos(a) * Math.sin(b), Math.sin(a)];
  }
  function dot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
  function cross(a, b) { return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]; }
  function add(a, b, k) { return [a[0] + b[0] * k, a[1] + b[1] * k, a[2] + b[2] * k]; }
  function norm(a) { var l = Math.sqrt(dot(a, a)); return [a[0] / l, a[1] / l, a[2] / l]; }
  function slerp(a, b, t) {
    var angle = Math.acos(clamp(dot(a, b), -1, 1));
    if (angle < 1e-6) return b;
    var s = Math.sin(angle), m = Math.sin((1 - t) * angle) / s, n = Math.sin(t * angle) / s;
    return [a[0] * m + b[0] * n, a[1] * m + b[1] * n, a[2] * m + b[2] * n];
  }

  function aim(lat, lon, x, y, low, r, rim, fine, way) { // [way]: what runs from left to right, when it isn't the east
    var m = unit(lat, lon), cy = y + r * low, up = norm([-m[0] * m[2], -m[1] * m[2], 1 - m[2] * m[2]]), east = cross(up, m);
    if (way) { east = norm(add(way, m, -dot(way, m))); up = cross(m, east); }
    var out3 = [0, low, Math.sqrt(Math.max(0.0001, 1 - low * low))], rise3 = norm(add([0, 1, 0], out3, -low)), right3 = cross(rise3, out3);
    var axis = [0, 1, 2].map(function (i) { return add(add([east[0] * right3[i], east[1] * right3[i], east[2] * right3[i]], up, rise3[i]), m, out3[i]); });
    var cam = { lat: lat, lon: lon, x: x, y: y, low: low, r: r, rim: rim, fine: fine || 0, cx: x, cy: cy, m: axis[0].concat(axis[1], axis[2]) };
    var top = Math.max(cy - r, rim), round = cy - r >= rim ? r : Math.min(r, 1300);
    cam.disc = [x, top + round, round];
    return cam;
  }
  // From one view to another the Earth spins under the eye, north up all the way; over a long way it first draws back.
  function between(a, b, t, W) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    var turn = ((b.lon - a.lon + 540) % 360) - 180, lat = mix(a.lat, b.lat, t), r = Math.exp(mix(Math.log(a.r), Math.log(b.r), t));
    var far = Math.sqrt(Math.pow((b.lat - a.lat) * RAD, 2) + Math.pow(turn * RAD * Math.cos(lat * RAD), 2)) * Math.min(a.r, b.r);
    r *= 1 - clamp((far / W - 0.8) * 0.3, 0, 0.5) * Math.sin(Math.PI * t);
    return aim(lat, a.lon + turn * t, mix(a.x, b.x, t), mix(a.y, b.y, t), mix(a.low, b.low, t), r, mix(a.rim, b.rim, t), mix(a.fine, b.fine, t));
  }
  function see(cam, v) {
    var m = cam.m;
    return [cam.cx + cam.r * (m[0] * v[0] + m[1] * v[1] + m[2] * v[2]),
      cam.cy - cam.r * (m[3] * v[0] + m[4] * v[1] + m[5] * v[2]),
      m[6] * v[0] + m[7] * v[1] + m[8] * v[2]];
  }

  // The land's dots, as the app sets them: rows of even height, dots evenly apart, only finer where the
  // page is closer. One dot in four makes the same pattern twice as wide, so each patch keeps its dots in
  // three layers: all that the small globe needs, then one finer and one finer still for the near views.
  // Patches out of sight are skipped whole, and made only when they first come into view.
  function patches(step) {
    var raw = atob(LAND), at = 0, rows = [], all = [];
    function number() {
      var value = 0, shift = 0, byte;
      do { byte = raw.charCodeAt(at); at += 1; value |= (byte & 127) << shift; shift += 7; } while (byte > 127);
      return value;
    }
    for (var i = 0; i < 560; i += 1) {
      var cell = 0, row = [], n = number();
      while (n) { cell += number(); row.push(cell); n -= 1; }
      rows.push(row);
    }
    for (var south = -54; south < 84; south += 6) for (var west = -180; west < 180; west += 6) all.push({ middle: unit(south + 3, west + 3), south: south, west: west, layers: [] });
    all.dry = function (lat, lon) { // is this place sea
      var shores = rows[clamp(Math.floor((lat + 56) * 4), 0, 559)], spot = Math.floor((((lon + 540) % 360)) * 4), k = 0;
      while (k < shores.length && shores[k] <= spot) k += 1;
      return k % 2 === 0;
    };
    all.layer = function (p, level) { // 0: the wide pattern; 1 and 2: the dots each finer one adds to it
      if (p.layers[level]) return p.layers[level];
      var dots = [], f = step * [2, 1, 0.5][level];
      for (var y = Math.ceil(p.south / f); y * f < p.south + 6; y += 1) {
        var lat = y * f, up = Math.sin(lat * RAD), wide = Math.cos(lat * RAD), across = f / wide, lean = y & 1 ? 0.5 : 0, shores = rows[Math.floor((lat + 56) * 4)], k = 0;
        for (var x = Math.ceil(p.west / across - lean); (x + lean) * across < p.west + 6; x += 1) {
          if (level && !(y & 1 || (x + y / 2) & 1)) continue;
          var lon = (x + lean) * across, spot = Math.floor((lon + 180) * 4);
          while (k < shores.length && shores[k] <= spot) k += 1;
          if (k % 2) dots.push(wide * Math.cos(lon * RAD), wide * Math.sin(lon * RAD), up);
        }
      }
      p.layers[level] = new Float32Array(dots);
      return p.layers[level];
    };
    return all;
  }

  // The ball. While the Earth turns it lies in two canvases: the blue ball, drawn again only when its own
  // edge moves, and over it the land, whose dots and faint lines are set straight into pixels and handed
  // over once a frame, however many they are. Once it stands, all of it is drawn into the first, sharp, and
  // the second one goes. On a phone the ball goes straight down below its middle and into the night the
  // page ends in ([deep]); [shade]: from where to where the land goes into the night, and how far.
  function drawBall(ctx, cam, W, H, shade, deep) {
    var X = cam.disc[0], Y = cam.disc[1], R = cam.disc[2], from = Math.max(Y - R, -H * 0.2), glow = Math.min(20, 10 + R * 0.015), g, i;
    function blue(y) {
      var t = clamp((y - from) / (H - from), 0, 1), dark = shade ? shade[2] * part(y, shade[0], shade[1]) : 0;
      return 'rgb(' + [[23, 4], [80, 45], [127, 73]].map(function (c) { return Math.round(mix(mix(c[0], c[1], t), c[1], dark)); }).join() + ')';
    }
    ctx.clearRect(0, 0, W, H);
    g = ctx.createRadialGradient(X, Y, R - 2, X, Y, R + glow);
    g.addColorStop(0, 'rgba(91,147,204,.34)'); g.addColorStop(1, 'rgba(91,147,204,0)');
    ctx.strokeStyle = g; ctx.lineWidth = glow + 3;
    ctx.beginPath(); ctx.arc(X, Y, R + glow / 2 - 1.5, 0, 7); ctx.stroke();
    g = ctx.createLinearGradient(0, from, 0, H);
    g.addColorStop(0, blue(from));
    if (shade) for (i = 0; i <= 6; i += 1) { var y = mix(shade[0], shade[1], i / 6); if (y > from && y < H) g.addColorStop((y - from) / (H - from), blue(y)); }
    g.addColorStop(1, blue(H));
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(X, Y, R, 0, 7); ctx.fill();
    if (deep) ctx.fillRect(0, Y, W, Math.max(0, H - Y));
  }

  // The same ball standing still: with its lines, and the land's dots already set in [dots].
  function drawStill(ctx, cam, W, H, shade, deep, dots, y0, high) {
    var X = cam.disc[0], Y = cam.disc[1], R = cam.disc[2], cutoff = cam.cy - cam.r < Y - R - 1, i, j; // the near view goes on above its horizon
    drawBall(ctx, cam, W, H, null, deep);
    if (cutoff) { ctx.save(); ctx.beginPath(); ctx.arc(X, Y, R, 0, 7); if (deep) ctx.rect(0, Y, W, Math.max(0, H - Y)); ctx.clip(); }
    ctx.beginPath();
    var net = grid(), p = [0, 0, 0], pen = false;
    for (i = 0, j = 0; i < net.length; i += 3, j += 1) {
      if (j === (i < net.meridians ? 45 : 121) || i === net.meridians) { j = 0; pen = false; }
      p = see(cam, [net[i], net[i + 1], net[i + 2]]);
      if (p[2] > 0.02 && p[0] > -300 && p[0] < W + 300 && p[1] > -300 && p[1] < H + 300) { if (pen) ctx.lineTo(p[0], p[1]); else ctx.moveTo(p[0], p[1]); pen = true; } else pen = false;
    }
    ctx.strokeStyle = 'rgba(255,255,255,.075)'; ctx.lineWidth = 1; ctx.stroke();
    ctx.drawImage(dots, 0, y0, W, high);
    if (cutoff) ctx.restore();
    if (shade) {
      var g = ctx.createLinearGradient(0, shade[0], 0, shade[1]);
      g.addColorStop(0, 'rgba(4,45,73,0)'); g.addColorStop(1, 'rgba(4,45,73,' + shade[2] + ')');
      ctx.fillStyle = g;
      ctx.save(); ctx.beginPath(); ctx.arc(X, Y, R, 0, 7); ctx.clip();
      ctx.fillRect(0, shade[0], W, H - shade[0]);
      ctx.restore();
      if (deep) ctx.fillRect(0, Y, W, Math.max(0, H - Y));
    }
  }

  // The ball's faint lines, as places on it: thirty meridians of 45 points, then twelve parallels of 121.
  var net1 = null;
  function grid() {
    if (net1) return net1;
    var list = [], i, j;
    for (i = -180; i < 180; i += 12) for (j = -48; j <= 84; j += 3) list.push.apply(list, unit(j, i));
    var meridians = list.length;
    for (i = -48; i <= 84; i += 12) for (j = -180; j <= 180; j += 3) list.push.apply(list, unit(i, j));
    net1 = new Float32Array(list); net1.meridians = meridians;
    return net1;
  }

  // Pixels for the land: [k] to a page's pixel, with a margin so that nothing at the edge needs a second look.
  var EDGE = 12;
  function field(ctx, W, H, k, size) {
    var w = Math.ceil(W * k) + 2 * EDGE, image = ctx.createImageData(w, Math.ceil(H * k) + 2 * EDGE), dot1 = stamp(size * k / 2);
    return { image: image, px: new Uint32Array(image.data.buffer), w: w, k: k, size: size, n: dot1.n, inks: dot1.inks, W: W, H: H };
  }
  // One dot, a square of n by n pixels, at each of sixteen places between four of them, in 33 strengths: near
  // the night the land is fainter.
  var stamps = {};
  function stamp(r) {
    var key = r.toFixed(3), n = Math.ceil(2 * r + 0.75), inks = new Uint32Array(33 * 16 * n * n);
    if (stamps[key]) return stamps[key];
    for (var q = 0; q < 16; q += 1) for (var i = 0; i < n * n; i += 1) {
      for (var u = 0, inside = 0; u < 64; u += 1) if (Math.hypot(i % n + ((u & 7) + 0.5) / 8 - n / 2 + 0.375 - (q & 3) / 4, Math.floor(i / n) + ((u >> 3) + 0.5) / 8 - n / 2 + 0.375 - (q >> 2) / 4) <= r) inside += 1;
      for (u = 1; u < 33 && inside; u += 1) inks[(u * 16 + q) * n * n + i] = Math.round(153 * inside / 64 * u / 32) << 24 | 0xebcda9;
    }
    return stamps[key] = { n: n, inks: inks };
  }
  // Sets the land into [f], from the page's height [from] to [to]. No dots behind the phone ([hole]: left,
  // top, right, bottom). [lines]: the faint lines too. Gives back how many rows of pixels it used.
  function sow(f, cam, land, fine, from, to, shade, deep, hole, lines) {
    var k = f.k, px = f.px, w = f.w, m = cam.m, r = cam.r * k, first = Math.floor(from * k), rows = Math.ceil(to * k) - first + 2 * EDGE;
    var cx = cam.cx * k + EDGE, cy = cam.cy * k + EDGE - first, a0 = m[0] * r, a1 = m[1] * r, a2 = m[2] * r, b0 = m[3] * r, b1 = m[4] * r, b2 = m[5] * r, c0 = m[6], c1 = m[7], c2 = m[8];
    var X = cam.disc[0] * k + EDGE, Y = cam.disc[1] * k + EDGE - first, R = cam.disc[2] * k, RR = R * R, cutoff = cam.cy - cam.r < cam.disc[1] - cam.disc[2] - 1, over = 3 * k;
    var least = EDGE - over, right = w - EDGE + over, low = rows - EDGE + over, top = Math.max(least, Y - R - over), i, j, n, x, y;
    var hx0 = hole ? hole[0] * k + EDGE : 0, hy0 = hole ? hole[1] * k + EDGE - first : 0, hx1 = hole ? hole[2] * k + EDGE : -1, hy1 = hole ? hole[3] * k + EDGE - first : -1;
    var s0 = shade ? shade[0] * k + EDGE - first : 1e9, s1 = shade ? 256 * shade[2] / ((shade[1] - shade[0]) * k) : 0, night = shade ? 256 * (1 - shade[2]) : 256;
    px.fill(0, 0, rows * w);

    if (lines) { // a line is one page's pixel wide
      var net = grid(), ox = 0, oy = 0, pen = false;
      for (i = 0, j = 0; i < net.length; i += 3, j += 1) {
        if (j === (i < net.meridians ? 45 : 121) || i === net.meridians) { j = 0; pen = false; }
        if (c0 * net[i] + c1 * net[i + 1] + c2 * net[i + 2] <= 0.02) { pen = false; continue; }
        x = cx + a0 * net[i] + a1 * net[i + 1] + a2 * net[i + 2]; y = cy - b0 * net[i] - b1 * net[i + 1] - b2 * net[i + 2];
        if (pen && Math.max(x, ox) > least && Math.min(x, ox) < right && Math.max(y, oy) > least && Math.min(y, oy) < low) rule(ox, oy, x, y);
        ox = x; oy = y; pen = true;
      }
    }
    function rule(x0, y0, x1, y1) { // one pixel wide, as dark as one of the page's own would be; two pixels share each of its points
      var steep = Math.abs(y1 - y0) > Math.abs(x1 - x0), a = steep ? y0 : x0, b = steep ? y1 : x1, c = steep ? x0 : y0, d = steep ? x1 : y1, t;
      if (a > b) { t = a; a = b; b = t; t = c; c = d; d = t; }
      var lean = (d - c) / ((b - a) || 1), end = Math.min(Math.ceil(b), Math.floor(steep ? low : right)), p = Math.max(Math.ceil(a), Math.ceil(least)), side = (steep ? right : low) - 1, e = c + (p - a) * lean, mid = (y0 + y1) / 2;
      var ink1 = 19 * k * Math.sqrt(1 + lean * lean) * (mid > s0 ? Math.max(night, 256 - (mid - s0) * s1) : 256) / 256, along = steep ? w : 1, across = steep ? 1 : w;
      for (; p < end; p += 1, e += lean) {
        if (e < least || e > side) continue;
        if (cutoff) { var yy = steep ? p : e, xx = steep ? e : p; if (!(deep && yy > Y) && (xx - X) * (xx - X) + (yy - Y) * (yy - Y) > RR) continue; }
        var o = e | 0, z = p * along + o * across, much1 = (e - o) * ink1 | 0, less = ink1 - much1 | 0;
        if (less > px[z] >>> 24) px[z] = less << 24 | 0xffffff;
        if (much1 > px[z + across] >>> 24) px[z + across] = much1 << 24 | 0xffffff;
      }
    }

    var reach = 6.4 * RAD, far = reach * r, sown = 0, inks = f.inks, size1 = f.n, many = size1 * size1, half = size1 / 2 - 0.375, shut = cutoff || !!hole;
    for (i = 0; i < land.length; i += 1) {
      var v = land[i].middle, q = c0 * v[0] + c1 * v[1] + c2 * v[2];
      if (q < -reach) continue;
      x = cx + a0 * v[0] + a1 * v[1] + a2 * v[2]; y = cy - b0 * v[0] - b1 * v[1] - b2 * v[2];
      if (x < least - far || x > right + far || y < top - far || y > low + far) continue;
      for (var level = 0; level <= 2 && level < fine + 1; level += 1) {
        var dots = land.layer(land[i], level), full = 32 * Math.min(1, fine + 1 - level), all1 = dots.length;
        for (j = 0; j < all1; j += 3) {
          var a = dots[j], b = dots[j + 1], c = dots[j + 2];
          q = c0 * a + c1 * b + c2 * c;
          if (q < 0) continue;
          y = cy - b0 * a - b1 * b - b2 * c;
          if (y <= top || y >= low) continue;
          x = cx + a0 * a + a1 * b + a2 * c;
          if (x <= least || x >= right) continue;
          if (shut) {
            if (x > hx0 && x < hx1 && y > hy0 && y < hy1) continue;
            if (cutoff && !(deep && y > Y) && (x - X) * (x - X) + (y - Y) * (y - Y) > RR) continue;
          }
          var g = full;
          if (y > s0) { g = 256 - (y - s0) * s1; if (g < night) g = night; g = full * g / 256; }
          var tx = ((x - half) * 4 + 0.5) | 0, ty = ((y - half) * 4 + 0.5) | 0, z = (ty >> 2) * w + (tx >> 2), o = ((g + 0.5 | 0) << 4 | (ty & 3) << 2 | tx & 3) * many;
          sown += 1;
          if (size1 === 4 && q > 0.45) {
            px[z] = inks[o]; px[z + 1] = inks[o + 1]; px[z + 2] = inks[o + 2]; px[z + 3] = inks[o + 3]; z += w;
            px[z] = inks[o + 4]; px[z + 1] = inks[o + 5]; px[z + 2] = inks[o + 6]; px[z + 3] = inks[o + 7]; z += w;
            px[z] = inks[o + 8]; px[z + 1] = inks[o + 9]; px[z + 2] = inks[o + 10]; px[z + 3] = inks[o + 11]; z += w;
            px[z] = inks[o + 12]; px[z + 1] = inks[o + 13]; px[z + 2] = inks[o + 14]; px[z + 3] = inks[o + 15];
          } else for (n = o + many; o < n; z += w - size1) for (var e = o + size1; o < e; o += 1, z += 1) if (inks[o] >>> 24 > px[z] >>> 24) px[z] = inks[o]; // where dots stand close the stronger one stays
        }
      }
    }
    f.first = first; f.rows = rows; f.sown = sown;
    return rows;
  }

  // A trip's line over the Earth: the shortest way, with the app's wide, flat lift.
  function wayOf(cam, a, b, road) {
    var m = norm(add(a, b, 1)), along = norm(add(add(b, a, -1), m, -dot(add(b, a, -1), m))), side = cross(m, along);
    var angle = Math.acos(clamp(dot(a, b), -1, 1)), lean = Math.atan2(a[0] * b[1] - a[1] * b[0], a[0] * b[0] + a[1] * b[1]);
    var bow = (road ? 0.04 : BOW) * Math.min(angle, 0.7) * clamp(lean / (4 * RAD), -1, 1), high = Math.min(angle, 0.7) * 0.05, points = [], lengths = [0];
    for (var i = 0; i <= POINTS; i += 1) {
      var t = i / POINTS, s = Math.sin(Math.PI * t), v = slerp(a, b, t);
      var p = see(cam, add([v[0] * (1 + high * s), v[1] * (1 + high * s), v[2] * (1 + high * s)], side, bow * s));
      points.push(p);
      if (i) lengths.push(lengths[i - 1] + Math.hypot(p[0] - points[i - 1][0], p[1] - points[i - 1][1]));
    }
    return { points: points, lengths: lengths, whole: lengths[POINTS] };
  }
  function spot(way, far) {
    var i = 1;
    while (i < POINTS && way.lengths[i] < far) i += 1;
    var a = way.points[i - 1], b = way.points[i], k = (far - way.lengths[i - 1]) / ((way.lengths[i] - way.lengths[i - 1]) || 1);
    return [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, Math.atan2(b[1] - a[1], b[0] - a[0])];
  }
  function trace(ctx, way, from, to) {
    if (to - from < 1) return false;
    ctx.beginPath();
    for (var s = 0; s <= 32; s += 1) {
      var p = spot(way, from + (to - from) * s / 32);
      if (s) ctx.lineTo(p[0], p[1]); else ctx.moveTo(p[0], p[1]);
    }
    return true;
  }
  function disc(ctx, p, r, color) { ctx.fillStyle = color; ctx.beginPath(); ctx.arc(p[0], p[1], r, 0, 7); ctx.fill(); }

  // The visitor's trip over the turned Earth: yellow behind the plane, dotted ahead of it.
  function drawTrip(ctx, way, share, alpha, craft, road) {
    if (alpha <= 0.01) return;
    var size = 28, close = way.whole < 64, here = way.whole * share, done = close ? way.whole : here - size * 0.35, next = here + size * (road ? 0.55 : 0.74), end = way.whole - 11;
    ctx.lineCap = 'round'; ctx.globalAlpha = alpha;
    if (trace(ctx, way, 0, done)) { ctx.strokeStyle = '#FFCD28'; ctx.lineWidth = 3.6; ctx.stroke(); }
    if (!close && end - next > 6) {
      trace(ctx, way, next, end);
      ctx.strokeStyle = '#fff'; ctx.lineWidth = 2.1; ctx.setLineDash([2.6, 6]); ctx.stroke(); ctx.setLineDash([]);
    }
    var first = way.points[0], last = way.points[POINTS];
    disc(ctx, first, 8.6, '#042D49'); disc(ctx, first, 6.9, '#fff'); disc(ctx, first, 4, '#F2B600');
    disc(ctx, last, 8.6, '#042D49'); disc(ctx, last, 6.9, '#fff'); disc(ctx, last, 4, '#042D49');
    if (close) { ctx.globalAlpha = 1; return; } // two cities side by side: no room for anything between them
    var p = spot(way, here);
    ctx.save();
    ctx.translate(p[0], p[1] - (road ? 9 : 0)); ctx.rotate(road ? 0 : p[2] + Math.PI / 2); ctx.scale(size / 24, size / 24); ctx.translate(-12, -12); // a car stays upright, as in the app
    ctx.fillStyle = '#fff'; ctx.fill(craft);
    ctx.restore();
    ctx.globalAlpha = 1;
  }

  // The film -------------------------------------------------------------------------------
  // One delivery in six steps, seen from each side: the app's screens a step shows, and how many
  // milliseconds each is given. When nothing moves (reduced motion) the first of them stands for the
  // step, or the one named in its third part.
  var STEPS = {
    send: [['price', [['pay', 4600]]], ['yes', [['yes', 3200]]], ['held', [['held', 4000]]], ['code', [['code', 4600]]], ['way', [['fly', 4800], ['landed', 1700]]], ['given', [['given', 3600]]]],
    travel: [['carry', [['carry', 5000]]], ['yes', [['ask', 4500], ['yes', 2000]]], ['code', [['type', 3300], ['taken', 1900]]], ['way', [['fly', 4600], ['landed', 1700]]], ['given', [['given', 4600]]], ['paid', [['coming', 3000], ['paid', 2800]], 'paid']]
  };
  // The step that tells the same moment to the other side.
  var TWIN = { price: 'carry', carry: 'price', held: 'code', paid: 'given' };
  var OPENING = 900; // every screen has its full picture by then, or stands readable
  function lasts(step) { return step[1].reduce(function (sum, s) { return sum + s[1]; }, 0); }
  function shot(step, t) { // the screen at this moment of a step, and since when
    var from = 0, list = step[1], i = 0;
    while (i < list.length - 1 && t >= from + list[i][1]) { from += list[i][1]; i += 1; }
    return { name: list[i][0], since: t - from };
  }

  // Where things stand -----------------------------------------------------------------------
  // On a computer the words, the trip and the phone share the first screen. On a phone each has a window of
  // its own: the words over the Earth, then the app, then the trip and its price; the countries are chosen in
  // a sheet over the whole window. [inner]: the window as it is now, [ground]: the height the Earth has under the words.
  function layout(W, fit, rtl, rows, inner, ground) {
    var L = { W: W, fit: fit, rtl: rtl }, S, lift, cx, top, H, most;
    L.wide = W >= 900 || (W >= 700 && W > fit * 1.2);
    function x(v) { return rtl ? W - v : v; }
    var side, r;
    if (L.wide) {
      H = L.H = clamp(fit, 560, Math.max(560, W * 0.76)); // a tall window gets the end of the page under it, not a gap
      var gutter = L.gutter = W < 1100 ? 36 : Math.max(W * 0.055, (W - 1640) / 2), edge = clamp(H * 0.034, 18, 40);
      most = H - 2 * edge;
      L.u = Math.min(most / 680, W * 0.31 / 360, 1.16); L.tall = Math.min(780, most / L.u);
      var wide = 360 * L.u, till = W - gutter - wide; // the words and the trip end here
      L.phone = { w: wide, h: L.tall * L.u, x: rtl ? gutter : till, y: (H - L.tall * L.u) / 2 };
      L.em = clamp(Math.min((till - gutter) * (W < 800 ? 0.07 : W < 1100 ? 0.076 : 0.083), H * 0.082), 30, 78); // home.css sets the headline by this
      L.pad = clamp(H * 0.118, 64, 124);
      L.words = L.pad + L.em * 2.1 + 27 + 8 + clamp(H * 0.026, 14, 30) + 46; // the headline, its line, the two sides
      L.deep = false;
      L.beside = W >= 1200 && till - gutter >= 752; // the step's title shares the row of the two sides
      S = Math.min((till - gutter) / 2 - (W < 1100 ? 76 : 62), 500); // room for a name outside each end
      cx = (gutter + till) / 2 - (W < 1100 ? 12 : 14);
      var up = clamp(H * 0.235, 128, 250);
      r = S * 2.5;
      top = H - up + (H < 640 ? Math.min(10, up - S * 0.209 - 50) : 0); // a low window: the line keeps clear of the buttons
      L.k = clamp(Math.min(H / 740, S / 365), 0.8, 1.36); // the price under the arc, and the names on it
      lift = Math.min(top - L.words - clamp(H * 0.07, 40, 70), Math.max(S * 0.62, 188));
      L.rest = { r: r, cx: x(cx), cy: top + r };
      L.price = { x: x(cx), y: top - lift + 8 + (lift - 8 - 84 - 62 * L.k) * 0.56 };
      L.slim = S < 225;
      side = [rtl ? gutter + wide + 24 : gutter, rtl ? W - gutter : till - 24]; // the picker's own width
      L.push = 0; L.shade = [top + up * 0.4, H, 0.35];
    } else {
      inner = inner || fit; ground = ground || Math.round(clamp(fit, 500, 900) * 0.52);
      S = Math.min(W / 2 - 34, 300);
      r = S * 2.383; // the app's own Earth: 367 to a flight of 154 each way
      top = Math.round(clamp(ground * 0.36, 62, 210));
      L.rest = { r: r, cx: W / 2, cy: top + r };
      L.ground = { h: ground, from: top + (ground - top) * 0.3 };
      // The flight over it is part of a circle, so that the plane only has to turn around that circle's middle.
      var low = top + r - Math.sqrt(r * r - S * S), rise = low - top + S * 0.17;
      L.flight = { x0: W / 2 - S, x1: W / 2 + S, y: low, r: (S * S + rise * rise) / (2 * rise), top: low - rise };
      L.flight.a = Math.asin(S / L.flight.r);
      // One whole screen of the app in the window, with its step's name and the bars over it; the two sides
      // above them too where there is room, else they stand just over the window's edge.
      var name = Math.round(34 * clamp(W / 390, 0.92, 1.3)), sides = 54, above = sides + 44 + name + 10, under = 12;
      L.goal = 0; L.u = Math.min((W - 24) / 360, 1.3); most = fit - above - under;
      if (most / L.u < 500) { L.goal = sides - 2; most += L.goal; }
      if (most / L.u < 500) L.u = Math.max(most / 500, Math.min(L.u, 0.88));
      L.tall = clamp(most / L.u, 500, 640);
      L.phone = { w: 360 * L.u, h: L.tall * L.u, x: (W - 360 * L.u) / 2, y: above };
      L.name = name; L.row = sides;
      L.film = Math.round(above + L.phone.h + 32);
      H = L.H = Math.max(inner, 320); // the sheet
      L.deep = true; L.shade = [H * 0.45, H, 0.3];
    }
    // The trip's line: the flight along the Earth's edge, as the app draws it, from one city to the other.
    if (L.wide) {
      L.rail = { half: S, reach: Math.asin(S / r), lift: lift, top: top };
      var points = [], lengths = [0];
      for (var i = 0; i <= 80; i += 1) {
        points.push(over(L, i / 80));
        if (i) lengths.push(lengths[i - 1] + Math.hypot(points[i][0] - points[i - 1][0], points[i][1] - points[i - 1][1]));
      }
      L.rail.path = 'M' + points.map(function (p) { return p[0].toFixed(1) + ' ' + p[1].toFixed(1); }).join('L');
      L.rail.lengths = lengths.map(function (v) { return v / lengths[80]; });
    }
    // Choosing a trip: the two ends on the ivory, the countries' names under them, and the Earth below.
    var bar = L.wide ? 82 : 14;
    if (!L.wide) side = [20, W - 20];
    L.side = side; L.bar = bar; L.rows = bar + (L.wide ? 54 : 64); L.rim = L.rows + (rows || 44) + (L.wide ? 8 : 12);
    L.enough = L.wide ? bar : H - 78;
    L.box = [L.wide && rtl ? L.phone.x + L.phone.w + 14 : 4, L.rim + 10, L.wide && !rtl ? L.phone.x - 14 : W - 4, L.wide ? H - 10 : L.enough - 10]; // where names may stand
    var near = ['ma', 'pt', 'gb', 'dz', 'tn', 'it', 'de'].map(function (land) { return [LANDS[land].lat, LANDS[land].lon]; });
    L.lands = nearest(L, 42.5, L.wide ? 6 : 2.4, near, 1500, 0.42, 38, 30);
    L.middle = L.wide ? 9 : 2.4;
    return L;
  }
  function over(L, s) { // the place of [s] on the trip's line, and which way it leads
    var R = L.rail, r = L.rest.r, at = L.rtl ? 1 - s : s;
    function spot(v) { var a = -R.reach + 2 * R.reach * v, far = r + R.lift * Math.sin(Math.PI * v); return [L.rest.cx + far * Math.sin(a), L.rest.cy - far * Math.cos(a)]; }
    var p = spot(at), n = spot(at + 0.002), b = spot(at - 0.002), way = L.rtl ? -1 : 1;
    return [p[0], p[1], Math.atan2((n[1] - b[1]) * way, (n[0] - b[0]) * way)];
  }
  function gone(L, s) { // how much of the line lies behind [s]
    var list = L.rail.lengths, i = Math.min(79, Math.floor(s * 80));
    return mix(list[i], list[i + 1], s * 80 - i);
  }
  // At rest the globe is seen low over its edge. The trip's line is drawn, not mapped, so the ground under
  // it may be any part of the way: the part with the most land.
  function restCam(L, trip, land, dx) {
    var P = L.rest, a = CITIES[trip.from], b = CITIES[trip.to], u = unit(a.lat, a.lon), v = unit(b.lat, b.lon), key = trip.from + trip.to, best = null;
    if (L.under !== key) {
      [0.5, 0.36, 0.64, 0.22, 0.78, 0.08, 0.92].forEach(function (t, n) {
        var m = slerp(u, v, t), lat = Math.asin(clamp(m[2], -1, 1)) / RAD, lon = Math.atan2(m[1], m[0]) / RAD, dots = 0;
        for (var i = -4; i <= 4; i += 1) for (var j = -5; j <= 1; j += 1) if (land && !land.dry(lat + j * 3.2, lon + i * 5 / Math.cos(lat * RAD))) dots += 1;
        if (land && Math.abs(lat) > 62) dots -= 12;
        if (!best || dots - n * 2.5 > best[2]) best = [clamp(lat, -50, 66), lon, dots - n * 2.5];
      });
      L.under = key; L.at = best;
    }
    // On a phone the Earth fills the window's foot: it is turned so that the trip really runs the way the plane flies.
    return aim(L.at[0], L.at[1], P.cx + (dx || 0), P.cy - P.r * 0.918, 0.918, P.r, P.cy - P.r, 0, L.wide ? null : L.rtl ? add(u, v, -1) : add(v, u, -1));
  }
  // The nearest view that holds all [points], clear of the sides by [mx] and of top and bottom by [my].
  function nearest(L, lat, lon, points, most, low, mx, my) {
    var b = L.box, x = (b[0] + b[2]) / 2, y = (b[1] + b[3]) / 2, cam;
    for (var r = most; r > 90; r *= 0.96) {
      var X = x, Y = y, l = low * clamp((r - 330) / 500, 0, 1), box, off;
      for (var i = 0; i < 4; i += 1) {
        cam = aim(lat, lon, X, Y, l, r, L.rim, r > L.rest.r * 2.6 ? 2 : r > L.rest.r * 1.3 ? 1 : 0);
        box = [1e6, 1e6, -1e6, -1e6, 1]; off = false;
        points.forEach(function (p) { var q = see(cam, p.length === 3 ? p : unit(p[0], p[1])); box = [Math.min(box[0], q[0]), Math.min(box[1], q[1]), Math.max(box[2], q[0]), Math.max(box[3], q[1]), Math.min(box[4], q[2])]; if (q[1] < rimAt(cam, q[0], 24) + 26) off = true; });
        if (box[4] < 0.12 || i === 3) break;
        X += x - (box[0] + box[2]) / 2; Y += y - (box[1] + box[3]) / 2;
      }
      if (!off && box[4] >= 0.12 && box[2] - box[0] <= b[2] - b[0] - 2 * mx && box[3] - box[1] <= b[3] - b[1] - 2 * my) break;
    }
    return cam;
  }
  // The countries, seen from the side of [lon]. How far north to look follows the lands met on the way round.
  function landsCam(L, lon) {
    var stops = [[-180, 40], [-125, 45], [-70, 45], [-32, 43], [2.4, 42.5], [30, 39], [48, 27], [66, 27], [90, 32], [110, 33], [140, 38], [180, 40]], i = 1;
    lon = ((lon + 540) % 360) - 180;
    while (lon > stops[i][0]) i += 1;
    var c = L.lands, a = stops[i - 1], b = stops[i];
    return aim(mix(a[1], b[1], (lon - a[0]) / (b[0] - a[0])), lon, c.x, c.y, c.low, c.r, L.rim, c.fine);
  }
  function citiesOf(land) { return Object.keys(CITIES).filter(function (city) { return CITIES[city].land === land; }); }
  // One country, its cities as far apart as the page allows.
  function landCam(L, land) {
    var list = citiesOf(land).map(function (c) { return [CITIES[c].lat, CITIES[c].lon]; });
    function mid(i) { var v = list.map(function (p) { return p[i]; }); return (Math.min.apply(null, v) + Math.max.apply(null, v)) / 2; }
    return nearest(L, mid(0), mid(1), list, L.wide ? 2600 : 1900, 0.3, Math.min(100, (L.box[2] - L.box[0]) * 0.24), 62);
  }
  // The whole trip, the short way round, both ends toward us.
  function tripCam(L, from, to) {
    var a = CITIES[from], b = CITIES[to], u = unit(a.lat, a.lon), v = unit(b.lat, b.lon), m = slerp(u, v, 0.5), list = [u, slerp(u, v, 0.25), m, slerp(u, v, 0.75), v];
    return nearest(L, Math.asin(clamp(m[2], -1, 1)) / RAD, Math.atan2(m[1], m[0]) / RAD, list, 2000, 0.3, 62, 66);
  }

  // Names on the Earth: each on its place or beside it, never on another one, always on the Earth.
  function rimAt(cam, x, half) { // the highest a name may stand
    var d = cam.disc, far = Math.max(Math.abs(x - half - d[0]), Math.abs(x + half - d[0]));
    return far < d[2] ? d[1] - Math.sqrt(d[2] * d[2] - far * far) : 1e6;
  }
  var HIGH = 40; // from one name to the next below it: a finger's room
  // The countries: every name begins on its own land and makes way for its neighbours.
  function spread(L, cam, list) { // list: { x, y, w } in, { X, Y } out
    var b = L.box, i, j, n, high = b[3] - b[1] < 380 ? 33 : HIGH;
    function hold(o) {
      o.X = clamp(o.X, b[0] + o.w / 2, b[2] - o.w / 2);
      o.Y = clamp(o.Y, Math.max(b[1] + 14, rimAt(cam, o.X, o.w / 2) + 22), b[3] - 16);
    }
    list.forEach(function (o) { o.X = o.x; o.Y = o.y; hold(o); });
    for (n = 0; n < 120; n += 1) {
      var moved = false;
      for (i = 0; i < list.length; i += 1) for (j = i + 1; j < list.length; j += 1) {
        var p = list[i], q = list[j], dx = q.X - p.X || q.x - p.x || 0.1, dy = q.Y - p.Y || q.y - p.y || 0.1, ox = (p.w + q.w) / 2 + 6 - Math.abs(dx), oy = high - Math.abs(dy);
        if (ox <= 0.1 || oy <= 0.1) continue;
        moved = true;
        if (ox < oy * 1.4) { ox *= dx < 0 ? -0.26 : 0.26; p.X -= ox; q.X += ox; } else { oy *= dy < 0 ? -0.26 : 0.26; p.Y -= oy; q.Y += oy; }
      }
      for (i = 0; i < list.length; i += 1) hold(list[i]);
      if (!moved) break;
    }
  }
  // The cities of one country, or the two ends of a trip: the best of all ways to set them beside their dots.
  function beside(L, cam, list, line) {
    var b = L.box, ways = [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [1, 1, 8], [-1, 1, 8], [1, -1, 8], [-1, -1, 8], [0, 1, 44], [0, -1, 44], [1, 1, 44], [-1, 1, 44], [1, -1, 44], [-1, -1, 44]], best = 1e9, kept = null, set = [];
    var options = list.map(function (o) {
      return ways.map(function (way, n) {
        var X = o.x + way[0] * (o.w / 2 + (way[1] ? 6 : 13)), Y = o.y + way[1] * (27 + way[2]), cost = n;
        if (!way[1]) Y = o.y;
        if (X - o.w / 2 < b[0] || X + o.w / 2 > b[2] || Y > b[3] - 14 || Y < Math.max(b[1] + 12, rimAt(cam, X, o.w / 2) + 20)) cost += 200;
        list.forEach(function (q) { if (q !== o && Math.abs(q.x - X) < o.w / 2 + 7 && Math.abs(q.y - Y) < 18) cost += 14; });
        if (line && line.points.some(function (q) { return Math.abs(q[0] - X) < o.w / 2 + 4 && Math.abs(q[1] - Y) < 16; })) cost += 9;
        return { X: X, Y: Y, w: o.w, cost: cost };
      }).sort(function (p, q) { return p.cost - q.cost; });
    });
    (function next(n, sum) {
      if (n === list.length) { if (sum < best) { best = sum; kept = set.slice(); } return; }
      options[n].some(function (p) {
        var cost = sum + p.cost;
        if (cost >= best) return true;
        for (var i = 0; i < n; i += 1) if (Math.abs(set[i].X - p.X) < (set[i].w + p.w) / 2 + 4 && Math.abs(set[i].Y - p.Y) < HIGH) cost += 300;
        set[n] = p;
        next(n + 1, cost);
        return false;
      });
    })(0, 0);
    list.forEach(function (o, n) { o.X = kept[n].X; o.Y = kept[n].Y; });
  }

  // Used by the build and the tests.
  if (typeof window === 'undefined') {
    module.exports = { price: price, WORDS: WORDS, facts: facts, layout: layout, over: over, people: people, times: times, thing: thing, restCam: restCam, landsCam: landsCam, landCam: landCam, tripCam: tripCam, between: between, spread: spread, beside: beside, rimAt: rimAt, citiesOf: citiesOf, LANDS: LANDS, unit: unit, see: see, wayOf: wayOf, patches: patches, drawBall: drawBall, drawStill: drawStill, field: field, sow: sow, drawTrip: drawTrip, STEPS: STEPS, lasts: lasts, shot: shot, TRIPS: TRIPS, CITIES: CITIES };
    return;
  }

  // The page -------------------------------------------------------------------------------
  var root = document.documentElement;
  root.classList.add('js');
  var calm = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : { matches: false };
  function still() { return calm.matches; }

  // A value on its way: from a to b, begun at t, for d milliseconds.
  function Move(v) { this.a = this.b = v; this.t = 0; this.d = 0; this.ease = out; }
  Move.prototype.to = function (v, d, now, ease) { this.a = this.at(now); this.b = v; this.t = now; this.d = still() ? 0 : d; this.ease = ease || out; return this; };
  Move.prototype.set = function (v) { this.a = this.b = v; this.d = 0; return this; };
  Move.prototype.at = function (now) { return this.d <= 0 || now >= this.t + this.d ? this.b : mix(this.a, this.b, this.ease(clamp((now - this.t) / this.d, 0, 1))); };
  Move.prototype.busy = function (now) { return this.d > 0 && now < this.t + this.d; };

  // [picking]: the Earth is turned to the countries; [end]: which end of the trip is being chosen;
  // [view]: the countries, one country (land) or the whole trip; [lon]: where the eye stands over the countries.
  var state = { mode: 'send', at: 0, picking: false, end: 'from', view: 'lands', land: '', lon: 0 };
  var trips = TRIPS.map(function (t) {
    var copy = {};
    for (var name in t) copy[name] = t[name];
    return copy;
  });
  // The film: its step, how far into it, and who leads. [play]: it goes on by itself; [own]: the visitor
  // chose this step, it finishes and stays; [lead]: how far the plane is past the step's own stop;
  // [more]: on a computer the first step waits a little longer, once, for the headline to be read.
  var film = { i: 0, t: 0, play: !still(), own: false, over: false, lead: 0, hold: 0, more: 0, seen: false };
  var lang = 'fr', L = null, E = null, land = null, crafts = null;
  var turn = new Move(1), fromCam = null, lastCam = null, drag = 0, let_go = new Move(0), fan = new Move(0), swing = new Move(1), swingFrom = null, eye = new Move(0), nextView = null, pulse = new Move(1);
  var cents = new Move(0), headline = new Move(1), total = new Move(0), hop = new Move(1), left = 0, plane = 0;
  // When the next picture is due: [frame] the browser's next one, or [later] a timer when nothing moves before;
  // [flows]: the film's clock runs until then; [stirs]: which parts were still moving in the last picture;
  // [news]: something was chosen or measured, so every part is looked at again. [slow]: a device that misses its frames.
  var frame = 0, later = 0, last = 0, due = 0, bands = 0, shut = new Move(1), tug = null, ran = null, opener = null, flown = false, seasoned = '', flows = false, news = true, stirs = {}, slow = false, pace = 16, tight = false;
  var drawn = null, drawnBall = null, settle = 0, pixels = null, dotSize = 2.2;
  var showing = '', before = '', next1 = '', height = 1, late = false, acted = '', actedAt = -1, slide = new Move(1), hurry = false, ahead = 1, names = [], road = false, picks = fewer(), touched = false, hush = 0, dots1 = 1;

  function one(selector, from) { return (from || document).querySelector(selector); }
  function all(selector, from) { return Array.prototype.slice.call((from || document).querySelectorAll(selector)); }
  function active() { return trips[state.at]; }
  function travels() { return state.mode === 'travel'; }
  function steps() { return STEPS[state.mode]; }
  function fewer() { return [true, still(), still(), false]; } // the list's own picks, before they are ticked one by one
  function span() { return lasts(steps()[film.i]) + film.more; }
  function shown() { // the app's screen at this moment, and its own time: it stops when the film does
    var step = steps()[film.i];
    return still() ? { name: step[2] || step[1][0][0], since: 1e6 } : shot(step, film.t);
  }
  function clockNow() { return window.performance ? performance.now() : Date.now(); }
  // Type stands on whole dots of the screen and stays sharp.
  function put(el, x, y, more, between1) { // [between1]: a picture that glides may stand between two dots
    var step = between1 ? dots1 * 4 : dots1;
    x = Math.round(x * step); y = Math.round(y * step); more = more || '';
    if (el.putX === x && el.putY === y && el.putMore === more) return;
    el.putX = x; el.putY = y; el.putMore = more;
    el.style.transform = 'translate3d(' + (x / step).toFixed(2) + 'px,' + (y / step).toFixed(2) + 'px,0)' + more;
  }
  // Part of a line shows: the box moves over it, what is inside stays where it is. [x]: how far from its start side.
  function cut(outer, inner, x, wide, back) { x = Math.round((back ? x : x - wide) * dots1) / dots1; put(outer, x, 0); put(inner, -x, 0); }
  // What is gone says "hidden"; what is there says nothing and follows the box it is in. Were it to say
  // "visible", it would stay painted on top of everything after its own screen has left.
  function fade(el, v) {
    var o = v >= 0.995 ? '1' : v <= 0.005 ? '0' : v.toFixed(3);
    if (el.fade === o) return;
    el.fade = o; el.style.opacity = o; el.style.visibility = o === '0' ? 'hidden' : '';
  }
  function dim(el, v) { v = v.toFixed(3); if (el.fade !== v) { el.fade = v; el.style.opacity = v; } }
  function write(el, said) { if (el.told === said) return false; el.told = said; el.innerHTML = said; return true; }

  // Words that follow the trip and the side --------------------------------------------------
  function tell(now) {
    var travel = travels(), trip = active(), f = tale(travel), w = WORDS[lang], sure = hush;
    hush = 0;
    road = f.road; acted = '';
    E.words.forEach(function (el) { // [data-v]: the same place, said to a traveler
      write(el, fill((travel && el.getAttribute('data-v')) || el.getAttribute('data-t'), f));
    });
    E.photos.forEach(function (el) {
      write(el, trip.what === 'shirts' ? '<img src="/assets/home/tshirts.webp" width="220" height="220" alt="">' : f.icon);
      el.classList.toggle('kind', trip.what !== 'shirts');
    });
    E.heads.forEach(function (el) { // one line, however long the city's name
      var long = el.textContent.length * (lang === 'ar' ? 11.6 : 15.6), most = lang === 'ar' ? 26 : 30;
      var big = 'calc(var(--u) * ' + Math.max(20, Math.min(most, Math.floor(318 / long * 300) / 10)) + ')';
      if (el.big !== big) { el.big = big; el.style.fontSize = big; }
    });
    E.phone.classList.toggle('longer', (f.from + f.to).length > 20);
    write(E.craftIn, '<path d="' + (f.road ? CAR : PLANE) + '"/>'); 
    E.flight.craft.style.transform = f.road ? 'translateY(-9px)' + (lang === 'ar' ? ' scaleX(-1)' : '') : 'rotate(' + (lang === 'ar' ? -90 : 90) + 'deg)'; // a car stays upright
    write(E.flight.craft, '<path d="' + (f.road ? CAR : PLANE) + '"/>');
    write(E.parts.sky1.plane, '<path d="' + (f.road ? CAR : PLANE) + '"/>');
    ['from', 'to'].forEach(function (end) {
      var city = CITIES[trip[end]], place = E.ends[end], choice = E.picks[end];
      if (write(one('span', place), (city.long && city.long[lang]) || city[lang])) { place.wide = 0; fitName(end); }
      write(E.at[end], city[lang]);
      write(one('b', choice), city[lang]); write(one('i', choice), LANDS[city.land][lang]);
      choice.setAttribute('aria-pressed', String(state.end === end && state.view !== 'trip'));
    });
    lands();
    E.stops.forEach(function (el, i) { write(one('b', el), w.steps[steps()[i][0] + (travel ? '_v' : '')]); });
    E.named = false;
    var says = w.title[travel ? 1 : 0];
    if (E.title.told !== says) { // sending and earning are the two sides of one page
      if (E.title.told) headline.set(0).to(1, 320, now);
      write(E.title, says); E.line.textContent = w.line[travel ? 1 : 0];
    }
    E.payLabel.textContent = travel ? w.earn : w.pay;
    E.how.textContent = travel ? w.pick : w.follow;
    E.kg.value = String(trip.kg);
    E.kg.style.setProperty('--at', (clamp((trip.kg - 0.5) / 14.5, 0, 1) * 100).toFixed(2) + '%');
    E.kg.setAttribute('aria-valuetext', weight(trip.kg, lang));
    E.kgSaid.textContent = weight(trip.kg, lang);
    E.mode.forEach(function (el) { el.checked = el.value === state.mode; });
    var goal = travel ? f.cents.reward : f.cents.total;
    write(E.cost, money(goal, lang));
    if (cents.b !== goal) { if (sure) cents.set(goal); else cents.to(goal, 320, now); }
    count(now, sure);
    window.clearTimeout(tell.later);
    if (tell.ready) tell.later = window.setTimeout(function () {
      E.said.textContent = fill('{from}, {land_from}, {to}, {land_to}, {kg}. ', f).replace(/<[^>]+>/g, '') + (travel ? w.earn : w.pay) + ' ' + money(goal, lang).replace(/<[^>]+>/g, '');
    }, 500);
    tell.ready = true;
  }
  function count(now, sure) { // what the parcels picked in the app's list earn together
    var t = active(), gets = carried(t, true).map(function (item) { return price(t.from, t.to, item[1]).reward; }), load = picks.reduce(function (sum, on, i) { return sum + (on ? gets[i] : 0); }, 0);
    if (total.b !== load) { if (sure) total.set(load); else total.to(load, 380, now); }
    acted = '';
    E.rows.forEach(function (row, n) { if (row.getAttribute('aria-pressed') !== String(picks[n])) row.setAttribute('aria-pressed', String(picks[n])); });
  }

  // What the visitor does --------------------------------------------------------------------
  function turnTo(now, ms) { fromCam = lastCam; turn.set(0).to(1, ms || 700, now, soft); }
  function beat(now) { // the amount answers, even when it is the same; the film waits while someone plays with it
    if (!still()) pulse.set(0).to(1, 250, now, soft);
    film.hold = now + 2200;
  }
  function activate(i, now) {
    if (i === state.at) return;
    state.at = i;
    turnTo(now); beat(now); tell(now); wake();
  }
  // One end of the trip. A parcel goes from one country to another: choose a city in the country the other
  // end is in, and the other end takes the place this one leaves.
  function setCity(end, city, now) {
    var trip = active(), other = end === 'from' ? 'to' : 'from', left = trip[end];
    if (left === city) return;
    if (CITIES[city].land === CITIES[trip[other]].land) trip[other] = left;
    trip[end] = city;
    if (/^(burnous|djellaba|coat)$/.test(trip.what)) trip.what = thing(trip.kg, CITIES[trip.from].land);
    turnTo(now, 620); beat(now); tell(now); wake();
  }
  function swap(now) {
    var trip = active(), from = trip.from;
    trip.from = trip.to; trip.to = from;
    if (/^(burnous|djellaba|coat)$/.test(trip.what)) trip.what = thing(trip.kg, CITIES[trip.from].land);
    if (state.picking) { if (state.view !== 'trip') face(state.view === 'land' ? 'land' : 'lands', now, CITIES[trip[state.end]].land); }
    else turnTo(now, 620);
    beat(now); tell(now); wake();
  }

  // Choosing: which end, then a country, then its city. The Earth shows the countries, comes near to one,
  // and goes on to the other end or to the whole trip. Closed by its button, by Escape or by a tap elsewhere.
  function homeLon(land) { // over Western Europe and the Maghreb, where most names are, or over a country out of sight from there
    var lon = LANDS[land].lon;
    return lon > -12 && lon < 36 ? L.middle : lon;
  }
  function face(view, now, land, lon) {
    swingFrom = state.picking && lastPick ? lastPick : null;
    swing = new Move(0).to(1, 680, now, soft);
    nextView = null;
    state.view = view; state.land = view === 'land' ? land : '';
    if (view === 'lands') { state.lon = lon === undefined ? homeLon(land) : lon; eye.set(0); }
    label(now); lands();
    ['from', 'to'].forEach(function (end) { E.picks[end].setAttribute('aria-pressed', String(state.end === end && view !== 'trip')); });
    wake();
  }
  function choose(on, now, end) {
    if (!on && !state.picking) return;
    if (on) { state.end = end || 'from'; if (state.picking) { face('lands', now, CITIES[active()[state.end]].land); return; } }
    if (on && !L.wide) { opener = E.ends[state.end]; if (L.H !== window.innerHeight) measure(true); }
    if (on) { lastPick = null; face('lands', now, CITIES[active()[state.end]].land); swing.set(1); row(false); }
    state.picking = on; nextView = null;
    root.classList.toggle('picking', on);
    E.trip.setAttribute('aria-expanded', String(on));
    if (L.wide) {
      fan.to(on ? 1 : 0, on ? 620 : 480, now, soft);
      if (!on) names.forEach(function (o) { leaveName(o, now); });
    } else {
      fan.set(on ? 1 : 0); shut.set(0).to(1, on ? 0 : 240, now); // it leaves whole, then gives its pictures back
      modal(on);
      if (on) E.picker.focus({ preventScroll: true }); else opener.focus({ preventScroll: true });
      entry(on);
    }
    wake();
  }
  // On a phone the sheet covers the page, so the back button closes it: open, it has an entry of its own in the
  // browser's history; closed in another way, it goes back over that entry. The browser takes a moment to go
  // back ([leaving]): what happens to the sheet meanwhile is settled when it has.
  var leaving = false;
  function covers() { return !!(history.state && history.state.cities); }
  function entry(on) {
    if (leaving || on === covers()) return;
    if (!on) { leaving = true; history.back(); return; }
    history.scrollRestoration = 'manual'; // back on the page, it stays where it is
    history.pushState({ cities: true }, '');
    history.scrollRestoration = 'auto';
  }
  function follow() { // the browser stands on another entry: the sheet is open on its own, and on no other
    var open = state.picking && !L.wide;
    if (leaving || L.wide) { leaving = false; entry(open); }
    else if (open !== covers()) choose(!open, clockNow(), state.end);
    if (!covers()) history.scrollRestoration = 'auto';
  }
  // While the sheet is open there is nothing else on the page, for the keyboard and a screen reader neither.
  function modal(on) {
    ['.top', '#stage', '.end', '.foot'].forEach(function (s) { var el = one(s); if (el) { if (on) el.setAttribute('inert', ''); else el.removeAttribute('inert'); } });
    if (on) { E.picker.setAttribute('role', 'dialog'); E.picker.setAttribute('aria-modal', 'true'); E.picker.setAttribute('tabindex', '-1'); }
    else { E.picker.setAttribute('role', 'group'); E.picker.removeAttribute('aria-modal'); E.picker.removeAttribute('tabindex'); }
  }
  var lastPick = null;
  function toLand(land, now) { face('land', now, land); row(true); E.said.textContent = LANDS[land][lang]; }
  function toEnd(end, now) { state.end = end; face('lands', now, CITIES[active()[end]].land); row(false); }
  function toCity(city, now, stays) {
    setCity(state.end, city, now);
    names.forEach(mark);
    if (!stays) nextView = { at: now + (still() ? 0 : 420), end: state.end === 'from' ? 'to' : '' }; // its name turns white first
    wake();
  }
  function goOn(now) { // the other end, or the whole trip
    if (!nextView || now < nextView.at) return;
    var end = nextView.end, keys = nextView.keys;
    nextView = null;
    if (end) toEnd(end, now); else { face('trip', now); row(false); }
    if (keys) (end ? E.lands[ORDER.indexOf(CITIES[active()[end]].land)] : E.enough).focus({ preventScroll: true });
  }
  function lands() { // the row of countries: the one in view, or the one this end is in
    var now = state.land || CITIES[active()[state.end]].land;
    E.lands.forEach(function (el) {
      var on = el.getAttribute('data-land') === now;
      el.classList.toggle('on', on && state.view === 'land');
      el.setAttribute('aria-checked', String(on)); el.tabIndex = on ? 0 : -1;
    });
  }
  function row(smooth) { // that country's name comes to the middle of the row
    var el = E.lands.filter(function (b) { return b.tabIndex === 0 || b.getAttribute('tabindex') === '0'; })[0], box = E.row;
    if (el && box.scrollTo) box.scrollTo({ left: el.offsetLeft - (box.clientWidth - el.offsetWidth) / 2, behavior: smooth && !still() ? 'smooth' : 'auto' });
  }

  // The names on the Earth, made when they are needed: the countries, one country's cities, the trip's two ends.
  function label(now) {
    names.forEach(function (o) { leaveName(o, now); });
    var trip = active(), list = state.view === 'lands' ? ORDER : state.view === 'land' ? citiesOf(state.land) : [trip.from, trip.to];
    if (state.view === 'land') { E.names.setAttribute('role', 'radiogroup'); E.names.setAttribute('aria-label', LANDS[state.land][lang]); }
    else { E.names.removeAttribute('role'); E.names.removeAttribute('aria-label'); }
    list.forEach(function (key) {
      var land = state.view === 'lands', place = (land ? LANDS : CITIES)[key], el = document.createElement(state.view === 'land' ? 'button' : 'span');
      el.className = land ? 'name land' : 'name'; el.innerHTML = place[lang];
      el.setAttribute(land ? 'data-to' : 'data-city', key);
      if (state.view === 'land') { el.setAttribute('type', 'button'); el.setAttribute('role', 'radio'); } else el.setAttribute('aria-hidden', 'true');
      var o = { el: el, key: key, land: land, v: unit(place.lat, place.lon), move: new Move(0).to(1, 260, now + (still() ? 0 : 260)), ox: null, oy: null };
      E.names.appendChild(el); o.w = 0; names.push(o); mark(o);
    });
  }
  function mark(o) {
    if (o.land || o.out) return;
    var trip = active(), on = state.view === 'trip' || o.key === trip[state.end];
    if (o.on !== on) { o.w = 0; o.ox = null; }
    o.on = on; o.el.classList.toggle('on', on);
    if (state.view !== 'land') return;
    o.el.setAttribute('aria-checked', String(on));
    var any = names.some(function (q) { return !q.out && !q.land && q.key === trip[state.end]; });
    o.el.tabIndex = on || (!any && o.key === citiesOf(state.land)[0]) ? 0 : -1;
  }
  function leaveName(o, now) {
    if (o.out) return;
    o.out = true; o.move.to(0, 140, now); o.el.tabIndex = -1; o.el.setAttribute('aria-hidden', 'true'); o.el.classList.add('out');
  }
  function setWeight(kg, now) {
    var trip = active();
    trip.kg = kg; trip.what = thing(kg, CITIES[trip.from].land);
    film.hold = now + 2200;
    hush = 1; // under the finger the amount answers at once
    tell(now); wake();
  }
  function setMode(mode, now) { // the same moment, seen by the other one
    if (state.mode === mode) return;
    drop();
    var name = steps()[film.i][0], fresh = film.over;
    state.mode = mode;
    if (stepOf(name) < 0) name = TWIN[name];
    if (!touched) picks = fewer();
    side();
    if (fresh) play(0, now); else go(stepOf(name), now);
    if (!film.play) film.own = true; // stopped or not, the new step plays to its full picture
    film.lead = 0; film.hold = 0;
    tell(now); refit(); wake();
  }
  function refit() { // the words took more lines, or fewer: the Earth under them has another height
    if (L && !L.wide && !state.picking && E.earth.offsetHeight !== L.ground.h) measure(true);
  }
  function side() { // the scenes of the side chosen, in reading order; the others are not there
    root.classList.toggle('travel', travels());
    steps().forEach(function (s) { E.scenes.appendChild(E.scene[s[0]]); });
    for (var name in E.scene) E.scene[name].hidden = stepOf(name) < 0;
  }
  function stepOf(name) { var i = 0; while (steps()[i] && steps()[i][0] !== name) i += 1; return steps()[i] ? i : -1; }

  // The film's controls. go: to a step; own: the visitor leads now; play: it goes on by itself.
  function go(i, now) {
    drop();
    left = plane; hop.set(0).to(1, 380, now, soft);
    film.i = i; film.t = 0; film.lead = 0; film.more = 0; film.over = false;
    if (steps()[i][0] === 'carry' && !touched) { picks = fewer(); count(now, true); }
  }
  function own(i, now) {
    var list = steps();
    if (i >= list.length) { play(0, now); return; }
    film.play = false; film.own = true; film.hold = 0;
    choose(false, now);
    go(Math.max(0, i), now);
    E.said.textContent = one('.say h2', E.scene[steps()[film.i][0]]).textContent;
    if (!film.seen) goThere();
    wake();
  }
  function play(i, now) {
    if (still()) { go(i, now); wake(); return; }
    choose(false, now);
    film.play = true; film.own = false; film.hold = 0;
    if (i !== film.i || film.over || film.t > 0) go(i, now);
    wake();
  }
  function toggle(now) { // pause, go on, or once more from the first step; the next step when nothing moves by itself
    var whole = span();
    if (still()) { own(film.i + 1, now); return; }
    if (film.play && !film.seen) return; // it waits for its place in the window
    if (film.play) { film.play = film.own = false; wake(); }
    else if (film.over || (film.i === steps().length - 1 && film.t >= whole)) play(0, now);
    else if (film.t >= whole) play(film.i + 1, now);
    else { choose(false, now); film.play = true; film.own = false; left = plane; hop.set(0).to(1, 380, now, soft); wake(); }
  }
  // The film's own clock: only what was really shown counts, so it cannot run away or run twice.
  function advance(gap, now) {
    if (!running(now)) return;
    var whole = span();
    film.t += gap;
    if (film.play) film.lead = clamp(film.t / whole, 0, 1);
    if (steps()[film.i][0] === 'carry' && !touched) for (var n = 1; n < 3; n += 1) if (!picks[n] && film.t > 500 + n * 750) { picks[n] = true; count(now); }
    if (film.t < whole) return;
    if (film.play && film.i < steps().length - 1) { film.i += 1; film.t = 0; film.lead = 0; film.more = 0; }
    else { film.t = whole; film.over = film.play || film.i === steps().length - 1; film.play = film.own = false; }
  }
  // A screen that has just come always finishes opening, so that no pause catches it half empty.
  function running(now) {
    if (still() || tug || !(film.seen || film.own)) return false;
    return shown().since < OPENING && film.t < span() && !film.over || (film.play || film.own) && !state.picking && now >= film.hold;
  }
  function look() { // is the phone in view: most of it, or as much as the window can hold
    if (!E || !L) return;
    var y = E.film.getBoundingClientRect().top + L.phone.y, inner = window.innerHeight || L.fit;
    inView(Math.min(inner, y + L.phone.h) - Math.max(0, y) >= Math.min(L.phone.h * 0.6, inner * 0.55));
  }
  function inView(yes) {
    if (yes && !L.wide) landed();
    if (film.seen === yes) return;
    catchUp(clockNow());
    film.seen = yes; wake();
  }
  // While the page scrolls the browser itself says when the phone comes and goes; only without that is it measured.
  var watcher = null, inner1 = 0;
  function keepWatch() {
    if (watcher) watcher.disconnect();
    inner1 = window.innerHeight;
    if (!window.IntersectionObserver) return;
    var inner = window.innerHeight || L.fit, least = Math.min(0.6, 0.55 * inner / L.phone.h), here = E.place;
    here.style.top = L.phone.y + 'px'; here.style.height = L.phone.h + 'px';
    watcher = new window.IntersectionObserver(function (list) { if (E && here === E.place) { var one1 = list[list.length - 1]; inView(one1.isIntersecting && one1.intersectionRatio > least - 0.01); } }, { threshold: least });
    watcher.observe(here);
  }
  function goThere() { // the film's top to the window's
    if (!L.wide) glideTo(E.film.getBoundingClientRect().top + window.scrollY + L.goal);
  }
  function glideTo(y) { window.scrollTo({ top: Math.max(0, y), behavior: still() ? 'auto' : 'smooth' }); }

  // The phone --------------------------------------------------------------------------------
  // One screen is on show, or two while one takes the other's place; every other one is not there at all
  // (display: none), whatever its parts say. The coming one lies on top, whole and opaque, and the leaving
  // one gives way under it. Who taps on in the middle of a change sees that change end first, quickly:
  // no third screen, and nothing jumps.
  function screens(now) {
    if (tug && pulled(now)) return;
    var here = shown(), name = here.name;
    if (late) { slide.d = Math.max(200, slide.d - now + slide.t); slide.t = now; late = false; } // its first picture took its time: only now does it move
    var k = slide.at(now), w = 360 * L.u, was = before;
    if (name !== showing && k < 1 && !hurry) { hurry = true; slide.to(1, 50 + 70 * (1 - k), now, soft); }
    if (name !== showing && k >= 1) {
      if (before) leave(E.screen[before]);
      before = showing; showing = name; was = before;
      ahead = order(before) > order(showing) ? -1 : 1; // kept to the end of this change, whatever is chosen meanwhile
      slide.set(before ? 0 : 1).to(1, hurry ? 170 : 280, now, soft);
      if (next1 && next1 !== name) unready();
      if (!next1) { bring(E.screen[name]); late = !!before && !hurry && !still(); }
      E.screen[name].on = true; E.screen[name].ready = false; next1 = '';
      hurry = false; k = slide.at(now); acted = '';
    }
    var dir = ahead * (L.rtl ? -1 : 1);
    put(E.screen[showing], k >= 1 ? 0 : dir * w * (1 - k), 0);
    if (was && k >= 1) { leave(E.screen[was]); before = ''; } else if (was) put(E.screen[was], -dir * w * 0.28 * k, 0);
    if (name !== showing) return; // the one still on its way keeps its picture
    act(showing, here.since, now);
    var reach = showing === 'carry' ? 0 : -1; // the list in the phone takes the keyboard while it can be seen
    if (E.rows[0].tabIndex !== reach) E.rows.forEach(function (row) { row.tabIndex = reach; });
  }
  function bring(el) { height += 1; el.style.zIndex = String(height); el.style.display = 'block'; }
  function leave(el) { el.on = false; el.style.display = 'none'; }
  function unready() { if (next1) { E.screen[next1].style.display = 'none'; E.screen[next1].ready = false; } next1 = ''; }
  // The screen that comes next is set beside the glass in a quiet moment, whole and in its first picture, so
  // that its change only has to move it. It stands clear of the glass by more than its shadow, and the glass
  // cuts off all that is outside: nothing of it can be seen before its turn.
  function makeReady(now) {
    var name = after(showing);
    if (next1 === name) return;
    unready();
    if (!name) return;
    var el = E.screen[name];
    next1 = name; el.ready = true;
    bring(el); put(el, (L.rtl ? -1 : 1) * 400 * L.u, 0);
    if (ACT[name]) ACT[name](0, 0, now);
  }
  function after(name) {
    var list = [];
    steps().forEach(function (s) { s[1].forEach(function (p) { list.push(p[0]); }); });
    return list[list.indexOf(name) + 1] || '';
  }
  // When something moves inside a screen, on its own clock: from, to, and the pace where it goes in jumps.
  var LIFE = { yes: [[180, 860]], held: [[700, 1150]], code: [[1500, 2080], [2350, 2850]], type: [[700, 2100, 175]], taken: [[200, 600]], fly: [[700, 4300]], landed: [[160, 560]], given: [[80, 880]], coming: [[160, 900]], paid: [[200, 900]] };
  function lively(name, t) { // [the moment its picture is of, how long until the next one]
    var list = LIFE[name] || [], at = 0;
    for (var i = 0; i < list.length; i += 1) {
      var from = list[i][0], to = list[i][1], pace1 = list[i][2];
      if (t < from) return [at, from - t];
      if (t < to) { if (!pace1) return [t, 0]; at = from + Math.floor((t - from) / pace1 + 0.001) * pace1; return [at, at + pace1 - t]; }
      at = to;
    }
    return [at, Infinity];
  }
  function act(name, since, now) {
    if (!ACT[name]) return;
    var at = lively(name, since)[0];
    if (acted === name && actedAt === at && !(name === 'carry' && stirs.picks)) return;
    acted = name; actedAt = at;
    ACT[name](at, name === 'fly' ? (still() ? 0.5 : part(at, 700, 4300)) : 0, now);
  }
  function order(name) {
    var at = -1;
    steps().forEach(function (s, i) { s[1].forEach(function (p, n) { if (p[0] === name) at = i * 9 + n; }); });
    return at;
  }

  // The app's own small movements, screen by screen: [t] is the time since it opened, on the film's clock.
  function sub(name) { return E.parts[name]; }
  function arc(name, share, ring, tick) { // the flight along the app's Earth
    var el = sub(name), u = L.u;
    if (el.tick) { fade(el.tick, tick > 0 ? 1 : 0); size(el.tick, Math.max(0.01, tick), L.rtl); return; } // arrived: all but the tick stands
    var p = appArc(share);
    fade(el.plane, share > 0.004 && share < 0.996 ? 1 : 0);
    put(el.plane, p[0] * u, (p[1] - (road ? 11 : 0)) * u, road ? ' scale(.8)' : ' rotate(' + p[2].toFixed(1) + 'deg)', true); // a car stays upright on the line, as in the app
    cut(el.cut, el.inner, p[0] * u, 360 * u, false);
    fade(el.cut, share > 0.004 ? 1 : 0);
    fade(el.ring, ring);
  }
  function appArc(share) {
    var edge = Math.asin(154 / 367);
    function spot(s) { var a = -edge + 2 * edge * s, far = 367 + 27 * Math.sin(Math.PI * s); return [180 + far * Math.sin(a), 403 - far * Math.cos(a)]; }
    var here = spot(share), p = spot(share - 0.002), n = spot(share + 0.002);
    return [here[0], here[1], Math.atan2(n[1] - p[1], n[0] - p[0]) / RAD + 90];
  }
  function grow(el, k) { size(el, k, false); }
  function size(el, k, mirrored) { k = k.toFixed(3); var how = 'scale(' + (mirrored ? '-' : '') + k + (mirrored ? ',' + k : '') + ')'; if (el.grown !== how) { el.grown = how; el.style.transform = how; } }
  var ACT = {
    yes: function (t) { // a traveler said yes; to a traveler: it is booked
      grow(sub('face'), mix(0.8, 1, pop(part(t, 180, 620))));
      grow(sub('seal'), pop(part(t, 480, 860))); fade(sub('seal'), part(t, 480, 560));
    },
    held: function (t) { // the money is put aside: the line that says so answers once
      grow(sub('money'), 1 + 0.035 * Math.sin(Math.PI * part(t, 700, 1150)));
    },
    code: function (t) { // the code: white, long enough to read, then green tile by tile
      sub('greens').forEach(function (el, i) { fade(el, part(t, 1500 + i * 60, 1660 + i * 60)); });
      var leave = 1 - part(t, 2350, 2490), come = part(t, 2450, 2640);
      fade(sub('ask'), leave); fade(sub('hint'), leave); fade(sub('never'), leave); fade(sub('got'), come); fade(sub('goon'), come);
      put(sub('tiles'), 0, (L.wide ? -34 : -14) * L.u * soft(part(t, 2350, 2640)));
      grow(sub('gotcheck'), mix(0.6, 1, pop(part(t, 2450, 2850))));
    },
    type: function (t) { // the traveler types it
      var n = Math.floor(part(t, 700, 2100) * 8 + 0.001);
      sub('typed').forEach(function (el, i) { fade(el.children[0] || el.firstChild, i < n ? 1 : 0); if (el.here !== (i === n)) { el.here = i === n; el.classList.toggle('here', i === n); } });
      fade(sub('confirm'), n === 8 ? 1 : 0.35);
    },
    taken: function (t) { grow(sub('takencheck'), mix(0.6, 1, pop(part(t, 200, 600)))); },
    fly: function (t, share) { // on board, then in the air, while the phone's clock runs
      var up = share > 0 ? 1 : 0, f = tale(travels());
      fade(sub('boarded'), 1 - up); fade(sub('air'), up);
      arc('sky1', share, 1 - up, 0);
      write(sub('clock'), share <= 0.004 ? clock(f.off - 15) : clock(f.off + Math.round(f.lasts * share / 5) * 5));
    },
    landed: function (t) { arc('sky2', 1, 0, pop(part(t, 160, 560))); },
    given: function (t) { // the ticket lands
      var k = out(part(t, 80, 560));
      put(sub('ticket'), 0, 22 * L.u * (1 - k));
      grow(sub('delivered'), mix(0.7, 1, pop(part(t, 560, 880)))); fade(sub('delivered'), part(t, 560, 680));
    },
    coming: function (t) { // the reward, counted up
      var goal = tale(travels()).cents.reward, k = out(part(t, 160, 900));
      write(sub('coming'), money(k >= 1 ? goal : Math.round(goal * k / 50) * 50, lang));
    },
    paid: function (t) {
      var f = tale(travels());
      grow(sub('paidmark'), pop(part(t, 200, 560))); fade(sub('paidmark'), part(t, 200, 280));
      write(sub('sofar'), money(f.paid + Math.round(f.cents.reward * out(part(t, 300, 900)) / 50) * 50, lang));
    },
    carry: function (t, share, now) {
      E.checks.forEach(function (el, i) {
        if (el.move.b !== (picks[i] ? 1 : 0)) el.move.to(picks[i] ? 1 : 0, 260, now, pop);
        var k = el.move.at(now);
        fade(el.on, k); grow(el.on, mix(0.6, 1, k)); fade(el.off, 1 - k);
      });
    }
  };

  var tales = {};
  function tale(travel) { // the words of the trip, worked out once for each trip, weight, language and side
    var t = active(), key = [t.from, t.to, t.kg, t.what, lang].join(), kept = tales[travel ? 1 : 0];
    if (!kept || kept.key !== key) kept = tales[travel ? 1 : 0] = { key: key, is: facts(t, lang, travel) };
    return kept.is;
  }

  // One picture of everything, at this moment --------------------------------------------------
  // Each part is worked out only when something of its own moved: [stirs] says what still did a picture ago.
  function render(now) {
    var all1 = news, away = part(fan.at(now), 0, 0.45);
    news = false;
    if (all1 || stirs.sky) sky(now);
    rail(now, away, all1);
    if (all1 || stirs.words) {
      dim(E.title, headline.at(now)); dim(E.line, headline.at(now));
      grow(E.amount, 1 + 0.04 * Math.sin(Math.PI * pulse.at(now)));
      count1(E.amount, Math.round(cents.at(now)));
      count1(E.total, Math.round(total.at(now) / 50) * 50); // rewards go by half euros, so does the count
    }
    screens(now);
    if (!E.up) { E.up = true; root.classList.add('up'); }
  }
  function count1(el, sum) { var said = lang + sum; if (el.sum !== said) { el.sum = said; write(el, money(sum, lang)); } }

  // The Earth, the names on it, and all that makes way for them.
  function sky(now) {
    if (!L.wide) { sheet(now); return; }
    var trip = active(), open = fan.at(now), away = part(open, 0, 0.45), pull = drag + let_go.at(now), cam = restCam(L, trip, land, state.picking || open > 0 ? 0 : pull);
    if (fromCam && turn.at(now) < 1) cam = between(fromCam, cam, turn.at(now), L.W);
    lastCam = cam;
    if (open > 0) {
      var near = viewCam(now);
      if (swingFrom && swing.at(now) < 1) near = between(swingFrom, near, swing.at(now), L.W);
      lastPick = near;
      cam = between(cam, near, open, L.W);
    }
    var turns = !drawn || differs(cam, drawn.cam) || drawn.open !== open, dark = L.shade[2] * (1 - open), shade = dark > 0 ? [L.shade[0], L.shade[1], dark] : null;
    if (turns) {
      var first = !drawn;
      drawn = { cam: cam, open: open, still: false };
      if (first || still()) stand(cam, shade, open); else { turnBall(cam, shade, open); settle = now + 90; }
    } else if (!drawn.still && now >= settle && !(fan.busy(now) || turn.busy(now) || swing.busy(now) || eye.busy(now) || let_go.busy(now))) stand(cam, shade, open);
    ends1(now, away);
    setNames(now, trip, cam, open);
    fade(E.picker, part(open, 0.5, 0.95));
    fade(E.hello, 1 - away); fade(E.price, 1 - away);
    fade(E.rail, 1 - away); fade(E.play, 1 - away); fade(E.swap, 1 - away);
    put(E.phone, L.phone.x, L.phone.y + L.push * open);
  }

  // On a phone ----------------------------------------------------------------------------------
  // Under the words the Earth is one still picture, drawn once for each trip, and its plane one small box
  // that the browser turns by itself. The trip is chosen in a sheet over the whole window with canvases of its
  // own, which are there only while it is open.
  function sheet(now) {
    if (!state.picking) {
      if (shut.busy(now)) return;
      if (E.airCanvas.width || E.fineCanvas.width) { // closed: nothing of it stays
        E.airCanvas.width = E.airCanvas.height = E.fineCanvas.width = E.fineCanvas.height = 0; E.airCanvas.shown = null; visible(E.fineCanvas, false);
        names.forEach(function (o) { E.names.removeChild(o.el); }); names = [];
        drawn = drawnBall = null; seasoned = '';
        if (window.requestIdleCallback) season();
      }
      if (E.ballCanvas.of !== ground()) { if (E.ballCanvas.of && window.requestIdleCallback) window.requestIdleCallback(function () { if (E) paintGround(); }); else paintGround(); }
      return;
    }
    var cam = viewCam(now);
    if (swingFrom && swing.at(now) < 1) cam = between(swingFrom, cam, swing.at(now), L.W);
    lastPick = cam;
    fade(E.picker, 1);
    if (!drawn || differs(cam, drawn.cam)) {
      drawn = { cam: cam, still: false }; bands = 0; settle = now + (still() ? 0 : 90);
      visible(E.fineCanvas, false);
      turnBall(cam, L.shade, 1);
    } else if (!drawn.still && now >= settle && !(swing.busy(now) || eye.busy(now))) sharpen(cam);
    setNames(now, active(), cam, 1);
  }
  // It stands: the land once more, as fine as the screen, a fifth of the window at a time, and shown when all is there.
  var FIFTHS = 5, fine = null;
  function sharpen(cam) {
    var k = Math.min(2, dots1), c = E.fineCanvas, w = Math.round(L.W * k), high = L.H / FIFTHS, a, b;
    if (k <= density(L.H)) { drawn.still = true; return; }
    if (!bands && (c.width !== w || c.height !== Math.round(L.H * k))) { c.width = w; c.height = Math.round(L.H * k); }
    if (!fine || fine.k !== k || fine.W !== L.W || fine.H !== high || fine.size !== dotSize) fine = field(E.fine, L.W, high, k, dotSize);
    a = Math.floor(bands * high * k) / k; b = Math.floor((bands + 1) * high * k) / k;
    sow(fine, cam, land, cam.fine, a, b, L.shade, L.deep, null, true);
    E.fine.putImageData(fine.image, -EDGE, fine.first - EDGE, 0, EDGE, fine.w, fine.rows - 2 * EDGE);
    bands += 1;
    if (bands >= FIFTHS) { drawn.still = true; visible(c, true); visible(E.dotsCanvas, false); }
  }
  // In a quiet moment the countries are set where the sheet will show them first, so that it opens finished.
  function season() {
    if (land) land.foreseen = 2;
    window.requestIdleCallback(function () {
      if (!E || L.wide || state.picking || shut.busy(clockNow()) || seasoned) return;
      var cam = landsCam(L, homeLon(CITIES[active().from].land));
      turnBall(cam, L.shade, 1);
      seasoned = 'ready'; drawn = { cam: cam, still: false }; bands = 0; settle = 0;
    });
  }
  function ground() { var t = active(); return [t.from, t.to, L.W, L.ground.h].join(); }
  function paintGround() {
    if (E.ballCanvas.of === ground()) return;
    var k = Math.min(2, dots1), H = L.ground.h, c = document.createElement('canvas'), ctx = c.getContext('2d'), cam = restCam(L, active(), land, 0), f, from = Math.max(0, L.rest.cy - L.rest.r - 4), shade = [L.ground.from, H, 1];
    E.ballCanvas.of = ground();
    E.ballCanvas.width = Math.round(L.W * k); E.ballCanvas.height = Math.round(H * k); E.ball.setTransform(k, 0, 0, k, 0, 0);
    c.width = Math.round(L.W * k); c.height = Math.ceil(H * k) - Math.floor(from * k);
    f = field(ctx, L.W, H - from + 2, k, dotSize);
    sow(f, cam, land, 0, from, H, null, true, null, false);
    ctx.putImageData(f.image, -EDGE, -EDGE, 0, 0, f.w, f.rows);
    drawStill(E.ball, cam, L.W, H, shade, true, c, f.first / k, c.height / k);
    c.width = c.height = 0;
  }
  // The plane over it takes off once, comes to its place on the line and stays there.
  var PLACE = 0.62, away1 = null;
  function takeOff() {
    var F = L.flight, side1 = L.rtl ? -1 : 1, el = E.flight.fly, rest = side1 * F.a * (2 * PLACE - 1);
    el.style.transform = 'rotate(' + rest.toFixed(4) + 'rad)';
    if (flown || still() || !el.animate || film.seen) { flown = true; return; }
    flown = true;
    away1 = el.animate([{ transform: 'rotate(' + (-side1 * F.a).toFixed(4) + 'rad)' }, { transform: 'rotate(' + rest.toFixed(4) + 'rad)' }], { duration: 3400, delay: 350, easing: 'cubic-bezier(.3,.1,.2,1)', fill: 'backwards' });
  }
  function landed() { if (away1) { away1.cancel(); away1 = null; } }

  // The bars over the app: one for each step, filled as it plays. The browser fills the bar by itself; it is only
  // told when a step begins, stops or goes on.
  function bars(now) {
    var whole1 = span(), runs = running(now), key = [film.i, runs, state.mode].join();
    if (ran && ran.key === key && (!runs || Math.abs(now - ran.from - film.t) < 180) && (runs || ran.t === film.t)) return;
    if (!ran || ran.i !== film.i || ran.mode !== state.mode) E.stops.forEach(function (el, i) {
      var on = i === film.i;
      el.className = 'stop' + (on ? ' on' : '') + (i < film.i ? ' was' : '');
      if (on) el.setAttribute('aria-current', 'step'); else el.removeAttribute('aria-current');
      if (!on) fill1(i, i < film.i ? 1 : 0);
    });
    var k = still() ? 1 : clamp(film.t / whole1, 0, 1), el = E.fills[film.i];
    fill1(film.i, k);
    if (runs && el.animate) el.runs = el.animate([{ transform: 'scaleX(' + k.toFixed(4) + ')' }, { transform: 'scaleX(1)' }], { duration: Math.max(1, whole1 - film.t), fill: 'forwards' });
    ran = { key: key, i: film.i, mode: state.mode, from: now - film.t, t: film.t };
  }
  function fill1(i, k) {
    var el = E.fills[i], how = 'scaleX(' + k.toFixed(4) + ')';
    if (el.runs) { el.runs.cancel(); el.runs = null; }
    if (el.how !== how) { el.how = how; el.style.transform = how; }
  }

  // A finger draws the next screen over this one, or the one before; let go, it goes all the way or back.
  function pull(dx, now) {
    var by = (dx < 0 ? 1 : -1) * (L.rtl ? -1 : 1), to = steps()[film.i + by];
    if (still() || (tug && tug.back) || (!tug && (before || slide.at(now) < 1 || shown().name !== showing))) return;
    if (!tug) tug = { on: '', back: null };
    tug.by = by; tug.name = to ? to[1][0][0] : ''; tug.k = clamp(Math.abs(dx) / (360 * L.u), 0, 1);
    wake();
  }
  function pulled(now) { // two screens under the finger, exactly as in a change of their own
    var w = 360 * L.u, k = tug.back ? tug.back.at(now) : tug.k, dir = tug.by * (L.rtl ? -1 : 1), el;
    if (tug.on !== tug.name) {
      if (tug.on) leave(E.screen[tug.on]);
      if (next1 && next1 !== tug.name) unready();
      if (tug.name) { el = E.screen[tug.name]; if (!next1) bring(el); next1 = ''; el.on = true; el.ready = false; if (ACT[tug.name]) ACT[tug.name](0, 0, now); }
      tug.on = tug.name;
    }
    if (tug.back && !tug.back.busy(now)) { drop(); return false; }
    if (tug.on) put(E.screen[tug.on], dir * w * (1 - k), 0);
    put(E.screen[showing], tug.on ? -dir * w * 0.28 * k : -dir * w * 0.12 * k, 0); // nothing on that side: it gives a little and comes back
    return true;
  }
  function drop() {
    if (!tug) return;
    if (tug.on) leave(E.screen[tug.on]);
    put(E.screen[showing], 0, 0); tug = null; acted = '';
  }
  function release(far, now) {
    var t = tug, k = t.k;
    if (far && t.on && t.on === t.name) { // it is the same change from here on, already k of the way
      tug = null; before = showing; showing = t.name; ahead = t.by; hurry = late = false; acted = '';
      slide.set(k).to(1, 120 + 180 * (1 - k), now, out);
      own(film.i + t.by, now);
    } else { t.back = new Move(k).to(0, 200, now, out); wake(); }
  }
  function differs(a, b) {
    if (Math.abs(a.cx - b.cx) + Math.abs(a.cy - b.cy) + Math.abs(a.r - b.r) + Math.abs(a.rim - b.rim) + Math.abs(a.fine - b.fine) > 1e-5) return true;
    for (var i = 0; i < 9; i += 1) if (Math.abs(a.m[i] - b.m[i]) > 1e-7) return true;
    return false;
  }
  function hole(open) { if (!L.wide) return null; var y = L.phone.y + L.push * open; return [L.phone.x + 4, y + 42 * L.u, L.phone.x + L.phone.w - 4, y + L.phone.h - 42 * L.u]; } // the phone hides what is behind it
  function above(cam) { return clamp(cam.disc[1] - cam.disc[2] - 4, 0, L.H - 1); }
  function turnBall(cam, shade, open) {
    var d = cam.disc, was = drawnBall, from = above(cam), to = L.H, c = E.dotsCanvas;
    var k = density(to), ctx = L.wide ? E.ball : E.back;
    if (!was || Math.abs(was[0] - d[0]) + Math.abs(was[1] - d[1]) + Math.abs(was[2] - d[2]) > 0.02 || was[3] !== (shade ? shade[2] : 0)) {
      drawBall(ctx, cam, L.W, L.H, shade, L.deep);
      drawnBall = [d[0], d[1], d[2], shade ? shade[2] : 0];
    }
    makePixels(to);
    var w = Math.round(L.W * k), h = Math.round(L.H * k), used = pixels.rows ? [pixels.first, pixels.rows] : null;
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h; used = null; }
    var fine = Math.floor(cam.fine); // on the way nearer, the finer dots come once there is room between the others
    fine += part(cam.fine - fine, 0.55, 1);
    sow(pixels, cam, land, slow ? Math.max(0, fine - 1) : fine, from, to, shade, L.deep, hole(open), true);
    if (used && (used[0] < pixels.first || used[0] + used[1] > pixels.first + pixels.rows)) E.dots.clearRect(0, 0, w, h);
    E.dots.putImageData(pixels.image, -EDGE, pixels.first - EDGE, 0, 0, pixels.w, pixels.rows);
    visible(c, true);
  }
  function density(high) { return Math.max(Math.min(1, dots1), Math.min(1.5, dots1, slow ? 1 : 2, 3.2 / dotSize, Math.sqrt((L.wide ? 2e6 : 5.2e5) / L.W / high))); } // while it turns, no more pixels than a phone can hand over sixty times a second
  function makePixels(high) {
    var k = density(high);
    if (!pixels || pixels.k !== k || pixels.W !== L.W || pixels.H !== L.H || pixels.size !== dotSize) pixels = field(E.dots, L.W, L.H, k, dotSize);
  }
  function stand(cam, shade, open) { // it stands: sharp, in one canvas
    var k = Math.min(2, dots1), from = above(cam), f, c = document.createElement('canvas'), ctx = c.getContext('2d');
    c.width = Math.round(L.W * k); c.height = Math.ceil(L.H * k) - Math.floor(from * k);
    f = field(ctx, L.W, L.H - from + 2, k, dotSize);
    sow(f, cam, land, cam.fine, from, L.H, null, L.deep, hole(open), false);
    ctx.putImageData(f.image, -EDGE, -EDGE, 0, 0, f.w, f.rows);
    drawStill(E.ball, cam, L.W, L.H, shade, L.deep, c, f.first / k, c.height / k);
    c.width = c.height = 0; // its memory goes back at once
    visible(E.dotsCanvas, false);
    drawnBall = null; drawn.still = true;
  }
  // The land's dots are worked out in idle moments, all of the wide pattern and the finer ones around the
  // cities, so that the first turn of the Earth has nothing left to make.
  function foresee() {
    if (!window.requestIdleCallback || land.foreseen) return;
    var all1 = land, at = 0, near = Object.keys(CITIES).map(function (c) { return unit(CITIES[c].lat, CITIES[c].lon); });
    land.foreseen = true;
    window.requestIdleCallback(function more(idle) {
      while (land === all1 && at < 2 * all1.length && idle.timeRemaining() > 3) {
        var p = all1[at % all1.length], fine = at >= all1.length;
        if (!fine) all1.layer(p, 0); else if (near.some(function (v) { return dot(v, p.middle) > 0.98; })) { all1.layer(p, 1); all1.layer(p, 2); }
        at += 1;
      }
      if (land !== all1) return;
      if (at < 2 * all1.length) window.requestIdleCallback(more); else rehearse(40);
    });
  }
  // And a few narrow strips of the countries are set, unseen, so that the browser has this code ready too.
  function rehearse(times) {
    window.requestIdleCallback(function () {
      if (!E || state.picking || shut.busy(clockNow()) || (drawn && !drawn.still)) return;
      var cam = landsCam(L, L.middle), y = L.rim + 40 + times * 4;
      makePixels(L.H);
      sow(pixels, cam, land, times % 3 / 2, y, y + 30, times % 2 ? L.shade : null, L.deep, hole(1), true);
      pixels.rows = 0;
      spread(L, cam, ORDER.map(function (k) { var p = see(cam, unit(LANDS[k].lat, LANDS[k].lon)); return { x: p[0], y: p[1], w: 80 }; }));
      if (times > 1) rehearse(times - 1); else if (!L.wide) season();
    });
  }
  function visible(canvas, yes) { if (canvas.shown !== yes) { canvas.shown = yes; canvas.style.display = yes ? 'block' : 'none'; } }

  // The trip's line, the plane where the film is, and the title of its step.
  function rail(now, away, all1) {
    var n = steps().length - 1, x;
    if (!L.wide) bars(now); else {
    var goal = Math.min(1, (film.i + film.lead) / n);
    plane = mix(left, goal, hop.at(now));
    if (all1 || stirs.sky || rail.plane !== plane || rail.i !== film.i) {
      var nose = over(L, plane), end1 = L.rtl ? -4 : 4;
      rail.plane = plane;
      put(E.craft, nose[0] - 16, nose[1] - (road ? 27 : 16), road ? ' scale(.86)' : ' rotate(' + (nose[2] / RAD + 90).toFixed(1) + 'deg)');
      cut(E.cut, E.cutIn, plane >= 1 ? nose[0] + end1 : nose[0], L.W, L.rtl);
      fade(E.cut, gone(L, plane) > 0.003 && away < 1 ? 1 : 0);
      for (var i = 0, looks1 = film.i; i <= n; i += 1) looks1 = looks1 * 4 + (i / n < plane + 0.02 ? 1 : 0) + (Math.abs(i / n - plane) * L.rail.half < 7 ? 2 : 0); // covered: the plane stands on it
      if (all1 || rail.looks !== looks1) { rail.looks = looks1; E.stops.forEach(mark1); }
    }
    function mark1(el, i) {
      var on = i === film.i, looks = 'stop' + (on ? ' on' : '') + (i / n < plane + 0.02 ? ' was' : '') + (Math.abs(i / n - plane) * L.rail.half < 7 ? ' covered' : '');
      if (el.looks === looks) return;
      el.looks = looks; el.className = looks;
      if (on) el.setAttribute('aria-current', 'step'); else el.removeAttribute('aria-current');
    }
    // Arrived only when the last screen says so: until the traveler is paid the plane stands on the last stop.
    var last1 = steps()[n][1], end = film.i === n && hop.at(now) >= 1 && shown().name === last1[last1.length - 1][0];
    if (E.arrival.here !== end) { E.arrival.here = end; E.arrival.classList.toggle('on', end); }
    fade(E.craft, end || away >= 1 ? 0 : 1);
    }
    if (all1 || stirs.sky || stirs.says || rail.i !== film.i) {
      var speaks = steps()[film.i][0];
      rail.i = film.i;
      E.says.forEach(function (el) {
        var on = el.scene === speaks ? 1 : 0;
        if (!el.move) el.move = new Move(on);
        if (el.move.b !== on) el.move.to(on, on ? 180 : 100, now + (on ? 60 : 0));
        fade(el, el.move.at(now) * (1 - away));
      });
    }
    var does = still() ? (film.i === n ? 'again' : 'next') : film.play && film.seen ? 'pause' : film.over ? 'again' : 'play';
    if (E.play.does !== does) { E.play.does = does; E.play.setAttribute('data-does', does); E.play.setAttribute('aria-label', WORDS[lang][does]); }
    if (!E.named && L.wide) nameStops();
  }

  // Each step's name leans away from the line it stands on, on whole dots, clear of the edge and of the
  // phone; the first and the last also leave room for the plane that flies by.
  function nameStops() {
    var from = L.wide && L.rtl ? L.phone.x + L.phone.w + 14 : 12, to = (L.wide && !L.rtl ? L.phone.x - 2 : L.W) - 12;
    var widths = E.stops.map(function (el) { return one('b', el).offsetWidth; }); // all read first, then written
    E.stops.forEach(function (el, i) {
      var b = one('b', el), wide = widths[i], s = i / (E.stops.length - 1), x = over(L, s)[0], lean = L.rtl ? 1 - s : s, side = lean - 0.5;
      var left = x + wide * (lean - 1) + 26 * side, end = Math.abs(side) > 0.4, by;
      if (end) { by = beside(over(L, s)[1] - 30, s); left = side < 0 ? Math.min(x + 1, by - 17) - wide : Math.max(x - 1, by + 17); }
      left = clamp(left, from - 4, to + 4 - wide); // the name has 4 px of room on each side
      b.style.transform = 'translateX(' + Math.round(left - x + 22) + 'px)';
    });
    E.named = true;
    function beside(y, s) { // where the line passes at the height of that name
      for (var v = 0; v < 0.3; v += 0.01) if (over(L, Math.abs(s - v))[1] < y) break;
      return over(L, Math.abs(s - v))[0];
    }
  }

  function viewCam(now) { // where the eye stands while a trip is chosen
    var t = active(), key = [state.view, state.land, state.view === 'trip' ? t.from + t.to : ''].join();
    if (state.view === 'lands') { viewCam.key = ''; return landsCam(L, state.lon + eye.at(now)); }
    if (viewCam.key !== key || viewCam.of !== L) { viewCam.key = key; viewCam.of = L; viewCam.cam = state.view === 'land' ? landCam(L, state.land) : tripCam(L, t.from, t.to); }
    return viewCam.cam;
  }
  // The names on the turned Earth, each beside its place, with a hairline where it had to step aside.
  function setNames(now, trip, cam, open) {
    var air = E.air, seen = [], line = null, lands = state.view === 'lands', gap = Math.min(80, Math.max(0, now - setNames.last)), loose = false;
    setNames.last = now;
    if (open > 0) {
      if (!E.airCanvas.shown) { var k1 = Math.min(L.wide ? 2 : 1.5, dots1); setNames.from = 0; setNames.to = L.H; E.airCanvas.width = Math.round(L.W * k1); E.airCanvas.height = Math.round(L.H * k1); air.setTransform(k1, 0, 0, k1, 0, 0); }
      if (L.wide) air.clearRect(0, 0, L.W, L.H); else if (setNames.to > setNames.from) air.clearRect(0, setNames.from, L.W, setNames.to - setNames.from);
      setNames.from = L.H; setNames.to = 0;
    } else if (E.airCanvas.shown) E.airCanvas.width = E.airCanvas.height = 0; // only there while a trip is chosen
    visible(E.airCanvas, open > 0);
    names = names.filter(function (o) {
      if (!o.out || (now < o.move.t + o.move.d && open > 0)) return true;
      E.names.removeChild(o.el); return false;
    });
    setNames.loose = false;
    if (open <= 0.45) return; // nothing of it shows yet
    var aimed = lands ? cam : viewCam(now); // cities are set once, for the view that comes
    names.forEach(function (o) {
      if (!o.w) o.w = o.el.offsetWidth || 60;
      var p = see(cam, o.v); o.px = p[0]; o.py = p[1];
      if (o.out) return;
      var q = lands ? p : see(aimed, o.v), b = L.box;
      o.x = q[0]; o.y = q[1];
      o.there = q[2] > 0.2 && q[0] > b[0] + 4 && q[0] < b[2] - 4 && q[1] < b[3] + 4 && q[1] > rimAt(aimed, q[0], 0) + 4;
      if (o.there) seen.push(o);
    });
    if (state.view === 'trip' && names.length) line = wayOf(cam, unit(CITIES[trip.from].lat, CITIES[trip.from].lon), unit(CITIES[trip.to].lat, CITIES[trip.to].lon), road);
    var still1 = !lands && seen.every(function (o) { return o.ox !== null; });
    if (lands) spread(L, cam, seen); else if (!still1) beside(L, aimed, seen, line && wayOf(aimed, unit(CITIES[trip.from].lat, CITIES[trip.from].lon), unit(CITIES[trip.to].lat, CITIES[trip.to].lon), road));
    names.forEach(function (o) {
      var x = o.there && !(still1) ? o.X - o.x : o.tx, y = o.there && !(still1) ? o.Y - o.y : o.ty;
      if (o.there) {
        o.tx = x; o.ty = y;
        if (o.ox === null || still()) { o.ox = x; o.oy = y; }
        var k = 1 - Math.exp(-gap / 60); // while the Earth is dragged, names change sides gently
        o.ox += (x - o.ox) * k; o.oy += (y - o.oy) * k;
        if (Math.abs(x - o.ox) + Math.abs(y - o.oy) > 0.4) loose = true; else { o.ox = x; o.oy = y; }
      }
      if (o.there !== o.was && !o.out) { if (o.was !== undefined && lands) o.move.to(o.there ? 1 : 0, 160, now); else if (!o.there) o.move.set(0); o.was = o.there; }
      var known = o.move.at(now) * part(open, 0.45, 0.9);
      fade(o.el, o.ox === null ? 0 : known);
      if (o.ox === null || known <= 0) return;
      var X = o.px + o.ox, Y = o.py + o.oy, dx = X - o.px, dy = Y - o.py, side = Math.abs(dy) < 24;
      put(o.el, X - o.w / 2, Y - 18);
      var aside = o.land ? Math.abs(dy) > 17 || Math.abs(dx) > o.w / 2 : true;
      if (!aside || (state.view === 'trip' && !o.out)) return;
      air.globalAlpha = known; inked(Math.min(o.py, Y - 13), Math.max(o.py, Y + 13));
      var ex = side ? X - (dx < 0 ? -1 : 1) * o.w / 2 : clamp(o.px, X - o.w / 2 + 12, X + o.w / 2 - 12), ey = side ? Y : Y - (dy < 0 ? -1 : 1) * 13;
      if (Math.hypot(ex - o.px, ey - o.py) > 16) { air.strokeStyle = 'rgba(255,255,255,.55)'; air.lineWidth = 1; air.beginPath(); air.moveTo(o.px, o.py); air.lineTo(ex, ey); air.stroke(); }
      disc(air, [o.px, o.py], o.on ? 5.5 : o.land ? 2.6 : 3.6, '#fff');
      if (o.on) disc(air, [o.px, o.py], 3.2, '#F2B600');
      air.globalAlpha = 1;
    });
    if (state.view === 'lands') { // the end already chosen stays in sight while the other one is looked for
      var rest = CITIES[trip[state.end === 'from' ? 'to' : 'from']], mine = see(cam, unit(rest.lat, rest.lon));
      if (mine[2] > 0.15 && mine[1] > rimAt(cam, mine[0], 0) + 6) { air.globalAlpha = part(open, 0.55, 1); inked(mine[1], mine[1]); disc(air, mine, 7, '#042D49'); disc(air, mine, 5.6, '#fff'); disc(air, mine, 3.2, state.end === 'to' ? '#F2B600' : '#042D49'); air.globalAlpha = 1; }
    }
    if (line) line.points.forEach(function (q) { inked(q[1] - 14, q[1] + 14); });
    if (line) drawTrip(air, line, 0.5, part(open, 0.55, 1) * part(swing.at(now), 0.5, 1), crafts[road ? 1 : 0], road);
    setNames.loose = loose;
    function inked(a, b) { setNames.from = Math.max(0, Math.min(setNames.from, a - 10)); setNames.to = Math.min(L.H, Math.max(setNames.to, b + 10)); }
  }
  // The trip's two names under the ends of its line.
  function ends1(now, away) {
    ['from', 'to'].forEach(function (end) { var el = E.ends[end]; if (!el.wide) el.wide = el.offsetWidth; });
    ['from', 'to'].forEach(function (end, i) {
      var el = E.ends[end], p = over(L, i);
      put(el, clamp(p[0], (L.wide && L.rtl ? L.phone.x + L.phone.w + 10 : 6) + el.wide / 2, (L.wide && !L.rtl ? L.phone.x - 10 : L.W - 6) - el.wide / 2) - el.wide / 2, p[1] + 14);
      fade(el, 1 - away);
    });
  }

  // How long until something moves: 0 is the next frame, Infinity never. Also notes which parts stir.
  function pause(now) {
    var wait = Infinity, i, m;
    function due1(move) { if (move && move.d > 0 && now < move.t + move.d) { wait = Math.min(wait, Math.max(0, move.t - now)); return true; } return false; }
    stirs.sky = false;
    [turn, let_go, fan, swing, eye].forEach(function (one1) { if (due1(one1)) stirs.sky = true; });
    for (i = 0; i < names.length; i += 1) if (due1(names[i].move) || names[i].out) stirs.sky = true;
    if (setNames.loose && names.length) { stirs.sky = true; wait = 0; }
    if (drawn && !drawn.still && (L.wide || state.picking)) { stirs.sky = true; wait = Math.min(wait, Math.max(0, settle - now)); }
    stirs.words = false;
    [cents, headline, total, pulse].forEach(function (one1) { if (due1(one1)) stirs.words = true; });
    stirs.says = stirs.picks = false;
    for (i = 0; i < E.says.length; i += 1) if (due1(E.says[i].move)) stirs.says = true;
    for (i = 0; i < E.checks.length; i += 1) if (due1(E.checks[i].move)) stirs.picks = true;
    due1(hop); due1(slide); if (due1(shut)) stirs.sky = true; if (tug) due1(tug.back);
    if (nextView) wait = Math.min(wait, Math.max(0, nextView.at - now));
    if (still()) return wait;
    if (!(film.seen || film.own)) return wait;
    var here = shown(), step = steps()[film.i], more = running(now), waits = (film.play || film.own) && !state.picking && now < film.hold;
    if (waits) wait = Math.min(wait, film.hold - now);
    if (!more) return wait;
    if (here.name !== showing) return 0;
    if (tug) return wait;
    var own1 = lively(here.name, here.since)[1], whole1 = span(), t = film.t;
    if (own1 === 0 && slow) own1 = 30; // a device that cannot keep up gets every second picture
    wait = Math.min(wait, own1, whole1 - t);
    if (here.since < OPENING && (waits || !film.play && !film.own || state.picking)) wait = Math.min(wait, OPENING - here.since);
    for (i = 0, m = 0; i < step[1].length - 1; i += 1) { m += step[1][i][1]; if (m > t) { wait = Math.min(wait, m - t); break; } }
    if (step[0] === 'carry' && !touched) for (i = 1; i < 3; i += 1) if (!picks[i]) { wait = Math.min(wait, Math.max(0, 501 + i * 750 - t)); break; }
    if (film.play && L.wide) wait = Math.min(wait, Math.max(30, (steps().length - 1) * whole1 / (2 * L.rail.half * dots1))); // the plane goes on by whole dots of the screen, some thirty times a second
    return wait;
  }
  function quiet(now) { // nothing in or around the phone moves for a while
    if (still() || !film.seen || tug || state.picking || stirs.sky || stirs.picks || slide.busy(now)) return false;
    var here = shown();
    return here.name === showing && (!film.play || here.since > 340) && lively(here.name, here.since)[1] > 60;
  }
  function catchUp(now) { // the film's clock, up to now
    var gap = now - last;
    last = now;
    if (gap > due + 250) gap = 16; // the page was asleep
    if (flows && gap > 0) advance(gap, now);
    flows = running(now);
  }
  function tick(now) {
    frame = 0;
    if (!E) return;
    if (tight) { pace = pace * 0.9 + Math.min(now - last, 60) * 0.1; slow = pace > (slow ? 21 : 29); } // frames missed again and again
    try { goOn(now); catchUp(now); render(now); flows = running(now); plan(now); } catch (error) { plain(error); }
  }
  function plan(now) {
    if (document.hidden) return;
    var wait = pause(now);
    due = wait < Infinity ? wait : 0; tight = wait < 1;
    if (quiet(now)) makeReady(now);
    if (wait === Infinity) return;
    if (wait < 20) frame = window.requestAnimationFrame(tick);
    else later = window.setTimeout(function () { later = 0; if (!frame && E && !document.hidden) frame = window.requestAnimationFrame(tick); }, wait - 12);
  }
  function wake() {
    news = true;
    if (later) { window.clearTimeout(later); later = 0; }
    if (!frame && E && !document.hidden) frame = window.requestAnimationFrame(tick);
  }

  // Setting up -------------------------------------------------------------------------------
  function measure(again) {
    if (!E) return;
    var W = E.stage.clientWidth, fit = E.fit.offsetHeight || window.innerHeight, rtl = lang === 'ar', inner = window.innerHeight;
    if (!again && L && L.W === W && L.fit === fit && L.rtl === rtl && (L.wide || !state.picking || L.H === inner)) { look(); if (inner1 !== inner) keepWatch(); return; }
    drop();
    // The countries' names take one row, or two or three on a computer, where no finger pushes a row along.
    var size1 = layout(W, fit, rtl);
    if (state.picking && L && L.wide !== size1.wide) { choose(false, clockNow()); fan.set(0); shut.set(1); names.forEach(function (o) { E.names.removeChild(o.el); }); names = []; }
    root.classList.toggle('wide', size1.wide); root.classList.toggle('hand', !size1.wide); root.classList.toggle('rows', size1.wide && size1.side[1] - size1.side[0] > 540);
    root.style.setProperty('--left', size1.side[0].toFixed(1) + 'px'); root.style.setProperty('--room', (size1.side[1] - size1.side[0]).toFixed(1) + 'px');
    arrange(!size1.wide);
    L = size1.wide ? layout(W, fit, rtl, E.row.offsetHeight) : layout(W, fit, rtl, 44, inner, E.earth.offsetHeight);
    dots1 = window.devicePixelRatio || 1;
    E.airCanvas.shown = E.dotsCanvas.shown = E.fineCanvas.shown = null; // each gets its size when it is needed
    dotSize = clamp(L.rest.r / 367 * 2.2, 2.2, 2.7);
    var pitch = clamp(3.7 / L.rest.r / RAD, 0.27, 0.6);
    if (!land || Math.abs(land.pitch - pitch) > 0.03) { land = patches(pitch); land.pitch = pitch; }
    var vars = { u: L.u.toFixed(4) + 'px', tall: L.tall.toFixed(1), high: L.H + 'px', open: L.rim + 'px', enough: L.enough + 'px', bar: L.bar + 'px', rows: L.rows + 'px' };
    if (L.wide) { vars.earth = L.rest.cy - L.rest.r + 'px'; vars.em = L.em.toFixed(1) + 'px'; vars.pad = L.pad.toFixed(1) + 'px'; vars.px = L.price.x.toFixed(1) + 'px'; vars.py = L.price.y.toFixed(1) + 'px'; vars.k = L.k.toFixed(3); vars.words = L.words.toFixed(1) + 'px'; vars.side = L.gutter.toFixed(1) + 'px'; vars.gone = (L.phone.w + L.gutter).toFixed(1) + 'px'; }
    else { vars.goal = L.goal + 'px'; vars.film = L.film + 'px'; vars.rim = Math.max(20, L.phone.x + 8).toFixed(1) + 'px'; vars.name = L.name + 'px'; vars.says = Math.min(32, (W - 2 * Math.max(20, L.phone.x + 8) - 50) * 0.0767).toFixed(1) + 'px'; } // the longest title fits beside the pause
    for (var name in vars) root.style.setProperty('--' + name, vars[name]);
    root.classList.toggle('slim', !!L.slim); root.classList.toggle('beside', !!L.beside);
    drawn = drawnBall = null; fromCam = null; turn.set(1); lastPick = swingFrom = null; swing.set(1); ran = null; seasoned = '';
    if (L.wide) measureWide(W); else measureHand(W);
    if (state.picking) names.forEach(function (o) { o.ox = null; });
    unmeasure();
    look(); keepWatch(); wake(); foresee();
    if (!L.wide && land.foreseen === 2) season();
  }
  function measureWide(W) {
    var dpr = Math.min(2, dots1);
    E.ballCanvas.of = ''; visible(E.fineCanvas, false); E.fineCanvas.width = E.fineCanvas.height = E.backCanvas.width = E.backCanvas.height = 0;
    E.ballCanvas.width = Math.round(W * dpr); E.ballCanvas.height = Math.round(L.H * dpr);
    E.ball.setTransform(dpr, 0, 0, dpr, 0, 0);
    // The line's two pictures are no bigger than the line.
    var y0 = Math.floor(L.rail.top - L.rail.lift) - 6, high = Math.ceil(over(L, 0)[1]) + 6 - y0;
    [E.todo, E.done].forEach(function (el, i) {
      var svg = i ? E.doneSvg : E.svg;
      el.setAttribute('d', L.rail.path);
      svg.setAttribute('viewBox', '0 ' + y0 + ' ' + W + ' ' + high); svg.setAttribute('width', W); svg.setAttribute('height', high);
    });
    E.svg.style.top = E.cut.style.top = y0 + 'px'; E.cut.style.height = high + 'px';
    E.stops.forEach(function (el, i) { var p = over(L, i / (E.stops.length - 1)); put(el, Math.round(p[0]) - 22, p[1] - 22); });
    var p1 = over(L, 1);
    put(E.arrival, p1[0] - 16, p1[1] - 16);
    put(E.swap, L.rest.cx - 22, p1[1] + 8);
  }
  function measureHand(W) {
    var F = L.flight, el = E.flight, s = L.rtl ? -1 : 1, k = Math.min(1.5, dots1), x0 = L.rtl ? F.x1 : F.x0, x1 = L.rtl ? F.x0 : F.x1;
    put(E.phone, L.phone.x, L.phone.y);
    E.backCanvas.width = Math.round(W * k); E.backCanvas.height = Math.round(L.H * k); E.back.setTransform(k, 0, 0, k, 0, 0);
    // The line, dotted; over it a box that begins at the first city, and in it the plane with its yellow line
    // behind it, on the top of the circle: turned around the circle's middle, it flies.
    var high = Math.ceil(F.y - F.top) + 30, back = Math.min(2 * F.a, 1.5), wide = Math.ceil(F.r * Math.sin(back)) + 20, deep = Math.ceil(F.r * (1 - Math.cos(back))) + 20;
    el.way.setAttribute('viewBox', '0 ' + (F.top - 20) + ' ' + W + ' ' + high); el.way.setAttribute('width', W); el.way.setAttribute('height', high); el.way.style.top = F.top - 20 + 'px';
    write(el.way, '<path d="M' + F.x0.toFixed(1) + ' ' + F.y.toFixed(1) + 'A' + F.r.toFixed(1) + ' ' + F.r.toFixed(1) + ' 0 0 1 ' + F.x1.toFixed(1) + ' ' + F.y.toFixed(1) + '" fill="none" stroke="#7C8894" stroke-width="2" stroke-linecap="round" stroke-dasharray="2.6 6"/>');
    write(el.ends, spot1(x0, '#F2B600') + spot1(x1, '#042D49'));
    el.ends.setAttribute('viewBox', '0 ' + (F.y - 12) + ' ' + W + ' 24'); el.ends.setAttribute('width', W); el.ends.setAttribute('height', 24); el.ends.style.top = F.y - 12 + 'px';
    var box = el.box.style, fly = el.fly.style, left = L.rtl ? 0 : F.x0;
    box.top = F.top - 20 + 'px'; box.left = left.toFixed(1) + 'px'; box.width = (L.rtl ? F.x1 : W - F.x0).toFixed(1) + 'px'; box.height = high + 'px';
    var x = W / 2 - left - (L.rtl ? 20 : wide - 20) ;
    fly.left = x.toFixed(1) + 'px'; fly.top = 0; fly.width = wide + 'px'; fly.height = deep + 'px';
    fly.transformOrigin = (L.rtl ? 20 : wide - 20) + 'px ' + (F.r + 20).toFixed(1) + 'px';
    el.trail.setAttribute('viewBox', (L.rtl ? -20 : 20 - wide) + ' -20 ' + wide + ' ' + deep); el.trail.setAttribute('width', wide); el.trail.setAttribute('height', deep);
    write(el.trail, '<path d="M0 0A' + F.r.toFixed(1) + ' ' + F.r.toFixed(1) + ' 0 0 ' + (L.rtl ? 1 : 0) + ' ' + (-s * F.r * Math.sin(back)).toFixed(1) + ' ' + (F.r * (1 - Math.cos(back))).toFixed(1) + '" fill="none" stroke="#F2B600" stroke-width="4" stroke-linecap="round"/>');
    var c = el.craft.style; c.left = (L.rtl ? 3 : wide - 37) + 'px'; c.top = '3px';
    ['from', 'to'].forEach(function (end, i) { // each name under its own end
      var at = E.at[end].style, first1 = (i === 0) !== L.rtl;
      at.top = F.y + 14 + 'px'; at.left = first1 ? F.x0 - 14 + 'px' : 'auto'; at.right = first1 ? 'auto' : F.x0 - 14 + 'px';
    });
    takeOff();
    function spot1(x, color) { return '<g transform="translate(' + x.toFixed(1) + ' ' + F.y.toFixed(1) + ')"><circle r="8.6" fill="#042D49"/><circle r="6.9" fill="#fff"/><circle r="4" fill="' + color + '"/></g>'; }
  }
  // The same parts, in the order a phone reads them: the words, their button and the Earth; the two sides, the
  // steps and the app; the trip, its weight and its price. The sheet lies at the end of the page.
  function arrange(hand) {
    if (E.arranged === hand) return;
    var held = document.activeElement, moved = E.moved = E.moved || [];
    function move(el, into, before1) { moved.push([el, el.parentNode, el.nextSibling]); into.insertBefore(el, before1 || null); }
    if (hand) {
      move(E.how, E.hello); move(E.earth, E.hello);
      move(E.which, E.film, E.film.firstChild);
      move(E.ends.from, E.route); move(E.swap, E.route); move(E.ends.to, E.route);
      move(E.sum, E.price, E.note); move(E.price, E.stage);
      move(E.said, E.main); move(E.open, E.main);
    } else while (moved.length) { var back = moved.pop(); back[1].insertBefore(back[0], back[2]); }
    E.arranged = hand;
    // What the other layout wrote on them goes.
    [E.hello, E.price, E.ends.from, E.ends.to, E.swap, E.rail, E.play, E.picker, E.phone].concat(E.stops, E.fills).forEach(function (el) { el.style.opacity = el.style.visibility = el.style.transform = ''; el.fade = el.putX = el.how = undefined; el.looks = ''; });
    E.named = false; rail.i = rail.looks = undefined;
    if (held && held !== document.body && held.focus && document.activeElement !== held) held.focus({ preventScroll: true });
  }
  // A long city name takes smaller type on a narrow phone, never an ellipsis.
  function fitName(end) {
    var el = one('span', E.ends[end]);
    el.style.fontSize = '';
    if (L && !L.wide && el.scrollWidth > el.clientWidth) el.style.fontSize = Math.floor(parseFloat(window.getComputedStyle(el).fontSize) * el.clientWidth / el.scrollWidth) + 'px';
  }
  function unmeasure() { E.ends.from.wide = E.ends.to.wide = 0; fitName('from'); fitName('to'); names.forEach(function (o) { o.w = 0; o.ox = null; }); E.named = false; }

  function mount() {
    var glass = one('.glass');
    E = {
      stage: one('#stage'), main: one('main'), open: one('.open'), earth: one('.earth'), flight: one('.flight'), at: { from: one('.at-from'), to: one('.at-to') }, which: one('.which'), route: one('.route'), sum: one('.sum'), note: one('.note'), weigh: one('.weigh'), backCanvas: one('.back2'), fineCanvas: one('.fine'), fills: all('.stop i'), fit: one('.fit'), film: one('#film'), sky: one('#sky'), hello: one('.hello'), title: one('.hello h1'), line: one('.hello .line'), scenes: one('.scenes'), scene: {}, phone: one('#phone'), said: one('#said'),
      ballCanvas: one('.ball'), airCanvas: one('.air'), dotsCanvas: one('.dots'), ends: { from: one('.town-from'), to: one('.town-to') }, picks: { from: one('.pick-from'), to: one('.pick-to') }, picker: one('.picker'), row: one('.lands'), lands: all('.lands button'), names: one('.names'), cost: one('.cost'), says: all('.say'), screens: all('.screen'), screen: {}, place: document.createElement('div'), swap: one('.swap'), play: one('.play'),
      rail: one('.rail'), svg: one('.rail svg'), todo: one('.todo'), done: one('.did'), doneSvg: one('.cut svg'), cut: one('.rail .cut'), cutIn: one('.rail .cut div'), craft: one('.craft'), craftIn: one('.craft svg'), arrival: one('.arrival'), stops: all('.stop'),
      price: one('#price'), amount: one('.amount'), payLabel: one('.sum span'), how: one('.how'), trip: one('.trip'), enough: one('.enough'), kg: one('#kg'), kgSaid: one('.kg'), mode: all('[name=mode]'), total: one('.total'), rows: all('.c-row')
    };
    all('.scene').forEach(function (el) { var name = el.id.slice(2); E.scene[name] = el; one('.say', el).scene = name; });
    E.screens.forEach(function (el) { el.shows = el.getAttribute('data-s'); E.screen[el.shows] = el; glass.appendChild(el); });
    [['way', '.way'], ['ends', '.spots'], ['box', '.lane'], ['fly', '.fly'], ['trail', '.trail'], ['craft', '.jet']].forEach(function (p) { E.flight[p[0]] = one(p[1], E.flight); });
    E.place.className = 'place'; E.film.appendChild(E.place); // where the phone stands, for the browser to watch
    E.words = all('.scenes [data-t], .screen [data-t]'); E.photos = all('[data-photo]'); E.heads = all('.heads .t30');
    [E.sky, E.phone].forEach(function (el) { el.addEventListener('click', function () { /* Safari on a phone sends taps on a plain box only when it listens itself */ }); });
    E.ball = E.ballCanvas.getContext('2d'); E.air = E.airCanvas.getContext('2d'); E.dots = E.dotsCanvas.getContext('2d'); E.back = E.backCanvas.getContext('2d'); E.fine = E.fineCanvas.getContext('2d');
    var parts = E.parts = {};
    all('[data-part]').forEach(function (el) { parts[el.getAttribute('data-part')] = el; });
    parts.greens = all('.s-code .tiles u'); parts.typed = all('.s-type .tiles b');
    ['sky1', 'sky2'].forEach(function (name) { var svg = parts[name]; parts[name] = { plane: one('.plane', svg), cut: one('.cut', svg), inner: one('.cut div', svg), ring: one('.ring', svg), tick: one('.tick', svg) }; });
    E.checks = E.rows.map(function (row, i) { return { on: one('.picked', row), off: one('.flip.i22', row), move: new Move(picks[i] ? 1 : 0) }; });
    crafts = [new Path2D(PLANE), new Path2D(CAR)];
    hush = 1; // the first amount stands at once
    side();
    tell(clockNow());
    measure();
  }

  function listen(type, f) { document.addEventListener(type, function (event) { if (E) { catchUp(clockNow()); f(event); } }); }
  function start() {
    lang = root.lang;
    mount();
    if (L.wide) film.more = 2500;
    if (!window.IntersectionObserver) window.addEventListener('scroll', look, { passive: true });
    window.addEventListener('resize', function () { measure(); });
    window.addEventListener('popstate', function () { if (E) { catchUp(clockNow()); follow(); } });
    window.addEventListener('pageshow', function () { look(); wake(); });
    document.addEventListener('visibilitychange', function () { // the time away does not count
      if (document.hidden) { catchUp(clockNow()); flows = false; if (later) { window.clearTimeout(later); later = 0; } } else { last = clockNow(); wake(); }
    });
    if (document.fonts && document.fonts.ready) {
      var fresh = function () { if (!E) return; unmeasure(); refit(); look(); wake(); }; // names are measured again in their own type, Arabic's included
      document.fonts.ready.then(fresh);
      if (document.fonts.addEventListener) document.fonts.addEventListener('loadingdone', fresh);
    }

    // One finger: across the Earth brings the next trip, or turns it under the finger while a city is
    // chosen; across the phone goes to the next step; up and down is always the page's.
    var down = null, moved = false;
    listen('pointerdown', function (event) {
      moved = false;
      if (event.isPrimary === false || event.button > 0) return;
      var on = event.target.closest('#sky') || (event.target.closest('.names') && E.sky) || event.target.closest('#phone');
      down = on ? { x: event.clientX, y: event.clientY, id: event.pointerId, el: on, on: false, at: 0, speed: 0, last: event.clientX, time: clockNow(), since: clockNow() } : null;
    });
    listen('pointermove', function (event) {
      if (!down || event.pointerId !== down.id) return;
      if (event.pointerType === 'mouse' && event.buttons === 0) { lift(event); return; } // let go outside the window
      var dx = event.clientX - down.x;
      if (!down.on && Math.abs(dx) > 9 && Math.abs(dx) > Math.abs(event.clientY - down.y)) {
        down.on = moved = true;
        down.el.classList.add('turning');
        if (down.el.setPointerCapture) try { down.el.setPointerCapture(down.id); } catch (e) { /* already gone */ }
      }
      if (down.on && down.el === E.phone && !L.wide) { pull(dx, clockNow()); return; }
      if (!down.on || down.el !== E.sky) return;
      if (state.picking) {
        var now = clockNow(), turned1 = event.clientX - down.last;
        if (state.view !== 'lands') { var c = lastPick || viewCam(now); face('lands', now, '', c.lon); }
        state.lon -= degrees(turned1); eye.set(0);
        down.speed = mix(down.speed, turned1 / Math.max(4, now - down.time), 0.5); down.last = event.clientX; down.time = now;
      } else drag = dx * 0.6;
      wake();
    });
    function degrees(px) { return px / (L.lands.r * 0.76) / RAD; } // the ground under the finger stays under it
    function lift(event) {
      if (!down || event.pointerId !== down.id) return;
      var dx = event.clientX - down.x, was = down, now = clockNow(), on = dx < 0 ? 1 : -1;
      down = null;
      if (!was.on) return;
      was.el.classList.remove('turning');
      var far = Math.abs(dx) > 44 && event.type === 'pointerup';
      if (was.el !== E.sky) { if (tug) release(far || Math.abs(dx) > 24 && now - was.since < 260 && event.type === 'pointerup', now); else if (far) step(L.rtl ? -on : on, now); return; }
      if (state.picking) { // it runs on a little
        var stands = state.lon, runs = now - was.time < 60 && !still() ? clamp(degrees(was.speed * 110), -22, 22) : 0;
        state.lon = ashore(stands - runs, on);
        eye.set(stands - state.lon).to(0, clamp(360 + Math.abs(stands - state.lon) * 12, 420, 1000), now);
        wake(); return;
      }
      let_go.set(drag).to(0, 320, now); drag = 0;
      if (far) activate((state.at + on + trips.length) % trips.length, now);
      wake();
    }
    function ashore(lon, way) { // never left over an empty sea: on to the next countries, the way it was pushed
      var shores = [[-262, -248], [-104, -88], [-8, 55], [98, 112], [256, 272]], best = null;
      lon = ((lon + 540) % 360) - 180;
      shores.forEach(function (s) {
        var to = clamp(lon, s[0], s[1]), far = Math.abs(to - lon) * ((to - lon) * way < 0 ? 4 : 1);
        if (!best || far < best[0]) best = [far, to];
      });
      return state.lon + ((best[1] - state.lon + 540) % 360) - 180;
    }
    listen('pointerup', lift);
    listen('pointercancel', lift);
    function step(by, now) { own(clamp(film.i + by, 0, steps().length), now); }

    listen('click', function (event) {
      var now = clockNow(), el = event.target, hit;
      if (moved && (el.closest('#sky') || el.closest('#phone'))) { moved = false; return; }
      if ((hit = el.closest('.town'))) {
        choose(true, now, hit.classList.contains('town-to') ? 'to' : 'from');
        if (event.detail === 0) into(E.lands); // opened from the keyboard
      } else if ((hit = el.closest('.trip'))) {
        choose(true, now, 'from');
        if (event.detail === 0) into(E.lands);
      } else if (el.closest('.enough')) {
        choose(false, now);
        if (event.detail === 0 && L.wide) { E.hello.style.visibility = ''; E.trip.focus({ preventScroll: true }); }
      } else if (el.closest('.swap')) {
        swap(now);
      } else if ((hit = el.closest('.pick'))) {
        toEnd(hit.classList.contains('pick-to') ? 'to' : 'from', now);
      } else if ((hit = el.closest('.lands button'))) {
        toLand(hit.getAttribute('data-land'), now);
        if (event.detail === 0) into(cityNames());
      } else if (state.picking && (el.closest('#sky') || el.closest('.names'))) {
        var box = (L.wide ? E.film : E.open).getBoundingClientRect(), o = el.closest('.names .name') && names.filter(function (q) { return q.el === el.closest('.name'); })[0];
        if (!o || o.out) o = near(event.clientX - box.left, event.clientY - box.top);
        if (!o) { if (state.view !== 'lands') face('lands', now, '', viewCam(now).lon); }
        else if (o.land) toLand(o.key, now);
        else if (state.view === 'trip') { state.end = o.key === active().from ? 'from' : 'to'; toLand(CITIES[o.key].land, now); }
        else { toCity(o.key, now); if (event.detail === 0 && nextView) nextView.keys = true; }
      } else if (el.closest('#sky')) {
        choose(true, now, 'from');
      } else if ((hit = el.closest('.stop'))) {
        own(E.stops.indexOf(hit), now);
      } else if (el.closest('.play')) {
        toggle(now);
        if (!film.seen) goThere();
      } else if (el.closest('.how')) {
        event.preventDefault(); play(0, now); goThere();
      } else if ((hit = el.closest('.c-row'))) {
        var n = E.rows.indexOf(hit);
        touched = true; picks[n] = !picks[n];
        if (film.play) { film.play = false; film.own = true; }
        count(now); wake();
      } else if (el.closest('#phone')) {
        var glass = E.phone.getBoundingClientRect(), back = (event.clientX - glass.left) / (glass.width || 1) < 0.3;
        step((L.rtl ? !back && (event.clientX - glass.left) / (glass.width || 1) > 0.7 : back) ? -1 : 1, now);
      } else if (state.picking && !el.closest('.picker') && !el.closest('.which')) {
        choose(false, now);
      }
    });
    function near(x, y) { // a finger beside a name, or beside a dot, still means that place
      var best = null, far = 30;
      names.forEach(function (o) {
        if (o.out || !o.there || o.ox === null) return;
        var dx = Math.max(0, Math.abs(o.px + o.ox - x) - o.w / 2), d = Math.min(Math.hypot(dx, o.py + o.oy - y), Math.hypot(o.px - x, o.py - y));
        if (d < far) { far = d; best = o; }
      });
      return best;
    }
    function cityNames() { return names.filter(function (o) { return !o.out && !o.land; }).map(function (o) { return o.el; }); }
    function into(list) { // the keyboard goes on with the choice shown
      list.concat().reverse().sort(function (a, b) { return tab(a) - tab(b); }).slice(-1).forEach(function (el) { E.picker.style.visibility = E.names.style.visibility = el.style.visibility = ''; el.fade = ''; el.focus({ preventScroll: true }); });
      function tab(el) { return el.getAttribute('tabindex') === '0' ? 1 : 0; }
    }
    listen('focusin', function (event) { // someone is in the list: it stays
      if (film.play && event.target.closest('#phone')) { film.play = false; film.own = true; wake(); }
    });
    listen('input', function (event) { if (event.target.id === 'kg') setWeight(Number(event.target.value), clockNow()); });
    listen('change', function (event) { if (event.target.name === 'mode') setMode(event.target.value, clockNow()); });
    listen('keydown', function (event) {
      var el = event.target, now = clockNow(), held = el.closest && (el.closest('.lands button') || el.closest('button.name')), move = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key];
      if (event.key === 'Escape' && state.picking) { choose(false, now); if (L.wide) { E.hello.style.visibility = ''; E.trip.focus({ preventScroll: true }); } }
      if (!move || event.altKey || event.ctrlKey || event.metaKey || (el.closest && (el.closest('input') || el.closest('.end')))) return;
      if (held) { // the row runs west to east in every language, like the Earth
        event.preventDefault();
        var line = el.closest('.lands') ? E.lands : cityNames(), next = line[(line.indexOf(held) + move + line.length) % line.length];
        if (el.closest('.lands')) toLand(next.getAttribute('data-land'), now); else toCity(next.getAttribute('data-city'), now, true);
        next.style.visibility = ''; next.fade = ''; next.focus({ preventScroll: true });
      } else if (state.picking) {
        return;
      } else if (/Left|Right/.test(event.key) && (film.seen || el.closest && el.closest('.stop'))) { // up and down stay the page's
        event.preventDefault();
        if (L.rtl) move = -move;
        var stood = el.closest && el.closest('.stop');
        step(move, now);
        if (stood) E.stops[film.i].focus({ preventScroll: true });
      }
    });
    follow(); // the page was left, or read again, with the sheet open
  }

  // If anything here fails, the page stands as it was served: the app's screens in a row.
  function plain(error) {
    var main = one('main');
    all('[inert]').forEach(function (el) { el.removeAttribute('inert'); });
    E = null;
    if (main && whole) main.innerHTML = whole;
    ['js', 'up', 'hand', 'wide', 'rows', 'slim', 'beside', 'picking', 'travel'].forEach(function (name) { root.classList.remove(name); });
    root.style.setProperty('--u', '.9px'); root.style.setProperty('--tall', '780');
    if (window.console) window.console.error(error);
  }
  var whole = '';
  function ready() {
    try { whole = one('main').innerHTML; start(); } catch (error) { plain(error); }
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', ready);
  else ready();
})();
