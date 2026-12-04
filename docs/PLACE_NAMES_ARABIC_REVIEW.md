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
