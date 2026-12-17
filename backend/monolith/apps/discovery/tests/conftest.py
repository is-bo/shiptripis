"""Discovery scenarios fund Deals at acceptance, which needs payout profiles."""

import pytest

from apps.finance.tests.factories import simulated_stripe_rail


@pytest.fixture(autouse=True)
def _simulated_stripe_rail():
    with simulated_stripe_rail():
        yield
