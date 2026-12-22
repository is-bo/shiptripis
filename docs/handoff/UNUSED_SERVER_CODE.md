# Backend cleanup · 20 December 2026

The [earlier inventory](builders/DC.md) listed candidates for investigation. A search
of tracked source, tests, configuration, templates and string references found no
callers for five definitions. The cleanup removes the console's `SearchForm` and
`_link_factory`, the finance helpers `freeze_reason_for` and `scheduled_job_kinds`,
the unused `PayoutReleaseRefused` exception and their unused imports and constant.

A syntax tree comparison matched all 98 remaining top-level functions and classes in
the five changed modules. Ruff and 52 focused dashboard, payout, worker and provider
event tests passed. Nine local tests covered worker heartbeat checks and alert delivery
to a simulated provider. A text scan of 77 Go files found no unreferenced top-level
private helper by name alone. No Go code or tests changed.

## Boundaries for a later cleanup

- Keep the HTTP cookie policy methods and immutable model protections. Frameworks
  call them. Provider and test helpers still have tests or integration duties.
- The journey stop flags, capacity in litres, parcel description and parent offer
  still have readers or writers in stops, discovery, posting or disputes. The
  [fixed-price notes](../PHASE_FP_FIXED_PRICE.md) identify other old pricing fields
  and history. Deposit identifiers still represent the full posting payment.
- The older Boost purchase table is separate from current paid Boosts. The policy
  parser still validates its package settings. The [legacy money inventory](builders/L3.md)
  spans payout release decisions, ledger modes and reporting. Any future removal
  needs an approved scope and proof that financial results stay identical.

No migration, setting, history, demo record or branch was removed. This review used the
repository and isolated tests only. No live inspection was performed.
