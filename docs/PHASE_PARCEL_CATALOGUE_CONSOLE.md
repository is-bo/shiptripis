# Parcel catalogue in the staff console · 19 December 2026

Open **Business settings → Parcel catalogue** to inspect the categories senders can declare.
The list includes inactive categories. A Super Admin can add a category or edit its labels
in English, French and Arabic, its icon, display order, availability, destination restrictions,
approval, proof and weight rules. A new category starts off. Turn on **Active** to offer it.

## How a change affects senders

- Senders choose an available child when a category has children. An envelope category like
  Documents stays directly selectable even with a Books child set to actual weight.
- Turning a category off hides it and its children from new selections. A child inherits every
  destination blocked on its parent and can add further restrictions.
- A child can inherit approval, explicitly require it or turn it off. Proof has a separate
  choice. Requiring proof always requires staff review, even if approval alone is off.
  Turning off proof leaves the independent approval rule in effect.
- For Medicine, a manager can require a prescription and enter public instructions in all
  three languages. The sender uploads the private document before payment. Once paid,
  the parcel stays hidden until approval. Rejection triggers a full refund.
- Weight can inherit from the parent, use actual weight or count a single envelope. An explicit
  envelope weight can range from 0.01 to 100.00 kg. An empty weight uses one marketplace
  increment. The root defaults are actual weight, no proof and no approval.
- Keys and parents stay fixed after creation. There is no delete action. Existing parcel
  declarations retain their original keys, labels and product details.

## Staff controls

Reading requires `view_settings`. Writing requires both `view_settings` and `manage_settings`,
a recent authenticator check and a reason. The server locks the staff account, checks current
access, then locks the categories in the same order used by parcel posting. A stale edit must
be reloaded. Replaying a save cannot create a second entry or duplicate the audit record.

Each successful change creates one `parcel_category.created` or `parcel_category.updated`
audit entry with the actor, category, reason and before and after values. The editor never
approves a parcel or issues a refund. Those actions belong to the separate review workflow.

## Integration

The editor uses the existing [catalogue proof and weight rules](PHASE_PARCEL_PROOF_WEIGHTS.md)
and [paid approval workflow](PHASE_PAID_PARCEL_APPROVAL.md). It adds no migration, changes no
seeded category and makes no live configuration change.

## Verification

Focused PostgreSQL checks covered the editor, console sign-in gate, helper instructions,
public category list, posting and proof. Two concurrent saves against the same category
produced one update and one audit entry. Removing staff access after the request began
blocked a waiting save. A simulated audit failure rolled the change back.

The screenshots below use a temporary catalogue with synthetic Books and Medicine rules.
The staff console stays in English in both browser locales.

| Screen | Desktop | 360 px, English locale | 360 px, Arabic locale |
| --- | --- | --- | --- |
| Categories | [Desktop](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/catalogue-wide.png) | [English](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/catalogue-360-en.png) | [Arabic](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/catalogue-360-ar.png) |
| Add a category | [Desktop](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/add-wide.png) | [English](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/add-360-en.png) | [Arabic](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/add-360-ar.png) |
| Edit Medicine | [Desktop](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/edit-wide.png) | [English](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/edit-360-en.png) | [Arabic](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-catalogue-console/edit-360-ar.png) |
