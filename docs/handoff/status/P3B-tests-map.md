# P3B tests: the three first-pass round files, mapped (2026-12-02)

`test/p3b_photo_round2_test.dart`, `round4` and `round5` were deleted; every test in them is
accounted for below, one row per old test declaration (the stale-marker test is one row: four
purpose cases). The rule files are the new homes:

- `p3b_pick_ownership_test.dart` — P-A
- `p3b_photo_preparation_test.dart` — P-B (joins the existing `p3b_photo_prepare_test.dart`)
- `p3b_member_boundary_test.dart` — P-D
- `p3b_one_operation_test.dart` — P-F
- `p3b_newer_truth_test.dart` — P-G

**Moved** means the assertions are unchanged and only the setup follows the new session core.
**Rewritten** means the test used a mechanism the session core removed (identity generations,
credentials, tombstones, `beginAction`, a sign-in inside the controller): the same user-visible
scenario now runs through the real `MemberBoundary`. **Deleted** is used only where an S1 test covers
the scenario with nothing photo-specific left.

## Round 2 (25 tests)

| old file | old test name | action | new file | reason or S1 test |
|---|---|---|---|---|
| p3b_photo_round2_test.dart | a sign-in while the file is being read stops the request | rewritten | p3b_member_boundary_test.dart | `a sign-in while the prepared file is being read stops the request`: the `beginAction` scope is gone; the sign-in ends and B signs in through the real boundary, no PUT, no bearer of B's |
| p3b_photo_round2_test.dart | the client refuses an upload begun under an older sign-in | rewritten | p3b_member_boundary_test.dart | same name; `identityGeneration`/`expectedIdentity` are gone, the client of a disposed container refuses after the end |
| p3b_photo_round2_test.dart | an upload that does not name an identity is unaffected | deleted | — | the optional identity the test named no longer exists; every client's requests carry its own sign-in's bearer. S1: `the bearer of a client is its own sign-in's, and none after it` (s1b_member_boundary_test.dart) |
| p3b_photo_round2_test.dart | account A to B while the photo is being prepared sends nothing | rewritten | p3b_member_boundary_test.dart | `a sign-in while the photo is being prepared sends nothing`; end and sign-in through the real boundary, prepared file deleted, nothing sent |
| p3b_photo_round2_test.dart | account A to B while the upload is in flight leaves B alone | rewritten | p3b_member_boundary_test.dart | same scenario through the boundary: A's late answer leaves B's account and photo state untouched |
| p3b_photo_round2_test.dart | does not put the old photo back after a removal | moved | p3b_newer_truth_test.dart | same assertions on the own-profile read |
| p3b_photo_round2_test.dart | with no photo change meanwhile, its answer is used as it was | moved | p3b_newer_truth_test.dart | same assertions |
| p3b_photo_round2_test.dart | does not overwrite a photo changed while it was in flight | moved | p3b_newer_truth_test.dart | same assertions; the launch is driven through the real core |
| p3b_photo_round2_test.dart | with no photo change meanwhile, the server's photo is used | moved | p3b_newer_truth_test.dart | same assertions |
| p3b_photo_round2_test.dart | is not offered for a retry | moved | p3b_photo_preparation_test.dart | same assertions (file vanished during a failed upload) |
| p3b_photo_round2_test.dart | a failure with the file still there keeps its retry | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round2_test.dart | Profile, restart, KYC, restart: the ID photo never reaches Profile | moved | p3b_pick_ownership_test.dart | same scenario and assertions on the pending-pick store |
| p3b_photo_round2_test.dart | Profile, restart, Profile: the photo is not offered | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round2_test.dart | a pick of any purpose throws away an older lost result first | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round2_test.dart | a second pick while one is open does nothing at all | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round2_test.dart | every purpose is a different marker | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round2_test.dart | a second tap cannot reserve the picker, and the first keeps its marker | moved | p3b_one_operation_test.dart | same assertions; the marker store is the fake one |
| p3b_photo_round2_test.dart | while the picker is open the buttons are not pressable | moved | p3b_one_operation_test.dart | same assertions |
| p3b_photo_round2_test.dart | replaced by another pick | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round2_test.dart | discarded | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round2_test.dart | uploaded | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round2_test.dart | removed with the photo, so a stale failed pick is gone too | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round2_test.dart | signing out | rewritten | p3b_member_boundary_test.dart | `a failed pick's prepared file is deleted at the end`: `SessionController.signOut` is gone; the sign-in ends through the core and the file of the failed pick goes |
| p3b_photo_round2_test.dart | the end of the session | moved | p3b_photo_preparation_test.dart | same assertions (container disposed) |
| p3b_photo_round2_test.dart | signing out mid-upload waits for the upload to let go | rewritten | p3b_member_boundary_test.dart | same name and assertions through the boundary: the file stays while the request reads it, then goes |

