"""Concurrency test: simultaneous first messages create one support thread."""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from threading import Event
from unittest.mock import patch

from django.db import close_old_connections
from django.test import TransactionTestCase, skipUnlessDBFeature

from apps.core.tests.business_settings_seed import seed_business_settings
from apps.notifications.models import OutboundMessage
from apps.support import services
from apps.support.models import SupportMessage, SupportThread

from .world import draft, make_member, make_staff, seed_support_roles


class SupportConcurrencyTests(TransactionTestCase):
    @skipUnlessDBFeature("has_select_for_update")
    def test_two_concurrent_first_messages_make_one_thread(self):
        seed_business_settings()
        seed_support_roles()
        member = make_member("race")
        make_staff("support", "race-sup")

        original_create = SupportMessage.objects.create
        first_inserted, second_started, second_inserted, release = (
            Event(),
            Event(),
            Event(),
            Event(),
        )

        def insert(**kwargs):
            row = original_create(**kwargs)
            if kwargs["body"] == "first":
                first_inserted.set()
                assert release.wait(10), "test failed to release first writer"
            else:
                second_inserted.set()
            return row

        def send(body: str) -> int:
            close_old_connections()
            try:
                if body == "second":
                    second_started.set()
                msg, created = services.send_from_member(member, draft(body))
                assert created
                return msg.pk
            finally:
                close_old_connections()

        with (
            patch("apps.support.services.SupportMessage.objects.create", side_effect=insert),
            ThreadPoolExecutor(2) as pool,
        ):
            first = pool.submit(send, "first")
            try:
                assert first_inserted.wait(5)
                second = pool.submit(send, "second")
                assert second_started.wait(5)
                assert not second_inserted.wait(0.3), "second message raced past the lock"
            finally:
                release.set()
            first_id, second_id = first.result(timeout=10), second.result(timeout=10)

        self.assertEqual(SupportThread.objects.filter(member=member).count(), 1)
        self.assertEqual(SupportMessage.objects.filter(thread__member=member).count(), 2)
        self.assertLess(first_id, second_id)
        self.assertEqual(
            OutboundMessage.objects.filter(kind=OutboundMessage.Kind.SUPPORT_WAITING).count(),
            1,
        )
