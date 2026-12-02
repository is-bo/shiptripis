# P3B: profile photos in the app, chat included (finished 2026-12-02)

Ismail's phone test of 2026-11-24: "Is there no option for profile pictures? Add it." Built on the server of
P3A (`docs/PHASE_P3A_PROFILE_PHOTOS.md`) and P3C (`docs/PHASE_P3C_CHAT_PHOTOS.md`). Finished by briefs P3B-A
and P3B-B of the loop-end plan (`docs/handoff/LOOP_END_PLAN.md` 5.5) on the session core of S1
(`docs/PHASE_S1A_SESSION_CORE.md`, `docs/PHASE_S1B_MEMBER_BOUNDARY.md`). Eight review rounds of history stay in
git; this file is the final design. Nothing is deployed by this change.

## The owner's rules, as built

| Rule (Ismail, 2026-11-24) | Where |
| --- | --- |
| Optional photo: add, change, remove | Profile, "Profile photo" section (`features/profile/profile_photo_section.dart`) |
| Everyone sees a photo, guests included, wherever the person appears by first name | `AppAvatar(photo:)` on every surface below |
| No staff pre-check, so no "waiting" state | none built; a valid upload shows at once |
| Staff removal shows "removed by Wassla" with the reason | the section's notice, with "Dismiss" |
| Photos in the chat list and the chat header | `_ThreadRow`, `AppTopBar.titleLeading` |
| No "Report this photo" | none built |

## The profile section

Since U2 (2026-12-02) these states are reached from the picture at the top of Profile, not from a
separate section: see `docs/PHASE_U2_PROFILE_PHOTO_AND_PUSH.md`.

| State | What the member sees |
| --- | --- |
| Empty | initials, "Take a photo", "Choose from library" |
| Uploading | the picked file as a centred square with a progress ring, buttons disabled |
| Active | the photo, "Change photo" (camera or library sheet), "Remove photo" (asks first) |
| Removed by Wassla | a notice with the reason, "Dismiss", and the two upload buttons |
| Too large, unsupported type, account inactive | the message; the file is dropped, no retry |
| Storage unavailable, offline, general error | the file stays selected, "Try again" |
| **Photo changed (new)** | "Your photo changed since this page opened. This is the current one: try again to replace it." The account is read again, the file stays, "Try again" replaces the photo now shown |
| Camera refused, file gone, pick blocked, result not provably this pick's, preparation failed | the matching message; nothing unverified is shown or sent |
| A failed replacement of an active photo | the error, "Try again", "Change photo", "Remove photo", "Discard this photo" |

## Where a photo is drawn

Cards, trip preview sheets and the trip details sheet (`TravelerPanel`, `features/common/trip_details.dart`,
now takes `photo`), request cards and the request preview sheet, Find Travelers and Matches, the person page,
route alerts, the negotiation header and proposal rows, chat list rows and the chat header, and the member's
own passport card. The fields are `PublicPerson.photo`, `RequestCard.senderPhoto`, `CandidateTraveler.photo`,
`RouteAlert.subjectPhoto`, `Match.counterpartyPhoto`, `ChatThread.counterpartyPhoto` and `Account.photo`.

## The rules and their one mechanism each

| Rule | Mechanism | Where | Tests |
| --- | --- | --- | --- |
| P-A. A picker result belongs to its own pick | `PickGuard`: one pick at a time for the whole app, reserved before its first await; a durable marker (purpose and nonce) written before the picker opens; any lost result consumed and deleted; a tainted pick, or one within 30 s of a taint, is refused. Every picker of the app goes through it. On Android, `MainActivity` drops a restored result no launch of this run is waiting for (`wassla/pick_launch`) | `core/media/pick_guard.dart`, `core/session/pending_pick_store.dart`, `PickLaunchGate.kt`, `PickMarkerStore.kt` | `p3b_pick_ownership_test.dart`, `PickLaunchGateTest.kt` |
| P-B. A photo is prepared once, small and clean | one platform method `wassla/photo_prepare`: upright (all eight EXIF orientations), long edge at most 1024 px, no metadata, sRGB, a new file per pick; decode bounded before decoding; the type read from the bytes | `core/media/photo_prepare.dart`, `PhotoPrepare.kt`, `PhotoGeometry.kt`, `JpegMetadata.kt`, `AppDelegate.swift` | `p3b_photo_preparation_test.dart`, `p3b_photo_prepare_test.dart`, `PhotoGeometryTest.kt`, `JpegMetadataTest.kt` |
| P-C. Avatars load once per version | images cached by `version`, never by the signed address; one load per address; a failed load shows initials | `core/media/avatar_cache.dart` | `p3b_avatar_cache_test.dart`, `p3b_avatar_test.dart` |
| P-D. An action never outlives its member | S1's member boundary: the photo controller lives in the member's container, which is disposed when the sign-in ends; the API client is that sign-in's. P3B has no account-switch code of its own | `app/profile_photo_state.dart` (`ref.mounted`) | `p3b_member_boundary_test.dart` |
| P-E. A write names the state it saw | the server gives every upload and every staff removal a new `version`; a member's replace, remove or dismiss on an existing row must carry `?version=` of what was shown, else 409 `profile_photo_changed` under the member lock, and a refused replacement releases the object it uploaded | `apps/accounts/photos.py`, `MePhotoView`; phone `AuthRepository.uploadPhoto/removePhoto` | `test_p3a_profile_photos.py`, `test_p3a_photo_removal.py`, `p3b_photo_slot_rule_test.dart` |
| P-F. One photo operation at a time | each command (pick, retry, discard, remove, dismiss) is accepted or refused before its first await and marks the controller busy in the same call; the controls are keyed by the shown version, so a held press ends when it changes | `profile_photo_state.dart`, `profile_photo_section.dart` | `p3b_one_operation_test.dart` |
| P-G. A newer truth wins | the account snapshot is the one owner of the member's photo (R9): a stored upload, a removal and a 409 make it read `/api/me` again, and an older read is dropped; nothing sets the photo from a write's answer. The own public profile drops a write's answer that a newer build overtook | `SessionController.refreshAccount`, `app/discovery_state.dart` | `p3b_newer_truth_test.dart` |

