# R4-J · Repository hygiene

All 37 action references use commit hashes resolved through the GitHub API for the nine existing tags. Each tag remains in a comment for future updates. CI requests read access to repository contents. Only the uptime workflow also needs permission to manage outage issues. Release workflows remain manual.

Git ignores local instructions, app secrets and the root audit directory. `git check-ignore -v --no-index` confirmed the four ignore rules. The sample `infra/vps/app-secrets.example.json` remains tracked.

The [database contract](../backend/contracts/sql/README.md) now describes Django and Go writes and the drift checks. The sqlc template comments agree with that contract. All five workflows and the template parsed locally. Comparing the parsed YAML with the base branch confirmed that only action references and CI permissions changed.
