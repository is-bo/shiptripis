# Staff refunds and payment evidence

The two staff APIs, console and helper share the refund action. Their requests lock the delivery or request before the order and capture. They refuse funds backing a funded delivery or an active deposit credit, including a failed refund being tried again. Extra unapplied captures and uncredited amounts remain refundable. A cancellation or dispute still uses its own settlement calculation. Staff cannot act on their own payments.

Refunds store the amount in the payment currency. Each partial refund accounts for earlier commitments under the capture lock. The final partial takes exactly the remaining amount. Manual settlement requires the exact amount and a transfer reference. Returning a held payment also requires matching evidence. Both are audited. Failed requests need a successful retry before settlement.

The migration fills the new refund amounts and adds evidence fields and checks. Tests cover both APIs, the console and helper, changing credit since preview, concurrent refunds, amounts in dinars, held funds, roles and the ledger. Rendered the manual evidence form at 360 pixels in both browser locales using a synthetic payment.