## Round 4 (15 tests)

| old file | old test name | action | new file | reason or S1 test |
|---|---|---|---|---|
| p3b_photo_round4_test.dart | exchange answers the marker it replaced; release is conditional | moved | p3b_pick_ownership_test.dart | same assertions on `SecurePendingPickStore` |
| p3b_photo_round4_test.dart | a sign-in or sign-out since the guard looked writes nothing | rewritten | p3b_member_boundary_test.dart | the identity generation is gone; `a sign-out while the pick is being given its marker opens no picker and leaves no marker` asserts no picker and no marker left |
| p3b_photo_round4_test.dart | sign-out leaves a bare tombstone, which the next pick hears of | rewritten | p3b_member_boundary_test.dart | tombstones were removed with S1 and no longer taint the next member. `a photo that arrives after the sign-in ended is deleted unseen` asserts B's first pick meets no marker and no suspicion |
| p3b_photo_round4_test.dart | sign-out with no pick open leaves nothing | rewritten | p3b_member_boundary_test.dart | `a sign-out with no pick open leaves nothing for the next pick`: the token-store unit test now runs through the boundary |
| p3b_photo_round4_test.dart | a sign-out queued behind a marker write is applied after it | rewritten | p3b_member_boundary_test.dart | `a sign-out while the pick is being given its marker opens no picker and leaves no marker`: no tombstone; the marker is released and no picker opens |
| p3b_photo_round4_test.dart | storage that refuses a write opens no picker and reads nothing | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round4_test.dart | while the picker is open: nothing is prepared or sent | rewritten | p3b_member_boundary_test.dart | `a sign-in while the picker is open: nothing is prepared or sent`; same assertions through the boundary |
| p3b_photo_round4_test.dart | while the photo is prepared: the file goes, nothing is sent | rewritten | p3b_member_boundary_test.dart | `a sign-in while the photo is being prepared: the file goes, nothing is sent` |
| p3b_photo_round4_test.dart | a pick after the credentials settled works as usual | rewritten | p3b_member_boundary_test.dart | `a pick after the member signs in again works as usual`: the new sign-in's bearer is the one that sends |
| p3b_photo_round4_test.dart | a failed upload whose file check is overtaken by a sign-in writes nothing | rewritten | p3b_member_boundary_test.dart | same name; the race runs through the boundary and the gated file check |
| p3b_photo_round4_test.dart | still carries the server's photo and removal notice | moved | p3b_newer_truth_test.dart | same assertions |
| p3b_photo_round4_test.dart | a removal notice from the server survives a failed write too | moved | p3b_newer_truth_test.dart | same assertions |
| p3b_photo_round4_test.dart | a decoder that refuses the file says the type is not accepted | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round4_test.dart | a failed preparation says so, and the picture is not blamed | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round4_test.dart | a prepared file that is not an image is a failed preparation | moved | p3b_photo_preparation_test.dart | same assertions |

## Round 5 (19 test declarations; the stale-marker test is 4 cases)

