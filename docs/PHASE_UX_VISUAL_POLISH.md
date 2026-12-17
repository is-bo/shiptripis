# Mobile visual polish (2026-12-17)

Ismail found the redesigned app flat: cream on cream, every card and button the same weight. This
pass changes the look only; layout, steps and server behaviour are unchanged. He approved it from
before/after screenshots (project files `ux-redesign/polish/`) before anything was pushed.

## What changed

- **Tokens** (`mobile/lib/design/tokens.dart`): new `sending` / `onSending` (sun) and `carrying` /
  `onCarrying` (navy; lapis in dark mode). Light cards are a step lighter than the ground
  (`surface` = parchmentLift, `surfaceRaised` = white) with a deeper card shadow. Dark `brandSoft`
  is lifted so soft fills sit above a dark card instead of below it.
- **Buttons**: `AppButtonVariant.secondary` is a soft brand fill instead of an outline. List cards
  use it; on Home only the first (most urgent) attention card keeps the ink primary.
- **Home**: "Send a parcel" is a solid sun tile, "I'm traveling" a solid navy tile. Attention cards
  carry a rail in the side's colour.
- **Sending / carrying**: one shared `PerspectiveTag` pill (`features/common/parcel_context.dart`)
  replaces three copies (Home, parcel page, chat).
- **Status badges**: the situation sentence on Home and on parcel cards is a `StatusPill`.
  `dealSituationCopy` (`features/common/next_step.dart`) gives the tone: you act (action), someone
  else does (waiting), on its way (progress), delivered (good), problem (bad), closed (neutral).
- **AppCard** gains `rail` (non-status edge colour) and `color` (fill).
- **Screenshots**: `saveUxScreenshot` waits for asset images, so the Wassla mark is in the
  pictures; Home has a dark-mode screenshot.

## Tests rewritten

Two tests looked for the secondary button as an `OutlinedButton` or for a single `FilledButton`
(`find_travelers_partial_test.dart`, `phase_j7c_guest_payer_test.dart`); they now find the filled
buttons. The rule they check (one PATCH; 48 dp targets) is unchanged.
