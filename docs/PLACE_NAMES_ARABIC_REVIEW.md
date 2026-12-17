# Place names waiting for a native Arabic review

R3F decision (2026-12-04): a European town, region, autonomous community or
state without a checked Arabic name shows its official spelling to an Arabic
reader and goes on this list. The catalogue never invents a translation.

To fill a row in, add the Arabic name to the matching entry in
`tools/geography/place_names_2026.json` (the `ar` key of the row with the same
`source`/`source_id`, or the same `iata` for an airport), regenerate the
manifest with `--patch-manifest`, and update `REVIEWED_MANIFEST_SHA256` in
`apps/locations/tests/test_geography_release_data.py`.

Generated from `backend/monolith/apps/locations/data/geography_manifest_2026.json.gz`
on 2026-12-04. Counts: 41 cities, 5 French regions, 8 Spanish autonomous
communities, 9 German states.

## Cities served by an airport

| Official name | Country | Served airports |
|---|---|---|
| Baltrum | DE | BMR |
| Borkum, Stadt | DE | BMK |
| Emden, Stadt | DE | EME |
| Friedrichshafen, Stadt | DE | FDH |
| Helgoland | DE | HGL |
| Juist, Inselgemeinde | DE | JUI |
| Lautzenhausen | DE | HHN |
| Memmingen | DE | FMM |
| Norden, Stadt | DE | NOD |
| Norderney, Stadt | DE | NRD |
| Oesterdeichstrich | DE | HEI |
| Sylt | DE | GWT |
| Wangerland | DE |  |
| Wangerooge, Nordseebad | DE | AGE |
| Weeze | DE | NRN |
| Wurster Nordseeküste | DE | FCN |
| Zirchow | DE | HDF |
| Arrecife | ES | ACE |
| Granadilla de Abona | ES | TFS |
| Puerto del Rosario | ES | FUE |
| Reus | ES | REU |
| San Cristóbal de La Laguna | ES | TFN |
| San Sebastián de la Gomera | ES | GMZ |
| Santa Cruz de la Palma | ES | SPC |
| Seu d'Urgell, La | ES | LEU |
| Valverde | ES | VDE |
| Aurillac | FR | AUR |
| Bergerac | FR | EGC |
| Brive-la-Gaillarde | FR | BVE |
| Caen | FR | CFR |
| Calvi | FR | CLY |
| Castres | FR | DCM |
| Châlons-en-Champagne | FR | XCR |
| Deauville | FR | DOL |
| Dole | FR | DLE |
| Figari | FR | FSC |
| Le Puy-en-Velay | FR | LPY |
| Ouessant | FR | OUI |
| Rodez | FR | RDZ |
| Saint-Tropez | FR | LTT |
| Tarbes | FR | LDE |

## French regions

| Official name | Country |
|---|---|
| Guadeloupe | FR |
| Guyane | FR |
| La Réunion | FR |
| Martinique | FR |
| Mayotte | FR |

## Spanish autonomous communities

| Official name | Country |
|---|---|
| Aragón | ES |
| Cantabria | ES |
| Castilla y León | ES |
| Castilla-La Mancha | ES |
| Comunidad Foral de Navarra | ES |
| Extremadura | ES |
| La Rioja | ES |
| Principado de Asturias | ES |

## German states

| Official name | Country |
|---|---|
| Brandenburg | DE |
| Bremen | DE |
| Mecklenburg-Vorpommern | DE |
| Rheinland-Pfalz | DE |
| Saarland | DE |
| Sachsen | DE |
| Sachsen-Anhalt | DE |
| Schleswig-Holstein | DE |
| Thüringen | DE |

## New countries: towns served by an airport (2026-12-15)

The eleven new countries' names live in `tools/geography/new_country_names_2026.json`
(same format; fill a row there, not in `place_names_2026.json`). Every region there has an
Arabic name, read by hand rather than by a native speaker, so they are worth a native check too.
These 320 towns are served by an airport and still read in their official spelling
(GB 15, PT 10, TR 10, CN 170, CA 65, US 50). 689 of the new countries' airports have no French or Arabic name either; they read as
their official name with the IATA code. Smaller towns without an airport are not listed.

