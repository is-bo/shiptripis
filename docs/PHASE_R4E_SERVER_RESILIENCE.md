# R4-E · Recovery from slow dependencies

Redis connection failures and timeouts during API requests now return HTTP 503 with `service_busy` and a 30-second retry delay. A failed rate-limit check stops the handler before sign-in or webhook processing. Normal limits still return 429. The app already treats 503 as a server error the user can retry.

Readiness writes and removes a unique cache marker per request. A failed cache check still returns HTTP 200 with degraded status. The uptime workflow retries once, then reports a non-ready status. It also accepts an HTML homepage. **The check stays inactive until the owner sets `UPTIME_URL`.** The workflow was checked with simulated responses only.

Ordinary object storage requests allow five seconds to connect and 30 seconds to read, with up to three attempts. Staff probes retain one attempt and their shorter timeouts. Dispute evidence uploads return a retryable 503 if storage fails. Parcel photos, journey proofs, profile photos and payout evidence already handle those errors.

A full job, message or push batch triggers another round immediately. The worker still checks for shutdown and scheduled snapshots. Only successful rounds update its heartbeat. Each worker remembers the last failed job it examined, wraps to the oldest after the newest and starts over after restart. It still checks each job under lock before resolving it.

The regression tests cover cache errors and throttles, webhook state, readiness cleanup, storage settings, upload failures, worker scheduling, recovery and failed-job rotation. No schema or business policy changed.
