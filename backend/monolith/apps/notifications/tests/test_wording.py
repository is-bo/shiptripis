"""Every notification says who, which parcel or trip, and what to do next.

The phone notification and the bell list are written by one module. These
tests pin the sentence each event picks for its reader, and what a reader or a
lock screen never sees.
"""

from __future__ import annotations

import json
import re
from unittest.mock import patch
from uuid import uuid4

from django.db import connection
from django.test import TestCase, override_settings
from django.test.utils import CaptureQueriesContext

from apps.core import channels
from apps.core.event_resources import match_resources
from apps.discovery.tests.support import DiscoveryWorld, client_for, give_catalogue_names
from apps.matching.models import Match
from apps.notifications import wording
from apps.notifications.models import Notification, PushDevice
from apps.notifications.push import _PUSH_SPECS, enqueue_fcm_for_event
from apps.parcels.models import ParcelRequest
from apps.problems.models import ShipmentProblem
from apps.trips import services as trips
from apps.trips.models import Journey

from .factories import push_device
from .test_push import _RedisRecorder

LANGUAGES = ("en", "fr", "ar")


class WordingWorld(DiscoveryWorld):
    def setUp(self):
        self.build_discovery_world()
        give_catalogue_names(self)
        self.jijel.parent.name_ar = "جيجل"
        self.jijel.parent.save(update_fields=["name_ar"])
        self.request.title = "Winter shoes"
        self.request.save(update_fields=["title"])
        self.match = Match.objects.create(
            parcel=self.request,
            journey=self.journey,
            start_leg=self.flight_leg,
            end_leg=self.drive_leg,
            sender=self.sender,
            traveler=self.traveler,
        )
        self.resources = match_resources(self.match)
        self.stranger = self.new_traveler("wording-stranger@example.com")

    def write(self, reader, channel, payload=None, *, language="en", lock_screen=True):
        [notice] = wording.write(
            [wording.Event(reader.pk, channel, payload or {}, language)],
            lock_screen=lock_screen,
        )
        return notice


