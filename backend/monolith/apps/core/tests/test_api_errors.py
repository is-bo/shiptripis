"""A failed throttle must stop the request before the handler runs."""

from unittest.mock import patch

from django.test import TestCase
from django.urls import reverse
from redis import exceptions as redis_errors
from rest_framework.throttling import SimpleRateThrottle

from apps.finance.models import PaymentProviderEvent, ScheduledJob


class CacheOutageTests(TestCase):
    def test_throttled_sign_in_and_webhooks_fail_closed(self):
        for route in (
            "auth-sign-in", "finance-webhook-stripe", "finance-webhook-chargily",
            "finance-webhook-stripe-connect",
        ):
            for error in (redis_errors.ConnectionError, redis_errors.TimeoutError):
                with self.subTest(route=route, error=error), patch.object(
                    SimpleRateThrottle.cache, "get", side_effect=error("private cache address")
                ):
                    response = self.client.post(reverse(route), {}, content_type="application/json")
                    assert response.status_code == 503
                    assert response["Retry-After"] == "30"
                    assert response.json() == {
                        "code": "service_busy",
                        "detail": "The service is busy. Try again in a moment.",
                    }
        assert not PaymentProviderEvent.objects.exists()
        assert not ScheduledJob.objects.exists()

    def test_rate_limit_still_returns_429(self):
        with patch.object(SimpleRateThrottle, "allow_request", return_value=False), patch.object(
            SimpleRateThrottle, "wait", return_value=15
        ):
            response = self.client.post(reverse("auth-sign-in"), {}, content_type="application/json")
        assert response.status_code == 429
        assert response["Retry-After"] == "15"