Other behaviour: one `PUT /api/me/photo` per press, never retried by the app; any HTTP 413 is "too large";
the state lives in a provider because the Profile list is lazy; no prepared file outlives its pick, its
discard, its upload or the member's container.

## What P3B-A removed

`MemberScope`, `beginAction`, `isCurrent`, the credential owner and the failed-sign-in settlement, `_drawnFor`,
`photoWrites` and the photo merge in the session, the bearer-account check in the client, the token store's
pending-pick methods and the sign-out tombstone, `Account.withPhoto`, and the client's `no_replay` and
decode-after-status additions. S1 owns account switching. The phone part of the change shrank from +3731/-166
to +3065/-357 lines in `mobile/lib` (857 net lines less), and from +13823/-201 to +12627/-510 in `mobile`
overall. Every old test's fate is in `docs/handoff/status/P3B-tests-map.md`.

## Decisions taken in P3B-B

- **A retry after "photo changed" replaces the photo shown at the retry press**, not the one of the first
  pick: the member has seen the current photo and chooses to replace it.
- **The upload's 409 keeps the prepared photo** with a message, instead of dropping it silently.
- Server tests that encoded the old rule (a Dismiss naming the version staff removed; a write with no
  version on an existing row) were rewritten to the new rule, not deleted.

## Known limits

- A 401 on an upload refreshes the token; the client then cannot send the same multipart body again, so
  the member sees "Try again" and the next press goes through. The file is never sent twice.
- A 413 whose body is not JSON but is labelled `application/json` reads as a general failure, not "too
  large". A proxy's 413 labelled as HTML or text reads correctly.
- Two devices of one member uploading to an empty slot: the last one wins (plan AR-8).

## Evidence

| Check | Result |
| --- | --- |
| `flutter analyze lib test` | no issues |
| Photo, S1, contract and isolation tests (local, `--concurrency=1`) | all pass, except the four S1 "mechanical checks" that fail only on Windows (path separators, CRLF) and pass on CI |
| Django `test_p3a_profile_photos.py`, `test_p3a_photo_removal.py` (PostgreSQL) | 47 passed |
| CI on the pull request | see the pull request |

Screenshots (`docs/screenshots/p3b/`, English `en-` and Arabic `ar-`, 360 px, re-rendered from the current
code with a throwaway golden rig): `profile-photo-1-empty` to `-7-remove-confirm`, `-9-failed-replacement`,
`-10-photo-changed` (new), `request-preview-sheet`, `trip-card`, `find-travelers-card`, `trip-details-sheet`
(new), `person-page`, `proposal`, `chat-list`, `chat-header`.

## Handoff

- **Deploy:** the server change (P-E) needs a deploy with Ismail's OK; the phone needs a new build. There is
  no migration.
- **Device checks still owed at the next phone build** (the Android code compiles and its Gradle tests run
  in CI; the iOS code is built only by the "Build iOS" workflow; neither has run on a device): a 48 MP JPEG and a camera photo upright, no out-of-memory; a large HEIC on both platforms; a
  panorama; the eight EXIF orientations, mirrored ones included; a transparent PNG on white; Android "Don't
  keep activities" with the camera open, then Profile, restart, identity check, restart, Profile: the selfie
  never appears as the profile photo; prepare the same input twice on an Android phone and on an iPhone and
  get the same upright result; iOS launches with the scene manifest; no `wassla-photo-*.jpg` left after a
  kill and relaunch.
- **Ismail's step:** update the Google Play "Data safety" form (photos are now collected, optional).
- **Left out on purpose:** a crop tool, a push when staff remove a photo, a "report this photo" button.
