from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.notifications.models import Notification


class NotificationCountsTests(TestCase):
    def setUp(self):
        self.user = User.objects.create_user(
            username="counts@example.com",
            email="counts@example.com",
            password="Test-password-123!",
            full_name="Counts User",
        )
        self.other = User.objects.create_user(
            username="counts-other@example.com",
            email="counts-other@example.com",
            password="Test-password-123!",
            full_name="Other User",
        )
        self.client = APIClient()
        self.client.force_authenticate(self.user)

    def row(self, *, reader, channel, event, unread=True):
        return Notification.objects.create(
            recipient=reader,
            channel=channel,
            event_id=event,
            payload={},
            read_at=None if unread else timezone.now(),
        )

    def test_the_bell_counts_unread_notices_on_the_active_inbox_only(self):
        # Unread and still in the Active bucket.
        self.row(reader=self.user, channel="payment.required", event="active-unread")
        # Unread but already resolved (deal.updated resolves on arrival): in
        # History, so the bell does not count what its screen will not show.
        self.row(reader=self.user, channel="deal.updated", event="history-unread")
        # Read rows are history: neither unread nor active.
        self.row(
            reader=self.user,
            channel="payment.required",
            event="read",
            unread=False,
        )
        self.row(reader=self.other, channel="payment.required", event="other")

        response = self.client.get(reverse("notification-unread-count"))

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.data,
            {"unread": 1, "active": 1, "unread_active": 1},
        )

    def test_counts_require_authentication(self):
        self.assertEqual(
            APIClient().get(reverse("notification-unread-count")).status_code, 401
        )
