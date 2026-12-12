"""The finance worker survives a database restart and reports it is alive.

A database restart kills the connection the worker was holding; without
`close_old_connections` every later round would fail on the same dead socket.
The heartbeat file is what `runtime.py health` watches, so a round that raised
must never move it.
"""

from __future__ import annotations

import os
from unittest.mock import patch

import pytest

from django.db import connection

from apps.finance.jobs import JobRunReport
from apps.finance.management.commands.run_finance_worker import Command

COMMAND = "apps.finance.management.commands.run_finance_worker"


def options(heartbeat) -> dict:
    return {
        "limit": 50,
        "stale_after_seconds": 900,
        "heartbeat_file": str(heartbeat),
    }


def quiet_jobs():
    """The round's outbox and push work, without Redis; `requeue` stays real."""

    return (
        patch(f"{COMMAND}.run_due_jobs", return_value=JobRunReport(0, 0, 0, 0, [])),
        patch(f"{COMMAND}.dispatch_due_messages", return_value=0),
        patch(f"{COMMAND}.consume_fcm_results", return_value=0),
    )


@pytest.mark.skipif(
    connection.vendor != "postgresql",
    reason="A live connection killed underneath a worker is PostgreSQL behaviour.",
)
@pytest.mark.django_db(transaction=True)
def test_a_database_restart_does_not_wedge_the_worker(tmp_path):
    command = Command()
    heartbeat = tmp_path / "finance-worker.heartbeat"
    jobs = quiet_jobs()
    with jobs[0], jobs[1], jobs[2]:
        assert command.run_round(options(heartbeat)) is False
        assert heartbeat.exists()
        # Any touch after this point proves a round finished after the kill.
        os.utime(heartbeat, (1, 1))
        connection.ensure_connection()
        connection.connection.close()
        outcomes = [command.run_round(options(heartbeat)) for _ in range(2)]
    assert any(outcome is False for outcome in outcomes), outcomes
    assert heartbeat.stat().st_mtime > 1


@pytest.mark.skipif(
    connection.vendor != "postgresql",
    reason="A live connection killed underneath a worker is PostgreSQL behaviour.",
)
@pytest.mark.django_db(transaction=True)
def test_a_failed_round_never_moves_the_heartbeat(tmp_path):
    command = Command()
    heartbeat = tmp_path / "finance-worker.heartbeat"
    jobs = quiet_jobs()
    with jobs[0], jobs[1], jobs[2]:
        assert command.run_round(options(heartbeat)) is False
        before = heartbeat.stat().st_mtime_ns
        with patch(
            f"{COMMAND}.run_due_jobs", side_effect=RuntimeError("database restarting")
        ):
            assert command.run_round(options(heartbeat)) is None
    assert heartbeat.stat().st_mtime_ns == before


@pytest.mark.parametrize("claimed,dispatched,processed", [(50, 0, 0), (0, 50, 0), (0, 0, 50)])
def test_full_round_drains_then_short_round_sleeps(claimed, dispatched, processed, tmp_path):
    command = Command()
    heartbeat = tmp_path / "finance-worker.heartbeat"
    with (
        patch(f"{COMMAND}.signal.signal") as signals,
        patch(f"{COMMAND}.time.sleep") as sleep,
        patch(f"{COMMAND}.requeue_stuck_jobs"),
        patch(f"{COMMAND}.run_due_jobs", side_effect=[
            JobRunReport(claimed, claimed, 0, 0, []), JobRunReport(1, 1, 0, 0, []),
        ]) as jobs,
        patch(f"{COMMAND}.dispatch_due_messages", side_effect=[dispatched, 0]),
        patch(f"{COMMAND}.consume_fcm_results", side_effect=[processed, 0]),
    ):
        def stop(_seconds):
            signals.call_args.args[1](None, None)

        sleep.side_effect = stop
        command.handle(**options(heartbeat), interval=5, ops_snapshot_seconds=0)
    assert jobs.call_count == 2
    sleep.assert_called_once_with(1)
    assert heartbeat.exists()
