# R4-I · Payout and exchange rate safeguards

Both payment and delivery settings require a payout protection period of 48 hours to 30 days. Chargily accepts 100 to 500 dinars per euro, including both endpoints, to six decimal places. The seeded rates and deadlines are unchanged.

An operator changing the exchange rate by more than 10% sees the old rate, new rate and percentage change before saving. The second check applies only to that pair of rates. A concurrent settings revision cancels the save. The staff API directs large changes to the console for confirmation. The existing permission, reason, audit and immutable revision rules still apply. Existing payment attempts and funded deals retain their recorded terms.

Local PostgreSQL tests covered the policy limits, the exact 10% boundary in both directions, 280 to 300, 280 to 350, changed quotes, concurrent revisions, staff API enforcement and frozen payment and delivery terms. The confirmation fits at 360 px in English and Arabic browser locales. The staff console uses English in both.
