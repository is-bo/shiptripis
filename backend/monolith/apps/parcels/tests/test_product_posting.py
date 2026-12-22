"""Product lines on posting and quote: one sum, one catalogue read, frozen snapshots."""

from __future__ import annotations

import json
from datetime import timedelta
from decimal import Decimal
from types import SimpleNamespace
from unittest.mock import patch

import pytest
from django.core.exceptions import ValidationError
from django.core.serializers.json import DjangoJSONEncoder
from django.db import connection, transaction
from django.test import TestCase
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.admin_helper.tests.world import make_staff
from apps.admin_panel.permissions import AdminRole
from apps.core import channels
from apps.core.business_settings import get_active_business_settings
from apps.discovery.listings import request_card
from apps.finance.models import PaymentOrder, PaymentRefund
from apps.finance.tests.factories import pay_posting_in_full
from apps.matching.policy import Phase2Policy
from apps.matching.serializers import _MatchParcelMini
from apps.parcels.approval import decide_approval
from apps.parcels.catalogue import category_tree
from apps.parcels.models import (
    DeliveryRequest,
    ParcelCategory,
    ParcelMedia,
    ParcelRequest,
)
from apps.parcels.projection import parcel_summary
from apps.parcels.products import declare_products, validate_product_facts
from apps.parcels.services import (
    effective_weight_kg as real_effective_weight_kg,
    parcel_size_class,
)

from .test_fp_posting import CREATE_URL, _PostingFixtures

DIMENSIONS = {"length_cm": "30.00", "width_cm": "20.00", "height_cm": "15.00"}


def _pricing_without_approval(payload: dict) -> dict:
    """The price fields the create response's pricing keeps from a draft quote."""
    return {key: value for key, value in payload.items() if key != "requires_approval"}