| Official name | Country | Served airports |
|---|---|---|
| Barra | GB | BRR |
| Campbeltown | GB | CAL |
| Grimsby | GB | HUY |
| Isle of Islay | GB | ILY |
| Isle of North Uist | GB | BEB |
| Kirkwall | GB | KOI |
| Lerwick | GB | LSI, LWK |
| Newquay | GB | NQY |
| Oban | GB | OBN |
| Penzance | GB | LEQ |
| Prestwick | GB | PIK |
| Southend-on-Sea | GB | SEN |
| St Mary's | GB | ISC |
| Stornoway | GB | SYY |
| Wick | GB | WIC |
| Bragança | PT | BGC |
| Cascais | PT | CAT |
| Funchal | PT | FNC |
| Horta | PT | HOR, PIX |
| Portimão | PT | PRM |
| Praia da Vitória | PT | TER |
| Santa Cruz da Graciosa | PT | GRW |
| Santa Cruz das Flores | PT | CVU, FLW |
| Velas | PT | SJZ |
| Vila Baleira | PT | PXO |
| Altıntaş | TR | KZR |
| Dalaman | TR | DLM |
| Gazipaşa | TR | GZP |
| Muş | TR | MSR |
| Tokat | TR | TJK |
| Trabzon | TR | TZX |
| Yenişehir | TR | YEI |
| Zonguldak | TR | ONQ |
| Çorlu | TR | TEQ |
| Şırnak | TR | NKT |
| Ankang | CN | AKA |
| Anqing | CN | AQG |
| Anshan | CN | AOG |
| Baicheng | CN | DBC |
| Baise | CN | AEB |
| Baoshan | CN | BSD |
| Bayan Hot | CN | AXF |
| Bazhong | CN | BZX |
| Beihai | CN | BHY |
| Bengbu | CN | BFY |
| Bijie | CN | BFJ |
| Bole | CN | BPL |
| Burqin | CN | KJI |
| Changde | CN | CGD |
| Changzhi | CN | CIH |
| Chaoyang | CN | CHG |
| Chengde | CN | CDE |
| Chengxian Chengguanzhen | CN | LNL |
| Chenzhou | CN | HCZ |
| Chifeng | CN | CIF |
| Chizhou | CN | JUH |
| Dachang Shandao | CN | CNI |
| Dali | CN | DLU |
| Dandong | CN | DDG |
| Daocheng | CN | DCY |
| Daxing | CN | NLH |
| Dazhou | CN | DAX, DZH |
| Delingha | CN | HXD |
| Dongying | CN | DOY |
| Ehen Hudag | CN | RHT |
| Enshi | CN | ENH |
| Erenhot | CN | ERL |
| Erong | CN | DXJ |
| Ezhou | CN | EHU |
| Fuyang | CN | FUG |
| Fuyuan | CN | FYJ |
| Fuyun | CN | FYN |
| Ganzhou | CN | KOW |
| Ganzi | CN | GZG |
| Gar | CN | NGQ |
| Golmud | CN | GOQ |
| Guangyuan | CN | GYS |
| Gujangbagh | CN | HTN |
| Guyuan | CN | GYU |
| Hailar | CN | HLD |
| Hami | CN | HMI |
| Hanzhong | CN | HZG |
| Hechi | CN | HCJ |
| Heihe | CN | HEK |
| Hengyang | CN | HNY |
| Heze | CN | HZA |
| Huai'an | CN | HIA |
| Huaihua | CN | HJJ |
| Huangshan | CN | TXN |
| Huatugou | CN | HTT |
| Jiagedaqi | CN | JGD |
| Jiamusi | CN | JMU |
| Jiaxing | CN | JNH |
| Jiayuguan | CN | JGN |
| Jieyang | CN | SWA |
| Jinchang | CN | JIC |
| Jingdezhen | CN | JDZ |
| Jinghong | CN | JHG |
| Jingzhou | CN | SHS |
| Jining | CN | JNG |
| Jinshanlu | CN | AAT |
| Jinzhou | CN | JNZ |
| Jin’an | CN | JZH |
| Jiujiang | CN | JIU |
| Ji’an | CN | JGS |
| Kaili | CN | KJH |
| Kangding | CN | KGT |
| Labuleng | CN | GXH |
| Langzhong | CN | LZG |
| Leshan | CN | LSG |
| Liancheng | CN | LCX |
| Lianyungang | CN | LYG |
| Lincang | CN | LNJ |
| Linfen | CN | LFQ |
| Linyi | CN | LYI |
| Liping | CN | HZH |
| Luzhou | CN | LZO |
| Lüliang | CN | LLV |
| Mangshi | CN | LUM |
| Manzhouli | CN | NZH |
| Maqin County | CN | GMQ |
| Meizhou | CN | MXZ |
| Mengdong | CN | CWJ |
| Menglang | CN | JMJ |
| Mohe | CN | OHE |
| Mositai | CN | HUO |
| Mudanjiang | CN | MDG |
| Mugala | CN | YTW |
| Nanchong | CN | NAO |
| Nanyang | CN | NNY |
| Nianbo | CN | XNN |
| Nyingchi | CN | LZY |
| Panzhihua | CN | PZI |
| Pu'er | CN | SYM |
| Qianjiang | CN | JIQ |
| Qiemo | CN | IQM |
| Qilian | CN | HBQ |
| Qingyang | CN | IQN |
| Qionghai | CN | BAR |
| Rikaze | CN | RKZ |
| Rizhao | CN | RIZ |
| Ruoqiang | CN | RQA |
| Sanming | CN | SQJ |
| Shache | CN | QSZ |
| Shangrao | CN | SQD |
| Shangri-La | CN | DIG |
| Shaoguan | CN | HSC |
| Shihezi | CN | SHF |
| Shiyan | CN | WDS |
| Shuozhou | CN | SZH |
| Songbai | CN | HPG |
| Songjianghe | CN | NBS |
| Tacheng | CN | TCG |
| Taizhou | CN | HYN |
| Tashqorghan | CN | HQL |
| Tengyue | CN | TCZ |
| Tianshui | CN | THQ |
| Tonghua | CN | TNH |
| Tongliao | CN | TGO |
| Tongren | CN | TEN |
| Tumxuk | CN | TWC |
| Turpan | CN | TLQ |
| Ulanqab | CN | UCB |
| Wanzhou | CN | WXN |
| Wenquan | CN | YIE |
| Wenshan City | CN | WNH |
| Wudalianchi | CN | DTU |
| Wugang | CN | WGN |
| Wuhai | CN | WUA |
| Wuhu | CN | WHA |
| Wulong | CN | CQW |
| Wushan | CN | WSK |
| Wuyishan | CN | WUS |
| Wuzhou | CN | WUZ |
| Xiangyang | CN | XFN |
| Xichang | CN | XIC |
| Xilinhot | CN | XIL |
| Xincheng | CN | KCA |
| Xingyi | CN | ACX |
| Xinyuan | CN | NLT |
| Xinzhou | CN | WUT |
| Xuzhou | CN | XUZ |
| Yancheng | CN | YNZ |
| Yibin | CN | YBP |
| Yichun | CN | YIC |
| Yichun | CN | LDS |
| Yingkou | CN | YKH |
| Yining | CN | YIN |
| Yiwu | CN | YIW |
| Yongzhou | CN | LLF |
| Yueyang | CN | YYA |
| Yulin | CN | YLX |
| Yulinshi | CN | UYN |
| Yuncheng | CN | YCU |
| Yushu | CN | YUS |
| Zaozhuang | CN | ZZH |
| Zhalantun | CN | NZL |
| Zhangjiakou | CN | ZQZ |
| Zhangye | CN | YZY |
| Zhaosu | CN | ZFL |
| Zhaotong | CN | ZAT |
| Zhongwei | CN | ZHY |
| Zhoushan | CN | HSN |
| Zunyi | CN | WMT, ZYI |
| Ālā'ĕr | CN | ACF |
| Anahim Lake | CA | YAA |
| Arviat | CA | YEK |
| Attawapiskat | CA | YAT |
| Baie-Comeau | CA | YBC |
| Baker Lake | CA | YBK |
| Bella Coola | CA | QBC |
| Belle-Baie | CA | ZBF |
| Bonaventure | CA | YVB |
| Bonnyville | CA | YBY |
| Brandon | CA | YBR |
| Breslau | CA | YKF |
| Burns Lake | CA | YPZ |
| Cap-aux-Meules | CA | YGR |
| Chisasibi | CA | YKU |
| Clyde River | CA | YCY |
| Coral Harbour | CA | YZS |
| Cross Lake 19A | CA | YCR |
| Dauphin | CA | YDN |
| Dawson City | CA | YDA |
| Deer Lake | CA | YDF |
| Fort Simpson | CA | YFS |
| Fort Smith | CA | YSM |
| Gamèti | CA | YRA |
| Gander | CA | YQX |
| Gillam | CA | YGX |
| Gjoa Haven | CA | YHK |
| Happy Valley-Goose Bay | CA | YYR |
| Havre-Saint-Pierre | CA | YGV |
| Hay River | CA | YHY |
| High Level | CA | YOJ |
| Igloolik | CA | YGT |
| Inukjuak | CA | YPH |
| Inuvik | CA | YEV |
| Kinngait | CA | YTE |
| Kugluktuk | CA | YCO |
| La Ronge | CA | YVC |
| Moosonee | CA | YMO |
| Nain | CA | YDP |
| Naujaat | CA | YUT |
| Niagara-on-the-Lake | CA | YCM |
| Norman Wells | CA | YVQ |
| Norway House | CA | YNE |
| Oxford House | CA | YOH |
| Pangnirtung | CA | YXP |
| Peace River | CA | YPE |
| Pond Inlet | CA | YIO |
| Port Hardy | CA | YZT |
| Port McNeill | CA | YAL, YMP |
| Puvirnituq | CA | YPX |
| Rankin Inlet | CA | YRT |
| Red Lake | CA | YRL |
| Roberval | CA | YRJ |
| Saint John | CA | YSJ |
| Saint-Augustin | CA | YIF |
| Salluit | CA | YZG |
| Sanikiluaq | CA | YSK |
| Sioux Lookout | CA | YXL |
| St. Anthony | CA | YAY |
| The Pas | CA | YQD |
| Tofino | CA | YAZ |
| Val-d'Or | CA | YVO |
| Wabush | CA | YWK |
| Waskaganish | CA | YKQ |
| Watson Lake | CA | YQH |
| Whitecourt | CA | YZU |
| Bar Harbor | US | BHB |
| Billings | US | BIL |
| Blountville | US | TRI |
| Bridgeport | US | CKB |
| Clovis | US | CVN |
| Dayton | US | DAY |
| Dubuque | US | DBQ |
| East Falmouth | US | MVY |
| Fort Cavazos | US | GRK |
| Fort Lauderdale | US | FLL |
| Fort Leonard Wood | US | TBN |
| Grand Canyon | US | GCN |
| Grand Rapids | US | GRR |
| Great Falls | US | GTF |
| Hilo | US | ITO |
| Hot Springs | US | HOT |
| Indian River | US | PLN |
| Kahului | US | OGG |
| Kailua-Kona | US | KOA |
| Kansas City | US | MCI |
| Kaunakakai | US | LUP, MKK |
| King Cove | US | KVC |
| Kodiak Station | US | ORI |
| Lahaina | US | JHM |
| Lanai City | US | LNY |
| Lancaster | US | LNS |
| Lihue | US | LIH |
| Massena | US | MSS |
| Nantucket | US | ACK |
| Newport News | US | PHF |
| Prudhoe Bay | US | SCC |
| Richlands | US | OAJ |
| Rock Springs | US | RKS |
| Saint Augustine | US | UST |
| Saint Cloud | US | STC |
| Saint George | US | SGU |
| Salmon | US | SMN |
| San Bernardino | US | SBD |
| Savoy | US | CMI |
| Springfield | US | SPI |
| State College | US | SCE |
| Taos | US | TSM |
| Tok | US | TKJ |
| Utqiagvik | US | BRW |
| Valparaiso | US | VPS |
| Vero Beach | US | VRB |
| Waimea | US | MUE |
| Watertown | US | ATY |
| Weyers Cave | US | SHD |
| Wrangell | US | WRG |

