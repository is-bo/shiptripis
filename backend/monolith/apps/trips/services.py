"""Transactional V1 Journey domain operations."""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass

from django.core.exceptions import PermissionDenied
from django.db import transaction
from django.db.models import Exists, OuterRef, Q
from django.utils import timezone
from rest_framework.exceptions import APIException

from apps.accounts.terms import has_accepted
from apps.core import channels, redis_bus
from apps.core.event_resources import match_resources
from apps.kyc.models import KycSubmission

from apps.locations.models import AirportLocalityMapping, Place

from .constraints import (
    DEPARTURE_NOT_FUTURE_CODE,
    DEPARTURE_NOT_FUTURE_MESSAGE,
    first_departure_is_future,
)
from .models import Journey, JourneyLeg, JourneyLegProof, JourneyStopDetail
from .proofs import (
    PROOF_GAP_CODES,
    STATE_PENDING,
    journey_proof_gaps,
    leg_proof_state,
    leg_requires_proof,
    proof_gap_code,
    proof_gap_message,
)
from .transport_rules import (
    MODE_UNAVAILABLE_CODE,
    check_leg_mode,
    mode_violation_message,
)


@dataclass(frozen=True)
class JourneyDomainError(Exception):
    """A client-safe, stable Journey domain failure."""

    code: str
    message: str

    def __str__(self) -> str:
        return self.message


def has_current_kyc_approval(user, *, at=None) -> bool:
    """Return whether ``user`` has an approved, unexpired KYC submission.

    The denormalized ``User.is_kyc_verified`` flag can lag the shared KYC
    table. Journey publication intentionally reads the authoritative
    submission records and accounts for optional document expiry.
    """

    at = at or timezone.now()
    return (
        KycSubmission.objects.filter(
            user=user,
            status=KycSubmission.Status.APPROVED,
        )
        .filter(Q(expires_at__isnull=True) | Q(expires_at__gt=at))
        .exists()
    )


def validate_journey_verification_gates(journey: Journey, *, at=None) -> None:
    """Recheck the mutable KYC/proof gates for a published journey.

    Publication is not a permanent authorization grant: KYC can expire and a
    proof can be rejected later. Offer creation and acceptance call this
    helper again while holding their aggregate locks.
    """

    if not has_current_kyc_approval(journey.traveler, at=at):
        raise JourneyDomainError(
            "traveler_kyc_not_approved",
            "Current traveler KYC approval is required for this journey.",
        )

    legs = JourneyLeg.objects.filter(journey=journey).annotate(
        has_approved_proof_value=Exists(
            JourneyLegProof.objects.filter(
                leg_id=OuterRef("pk"), status=JourneyLegProof.Status.APPROVED
            )
        )
    )
    gaps = journey_proof_gaps(legs.order_by("position", "pk"))
    if gaps:
        raise JourneyDomainError(proof_gap_code(gaps[0]), proof_gap_message(gaps[0]))


def _validate_leg_sequence(
    journey: Journey, legs: list[JourneyLeg], *, at=None
) -> None:
    if not legs:
        raise JourneyDomainError(
            "journey_has_no_legs",
            "A journey must contain at least one leg before publication.",
        )

    positions = [leg.position for leg in legs]
    if positions != list(range(len(legs))):
        raise JourneyDomainError(
            "journey_leg_positions_invalid",
            "Journey leg positions must be contiguous and start at zero.",
        )

    if not first_departure_is_future(legs[0].depart_at, at=at):
        raise JourneyDomainError(
            DEPARTURE_NOT_FUTURE_CODE,
            DEPARTURE_NOT_FUTURE_MESSAGE,
        )

    def matching_place_id(place: Place | None) -> int | None:
        if place is None:
            return None
        if place.place_type == Place.PlaceType.LOCALITY:
            return place.pk
        mapping = place.airport_mappings.filter(
            active=True,
            is_primary=True,
            relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
            locality__active=True,
        ).first()
        return mapping.locality_id if mapping else None

    if matching_place_id(legs[0].origin_place) != matching_place_id(
        journey.start_place
    ) or matching_place_id(legs[-1].destination_place) != matching_place_id(
        journey.destination_place
    ):
        raise JourneyDomainError(
            "journey_endpoints_mismatch",
            "Journey endpoints must match the first and last leg.",
        )

    for index, leg in enumerate(legs):
        origin_node = matching_place_id(leg.origin_place)
        destination_node = matching_place_id(leg.destination_place)
        if (
            origin_node is None
            or destination_node is None
            or origin_node == destination_node
        ):
            raise JourneyDomainError(
                "journey_leg_endpoints_invalid",
                f"Leg {leg.position} origin and destination must differ.",
            )
        # A leg can become impossible after it was written: the catalogue can
        # move a place between countries. Publication is the last gate before
        # senders see it, so the check runs again here rather than being
        # trusted from write time.
        violation = check_leg_mode(
            position=leg.position,
            mode=leg.mode,
            origin=leg.origin_place,
            destination=leg.destination_place,
        )
        if violation is not None:
            raise JourneyDomainError(
                MODE_UNAVAILABLE_CODE,
                mode_violation_message(violation),
            )
        if index == 0:
            continue

        previous = legs[index - 1]
        previous_node = matching_place_id(previous.destination_place)
        current_node = matching_place_id(leg.origin_place)
        if (
            previous_node is None
            or current_node is None
            or previous_node != current_node
        ):
            raise JourneyDomainError(
                "journey_legs_disconnected",
                "Each leg must begin where the previous leg ends.",
            )
    validate_leg_times(legs)


