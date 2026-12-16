# Recovery after a mobile interruption

The app still renews a token near expiry before uploading. A 401 on a completed request permits one replay with fresh multipart streams for the same sign-in. The original operation key, cancellation token and progress callback stay on the request. Profile photo replacement retains its existing manual retry after renewal. A lost response never retries a write. Temporary refresh failures retain their connection, timeout, server or throttling state, including the server's requested delay. A refused refresh still ends the matching sign-in.

The delivery payment screen shows the existing retry state if it cannot load the delivery. A viewer outside the deal gets the existing access refusal. Neither case requests a payment.

Both notification tabs load further pages near the end of the list. A failed page leaves the earlier rows and offers retry. New rows merge by notification ID. A live event or refresh cancels the pending read and restarts at page one. The tabs are scoped to the account and sign-in.

The identity check verifies that the sign-in still owns each pick before and after reading its length. A missing file leaves the previous photo selected and shows a translated message.

## Evidence

The session tests cover a consumed multipart body, a lost response, proactive refresh failure, sign-out races, refresh failure categories and delayed background confirmation. The checkout tests verify the retry and refusal paths. The mobile recovery tests cover both tabs, repeated rows, cancellation during a live refresh, retry and an ID file disappearing. The existing translations cover all states. No server or release configuration changed.