| old file | old test name | action | new file | reason or S1 test |
|---|---|---|---|---|
| p3b_photo_round5_test.dart | two identity-check taps while the first awaits storage open one picker | moved | p3b_pick_ownership_test.dart | same assertions; the held exchange is the fake store's |
| p3b_photo_round5_test.dart | a pick of another purpose waits for nobody and opens nothing | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round5_test.dart | a pick that fails frees the guard | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round5_test.dart | ${purpose.name}: a stale marker means no file (itemPhoto, ticketProof, payoutCheque, identityDocument) | moved | p3b_pick_ownership_test.dart | same four cases and assertions |
| p3b_photo_round5_test.dart | a video is held to the same rule | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round5_test.dart | a lost result found at the start taints the pick | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round5_test.dart | a clean pick returns its file | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round5_test.dart | at the guard: the picker never opens and the file is refused | rewritten | p3b_member_boundary_test.dart | the guard's sign-in check went with S1. The photo flow's no-picker outcome is asserted in `a sign-out while the pick is being given its marker opens no picker and leaves no marker`; the non-photo remnant is S1: `a KYC photo the picker returns after A ended is dropped` (s1b_member_boundary_test.dart) |
| p3b_photo_round5_test.dart | on the profile photo: the flow starts over and opens nothing | rewritten | p3b_member_boundary_test.dart | `a sign-out while the pick is being given its marker opens no picker and leaves no marker`: no picker, no PUT, clean state |
| p3b_photo_round5_test.dart | a photo that arrives after the sign-out is deleted unseen | rewritten | p3b_member_boundary_test.dart | `a photo that arrives after the sign-in ended is deleted unseen`; the file is deleted and B's next pick is clean |
| p3b_photo_round5_test.dart | B's tokens saved but B not yet published: A's file is not sent | rewritten | p3b_member_boundary_test.dart | `B's sign-in: A's file is not offered and nothing is re-sent`; no retry for B, A's file deleted, one PUT |
| p3b_photo_round5_test.dart | the same session may retry as often as it likes | moved | p3b_photo_preparation_test.dart | same assertions |
| p3b_photo_round5_test.dart | a retry after the credentials were replaced is refused | rewritten | p3b_member_boundary_test.dart | `the same member's new sign-in: the retry is gone too`; the new sign-in starts clean and A's file is deleted |
| p3b_photo_round5_test.dart | a step of an older press cannot reset the press that followed it | moved | p3b_one_operation_test.dart | same assertions |
| p3b_photo_round5_test.dart | a discard detaches the photo at once | moved | p3b_one_operation_test.dart | same assertions |
| p3b_photo_round5_test.dart | the committed store exchanges, releases and closes | rewritten | p3b_pick_ownership_test.dart | `the committed store exchanges and releases`: `closeBySignOut` and its tombstone were removed with S1; the exchange/release contract is asserted |
| p3b_photo_round5_test.dart | a write the disk refused opens no picker | moved | p3b_pick_ownership_test.dart | same assertions on the committed store |
| p3b_photo_round5_test.dart | sign-out through the token store leaves the bare tombstone | rewritten | p3b_member_boundary_test.dart | tombstones are gone; `a photo that arrives after the sign-in ended is deleted unseen` asserts the next member's pick is clean (no marker, no suspicion) |
| p3b_photo_round5_test.dart | a change of identity writes nothing to the disk | rewritten | p3b_member_boundary_test.dart | the identity generation is gone; `a sign-out while the pick is being given its marker opens no picker and leaves no marker` asserts no picker and no marker left |

## Count (first pass)

59 old test declarations (round 2: 25, round 4: 15, round 5: 19). Moved: 36. Rewritten: 22.
Deleted: 1 (round 2 `an upload that does not name an identity is unaffected`, S1 covers the
credential binding). The deleted round files hold nothing else: round 6, 7, 8 and
`p3b_removed_mechanisms_pending.dart` belong to the next run.

# Rounds 6, 7, 8 and the pending file (second pass, 2026-12-02)

Round 6, 7, 8 and `p3b_removed_mechanisms_pending.dart` are deleted; every test in them is
accounted for below. Two rule files join the set:

- `p3b_photo_slot_rule_test.dart` — P-E (a write names the version it saw, 409
  `profile_photo_changed`)
- `p3b_newer_truth_test.dart` — P-G (an older `/api/me` read answered after a write is dropped)

