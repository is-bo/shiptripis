"""Shared helpers for Wassla Support core tests."""

from __future__ import annotations

import hashlib
import uuid
from copy import deepcopy
from importlib import import_module
from unittest.mock import patch

from django.apps import apps as registry
from django.contrib.auth.models import Group
from django.db import connection
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_panel.permissions import assign_admin_roles
from apps.core.models import BusinessSettingsVersion
from apps.core.stored_photos import ReceivedPhoto
from apps.core.tests.test_stored_images_without_metadata import photo_with_gps
from apps.deals.tests.phase4_factories import (
    confirm_delivery,
    confirm_pickup,
    fund_scenario,
    past_protection,
    record_recipient,
    release_delivery_code,
)
from apps.disputes.models import Dispute
from apps.disputes.services import open_dispute
from apps.finance.tests.factories import build_scenario, refund_posting_share
from apps.support.services import Draft


def seed_support_roles() -> None:
    """Restore admin role groups if an earlier TransactionTestCase truncated them."""

    if Group.objects.filter(
        name="Support", permissions__codename="answer_support"
    ).exists():
        return
    with connection.schema_editor() as editor:
        import_module("apps.admin_panel.migrations.0002_seed_roles").seed_roles(
            registry, editor
        )
        import_module("apps.admin_panel.migrations.0015_answer_support").seed(
            registry, editor
        )


def make_member(prefix: str = "member", *, language: str = "en", full_name: str = "Amina Benali") -> User:
    email = f"{prefix}-{uuid.uuid4().hex[:6]}@example.test"
    return User.objects.create_user(
        username=email,
        email=email,
        password="Sup3rStrongPass!",
        full_name=full_name,
        preferred_language=language,
        is_email_verified=True,
    )


def make_staff(role: str | None = "support", prefix: str = "staff", *, full_name: str = "Lina Haddad") -> User:
    email = f"{prefix}-{uuid.uuid4().hex[:6]}@example.test"
    user = User.objects.create_user(
        username=email,
        email=email,
        password="Sup3rStrongPass!",
        full_name=full_name,
        is_staff=True,
    )
    if role is not None:
        assign_admin_roles(user, [role])
    return user


def photo_upload(raw: bytes | None = None, *, size=(640, 480)) -> ReceivedPhoto:
    body = raw if raw is not None else photo_with_gps(size=size, orientation=6)
    return ReceivedPhoto(body=body, sha256=hashlib.sha256(body).hexdigest())


def draft(
    body: str = "",
    *,
    photo: ReceivedPhoto | None = None,
    button: str = "",
    deal_id: int | None = None,
    client_id: uuid.UUID | None = None,
) -> Draft:
    return Draft(
        client_message_id=client_id or uuid.uuid4(),
        body=body,
        photo=photo,
        button=button,
        deal_id=deal_id,
    )


def make_deal(
    client,
    prefix: str = "sup",
    *,
    in_carriage: bool = False,
    delivered: bool = False,
    expired_window: bool = False,
    disputed: bool = False,
):
    scenario = fund_scenario(client, prefix=f"{prefix}-{uuid.uuid4().hex[:4]}")
    if in_carriage or delivered or expired_window or disputed:
        record_recipient(scenario)
        confirm_pickup(scenario)
    if delivered or expired_window:
        release_delivery_code(scenario)
        confirm_delivery(scenario)
    if expired_window:
        past_protection(scenario)
    dispute = None
    if disputed:
        dispute = open_dispute(
            deal_id=scenario.deal.pk,
            actor_id=scenario.sender.pk,
            category=Dispute.Category.DAMAGED,
            reason_text="Box arrived crushed.",
        )
    scenario.deal.refresh_from_db()
    return scenario, dispute


def make_unpaid_deal(prefix: str = "sup-unpaid"):
    scenario = build_scenario(prefix=f"{prefix}-{uuid.uuid4().hex[:4]}")
    refund_posting_share(scenario.delivery_request)
    return scenario, scenario.accept()


def set_support_chat_enabled(enabled: bool) -> None:
    active = BusinessSettingsVersion.objects.get(
        status=BusinessSettingsVersion.Status.ACTIVE
    )
    policy = deepcopy(active.policy)
    marketplace = dict(policy.get("marketplace") or {})
    marketplace["support_chat_enabled"] = enabled
    policy["marketplace"] = marketplace
    BusinessSettingsVersion.objects.filter(pk=active.pk).update(policy=policy)


def mark_dispute_resolved(dispute: Dispute, actor: User) -> None:
    Dispute.objects.filter(pk=dispute.pk).update(
        status=Dispute.Status.RESOLVED,
        resolution=Dispute.Resolution.FULL_TRAVELER_PAYOUT,
        resolved_at=timezone.now(),
        resolved_by=actor,
    )


def patch_chat_url():
    """Patch the console URL helper while admin_console:support-chat is built elsewhere."""

    return patch(
        "apps.support.follow_ups.chat_url",
        side_effect=lambda member_id: f"/admin/support/{member_id}/",
    )
