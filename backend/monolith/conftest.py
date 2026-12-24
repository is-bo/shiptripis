"""Test-session setup.

Three things live here: the CI shard options (``--shard``, ``--shard-report``;
the rules are in `config.test_shards`), the scan that fails a test in which
product code saves an existing user row whole, and a forward-compatibility
shim for the interpreter a developer happens to have, not for the one the
product ships on. CI and the container image both pin Python 3.12 (`.github/workflows/ci.yml`,
`backend/monolith/Dockerfile`); the shim does nothing there.
"""

from __future__ import annotations

import functools
import json
import os
import sys
from pathlib import Path

import pytest

from config import test_shards


def _patch_template_context_copy() -> None:
    """Django 5.1 cannot copy a template context on Python 3.14.

    `BaseContext.__copy__` is written as `duplicate = copy(super())`. Copying a
    `super` proxy returned a real instance up to Python 3.13; from 3.14 it
    returns the proxy, and the next line — `duplicate.dicts = ...` — raises
    `AttributeError`. It fires inside `InclusionAdminNode`, so on 3.14 every
    admin changelist and change form 500s and every test that renders one
    fails, with nothing wrong in this codebase.

    Django fixes this upstream. Until the pinned version moves, this restores
    the pre-3.14 behaviour so an admin test means what it says on whichever
    interpreter it is run with.
    """

    if sys.version_info < (3, 14):
        return
    from django.template.context import BaseContext

    def __copy__(self):  # noqa: N807 - matching the name being replaced
        duplicate = BaseContext.__new__(type(self))
        duplicate.__dict__.update(self.__dict__)
        duplicate.dicts = self.dicts[:]
        return duplicate

    BaseContext.__copy__ = __copy__


_patch_template_context_copy()


# -- prepared reads: the kept SQL is the SQL Django would write now ------------------


def _check_prepared_reads() -> None:
    """Compare every prepared read of the suite with a freshly built queryset."""

    from apps.core.prepared import prefetches, prepared_read

    bind = prepared_read.bind

    @functools.wraps(bind)
    def checked(self, page, values):
        bound = bind(self, page, values)
        if bound is None:
            return None
        queryset, compiler = bound
        fresh = self.fresh(page, values)
        written = fresh.query.get_compiler(queryset.db).as_sql()
        assert repr(compiler.as_sql()) == repr(written), self.build.__name__
        assert prefetches(queryset) == prefetches(fresh), self.build.__name__
        return queryset, compiler

    prepared_read.bind = checked


_check_prepared_reads()


# -- N1, N-D: an existing user row is saved only by name ----------------------------


@pytest.fixture(autouse=True)
def _a_loaded_user_is_saved_by_name():
    """Fail the test if product code saved an existing user without ``update_fields``.

    A whole-row save writes back every field as it was read, the password hash
    and `session_epoch` included, over whatever changed since. The check runs
    on every save the whole suite makes; a test's own setup may still save a
    whole row. Django's code counts as product code: its admin and forms run
    in production.
    """

    import django.db.models
    import django.dispatch
    from django.contrib.auth import base_user, get_user_model
    from django.db.models.signals import pre_save

    machinery = (
        os.path.dirname(django.db.models.__file__),
        os.path.dirname(django.dispatch.__file__),
        base_user.__file__,
    )
    found: list[str] = []

    def check(sender, instance, update_fields, **kwargs):
        if instance._state.adding or update_fields is not None:
            return
        frame = sys._getframe(1)
        while frame.f_code.co_filename.startswith(machinery):
            frame = frame.f_back
        path = frame.f_code.co_filename
        if f"{os.sep}tests{os.sep}" not in path and not Path(path).name.startswith("test_"):
            found.append(f"{path}:{frame.f_lineno}")

    user_model = get_user_model()
    pre_save.connect(check, sender=user_model, weak=False)
    try:
        yield
    finally:
        pre_save.disconnect(check, sender=user_model)
    if found:
        pytest.fail(f"an existing user was saved without update_fields at {found}")


# -- A1: members in tests have accepted the Terms ---------------------------------


