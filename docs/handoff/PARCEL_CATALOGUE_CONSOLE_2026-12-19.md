# Parcel catalogue editor · 19 December 2026

The [staff editor](../PHASE_PARCEL_CATALOGUE_CONSOLE.md) is under **Business settings →
Parcel catalogue**. It uses the existing model and the effective approval, proof and weight
helpers from [the server contract](PARCEL_PROOF_WEIGHTS.md). The editor never accesses
uploaded files or decides paid cases.

New categories start inactive. The key and parent become permanent when saved. A parent
that is off or blocked for a destination still restricts all children. A child can inherit
or explicitly override each of approval, proof and weight. Required proof always forces
review. The proof instructions are public and must be provided in English, French and Arabic.

The Books child and prescription prompt in the screenshots are local examples. No live
category was changed. Keep proof requirements off until the relevant clients can upload
the files and the owner approves activation.