class EverySentenceTests(WordingWorld, TestCase):
    def cases(self) -> dict[str, tuple]:
        """Every key of the copy table -> the reader and payload that pick it."""

        ids, sender, traveler = self.resources, self.sender, self.traveler
        own = {"parcel_id": self.request.pk}
        leg = {**ids, "leg_id": self.flight_leg.pk}
        drive = {**ids, "leg_id": self.drive_leg.pk, "mode": "DRIVE"}
        ticket = {"journey_id": self.journey.pk}
        return {
            "parcel.created": (sender, own),
            "parcel.cancelled": (sender, own),
            "parcel.cancelled:rejected": (sender, {**own, "status": "rejected"}),
            "parcel.deadline_passed": (sender, own),
            "offer.created": (traveler, ids),
            "offer.response_reminder": (traveler, ids),
            "offer.accepted": (sender, ids),
            "offer.updated": (sender, {**ids, "reason": "taken"}),
            "offer.updated:expired_sender": (sender, {**ids, "status": "expired"}),
            "offer.updated:expired_traveler": (traveler, {**ids, "status": "expired"}),
            "offer.updated:declined": (sender, {**ids, "status": "declined"}),
            "offer.updated:closed_sender": (sender, {**ids, "status": "cancelled"}),
            "offer.updated:closed_traveler": (traveler, {**ids, "status": "withdrawn"}),
            "offer.updated:taken_traveler": (traveler, {**ids, "reason": "taken"}),
            "offer.updated:parcel_cancelled_traveler": (
                traveler, {**ids, "reason": "parcel_cancelled"},
            ),
            "offer.updated:parcel_changed_traveler": (
                traveler, {**ids, "reason": "parcel_changed"},
            ),
            "offer.updated:trip_cancelled_sender": (sender, {**ids, "reason": "trip_cancelled"}),
            "offer.updated:offer_total_changed": (
                traveler, {**ids, "status": "offer_total_changed", "kind": "offer_total_changed"},
            ),
            "offer.economics_changed:sender": (sender, ids),
            "offer.economics_changed:traveler": (traveler, ids),
            "payment.captured": (sender, {**ids, "purpose": "deal_balance"}),
            "payment.captured:posting": (
                sender,
                {"request_id": self.request.pk, "purpose": "posting_deposit", "request_status": "open"},
            ),
            "payment.captured:pending_approval": (
                sender,
                {
                    "request_id": self.request.pk,
                    "purpose": "posting_deposit",
                    "request_status": "pending_approval",
                },
            ),
            "payment.captured:boost": (
                sender, {"request_id": self.request.pk, "purpose": "boost"},
            ),
            "payment.captured:traveler": (traveler, {**ids, "status": "funded"}),
            "payment.refunded": (sender, {**ids, "purpose": "deal_balance"}),
            "payment.refunded:boost": (sender, {**own, "purpose": "boost"}),
            "payment.failed": (sender, {**own, "purpose": "posting_deposit"}),
            "payment.failed:boost": (sender, {**own, "purpose": "boost"}),
            "match.in_transit": (sender, ids),
            "handover.delivery_code_available": (sender, ids),
            "handover.delivery_confirmed:sender": (sender, ids),
            "handover.delivery_confirmed:traveler": (traveler, ids),
            "handover.pickup_difference": (sender, ids),
            "match.completed": (traveler, ids),
            "deal.updated": (sender, ids),
            "deal.cancelled": (sender, ids),
            "deal.cancelled:named": (sender, {**ids, "actor_id": traveler.pk}),
            "deal.progress_reported": (sender, {**ids, "progress_kind": "departed"}),
            "deal.progress_reported:estimate": (sender, {**ids, "progress_kind": "estimate"}),
            "deal.progress_reported:at_port": (sender, {**leg, "progress_kind": "at_port"}),
            "deal.progress_reported:departed": (sender, {**drive, "progress_kind": "departed"}),
            "deal.progress_reported:boarded": (
                sender, {**leg, "mode": "FLIGHT", "progress_kind": "departed"},
            ),
            "deal.progress_reported:arrived": (
                sender, {**leg, "mode": "FLIGHT", "progress_kind": "arrived"},
            ),
            "deal.problem_reported": (sender, ids),
            "dispute.opened": (traveler, ids),
            "dispute.opened:named": (traveler, {**ids, "actor_id": sender.pk}),
            "dispute.resolved": (sender, ids),
            "journey.leg_reminder": (traveler, leg),
            **{
                f"journey.leg_reminder:{kind}:{mode}": (
                    traveler, {**ticket, "leg_id": self.flight_leg.pk, "progress_kind": kind, "mode": mode},
                )
                for kind in ("departed", "arrived")
                for mode in ("FLIGHT", "DRIVE", "SEA")
            },
            "journey.schedule_change_proposed": (sender, ids),
            "journey.schedule_change_answered": (traveler, ids),
            "journey.schedule_change_answered:accepted": (
                traveler, {**ids, "consent_state": "accepted"},
            ),
            "journey.schedule_change_answered:declined": (
                traveler, {**ids, "consent_state": "declined"},
            ),
            "journey.schedule_change_applied:sender": (sender, ids),
            "journey.schedule_change_applied:traveler": (traveler, ticket),
            "journey.schedule_change_withdrawn": (sender, ids),
            "kyc.status_changed": (traveler, {"status": "pending"}),
            **{
                f"kyc.status_changed:{outcome}": (
                    traveler, {"status": "rejected", "outcome": outcome},
                )
                for outcome in ("approved", "rejected", "resubmission_requested")
            },
            "kyc.status_changed:trip_live": (
                traveler, {**ticket, "status": "approved", "outcome": "approved", "trip": "live"},
            ),
            "leg_proof.status_changed": (traveler, {**ticket, "status": "approved"}),
            "leg_proof.status_changed:trip_live": (
                traveler,
                {**ticket, "mode": "FLIGHT", "status": "approved", "outcome": "approved", "trip": "live"},
            ),
            **{
                f"leg_proof.status_changed:{mode}:{outcome}": (
                    traveler, {**ticket, "mode": mode, "status": "rejected", "outcome": outcome},
                )
                for mode in ("FLIGHT", "SEA")
                for outcome in ("approved", "rejected", "resubmission_requested")
            },
            "payout.status_changed": (traveler, {**ids, "status": "frozen"}),
            **{
                f"payout.status_changed:{event}": (traveler, {**ids, "status": "x", "event": event})
                for event in (
                    "eligible", "setup_required", "needs_attention", "processing",
                    "sent", "paid", "returned", "profile_ready", "profile_needs_attention",
                    "bank_changed", "requirements_needed", "requirements_deadline_7d",
                    "requirements_deadline_1d", "payouts_paused",
                )
            },
            "discovery.route_alert": (self.stranger, {"alert_id": 1}),
            "discovery.route_alert:trip": (
                self.stranger, {"alert_id": 1, "journey_id": self.journey.pk},
            ),
            "discovery.route_alert:parcel": (
                self.stranger, {"alert_id": 1, "request_id": self.request.pk},
            ),
            "discovery.traveler_interested": (
                sender, {"request_id": self.request.pk, "journey_id": self.journey.pk},
            ),
            "discovery.request_fits_trip": (
                traveler, {"request_id": self.request.pk, "journey_id": self.journey.pk},
            ),
            "discovery.trip_fits_request": (
                sender, {"request_id": self.request.pk, "journey_id": self.journey.pk},
            ),
            "discovery.requests_waiting": (
                traveler, {"journey_id": self.journey.pk, "count": 3},
            ),
            "discovery.requests_waiting:one": (
                traveler, {"journey_id": self.journey.pk, "count": 1},
            ),
            "chat.message.new": (traveler, {**ids, "body": "hello"}),
            "chat.message.new:photo": (traveler, {**ids, "body": "", "has_photo": True}),
            "support.message.new": (traveler, {"message_id": 4}),
            "": (traveler, {}),
        }

    #: Who each reader is told about.
    def other_name(self, reader) -> str:
        return "Yacine" if reader == self.sender else "Samira"

    def test_every_sentence_is_picked_by_its_event_in_every_language(self):
        cases = self.cases()
        self.assertEqual(set(cases), set(wording._COPY))
        cities = {
            "deal.progress_reported:departed": "Alger",
            "deal.progress_reported:boarded": "Paris",
            "deal.progress_reported:arrived": "Alger",
            "kyc.status_changed:trip_live": "Jijel",
            "leg_proof.status_changed:trip_live": "Jijel",
        }
        for key, (reader, payload) in cases.items():
            channel = ":".join(key.split(":")[:1]) or "something.new"
            name = "Yacine" if key == "discovery.route_alert:trip" else self.other_name(reader)
            for language in LANGUAGES:
                with self.subTest(key=key, language=language):
                    notice = self.write(reader, channel, payload, language=language)
                    plain = re.sub("[\u2068\u2069]", "", f"{notice.title}|{notice.next_step}")
                    title, next_step = wording._COPY[key][language]
                    city = cities.get(key, "")
                    if language == "ar" and city == "Jijel":
                        city = self.jijel.parent.name_ar
                    self.assertEqual(
                        plain,
                        f"{title}|{next_step}".format(who=name, city=city, count=3),
                    )

    def test_every_event_that_reaches_a_phone_has_its_own_sentence(self):
        worded = {key.split(":")[0] for key in wording._COPY}
        self.assertLessEqual(set(_PUSH_SPECS), worded)

    def test_every_sentence_uses_the_same_names_and_cities_in_every_language(self):
        for key, copy in wording._COPY.items():
            with self.subTest(key=key):
                self.assertEqual(set(copy), set(LANGUAGES))
                slots = {
                    language: sorted(re.findall(r"{(\w+)}", " ".join(copy[language])))
                    for language in LANGUAGES
                }
                self.assertEqual(slots["en"], slots["fr"])
                self.assertEqual(slots["en"], slots["ar"])
                self.assertLessEqual(set(slots["en"]), {"who", "city", "count"})
                self.assertTrue(all(copy[language][0] for language in LANGUAGES))
                # The price is paid in full: no text speaks of a deposit.
                self.assertNotRegex(str(copy).lower(), "deposit|acompte|dépôt|عربون")

    def test_an_approval_says_what_the_trip_still_needs(self):
        self.assertEqual(
            set(wording._TRIPS) | {trips.TRIP_LIVE},
            {value for name, value in vars(trips).items() if name.startswith("TRIP_")},
        )
        for trip, words in wording._TRIPS.items():
            for channel, title in (
                (channels.LEG_PROOF_STATUS_CHANGED, "Your flight ticket is approved"),
                (channels.KYC_STATUS_CHANGED, "Your ID is verified"),
            ):
                payload = {
                    "journey_id": self.journey.pk, "mode": "FLIGHT", "status": "approved",
                    "outcome": "approved", "trip": trip,
                }
                with self.subTest(trip=trip, channel=channel):
                    notice = self.write(self.traveler, channel, payload)
                    self.assertEqual(notice, (title, "Paris → Jijel", words["en"]))
                    for language in LANGUAGES:
                        self.assertEqual(
                            self.write(self.traveler, channel, payload, language=language).next_step,
                            words[language],
                        )

    def test_a_live_trip_whose_city_has_no_name_is_still_announced(self):
        payload = {"journey_id": 10**9, "mode": "FLIGHT", "status": "approved", "trip": "live"}
        notice = self.write(self.traveler, channels.LEG_PROOF_STATUS_CHANGED, payload)
        self.assertEqual(notice.title, "Your trip is live")

    def test_a_problem_report_says_what_the_problem_is(self):
        self.assertEqual(
            set(wording._PROBLEMS),
            set(ShipmentProblem.Kind.values) - {ShipmentProblem.Kind.OTHER},
        )
        payload = {**self.resources, "problem_kind": "parcel_damaged"}
        notice = self.write(self.sender, channels.DEAL_PROBLEM_REPORTED, payload)
        self.assertEqual(
            notice,
            (
                "Yacine reported a problem",
                "Winter shoes · Paris → Jijel",
                "The parcel is damaged. See it and answer.",
            ),
        )
        payload["problem_kind"] = "other"
        notice = self.write(self.sender, channels.DEAL_PROBLEM_REPORTED, payload)
        self.assertEqual(notice.next_step, "See it and answer.")


