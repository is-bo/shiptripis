# Merge the mobile design system with Bold Text intact

The mobile design system (PR #190) is merged with Astra's look unchanged, and the phone's Bold Text accessibility setting still works. The owner had asked for the font weight to be set a second way, inside the variable fonts. The independent review found that this stopped Bold Text from making text bold, and on the pinned Flutter version it changed nothing visible: renders with and without it were pixel-identical in English and Arabic. The owner left the method to us, so the extra setting was removed. New tests check that no style pins the font weight axis, and that Bold Text draws theme and helper text bold in English and Arabic. With the extra setting put back, these tests fail.

PR #190 passed every check on the pull request, Schema drift included. Physical devices were not tested.
