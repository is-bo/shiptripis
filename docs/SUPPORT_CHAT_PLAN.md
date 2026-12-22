# Wassla Support chat and photos in chat: implementation plan

Approved by Ismail on 2026-12-22 (screens: https://claude.ai/artifact/AmwyPyPgjTMFyRfPwM1HW4). Package id:
**SC**. Lead: Claude Opus. Builders: Helium workers, DeepSeek as backup. Staff page look: Duet's agent, from
`docs/handoff/SUPPORT_CHAT_ADMIN_CONTRACT.md`. No deploy and no app build without Ismail.

## Decided by Ismail

- One Wassla Support chat in Messages. Staff answer from the console, never from the app.
- Reply promise: the same day, 9:00 to 22:00, every day.
- Staff are told by an instant email.
- During an open dispute staff can read the sender and traveler's chat: that delivery only, every opening
  recorded, both told. Support messages stay private from the other side; the member adds evidence.

## 1. Photos in the sender and traveler's chat

- `ChatMessage` gains `photo_bucket`, `photo_key`, `photo_sha256`, `photo_width`, `photo_height`.
- `POST /api/matches/<id>/messages` also takes `multipart/form-data` with `photo` (one image, 10 MB, cleaned and
  re-encoded as JPEG without metadata). Text is optional with a photo. The same `client_message_id` with the
  same content answers the first message; with other content it is refused, as today.
- The photo is stored before the lock; the rules are checked again under it; a refused photo is released.
- Payload: `photo: {url, width, height}` or `null`, plus `photo_expired`. The URL is a signed link made for that answer.
  Live events and push never carry text beyond today's, a URL or a key: they say `has_photo`.
- "Expired" means no text **and** no photo. The chat retention rule clears both and deletes the object.
- A reported or removed photo message hides the photo from members; staff see it on the report page.
- The stored-object clean-up that profile photos have moves to `apps/core/stored_photos.py` and serves the three
  photo owners.

## 2. The support chat (`apps/support`)

- `SupportThread`: one per member; `state` (`waiting_us`, `waiting_member`, `solved`), `waiting_since`, `assignee`,
  `last_message_at`. `SupportMessage`: thread, author, `from_staff`, `kind` (`text`, `button`, `solved`), body, photo fields,
  `deal` (what it is about), `button`, `client_message_id`, `read_at`, `evidence`, `evidence_declined_at`.
- Member routes: `GET /api/support/chat` (the summary for Messages; the public `GET /api/support` keeps giving
  the email address and is unchanged),
  `GET` and `POST /api/support/messages` (same paging and sending rules as the other chat),
  `POST /api/support/messages/<id>/evidence` `{"add": true|false}`.
- Only a delivery the member is a party to can be attached.
- **Writing to support never pauses money.** For a delivered parcel in its 48 hours the payload carries
  `can_open_dispute` and its deadline from the dispute rule itself, and the app shows the dispute card.
- Adding a photo to the evidence calls the dispute service (its rules, its limits). Nothing is copied on its own.
- Switch `support_chat_enabled` in the marketplace policy, on by default. Off: `support_chat_off`, and the app offers
  email.
- Members cannot use "Wassla" in their name.

## 3. Staff side

- Capability `answer_support` for Support, Trust and Super Admin. Rules in `apps/support/staff.py`; each action checks
  the capability fresh, refuses the staff member's own chat, locks the thread and writes `AdminAuditLog` without
  message text.
- Pages, actions and refusals: the contract file.
- Instant emails through the outbox when a chat starts waiting; one reminder after 20 minutes.
- "Awaiting evidence" on a dispute emails both parties (the email exists and nothing sends it today).

## 4. Members are told

- New channel `support.message.new`: ids only. Push: "Wassla Support answered you", no content.
- Unread for 30 minutes: one email, no content.
- A chat waiting for the member for 7 days is solved by itself.

## 5. Privacy

- Support messages about a delivery follow that delivery's chat retention date and holds. Others are cleared
  after 90 days, unless the chat waits for our answer. Account deletion clears the member's text and photos that no open
  case needs.
- The staff AI helper never receives chat content; it knows the queue's count only.

## 6. App

- Messages: Wassla Support is always the first row, also when the list is empty.
- Support chat: promise line, "We're back at 9:00" at night, "Sorry, this is taking longer" when late, delivery
  label, solved line, dispute card, evidence choice, buttons sent by staff.
- Both chats: camera or gallery (5 at once, one message each), preview with a few words, full-screen view, retry of a
  failed photo, messages kept on the phone while offline and sent later.
- Every "Contact support" button opens the chat with the delivery attached. Email stays for people who cannot
  sign in and when the chat is off.
- A line in the sender and traveler's chat during a dispute: the team can read it.
- English, French, Arabic; 360 px; right to left; screen reader names.

## 7. Order

1. This plan and the contract (docs).
2. Server: photos, then the support chat, then the staff side, reviewed one after the other, one pull request.
3. App: photos and the outbox, then the support chat, one pull request.

## Done when

1. A member writes, sends a photo and reads the answer; a second tap never sends twice.
2. Staff with the capability answer, take over, solve and send a button; every action is audited; nobody else can;
   nobody answers their own chat.
3. A member message that arrives while staff type stops the reply and keeps the text.
4. The dispute card shows for a delivered parcel in its window and never outside it.
5. A photo becomes evidence only when the member says so, once.
6. Staff read the members' chat only during an open dispute, and each opening is recorded.
7. Alert, reminder and unread emails are sent once each and hold no name and no message.
8. No event, push, email, log or AI helper payload contains message text, a photo link or a storage key beyond what
   the existing chat already sends.
9. Retention and account deletion clear text, photos and stored objects; holds are respected.
10. Every new screen checked in English and Arabic at 360 px.

## Left out

Saved replies, voice, video, files, ratings, automatic translation, guest chat, staff sign-in in the app.
