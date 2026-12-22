# Product proof and envelope weight

A sender can declare a whole Documents envelope in one tap. Other products can travel with it. Some products need a separate private file before payment. A reviewer checks the file after payment and decides whether to publish the whole parcel.

## Sender contract

Read the effective rules for the selected node from `GET /api/parcels/categories?delivery_place_id=…`. Use `selectable` to offer a root directly. Documents remains selectable when it has children. Respect country and active filters for both the parent and the selected child.

| Effective field | Meaning |
| --- | --- |
| `weight_mode` | For `actual`, send quantity and the whole line’s `total_weight_kg`. For `envelope`, omit both. |
| `default_weight_kg` | An envelope uses this decimal string or, when null, one marketplace weight increment. The server adds it once. |
| `proof_prompt` | If present, show the instruction in the sender’s language from `en`, `fr` or `ar` and collect one private file for that line. |
| `requires_approval` | Any selected line with this value set to true makes the whole parcel subject to paid review. Required proof always sets this value to true. |

An envelope line sends `{"category":"documents","total_value_eur_cents":0}` for a zero declared value. The server stores quantity one. A parcel can contain at most one envelope. Omit dimensions on an envelope alone. A child configured for actual weight, such as Books, needs an ordinary quantity and total weight even under Documents.

For example, an envelope using a 0.50 kg increment plus three books weighing 1.80 kg together uses 2.30 kg of capacity. The existing size and pricing rules then apply to the parcel. Both the quote and posting use these calculations. Matching uses the saved weight and the declaration at posting.

## Private upload and checkout

1. Request the quote with the product lines. Show any review requirement before checkout. The ordinary parcel photo remains mandatory.
2. For each requested file, an authenticated sender with verified email posts one multipart `file` to `POST /api/parcels/proofs`. JPEG, PNG and PDF are accepted up to 10 MiB. Images have a 20 megapixel limit and are stripped of metadata. PDFs must be readable and unencrypted. Active content, forms and embedded files are refused.
3. On HTTP 201, use the returned `id` as `products[i].proof_id` when creating the request. The server locks the selected catalogue rows and each staged file. A file belongs to one sender and can attach once to one line. File references and the instruction snapshot stay in the private proof table.
4. A new rule can require a missing file before checkout. On HTTP 409 with `code=order_not_collectable` and `reason=proof_required`, cancel the unpaid request and post again with the proof. Other checkout refusals keep their usual handling.
5. If the rule changes during payment, a confirmed capture requiring review enters the private urgent queue. Staff cannot approve a case missing required proof. Rejection starts the [full refund including fees](PHASE_PAID_PARCEL_APPROVAL.md). The existing cancellation, extension, deadline and refund rules still apply.

## Staff and retention

Once payment is confirmed and the parcel awaits approval, an authorized reviewer opens each attached file through the staff request page. The sender cannot review their own request. The server checks fresh authority and case state before storage access and again under lock before releasing the response. Only a reviewer with an audited read for every attached file can approve. The response prohibits caching. PDFs download as attachments. Keep file details out of audit reasons, email and chat.

The private storage lifecycle uses the staged media expiry window (48 hours by default). Attached files follow parcel closure and the delivery media retention schedule, including refund, evidence and other holds. This includes files on unpaid requests, which stay attached until closure. The retention job retries failed deletions. No file contents or storage keys are added to ordinary photos, traveler responses, helper results or work emails.

## Verification

Focused PostgreSQL tests cover catalogue inheritance, mixed declarations, matching, staging and one-time attachment, changed requirements, private reads, role and state changes, approval and retention. The schema contract includes parcel migrations 0023 and 0024. No proof requirement is seeded.

The staff console remains in English. The 360 px screenshots use a synthetic paid request and generic instruction in [English](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-proof-weights/proof-en.png) and [Arabic](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-proof-weights/proof-ar.png) browser locales.
