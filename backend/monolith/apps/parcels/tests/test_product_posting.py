"""Product lines on posting and quote: one sum, one catalogue read, frozen snapshots."""

from __future__ import annotations

from decimal import Decimal
from unittest.mock import patch

from django.db import connection, transaction
from django.test import TestCase
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.core.business_settings import get_active_business_settings
from apps.finance.models import PaymentOrder
from apps.matching.policy import Phase2Policy
from apps.parcels.catalogue import category_tree
from apps.parcels.models import DeliveryRequest, ParcelCategory, ParcelMedia
from apps.parcels.products import validate_product_facts
from apps.parcels.services import effective_weight_kg as real_effective_weight_kg

from .test_fp_posting import CREATE_URL, _PostingFixtures

DIMENSIONS = {"length_cm": "30.00", "width_cm": "20.00", "height_cm": "15.00"}


@patch("apps.core.redis_bus.publish_after_commit")
class ProductPostingTests(_PostingFixtures, TestCase):
    def _line(
        self,
        category: str,
        *,
        subcategory: str | None = None,
        quantity: int = 1,
        weight: str | None = "1.00",
        value: int = 1_000,
    ) -> dict:
        line = {
            "category": category,
            "quantity": quantity,
            "total_value_eur_cents": value,
        }
        if subcategory is not None:
            line["subcategory"] = subcategory
        if weight is not None:
            line["total_weight_kg"] = weight
        return line

    def test_mixed_lines_sum_once_and_quote_matches_posted_price(self, _publish):
        lines = [
            self._line("documents", quantity=2, weight="0.50", value=1_500),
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
        quote = self._draft_quote(products=lines, **DIMENSIONS)
        assert quote.status_code == 200, quote.data

        with (
            patch(
                "apps.parcels.serializers.validate_product_facts",
                wraps=validate_product_facts,
            ) as serializer_facts,
            patch(
                "apps.parcels.products.validate_product_facts",
                wraps=validate_product_facts,
            ) as posting_facts,
        ):
            posted = self._create(products=lines)

        assert posted.status_code == 201, posted.data
        assert (serializer_facts.call_count, posting_facts.call_count) == (1, 0)
        parcel = DeliveryRequest.objects.get(pk=posted.data["id"])
        assert parcel.actual_weight_kg == Decimal("4.00")
        assert parcel.declared_value_eur_cents == 16_500
        assert [
            (line["category"], line["subcategory"], line["quantity"])
            for line in parcel.products
        ] == [
            ("documents", None, 2),
            ("electronics", "phones", 3),
            ("clothing", "clothes", 2),
        ]
        assert posted.data["pricing"] == quote.data
        assert posted.data["pricing"]["economics"]["sender_total_minor"] == (
            PaymentOrder.objects.get().amount_eur_cents
        )

    def test_documents_quote_and_post_share_the_single_effective_weight(self, _publish):
        policy_step = Phase2Policy.from_settings(
            get_active_business_settings()
        ).weight_increment_kg
        lines = [self._line("documents", quantity=2, weight=None, value=2_000)]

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
        assert posted.data["pricing"] == quote.data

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

        for quantity, expected in ((2_147_483_647, 200), (2_147_483_648, 400)):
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

    def test_a_mixed_parcel_requires_the_documents_line_weight(self, _publish):
        lines = [
            self._line("documents", weight=None),
            self._line("clothing", subcategory="clothes"),
        ]
        for response in (
            self._draft_quote(products=lines),
            self._create(products=lines),
        ):
            assert response.status_code == 400, response.data
            assert (
                response.data["products"][0]["total_weight_kg"][0].code
                == "required"
            )
        assert DeliveryRequest.objects.count() == 0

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

    def test_a_category_that_needs_approval_is_refused(self, _publish):
        cases = (
            ("medicine", "medicine", None, "category"),
            ("clothing", "clothing", "clothes", "category"),
            ("phones", "electronics", "phones", "subcategory"),
        )
        for key, category, subcategory, field_name in cases:
            with self.subTest(key=key):
                ParcelCategory.objects.filter(key=key).update(requires_approval=True)
                try:
                    line = self._line(category, subcategory=subcategory)
                    quote = self._draft_quote(products=[line], **DIMENSIONS)
                    posted = self._create(products=[line])
                finally:
                    ParcelCategory.objects.filter(key=key).update(
                        requires_approval=False
                    )
                for response in (quote, posted):
                    assert response.status_code == 400, response.data
                    assert (
                        response.data["products"][0][field_name][0].code
                        == "requires_approval"
                    )
        assert DeliveryRequest.objects.count() == 0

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

    def test_products_are_redacted_for_every_non_owner(self, _publish):
        other = User.objects.create_user(
            username="other-reader@example.com",
            email="other-reader@example.com",
            full_name="Other Reader",
            is_email_verified=True,
        )
        created = self._create(target_traveler_id=other.pk)
        assert created.status_code == 201, created.data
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

        other_client = APIClient()
        other_client.force_authenticate(user=other)
        other_read = other_client.get(url)
        assert other_read.status_code == 200
        assert "products" not in other_read.data
        assert "tracking_number" not in other_read.data
        assert "declared_value_eur_cents" not in other_read.data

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