`P3B-A.md` section 4's three cases: case 1 is the new `a press on A's Dismiss after A's sign-in
ended removes nothing`; case 2 is `a photo that arrives after the sign-in ended is deleted
unseen`; case 3 is `a sign-in while the upload is in flight leaves B alone` (both were already in
`p3b_member_boundary_test.dart` and still pass through the real boundary).

The same actions as above: **moved** (assertions unchanged, setup follows the session core),
**rewritten** (the mechanism the test used is gone; the same user-visible scenario now runs
through the real boundary or the one read of `/api/me`), **deleted** (only where an S1 test covers
exactly the scenario).

## Round 6 (14 tests)

| old file | old test name | action | new file | reason or S1 test |
|---|---|---|---|---|
| p3b_photo_round6_test.dart | the launch is announced before the picker opens, and ended after it answers | moved | p3b_pick_ownership_test.dart | same assertions; the guard takes the fake marker store and the fake picker directly |
| p3b_photo_round6_test.dart | a picker that throws still ends the launch | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round6_test.dart | a native side that refuses the opening opens no picker | moved | p3b_pick_ownership_test.dart | same assertions; the marker is the fake pending-pick store's |
| p3b_photo_round6_test.dart | a refusal of the closing does not fail the pick | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round6_test.dart | a pick the caller no longer wants announces nothing | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round6_test.dart | without the native gate nothing is announced | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round6_test.dart | the request codes the native gate knows are the plugin's own | moved | p3b_pick_ownership_test.dart | same assertions on the pinned plugin's source |
| p3b_photo_round6_test.dart | the pinned plugin is the one the gate was written for | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round6_test.dart | a window that ends while the marker is released does not make the result believable | moved | p3b_pick_ownership_test.dart | same assertions; the slow release is the fake marker store's |
| p3b_photo_round6_test.dart | a restored session publishes the generation it was read under, and so does a sign-in | deleted | — | the identity generation is gone; a restored session publishes the account it read. S1: `two reads answered in reverse order show the newer one, and so does a restart` (s1a_session_core_test.dart) |
| p3b_photo_round6_test.dart | a press while A is being replaced by B opens no picker and sends nothing | rewritten | p3b_member_boundary_test.dart | same name; A ends, B signs in, and the press on A's Choose is delivered before the frame that removes A's tree: no picker, no PUT |
| p3b_photo_round6_test.dart | B can use the photo flow once the sign-in settled | rewritten | p3b_member_boundary_test.dart | same name; B's own sign-in sends: the PUT carries `sid-b` and none carries `sid-a` |
| p3b_photo_round6_test.dart | a removal after a sign-out sends nothing | rewritten | p3b_member_boundary_test.dart | `a press on A's Dismiss after A's sign-in ended removes nothing`: a removal press after the sign-in ended sends no DELETE |
| p3b_photo_round6_test.dart | the credentials go and the expiry follows | deleted | — | the tombstone and `TokenStore.clearIfIdentityCurrent` went with S1; ending a sign-in is one record write that never touches the pick store. A refused sign-out write keeping the member signed in is S1: `a sign-out the phone cannot store keeps the member signed in, and says so` (s1a) |

## Round 7 (16 tests)

| old file | old test name | action | new file | reason or S1 test |
|---|---|---|---|---|
| p3b_photo_round7_test.dart | a pick and a removal begun there do nothing | deleted | — | the interval between B's credentials and B being published no longer exists: an attempt starts only from signed out (S-2). The state it guarded — one member on screen with another's bearer — is S1: `an interrupted sign-in save never leaves one member on screen with another's bearer` (s1a) |
| p3b_photo_round7_test.dart | a profile read begun there is not made, and writes no snapshot | deleted | — | same S1 test: nothing is sent under another sign-in's credentials |
| p3b_photo_round7_test.dart | a profile read begun before it, answering inside it, is dropped | deleted | — | S1: `an answer to A's request that lands after the end is dropped` (s1b_member_boundary_test.dart) |
| p3b_photo_round7_test.dart | a profile update begun there is not sent | deleted | — | S1: `A's failed language save, A ends, B signs in: there is no Retry, and nothing is sent as B` (s1b) |
| p3b_photo_round7_test.dart | the removal dialog opened over A removes nothing of B's | rewritten | p3b_member_boundary_test.dart | `a removal confirmed after A's sign-in ended removes nothing and is not a success`: the dialog's confirm is delivered before the frame that removes A's tree, and no DELETE is sent |
| p3b_photo_round7_test.dart | a removal for a member who is gone is stale, not a success | rewritten | p3b_member_boundary_test.dart | same new test: nothing is removed and the screen claims no removal |
| p3b_photo_round7_test.dart | a removal under another member's bearer is refused | deleted | — | `bearerAccountId` and the client's bearer check are gone: a client asks the core for its own sign-in's bearer and sends nothing after that sign-in ends. S1: `the bearer of a client is its own sign-in's, and none after it` (s1b) |
| p3b_photo_round7_test.dart | an upload under another member's bearer is refused | deleted | — | same S1 test |
| p3b_photo_round7_test.dart | the member's own bearer goes through | deleted | — | same S1 test, positive side |
| p3b_photo_round7_test.dart | the account is read from the token and from nothing else | deleted | — | `bearerAccountId` is gone; S1: `the bearer of a client is its own sign-in's, and none after it` |
| p3b_photo_round7_test.dart | the activity is a single instance for the whole device | deleted | — | `singleTask` is S1's now; S1: `two task launches share one engine: the activity is singleTask` (s1a) |
| p3b_photo_round7_test.dart | a second sign-in that fails leaves the member able to act | deleted | — | a sign-in starts only from signed out, so a failed attempt leaves no signed-in member behind; trying again after a refusal is S1: `a second attempt while the first waits starts nothing, and the first can be tried again after its refusal` (s1a) |
| p3b_photo_round7_test.dart | a removal in flight across a sign-in of the same member frees the controls | rewritten | p3b_member_boundary_test.dart | `a removal in flight at the end of A's sign-in leaves B's controls usable`: the held DELETE answers after the end, the answer is stale, and B's controls are idle |
| p3b_photo_round7_test.dart | a sign-out while the opening is announced opens no picker | rewritten | p3b_member_boundary_test.dart | same name; the sign-out is A's end through the core, the gate is the real Android gate, and the release is announced |
| p3b_photo_round7_test.dart | a caller that no longer wants the pick opens no picker | moved | p3b_pick_ownership_test.dart | same assertions |
| p3b_photo_round7_test.dart | a build with no native gate opens no picker | moved | p3b_pick_ownership_test.dart | same assertions (the gate flag is per-guard now) |

