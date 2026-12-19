# Handoff setup prompts

- Feature code lives in mobile with edits to Home, Browse, session storage, localizations and focused tests.
- Home profile hints, Browse route alert hints and Browse identity hints are opt-in and dismissible. Category-filtered parcel searches show no route alert hint and read no alerts.
- Guests get no hint and no private read.
- The app saves only the time a suggestion appeared, locally per account. Seeing one suggestion pauses all suggestions for 14 days on that device. Only submitting a form changes server data.
- test/setup_prompts_test.dart and test/setup_alerts_test.dart cover session, eligibility, guest isolation and POST.
- Real-font 360 px captures cover English, French, Arabic right to left, dark and light, and 150 percent Arabic.
- No build or deploy.