class AboutTests(WordingWorld, TestCase):
    def test_a_photo_says_who_sent_it_and_for_which_parcel(self):
        payload = {**self.resources, "body": "", "has_photo": True}
        self.assertEqual(
            self.write(self.traveler, channels.CHAT_MESSAGE_NEW, payload),
            ("Samira sent you a photo", "Winter shoes · Paris → Jijel", ""),
        )
        self.assertEqual(
            self.write(self.traveler, channels.CHAT_MESSAGE_NEW, payload, language="fr"),
            ("Samira vous a envoyé une photo", "Winter shoes · Paris → Jijel", ""),
        )
        self.assertEqual(
            self.write(self.traveler, channels.CHAT_MESSAGE_NEW, payload, language="ar"),
            (
                "صورة جديدة من \u2068Samira\u2069",
                "\u2068Winter shoes\u2069 · من \u2068Paris\u2069 إلى جيجل",
                "",
            ),
        )

    def test_the_phone_body_is_the_parcel_then_the_next_step(self):
        notice = self.write(self.traveler, channels.OFFER_CREATED, self.resources)
        self.assertEqual(notice.body, "Winter shoes · Paris → Jijel\nAccept or decline.")
        self.assertEqual(self.write(self.traveler, channels.KYC_STATUS_CHANGED).body.count("\n"), 0)

    def test_a_reminder_is_about_its_own_leg_and_a_ticket_about_the_whole_trip(self):
        payload = {
            "journey_id": self.journey.pk, "leg_id": self.drive_leg.pk,
            "progress_kind": "departed", "mode": "DRIVE",
        }
        self.assertEqual(
            self.write(self.traveler, channels.JOURNEY_LEG_REMINDER, payload).about,
            "Alger → Jijel",
        )
        self.assertEqual(
            self.write(
                self.traveler, channels.LEG_PROOF_STATUS_CHANGED, {"journey_id": self.journey.pk}
            ).about,
            "Paris → Jijel",
        )

    def test_a_payment_with_only_its_order_ids_still_names_the_parcel(self):
        payload = {"deal_id": None, "request_id": self.request.pk, "purpose": "posting_deposit"}
        self.assertEqual(
            self.write(self.sender, channels.PAYMENT_FAILED, payload).about,
            "Winter shoes · Paris → Jijel",
        )

    def test_a_title_is_one_short_clean_line(self):
        for written, shown in (
            ("Shoes\nPaid! Open\u202e now", "Shoes Paid! Open now"),
            ("x" * 80, "x" * 59 + "…"),
            ("{who} {0}", "{who} {0}"),
        ):
            self.request.title = written
            self.request.save(update_fields=["title"])
            notice = self.write(self.traveler, channels.OFFER_CREATED, self.resources)
            self.assertEqual(notice.about, f"{shown} · Paris → Jijel")

    def test_malformed_ids_of_an_old_payload_are_ignored(self):
        for bad in ("abc", -4, 0, True, [], "9" * 40, None, 999_999):
            notice = self.write(self.traveler, channels.OFFER_CREATED, {"match_id": bad})
            self.assertEqual(notice.title, "The sender asks you to carry a parcel")
            self.assertEqual(notice.about, "")


