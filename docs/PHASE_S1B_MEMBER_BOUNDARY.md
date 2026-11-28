# S1-B: the member boundary

Brief `docs/handoff/builders/S1-B.md`, loop-end plan section 5.4, rule S-4 (and rule R7: one
client per sign-in). Branch `claude/s1-session-core`, after S1-A on the same branch and pull
request. Phone only. Nothing deployed, no app build.

## The rule

S-4. A member's screens end with the member's sign-in. Everything a screen started, kept or
holds belongs to one sign-in, and nothing of it can act once that sign-in has ended.

## The one mechanism: `MemberBoundary` (`mobile/lib/app/app.dart`)

`main()` creates the session core, the push messaging handle and the device settings (language
and theme, `DeviceSettings` in `app_settings.dart`) once, outside every container, and runs
`MemberBoundary(session, container: () => ProviderContainer(...), child: ShipTripApp())`.

- The boundary owns the provider container and builds the app under
  `UncontrolledProviderScope(key: ObjectKey(container))`.
- When the sign-in it saw ends (the core's current `sid` is no longer that `sid`), it builds a new
  container and rebuilds at once: the new key gives a new app subtree, so no route, dialog,
  sheet, text field, gesture or widget state of the old tree survives. A pointer that went down
  on the old tree lands on nothing.
- The old container is disposed after that frame, and is never told of the end: its session
  controller does not publish the signed-out state (it only stops listening and removes the role
  context). Everything in it is disposed: the router and its navigator key, the API client, the
  sockets, the live updates, every timer.
- A guest who signs in keeps the tree (no sign-in was seen to end), so "sign in to continue"
  still resumes the one flow that asked, through the router's return location.
- Language and theme are read from `DeviceSettings`, so the frame after the reset shows the same
  language and theme as the frame before.

## What is bound to one sign-in

- **The API client** (`apiClientProvider`, `signInClient` in `session.dart`). One per container,
  built for the container's sign-in (`memberSignInProvider`: the `sid` the container started
  with; a guest's container takes the `sid` of the sign-in that follows). It asks the core for
  the access token of its own `sid` only (`accessFor`), sends nothing once that sign-in is not
  current, drops an answer that arrives after it ended, and fails with the typed `SessionEnded`
  (a cancelled `ApiException`). A guest's client fails the same way once a member signs in. It
  is closed when its container is disposed.
- **The sockets** take their token through the client of their sign-in (`bearer`), so after the
  end they get none and cannot reconnect; they close when the container is disposed.
- **The session controller** ends only the sign-in it shows: `signOut()` and `accountDeleted()`
  of A's controller after B signed in end nothing.
- **Google's own account** is signed out when a container whose sign-in ended is disposed, so
  the next person on a shared phone is offered the account picker.
- **No widget state is shared between trees.** The root navigator key lives inside
  `routerProvider`; there is no top-level `GlobalKey` in `mobile/lib` (mechanical check).
- **Every call into the core names its sign-in** (`end(sid, ...)`, `replaceTokens(sid, ...)`,
  `updateAccount(sid, ...)`, `signedIn(attempt, ...)`), and no caller names "whoever is current"
  (mechanical check).

## The sign-in controls (`mobile/lib/features/auth/`)

The password sign-in, the sign-up and the Google and Apple buttons all show the core's one busy
state (`SessionCore.busy`); their four separate busy flags are gone. "Tokens issued, could not be
saved" (`SessionNotSaved`) is shown, translated: on the sign-in form and under the social buttons
as the form's error, on sign-up as a message. No new strings (S1-A added the copy in English,
French and Arabic).

## What was removed

