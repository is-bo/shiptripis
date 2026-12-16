# Apply the member no-show window to staff

Staff can record a no-show only inside the same window members have. That window runs from the delivery's pickup time, after any accepted schedule change, until pickup is confirmed, on a funded delivery with a known pickup time. Before this, staff could record one before the pickup time or when the time was unknown. The server checks this under the delivery lock. The console and the staff helper offer the action only inside the window, and staff screens show the effective pickup time. Compensation amounts and past payments do not change.

PR #197 passed every check including Schema drift. Tests cover an early refusal, an unknown pickup, refusal after pickup, an allowed and audited record after the pickup time, staff permissions, own-case refusal, the console offer, and rescheduled times.