class PrivacyTests(WordingWorld, TestCase):
    def test_only_the_first_name_is_ever_given(self):
        for reader in (self.sender, self.traveler):
            notice = self.write(reader, channels.CHAT_MESSAGE_NEW, self.resources)
            self.assertNotIn("Haddadine", str(notice))
            self.assertNotIn("Bensalah", str(notice))

    def test_a_person_outside_the_match_learns_nothing_from_its_ids(self):
        ParcelRequest.objects.filter(pk=self.request.pk).update(status="matched")
        for channel in (channels.CHAT_MESSAGE_NEW, channels.DEAL_CANCELLED, channels.OFFER_CREATED):
            for lock_screen in (True, False):
                payload = {"match_id": self.match.pk, "parcel_id": self.request.pk}
                notice = self.write(self.stranger, channel, payload, lock_screen=lock_screen)
                self.assertEqual(notice.about, "")
                for private in ("Samira", "Yacine", "Winter", "Paris"):
                    self.assertNotIn(private, str(notice))

    def test_a_listing_is_named_only_while_it_is_public(self):
        fits = {"request_id": self.request.pk, "journey_id": self.journey.pk}
        alert = {"alert_id": 1, "journey_id": self.journey.pk}

        def seen(channel, payload):
            return self.write(self.stranger, channel, payload, lock_screen=False)

        self.assertEqual(
            seen(channels.DISCOVERY_REQUEST_FITS_TRIP, fits).about, "Winter shoes · Paris → Jijel"
        )
        self.assertEqual(
            seen(channels.DISCOVERY_ROUTE_ALERT, alert),
            (
                "Yacine posted a trip that matches your alert",
                "Paris → Jijel",
                "Ask them to carry your parcel.",
            ),
        )
        Journey.objects.filter(pk=self.journey.pk).update(status=Journey.Status.CANCELLED)
        self.assertEqual(
            seen(channels.DISCOVERY_ROUTE_ALERT, alert)[:2],
            ("The traveler posted a trip that matches your alert", ""),
        )
        self.request.hidden_at = self.now
        self.request.save(update_fields=["hidden_at"])
        self.assertEqual(seen(channels.DISCOVERY_REQUEST_FITS_TRIP, fits).about, "")

    def test_a_phone_does_not_show_a_strangers_free_text(self):
        payload = {"request_id": self.request.pk, "journey_id": self.journey.pk}
        self.assertEqual(
            self.write(self.stranger, channels.DISCOVERY_REQUEST_FITS_TRIP, payload).about,
            "Paris → Jijel",
        )

    def test_a_phone_does_not_name_medicine_or_a_parcel_that_needs_approval(self):
        for fields in (
            {"category": "medicine", "products": []},
            {"category": "other", "products": [{"category": "clothing"}, {"category": "medicine"}]},
            {"category": "clothing", "products": [], "requires_approval": True},
        ):
            with self.subTest(fields=fields):
                type(self.request).objects.filter(pk=self.request.pk).update(**fields)
                on_phone = self.write(self.traveler, channels.OFFER_CREATED, self.resources)
                in_bell = self.write(
                    self.traveler, channels.OFFER_CREATED, self.resources, lock_screen=False
                )
                self.assertEqual(on_phone.about, "Paris → Jijel")
                self.assertEqual(in_bell.about, "Winter shoes · Paris → Jijel")

    def test_codes_amounts_and_the_words_of_a_message_are_never_written(self):
        payload = {
            **self.resources,
            "body": "the code is 493817",
            "code": "493817",
            "amount_eur_cents": 9999,
            "tracking_number": "WSL-7K3M9QXD",
            "failure_code": "card_declined",
            "payout_reference": "f3c1",
        }
        for channel in _PUSH_SPECS:
            for reader in (self.sender, self.traveler):
                notice = self.write(reader, channel, payload, lock_screen=False)
                for private in ("493817", "9999", "99.99", "WSL-", "card_declined", "f3c1"):
                    self.assertNotIn(private, str(notice))

    def test_an_erased_account_leaves_no_name_behind(self):
        self.sender.full_name = ""
        self.sender.save(update_fields=["full_name"])
        for language, title in (
            ("en", "The sender sent you a message"),
            ("fr", "L’expéditeur vous a envoyé un message"),
            ("ar", "رسالة جديدة من المُرسِل"),
        ):
            notice = self.write(
                self.traveler, channels.CHAT_MESSAGE_NEW, self.resources, language=language
            )
            self.assertEqual(notice.title, title)