def validate_leg_times(legs) -> None:
    """The time rules of a leg chain, in position order.

    Shared by publication and by a schedule change (L9A), which moves times
    only and so checks nothing else. ``legs`` needs ``position``,
    ``depart_at`` and ``arrive_at``.
    """

    for index, leg in enumerate(legs):
        # A leg with no arrival can never deliver: compatibility compares the
        # arrival at the drop-off node with the sender's deadline, so every
        # request ending there is refused. Publishing it would list a journey
        # nobody can be matched with. Writes have required an arrival since
        # J7B; this catches a draft written before that.
        if leg.arrive_at is None:
            raise JourneyDomainError(
                "journey_leg_arrival_required",
                f"Leg {leg.position} needs an arrival time before publication.",
            )
        if leg.arrive_at <= leg.depart_at:
            raise JourneyDomainError(
                "journey_leg_time_invalid",
                f"Leg {leg.position} arrival must be after departure.",
            )
        if index == 0:
            continue
        previous = legs[index - 1]
        if leg.depart_at <= previous.depart_at:
            raise JourneyDomainError(
                "journey_leg_time_order_invalid",
                "Journey leg departure times must be strictly increasing.",
            )
        if previous.arrive_at is not None and leg.depart_at < previous.arrive_at:
            raise JourneyDomainError(
                "journey_leg_time_order_invalid",
                "A leg cannot depart before the previous leg arrives.",
            )


def _lock_publishable(journey: Journey, *, actor, at) -> Journey:
    """Lock ``journey`` and refuse it unless every V1 publication gate is met."""

    locked = Journey.objects.select_for_update(no_key=True).get(pk=journey.pk)
    if locked.traveler_id != actor.pk:
        raise JourneyDomainError(
            "journey_not_owned",
            "Only the journey owner can publish it.",
        )
    from apps.accounts.deletion import refuse_leaving

    member = refuse_leaving(actor.pk)
    if member is None or not member.is_active:
        raise JourneyDomainError("account_inactive", "This account is no longer active.")
    if locked.status not in {
        Journey.Status.DRAFT,
        Journey.Status.PENDING_VERIFICATION,
        Journey.Status.ACTIVE,
    }:
        raise JourneyDomainError(
            "journey_status_not_publishable",
            f"A journey in status '{locked.status}' cannot be published.",
        )
    legs = list(
        JourneyLeg.objects.filter(journey=locked)
        .select_for_update(no_key=True)
        .order_by("position", "pk")
    )
    _validate_leg_sequence(locked, legs, at=at)
    validate_journey_verification_gates(locked, at=at)
    return locked


def _go_live(locked: Journey, *, at) -> None:
    locked.status = Journey.Status.ACTIVE
    locked.published_at = locked.published_at or at
    locked.save(update_fields=["status", "published_at", "updated_at"])
    # Route alerts are a durable obligation recorded with the publication
    # itself (L2A); the handler re-checks that the trip is still listed.
    from apps.discovery.alerts import schedule_route_alerts

    schedule_route_alerts(journey_id=locked.pk)
    # So are the "did you depart / arrive?" questions of L5A, one per leg.
    from .progress import schedule_leg_reminders

    schedule_leg_reminders(locked)


