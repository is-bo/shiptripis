# U2: the photo on the Profile card, and why push did not arrive (N-01, N-10)

Second-round test findings of 2026-12-02, second group. Review:
"Second-round test findings: review" (N-01, N-10 sections). Built by the lead (Opus) with DeepSeek at
max effort. Nothing is deployed by this change.

## N-01: the profile photo is managed from the picture at the top of Profile

Before, the photo was shown twice on Profile: a small picture in the card at the top that could not
be tapped, and further down a separate "Profile photo" block with its own frame, help text and
buttons, which read like a settings row.

Now (`features/profile/profile_photo_section.dart`):

- **The picture at the top is the control.** `ProfilePhotoAvatar` sits in the passport card where the
  plain avatar was, with a small camera badge. The whole 64 dp picture is one button ("Profile photo").
- **Tapping it opens a sheet with only the actions that apply:** "Take a photo" and "Choose from
  library" always; "View photo" and "Remove photo" only when the member has a photo ("View" only when
  the server could sign its address). The sheet's subtitle is the help text (who sees the photo).
  Remove asks the same confirmation as before. "View photo" shows the photo large in a dialog with
  "Close".
- **The separate block is gone.** What it said now sits right under the card, and only when there is
  something to say (`ProfilePhotoNotices`): "Wassla removed your photo" with the reason and Dismiss; an
  upload that failed, with "Try again", or "Dismiss" when it cannot be retried; and "Discard this
  photo" while a failed pick is kept.
- **While a photo uploads**, the card's picture shows the picked file with the progress ring and is
  announced as "Uploading your photo…"; it cannot be tapped until the upload ends. While a photo is
  being removed it shows a spinner.
- The verified tick no longer sits on this one picture, because the camera badge takes that corner;
  the "ID verified" marker right beside it says the same.
- The photo controller (`app/profile_photo_state.dart`) is unchanged: every upload, race, version and
  ownership rule of P3B holds as before. Only the way to reach each action changed.
- The format rule ("JPEG, PNG or WebP, up to 10 MB…") is no longer shown: the app turns every picked
  picture into a JPEG of at most 1024 px before upload (`core/media/photo_prepare.dart`), so it never
  applies to a member, and on a small phone with large text it squeezed the sheet's options.
- Strings: `profilePhotoView` added in English, French and Arabic; `profilePhotoChange`,
  `profilePhotoPreview` and `profilePhotoFormatRule` removed (no longer used).

Not built: a zoomable photo viewer, and showing a kept failed pick in the card (the card shows only the
photo others see; the notice says the pick is still selected).

## N-10: push notifications did not arrive

**Cause, from the test server (read-only, 2026-12-02).** Push sending is switched off on the server:
`FCM_ENABLED=false` in the server configuration. With it off, Django never queues a push and the Go
sender does not start, so no phone gets a notification while the app is closed. Everything else is in
place:

- the Firebase Admin key is on the server and belongs to the same Firebase project as the app
  (`waa-eefab`);
- the phone app has the Firebase settings built in (checked inside the test APK of 2026-11-29);
- phones register for push: 7 registrations, 6 active, the latest on 2026-12-02.

**No code change.** Ismail decided (2026-12-02) to switch push on at the end, with the deploy of all the
round-2 fixes. Steps then, with his OK: back up `stack.env`, set `FCM_ENABLED=true`, run
`vps validate`, restart the stack, then test on a phone with the app open, in the background and
closed (one notification each, no duplicate, nothing private on the lock screen), as in
`docs/PUSH_NOTIFICATIONS_RUNBOOK.md` ("Safe activation and operations").

## Checks

- `flutter analyze`: no issues.
- Photo tests updated to reach each action through the sheet (the P3B files: every scenario, device and
  language kept) and 7 new tests in `test/u2_profile_photo_sheet_test.dart`. The layout test now loads
  the app's real fonts, so the sheet is measured with real text rather than the square test font.
- Whole Flutter suite on Windows: everything passes except four "mechanical checks" in
  `s1a_session_core_test.dart` and `s1b_member_boundary_test.dart` that compare `/` paths and LF line
  endings and fail only on a Windows checkout; CI on Linux is the gate.
- The avatar is its own accessibility node ("Profile photo", a button), not merged into the card's.
- Screenshots in English and Arabic at 360 px: `docs/screenshots/u2/`.

## Handoff

- Owed after merge: deploy (Ismail's OK), a phone build, and on the phone: tap the picture, take and
  choose a photo, view it, remove it.
- Push: switch on at the final round-2 deploy (above), then the phone test.
