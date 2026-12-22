"""The member's one conversation with Wassla Support."""

from __future__ import annotations

from django.conf import settings
from django.db import models
from django.db.models import Q


class SupportThread(models.Model):
    """One per member, opened by the first message of either side.

    The row is also the lock: every message and every change of state takes it,
    so message ids commit in order and a reply sees what the member just wrote.
    """

    class State(models.TextChoices):
        WAITING_US = "waiting_us", "Waiting for us"
        WAITING_MEMBER = "waiting_member", "Waiting for them"
        SOLVED = "solved", "Solved"

    member = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="support_thread",
    )
    state = models.CharField(max_length=16, choices=State.choices, default=State.SOLVED)
    #: The oldest message still without an answer. Set exactly while waiting for us.
    waiting_since = models.DateTimeField(null=True, blank=True)
    #: The colleague answering. Nobody once the conversation is solved.
    assignee = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="+",
    )
    last_message_at = models.DateTimeField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "support_thread"
        constraints = [
            models.CheckConstraint(
                name="support_thread_waiting_since_with_state",
                condition=Q(state="waiting_us", waiting_since__isnull=False)
                | (~Q(state="waiting_us") & Q(waiting_since__isnull=True)),
            ),
            models.CheckConstraint(
                name="support_thread_solved_has_no_assignee",
                condition=~Q(state="solved") | Q(assignee__isnull=True),
            ),
        ]
        indexes = [
            models.Index(fields=("state", "waiting_since"), name="support_thread_queue_idx"),
            models.Index(fields=("state", "-last_message_at"), name="support_thread_recent_idx"),
        ]

    def __str__(self) -> str:
        return f"SupportThread(member={self.member_id}, state={self.state})"


class SupportMessage(models.Model):
    class Kind(models.TextChoices):
        TEXT = "text", "Message"
        BUTTON = "button", "Button"
        SOLVED = "solved", "Solved"

    class Button(models.TextChoices):
        OPEN_DISPUTE = "open_dispute", "Open a dispute"
        ADD_EVIDENCE = "add_evidence", "Add a photo to the evidence"
        OPEN_DELIVERY = "open_delivery", "Open the delivery"

    thread = models.ForeignKey(SupportThread, on_delete=models.PROTECT, related_name="messages")
    #: Null for a conversation that solved itself.
    author = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="+",
    )
    from_staff = models.BooleanField()
    kind = models.CharField(max_length=8, choices=Kind.choices, default=Kind.TEXT)
    body = models.TextField(max_length=2000, blank=True, default="")
    button = models.CharField(max_length=16, choices=Button.choices, blank=True, default="")
    #: The delivery this is about. Always one the member is a party to.
    deal = models.ForeignKey(
        "deals.Deal", null=True, blank=True, on_delete=models.PROTECT, related_name="+"
    )
    photo_bucket = models.CharField(max_length=120, blank=True, default="")
    photo_key = models.CharField(max_length=255, blank=True, default="")
    #: Of the bytes received, to recognise the same photo sent again.
    photo_sha256 = models.CharField(max_length=64, blank=True, default="")
    photo_width = models.PositiveIntegerField(null=True, blank=True)
    photo_height = models.PositiveIntegerField(null=True, blank=True)
    client_message_id = models.UUIDField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    #: When the member saw a staff message.
    read_at = models.DateTimeField(null=True, blank=True)
    #: What the member decided about their own photo while a dispute is open.
    evidence = models.ForeignKey(
        "disputes.DisputeEvidence",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="+",
    )
    evidence_declined_at = models.DateTimeField(null=True, blank=True)
    #: The text and photo were removed by the retention rule or account deletion.
    cleared_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        db_table = "support_message"
        constraints = [
            models.UniqueConstraint(
                fields=("thread", "author", "client_message_id"),
                name="support_author_client_message_uniq",
            ),
            models.CheckConstraint(
                name="support_message_button_with_kind",
                condition=Q(kind="button", deal__isnull=False) & ~Q(button="")
                | (~Q(kind="button") & Q(button="")),
            ),
        ]
        indexes = [models.Index(fields=("thread", "id"), name="support_message_thread_idx")]

    def __str__(self) -> str:
        return f"SupportMessage(thread={self.thread_id}, kind={self.kind})"
