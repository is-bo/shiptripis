import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("monitor", Path(__file__).resolve().parents[1] / "monitor.py")
monitor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(monitor)


class MonitorTests(unittest.TestCase):
    def check(self, broken, email_failed=0, certificate_days=60, certificate_error=None,
              services=("app", "postgres", "redis", "caddy"), deploy_age=None):
        with tempfile.TemporaryDirectory() as directory:
            marker = Path(directory) / "backup-last-success"
            marker.write_text("0" if broken else str(time.time()))
            if deploy_age is not None:
                pending = Path(directory) / "deployment-pending.json"
                pending.touch()
                os.utime(pending, (time.time() - deploy_age,) * 2)
            def certificate(host):
                if certificate_error is not None:
                    raise certificate_error
                return certificate_days
            def capture(*args):
                if "stats" in args:
                    return json.dumps({"Name": "wacla-app-1", "CPUPerc": "25%", "MemPerc": "99%" if broken else "12%"})
                if "ps" in args:
                    return "\n".join(json.dumps({"Service": name, "State": "running", "Health": "healthy"})
                                     for name in services)
                if "exec" in args:
                    return f"aof_enabled:{0 if broken else 1}\naof_last_write_status:ok\nrdb_last_bgsave_status:ok\n"
                self.assertEqual(args[-2:], ("app", "app-next"))
                return json.dumps({"event": "ops_snapshot", "ops": {"jobs_oldest_overdue_seconds": None,
                    "outbound_oldest_overdue_seconds": None, "jobs_failed_unresolved": int(broken),
                    "outbound_failed": email_failed,
                    "connections": 95 if broken else 10, "max_connections": 100}})
            output = io.StringIO()
            with patch.dict(os.environ, {"WACLA_STATE": directory, "STACK_ENV_FILE": "/unused",
                                         "SITE_ADDRESS": "wassla.eu"}), \
                 patch.object(monitor, "capture", side_effect=capture), \
                 patch.object(monitor, "certificate_days_left", side_effect=certificate), \
                 patch.object(monitor.shutil, "disk_usage", return_value=SimpleNamespace(total=100, used=40)), \
                 patch.object(monitor.os, "getloadavg", return_value=(0.1, 0.1, 0.1)), \
                 patch("sys.stdout", output):
                result = monitor.main()
            last = json.loads((Path(directory) / "monitor-last-report.json").read_text())
            return result, json.loads(output.getvalue()), last

    def test_empty_backlogs_with_null_ages_are_healthy(self):
        result, report, last = self.check(False)
        self.assertEqual(result, 0)
        self.assertEqual(report["problems"], [])
        self.assertEqual(last["problems"], [])

    def test_failed_email_obligations_require_operator_attention(self):
        result, report, _ = self.check(False, email_failed=1)
        self.assertEqual(result, 1)
        self.assertIn("email_failed_obligations", report["problems"])

    def test_persistence_backlog_memory_connections_and_backup_failure_alert(self):
        result, report, _ = self.check(True)
        self.assertEqual(result, 1)
        self.assertTrue({"redis_persistence_unhealthy", "financial_job_backlog", "database_connection_pressure",
                         "container_memory_over_85_percent", "backup_missing_or_stale"} <= set(report["problems"]))

    def test_a_certificate_expiring_within_two_weeks_alerts(self):
        result, report, _ = self.check(False, certificate_days=5)
        self.assertEqual(result, 1)
        self.assertIn("certificate_expires_soon", report["problems"])

    def test_a_failed_certificate_check_alerts_without_crashing(self):
        result, report, _ = self.check(False, certificate_error=OSError("dns down"))
        self.assertEqual(result, 1)
        self.assertIn("certificate_check_failed", report["problems"])

    def test_a_stand_in_replaces_the_app_only_while_a_deploy_runs(self):
        stand_in = ("app-next", "postgres", "redis", "caddy")
        for deploy_age, problems in ((60, []), (None, ["app_unhealthy"]), (3600, ["app_unhealthy", "deploy_unfinished"])):
            with self.subTest(deploy_age=deploy_age):
                self.assertEqual(self.check(False, services=stand_in, deploy_age=deploy_age)[1]["problems"], problems)

    def test_the_monitor_writes_its_last_report_for_the_alert_script(self):
        result, report, last = self.check(False, email_failed=1)
        self.assertEqual(result, 1)
        self.assertLessEqual(last["at"], time.time())
        self.assertEqual(last["problems"], report["problems"])


if __name__ == "__main__":
    unittest.main()
