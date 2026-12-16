# Recover the agreed pickup of older deals at funding

Deals accepted before pickup was frozen at acceptance can reach funding with no agreed pickup time. Funding now takes the pickup instant from the match's server-owned compatibility snapshot when the deal has none. It never replaces an existing agreed pickup and never reads a client value. Without a usable snapshot instant the pickup stays unknown.

Owner decision: use the recorded match pickup for these older deals even where a late sender cancellation then pays the existing traveler compensation instead of a full refund. Compensation amounts are unchanged and past payments are not reopened.

PR #192 passed every check including Schema drift. Tests cover the recovered pickup with the late-cancellation quote and the no-show window, a missing or blank snapshot instant, and an existing pickup kept at funding.