## Round 8 (17 tests)

| old file | old test name | action | new file | reason or S1 test |
|---|---|---|---|---|
| p3b_photo_round8_test.dart | a tap on A's Dismiss, after B is published and before the next frame, removes nothing of B's | rewritten | p3b_member_boundary_test.dart | `a press on A's Dismiss after A's sign-in ended removes nothing`: pointer down, A ends, B signs in, pointer up; no DELETE, B's photo is kept, no removal notice |
| p3b_photo_round8_test.dart | a tap on A's Remove, likewise, opens no dialog and removes nothing | rewritten | p3b_member_boundary_test.dart | `a press on A's Remove after A's sign-in ended opens no dialog and removes nothing` |
| p3b_photo_round8_test.dart | a press on the member who is still shown goes through | deleted | — | testing `_drawnFor`'s positive path; the positive path is the slot rule's own: `the DELETE carries the version of the notice` (p3b_photo_slot_rule_test.dart) presses Dismiss for the member still shown and asserts the DELETE |
| p3b_photo_round8_test.dart | a source chosen after the session ended under the sheet opens no picker and throws nothing | rewritten | p3b_member_boundary_test.dart | `a source sheet open at the end of A's sign-in opens no picker and throws nothing`: the sheet goes with A's tree (S-4), and nothing is opened or thrown |
| p3b_photo_round8_test.dart | the DELETE carries the version of the notice | moved | p3b_photo_slot_rule_test.dart | same assertions |
| p3b_photo_round8_test.dart | the DELETE of a removal carries the version of the photo | moved | p3b_photo_slot_rule_test.dart | same assertions |
| p3b_photo_round8_test.dart | a notice already replaced elsewhere is not dismissed: the profile is read again and nothing is said | moved | p3b_photo_slot_rule_test.dart | same assertions (409 `profile_photo_changed`) |
| p3b_photo_round8_test.dart | a removed photo without a version is no photo at all | moved | p3b_photo_slot_rule_test.dart | same assertions |
| p3b_photo_round8_test.dart | B saved and was overtaken, C is refused: B is shown, not A | deleted | — | a sign-in over a signed-in member no longer exists (S-2); the bad state it guarded is S1: `an interrupted sign-in save never leaves one member on screen with another's bearer` (s1a) |
| p3b_photo_round8_test.dart | the same, from the sign-in screen: the guest is signed in as the member whose credentials were saved | deleted | — | a guest signs in through the real screen and the app shows that sign-in; S1: `"sign in to continue" resumes only the flow that asked; a guest's client kept from before fails with "session ended"` (s1b) |
| p3b_photo_round8_test.dart | a refusal with nothing overtaken leaves the member shown, able to act | deleted | — | an attempt starts only from signed out; a refused attempt releases and can be tried again — S1: `a second attempt while the first waits starts nothing, and the first can be tried again after its refusal` (s1a) |
| p3b_photo_round8_test.dart | storage that fails before anything changed leaves the member shown, able to act | deleted | — | there is no signed-in member during an attempt; a sign-in the phone cannot store did not happen — S1: `a sign-in the phone cannot store did not happen` (s1a) |
| p3b_photo_round8_test.dart | storage that fails after the credentials changed ends the local session, and clears what it holds | deleted | — | the core writes one record in one step, so "credentials changed, then storage failed" cannot happen; S1: `a sign-in the phone cannot store did not happen` and `tokens issued and not stored: that sign-in is ended on the server, once` (s1a) |
| p3b_photo_round8_test.dart | a role context that cannot be kept does not undo the sign-in | rewritten | p3b_member_boundary_test.dart | same name; B signs in from the guest's screen with a keystore that refuses the role context, and B is published and can pick |
| p3b_photo_round8_test.dart | for a member who is gone it is not applied, and sends nothing | deleted | — | the `bool` return is gone and no member is signed in during another's attempt; a language save or name draft of A never goes as B — S1: `A's failed language save, A ends, B signs in: there is no Retry, and nothing is sent as B` and `a dialog, a sheet and a name draft at A's end: after B signs in none of them is there, and the draft is never sent` (s1b) |
| p3b_photo_round8_test.dart | an answer that comes back after the member left is not applied | deleted | — | S1: `an answer to A's request that lands after the end is dropped` (s1b) |
| p3b_photo_round8_test.dart | for the member who asked it is applied | deleted | — | the positive path of the language save, covered by `changing the value PATCHes /api/me with the wire string` (communication_language_test.dart); the `bool` it asserted is gone |

