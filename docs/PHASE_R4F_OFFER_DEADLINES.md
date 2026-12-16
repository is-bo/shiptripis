# Counteroffers and deadlines

The app sends just a price for a counteroffer. The API discards any extra note and the service stores an empty string. Sender proposals and sender price increases keep their notes.

Acceptance and price changes recheck expiry after taking the locks. The same time is used for compatibility. Acceptance also checks identity verification at that instant. The lock order stays the same.

Tests cover the app request, both server paths and the deadline passing during a real PostgreSQL row lock for all three actions.
