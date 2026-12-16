# Schedule changes, ticket decisions and trip cancellation

Applied changes move the pickup used in the app, cancellation quote and no-show window. They preserve the original agreement and the gap between pickup and departure. Pending changes, including a single acceptance on a shared trip, leave the rules unchanged.

Ticket decisions use the leg revision from the review screen or staff API. The server locks the leg before the ticket and refuses a stale revision. A ticket uploaded during an edit is discarded if the revision or trip state changed before attachment.

Cancelling a trip schedules a single durable job in the same transaction. The worker expires pending offers and closes their negotiations once. Acceptance checks the cancelled trip under lock while cleanup waits. Existing reservation release and its recovery sweep remain in place.
