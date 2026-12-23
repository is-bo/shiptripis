# Phase SC: Wassla Support chat and photos in chat

Plan: [SUPPORT_CHAT_PLAN.md](SUPPORT_CHAT_PLAN.md). Staff page contract:
[handoff/SUPPORT_CHAT_ADMIN_CONTRACT.md](handoff/SUPPORT_CHAT_ADMIN_CONTRACT.md). Approved by Ismail on
2026-12-22 (screens, same-day promise, staff reading a chat during a dispute, instant staff email).

## Server

- **Photos in chat** (`apps/core/stored_photos.py`, `apps/chat`). One optional photo a message, decoded and
  written again as JPEG so no location data survives, private bucket, short links. The "message expired"
  rule covers a photo with no text.
- **`apps/support`.** One conversation a member. `services.py` holds every write: send, reply, take, solve,
  evidence choice. A message carries the sender's own id, so a second tap answers the first message. A reply
  carries the last message staff saw: if the member wrote since, nothing is sent and the text is kept.
- **App routes.** `GET /api/support/chat`, `GET|POST /api/support/messages`,
  `POST /api/support/messages/<id>/evidence`. `GET /api/support` still gives the email address, signed out.
- **Follow-ups** (`follow_ups.py`, job kind `support_follow_up`). Instant staff email, one reminder after 20
  minutes (at 9:00 when closed), one email to the member when an answer stays unread 30 minutes, solved after
  7 silent days. Each job reads the state again and does nothing once it is no longer true. The staff emails
  hold no name and no message.
- **Staff pages** (`console_support.py`, `console_dispute_chat.py`). Inbox, conversation, photo, and the
  read-only chat of the sender and traveler during an open dispute. New right `answer_support` (Support,
  Trust / Verification, Super Admin). Nobody opens their own conversation. Reply, button, take and solve
  write `AdminAuditLog`; opening the dispute chat writes one too.
- **Money is not touched.** Writing to support holds nothing. The dispute card uses the dispute service's own
  rule (`can_open_dispute`).
- **Switch** `support_chat_enabled` in the marketplace policy. Off: history readable, sending answers
  `support_chat_off`.
- **Names.** Nobody can call themselves "Wassla". Asking for evidence now emails both people.
- **Clean-up.** Deletion clears text and photos; retention follows the delivery's date and holds, otherwise
  90 days unless the member still waits for our answer.

## Existing tests that changed, and why

| Test | Change |
| --- | --- |
| `test_phase_k7_certification_profile`, `test_phase_k3_finance_admin_performance` | person page 30 to 31 queries: the "Messages" count in the menu, one constant query |
| `test_l15_api` guide | the `support` queue is listed, as a count only |
| `test_sender_net` | the new direct email kind is in the expected set |
| `test_marketplace_policy` | the new switch is in the expected set |
| `test_p3c_chat_photos` (chat rows) | the exact key sets gain `photo`, `photo_expired`, `has_photo`, `last_message_has_photo` |
| `test_store_report_block`, `test_matching` | the exact payloads gain `staff_can_read` |
| `test_p3a_profile_photos` | shared photo code moved to `core/stored_photos.py`; same assertions |

## Left out

Saved replies, voice, video, files, ratings, automatic translation, guest chat, staff sign-in in the app.
