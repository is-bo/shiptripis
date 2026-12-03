"""Sentry never receives request content: codes and capabilities live there."""

from django.test import SimpleTestCase

from config.sentry import scrub_event


class ScrubEventTests(SimpleTestCase):
    def test_the_request_keeps_only_its_method(self):
        event = {
            "event_id": "abc",
            "request": {
                "method": "POST",
                "url": "https://wassla.eu/pay/guest/DO-NOT-SEND",
                "query_string": "code=DO-NOT-SEND",
                "data": {"code": "DO-NOT-SEND"},
                "cookies": "session=DO-NOT-SEND",
                "headers": {"Authorization": "Bearer DO-NOT-SEND"},
            },
        }
        cleaned = scrub_event(event, {})
        assert cleaned is event
        assert cleaned["request"] == {"method": "POST"}

    def test_an_event_without_a_request_is_returned_unchanged(self):
        event = {"event_id": "abc", "message": "boom"}
        assert scrub_event(event, {}) is event
        assert event == {"event_id": "abc", "message": "boom"}
