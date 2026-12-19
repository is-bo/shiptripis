# Phase setup prompts

Contextual opt-in setup hints from codex/setup-prompts into codex/wassla-next.
- Home shows a profile hint for signed-in members with a visible discoverable profile and no usual routes.
- Two-city Browse searches for trips or parcels show a route alert hint without a matching alert. Category-filtered parcel searches are skipped: category alerts are unsupported, so they show no route-only hint and read no alerts.
- Unfiltered populated Browse parcels show an identity hint for unverified traveler-role members without an active trip or review underway.
- Hints are dismissible and open the existing profile editor, editable route alert sheet or ID check.
- The app saves only the time a suggestion appeared, locally per account. Seeing one suggestion pauses all suggestions for 14 days on that device. Only submitting a form changes server data.
- Guests see no hint and no private read. Partial filters and unrelated roles read nothing private.
- test/setup_prompts_test.dart and test/setup_alerts_test.dart cover session, eligibility, guest isolation, category-skipped searches and POST.
- Real-font 360 px captures cover English, French, Arabic right to left, dark and light, plus 150 percent Arabic via a local QA fixture.
- No build or deploy.
