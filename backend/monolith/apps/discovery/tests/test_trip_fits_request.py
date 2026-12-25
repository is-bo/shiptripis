"""The trip-fit alert the other way: "a traveler can take your parcel".

Run by a published journey's route-alert fan-out, before the route alerts, for
the senders whose open request the trip really fits and whose "tell me if
someone fits" switch is on (it is on from posting).
"""

from __future__ import annotations

import json
from datetime import timedelta

from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import UserBlock
from apps.core import channels
from apps.discovery.alerts import handle_route_alert_fanout
from apps.discovery.models import RouteAlert
from apps.discovery.trip_fit import SENDER_QUIET_PERIOD
from apps.notifications.models import Notification
from apps.notifications.push import _PUSH_SPECS
from apps.notifications.wording import _COPY
from apps.parcels.models import DeliveryRequest, ParcelRequest

from .support import DiscoveryWorld, activate_marketplace, client_for
from .test_l12a_trip_fit import ALLOWED_KEYS, FORBIDDEN_SUBSTRINGS


class SenderWorld(DiscoveryWorld):
    def setUp(self):
        self.build_discovery_world()

    def fan_out(self, journey=None) -> str:
        return handle_route_alert_fanout({"journey_id": (journey or self.journey).pk})

    def told(self) -> list[tuple[int, int, int]]:
        return [
            (row.recipient_id, row.payload["request_id"], row.payload["journey_id"])
            for row in Notification.objects.filter(
                channel=channels.DISCOVERY_TRIP_FITS_REQUEST
            ).order_by("pk")
        ]

    def change(self, **fields) -> None:
        DeliveryRequest.objects.filter(pk=self.request.pk).update(**fields)


class TripFitsRequestTests(SenderWorld, TestCase):
    def test_the_sender_is_told_with_two_ids_and_nothing_else(self):
        self.fan_out()

        self.assertEqual(self.told(), [(self.sender.pk, self.request.pk, self.journey.pk)])
        payload = Notification.objects.get(
            channel=channels.DISCOVERY_TRIP_FITS_REQUEST
        ).payload
        self.assertEqual(set(payload), ALLOWED_KEYS)
        rendered = json.dumps(payload)
        for forbidden in FORBIDDEN_SUBSTRINGS:
            self.assertNotIn(forbidden, rendered)

    def test_nobody_is_told_when_the_request_cannot_take_the_trip(self):
        lyon = self._locality("FR", "Lyon", "45.7640", "4.8357")
        cases = {
            "switched off by the sender": {"traveler_alerts": False},
            "no longer open": {"status": ParcelRequest.Status.CANCELLED},
            "hidden by staff": {"hidden_at": timezone.now(), "hidden_by": self.other},
            "another city": {"pickup_place": lyon},
            "too late for its deadline": {
                "deadline_at": self.drive_leg.arrive_at - timedelta(minutes=1)
            },
        }
        before = DeliveryRequest.objects.filter(pk=self.request.pk).values().get()
        for name, fields in cases.items():
            with self.subTest(name):
                self.change(**fields)
                self.fan_out()
                self.assertEqual(self.told(), [])
                self.change(
                    **{
                        key: before[key]
                        for key in (
                            "traveler_alerts",
                            "status",
                            "hidden_at",
                            "hidden_by_id",
                            "pickup_place_id",
                            "deadline_at",
                        )
                    }
                )
        self.fan_out()
        self.assertEqual(len(self.told()), 1)

    def test_a_blocked_pair_and_a_banned_sender_stay_quiet(self):
        block = UserBlock.objects.create(blocker=self.sender, blocked=self.traveler)
        self.fan_out()
        block.delete()
        type(self.sender).objects.filter(pk=self.sender.pk).update(is_banned=True)
        self.fan_out()
        self.assertEqual(self.told(), [])

    def test_a_trip_without_its_approved_ticket_tells_nobody(self):
        self.fan_out(self.unproven_flight_journey(self.new_traveler("tfr-ticket@example.com")))
        self.assertEqual(self.told(), [])

    def test_two_fitting_requests_of_one_sender_make_one_notification(self):
        self._request(self.paris, self.jijel, title="Second parcel")
        self.fan_out()
        self.assertEqual(len(self.told()), 1)

    def test_a_request_is_mentioned_once_per_quiet_period(self):
        second, _, _ = self._journey(self.new_traveler("tfr-second@example.com"))
        self.fan_out()
        self.fan_out()  # a replayed job
        self.fan_out(second)
        self.assertEqual(len(self.told()), 1)

        self.change(
            traveler_alerted_at=timezone.now() - SENDER_QUIET_PERIOD - timedelta(minutes=1)
        )
        self.fan_out(second)
        self.assertEqual([journey for *_, journey in self.told()], [self.journey.pk, second.pk])

    def test_a_sender_told_this_way_gets_no_route_alert_for_that_trip(self):
        for user in (self.sender, self.other):
            RouteAlert.objects.create(
                user=user,
                watches=RouteAlert.Watches.TRIPS,
                origin_locality=self.paris,
                destination_locality=self.jijel,
            )

        self.assertEqual(self.fan_out(), "notified:1")

        self.assertEqual(
            list(
                Notification.objects.filter(
                    channel=channels.DISCOVERY_ROUTE_ALERT
                ).values_list("recipient_id", flat=True)
            ),
            [self.other.pk],
        )

    def test_with_the_policy_switch_off_nobody_is_told(self):
        activate_marketplace({"discovery": {"trip_fit_alerts_enabled": False}})
        self.fan_out()
        self.assertEqual(self.told(), [])

    def test_the_channel_is_a_marketplace_push_in_three_languages(self):
        category, android_channel = _PUSH_SPECS[channels.DISCOVERY_TRIP_FITS_REQUEST]
        self.assertEqual(category, "marketplace")
        self.assertEqual(android_channel, "deliveries")
        self.assertEqual(
            set(_COPY[channels.DISCOVERY_TRIP_FITS_REQUEST]), {"en", "fr", "ar"}
        )