@pytest.mark.usefixtures("simulated_stripe")
@patch("apps.core.redis_bus.publish_after_commit")
class ProductPostingTests(_PostingFixtures, TestCase):
    def _line(
        self,
        category: str,
        *,
        subcategory: str | None = None,
        quantity: int | None = 1,
        weight: str | Decimal | None = "1.00",
        value: int = 1_000,
        description: str | None = None,
    ) -> dict:
        line = {"category": category, "total_value_eur_cents": value}
        if subcategory is not None:
            line["subcategory"] = subcategory
        if quantity is not None:
            line["quantity"] = quantity
        if weight is not None:
            line["total_weight_kg"] = weight
        if description is not None:
            line["description"] = description
        return line

    def test_mixed_lines_sum_once_and_quote_matches_posted_price(self, _publish):
        step = Phase2Policy.from_settings(
            get_active_business_settings()
        ).weight_increment_kg
        lines = [
            self._line("documents", quantity=None, weight=None, value=1_500),
            self._line(
                "electronics",
                subcategory="phones",
                quantity=3,
                weight="2.50",
                value=12_000,
            ),
            self._line(
                "clothing", subcategory="clothes", quantity=2, weight="1.00", value=3_000
            ),
        ]
        with (
            patch(
                "apps.parcels.products.validate_product_facts",
                wraps=validate_product_facts,
            ) as quote_facts,
            patch(
                "apps.parcels.services.effective_weight_kg",
                wraps=real_effective_weight_kg,
            ) as quote_step,
        ):
            quote = self._draft_quote(products=lines, **DIMENSIONS)
        assert quote.status_code == 200, quote.data
        assert (quote_facts.call_count, quote_step.call_count) == (1, 1)

        with (
            patch(
                "apps.parcels.products.validate_product_facts",
                wraps=validate_product_facts,
            ) as posting_facts,
            patch(
                "apps.parcels.services.effective_weight_kg",
                wraps=real_effective_weight_kg,
            ) as posting_step,
        ):
            posted = self._create(products=lines)

        assert posted.status_code == 201, posted.data
        assert (posting_facts.call_count, posting_step.call_count) == (1, 1)
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.actual_weight_kg == Decimal("3.50") + step
        assert parcel.declared_value_eur_cents == 16_500
        assert [
            (
                line["category"],
                line["subcategory"],
                line["quantity"],
                line["total_weight_kg"],
            )
            for line in parcel.products
        ] == [
            ("documents", None, 1, None),
            ("electronics", "phones", 3, "2.50"),
            ("clothing", "clothes", 2, "1.00"),
        ]
        assert parcel.category == "electronics"
        assert quote.data["requires_approval"] is False
        assert posted.data["requires_approval"] is False
        assert posted.data["pricing"] == _pricing_without_approval(quote.data)
        assert posted.data["pricing"]["economics"]["sender_total_minor"] == (
            PaymentOrder.objects.get().amount_eur_cents
        )

    def test_documents_quote_and_post_share_the_single_effective_weight(self, _publish):
        policy_step = Phase2Policy.from_settings(
            get_active_business_settings()
        ).weight_increment_kg
        lines = [self._line("documents", quantity=None, weight=None, value=2_000)]

        with patch(
            "apps.parcels.services.effective_weight_kg",
            wraps=real_effective_weight_kg,
        ) as quote_resolve:
            quote = self._draft_quote(products=lines)
        assert quote.status_code == 200, quote.data
        assert quote_resolve.call_count == 1
        assert Decimal(quote.data["actual_weight_kg"]) == policy_step

        with patch(
            "apps.parcels.services.effective_weight_kg",
            wraps=real_effective_weight_kg,
        ) as post_resolve:
            posted = self._create(
                products=lines, length_cm=None, width_cm=None, height_cm=None
            )

        assert posted.status_code == 201, posted.data
        assert post_resolve.call_count == 1
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.actual_weight_kg == policy_step
        assert Decimal(posted.data["actual_weight_kg"]) == policy_step
        assert parcel.products[0]["quantity"] == 1
        assert parcel.products[0]["total_weight_kg"] is None
        assert posted.data["pricing"] == _pricing_without_approval(quote.data)

    def test_line_and_aggregate_bounds_are_enforced_on_the_server(self, _publish):
        at_cap = [
            self._line("other", weight="60.00", value=50_000_000),
            self._line("medicine", weight="40.00", value=50_000_000),
        ]
        limits = (
            (
                [
                    self._line("other", weight="60.00", value=100),
                    self._line("medicine", weight="40.01", value=100),
                ],
                400,
            ),
            (at_cap, 200),
            (
                [
                    self._line("other", weight="1.00", value=50_000_000),
                    self._line("medicine", weight="1.00", value=50_000_001),
                ],
                400,
            ),
        )
        for lines, expected in limits:
            response = self._draft_quote(products=lines)
            assert response.status_code == expected, response.data

        for quantity, expected in ((0, 400), (1, 200), (999, 200), (1_000, 400)):
            response = self._draft_quote(
                products=[self._line("other", quantity=quantity)]
            )
            assert response.status_code == expected, response.data

        for extra in (
            {"products": [self._line("other") | {"unit_weight_kg": "1.00"}]},
            {"products": [self._line("other")], "total_weight_kg": "1.00"},
            {"products": [self._line("other")], "declared_value_eur_cents": 100},
        ):
            response = self._draft_quote(**extra)
            assert response.status_code == 400, response.data

        step = Phase2Policy.from_settings(
            get_active_business_settings()
        ).weight_increment_kg
        assert step > 0
        envelope_at_cap = [
            self._line("other", weight="100.00"),
            self._line("documents", quantity=None, weight=None),
        ]
        for response in (
            self._draft_quote(products=envelope_at_cap),
            self._create(products=envelope_at_cap),
        ):
            assert response.status_code == 400, response.data
            assert response.data["products"][0].code == "max_value"

    def test_a_counted_line_outside_documents_needs_a_value_above_zero(
        self, _publish
    ):
        cases = (
            ("single line", [self._line("other", value=0)], 0),
            (
                "one line among valid ones",
                [
                    self._line("other"),
                    self._line("medicine", value=0),
                    self._line("other"),
                ],
                1,
            ),
            (
                "child category",
                [self._line("clothing", subcategory="clothes", value=0)],
                0,
            ),
        )
        for label, lines, refused in cases:
            for response in (
                self._draft_quote(products=lines),
                self._create(products=lines),
            ):
                with self.subTest(label=label):
                    assert response.status_code == 400, response.data
                    errors = response.data["products"]
                    assert [i for i, line in enumerate(errors) if line] == [refused]
                    error = errors[refused]["total_value_eur_cents"][0]
                    assert error == "Enter a number greater than zero."
                    assert error.code == "min_value"
        assert DeliveryRequest.objects.count() == PaymentOrder.objects.count() == 0

        cent = [self._line("other", value=1)]
        quote = self._draft_quote(products=cent)
        assert quote.status_code == 200, quote.data
        posted = self._create(products=cent)
        assert posted.status_code == 201, posted.data
        assert posted.data["declared_value_eur_cents"] == 1

    def test_envelope_and_documents_lines_accept_a_zero_value(self, _publish):
        ParcelCategory.objects.create(
            key="books",
            parent=ParcelCategory.objects.get(key="documents"),
            label_en="Books",
            label_fr="Livres",
            label_ar="كتب",
            weight_mode=ParcelCategory.WeightMode.ACTUAL,
            sort_order=10,
        )
        envelope = self._line("documents", quantity=None, weight=None, value=0)
        no_size = dict.fromkeys(DIMENSIONS)
        cases = (
            ("envelope", [envelope], no_size),
            (
                "envelope beside a counted line",
                [envelope, self._line("other", value=1)],
                {},
            ),
            (
                "actual line under documents",
                [self._line("documents", subcategory="books", value=0)],
                {},
            ),
        )
        for label, lines, overrides in cases:
            with self.subTest(label=label):
                quote = self._draft_quote(products=lines)
                assert quote.status_code == 200, quote.data
                posted = self._create(products=lines, **overrides)
                assert posted.status_code == 201, posted.data
                assert posted.data["products"][0]["total_value_eur_cents"] == 0

    def test_children_are_required_and_must_belong_to_the_chosen_root(self, _publish):
        missing = self._draft_quote(products=[self._line("clothing")])
        assert missing.status_code == 400
        assert missing.data["products"][0]["subcategory"][0].code == "required"
        wrong_children = (
            ("clothing", "phones", {}),
            ("clothing", "nope", {}),
            ("electronics", "clothes", DIMENSIONS),
        )
        for category, child, dimensions in wrong_children:
            wrong = self._draft_quote(
                products=[self._line(category, subcategory=child)], **dimensions
            )
            assert wrong.status_code == 400
            assert (
                wrong.data["products"][0]["subcategory"][0].code
                == "invalid_subcategory"
            )

    def test_an_envelope_in_a_mixed_parcel_needs_no_line_weight(self, _publish):
        step = Phase2Policy.from_settings(
            get_active_business_settings()
        ).weight_increment_kg
        lines = [
            self._line("documents", quantity=None, weight=None),
            self._line("clothing", subcategory="clothes"),
        ]
        with patch(
            "apps.parcels.services.effective_weight_kg",
            wraps=real_effective_weight_kg,
        ) as quote_step:
            quote = self._draft_quote(products=lines)
        assert quote.status_code == 200, quote.data
        assert quote_step.call_count == 1
        assert Decimal(quote.data["actual_weight_kg"]) == Decimal("1.00") + step
        with patch(
            "apps.parcels.services.effective_weight_kg",
            wraps=real_effective_weight_kg,
        ) as post_step:
            posted = self._create(products=lines)
        assert posted.status_code == 201, posted.data
        assert post_step.call_count == 1
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.category == "clothing"
        assert parcel.actual_weight_kg == Decimal("1.00") + step
        assert parcel.products[0]["total_weight_kg"] is None
        assert parcel.products[1]["total_weight_kg"] == "1.00"

    def test_an_envelope_is_single_with_quantity_one(self, _publish):
        duplicates = [
            self._line("documents", quantity=None, weight=None),
            self._line("documents", quantity=1, weight=None),
        ]
        for response in (
            self._draft_quote(products=duplicates),
            self._create(
                products=duplicates,
                length_cm=None,
                width_cm=None,
                height_cm=None,
            ),
        ):
            assert response.status_code == 400, response.data
            assert (
                response.data["products"][1]["category"][0].code == "envelope_max_one"
            )
        too_many = [self._line("documents", quantity=2, weight=None)]
        for response in (
            self._draft_quote(products=too_many),
            self._create(
                products=too_many,
                length_cm=None,
                width_cm=None,
                height_cm=None,
            ),
        ):
            assert response.status_code == 400, response.data
            assert response.data["products"][0]["quantity"][0].code == "max_value"
        weighted = self._draft_quote(
            products=[
                self._line("documents", quantity=None, weight="0.50"),
                self._line("other", weight="1.00"),
            ]
        )
        assert weighted.status_code == 400, weighted.data
        assert (
            weighted.data["products"][0]["total_weight_kg"][0].code
            == "documents_have_no_weight"
        )
        accepted = self._draft_quote(
            products=[self._line("documents", quantity=1, weight=None)]
        )
        assert accepted.status_code == 200, accepted.data
        assert DeliveryRequest.objects.count() == 0

    def test_direct_envelope_root_and_actual_child_weight_rules(self, _publish):
        root = ParcelCategory.objects.create(
            key="paperwork",
            label_en="Paperwork",
            label_fr="Papiers",
            label_ar="أوراق",
            weight_mode=ParcelCategory.WeightMode.ENVELOPE,
            default_weight_kg=Decimal("0.75"),
            sort_order=80,
        )
        ParcelCategory.objects.create(
            key="books",
            parent=root,
            label_en="Books",
            label_fr="Livres",
            label_ar="كتب",
            weight_mode=ParcelCategory.WeightMode.ACTUAL,
            sort_order=10,
        )
        direct = [self._line("paperwork", quantity=None, weight=None)]
        with patch("apps.parcels.services.effective_weight_kg") as marketplace_step:
            quote = self._draft_quote(products=direct)
            posted = self._create(
                products=direct,
                length_cm=None,
                width_cm=None,
                height_cm=None,
            )
        assert quote.status_code == 200, quote.data
        assert Decimal(quote.data["actual_weight_kg"]) == Decimal("0.75")
        assert posted.status_code == 201, posted.data
        marketplace_step.assert_not_called()
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.category == "paperwork"
        assert parcel.actual_weight_kg == Decimal("0.75")
        assert (
            parcel.products[0]["quantity"],
            parcel.products[0]["subcategory"],
            parcel.products[0]["total_weight_kg"],
        ) == (1, None, None)

        mixed = [
            self._line("paperwork", quantity=None, weight=None),
            self._line("paperwork", subcategory="books", quantity=2, weight="1.25"),
        ]
        quote_mixed = self._draft_quote(products=mixed)
        assert quote_mixed.status_code == 200, quote_mixed.data
        assert Decimal(quote_mixed.data["actual_weight_kg"]) == Decimal("2.00")
        missing = self._draft_quote(
            products=[
                self._line("paperwork", subcategory="books", quantity=None, weight=None)
            ]
        )
        assert missing.status_code == 400, missing.data
        line_errors = missing.data["products"][0]
        assert line_errors["quantity"][0].code == "required"
        assert line_errors["total_weight_kg"][0].code == "required"

    def test_envelope_flag_is_frozen_from_products_and_spares_no_queries(self, _publish):
        documents = ParcelCategory.objects.get(key="documents")
        assert documents.weight_mode == ParcelCategory.WeightMode.ENVELOPE
        ParcelCategory.objects.create(
            key="books",
            parent=documents,
            label_en="Books",
            label_fr="Livres",
            label_ar="كتب",
            weight_mode=ParcelCategory.WeightMode.ACTUAL,
            sort_order=10,
        )
        large = {"length_cm": "50.00", "width_cm": "40.00", "height_cm": "30.00"}
        child_line = self._line(
            "documents", subcategory="books", quantity=2, weight="1.25"
        )

        direct = self._create(
            products=[self._line("documents", quantity=None, weight=None)],
            length_cm=None,
            width_cm=None,
            height_cm=None,
        )
        child = self._create(products=[child_line], **large)
        mixed = self._create(
            products=[
                self._line("documents", quantity=None, weight=None),
                child_line,
            ],
            **large,
        )
        assert (direct.status_code, child.status_code, mixed.status_code) == (
            201,
            201,
            201,
        ), (direct.data, child.data, mixed.data)

        envelope = DeliveryRequest.objects.get(pk=direct.data["id"])
        actual_child = DeliveryRequest.objects.get(pk=child.data["id"])
        mixed_parcel = DeliveryRequest.objects.get(pk=mixed.data["id"])
        # The summary category is the documents root for all three, so only
        # the mounted products can tell the envelope from the actual lines.
        assert (
            envelope.category,
            actual_child.category,
            mixed_parcel.category,
        ) == ("documents", "documents", "documents")
        assert envelope.is_envelope is True
        assert parcel_size_class(envelope) == "small"
        assert actual_child.is_envelope is False
        assert parcel_size_class(actual_child) == "large"
        assert mixed_parcel.is_envelope is False
        assert parcel_size_class(mixed_parcel) == "large"

        # A later catalogue change cannot restate the frozen answer.
        ParcelCategory.objects.filter(key="documents").update(
            weight_mode=ParcelCategory.WeightMode.ACTUAL, default_weight_kg=None
        )
        ParcelCategory.objects.filter(key="books").update(
            weight_mode=ParcelCategory.WeightMode.ENVELOPE,
            default_weight_kg=Decimal("0.50"),
        )
        for parcel in (envelope, actual_child, mixed_parcel):
            parcel.refresh_from_db()
        with CaptureQueriesContext(connection) as captured:
            assert envelope.is_envelope is True
            assert parcel_size_class(envelope) == "small"
            assert actual_child.is_envelope is False
            assert parcel_size_class(actual_child) == "large"
            assert mixed_parcel.is_envelope is False
            assert parcel_size_class(mixed_parcel) == "large"
            assert DeliveryRequest(category="documents").is_envelope is True
            assert DeliveryRequest(category="other").is_envelope is False
        assert captured.captured_queries == []

    def test_declaration_carries_effective_proof_prompts_outside_snapshots(
        self, _publish
    ):
        ParcelCategory.objects.filter(key="medicine").update(
            proof_mode=ParcelCategory.ProofMode.REQUIRED,
            proof_prompt_en="Show the prescription",
            proof_prompt_fr="Montrez l'ordonnance",
            proof_prompt_ar="أظهر الوصفة",
        )
        try:
            declaration = declare_products(
                products=[
                    self._line("medicine", quantity=1, weight=Decimal("1.00")),
                    self._line("other", quantity=1, weight=Decimal("1.00")),
                ],
                attrs={},
                delivery_place=self.delivery_place,
            )
        finally:
            ParcelCategory.objects.filter(key="medicine").update(
                proof_mode=ParcelCategory.ProofMode.INHERIT,
                proof_prompt_en="",
                proof_prompt_fr="",
                proof_prompt_ar="",
            )
        assert declaration.proof_prompts == [
            {
                "en": "Show the prescription",
                "fr": "Montrez l'ordonnance",
                "ar": "أظهر الوصفة",
            },
            None,
        ]
        hidden = {"proof_id", "proof_prompt", "proof_prompts", "requires_approval"}
        assert all(not (hidden & set(snapshot)) for snapshot in declaration.snapshots)
        line = self._line("other", weight="1.00")
        assert self._draft_quote(products=[line | {"proof_id": 7}]).status_code == 200
        assert self._draft_quote(products=[line | {"proof_id": 0}]).status_code == 400

    def test_a_second_electronics_line_still_needs_dimensions(self, _publish):
        lines = [
            self._line("clothing", subcategory="clothes"),
            self._line("electronics", subcategory="phones"),
        ]
        for response in (
            self._draft_quote(products=lines),
            self._create(
                products=lines,
                length_cm=None,
                width_cm=None,
                height_cm=None,
            ),
        ):
            assert response.status_code == 400, response.data
            assert response.data["dimensions"][0].code == "dimensions_required"
        assert DeliveryRequest.objects.count() == 0

    def test_a_category_that_needs_approval_posts_unpublished_at_full_price(
        self, publish
    ):
        cases = (
            ("medicine", "medicine", None),
            ("clothing", "clothing", "clothes"),
            ("phones", "electronics", "phones"),
        )
        for key, category, subcategory in cases:
            with self.subTest(key=key):
                ParcelCategory.objects.filter(key=key).update(requires_approval=True)
                try:
                    lines = [self._line(category, subcategory=subcategory)]
                    quote = self._draft_quote(products=lines, **DIMENSIONS)
                    assert quote.status_code == 200, quote.data
                    assert quote.data["requires_approval"] is True
                    publish.reset_mock()
                    posted = self._create(products=lines)
                finally:
                    ParcelCategory.objects.filter(key=key).update(
                        requires_approval=False
                    )
                assert posted.status_code == 201, posted.data
                assert posted.data["requires_approval"] is True
                assert posted.data["status"] == ParcelRequest.Status.AWAITING_DEPOSIT
                assert posted.data["pricing"] == _pricing_without_approval(quote.data)
                parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
                assert parcel.requires_approval is True
                assert channels.PARCEL_CREATED not in [
                    call.args[0] for call in publish.call_args_list if call.args
                ]
                order = PaymentOrder.objects.get(
                    delivery_request_id=parcel.pk,
                    purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
                )
                assert order.amount_eur_cents == (
                    quote.data["economics"]["sender_total_minor"]
                )
                assert posted.data["posting_deposit"]["amount_eur_cents"] == (
                    order.amount_eur_cents
                )
                # The requirement lives on the request, not the catalogue: the
                # category flag being cleared later changes neither copy.
                parcel.refresh_from_db()
                assert parcel.requires_approval is True
                parcel.requires_approval = False
                with self.assertRaises(ValidationError) as caught:
                    parcel.save()
                assert "requires_approval" in caught.exception.message_dict
                parcel.refresh_from_db()
                assert parcel.requires_approval is True

    def test_mixed_lines_flag_approval_when_any_line_needs_it(self, publish):
        unflagged = self._line("other", weight="1.00")
        flagged = self._line("medicine", weight="1.00")
        ParcelCategory.objects.filter(key="medicine").update(requires_approval=True)
        try:
            for lines, expected, label in (
                ([unflagged, flagged], True, "second-flagged"),
                ([flagged, unflagged], True, "first-flagged"),
                ([unflagged], False, "none-flagged"),
            ):
                with self.subTest(label=label):
                    quote = self._draft_quote(products=lines, **DIMENSIONS)
                    assert quote.status_code == 200, quote.data
                    assert quote.data["requires_approval"] is expected
                    publish.reset_mock()
                    posted = self._create(products=lines)
                    assert posted.status_code == 201, posted.data
                    assert posted.data["requires_approval"] is expected
                    parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
                    assert parcel.requires_approval is expected
                    sent = [
                        call.args[0] for call in publish.call_args_list if call.args
                    ]
                    assert (channels.PARCEL_CREATED in sent) is not expected
                    if expected:
                        assert posted.data["status"] == (
                            ParcelRequest.Status.AWAITING_DEPOSIT
                        )
        finally:
            ParcelCategory.objects.filter(key="medicine").update(
                requires_approval=False
            )

    def test_client_cannot_choose_the_approval_requirement(self, _publish):
        for response in (
            self._draft_quote(
                products=[self._line("medicine")], requires_approval=False
            ),
            self._create(requires_approval=True),
        ):
            assert response.status_code == 400, response.data
            assert "requires_approval" in response.data
        assert DeliveryRequest.objects.count() == 0
        ParcelCategory.objects.filter(key="medicine").update(requires_approval=True)
        try:
            posted = self._create(
                products=[self._line("medicine")], requires_approval=False
            )
        finally:
            ParcelCategory.objects.filter(key="medicine").update(
                requires_approval=False
            )
        assert posted.status_code == 400, posted.data
        assert "requires_approval" in posted.data
        assert DeliveryRequest.objects.count() == 0

    def test_child_approval_inherits_and_a_live_flag_is_pinned(self, _publish):
        root = ParcelCategory.objects.filter(key="clothing")
        child = ParcelCategory.objects.filter(key="clothes")
        lines = [self._line("clothing", subcategory="clothes")]

        def order_view(order):
            response = self.client.get(
                reverse("finance-order-detail", args=[order.public_reference])
            )
            assert response.status_code == 200, response.data
            return response.data

        # Explicit child False overrides an enabled root: paid and open.
        root.update(requires_approval=True)
        child.update(requires_approval=False)
        posted = self._create(products=lines)
        assert posted.status_code == 201, posted.data
        assert posted.data["requires_approval"] is False
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        order = pay_posting_in_full(parcel)
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.OPEN
        assert parcel.requires_approval is False
        body = order_view(order)
        assert body["requires_approval"] is False
        assert body["settlement"]["next_step"] == "await_offers"

        # Inherited null under an enabled root waits for staff approval.
        child.update(requires_approval=None)
        quote = self._draft_quote(products=lines, **DIMENSIONS)
        assert quote.status_code == 200, quote.data
        assert quote.data["requires_approval"] is True
        posted = self._create(products=lines)
        assert posted.status_code == 201, posted.data
        assert posted.data["requires_approval"] is True
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        order = pay_posting_in_full(parcel)
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.PENDING_APPROVAL
        assert parcel.requires_approval is True
        body = order_view(order)
        assert body["requires_approval"] is True
        assert body["settlement"]["next_step"] == "await_approval"

        # The live flag turned on between create and pay pins the request.
        root.update(requires_approval=False)
        posted = self._create(products=lines)
        assert posted.status_code == 201, posted.data
        assert posted.data["requires_approval"] is False
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        root.update(requires_approval=True)
        pricing = self.client.get(reverse("parcels-pricing", args=[parcel.pk]))
        assert pricing.status_code == 200, pricing.data
        assert pricing.data["requires_approval"] is True
        order = pay_posting_in_full(parcel)
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.PENDING_APPROVAL
        assert parcel.requires_approval is True
        body = order_view(order)
        assert body["requires_approval"] is True
        assert body["settlement"]["next_step"] == "await_approval"

        # Clearing the live flag cannot downgrade the pinned requirement.
        root.update(requires_approval=False)
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.PENDING_APPROVAL
        assert parcel.requires_approval is True
        body = order_view(order)
        assert body["requires_approval"] is True
        assert body["settlement"]["next_step"] == "await_approval"
        pinned = DeliveryRequest.objects.get(pk=parcel.pk)
        pinned.requires_approval = False
        with self.assertRaises(ValidationError) as caught:
            pinned.save()
        assert "requires_approval" in caught.exception.message_dict

    def test_a_mismatched_child_is_refused_on_posting(self, _publish):
        for line in (
            self._line("electronics", subcategory="clothes"),
            self._line("medicine", subcategory="phones"),
        ):
            with self.subTest(category=line["category"]):
                posted = self._create(products=[line])
                assert posted.status_code == 400, posted.data
                assert (
                    posted.data["products"][0]["subcategory"][0].code
                    == "invalid_subcategory"
                )
        assert DeliveryRequest.objects.count() == 0

    def test_destination_blocked_and_inactive_categories_are_refused(self, _publish):
        electronics = self._line("electronics", subcategory="phones")
        ParcelCategory.objects.filter(key="electronics").update(
            blocked_destination_countries=["DZ"]
        )
        blocked = self._draft_quote(products=[electronics], **DIMENSIONS)
        assert blocked.status_code == 400
        assert blocked.data["products"][0]["category"][0].code == "invalid_category"
        ParcelCategory.objects.filter(key="electronics").update(
            blocked_destination_countries=[]
        )

        ParcelCategory.objects.filter(key="phones").update(active=False)
        inactive_child = self._draft_quote(products=[electronics], **DIMENSIONS)
        assert inactive_child.status_code == 400
        assert (
            inactive_child.data["products"][0]["subcategory"][0].code
            == "invalid_subcategory"
        )

        ParcelCategory.objects.filter(key="electronics").update(active=False)
        inactive_root = self._draft_quote(products=[electronics], **DIMENSIONS)
        assert inactive_root.data["products"][0]["category"][0].code == (
            "invalid_category"
        )

        # All children inactive: the root stays a grouping, never a leaf.
        ParcelCategory.objects.filter(key="electronics").update(active=True)
        ParcelCategory.objects.filter(
            key__in=["phones", "computers", "other_electronics"]
        ).update(active=False)
        grouping = self._draft_quote(
            products=[self._line("electronics")], **DIMENSIONS
        )
        assert grouping.status_code == 400
        assert grouping.data["products"][0]["category"][0].code == "invalid_category"

    def test_locking_touches_only_the_chosen_electronics_branch(self, _publish):
        with transaction.atomic(), CaptureQueriesContext(connection) as captured:
            tree = category_tree(lock=True, root_keys={"electronics"})
        locked_sql = [
            query["sql"]
            for query in captured.captured_queries
            if "FOR UPDATE" in query["sql"].upper()
        ]
        assert len(locked_sql) == 1
        assert "ORDER BY" in locked_sql[0].upper()
        assert [root.key for root, _ in tree] == ["electronics"]
        assert [child.key for child in tree[0][1]] == [
            "phones",
            "computers",
            "other_electronics",
        ]

        with CaptureQueriesContext(connection) as posted_queries:
            posted = self._create(
                products=[
                    self._line("electronics", subcategory="phones", weight="1.00"),
                    self._line("electronics", subcategory="computers", weight="2.00"),
                ]
            )
        assert posted.status_code == 201, posted.data
        assert [line["subcategory"] for line in posted.data["products"]] == [
            "phones",
            "computers",
        ]
        # The posting lock query names the chosen root only, never other branches.
        locked = [
            query
            for query in posted_queries.captured_queries
            if "FOR UPDATE" in query["sql"].upper()
            and "parcels_category" in query["sql"]
        ]
        assert len(locked) == 1
        locked_sql = locked[0]["sql"]
        assert "'electronics'" in locked_sql
        for other_root in (
            ParcelCategory.objects.filter(parent__isnull=True)
            .exclude(key="electronics")
            .values_list("key", flat=True)
        ):
            assert f"'{other_root}'" not in locked_sql

    def test_retry_replays_after_its_category_is_disabled_and_relabelled(self, _publish):
        body = self._payload(idempotency_key="post-one")
        first = self.client.post(CREATE_URL, body, format="json")
        assert first.status_code == 201, first.data
        ParcelCategory.objects.filter(key="electronics").update(active=False)
        ParcelCategory.objects.filter(key="phones").update(label_en="Renamed")
        retry = self.client.post(CREATE_URL, body, format="json")
        assert retry.status_code == 200, retry.data
        assert retry.data["id"] == first.data["id"]
        assert retry.data["products"] == first.data["products"]
        assert retry.data["products"][0]["subcategory_labels"]["en"] == "Phones"
        assert retry.data["pricing"] == first.data["pricing"]
        assert DeliveryRequest.objects.count() == PaymentOrder.objects.count() == 1

    def test_a_retry_with_changed_product_lines_conflicts(self, _publish):
        body = self._payload(idempotency_key="post-one")
        first = self.client.post(CREATE_URL, body, format="json")
        assert first.status_code == 201, first.data
        changed = body | {
            "products": [
                {
                    "category": "electronics",
                    "subcategory": "phones",
                    "quantity": 2,
                    "total_weight_kg": "2.50",
                    "total_value_eur_cents": 12_500,
                }
            ]
        }
        conflict = self.client.post(CREATE_URL, changed, format="json")
        assert conflict.status_code == 409
        assert conflict.data["code"] == "idempotency_key_reused"
        assert conflict.data["parcel_id"] == first.data["id"]
        assert DeliveryRequest.objects.count() == PaymentOrder.objects.count() == 1

    def test_a_non_owner_reads_the_lines_without_values_or_private_fields(self, _publish):
        other = User.objects.create_user(
            username="other-reader@example.com",
            email="other-reader@example.com",
            full_name="Other Reader",
            is_email_verified=True,
        )
        created = self._create(target_traveler_id=other.pk)
        assert created.status_code == 201, created.data
        assert created.data["requires_approval"] is False
        assert created.data["products"][0]["category"] == "electronics"
        url = reverse("parcels-detail", args=[created.data["id"]])
        owner_read = self.client.get(url)
        assert owner_read.status_code == 200
        assert owner_read.data["products"] == created.data["products"]
        assert owner_read.data["tracking_number"] == created.data["tracking_number"]
        assert (
            owner_read.data["declared_value_eur_cents"]
            == created.data["declared_value_eur_cents"]
        )
        assert owner_read.data["requires_approval"] is False
        listed = self.client.get(reverse("parcels-list")).json()
        row = next(item for item in listed if item["id"] == created.data["id"])
        assert row["requires_approval"] is False

        other_client = APIClient()
        other_client.force_authenticate(user=other)
        other_read = other_client.get(url)
        assert other_read.status_code == 200
        line = owner_read.data["products"][0]
        assert other_read.data["products"] == [
            {
                "category": "electronics",
                "category_labels": line["category_labels"],
                "subcategory": "phones",
                "subcategory_labels": line["subcategory_labels"],
                "description": "",
                "quantity": 1,
                "total_weight_kg": "2.50",
            }
        ]
        assert "tracking_number" not in other_read.data
        assert "declared_value_eur_cents" not in other_read.data
        assert "requires_approval" not in other_read.data

    def test_counted_line_descriptions_leave_quote_and_totals_unchanged(self, _publish):
        step = Phase2Policy.from_settings(
            get_active_business_settings()
        ).weight_increment_kg
        plain = [
            self._line("documents", quantity=None, weight=None, value=1_500),
            self._line(
                "electronics",
                subcategory="phones",
                quantity=3,
                weight="2.50",
                value=12_000,
            ),
            self._line(
                "clothing",
                subcategory="clothes",
                quantity=2,
                weight="1.00",
                value=3_000,
            ),
        ]
        described = [
            plain[0],
            plain[1] | {"description": "  Three boxed phones  "},
            plain[2] | {"description": "Folded shirts"},
        ]
        without = self._draft_quote(products=plain, **DIMENSIONS)
        with_description = self._draft_quote(products=described, **DIMENSIONS)
        assert without.status_code == 200, without.data
        assert with_description.status_code == 200, with_description.data
        assert with_description.data == without.data

        posted = self._create(products=described)
        assert posted.status_code == 201, posted.data
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.actual_weight_kg == Decimal("3.50") + step
        assert parcel.declared_value_eur_cents == 16_500
        assert posted.data["pricing"] == _pricing_without_approval(
            with_description.data
        )
        assert parcel.products[0].get("description") is None
        assert parcel.products[1]["description"] == "Three boxed phones"
        assert parcel.products[2]["description"] == "Folded shirts"

    def test_blank_description_is_accepted_and_omitted_from_the_snapshot(
        self, _publish
    ):
        for description in ("", "   "):
            with self.subTest(description=description):
                line = self._line("other", description=description)
                quote = self._draft_quote(products=[line])
                assert quote.status_code == 200, quote.data
                posted = self._create(products=[line])
                assert posted.status_code == 201, posted.data
                parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
                assert "description" not in parcel.products[0]
                assert "description" not in posted.data["products"][0]

    def test_description_is_bounded_to_2000_trimmed_characters(self, _publish):
        at_limit = "  " + "x" * 2000 + "  "
        accepted = self._draft_quote(
            products=[self._line("other", description=at_limit)]
        )
        assert accepted.status_code == 200, accepted.data
        posted = self._create(products=[self._line("other", description=at_limit)])
        assert posted.status_code == 201, posted.data
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.products[0]["description"] == "x" * 2000

        too_long = [self._line("other", description="x" * 2001)]
        for response in (
            self._draft_quote(products=too_long),
            self._create(products=too_long),
        ):
            assert response.status_code == 400, response.data
            assert response.data["products"][0]["description"][0].code == "max_length"
        assert DeliveryRequest.objects.count() == 1

    def test_an_envelope_refuses_a_description_as_a_per_line_error(self, _publish):
        envelope = self._line(
            "documents", quantity=None, weight=None, description="A sealed letter"
        )
        mixed = [self._line("other", description="Boxed item"), envelope]
        for lines in ([envelope], mixed):
            index = len(lines) - 1
            for response in (
                self._draft_quote(products=lines),
                self._create(
                    products=lines,
                    length_cm=None,
                    width_cm=None,
                    height_cm=None,
                ),
            ):
                assert response.status_code == 400, response.data
                assert (
                    response.data["products"][index]["description"][0].code
                    == "documents_have_no_description"
                )
                if index == 1:
                    assert response.data["products"][0] == {}
        assert DeliveryRequest.objects.count() == 0

        blank_envelope = self._line(
            "documents", quantity=None, weight=None, description="   "
        )
        assert self._draft_quote(products=[blank_envelope]).status_code == 200
        posted = self._create(
            products=[blank_envelope],
            length_cm=None,
            width_cm=None,
            height_cm=None,
        )
        assert posted.status_code == 201, posted.data
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert "description" not in parcel.products[0]

    def test_description_reaches_who_can_open_the_parcel_and_no_card(
        self, _publish
    ):
        secret = "Blue phone in a padded envelope, IMEI 12345"
        other = User.objects.create_user(
            username="description-reader@example.com",
            email="description-reader@example.com",
            full_name="Description Reader",
            is_email_verified=True,
        )
        created = self._create(
            products=[
                self._line(
                    "electronics",
                    subcategory="phones",
                    quantity=2,
                    weight="2.50",
                    value=12_500,
                    description=secret,
                )
            ],
            target_traveler_id=other.pk,
        )
        assert created.status_code == 201, created.data
        assert created.data["products"][0]["description"] == secret
        parcel = DeliveryRequest.objects.get(pk=created.data["id"])
        assert parcel.products[0]["description"] == secret

        url = reverse("parcels-detail", args=[parcel.pk])
        owner_read = self.client.get(url)
        assert owner_read.status_code == 200
        assert owner_read.data["products"] == created.data["products"]

        other_client = APIClient()
        other_client.force_authenticate(user=other)
        other_read = other_client.get(url)
        assert other_read.status_code == 200
        snapshot = parcel.products[0]
        line = {
            "category": "electronics",
            "category_labels": snapshot["category_labels"],
            "subcategory": "phones",
            "subcategory_labels": snapshot["subcategory_labels"],
            "description": secret,
            "quantity": 2,
            "total_weight_kg": "2.50",
        }
        assert other_read.data["products"] == [line]

        card = request_card(parcel)
        assert secret not in json.dumps(card, cls=DjangoJSONEncoder)
        assert "description" not in json.dumps(card, cls=DjangoJSONEncoder)
        assert secret not in json.dumps(parcel_summary(parcel), cls=DjangoJSONEncoder)

        mini = _MatchParcelMini().to_representation(
            SimpleNamespace(
                id=parcel.pk,
                kind=parcel.kind,
                target_traveler_id=parcel.target_traveler_id,
                deliveryrequest=parcel,
            )
        )
        assert mini["products"] == [line]

    def test_description_replays_and_a_changed_description_conflicts(self, _publish):
        line = self._line(
            "electronics",
            subcategory="phones",
            quantity=1,
            weight="2.50",
            value=12_500,
            description="Blue phone, boxed",
        )
        body = self._payload(idempotency_key="post-description", products=[line])
        first = self.client.post(CREATE_URL, body, format="json")
        assert first.status_code == 201, first.data
        replay = self.client.post(CREATE_URL, body, format="json")
        assert replay.status_code == 200, replay.data
        assert replay.data["id"] == first.data["id"]
        assert replay.data["products"] == first.data["products"]
        assert replay.data["products"][0]["description"] == "Blue phone, boxed"
        assert replay.data["pricing"] == first.data["pricing"]

        changed = body | {"products": [line | {"description": "Blue phone, unboxed"}]}
        conflict = self.client.post(CREATE_URL, changed, format="json")
        assert conflict.status_code == 409
        assert conflict.data["code"] == "idempotency_key_reused"
        assert conflict.data["parcel_id"] == first.data["id"]
        assert DeliveryRequest.objects.count() == PaymentOrder.objects.count() == 1
        parcel = DeliveryRequest.objects.get(pk=first.data["id"])
        assert parcel.products[0]["description"] == "Blue phone, boxed"

        plain = self._payload(idempotency_key="post-no-description")
        posted = self.client.post(CREATE_URL, plain, format="json")
        assert posted.status_code == 201, posted.data
        blank = plain | {"products": [plain["products"][0] | {"description": "   "}]}
        replayed = self.client.post(CREATE_URL, blank, format="json")
        assert replayed.status_code == 200, replayed.data
        assert replayed.data["id"] == posted.data["id"]
        assert "description" not in replayed.data["products"][0]
        assert DeliveryRequest.objects.count() == PaymentOrder.objects.count() == 2

    def test_multi_line_posting_keeps_exactly_one_item_photo(self, _publish):
        photo = self._photo()
        posted = self._create(
            products=[
                self._line("clothing", subcategory="clothes"),
                self._line("other", weight="2.00", value=2_000),
            ],
            item_photo_media_id=photo.pk,
        )
        assert posted.status_code == 201, posted.data
        assert posted.data["item_photo_media_id"] == photo.pk
        assert [media["id"] for media in posted.data["media"]] == [photo.pk]
        assert ParcelMedia.objects.filter(parcel_id=posted.data["id"]).count() == 1

    def test_posting_query_count_is_constant_with_more_product_lines(self, _publish):
        def post(lines) -> int:
            body = self._payload(products=lines)
            with CaptureQueriesContext(connection) as captured:
                response = self.client.post(CREATE_URL, body, format="json")
            assert response.status_code == 201, response.data
            return len(captured.captured_queries)

        one = [self._line("electronics", subcategory="phones")]
        many = [
            one[0],
            self._line("clothing", subcategory="clothes"),
            self._line("beauty_care", subcategory="cosmetics"),
            self._line("food", subcategory="sweets"),
            self._line("medicine"),
            self._line("other", weight="2.00", value=2_000),
        ]
        assert post(one) == post(many)

    def _create_flagged(self, **overrides):
        ParcelCategory.objects.filter(key="medicine").update(requires_approval=True)
        try:
            posted = self._create(products=[self._line("medicine")], **overrides)
        finally:
            ParcelCategory.objects.filter(key="medicine").update(
                requires_approval=False
            )
        assert posted.status_code == 201, posted.data
        return posted, DeliveryRequest.objects.get(pk=posted.data["id"])

    def _flagged_paid_order(self):
        _posted, parcel = self._create_flagged()
        order = pay_posting_in_full(parcel)
        parcel.refresh_from_db()
        order.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.PENDING_APPROVAL
        assert order.status == PaymentOrder.Status.PAID
        assert order.outstanding_eur_cents == 0
        return parcel, order

    def test_pending_approval_pricing_offers_deadline_choice_and_blocks_actions(
        self, _publish
    ):
        parcel, order = self._flagged_paid_order()
        url = reverse("parcels-pricing", args=[parcel.pk])

        before = self.client.get(url).json()
        assert before["request_status"] == ParcelRequest.Status.PENDING_APPROVAL
        assert before["requires_approval"] is True
        assert before["deadline_passed"] is False
        assert before["auto_refund_at"] is None
        assert before["payment"]["order_status"] == PaymentOrder.Status.PAID
        assert before["price"]["economics"]["sender_total_minor"] == (
            order.amount_eur_cents
        )
        assert before["payment"]["refundable_eur_cents"] == order.amount_eur_cents
        assert before["payment"]["refundable_amount_minor"] == order.amount_eur_cents
        assert before["payment"]["refundable_currency"] == "EUR"
        assert before["actions"] == {
            "can_pay": False,
            "can_edit_boost": False,
            "can_extend_deadline": False,
            "can_cancel": True,
        }

        ParcelRequest.objects.filter(pk=parcel.pk).update(
            deadline_at=timezone.now() - timedelta(minutes=5)
        )
        at_deadline = self.client.get(url).json()
        assert at_deadline["deadline_passed"] is True
        assert at_deadline["auto_refund_at"] is not None
        assert at_deadline["actions"] == {
            "can_pay": False,
            "can_edit_boost": False,
            "can_extend_deadline": True,
            "can_cancel": True,
        }

    def test_approved_request_keeps_its_paid_price_and_requires_approval(
        self, _publish
    ):
        posted, parcel = self._create_flagged()
        order = pay_posting_in_full(parcel)
        parcel.refresh_from_db()
        order.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.PENDING_APPROVAL
        url = reverse("parcels-pricing", args=[parcel.pk])
        before = self.client.get(url).json()
        assert before["price"] == posted.data["pricing"]
        assert before["price"]["economics"]["sender_total_minor"] == (
            order.amount_eur_cents
        )
        ops = make_staff("product-approve-ops@example.test", AdminRole.OPS)

        decide_approval(
            actor=ops, request_id=parcel.pk, approve=True, reason="reviewed"
        )

        parcel.refresh_from_db()
        order.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.OPEN
        assert parcel.requires_approval is True
        assert order.status == PaymentOrder.Status.PAID
        after = self.client.get(url).json()
        assert after["request_status"] == ParcelRequest.Status.OPEN
        assert after["requires_approval"] is True
        assert after["price"] == before["price"]
        assert after["deadline_passed"] is False
        assert after["auto_refund_at"] is None
        assert after["payment"]["order_status"] == PaymentOrder.Status.PAID
        assert after["actions"] == {
            "can_pay": False,
            "can_edit_boost": True,
            "can_extend_deadline": False,
            "can_cancel": True,
        }

    def test_rejected_request_has_no_actions_and_keeps_the_order_status(
        self, _publish
    ):
        posted, parcel = self._create_flagged()
        order = pay_posting_in_full(parcel)
        parcel.refresh_from_db()
        order.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.PENDING_APPROVAL
        url = reverse("parcels-pricing", args=[parcel.pk])
        before = self.client.get(url).json()
        assert before["price"] == posted.data["pricing"]
        ops = make_staff("product-reject-ops@example.test", AdminRole.OPS)

        with self.captureOnCommitCallbacks(execute=False) as callbacks:
            decide_approval(
                actor=ops, request_id=parcel.pk, approve=False, reason="reviewed"
            )
            order.refresh_from_db()
            assert order.status == PaymentOrder.Status.REFUND_PENDING
            body = self.client.get(url).json()
            assert body["request_status"] == ParcelRequest.Status.REJECTED
            assert body["requires_approval"] is True
            assert body["deadline_passed"] is False
            assert body["auto_refund_at"] is None
            assert body["payment"]["order_status"] == (
                PaymentOrder.Status.REFUND_PENDING
            )
            assert body["price"] == before["price"]
            assert body["actions"] == {
                "can_pay": False,
                "can_edit_boost": False,
                "can_extend_deadline": False,
                "can_cancel": False,
            }
        for callback in callbacks:
            callback()

        order.refresh_from_db()
        parcel.refresh_from_db()
        assert order.status == PaymentOrder.Status.REFUNDED
        assert (
            PaymentRefund.objects.get(order=order).reason
            == PaymentRefund.Reason.APPROVAL_REJECTED
        )
        assert parcel.status == ParcelRequest.Status.REJECTED
        assert parcel.requires_approval is True
        body = self.client.get(url).json()
        assert body["request_status"] == ParcelRequest.Status.REJECTED
        assert body["requires_approval"] is True
        assert body["deadline_passed"] is False
        assert body["auto_refund_at"] is None
        assert body["payment"]["order_status"] == PaymentOrder.Status.REFUNDED
        assert body["price"] == before["price"]
        assert body["actions"] == {
            "can_pay": False,
            "can_edit_boost": False,
            "can_extend_deadline": False,
            "can_cancel": False,
        }

    def test_target_traveler_is_refused_flagged_parcel_and_photo(self, _publish):
        target = User.objects.create_user(
            username="flagged-target@example.com",
            email="flagged-target@example.com",
            full_name="Flagged Target",
            is_email_verified=True,
        )
        _posted, parcel = self._create_flagged(target_traveler_id=target.pk)
        photo = ParcelMedia.objects.get(parcel_id=parcel.pk)
        detail_url = reverse("parcels-detail", args=[parcel.pk])
        photo_url = reverse("parcels-media-url", args=[parcel.pk, photo.pk])
        target_client = APIClient()
        target_client.force_authenticate(user=target)

        def assert_refused():
            with patch("apps.parcels.views.s3_client") as store:
                detail = target_client.get(detail_url)
                photo_response = target_client.get(photo_url)
            assert detail.status_code == 403
            assert detail.data == {"detail": "This request is not available."}
            assert photo_response.status_code == 403
            assert photo_response.data["code"] == "not_authorized"
            store.assert_not_called()
            assert self.client.get(detail_url).status_code == 200

        assert parcel.status == ParcelRequest.Status.AWAITING_DEPOSIT
        assert parcel.requires_approval is True
        assert_refused()

        pay_posting_in_full(parcel)
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.PENDING_APPROVAL
        assert_refused()

        ops = make_staff("flagged-target-ops@example.test", AdminRole.OPS)
        with self.captureOnCommitCallbacks(execute=True):
            decide_approval(
                actor=ops, request_id=parcel.pk, approve=False, reason="reviewed"
            )
        parcel.refresh_from_db()
        assert parcel.status == ParcelRequest.Status.REJECTED
        assert_refused()

        for status in (
            ParcelRequest.Status.EXPIRED,
            ParcelRequest.Status.CANCELLED,
        ):
            ParcelRequest.objects.filter(pk=parcel.pk).update(status=status)
            assert_refused()

        normal_posted = self._create(
            products=[self._line("other")], target_traveler_id=target.pk
        )
        assert normal_posted.status_code == 201, normal_posted.data
        normal = DeliveryRequest.objects.get(pk=normal_posted.data["id"])
        normal_photo = ParcelMedia.objects.get(parcel_id=normal.pk)
        normal_detail = reverse("parcels-detail", args=[normal.pk])
        normal_photo_url = reverse(
            "parcels-media-url", args=[normal.pk, normal_photo.pk]
        )
        for status in (
            ParcelRequest.Status.AWAITING_DEPOSIT,
            ParcelRequest.Status.EXPIRED,
            ParcelRequest.Status.CANCELLED,
        ):
            ParcelRequest.objects.filter(pk=normal.pk).update(status=status)
            with patch("apps.parcels.views.s3_client") as store:
                store.return_value.generate_presigned_url.return_value = (
                    "https://storage.invalid/signed"
                )
                assert target_client.get(normal_detail).status_code == 200
                assert target_client.get(normal_photo_url).status_code == 200