@transaction.atomic
def publish_journey(*, journey: Journey, actor) -> Journey:
    """Publish ``journey`` after enforcing every V1 verification gate.

    Locking the aggregate makes concurrent publish attempts idempotent. The
    returned instance is the locked, freshly loaded row rather than a stale
    caller-provided object.
    """

    at = timezone.now()
    locked = _lock_publishable(journey, actor=actor, at=at)
    if locked.status != Journey.Status.ACTIVE:
        _go_live(locked, at=at)
    return locked


@dataclass(frozen=True, slots=True)
class JourneyCancellationResult:
    journey: Journey
    released_allocations: int
    changed: bool


def cancel_journey(*, journey: Journey, actor) -> JourneyCancellationResult:
    """Cancel first, then idempotently release every pre-funding reservation."""

    # Imported lazily to avoid a trips -> deals -> matching -> trips cycle.
    from apps.deals.models import Deal
    from apps.finance.models import ScheduledJob
    from apps.finance.services import schedule_job

    changed = False
    with transaction.atomic():
        locked = Journey.objects.select_for_update(no_key=True).get(pk=journey.pk)
        if locked.traveler_id != actor.id:
            raise JourneyDomainError(
                "journey_not_owned",
                "Only the journey owner may cancel it.",
            )
        if locked.status in (Journey.Status.IN_PROGRESS, Journey.Status.COMPLETED):
            raise JourneyDomainError(
                "journey_not_cancellable",
                f"A journey in status '{locked.status}' cannot be cancelled.",
            )
        funded_deal = (
            Deal.objects.select_for_update(no_key=True)
            .filter(
                journey_id=locked.pk,
                status__in=(
                    Deal.Status.OFFER_ACCEPTED,
                    Deal.Status.FUNDED,
                    Deal.Status.PICKUP_READY,
                    Deal.Status.PICKED_UP,
                    Deal.Status.IN_TRANSIT,
                    Deal.Status.DELIVERY_READY,
                    Deal.Status.DELIVERY_CONFIRMED,
                    Deal.Status.PROTECTION_WINDOW,
                    Deal.Status.DISPUTED,
                ),
            )
            .order_by("pk")
            .first()
        )
        if funded_deal is not None:
            raise JourneyDomainError(
                "journey_has_funded_deal",
                "A journey with a funded or operational deal cannot be cancelled.",
            )
        if locked.status != Journey.Status.CANCELLED:
            locked.status = Journey.Status.CANCELLED
            locked.save(update_fields=["status", "updated_at"])
            changed = True

            # A worker can finish even if the request dies immediately after commit.
            schedule_job(
                kind=ScheduledJob.Kind.JOURNEY_CANCEL_MATCHES,
                key=f"journey_cancel_matches:{locked.pk}",
                run_at=timezone.now(),
                payload={"journey_id": locked.pk, "actor_id": actor.id},
            )

    from apps.deals.services import release_pending_deal_reservation

    # The cancelled status is committed before release locks are acquired.
    # An in-flight acceptance therefore either completes first and appears in
    # this query, or observes cancellation and rolls back.
    deal_ids = list(
        Deal.objects.filter(
            journey_id=locked.pk,
            status=Deal.Status.PAYMENT_REQUIRED,
        ).values_list("pk", flat=True)
    )
    released = 0
    for deal_id in deal_ids:
        result = release_pending_deal_reservation(
            deal_id=deal_id,
            reason="journey_cancelled",
            actor_id=actor.id,
        )
        released += result.released_allocations

    locked.refresh_from_db()
    return JourneyCancellationResult(
        journey=locked,
        released_allocations=released,
        changed=changed,
    )