class RequestsWaitingTests(SenderWorld, TestCase):
    """The trip's own traveler: one notification for every parcel already waiting."""

    def waiting(self) -> list[tuple[int, int, int]]:
        return [
            (row.recipient_id, row.payload["journey_id"], row.payload["count"])
            for row in Notification.objects.filter(
                channel=channels.DISCOVERY_REQUESTS_WAITING
            ).order_by("pk")
        ]

    def test_all_the_fitting_parcels_make_one_notification(self):
        for index in range(2):
            self._request(self.paris, self.jijel, title=f"Waiting {index}")
        # A sender who wants no alert still has a parcel the traveler can carry.
        self.change(traveler_alerts=False)
        lyon = self._locality("FR", "Lyon", "45.7640", "4.8357")
        self._request(lyon, self.jijel, title="Near match")

        self.fan_out()
        self.fan_out()  # a replayed job

        self.assertEqual(self.waiting(), [(self.traveler.pk, self.journey.pk, 3)])
        payload = Notification.objects.get(
            channel=channels.DISCOVERY_REQUESTS_WAITING
        ).payload
        self.assertEqual(set(payload), {"event_id", "ts", "targets", "journey_id", "count"})

    def test_a_replay_after_another_parcel_opened_does_not_tell_again(self):
        self.fan_out()
        self._request(self.paris, self.jijel, title="Opened later")
        self.fan_out()
        self.assertEqual(self.waiting(), [(self.traveler.pk, self.journey.pk, 1)])

    def test_the_count_is_the_direct_fits_the_trip_screen_lists(self):
        self._request(self.paris, self.jijel, title="Second parcel")
        self.fan_out()
        listed = client_for(self.traveler).get(
            reverse("matches-compatible-requests-v1"), {"journey_id": self.journey.pk}
        )
        self.assertEqual(listed.data["count"], 2)
        self.assertEqual(self.waiting()[0][2], 2)

    def test_nothing_is_said_when_no_parcel_can_be_carried(self):
        block = UserBlock.objects.create(blocker=self.sender, blocked=self.traveler)
        self.fan_out()
        block.delete()
        self.change(hidden_at=timezone.now(), hidden_by=self.other)
        self.fan_out()
        self.change(hidden_at=None, hidden_by=None, status=ParcelRequest.Status.CANCELLED)
        self.fan_out()
        self.assertEqual(self.waiting(), [])

    def test_a_trip_that_is_no_longer_live_tells_nobody(self):
        type(self.journey).objects.filter(pk=self.journey.pk).update(
            paused_at=timezone.now()
        )
        self.assertEqual(self.fan_out(), "not_listed")
        self.assertEqual(self.waiting(), [])

    def test_with_the_policy_switch_off_nobody_is_told(self):
        activate_marketplace({"discovery": {"trip_fit_alerts_enabled": False}})
        self.fan_out()
        self.assertEqual(self.waiting(), [])


class TravelerAlertsSwitchTests(SenderWorld, TestCase):
    def put(self, user, body, status=200):
        response = client_for(user).put(
            reverse("parcels-traveler-alerts", args=(self.request.pk,)), body, format="json"
        )
        self.assertEqual(response.status_code, status, response.data)
        return response.data

    def shown(self):
        response = client_for(self.sender).get(
            reverse("matches-find-travelers-v1"), {"parcel_id": self.request.pk}
        )
        return response.data["request"]["traveler_alerts"]

    def test_it_is_on_from_posting_and_follows_the_sender(self):
        self.assertIs(self.shown(), True)
        self.assertEqual(self.put(self.sender, {"on": False}), {"traveler_alerts": False})
        self.assertIs(self.shown(), False)
        self.assertEqual(self.put(self.sender, {"on": True}), {"traveler_alerts": True})
        self.assertIs(self.shown(), True)

    def test_only_the_sender_can_change_it(self):
        for user in (self.traveler, self.other):
            self.put(user, {"on": False}, status=404)
        self.put(self.sender, {}, status=400)
        self.request.refresh_from_db()
        self.assertIs(self.request.traveler_alerts, True)

    def test_it_is_not_offered_while_the_alerts_are_switched_off(self):
        activate_marketplace({"discovery": {"trip_fit_alerts_enabled": False}})
        self.assertIsNone(self.shown())
