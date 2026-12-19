# Parcel catalogue in the staff console · 18 December 2026

Open **Business settings → Parcel catalogue** to inspect the categories senders can declare.
The list includes inactive categories. A Super Admin can add a category or edit its labels
in English, French and Arabic, its icon, display order, availability, destination restrictions
and approval requirement.

## How a change affects senders

- A top-level category with children is a group. Senders choose one of its available children.
  Adding the first child turns the category into a group. If no child can be offered, senders
  cannot select the group by itself.
- Turning a category off hides it and its children from new selections. A child inherits every
  destination blocked on its parent and can add further restrictions.
- **Requires approval** can apply to a parent or child, for example Medicine. Where review is
  required, the sender pays first and the parcel stays hidden until staff approve it. Rejection
  triggers a full refund. A child cannot override its parent's requirement.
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

This editor depends on the server catalogue and paid approval enforcement. The change keeps
every seeded approval setting off and makes no live configuration change.
