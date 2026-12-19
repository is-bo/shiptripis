# Route alert offers

The opt-in form from #234 now also appears after publication. It offers new parcels to a traveler who just published a trip and new trips to a sender whose paid parcel is open. A signed-in member can also start from an empty search with two different cities.

Only confirming the form saves an alert. It follows the selected direction between catalogue cities on any date. A failed save can be retried. Profile still manages saved alerts.

The prompt checks ownership after publication, role, listings availability, existing alerts and the ten-alert limit including people. It shares the existing fourteen-day pause per account on the device. The server still controls matching, delivery and push preferences.

Focused Flutter tests covered both publication screens, empty searches, confirmation, retry and returning to the inbox from either kind of route alert. Payment event and recipient navigation tests also passed. English, French and Arabic widget previews covered 360 px layouts.

Verify push delivery and physical Back on a device before release. No app build or deployment was performed.
