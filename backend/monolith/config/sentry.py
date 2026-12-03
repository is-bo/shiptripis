"""Sentry event scrubbing, with no Django imports.

Handover codes arrive in request bodies, guest payment capabilities in URLs,
and codes can sit in local variables. None of that may leave the server, so an
event keeps only the request method.
"""

from __future__ import annotations


def scrub_event(event, _hint):
    if "request" in event:
        event["request"] = {"method": event["request"].get("method", "")}
    return event
