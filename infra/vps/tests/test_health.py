"""The container health probe also fails when the finance worker stops."""
import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))

import launcher  # noqa: E402

spec = importlib.util.spec_from_file_location("runtime", HERE / "runtime.py")
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)


class _Response:
    status = 200

    def __enter__(self):
        return self

    def __exit__(self, *exc_info):
        return False


class _Opener:
    def open(self, request, timeout=2):
        return _Response()


class HealthTests(unittest.TestCase):
    def health(self, heartbeat: Path, **options) -> None:
        with patch.object(
            runtime.urllib.request, "build_opener", return_value=_Opener()
        ), patch.object(launcher, "FINANCE_HEARTBEAT_FILE", str(heartbeat)):
            runtime.health(**options)

    def test_a_fresh_heartbeat_passes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "finance-worker.heartbeat"
            path.touch()
            self.health(path)

    def test_a_stale_heartbeat_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "finance-worker.heartbeat"
            path.touch()
            os.utime(path, (time.time() - 3_600, time.time() - 3_600))
            with self.assertRaisesRegex(RuntimeError, "heartbeat stale"):
                self.health(path)

    def test_a_missing_heartbeat_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(RuntimeError, "heartbeat stale"):
                self.health(Path(directory) / "missing.heartbeat")

    def test_the_stand_in_has_no_finance_worker_to_check(self):
        self.health(Path("/nonexistent/heartbeat"), jobs=False)


if __name__ == "__main__":
    unittest.main()
