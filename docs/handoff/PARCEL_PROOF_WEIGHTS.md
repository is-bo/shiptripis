# Handoff for product proof and envelope weight

Server worktree `C:\Users\URES\.codex\worktrees\wassla-parcel-approval\Shiptrip` uses `codex/parcel-proof-weights` on the paid review workflow from #231. The [phase note](../PHASE_PARCEL_PROOF_WEIGHTS.md) covers the sender contract and staff checks.

The catalogue editor worktree `C:\Users\URES\.codex\worktrees\wassla-catalogue-console\Shiptrip` uses `codex/catalogue-console` from the pre-squash catalogue commit `8238372a`. Preserve local changes and replay only the editor work onto the merged `origin/codex/wassla-next`. The server includes the fields and migrations. The mobile picker and staff editor ship separately. Leave proof requirements off until clients can upload the requested files.

## Editor contract

Use `ParcelCategory` in `apps/parcels/models.py`. Keep keys and parent links stable. Lock affected rows in `sort_order, key` order inside the write transaction, validate with `full_clean()` and audit authorized changes. Show the effective results from `apps.parcels.catalogue` for the selected parent and optional child.

| Setting | Values and rules |
| --- | --- |
| `requires_approval` | A nullable boolean. A child can inherit with null or set on or off. An unset root defaults to off. Show `effective_approval` because a required proof still forces review. |
| `proof_mode` | `inherit`, `off` or `required`. A root inherits off. A child must explicitly select off to suppress an inherited proof. Use `effective_prompt`. |
| `proof_prompt_en`, `proof_prompt_fr`, `proof_prompt_ar` | All three public instructions must be present, trimmed and at most 240 characters each for explicit required mode. Leave them empty otherwise. Never place submitted files or private details here. |
| `weight_mode` | `inherit`, `actual` or `envelope`. A root inherits actual. Documents is seeded as an envelope. A child such as Books can use actual weight. Use `effective_weight`. |
| `default_weight_kg` | Only for explicit envelope mode. Accept 0.01 to 100.00 kg with two decimal places, or leave empty for the marketplace increment. |

Reviewers use the existing urgent paid queue and an audited **Open proof** action. Editing a category confers no access to files. A proof requirement forces review even when approval alone is switched off. An explicit proof exemption leaves the independent approval rule in effect.