@pytest.fixture(autouse=True)
def _members_have_accepted_the_terms(request):
    """A user a test creates has accepted the current Terms (`apps.accounts.terms`).

    Every test written before the Terms rule acts for such a member. A test of
    the rule itself starts from a member who has not, with
    ``@pytest.mark.terms_unaccepted``.
    """

    if request.node.get_closest_marker("terms_unaccepted"):
        yield
        return
    from django.contrib.auth import get_user_model
    from django.db.models.signals import pre_save

    from apps.accounts.terms import CURRENT_VERSION

    def accepted(sender, instance, **kwargs):
        if instance._state.adding and not instance.terms_version:
            instance.terms_version = CURRENT_VERSION

    user_model = get_user_model()
    pre_save.connect(accepted, sender=user_model, weak=False)
    try:
        yield
    finally:
        pre_save.disconnect(accepted, sender=user_model)


@pytest.fixture
def simulated_stripe():
    """Keep the payment workflow real and substitute only Stripe's network adapter."""
    from apps.finance.tests.factories import simulated_stripe_rail

    with simulated_stripe_rail():
        yield


# -- CI shards ------------------------------------------------------------------


def pytest_addoption(parser) -> None:
    group = parser.getgroup("shards", "CI test shards")
    group.addoption(
        "--shard",
        default=None,
        help="Run only shard K of N, by whole test file (K/N, 1-based).",
    )
    group.addoption(
        "--shard-report",
        default=None,
        help="Write the files this run collected and ran, with seconds per file.",
    )


def pytest_configure(config) -> None:
    config.addinivalue_line(
        "markers", "terms_unaccepted: the test's members have not accepted the Terms"
    )
    value = config.getoption("--shard")
    try:
        shard = test_shards.parse_shard(value) if value else None
    except ValueError as exc:
        raise pytest.UsageError(str(exc)) from None
    if shard is not None or config.getoption("--shard-report"):
        config.pluginmanager.register(
            _ShardPlugin(shard, config.getoption("--shard-report")), "wassla-shards"
        )


class _ShardPlugin:
    def __init__(self, shard: tuple[int, int] | None, report_path: str | None) -> None:
        self.shard = shard
        self.report_path = report_path
        self.collected: list[str] = []
        self.collected_tests = 0
        self.files: list[str] = []
        self.tests = 0
        self.durations: list[tuple[str, float]] = []

    @pytest.hookimpl(trylast=True)  # after pytest-django has ordered the items
    def pytest_collection_modifyitems(self, config, items) -> None:
        file_of = test_shards.file_of
        self.collected = sorted({file_of(item.nodeid) for item in items})
        self.collected_tests = len(items)
        if self.shard is not None:
            index, total = self.shard
            weights = json.loads(test_shards.DURATIONS_FILE.read_text(encoding="utf-8"))
            mine = set(test_shards.assign(self.collected, weights, total)[index - 1])
            dropped = [item for item in items if file_of(item.nodeid) not in mine]
            if dropped:
                config.hook.pytest_deselected(items=dropped)
            items[:] = [item for item in items if file_of(item.nodeid) in mine]
        self.files = sorted({file_of(item.nodeid) for item in items})
        self.tests = len(items)

    def pytest_report_collectionfinish(self, config, items):
        if self.shard is None:
            return None
        return (
            f"shard {self.shard[0]}/{self.shard[1]}: {len(self.files)} of "
            f"{len(self.collected)} test files, {self.tests} of "
            f"{self.collected_tests} tests"
        )

    def pytest_runtest_logreport(self, report) -> None:
        # Setup carries class and module fixtures, so a file's first test
        # reports what building that file's world costs.
        self.durations.append((report.nodeid, report.duration))

    def pytest_sessionfinish(self, session, exitstatus) -> None:
        if not self.report_path:
            return
        Path(self.report_path).write_text(
            json.dumps(
                test_shards.report(
                    shard=self.shard or (1, 1),
                    collected=self.collected,
                    collected_tests=self.collected_tests,
                    files=self.files,
                    tests=self.tests,
                    durations=self.durations,
                ),
                indent=1,
            ),
            encoding="utf-8",
        )
