# Wassla Support chat: what the staff pages receive and send

For whoever designs the staff pages (Duet's agent). The server side is built by the support chat
package (`docs/SUPPORT_CHAT_PLAN.md`), with plain working templates. **The look is yours, the rules
are not:** restyle the templates and add page scripts, and leave the views, services, permissions
and audit to the server. If a page needs data that is not listed here, ask for it.

Screens drawn for reference: https://claude.ai/artifact/AmwyPyPgjTMFyRfPwM1HW4 (staff screens 15 to 22).
Where a drawing and this file differ, this file is right. The differences are listed at the end.

Status: updated for the Wassla Support staff pages implementation (text limit, button `done` rule, refusal codes, empty-thread defaults). Worker D adds the dispute chat routes.

## Words on screen

"Messages" (menu entry, under Support), "Waiting for us", "Waiting for them", "Solved", "Take over",
"Mark as solved", "Send a button". The console is English only. Members write in English, French or
Arabic: put `dir="auto"` on every member text.

## Who may open what

| Page | Capability | Roles that have it |
| --- | --- | --- |
| Messages, one chat, its photos | `answer_support` (new) | Support, Trust, Super Admin |
| The chat between a sender and a traveler, during a dispute | `view_disputes` and `view_evidence` | Trust, Super Admin |

Nobody answers their own support chat, and nobody reads the chat of a dispute they are a party to.
The server refuses with 403. Hide a link when its `may_...` flag is false.

## Pages

Every address starts with `/admin/`. Names are for `{% url %}`.

| Address | Name | Template |
| --- | --- | --- |
| `support/` | `admin_console:support` | `admin/console/support_inbox.html` |
| `support/<person id>/` | `admin_console:support-chat` | `admin/console/support_chat.html` |
| `support/<person id>/messages/?after=<message id>` | `admin_console:support-messages` | JSON |
| `support/<person id>/photos/<message id>/` | `admin_console:support-photo` | redirects to the image |
| `disputes/<dispute id>/chat/` | `admin_console:dispute-chat` | `admin/console/dispute_chat.html` |
| `disputes/<dispute id>/chat/photos/<message id>/` | `admin_console:dispute-chat-photo` | redirects to the image |

**There is one support chat per member, so its address uses the person's id.** The same page works
before anybody has written: "Write to Amina" on a person, delivery or dispute page is a plain link to
`support/<person id>/`, with `?deal=<delivery id>` when it is about a delivery. The chat starts with the
first message.

### 1. Messages (`support_inbox.html`)

Query: `state` = `waiting_us` (default), `waiting_member`, `solved`; `q` (name, email or tracking
number); `page`.

| Variable | Content |
| --- | --- |
| `tabs` | list of `{state, label, count, url, current}`; `count` is `None` for Solved |
| `rows` | the chats of this page, already in order |
| `page_obj` | Django page; `page_query` is the query string to keep in its links |
| `q`, `state` | current search and tab |

One row:

| Field | Content |
| --- | --- |
| `url` | the chat |
| `name` | the member's name, or their email |
| `language` | `en`, `fr`, `ar`; `language_label` in English |
| `preview` | last message, cut to one line; empty for a photo without words |
| `has_photo` | the last message carries a photo |
| `from_staff` | the last message is ours |
| `last_message_at`, `waiting_since` | datetimes; `waiting_since` only while waiting for us |
| `waiting_label` | "15 min", "2 hr", "1 day" (from `age_label`) |
| `late` | true once the promise (the same day, 9:00 to 22:00 Algeria time) is missed |
| `assignee` | name of the colleague who took it, or empty; `mine` when it is the viewer |
| `topic` | what it is about, or `None`: `{label, kind, tracking_number, deadline}` |

`topic.kind`: `on_the_way`, `dispute_possible` (with `deadline`), `dispute_open`, `other`. Order while
waiting for us: parcels on their way and running deadlines first, then the longest wait.

### 2. One chat (`support_chat.html`)

| Variable | Content |
| --- | --- |
| `person` | `{id, name, email, language, language_label, verified, deliveries_count, url, is_deleted}`; `url` is empty without the right to open people |
| `chat` | `{state, waiting_since, late, assignee, mine, assigned_to_other}`, or `None` before the first message |
| `messages_list` | the newest 50 messages, oldest first (see "A message") |
| `older_url` | link to earlier messages (`?before=<id>`), or empty |
| `last_message_id` | send it back with a reply and use it to poll (`0` before the first message) |
| `poll_url` | the JSON address |
| `deal` | the delivery this is about, or `None` (see "The delivery") |
| `other_deals` | the member's other recent deliveries `{id, tracking_number, title, route, status_label, choose_url}` |
| `form` | the reply form, bound with the typed text after a refusal |
| `buttons` | the buttons that can be sent now, `[{action, label, help}]`; empty when none applies |
| `refusal` | `None`, or `{code, message}` after a refused reply |
| `may_reply` | false for one's own chat |
| `notes_panel` | the same internal notes card as the person page |

**A message**

| Field | Content |
| --- | --- |
| `id`, `at` | number, datetime |
| `kind` | `text`, `solved` (a line "Solved by Lina"), `button` |
| `from_staff` | ours or the member's |
| `author` | name (staff only: members always see "Wassla Support") |
| `body` | plain text, or empty |
| `photo_url` | the photo's page address, or empty; `photo_expired` when it was removed by the retention rule |
| `tracking_number` | set when the message is about a delivery |
| `button` | for `button`: `{action, label, done}`; `done` is true only for `open_dispute`, once a dispute exists for that delivery |
| `read` | our message was opened by the member |

**The delivery**

`{id, tracking_number, title, route, status, status_label, role, other_name, delivered_at, dispute_deadline,
can_open_dispute, dispute, url}`

`role` is what this member is in it (`sender` or `traveler`). `dispute_deadline` is set only while a
dispute can still be opened. `dispute` is `None` or `{id, status_label, active, url}`. `url` is empty
without the right to open deliveries.

**Actions.** All are `POST` to the chat's own address, with the CSRF token and an `action`:

| `action` | Fields | What happens |
| --- | --- | --- |
| `reply` | `body` (2000 characters at most, `MAX_BODY` in `apps/support/services.py`), `photo` (one image, optional), `deal` (optional), `seen` = `last_message_id`, `client_message_id` | sends; the first reply takes the chat |
| `button` | `button` = `open_dispute`, `add_evidence` or `open_delivery`, `deal`, `seen`, `client_message_id` | sends the button |
| `take` | none | the chat becomes yours, also from a colleague |
| `solve` | `seen` | the member sees "Solved"; writing again reopens it |

`client_message_id` is a fresh UUID the page is given in `form.client_message_id`. Keep it unchanged when the
same message is sent again: a double tap then sends once. The form must be `multipart/form-data`.

On success the server redirects back to the chat with a success message. **On a refusal the page is
shown again with status 409 (or 400; 410 for a deleted account, 404 for an unknown delivery, 503 if
photo storage is unavailable), `refusal` set and the typed text still in the form.** A browser never
puts back a chosen photo: say so next to the photo button after a refusal.

| `refusal.code` | Meaning | What the page says |
| --- | --- | --- |
| `support_newer_message` | the member wrote while you were typing | "Not sent yet: Amina just wrote. Your text is kept." |
| `support_taken` | a colleague took the chat meanwhile | "Lina is answering. Take over to reply." |
| `support_button_unavailable` | the delivery no longer allows that button | "This button no longer applies." |
| `support_message_empty` | no text and no photo | "Write something or add a photo." |
| `support_message_too_long` | text exceeds `MAX_BODY` (2000 characters) | "Keep the message under 2000 characters." |
| `support_photo_invalid` | not an image, or over 10 MB | "This photo can't be used." |
| `support_member_unavailable` | the account is deleted (HTTP 410) | "This account was deleted." |
| `support_delivery_unknown` | delivery does not belong to this member (HTTP 404) | "This delivery isn't theirs." |
| `support_idempotency_conflict` | same `client_message_id` reused with different content (HTTP 409) | "This message was already sent with different content." |
| `support_nothing_open` | take or solve with no open conversation (HTTP 409) | "Nothing is waiting here." |

**Polling.** `GET poll_url?after=<last id>` answers
`{"messages": [...], "last_message_id": 12, "state": "waiting_us", "assignee": "Lina", "mine": false}`, with the
message fields above (including `photo_expired`) and ISO dates. Before the first message, `state` is `null`,
`last_message_id` is `0`, `assignee` is `""`, and `mine` is `false`. Every 10 seconds while the page is visible is enough. Reading never
marks anything. `403` or a redirect to sign-in means the session ended: stop and say so.

### 3. The sender and traveler's chat during a dispute (`dispute_chat.html`)

Read only. Only that delivery, only while the dispute is open. **Every opening is written in the audit
log**, so do not load it in the background, preload it or poll it. Both members are told in the app that
the team can read the chat while the dispute is open.

| Variable | Content |
| --- | --- |
| `dispute` | `{id, tracking_number, title, url}` |
| `sender`, `traveler` | `{id, name, support_url}` |
| `messages_list` | newest 100, oldest first: `{id, at, author, side, body, photo_url, photo_expired, removed}`; `side` is `sender` or `traveler` |
| `older_url` | earlier messages, or empty |
| `opened_at` | now, for "opened by you, recorded" |

A closed dispute answers 404 and the link disappears from the dispute page.

### 4. Added to pages that exist

| Page | Variable | Use |
| --- | --- | --- |
| Dispute | `support_links` | `[{role, name, url}]`, one per side: "Write to Amina" |
| Dispute | `dispute_chat_url` | "Read their chat", or empty |
| Person | `support_url` | "Messages with Wassla Support", or empty |
| Delivery | `support_links` | same as the dispute page |
| Reported chat message | `message.photo_url` | a reported message can now be a photo |
| Overview | queue `support` | "Members waiting for an answer", a count and a link like the others |

The menu gets "Messages" under Support, with the number waiting for us.

## Photos

A photo address redirects to a private storage link that works for about 10 minutes, so use the page
address in `<img src>` and never store what it redirects to. Always give a width and height or an aspect
ratio, and an `alt` such as "Photo from Amina, 11:20".

## Staff emails

Every person who may answer gets an email when a chat starts waiting (unless they turned staff emails
off). It holds no name and no message, only "Someone is waiting", what it is about and a button to the
exact chat. Once a colleague has taken the chat, only that colleague is told about new messages. If nobody
answered after 20 minutes, everybody is reminded once. Between 22:00 and 9:00 the reminder waits for the
morning.

## Where this differs from the drawings

- The drawing shows the list and the chat side by side. The server gives two pages. A wide-screen layout can
  load the list next to the chat with the same `rows`: the chat page also gets `rows` and `tabs`.
- "Private notes" are the person's internal notes, the card that already exists. There is no second kind.
- "Opened by Lina today, 11:58, and recorded" is the viewer's own opening.
- "Hello Amina, I'm sorry…" in the answer box is an example. There are no saved replies.
- The traveler's rating is not on the delivery card.
