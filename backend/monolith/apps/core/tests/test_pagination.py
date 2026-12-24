"""The first page is read before it is counted; the headers never change."""

from __future__ import annotations

from django.contrib.auth.models import Group
from django.test import TestCase
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.test import APIRequestFactory

from apps.core.pagination import paginated_array_response


class OnePagePaginatorTests(TestCase):
    def setUp(self):
        self.ids = [
            group.pk
            for group in Group.objects.bulk_create(
                Group(name=f"paging-{number:02}") for number in range(5)
            )
        ]

    def read(self, *, queries: int, **params):
        rows = Group.objects.filter(pk__in=self.ids).order_by("name")
        with self.assertNumQueries(queries):
            response = paginated_array_response(
                Request(APIRequestFactory().get("/", params)),
                rows,
                serialize=lambda page: [group.pk for group in page],
            )
        return response.data, {
            name: response.headers.get(f"X-{name}")
            for name in ("Total-Count", "Next-Page", "Previous-Page")
        }

    def test_a_list_that_fits_one_page_is_not_counted(self):
        one_page = {"Total-Count": "5", "Next-Page": None, "Previous-Page": None}
        self.assertEqual(self.read(queries=1), (self.ids, one_page))
        self.assertEqual(self.read(queries=1, page_size=5), (self.ids, one_page))

    def test_a_longer_list_is_counted_and_pages_without_a_gap(self):
        rows, headers = self.read(queries=2, page_size=2)
        self.assertEqual(rows, self.ids[:2])
        self.assertEqual(
            headers, {"Total-Count": "5", "Next-Page": "2", "Previous-Page": None}
        )
        rows, headers = self.read(queries=2, page_size=2, page=2)
        self.assertEqual(rows, self.ids[2:4])
        self.assertEqual(
            headers, {"Total-Count": "5", "Next-Page": "3", "Previous-Page": "1"}
        )
        rows, headers = self.read(queries=2, page_size=2, page=3)
        self.assertEqual(rows, self.ids[4:])
        self.assertEqual(
            headers, {"Total-Count": "5", "Next-Page": None, "Previous-Page": "2"}
        )

    def test_an_empty_list_answers_and_a_page_past_the_end_does_not(self):
        with self.assertRaises(NotFound):
            self.read(queries=1, page_size=5, page=2)
        self.ids = []
        self.assertEqual(
            self.read(queries=0),
            ([], {"Total-Count": "0", "Next-Page": None, "Previous-Page": None}),
        )
