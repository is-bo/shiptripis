# Check the combined next-phase commit

Use the existing GitHub Actions workflows after the integration branch is up to date. CI runs 13 checks, including the four Django shards and their combined result. The isolated infrastructure check runs separately. Both workflows support manual runs. Neither requires access to a live server.

1. Record the full hash of the remote branch and start both workflows for that branch.

```sh
git ls-remote origin refs/heads/next-phase
gh workflow run ci.yml -R is-bo/shiptripis --ref next-phase
gh workflow run vps-readiness.yml -R is-bo/shiptripis --ref next-phase
```

2. Check the returned runs against the recorded hash. If the branch advanced, start a new pair on the latest commit.

```sh
gh run list -R is-bo/shiptripis --branch next-phase --event workflow_dispatch --json headSha,workflowName,url,status,conclusion
gh run view RUN_ID -R is-bo/shiptripis --json headSha,jobs,conclusion,url
git ls-remote origin refs/heads/next-phase
```

3. Require 14 successful jobs on that exact commit. Verify Go unit, integration and vulnerability checks, four Django shards and their aggregate, production configuration and static web, Python dependency audit, Flutter, Android, Schema drift and isolated infrastructure. Count a missing, cancelled, skipped or timed-out job as incomplete. Report the commit and both run links together.
