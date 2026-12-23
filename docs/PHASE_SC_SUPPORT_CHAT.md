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

## App

- **Photos** (`features/chat/chat_photo.dart`, `chat_composer.dart`, `chat_bubbles.dart`). Camera or gallery, a
  preview with a line of text, full screen on tap. Shared by the delivery chat and Wassla Support.
- **Messages without internet** (`chat_outbox.dart`, new dependency `path_provider`). A message is written to the
  phone first and sent in order when the internet is back, with the same id each time. It belongs to one account.
  Our own refusals wait for "Try again" or "Delete".
- **Wassla Support** (`features/support/`). First row in Messages, with its unread count in the badge. Hours line,
  the person's deliveries to attach, solved line, staff buttons, dispute card with its deadline, evidence choice.
- **Every "Contact support"** opens the chat, with the delivery attached where the screen is about one. Email stays
  for signed-out people, the delete-account screen, and the support screen while the switch is off.
- **During a dispute** both people read "Wassla can read this chat" next to the newest message, and whoever opens a
  dispute reads it before sending. The dispute page says who reads support messages.
- **Reserved names** are refused in the person's language.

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
| App: `l18b_loose_ends`, `l3b_sea_screens`, `phase_j81_ui_remediation`, `ux_discovery_problems` | "Contact support" opens the chat, not an email, and no longer waits for an address |
| App: `phase8ff4_chat` retry | a server error (503) keeps the message waiting and sends the same id again by itself |
| App: `store_report_block_delete` | same assertions, the controller now takes its queue |
| App: `k5_request_budget` | a resume makes 7 requests, not 6: the support unread count in the Messages badge |
| App: `w5_dispute_role` | the evidence photo is found by its network image, since the support row shows the Wassla mark |

## Left out

Saved replies, voice, video, files, ratings, automatic translation, guest chat, staff sign-in in the app.