`_leavePrivateScreens` and `_stackLocations` in the router (the member's private screens now end
with the tree), the top-level `_rootNavigatorKey`, the four busy flags, the client's per-call
`sid` and its `signInKey` (the client is one sign-in's), and the sign-out branch of
`SocialAuth._sessionChanged`.

## Behaviour that changed

After any end (sign-out, refusal, deleted account) the app opens on Home, as a guest: a sign-out
from Profile no longer stays on guest Profile, an expiry on a public screen no longer stays on
that screen, and an expiry on a private screen no longer offers sign-in on top with a return to
it. The notice on Home says the session ended (or the account was deleted) and offers sign-in. A
push opened in the one frame of the reset can be lost; opening it again works.

## Tests

`mobile/test/s1b_member_boundary_test.dart`, through the real app, its real router and real
screens, built by the boundary as `main()` builds it:

| Brief case | Test |
|---|---|
| Pointer down, `end`, pointer up: nothing runs | "pointer down on A's email-language row…", "…public-profile consent…" |
| A dialog, a sheet and a draft at `end`, then B: none there | "a dialog, a sheet and a name draft at A's end…" |
| A's delayed deletion or sign-out after B: nothing | "A's account deletion answered after B signed in…", "A's controller, signing out or deleting after B signed in, ends nothing" |
| KYC and cheque files, name and language retry, consent: nothing of A sent as B | "the cheque photo and form of A…", "a KYC photo the picker returns after A ended is dropped", "A's failed language save…", the name draft and consent tests |
| An open socket at `end` closes, no reconnect | "an open socket at A's end closes and does not reconnect" |
| A native result after the reset is dropped | the KYC picker test |
| Old client and old `ref` get "session ended" | "an old client and an old ref after the end…", "an answer to A's request that lands after the end is dropped" |
| "Sign in to continue" resumes only the flow that asked | "\"sign in to continue\" resumes only the flow that asked…" |
| Language and theme identical across the reset | "language and theme are identical on the frame before and after the reset" |
| The controls read the core | "tokens issued and not saved: the password screen says so", "one busy state…" |
| Mechanical | "no top-level GlobalKey in lib", "no mutating call into the core without a sid" |

An old `ref` read after the frame that disposes its container throws Riverpod's own `StateError`;
before that frame it reaches the old client, which answers `SessionEnded`.

`test/support/harness.dart` builds every pumped screen inside the boundary (`pumpApp`), and whole-
app tests use `pumpMemberApp` and `shownContainer`; `afterEnd` in `fake_api.dart` is the boundary
for a plain container test.

## Evidence

| Finding | Red (before) | Green (this branch) |
|---|---|---|
| P3B r8 blocker 1: pointer down on A's control, a rebuild publishes B, the release runs B's callback | `RED P3Br8-B1` on the S1-A head `8a58d5f` (one container for every member): `PATCH /api/me {preferred_language: fr}` sent with B's bearer | "pointer down on A's email-language row…" and "…public-profile consent…" |
| P3B r8 blocker 3: the name draft and the language retry take their scope when submitted | `RED P3Br8-B3` on `8a58d5f`: A's draft still on screen after B signed in; A's Retry sent `PATCH /api/me` as B | "a dialog, a sheet and a name draft…" and "A's failed language save…" |

P3B's photo section is not on `main`; P3B runs these cases again with it on screen (brief
section 4), so the red tests use the same mechanism on controls that exist here. They ran in a
local worktree of `8a58d5f` only; their text is in the pull request.

Tests rewritten to the new rule (the pull request lists each): 32 tests in 12 files, and five of
S1-A's, read the signed-out state, or signed the next account in, in the container of the sign-in
that ended. They now do it in the container the boundary builds next, and the tests of where the
person lands expect Home.

Whole mobile suite: 1,779 tests pass locally, `flutter analyze --fatal-infos` and `dart format`
are clean. Screenshots, 360 px at 2x, English and Arabic: `docs/screenshots/s1b/` (sign-in with
tokens not saved, sign-in with every control busy, sign-up with tokens not saved).

## For the phone test

On a device, after S1-A's checks: sign in as A, open a private screen (Notifications) with a sheet
on it, and sign out. Close the app and open it: Home, as a guest, nothing of A. Sign in as a
second member, B: none of A's screens, drafts or pushes are there, and tapping an old push of A's
shows B nothing of A's.
