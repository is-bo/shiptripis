"""Read and write contracts for sender Boost.

The client names an amount; the server prices it. A request body carries one
integer and nothing else. Bounds, the commission rate, the Traveler bonus and
the sender's cost are all computed server-side and returned, so no client ever
calculates a financial total and no client can propose one.
"""

from __future__ import annotations

from rest_framework import serializers

from .services import MAX_EUR_CENTS


class BoostIntentSerializer(serializers.Serializer):
    """The whole request body: what the sender wants the Boost to be.

    The service enforces the configured band and requires an increase.
    """

    boost_eur_cents = serializers.IntegerField(min_value=0, max_value=MAX_EUR_CENTS)