def close_cancelled_journey_matches(
    journey_id: int, *, actor_id: int | None = None
) -> str:
    """The journey is terminal. Lock matches in order and close each only once."""
    from apps.matching.models import Match, MatchEvent, Offer

    traveler_id = Journey.objects.filter(
        pk=journey_id, status=Journey.Status.CANCELLED
    ).values_list("traveler_id", flat=True).first()
    if traveler_id is None:
        return "not_cancelled"
    with transaction.atomic():
        pending_matches = list(
            Match.objects.select_for_update(no_key=True)
            .filter(journey_id=journey_id, status=Match.Status.PENDING)
            .order_by("pk")
        )
        pending_ids = [match.pk for match in pending_matches]
        if pending_ids:
            now = timezone.now()
            Offer.objects.filter(
                match_id__in=pending_ids,
                status=Offer.Status.PENDING,
            ).update(status=Offer.Status.EXPIRED, responded_at=now)
            Match.objects.filter(pk__in=pending_ids).update(
                status=Match.Status.CANCELLED
            )
            MatchEvent.objects.bulk_create(
                [
                    MatchEvent(
                        match=match,
                        actor_id=traveler_id,
                        kind=MatchEvent.Kind.MATCH_CANCELLED,
                        payload={"reason": "journey_cancelled"},
                    )
                    for match in pending_matches
                ]
            )
            for match in pending_matches:
                redis_bus.publish_after_commit(
                    channels.OFFER_UPDATED,
                    {**match_resources(match), "reason": "trip_cancelled"},
                    targets=[match.sender_id, match.traveler_id],
                    actor_id=actor_id,
                )

    return "closed" if pending_ids else "already_closed"


# ---------------------------------------------------------------------------
# Editing a journey
# ---------------------------------------------------------------------------

#: Statuses whose route the owner may still rewrite.
#:
#: A draft is private and a pending-verification journey is still private —
#: nobody has matched it, reserved capacity on it, or paid for it, so the
#: route is still the traveller's own business.  Every other status has
#: somebody else's expectations attached: an ACTIVE journey is discoverable
#: and may already be under offer, IN_PROGRESS is being flown, and the
#: terminal statuses are history.  Rewriting any of those would silently move
#: a delivery somebody bought.
EDITABLE_JOURNEY_STATUSES = frozenset(
    {
        Journey.Status.DRAFT,
        Journey.Status.PENDING_VERIFICATION,
    }
)

#: Match states that mean a sender is already looking at this exact route.
_BLOCKING_MATCH_STATUSES = ("pending", "accepted")


@dataclass(frozen=True, slots=True)
class JourneyEditability:
    """Whether a journey may be rewritten, and if not, why."""

    editable: bool
    code: str = ""
    message: str = ""

    def raise_if_blocked(self) -> None:
        if not self.editable:
            raise JourneyDomainError(self.code, self.message)


def journey_editability(journey: Journey, *, actor) -> JourneyEditability:
    """Answer "can this journey still be edited?" with a reason.

    Callers use this both to authorise a write and to tell the owner why the
    edit affordance is unavailable.  Hiding the button explains nothing; the
    reason is the useful part.
    """

    # Imported lazily: deals -> matching -> trips would otherwise cycle.
    from apps.deals.models import Deal
    from apps.matching.models import Match

    if journey.traveler_id != getattr(actor, "pk", None):
        return JourneyEditability(
            False,
            "journey_not_owned",
            "Only the journey owner can edit it.",
        )
    if journey.status not in EDITABLE_JOURNEY_STATUSES:
        return JourneyEditability(
            False,
            "journey_not_editable",
            f"A journey in status '{journey.status}' can no longer be edited.",
        )
    # Belt and braces.  A draft should never carry these, but if one ever
    # does, the route is load-bearing for somebody else and must not move.
    if Deal.objects.filter(journey_id=journey.pk).exists():
        return JourneyEditability(
            False,
            "journey_has_dependent_state",
            "A delivery is already attached to this journey's route.",
        )
    if Match.objects.filter(
        journey_id=journey.pk, status__in=_BLOCKING_MATCH_STATUSES
    ).exists():
        return JourneyEditability(
            False,
            "journey_has_dependent_state",
            "A sender is already proposing against this journey's route.",
        )
    return JourneyEditability(True)


#: Server-owned route snapshot fields and the value that means "not
#: measured".  An edit that turns a drive leg into a flight must not keep the
#: road distance it used to have; leaving it would let a stale polyline
#: describe a segment nobody drives.
_ROUTE_SNAPSHOT_DEFAULTS = {
    "distance_meters": None,
    "route_duration_seconds": None,
    "route_polyline": "",
    "route_provider": "",
    "route_profile": "",
    "route_captured_at": None,
    "allowed_detour_meters": None,
    "route_metadata": dict,
}


#: Leg fields whose change makes an approved ticket prove a different trip.
#: Item for item, this is what a boarding pass or a ferry booking evidences.
_PROOF_BEARING_LEG_FIELDS = (
    "mode",
    "origin_place_id",
    "destination_place_id",
    "flight_number",
    "depart_at",
    "arrive_at",
)


