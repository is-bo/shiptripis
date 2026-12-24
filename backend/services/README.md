# Go services

Four binaries beside Django. The system, the sign-in tokens, the connection budget and the storage classes are in
[ARCHITECTURE.md](../../ARCHITECTURE.md). This file holds what the code does not show at a glance.

## Who owns what

| Binary | Does | Leaves to Django |
| --- | --- | --- |
| `cmd/notification` | `/ws/notifications`, every pub/sub channel except chat, the Firebase worker | storing notifications, registering phones |
| `cmd/chat` | `/ws/chat`, the channel `chat.message.new` | storing messages, the REST routes |
| `cmd/email` | sends what Django puts on the stream `email:send` | the texts, and every email that carries a code or a secret |
| `cmd/kyc` | `POST /kyc/submit`: checks, re-encodes and stores ID photos, then calls Django over gRPC | the decision and the database row |

## The contract with Django

- A pub/sub message carries `event_id`, `ts` and `targets` (user ids). The dispatchers read only the targets and
  forward the payload as it came.
- A new channel goes in three places: `apps/core/channels.py`, `subscribeChannels` in
  `internal/notification/dispatcher.go`, and the app. `TestSubscribeChannelsMatchDjango` compares the first two.
- After a phone took the message, the dispatcher writes `delivered:<event_id>:<user_id>` in Redis and `delivered_at`
  on `core_published_event`. The Firebase worker waits two seconds, then skips a message that has this receipt.
- Before each push, `StillBound` (`internal/notification/fcm_devices.go`) checks that the phone still belongs to that
  sign-in. Tokens are never logged; results name phones by id and fingerprint.
- `internal/email/receipts.go` checks each email against its database row, under one lock, and commits the result
  before it acknowledges the stream. It drops the kinds only Django may send (`djangoOwnedKind`).
- Live connections check the sign-in in the database when they open and every 30 seconds. If that check fails the
  connection stays, at most until its token expires.

## Rules that must not be broken

- **Stop order.** Dispatches end before receipts, and connections end before the Redis and database pools close. The
  deferred calls in `Run` and in each `main.go` are written in that order.
- **Work after a disconnect** (receipts, presence, acknowledgements, removing an orphan photo) uses its own context
  with a time limit, never the request's.
- **Time limits add up.** The send limit plus the acknowledgement limit equals the shutdown limit, and a message is
  not sent when it could still be under way at the moment another worker may claim it (`SweepMinIdle`).
- **A stream group starts 10 minutes back** (`GroupStartID` in `pkg/redisbus/redis.go`): from the end it would lose
  messages, from the beginning it would send old ones.
- **A slow phone is cut, not waited for.** Its buffer full, it gets no receipt, so the push still goes out.
- **ID photos are decoded one at a time** (`internal/kyc/image.go`), because a decoded picture is large. An uploaded
  file is deleted only when Django certainly wrote no row.

## Traps

- `sender_net` treats only 400, 422 and an invalid message as final. A wrong key (401, 403) is retried.
- Log a failed email only through `SendFailureLogAttrs`; the raw error can contain an address.
- Tests against a real Redis need new event ids on every run, because receipts live for a minute. An empty pending
  list also means "not read yet": wait on `entries-read` too (`itWaitProcessed`).
- `Close` of the WebSocket library waits five seconds for a phone that stopped reading; tests use `CloseNow`.

## Commands

From `backend/services`: the unit tests are in [CLAUDE.md](../../CLAUDE.md). `./scripts/integration-test.sh [package]`
starts a throwaway Redis and runs the tests tagged `integration`; those that need PostgreSQL are skipped unless
`NOTIFICATION_TEST_DATABASE_URL` or `EMAIL_TEST_DATABASE_URL` is set. `./scripts/gen-mtls-certs.sh` writes
development certificates to `backend/certs/`.

From `backend`: `task contract:sync-db`, `task contract:generate`, `task contract:go-grpc` and
`task contract:python-grpc` regenerate the shared code; `task check-drift` checks it.
