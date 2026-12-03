"""Simulated outage: a failed unit emails the owner, through a stand-in Sender.net.

A local HTTP server plays the provider, so the test proves the request shape
(bearer token, To address, problem codes), the de-duplication and the failure
path without touching the network.
"""
import importlib.util
import io
import json
from http.server import BaseHTTPRequestHandler, HTTPServer
import os
from pathlib import Path
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    "alert", Path(__file__).resolve().parents[1] / "alert.py"
)
alert = importlib.util.module_from_spec(spec)
spec.loader.exec_module(alert)

UNIT = "wacla-monitor.service"
TOKEN = "sender-net-test-token-not-a-real-secret"


class SenderNet(BaseHTTPRequestHandler):
    status = 200
    posts = []

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = json.loads(self.rfile.read(length))
        type(self).posts.append(
            {"authorization": self.headers.get("Authorization"), "body": body}
        )
        answer = json.dumps({"success": type(self).status < 400}).encode()
        self.send_response(type(self).status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(answer)))
        self.end_headers()
        self.wfile.write(answer)

    def log_message(self, *args):
        pass


class AlertTests(unittest.TestCase):
    def setUp(self):
        SenderNet.posts = []
        SenderNet.status = 200
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.state = self.root / "alert-state"
        self.monitor_state = self.root / "wacla-state"
        self.monitor_state.mkdir()
        self.secrets = self.root / "secrets"
        self.secrets.mkdir()
        (self.secrets / "app.json").write_text(
            json.dumps({"SENDER_NET_API_TOKEN": TOKEN})
        )
        self.server = HTTPServer(("127.0.0.1", 0), SenderNet)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.environment = {
            "WACLA_CONFIG": str(self.root / "stack.env"),
            "STATE_DIRECTORY": str(self.state),
            "WACLA_STATE": str(self.monitor_state),
        }
        self.configure()

    def configure(self, *, recipient="owner@example.com"):
        (self.root / "stack.env").write_text(
            "\n".join(
                (
                    "# literal config, never shell",
                    "SITE_ADDRESS=wassla.eu",
                    f"SECRETS_DIR={self.secrets}",
                    "EMAIL_FROM_ADDR=contact@wassla.eu",
                    "EMAIL_FROM_NAME=Wassla",
                    f"ALERT_EMAIL_TO={recipient}",
                )
            )
        )

    def report(self, problems=("app_unhealthy", "disk_over_80_percent"), at=None):
        (self.monitor_state / "monitor-last-report.json").write_text(
            json.dumps(
                {"at": time.time() if at is None else at, "problems": list(problems)}
            )
        )

    def run_alert(self):
        endpoint = f"http://127.0.0.1:{self.server.server_address[1]}/v2/message/send"
        output, error = io.StringIO(), io.StringIO()
        with patch.dict(os.environ, self.environment), patch.object(
            alert, "SENDER_NET_ENDPOINT", endpoint
        ), patch("sys.stdout", output), patch("sys.stderr", error):
            code = alert.main([UNIT])
        return code, output.getvalue(), error.getvalue()

    def test_a_failed_unit_emails_the_owner(self):
        self.report()
        code, _, _ = self.run_alert()
        self.assertEqual(code, 0)
        self.assertEqual(len(SenderNet.posts), 1)
        post = SenderNet.posts[0]
        self.assertEqual(post["authorization"], f"Bearer {TOKEN}")
        self.assertEqual(post["body"]["to"]["email"], "owner@example.com")
        self.assertEqual(
            post["body"]["subject"], "Wassla server alert: wacla-monitor.service"
        )
        self.assertIn("app_unhealthy", post["body"]["text"])
        self.assertIn("disk_over_80_percent", post["body"]["text"])
        self.assertIn("wassla.eu", post["body"]["text"])
        self.assertIn("vps health", post["body"]["text"])
        state = json.loads((self.state / f"{UNIT}.json").read_text())
        self.assertIn("app_unhealthy", state["key"])

    def test_the_same_problems_are_not_emailed_twice_within_six_hours(self):
        self.report()
        self.assertEqual(self.run_alert()[0], 0)
        code, output, _ = self.run_alert()
        self.assertEqual(code, 0)
        self.assertEqual(len(SenderNet.posts), 1)
        self.assertIn("alert unchanged", output)

    def test_a_changed_problem_list_is_emailed_again(self):
        self.report()
        self.assertEqual(self.run_alert()[0], 0)
        self.report(problems=["app_unhealthy"])
        self.assertEqual(self.run_alert()[0], 0)
        self.assertEqual(len(SenderNet.posts), 2)

    def test_no_owner_address_sends_nothing(self):
        self.configure(recipient="")
        self.report()
        code, output, _ = self.run_alert()
        self.assertEqual(code, 0)
        self.assertEqual(SenderNet.posts, [])
        self.assertIn("alert email off", output)

    def test_a_refused_send_exits_one_and_records_no_state(self):
        self.report()
        SenderNet.status = 500
        code, _, error = self.run_alert()
        self.assertEqual(code, 1)
        self.assertIn("500", error)
        self.assertNotIn(TOKEN, error)
        self.assertFalse((self.state / f"{UNIT}.json").exists())

    def test_a_stale_report_sends_no_details(self):
        self.report(at=time.time() - 700)
        self.assertEqual(self.run_alert()[0], 0)
        self.assertIn("no details recorded", SenderNet.posts[0]["body"]["text"])


if __name__ == "__main__":
    unittest.main()