def _normalized_flight_number(value: str | None) -> str:
    return (value or "").replace(" ", "").upper()


def _materially_changed_fields(existing: JourneyLeg, incoming: dict) -> list[str]:
    """Which proof-bearing fields differ between a stored leg and its edit."""

    changed: list[str] = []
    for field in _PROOF_BEARING_LEG_FIELDS:
        if field == "flight_number":
            before = _normalized_flight_number(existing.flight_number)
            after = _normalized_flight_number(incoming.get("flight_number", ""))
        elif field.endswith("_place_id"):
            before = getattr(existing, field)
            after = getattr(incoming.get(field[: -len("_id")]), "pk", None)
        else:
            before = getattr(existing, field)
            after = incoming.get(field)
        if before != after:
            changed.append(field)
    return changed


def _invalidate_leg_proofs(leg: JourneyLeg, *, changed_fields: list[str]) -> int:
    """Send a changed ticket leg's live proofs back for review.

    An approved proof is demoted to pending rather than deleted.  The image is
    still the evidence a reviewer needs, and the reviewer's earlier decision
    is preserved in ``metadata`` — the row's own constraint requires an
    approval to carry a reviewer, so the audit lives beside the status rather
    than inside it.

    A rejected proof is left alone: it was already refused, and re-opening it
    would erase the refusal.
    """

    now = timezone.now()
    affected = list(
        JourneyLegProof.objects.select_for_update(no_key=True)
        .filter(
            leg=leg,
            status__in=(
                JourneyLegProof.Status.APPROVED,
                JourneyLegProof.Status.PENDING,
            ),
        )
        .order_by("pk")
    )
    for proof in affected:
        history = list(proof.metadata.get("invalidations", []))
        history.append(
            {
                "at": now.isoformat(),
                "reason": "ticket_leg_materially_changed",
                "changed_fields": changed_fields,
                "previous_status": proof.status,
                "previous_reviewer_id": proof.reviewer_id,
                "previous_reviewed_at": (
                    proof.reviewed_at.isoformat() if proof.reviewed_at else None
                ),
            }
        )
        proof.metadata = {**proof.metadata, "invalidations": history}
        proof.status = JourneyLegProof.Status.PENDING
        proof.reviewer = None
        proof.reviewed_at = None
        proof.rejection_reason = ""
        proof.save(
            update_fields=[
                "metadata",
                "status",
                "reviewer",
                "reviewed_at",
                "rejection_reason",
                "updated_at",
            ]
        )
    return len(affected)


@dataclass(frozen=True, slots=True)
class JourneyRouteChange:
    """What one route edit did, in terms the owner needs to be told."""

    journey: Journey
    legs_created: int
    legs_updated: int
    legs_removed: int
    proofs_reset_for_review: int
    proofs_discarded: int


