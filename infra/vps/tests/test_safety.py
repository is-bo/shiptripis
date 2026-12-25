"""Failure-path tests for operator state, secret boundaries and V1 refusal."""
import importlib.machinery
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parents[1]
cli = importlib.machinery.SourceFileLoader("vps_cli", str(HERE / "vps")).load_module()
runtime = importlib.machinery.SourceFileLoader("vps_runtime", str(HERE / "runtime.py")).load_module()


class V1BoundaryTests(unittest.TestCase):
    def setUp(self):
        self.environment = {
            "SHIPTRIP_ENVIRONMENT": "production", "DJANGO_DEBUG": "false",
            "PAYMENTS_ENVIRONMENT": "test",
            "PAYMENTS_ALLOW_MOCK_PROVIDER": "false", "EMAIL_ENABLED": "false",
            "PAYOUT_DZD_EXECUTION_ENABLED": "false", "STRIPE_CONNECT_PAYOUTS_ENABLED": "false",
            "STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED": "false", "STRIPE_CONNECT_EXPECTED_MODE": "test",
        }

    def test_every_financial_email_and_security_switch_fails_closed(self):
        for name in self.environment:
            with self.subTest(name=name), patch.dict(os.environ, {**self.environment, name: "unsafe"}, clear=True):
                with self.assertRaises(RuntimeError):
                    runtime.v1_guards()

    def test_no_alternate_database_or_redis(self):
        for name in ("DATABASE_URL", "ROUTE_PROVIDER_CACHE_URL"):
            with self.subTest(name=name), patch.dict(os.environ, {**self.environment, name: "different"}, clear=True):
                with self.assertRaises(RuntimeError):
                    runtime.v1_guards()

    def test_valid_inactive_configuration(self):
        with patch.dict(os.environ, self.environment, clear=True):
            runtime.v1_guards()

    def test_stripe_publishable_key_must_be_test_and_lives_outside_secrets(self):
        self.assertNotIn("STRIPE_PUBLISHABLE_KEY", runtime.SECRET_KEYS)
        with patch.dict(
            os.environ, {**self.environment, "STRIPE_PUBLISHABLE_KEY": "pk_test_123"}, clear=True
        ):
            runtime.v1_guards()
        for bad in ("pk_live_123", "sk_test_123", "garbage"):
            with (
                self.subTest(bad=bad),
                patch.dict(
                    os.environ, {**self.environment, "STRIPE_PUBLISHABLE_KEY": bad}, clear=True
                ),
                self.assertRaises(RuntimeError),
            ):
                runtime.v1_guards()

    def test_kyc_uses_the_same_private_bucket_as_django(self):
        with patch.dict(os.environ, {"S3_BUCKET_KYC": "private-reviewed-kyc"}, clear=True), \
             patch.object(sys, "argv", ["runtime", "maintenance", "check"]), \
             patch.object(runtime, "load_secrets"), patch.object(runtime, "v1_guards"), \
             patch.object(runtime, "maintenance"):
            runtime.main()
            self.assertEqual(os.environ["KYC_S3_BUCKET"], "private-reviewed-kyc")

    def test_pending_migrations_prevent_starting_any_process(self):
        with patch.dict(os.environ, {"S3_BUCKET_KYC": "private-kyc"}, clear=True), \
             patch.object(sys, "argv", ["runtime", "serve"]), \
             patch.object(runtime, "load_secrets"), patch.object(runtime, "v1_guards"), \
             patch.object(runtime.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "migrate")) as check:
            with self.assertRaises(subprocess.CalledProcessError):
                runtime.main()
            self.assertEqual(check.call_args.args[0][1:], ["manage.py", "migrate", "--check"])

    def test_unknown_secret_cannot_override_process_environment(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "app_secrets").write_text(json.dumps({"PATH": "/attacker"}))
            with self.assertRaises(RuntimeError):
                runtime.load_secrets(root)

    def test_duplicate_secret_source_is_refused(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "app_secrets").write_text(json.dumps({"JWT_HS256_SECRET": "file-secret"}))
            with patch.dict(os.environ, {"JWT_HS256_SECRET": "env-secret"}), self.assertRaises(RuntimeError):
                runtime.load_secrets(root)

    def test_image_reference_must_be_immutable(self):
        for image in ("app:latest", "app:release", "app:abcdef", "app", "app:abc; rm -rf /"):
            self.assertFalse(cli.immutable(image))
        self.assertTrue(cli.immutable("registry.example/wacla:" + "a" * 40))
        self.assertTrue(cli.immutable("registry.example/wacla@sha256:" + "a" * 64))

    def test_env_parser_never_executes_shell_or_substitutions(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "stack.env"
            for payload in ("KEY=$(id)", "KEY=`id`", "KEY=one\nKEY=two", "export KEY=value"):
                path.write_text(payload)
                with self.assertRaises(ValueError):
                    cli.read_env(path)

    def test_backup_credentials_cannot_be_read_by_a_container_group(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "backup.env"
            path.write_text("placeholder-only")
            path.chmod(0o640)
            with self.assertRaises(ValueError):
                cli.private_file(path)
            path.chmod(0o600)
            cli.private_file(path)


class ReleaseRecoveryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.state = Path(self.temp.name)
        self.old = {"APP_IMAGE": "wacla:" + "a" * 40, "RELEASE_ID": "a" * 40}
        self.new = {"APP_IMAGE": "wacla:" + "b" * 40, "RELEASE_ID": "b" * 40}
        self.config = {**self.new, "BACKUP_IMAGE": "backup:" + "b" * 40}
        (self.state / "release.json").write_text(json.dumps({"current": self.old,
            "previous": {"APP_IMAGE": "wacla:" + "c" * 40, "RELEASE_ID": "c" * 40}}))
        self.calls = []

    def execute(self, arguments, fail_ready=False, health_failures=0, fails=lambda args: False,
                running_hash="same", running="container-id\n", requests_in_progress=0, free_memory=2 * cli.STAND_IN_MEMORY_BYTES):
        failures = [health_failures]
        waiting = [requests_in_progress]

        def record(args, **kwargs):
            self.calls.append((list(args), dict(kwargs.get("env", {}))))
            if (fail_ready and "up" in args and "app" in args) or fails(args):
                raise subprocess.CalledProcessError(1, args)
            if "exec" in args and "health" in args and failures[0]:
                failures[0] -= 1
                raise subprocess.CalledProcessError(1, args)
            return subprocess.CompletedProcess(args, 0)

        def output(args, **kwargs):
            if "--hash" in args:
                return "postgres same\nredis same\ncaddy same\n"
            if "ps" in args:
                return running
            if "inspect" in args:
                return running_hash + "\n"
            if "wget" in args:
                waiting[0] -= 1
                return json.dumps([{"address": "app:8080", "num_requests": max(0, waiting[0] + 1)},
                                   {"address": "app-next:8080", "num_requests": 0}])
            return b"" if "status" in args else "b" * 40

        meminfo = self.state / "meminfo"
        meminfo.write_text(f"MemTotal: 8000000 kB\nMemAvailable: {free_memory // 1024} kB\n")
        with patch.object(cli, "STATE", self.state), patch.object(cli, "validate"), \
             patch.object(cli, "read_env", return_value=self.config), patch.object(cli, "run", side_effect=record), \
             patch.object(cli, "reviewed_source", return_value=self.state / "reviewed-source"), \
             patch.object(cli.subprocess, "check_output", side_effect=output), \
             patch.object(cli, "MEMINFO", meminfo), \
             patch.object(cli.subprocess, "run", return_value=subprocess.CompletedProcess([], 1)), \
             patch.object(sys, "argv", ["vps", *arguments]):
            cli.main()

    def test_build_never_overwrites_current_release_tag(self):
        self.execute(["build"])
        builds = [(args, env) for args, env in self.calls if "build" in args]
        self.assertEqual(builds[0][1]["APP_IMAGE"], self.new["APP_IMAGE"])

    def test_email_audit_uses_locked_maintenance_without_starting_application(self):
        self.execute(["email-audit", "--limit", "25"])
        commands = [args for args, env in self.calls]
        self.assertTrue(any(args[-3:] == ["audit_email_backlog", "--limit", "25"] for args in commands))
        self.assertFalse(any("up" in args or "deploy" in args for args in commands))

    def test_incomplete_deploy_keeps_recovery_source(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.execute(["deploy", self.new["APP_IMAGE"], self.new["RELEASE_ID"]], fail_ready=True)
        self.assertEqual(json.loads((self.state / "deployment-pending.json").read_text())["source"], self.old)
        self.assertEqual(json.loads((self.state / "release.json").read_text())["current"], self.old)

    def test_rollback_recovers_source_of_incomplete_deploy(self):
        (self.state / "deployment-pending.json").write_text(json.dumps({"source": self.old, "target": self.new}))
        self.execute(["rollback", "--schema-compatibility-reviewed"])
        app_starts = [env for args, env in self.calls if "up" in args and "app" in args]
        self.assertEqual(app_starts[-1]["APP_IMAGE"], self.old["APP_IMAGE"])
        self.assertFalse((self.state / "deployment-pending.json").exists())

    def steps(self):
        """What happened to the containers, in order."""
        steps = []
        for args, _env in self.calls:
            text = " ".join(args)
            for name, mark in (("edge configuration", "caddy reload"),
                               ("maintenance on", "touch -f /data/maintenance"), ("maintenance off", "rm -f /data/maintenance"),
                               ("to stand-in", "touch -f /data/stand-in"), ("to app", "rm -f /data/stand-in"),
                               ("backup", "-T backup backup"),
                               ("migrate", "maintenance migrate"), ("import", "import_geography"), ("stop", " stop app app-next"),
                               ("start stand-in", "180 app-next"), ("start app", "180 app"), ("remove stand-in", "--force app-next")):
                if mark in text and not (name == "start app" and "180 app-next" in text):
                    steps.append(name)
        return steps

    DEPLOY = ("deploy", "wacla:" + "b" * 40, "b" * 40)

    def current(self):
        return json.loads((self.state / "release.json").read_text())["current"]

    def test_deploy_moves_traffic_to_a_stand_in_and_never_stops_serving(self):
        self.execute(self.DEPLOY)
        self.assertEqual(self.steps(), [
            "edge configuration", "backup", "migrate", "start stand-in", "to stand-in", "start app", "to app", "remove stand-in", "import"])
        self.assertTrue(all(env["RELEASE_ID"] == self.new["RELEASE_ID"] for args, env in self.calls if "up" in args))
        self.assertEqual(self.current(), self.new)
        self.assertFalse((self.state / "deployment-pending.json").exists())

    def test_the_running_app_is_replaced_only_when_its_requests_are_done(self):
        clock = SimpleNamespace(monotonic=lambda: 0, time=lambda: 0, sleep=lambda seconds: self.calls.append((["sleep"], {})))
        with patch.object(cli, "time", clock):
            self.execute(self.DEPLOY, requests_in_progress=2)
        names = [args for args, _env in self.calls]
        replaced = next(index for index, args in enumerate(names) if args[-1] == "app" and "up" in args)
        self.assertEqual([args for args in names[replaced - 2:replaced]], [["sleep"], ["sleep"]])

    def test_deploy_refuses_what_needs_the_application_stopped_before_changing_anything(self):
        for reason, options in (
            ("container itself changes", {"running_hash": "other"}),
            ("not enough free memory", {"free_memory": cli.STAND_IN_MEMORY_BYTES - 4096}),
            ("refuses this Caddyfile", {"fails": lambda args: "reload" in args}),
            ("migrations need", {"fails": lambda args: "check_rolling_migrations" in args}),
        ):
            with self.subTest(reason=reason):
                self.calls.clear()
                with self.assertRaisesRegex(ValueError, f"{reason}.*--maintenance"):
                    self.execute(self.DEPLOY, **options)
                self.assertEqual(self.steps(), ["edge configuration"] if "Caddyfile" in reason else [])
                self.assertFalse((self.state / "deployment-pending.json").exists())

    def test_deploy_refuses_a_service_that_is_not_running(self):
        with self.assertRaisesRegex(ValueError, "not running: run `vps start`"):
            self.execute(self.DEPLOY, running="")
        self.assertEqual(self.steps(), [])

    def test_a_failure_before_the_switch_leaves_the_running_release_serving(self):
        for step, fails in (
            ("still serves", lambda args: "migrate" in args),
            ("still serves", lambda args: "up" in args and args[-1] == "app-next"),
        ):
            with self.subTest(step=step):
                self.calls.clear()
                with self.assertRaisesRegex(ValueError, step):
                    self.execute(self.DEPLOY, fails=fails)
                self.assertNotIn("to stand-in", self.steps())
                self.assertNotIn("start app", self.steps())
                self.assertFalse((self.state / "deployment-pending.json").exists())
                self.assertEqual(self.current(), self.old)

    def test_a_failed_place_import_keeps_the_new_release(self):
        with self.assertRaisesRegex(ValueError, "vps catalogue"):
            self.execute(self.DEPLOY, fails=lambda args: "import_geography" in args)
        self.assertEqual(self.current(), self.new)
        self.assertFalse((self.state / "deployment-pending.json").exists())

    def test_maintenance_deploy_says_so_before_it_stops_the_application(self):
        self.execute([*self.DEPLOY, "--maintenance"])
        self.assertEqual(self.steps(), [
            "maintenance on", "edge configuration", "stop", "backup", "migrate", "start app",
            "to app", "maintenance off", "remove stand-in", "import"])

    def test_the_checks_run_before_a_maintenance_deploy_stops_anything(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.execute([*self.DEPLOY, "--maintenance"], fails=lambda args: "--fail-level" in args)
        self.assertEqual(self.steps(), [])
        self.assertFalse((self.state / "deployment-pending.json").exists())

    def test_an_unfinished_deploy_accepts_a_fix_and_still_knows_what_ran_before(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.execute([*self.DEPLOY, "--maintenance"], fail_ready=True)
        with self.assertRaisesRegex(ValueError, "unfinished"):
            self.execute(self.DEPLOY)
        fix = ("deploy", "wacla:" + "d" * 40, "d" * 40, "--maintenance")
        with self.assertRaises(subprocess.CalledProcessError):
            self.execute(fix, fail_ready=True)
        self.assertEqual(json.loads((self.state / "deployment-pending.json").read_text())["source"], self.old)
        self.execute(fix)
        self.assertEqual(self.current()["RELEASE_ID"], "d" * 40)
        self.assertEqual(json.loads((self.state / "release.json").read_text())["previous"], self.old)
        self.assertFalse((self.state / "deployment-pending.json").exists())

    def test_rollback_moves_traffic_without_a_new_backup(self):
        self.execute(["rollback", "--schema-compatibility-reviewed"])
        self.assertEqual(self.steps(), [
            "edge configuration", "migrate", "start stand-in", "to stand-in", "start app", "to app", "remove stand-in"])
        self.assertEqual(self.current()["RELEASE_ID"], "c" * 40)

    def test_an_unfinished_rollback_is_finished_by_the_next_one(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.execute(["rollback", "--schema-compatibility-reviewed"], fail_ready=True)
        self.calls.clear()
        self.execute(["rollback", "--schema-compatibility-reviewed"])
        self.assertEqual(self.steps()[:3], ["maintenance on", "edge configuration", "stop"])
        self.assertEqual(self.current()["RELEASE_ID"], "c" * 40)

    def test_rollback_requires_reviewed_schema_compatibility(self):
        with self.assertRaises(ValueError):
            self.execute(["rollback"])
        self.assertEqual(self.calls, [])

    def test_start_refuses_incomplete_release(self):
        (self.state / "deployment-pending.json").write_text("{}")
        with self.assertRaises(ValueError):
            self.execute(["start"])

    def health_runs(self):
        return [args for args, env in self.calls if "exec" in args and args[-1] == "health"]

    def run_with_clock(self, health_failures, arguments=("start",), **options):
        # Fake clock: sleeping advances it, so the 30 second deadline costs no real time.
        now = [1000.0]
        sleeps = []
        clock = SimpleNamespace(monotonic=lambda: now[0], time=lambda: now[0],
                                sleep=lambda seconds: (sleeps.append(seconds), now.__setitem__(0, now[0] + seconds)))
        with patch.object(cli, "time", clock):
            try:
                self.execute(list(arguments), health_failures=health_failures, **options)
            finally:
                self.sleeps = sleeps

    def test_a_container_that_only_seems_to_start_never_gets_the_traffic(self):
        with self.assertRaisesRegex(ValueError, "still serves"):
            self.run_with_clock(10 ** 6, self.DEPLOY)
        self.assertNotIn("to stand-in", self.steps())
        self.assertFalse((self.state / "deployment-pending.json").exists())
        self.calls.clear()
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_with_clock(0, self.DEPLOY, fails=lambda args: args[-1] == "health")
        self.assertEqual(self.steps()[-2:], ["to stand-in", "start app"])
        self.assertTrue((self.state / "deployment-pending.json").exists())

    def test_ready_passes_health_on_the_first_try_without_waiting(self):
        self.run_with_clock(health_failures=0)
        self.assertEqual(len(self.health_runs()), 1)
        self.assertEqual(self.sleeps, [])

    def test_ready_retries_health_until_a_cold_worker_answers(self):
        self.run_with_clock(health_failures=2)
        self.assertEqual(len(self.health_runs()), 3)
        self.assertEqual(len(self.sleeps), 2)

    def test_ready_fails_as_before_when_health_never_passes(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_with_clock(health_failures=10 ** 6)
        self.assertGreater(len(self.health_runs()), 1)
        self.assertGreaterEqual(sum(self.sleeps), 30)
        self.assertLess(sum(self.sleeps), 35)

    def test_deploy_whose_health_never_passes_keeps_the_pending_marker(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_with_clock(10 ** 6, [*self.DEPLOY, "--maintenance"])
        self.assertTrue((self.state / "deployment-pending.json").exists())
        self.assertEqual(json.loads((self.state / "release.json").read_text())["current"], self.old)

    def test_monitor_does_not_wait_for_backup_lock(self):
        with patch.object(cli.fcntl, "flock") as lock:
            self.execute(["monitor"])
        lock.assert_not_called()

    def test_mixed_root_and_deploy_state_is_refused_before_lock_creation(self):
        with patch.object(cli, "STATE", self.state), \
             patch.object(cli.os, "geteuid", return_value=self.state.stat().st_uid + 1):
            with self.assertRaisesRegex(ValueError, "deployment user"):
                cli.prepare_state()
        self.assertFalse((self.state / "operator.lock").exists())

    def test_shared_state_is_refused_before_release_markers_are_used(self):
        self.state.chmod(0o777)
        with patch.object(cli, "STATE", self.state):
            with self.assertRaisesRegex(ValueError, "private mode 0700"):
                cli.prepare_state()
        self.assertFalse((self.state / "operator.lock").exists())

    def test_stop_works_with_missing_configuration(self):
        with patch.object(cli, "STATE", self.state), patch.object(cli, "read_env", side_effect=FileNotFoundError), \
             patch.object(cli.subprocess, "check_output", return_value=""), patch.object(sys, "argv", ["vps", "stop"]):
            cli.main()


class CheckoutPermissionTests(unittest.TestCase):
    def test_restrictive_checkout_is_prepared_without_relaxing_secrets(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for name in cli.PUBLIC_RUNTIME_FILES:
                path = root / name
                path.write_text("non-secret runtime fixture")
                path.chmod(0o600)
            secret = root / "app.json"
            secret.write_text("private fixture")
            secret.chmod(0o600)
            with patch.object(cli, "HERE", root), patch.object(sys, "argv", ["vps", "prepare-config"]):
                cli.main()
            for name in cli.PUBLIC_RUNTIME_FILES:
                self.assertEqual((root / name).stat().st_mode & 0o777, 0o644)
            self.assertEqual(secret.stat().st_mode & 0o777, 0o600)


class ArtifactBoundaryTests(unittest.TestCase):
    def test_reviewed_archive_excludes_ignored_secrets_and_uncommitted_bytes(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repo = root / "repo"
            repo.mkdir()
            subprocess.run(["git", "init", "--quiet", str(repo)], check=True)
            (repo / "tracked.txt").write_text("reviewed bytes")
            (repo / ".gitignore").write_text("*.env\n")
            subprocess.run(["git", "add", "."], cwd=repo, check=True)
            subprocess.run(["git", "-c", "user.name=VPS test", "-c", "user.email=vps-test@example.invalid",
                            "commit", "--quiet", "-m", "fixture"], cwd=repo, check=True)
            sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=repo, text=True).strip()
            (repo / "private.env").write_text("SECRET=fixture-only")
            (repo / "tracked.txt").write_text("uncommitted owner bytes")
            build = root / "build"
            build.mkdir()
            context = cli.reviewed_source(repo, sha, build)
            self.assertFalse((context / "private.env").exists())
            self.assertEqual((context / "tracked.txt").read_text(), "reviewed bytes")
            self.assertEqual((repo / "tracked.txt").read_text(), "uncommitted owner bytes")


if __name__ == "__main__":
    unittest.main()
