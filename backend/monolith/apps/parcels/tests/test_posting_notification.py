"""Posted before payment: no inbox row or push until the posting payment lands.

Creating a request leaves it `awaiting_deposit`. The sender learns it is live
only once the full posting payment is captured, which is also what publishes
it. The creation event is an actor-only socket refresh: no `Notification` row
and no push.
"""

from __future__ import annotations

from unittest.mock import patch

from django.test import TestCase

from apps.core import channels
from apps.finance.models import PaymentOrder
from apps.finance.tests.factories import pending_test_capture, reconcile_test_capture
from apps.notifications.models import Notification
from apps.parcels.models import ParcelRequest
from apps.parcels.tests.test_fp_posting import _PostingFixtures


class PostingNotificationTests(_PostingFixtures, TestCase):
    def test_creation_notifies_nobody_and_payment_creates_one_live_notification(self):
        sender_id = self.sender.pk
        with (
            patch("apps.core.redis_bus.get_client") as get_client,
            patch("apps.notifications.push.enqueue_fcm_for_event") as enqueue,
        ):
            get_client.return_value.publish.return_value = 1
            with self.captureOnCommitCallbacks(execute=True):
                created = self._create()

            self.assertEqual(created.status_code, 201, created.data)
            self.assertEqual(
                created.data["status"], ParcelRequest.Status.AWAITING_DEPOSIT
            )
            parcel_id = created.data["id"]
            self.assertFalse(
                Notification.objects.filter(recipient_id=sender_id).exists()
            )
            for call in enqueue.call_args_list:
                self.assertEqual(call.kwargs.get("targets"), [])

            order = PaymentOrder.objects.get(
                delivery_request_id=parcel_id,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            )
            enqueue.reset_mock()
            capture = pending_test_capture(order, provider="stripe")
            with self.captureOnCommitCallbacks(execute=True):
                self.assertEqual(reconcile_test_capture(capture), "applied")

        self.assertEqual(
            Notification.objects.filter(
                recipient_id=sender_id, channel=channels.PARCEL_CREATED
            ).count(),
            1,
        )
        notice = Notification.objects.get(
            recipient_id=sender_id, channel=channels.PARCEL_CREATED
        )
        self.assertEqual(notice.payload["status"], ParcelRequest.Status.OPEN)
        self.assertEqual(notice.payload["parcel_id"], parcel_id)
        self.assertIn(
            (channels.PARCEL_CREATED, [sender_id]),
            [
                (call.kwargs.get("channel"), call.kwargs.get("targets"))
                for call in enqueue.call_args_list
            ],
        )