def replace_journey_route(
    *,
    journey: Journey,
    actor,
    start_place,
    destination_place,
    start_location,
    destination_location,
    notes: str,
    legs: list[dict],
    stops: Sequence[dict] = (),
    refused_categories: Sequence[str] = (),
    category_exceptions: Mapping[str, bool] | None = None,
    accepts_fragile: bool = True,
    excluded_routes: Sequence[Sequence[int]] = (),
    max_parcel_size: str = "",
) -> JourneyRouteChange:
    """Rewrite an editable journey's endpoints, leg chain and route options.

    The route options default to "no stop options, accepts everything, no
    route refused, any parcel size", which is what leaving them out of a
    whole-route write means.

    The chain is replaced as a unit under the aggregate lock.  Legs the client
    identified by ``id`` are updated in place, which is what carries an
    unchanged flight leg's reviewed proof across the edit; anything else is
    created, and any stored leg the client did not send is removed along with
    its proofs.

    The counts come back so the caller can say what happened, rather than
    letting a reviewed proof quietly become pending again.
    """

    with transaction.atomic():
        locked = Journey.objects.select_for_update(no_key=True).get(pk=journey.pk)
        journey_editability(locked, actor=actor).raise_if_blocked()

        stored = {
            leg.pk: leg
            for leg in JourneyLeg.objects.select_for_update(no_key=True)
            .filter(journey=locked)
            .order_by("position", "pk")
        }
        kept_ids = {leg["id"] for leg in legs if leg.get("id")}
        unknown = sorted(kept_ids - set(stored))
        if unknown:
            raise JourneyDomainError(
                "journey_leg_not_found",
                "This edit refers to legs that are not part of this journey.",
            )

        created = 0
        updated = 0
        reset_for_review = 0

        # Positions are unique per journey, so the incoming chain is parked in
        # a scratch band first.  Without it, moving leg 1 to position 0
        # collides with the leg still sitting there.
        scratch_offset = max((leg.position for leg in stored.values()), default=0) + (
            len(legs) + 1
        )
        for leg in stored.values():
            JourneyLeg.objects.filter(pk=leg.pk).update(
                position=leg.position + scratch_offset
            )

        for index, incoming in enumerate(legs):
            leg_id = incoming.pop("id", None)
            payload = {
                **{
                    field: (default() if callable(default) else default)
                    for field, default in _ROUTE_SNAPSHOT_DEFAULTS.items()
                },
                **incoming,
                "position": index,
            }
            if leg_id and leg_id in stored:
                existing = stored[leg_id]
                changed = _materially_changed_fields(existing, payload)
                for field, value in payload.items():
                    setattr(existing, field, value)
                existing.save()
                updated += 1
                # Only a ticket leg carries proof, and only a change to what
                # the proof evidences invalidates it.  A capacity edit does
                # not make a boarding pass wrong.
                if changed and (leg_requires_proof(existing) or "mode" in changed):
                    reset_for_review += _invalidate_leg_proofs(
                        existing, changed_fields=changed
                    )
            else:
                JourneyLeg.objects.create(journey=locked, **payload)
                created += 1

        removed_ids = set(stored) - kept_ids
        discarded = (
            JourneyLegProof.objects.filter(leg_id__in=removed_ids).count()
            if removed_ids
            else 0
        )
        removed = len(removed_ids)
        if removed_ids:
            JourneyLeg.objects.filter(pk__in=removed_ids).delete()

        # Stop options are written under the same journey lock that
        # acceptance takes first, and only while the journey is editable.
        JourneyStopDetail.objects.filter(journey=locked).delete()
        JourneyStopDetail.objects.bulk_create(
            [JourneyStopDetail(journey=locked, **stop) for stop in stops]
        )

        locked.start_place = start_place
        locked.destination_place = destination_place
        locked.start_location = start_location
        locked.destination_location = destination_location
        locked.notes = notes
        locked.refused_categories = sorted(set(refused_categories))
        locked.category_exceptions = dict(sorted((category_exceptions or {}).items()))
        locked.accepts_fragile = accepts_fragile
        locked.excluded_routes = sorted([list(pair) for pair in excluded_routes])
        locked.max_parcel_size = max_parcel_size
        locked.save(
            update_fields=[
                "start_place",
                "destination_place",
                "start_location",
                "destination_location",
                "notes",
                "refused_categories",
                "category_exceptions",
                "accepts_fragile",
                "excluded_routes",
                "max_parcel_size",
                "updated_at",
            ]
        )

        # The chain is re-read and re-validated exactly as publication would,
        # so an edit can never leave a journey in a shape publish will refuse.
        rewritten = list(
            JourneyLeg.objects.filter(journey=locked)
            .select_related("origin_place", "destination_place")
            .order_by("position", "pk")
        )
        _validate_leg_sequence(locked, rewritten)

    locked.refresh_from_db()
    return JourneyRouteChange(
        journey=locked,
        legs_created=created,
        legs_updated=updated,
        legs_removed=removed,
        proofs_reset_for_review=reset_for_review,
        proofs_discarded=discarded,
    )


# ---------------------------------------------------------------------------
# Going live by itself once the last check is approved
# ---------------------------------------------------------------------------

#: What an approval did to a trip, or what still keeps it from going live.
#: `apps.notifications.wording` says each one to the traveler.
TRIP_LIVE = "live"
TRIP_READY = "ready"
TRIP_NEEDS_ID = "id_missing"
TRIP_ID_IN_REVIEW = "id_review"
TRIP_NEEDS_TICKET = "ticket_missing"
TRIP_TICKET_IN_REVIEW = "ticket_review"
TRIP_NEEDS_ARRIVAL = "arrival_missing"
TRIP_DEPARTED = "departed"
TRIP_BLOCKED = "blocked"


