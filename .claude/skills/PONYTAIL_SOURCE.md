# Source of these skills

Copied from https://github.com/DietrichGebert/ponytail at version 5.3.3, commit
`ebd8654` (MIT, licence in `ponytail/LICENSE`). Only the four skills that need no hooks are kept:
`ponytail`, `ponytail-review`, `ponytail-audit`, `ponytail-debt`. The rest of the project (plugin
hooks, cost board, webhook, `ponytail-gain`, `ponytail-help`) is deliberately not used. Update only
by a reviewed pull request that bumps this commit.

One line is ours: `disable-model-invocation: true` in `ponytail`, `ponytail-audit` and `ponytail-debt`, so they
load only when typed. The ponytail rules every agent follows are in `CLAUDE.md`.
