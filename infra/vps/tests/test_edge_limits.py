"""The public proxy bounds a request before the application sees it.

Runs the shipped edge Caddyfile with its upstream absent, as test_proxy_logs.py
does: 502 means the request passed the proxy's own limits, 413 and 400 that the
proxy refused it.
"""

from __future__ import annotations

import http.client
import json
import os
import re
import shutil
import subprocess
import unittest
from unittest.mock import patch

from test_proxy_logs import HERE, _Caddy, _free_port

#: Every route that takes a file, and nothing else.
UPLOADS = (
    "/kyc/submit",
    "/api/kyc/submit",
    "/admin/support/7/",
    "/api/admin/anything",
    "/api/me/photo",
    "/api/parcels/media",
    "/api/parcels/proofs",
    "/api/parcels/7/media",
    "/api/journeys/7/legs/8/proof",
    "/api/payouts/proofs",
    "/api/matches/7/chat/messages",
    "/api/support/messages",
    "/api/disputes/7/evidence",
    "/api/deals/7/problems/8/photo",
)
OTHERS = ("/api/auth/login", "/api/parcels", "/api/parcels/7", "/api/deals/7", "/api/journeys")
FORM = "multipart/form-data; boundary=x"
OVER = b"x" * 1_100_000


@unittest.skipUnless(
    os.environ.get("CADDY_BIN") or shutil.which("caddy") or shutil.which("docker"),
    "needs a caddy binary or Docker",
)
class EdgeLimitTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.port = _free_port()
        caddy = _Caddy(
            HERE / "Caddyfile",
            {
                "SITE_ADDRESS": f"http://:{cls.port}",
                "TLS_DIRECTIVE": "",
                "ACME_EMAIL": "owner@example.invalid",
                "ADMIN_CIDRS": "0.0.0.0/0",
                "WEBSOCKET_ORIGINS": "https://localhost",
            },
            cls.port,
        )
        cls.addClassCleanup(caddy.__exit__, None, None, None)
        caddy.__enter__()

    def send(self, path, body=b"", content_type="application/json"):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=15)
        self.addCleanup(connection.close)
        connection.request("POST", path, body, {"Content-Type": content_type})
        return connection.getresponse().status

    def test_only_a_file_sent_to_an_upload_route_may_be_large(self):
        for path in UPLOADS:
            with self.subTest(path=path):
                self.assertEqual(self.send(path, OVER, FORM), 502)
                self.assertEqual(self.send(path, OVER), 413)
        for path in OTHERS:
            with self.subTest(path=path):
                self.assertEqual(self.send(path, OVER, FORM), 413)
                self.assertEqual(self.send(path, OVER), 413)
                self.assertEqual(self.send(path, b"{}"), 502)

    def test_a_path_with_dots_is_refused_plain_or_encoded(self):
        for path in ("/api/../admin/", "/x/..%2fadmin/", "/x/%2e%2e/admin/", "/..;/admin/"):
            with self.subTest(path=path):
                self.assertEqual(self.send(path), 400)


@unittest.skipUnless(shutil.which("docker"), "needs Docker: the flags are files in the edge's volume")
@patch.dict(os.environ, {"CADDY_BIN": ""})
@patch("test_proxy_logs.shutil.which", lambda name: None)
class DeployFlagTests(unittest.TestCase):
    """The files `vps deploy` creates in the edge's volume."""

    def edge(self, flag):
        self.port = _free_port()
        caddy = _Caddy(
            HERE / "Caddyfile",
            {
                "SITE_ADDRESS": f"http://:{self.port}",
                "TLS_DIRECTIVE": "",
                "ACME_EMAIL": "owner@example.invalid",
                "ADMIN_CIDRS": "192.0.2.1/32",
                "WEBSOCKET_ORIGINS": "https://localhost",
            },
            self.port,
        )
        self.addCleanup(caddy.__exit__, None, None, None)
        caddy.__enter__()
        subprocess.run(["docker", "exec", caddy.name, "touch", f"/data/{flag}"], check=True)
        return caddy

    def answer(self, method, path, accept="*/*", **headers):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=15)
        self.addCleanup(connection.close)
        connection.request(method, path, headers={"Accept": accept, **headers})
        response = connection.getresponse()
        return response, response.read().decode()

    def test_maintenance_tells_every_request_that_wassla_is_being_updated(self):
        caddy = self.edge("maintenance")
        for method, path, accept in (
            ("GET", "/api/me", "application/json"),
            ("POST", "/api/payments/webhooks/stripe", "*/*"),
            ("GET", "/readyz", "*/*"),
            ("GET", "/admin/", "text/html"),
            ("GET", "/", "text/html,application/xhtml+xml"),
            ("GET", "/pay/guest/synthetic-token", "text/html"),
        ):
            with self.subTest(path=path):
                response, body = self.answer(method, path, accept)
                self.assertEqual(response.status, 503)
                self.assertEqual(response.headers["Retry-After"], "120")
                self.assertIn("no-store", response.headers["Cache-Control"])
                self.assertEqual(response.headers["Referrer-Policy"], "no-referrer")
                self.assertEqual(response.headers["X-Frame-Options"], "DENY")
                self.assertEqual(response.headers["X-Content-Type-Options"], "nosniff")
                self.assertNotIn("Server", response.headers)
                if "text/html" in accept:
                    self.assertIn("text/html", response.headers["Content-Type"])
                    for text in ("being updated", "mise à jour", "يجري تحديث"):
                        self.assertIn(text, body)
                else:
                    self.assertEqual(json.loads(body)["code"], "maintenance")
        self.assertIn("http.log.error", caddy._read())
        self.assertNotIn("synthetic-token", caddy._read())

    def test_the_stand_in_is_behind_the_same_refusals(self):
        self.edge("stand-in")
        for path, status in (
            ("/admin/", 403), ("/api/admin/health/deep", 403), ("/debug/vars", 404), ("/metrics", 404),
            ("/x/..%2fadmin/", 400), ("/api/me", 502), ("/ws/chat", 502),
        ):
            with self.subTest(path=path):
                self.assertEqual(self.answer("GET", path)[0].status, status)
        self.assertEqual(self.answer("GET", "/ws/chat", Origin="https://attacker.invalid")[0].status, 403)


class ComposeLimitTests(unittest.TestCase):
    def test_a_service_that_crashed_always_comes_back(self):
        policies = re.findall(r"^\s*restart: (.+)$", (HERE / "compose.yml").read_text(), re.M)
        self.assertEqual(policies.count("unless-stopped"), 5)
        self.assertEqual(set(policies), {"unless-stopped", "'no'"})


if __name__ == "__main__":
    unittest.main()