def lock_unpublished_journeys(traveler_id: int) -> list[Journey]:
    """The traveler's trips that are not live yet, locked in one fixed order.

    An identity decision takes these locks before its own row, because every
    other path locks the journey first.
    """

    return list(
        Journey.objects.select_for_update(no_key=True)
        .filter(traveler_id=traveler_id, status__in=EDITABLE_JOURNEY_STATUSES)
        .order_by("pk")
    )


def _what_is_missing(journey: Journey, code: str) -> str:
    if code == DEPARTURE_NOT_FUTURE_CODE:
        return TRIP_DEPARTED
    if code == "journey_leg_arrival_required":
        return TRIP_NEEDS_ARRIVAL
    if code == "traveler_kyc_not_approved":
        in_review = KycSubmission.objects.filter(
            user_id=journey.traveler_id, status=KycSubmission.Status.PENDING
        ).exists()
        return TRIP_ID_IN_REVIEW if in_review else TRIP_NEEDS_ID
    if code in PROOF_GAP_CODES.values():
        gaps = journey_proof_gaps(JourneyLeg.objects.filter(journey=journey))
        in_review = all(leg_proof_state(leg) == STATE_PENDING for leg in gaps)
        return TRIP_TICKET_IN_REVIEW if in_review else TRIP_NEEDS_TICKET
    return TRIP_BLOCKED


def settle_after_approval(journey: Journey) -> str:
    """Post a trip that waited only for the check just approved.

    Every rule of `publish_journey` holds. The trip is posted only when its
    traveler left `auto_publish` on; otherwise it stays theirs to publish.
    Returns what became of the trip, or ``""`` when it was not waiting to go
    live. Runs in the caller's transaction, with the journey row locked.
    """

    if journey.status not in EDITABLE_JOURNEY_STATUSES:
        return ""
    at = timezone.now()
    try:
        locked = _lock_publishable(journey, actor=journey.traveler, at=at)
    except JourneyDomainError as exc:
        return _what_is_missing(journey, exc.code)
    except APIException:
        # The member is deleting their account: nothing of theirs goes live.
        return ""
    # Staff can pause a trip before it is live; posting it would show nobody.
    if locked.paused_at is not None:
        return TRIP_BLOCKED
    # Publishing asks for the current Terms, which only the traveler can accept.
    if not locked.auto_publish or not has_accepted(locked.traveler):
        return TRIP_READY
    _go_live(locked, at=at)
    return TRIP_LIVE


@transaction.atomic
def set_auto_publish(*, journey: Journey, actor, enabled: bool) -> None:
    """The traveler chooses whether the trip goes live by itself. Idempotent.

    Turning it on posts a trip whose last check was approved a moment before,
    so the choice never waits for an approval that already happened.
    """

    locked = _lock_journey(journey.pk)
    if locked.traveler_id != actor.pk:
        raise JourneyDomainError(
            "journey_not_owned", "Only the journey owner can change this."
        )
    if locked.status not in EDITABLE_JOURNEY_STATUSES:
        raise JourneyDomainError(
            "journey_not_editable",
            f"A journey in status '{locked.status}' can no longer be edited.",
        )
    if locked.auto_publish != enabled:
        locked.auto_publish = enabled
        locked.save(update_fields=["auto_publish", "updated_at"])
    if enabled:
        settle_after_approval(locked)


# ---------------------------------------------------------------------------
# Pausing a journey (spec 5.7)
# ---------------------------------------------------------------------------

#: Statuses in which a journey can be offered on, and so can be paused.
PAUSABLE_JOURNEY_STATUSES = frozenset(
    {Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS}
)
#: Staff may also pause a journey that is not live yet, so publishing it does
#: not quietly make it discoverable.
STAFF_PAUSABLE_JOURNEY_STATUSES = PAUSABLE_JOURNEY_STATUSES | EDITABLE_JOURNEY_STATUSES

PAUSED_BY_STAFF_CODE = "journey_paused_by_staff"


def _lock_journey(journey_id: int) -> Journey:
    return Journey.objects.select_for_update(no_key=True).get(pk=journey_id)


def _clear_pause(journey: Journey) -> None:
    journey.paused_at = None
    journey.paused_by_staff = False
    journey.pause_reason = ""
    journey.save(
        update_fields=["paused_at", "paused_by_staff", "pause_reason", "updated_at"]
    )


def _pause_state(journey: Journey) -> dict:
    return {
        "paused_at": journey.paused_at.isoformat() if journey.paused_at else None,
        "paused_by_staff": journey.paused_by_staff,
        "pause_reason": journey.pause_reason,
    }