## The pending file (6 tests)

| old file | old test name | action | new file | reason or S1 test |
|---|---|---|---|---|
| p3b_removed_mechanisms_pending.dart | a refresh begun before a completed PUT | rewritten | p3b_newer_truth_test.dart | `a refresh begun before a completed PUT does not put the old photo back`: the held read answers last and is dropped by `SessionController._read` |
| p3b_removed_mechanisms_pending.dart | a refresh begun before a completed DELETE | rewritten | p3b_newer_truth_test.dart | `a refresh begun before a completed DELETE does not put the old photo back` |
| p3b_removed_mechanisms_pending.dart | the rest of a late read still applies | rewritten | p3b_newer_truth_test.dart | `a late read answered after the write is dropped whole, name and all`: R9 drops the older answer whole, so the name does not apply either |
| p3b_removed_mechanisms_pending.dart | a refresh begun after the write is believed | rewritten | p3b_newer_truth_test.dart | same name; the removal uses the current controller and the read after it is shown |
| p3b_removed_mechanisms_pending.dart | signing in as someone else starts from nothing | rewritten | p3b_member_boundary_test.dart | same name; A's failed pick and its failure notice are not in B's state |
| p3b_removed_mechanisms_pending.dart | the account with a replaced photo, through Account.withPhoto | deleted | — | `Account.withPhoto` went with the controller's photo merge (R9); nothing user-visible is left, and the contract test of `/api/me`'s photo still runs in contract_test.dart |

## Count (second pass)

53 old test declarations (round 6: 14, round 7: 16, round 8: 17, pending: 6). Moved: 15.
Rewritten: 16. Deleted: 22. New tests carrying those rows: 11 in `p3b_pick_ownership_test.dart`,
10 in `p3b_member_boundary_test.dart`, 4 in `p3b_photo_slot_rule_test.dart` (new file) and 4 in
`p3b_newer_truth_test.dart`.
