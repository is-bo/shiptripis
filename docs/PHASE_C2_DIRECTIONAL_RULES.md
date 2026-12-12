# C2 · Directional commercial rules

The deployment switch `COMMERCIAL_ROUTES_ENABLED` defaults to false.
No route, customs instruction, document or claim amount is approved or
activated by this change. All test catalogue entries are fictional.

## Published rules

The active business settings revision can hold a `commercial_routes`
dictionary keyed by the two ordered country codes from the place catalogue.
A key such as `FR>DZ` says nothing about the reverse direction. Domestic
legs need their own entry. Each approved entry supplies the following data.

- Boolean `enabled`, a nonempty `revision`, allowed `modes` and `categories`.
- Positive integer `max_weight_g` and `max_value_eur_cents`.
- `instructions` in English, French and Arabic. The `documents` map uses stable
  identifiers and the same three translations. Use an empty map only when
  no document is required.
- Optional `claims` with positive integer `max_eur_cents`, `report_hours` from
  pickup and `escalate_eur_cents`. An omitted claim policy leaves ordinary
  incident reporting open without commercial value claims.

Missing, malformed, inactive and unlisted routes are closed when the switch
is on. The server checks each leg and the complete route. Every transport
mode must be approved. Additional documents for an intermediate leg must
already be covered by the sender's declaration. Any change to the rule
requires a new declaration for new commitments.

## Booking and case behavior

The draft price response includes the applicable limits, instructions,
document list and a digest of the exact rule. The sender reviews these in
their language, confirms the documents and submits the digest. This is a
reference declaration. It neither files a customs entry nor verifies a
document with an authority. The server recomputes the rule from the actual
catalogue places, category, weight and declared value before saving it.

Publication, route edits, discovery, matching and fresh funding check the
current policy. An already funded delivery keeps its original declaration.
The claim ceiling is the lower of the declared value and the accepted limit,
within the existing incident window. Staff see claims that meet the priority
threshold. No claim creates a right to compensation or moves money.

Before activation the owner must approve routes, categories, modes, limits,
documents, instructions, timing and responsibility for declaration and
clearance. Review each direction and transfer separately. No provider,
server or customer configuration is part of this package.