@transaction.atomic
def pause_own_journey(*, journey: Journey, actor) -> Journey:
    """The traveler pauses their own live journey. Idempotent.

    The pause takes the journey row lock, which acceptance takes first, so an
    acceptance either commits before the pause or sees it and refuses. Funded
    deals are untouched: nothing here reads or writes them.
    """

    locked = _lock_journey(journey.pk)
    if locked.traveler_id != actor.pk:
        raise JourneyDomainError(
            "journey_not_owned", "Only the journey owner can pause it."
        )
    if locked.paused_at is not None:
        return locked
    if locked.status not in PAUSABLE_JOURNEY_STATUSES:
        raise JourneyDomainError(
            "journey_not_pausable",
            f"A journey in status '{locked.status}' cannot be paused.",
        )
    locked.paused_at = timezone.now()
    locked.save(update_fields=["paused_at", "updated_at"])
    return locked


@transaction.atomic
def resume_own_journey(*, journey: Journey, actor) -> Journey:
    """The traveler lifts their own pause. A staff pause is not theirs to lift."""

    locked = _lock_journey(journey.pk)
    if locked.traveler_id != actor.pk:
        raise JourneyDomainError(
            "journey_not_owned", "Only the journey owner can resume it."
        )
    if locked.paused_at is None:
        return locked
    if locked.paused_by_staff:
        raise JourneyDomainError(
            PAUSED_BY_STAFF_CODE,
            "Wassla staff paused this journey; contact support to resume it.",
        )
    _clear_pause(locked)
    return locked


def _require_journey_staff(actor) -> None:
    from apps.admin_panel.permissions import has_admin_permission

    if not has_admin_permission(actor, "manage_journeys"):
        raise PermissionDenied("Pausing journeys requires manage_journeys.")


def _staff_reason(reason: str) -> str:
    cleaned = (reason or "").strip()
    if not cleaned:
        raise JourneyDomainError(
            "journey_pause_reason_required", "A reason is required."
        )
    return cleaned


@transaction.atomic
def pause_journey(*, actor, journey_id: int, reason: str) -> Journey:
    """Staff pause any journey that is not finished, with a reason. Audited.

    A traveler's own pause becomes a staff pause, so the traveler can no
    longer lift it.
    """

    _require_journey_staff(actor)
    cleaned = _staff_reason(reason)
    locked = _lock_journey(journey_id)
    from apps.admin_panel.permissions import refuse_own_subject

    refuse_own_subject(actor.pk, locked.traveler_id)
    if locked.paused_by_staff:
        return locked
    if locked.status not in STAFF_PAUSABLE_JOURNEY_STATUSES:
        raise JourneyDomainError(
            "journey_not_pausable",
            f"A journey in status '{locked.status}' cannot be paused.",
        )
    before = _pause_state(locked)
    locked.paused_at = locked.paused_at or timezone.now()
    locked.paused_by_staff = True
    locked.pause_reason = cleaned[:500]
    locked.save(
        update_fields=["paused_at", "paused_by_staff", "pause_reason", "updated_at"]
    )

    from apps.admin_panel.services import record_admin_action

    record_admin_action(
        actor=actor,
        action="journey.paused",
        target=locked,
        before=before,
        after=_pause_state(locked),
        reason=cleaned,
    )
    return locked


@transaction.atomic
def resume_journey(*, actor, journey_id: int, reason: str) -> Journey:
    """Staff lift a staff pause, with a reason. Audited.

    A traveler's own pause is the traveler's choice, so staff cannot lift it.
    """

    _require_journey_staff(actor)
    cleaned = _staff_reason(reason)
    locked = _lock_journey(journey_id)
    from apps.admin_panel.permissions import refuse_own_subject

    refuse_own_subject(actor.pk, locked.traveler_id)
    if locked.paused_at is None:
        return locked
    if not locked.paused_by_staff:
        raise JourneyDomainError(
            "journey_paused_by_owner",
            "The traveler paused this journey; only they can resume it.",
        )
    before = _pause_state(locked)
    _clear_pause(locked)

    from apps.admin_panel.services import record_admin_action

    record_admin_action(
        actor=actor,
        action="journey.resumed",
        target=locked,
        before=before,
        after=_pause_state(locked),
        reason=cleaned,
    )
    return locked