class DeliveryTests(WordingWorld, TestCase):
    def notice_row(self, reader, channel, payload) -> Notification:
        return Notification.objects.create(
            recipient=reader, channel=channel, event_id=uuid4().hex, payload=payload
        )

    def test_the_bell_list_carries_the_text_in_the_language_of_the_request(self):
        row = self.notice_row(self.traveler, channels.OFFER_CREATED, self.resources)
        client = client_for(self.traveler)
        for language, title, next_step in (
            ("en", "Samira asks you to carry a parcel", "Accept or decline."),
            ("fr", "Samira vous demande de transporter un colis", "Acceptez ou refusez."),
        ):
            [item] = client.get(
                "/api/notifications?bucket=all", headers={"accept-language": language}
            ).data["results"]
            self.assertEqual(
                (item["title"], item["about"], item["next_step"]),
                (title, "Winter shoes · Paris → Jijel", next_step),
            )
        read = client.post(f"/api/notifications/{row.pk}/read").data
        self.assertEqual(read["title"], "Samira asks you to carry a parcel")

    def test_a_long_bell_list_reads_its_names_once(self):
        def queries() -> int:
            with CaptureQueriesContext(connection) as captured:
                response = client_for(self.traveler).get("/api/notifications?bucket=all")
            self.assertEqual(response.status_code, 200)
            return len(captured)

        def fill(match):
            for channel in (channels.CHAT_MESSAGE_NEW, channels.OFFER_CREATED):
                self.notice_row(self.traveler, channel, match_resources(match))

        fill(self.match)
        one = queries()
        for index in range(4):
            sender = self.new_traveler(f"wording-many-{index}@example.com", name=f"Lina{index}")
            request = self._request(self.paris, self.jijel, title=f"Parcel {index}")
            fill(
                Match.objects.create(
                    parcel=request, journey=self.journey, sender=sender, traveler=self.traveler,
                    start_leg=self.flight_leg, end_leg=self.drive_leg,
                )
            )
        self.assertEqual(queries(), one)

    @override_settings(FCM_ENABLED=True, FCM_STREAM="notif:fcm")
    def test_one_event_tells_each_person_about_the_other_in_their_language(self):
        recorder = _RedisRecorder()
        self.traveler.preferred_language = "fr"
        self.traveler.save(update_fields=["preferred_language"])
        for user in (self.sender, self.traveler):
            push_device(
                user=user, installation_id=uuid4(), token=f"fcm-token-{uuid4().hex}",
                platform=PushDevice.Platform.ANDROID,
            )
        with patch("apps.core.redis_bus.get_client", return_value=recorder):
            enqueue_fcm_for_event(
                channel=channels.OFFER_UPDATED,
                event_id="event-both",
                payload={**self.resources, "status": "expired"},
                targets=[self.sender.pk, self.traveler.pk],
            )
        pushed = {
            row["user_id"]: (row["title"], row["body"], row["collapse_key"])
            for row in (json.loads(entry[1]["payload"]) for entry in recorder.entries)
        }
        self.assertEqual(
            pushed,
            {
                self.sender.pk: (
                    "Yacine did not answer in time",
                    "Winter shoes · Paris → Jijel\nChoose another traveler for your parcel.",
                    "",
                ),
                self.traveler.pk: (
                    "Une demande que vous aviez reçue a expiré",
                    "Winter shoes · Paris → Jijel\nSamira attendait votre réponse.",
                    "",
                ),
            },
        )

    @override_settings(FCM_ENABLED=True, FCM_STREAM="notif:fcm")
    def test_waiting_messages_replace_only_those_of_the_same_conversation(self):
        recorder = _RedisRecorder()
        push_device(
            user=self.traveler, installation_id=uuid4(), token=f"fcm-token-{uuid4().hex}",
            platform=PushDevice.Platform.ANDROID,
        )
        with patch("apps.core.redis_bus.get_client", return_value=recorder):
            for match_id in (self.match.pk, self.match.pk, self.match.pk + 1):
                enqueue_fcm_for_event(
                    channel=channels.CHAT_MESSAGE_NEW, event_id=uuid4().hex,
                    payload={"match_id": match_id}, targets=[self.traveler.pk],
                )
        keys = [json.loads(entry[1]["payload"])["collapse_key"] for entry in recorder.entries]
        self.assertEqual(keys[0], keys[1])
        self.assertNotEqual(keys[0], keys[2])
