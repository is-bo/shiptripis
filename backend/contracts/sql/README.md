# PostgreSQL contracts for Django and Go

Django migrations define the schema. `schema.sql` is the generated snapshot of a migrated database. Regenerate it with the migration and commit both in the same pull request.

## Who writes each record

- Django saves chat messages in `chat_message` and publishes events after commit. Go reads those events and serves WebSocket connections for chat and notifications.
- The Go identity service calls Django over gRPC. Django records the submission in `kyc_submission`.
- Django writes notifications and queues outbound messages. Go checks device bindings before sending push notifications. Go also records delivery receipts in `core_published_event` and updates email delivery state in `notification_outbound_message`.

Go currently uses inline SQL through pgx. The directories under `queries/` have no SQL files yet. The packages in `sqlc.yaml` describe where generated repositories would go.

## Checking for drift

From `backend/`, run `task migrate` on the local development database and then `task check-drift`. The latter runs the following steps in order.

1. `contract:sync-db` exports `contracts/sql/schema.sql` with `pg_dump`.
2. `contract:generate` runs `sqlc generate` when any query directory contains SQL. Otherwise it prints a skip message.
3. `contract:go-grpc` regenerates the Go KYC stubs from `contracts/grpc/kyc.proto`.
4. `git diff --exit-code contracts/sql/ services/internal/` reports tracked changes. Check for new files with `git status` as well.

The **Schema drift** CI check repeats generation against a fresh database and rejects untracked output. Its comparison normalizes dump nonces and version lines for PostgreSQL, pg_dump and protoc. The local task compares the raw files.
