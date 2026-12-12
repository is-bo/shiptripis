# Staff refund identity and automatic returns

The console and both staff APIs accept Administrative refund only. The helper requires a separate confirmation per request. Use the same request_id UUID when retrying an API request. Omitting it starts a new request. A new request can use the same reason or amount within the remaining limit.

Automatic refunds have separate keys. A balance payment can fund a delivery even if a staff refund used the previous leftover-deposit key. The tests in test_r4_staff_refunds.py cover equal and unequal amounts, reserved reasons, retries and both staff APIs. The helper confirmation and console tests cover repeated submissions.
