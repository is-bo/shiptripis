"""Tests for Wassla Support reply-promise hours (Algeria time, 9:00 to 22:00)."""

from __future__ import annotations

from datetime import datetime, timezone

from django.test import SimpleTestCase

from apps.support import hours


def algiers(year, month, day, hour, minute=0, second=0) -> datetime:
    return datetime(year, month, day, hour, minute, second, tzinfo=hours.ZONE)


class SupportHoursTests(SimpleTestCase):
    def test_open_boundaries_use_algiers_time(self):
        # Algiers is UTC+1 year-round.
        cases = (
            (datetime(2026, 12, 22, 23, 0, tzinfo=timezone.utc), False),  # 00:00 Algiers
            (datetime(2026, 12, 23, 7, 59, 59, tzinfo=timezone.utc), False),  # 08:59:59 Algiers
            (datetime(2026, 12, 23, 8, 0, 0, tzinfo=timezone.utc), True),  # 09:00 Algiers
            (datetime(2026, 12, 23, 19, 0, 0, tzinfo=timezone.utc), True),  # 20:00 Algiers
            (datetime(2026, 12, 23, 20, 59, 59, tzinfo=timezone.utc), True),  # 21:59:59 Algiers
            (datetime(2026, 12, 23, 21, 0, 0, tzinfo=timezone.utc), False),  # 22:00 Algiers
        )
        for moment, expected in cases:
            with self.subTest(moment=moment):
                self.assertEqual(hours.is_open(moment), expected)

    def test_next_opening_at_midnight_morning_open_and_closing(self):
        self.assertEqual(
            hours.next_opening(algiers(2026, 12, 23, 0, 0)),
            algiers(2026, 12, 23, 9, 0),
        )
        self.assertEqual(
            hours.next_opening(algiers(2026, 12, 23, 8, 59)),
            algiers(2026, 12, 23, 9, 0),
        )
        during = algiers(2026, 12, 23, 14, 15)
        self.assertEqual(hours.next_opening(during), during)
        self.assertEqual(
            hours.next_opening(algiers(2026, 12, 23, 22, 0)),
            algiers(2026, 12, 24, 9, 0),
        )
        self.assertEqual(
            hours.next_opening(algiers(2026, 12, 23, 23, 30)),
            algiers(2026, 12, 24, 9, 0),
        )

    def test_answer_due_switches_at_20_00_algiers(self):
        # 18:59:59 UTC is 19:59:59 Algiers -> same day 22:00.
        self.assertEqual(
            hours.answer_due(datetime(2026, 12, 23, 18, 59, 59, tzinfo=timezone.utc)),
            algiers(2026, 12, 23, 22, 0),
        )
        # 19:00:00 UTC is 20:00:00 Algiers -> next day 22:00.
        self.assertEqual(
            hours.answer_due(datetime(2026, 12, 23, 19, 0, 0, tzinfo=timezone.utc)),
            algiers(2026, 12, 24, 22, 0),
        )

    def test_promise_each_state_and_boundaries(self):
        midnight = algiers(2026, 12, 23, 0, 0)
        self.assertEqual(
            hours.promise(waiting_since=None, now=midnight),
            {
                "reply": "today",
                "is_open": False,
                "opens_at": algiers(2026, 12, 23, 9, 0).isoformat(),
            },
        )
        before_cutoff = algiers(2026, 12, 23, 19, 59)
        self.assertEqual(
            hours.promise(waiting_since=None, now=before_cutoff),
            {
                "reply": "today",
                "is_open": True,
                "opens_at": before_cutoff.isoformat(),
            },
        )
        at_cutoff = algiers(2026, 12, 23, 20, 0)
        self.assertEqual(
            hours.promise(waiting_since=None, now=at_cutoff),
            {
                "reply": "tomorrow",
                "is_open": True,
                "opens_at": at_cutoff.isoformat(),
            },
        )
        at_close = algiers(2026, 12, 23, 22, 0)
        self.assertEqual(
            hours.promise(waiting_since=None, now=at_close),
            {
                "reply": "tomorrow",
                "is_open": False,
                "opens_at": algiers(2026, 12, 24, 9, 0).isoformat(),
            },
        )
        self.assertEqual(
            hours.promise(waiting_since=algiers(2026, 12, 23, 19, 59), now=algiers(2026, 12, 23, 21, 59))["reply"],
            "today",
        )
        self.assertEqual(
            hours.promise(waiting_since=algiers(2026, 12, 23, 19, 59), now=at_close)["reply"],
            "late",
        )
        self.assertEqual(
            hours.promise(waiting_since=algiers(2026, 12, 22, 20, 0), now=algiers(2026, 12, 23, 21, 59))["reply"],
            "today",
        )
        self.assertEqual(
            hours.promise(waiting_since=algiers(2026, 12, 22, 20, 0), now=at_close)["reply"],
            "late",
        )
