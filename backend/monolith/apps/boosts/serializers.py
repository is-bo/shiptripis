"""Read and write contracts for sender Boost.

The client names what the sender wants to pay; the server works out the Boost it
buys. A request body carries one integer and nothing else. The traveler's part
and Wassla's stay on the server.
"""

from __future__ import annotations

from rest_framework import serializers

from .services import MAX_EUR_CENTS


class BoostIntentSerializer(serializers.Serializer):
    """The whole request body: what the sender wants to pay for the Boost in all.

    The service enforces the configured band and requires an increase.
    """

    boost_sender_cost_eur_cents = serializers.IntegerField(min_value=0, max_value=MAX_EUR_CENTS)
