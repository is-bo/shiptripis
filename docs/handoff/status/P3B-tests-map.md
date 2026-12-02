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

## Count

59 old test declarations (round 2: 25, round 4: 15, round 5: 19). Moved: 36. Rewritten: 22.
Deleted: 1 (round 2 `an upload that does not name an identity is unaffected`, S1 covers the
credential binding). The deleted round files hold nothing else: round 6, 7, 8 and
`p3b_removed_mechanisms_pending.dart` belong to the next run.
