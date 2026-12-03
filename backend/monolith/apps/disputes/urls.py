"""URL configuration for the V1 disputes domain.

Mounted under ``/api/`` alongside the other Deal-scoped capabilities. Every
route here requires authentication and Deal membership; staff powers over
disputes live only in the console's staff API (``apps.admin_panel``).
"""

from __future__ import annotations

from django.urls import path

from .views import (
    DealDisputesView,
    DisputeDetailView,
    DisputeEvidenceUrlView,
    DisputeEvidenceView,
)

urlpatterns = [
    # One resource, two verbs, two names. Both entries resolve to the same
    # view, so `disputes-open` and `disputes-list` reverse to the same URL and
    # POST and GET are both served -- which registering a view that accepts
    # only POST first would quietly break.
    path(
        "deals/<int:pk>/disputes",
        DealDisputesView.as_view(),
        name="disputes-open",
    ),
    path(
        "deals/<int:pk>/disputes",
        DealDisputesView.as_view(),
        name="disputes-list",
    ),
    path("disputes/<int:pk>", DisputeDetailView.as_view(), name="disputes-detail"),
    path(
        "disputes/<int:pk>/evidence",
        DisputeEvidenceView.as_view(),
        name="disputes-evidence",
    ),
    path(
        "disputes/<int:pk>/evidence/<int:evidence_id>/url",
        DisputeEvidenceUrlView.as_view(),
        name="disputes-evidence-url",
    ),
]
