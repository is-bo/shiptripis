# Handoff for product descriptions, 2026-12-19

Counted product lines can carry an optional plain text description. The stage
covers mobile posting, the product line API and the staff approval detail.

## Mobile

- Counted lines in posting have an optional description field with English,
  French and Arabic labels and hints. Editor drafts and saved drafts keep the
  text as typed.
- The review step and the sender's own request detail show the trimmed
  description. Envelope lines hide the field and never send it.
- Quantity remains editable with a default of 1. Weight and value totals still
  cover all units on the line, and whole-parcel requirements and the one-tap
  envelope flow are unchanged.

## API and visibility

- `products[].description` is optional on a counted line. The server trims the
  text, treats blank text as absent and accepts up to 2000 Unicode code points
  in both the quote and create bodies. Non-empty descriptions are kept in the
  product JSON snapshots.
- A description on an envelope line is refused per line and never enters a
  snapshot.
- Changed by the owner on 2026-12-21: any signed-in member who may open the
  parcel reads each line's description, before and after accepting (request
  detail, proposal, proposal list and deal detail). Guests, public cards and the
  deal list do not.
  No declared value, proof or contact details are added or exposed.
