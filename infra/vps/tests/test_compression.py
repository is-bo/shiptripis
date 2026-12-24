"""The gateway compresses the app's answers and nothing that carries a secret.

Runs the shipped gateway with a second site in the same Caddy standing in for
Django, as `test_proxy_logs` does without one.
"""

from __future__ import annotations

import os
import shutil
import tempfile
import unittest
from pathlib import Path

from test_proxy_logs import HERE, _Caddy, _free_port, _get

DJANGO = """
:8000 {
	header Content-Type application/json
	respond "%s"
}
""" % ("an answer long enough to be worth it " * 40)


@unittest.skipUnless(
    os.environ.get("CADDY_BIN") or shutil.which("caddy") or shutil.which("docker"),
    "needs a caddy binary or Docker",
)
class CompressionTests(unittest.TestCase):
    def test_only_the_apps_own_answers_are_compressed(self):
        port = _free_port()
        with tempfile.TemporaryDirectory() as folder:
            config = Path(folder) / "Caddyfile"
            config.write_text((HERE / "gateway.Caddyfile").read_text() + DJANGO)
            with _Caddy(config, {"PORT": str(port)}, port):
                encodings = {
                    path: _get(
                        f"http://127.0.0.1:{port}{path}", **{"Accept-Encoding": "gzip"}
                    )[1]["Content-Encoding"]
                    for path in (
                        "/api/journeys?page_size=100",
                        "/api/discovery/trips",
                        "/admin/",
                        "/admin/search/?q=a",
                        "/admin%2Fsearch/",
                        "/api/admin/overview",
                        "/api/auth/refresh",
                        "/api/%61uth/refresh",
                        "/api/auth%2Frefresh",
                        "/api//auth/refresh",
                        "/pay/guest/token",
                        "/api/payments/guest/token",
                    )
                }
        compressed = [path for path, encoding in encodings.items() if encoding]
        self.assertEqual(
            compressed, ["/api/journeys?page_size=100", "/api/discovery/trips"]
        )


if __name__ == "__main__":
    unittest.main()