## Belgium, the Netherlands, Italy and Switzerland (2026-12-17)

These Arabic names were written by hand and checked against GeoNames' Arabic alternates, not by a
native reader. They are in `tools/geography/new_country_names_2026.json`. The main question is the
Dutch and Flemish "g": these rows write it خ, as Arabic news usually does (خرونينغن); a reader may
prefer غ.

| Official name | Arabic used | Why it needs a check |
|---|---|---|
| Gent | غنت | Also written جنت |
| Groningen (town and province) | خرونينغن | Also غرونينغن |
| Gouda | خاودا | Also غودا, the cheese's name in Arabic |
| 's-Hertogenbosch | هرتوخنبوس | Long local form; Den Bosch is also used |
| Mechelen | ميخلن | Rarely written in Arabic |
| Schaerbeek | سخاربيك | Also شاربيك, from the French reading |
| Woluwe-Saint-Lambert | فولوفه سان لامبير | Mixed Dutch and French reading |
| Roeselare | روسلاره | Rarely written in Arabic |
| Enschede | إنسخيده | Rarely written in Arabic |
| Leeuwarden | ليوواردن | Rarely written in Arabic |
| Nieuwegein | نيوفيخين | Rarely written in Arabic |
| Spijkenisse | سبايكينيسه | Rarely written in Arabic |
| Bergen op Zoom | برخن أوب زوم | Rarely written in Arabic |
| Capelle aan den IJssel | كابيله آن دن آيسل | Rarely written in Arabic |
| Biel/Bienne | بيل | The French Bienne gives بيين |
| Basel-Landschaft, Basel-Stadt | ريف بازل، مدينة بازل | CLDR's names, kept |
| Flemish Region | الإقليم الفلامندي | Also منطقة فلاندرز |
| Brussels-Capital Region | بروكسل العاصمة | Also منطقة بروكسل العاصمة |
| Gelderland, Limburg (NL), Friesland | خيلدرلند، ليمبورخ، فرايزلاند | Also غيلدرلاند، ليمبورغ، فريزلاند |
| Valais, Zug, Schwyz | فاليز، تسوغ، شفيتس | Rarely written in Arabic |
| Bergamo airport (BGY) | مطار بيرغامو أوريو آل سيريو | Long; مطار ميلانو بيرغامو is also used |
