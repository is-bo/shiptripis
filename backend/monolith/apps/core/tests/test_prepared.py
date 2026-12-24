"""`prepared_read`: SQL kept between calls must answer what a fresh read answers."""

from __future__ import annotations

from datetime import UTC, datetime, timedelta

import pytest
from django.db.models import F, Q
from django.utils import timezone

from apps.accounts.models import User
from apps.core.prepared import prepared_read

pytestmark = pytest.mark.django_db


@pytest.fixture
def members():
    return [
        User.objects.create_user(
            username=f"member{number}",
            email=f"member{number}@example.com",
            password="x",
        )
        for number in range(4)
    ]


@prepared_read
def _members(*, ids, names, before, active, word):
    found = User.objects.filter(pk__in=ids).order_by("pk")
    if names:
        found = found.filter(username__in=names)
    if before is not None:
        found = found.filter(date_joined__lt=before)
    if active:
        found = found.filter(is_active=True)
    if word:
        found = found.exclude(username__contains="%s").filter(username__contains=word)
    return found


def _pks(ids, *, names=(), before=None, active=False, word=None, page=slice(None)):
    rows = _members(ids=ids, names=list(names), before=before, active=active, word=word)
    return [member.pk for member in rows[page]]


def test_every_call_binds_its_own_values(members):
    first, second, third, fourth = [member.pk for member in members]
    User.objects.filter(pk=second).update(is_active=False)
    later = timezone.now() + timedelta(days=1)

    assert _pks([first]) == [first]
    assert _pks([third, first, third]) == [first, third]
    assert _pks([first, second], names=["member1", "member2"]) == [second]
    assert _pks([first, second], names=["member0"]) == [first]
    assert _pks([first, second], active=True) == [first]
    assert _pks([first, second], before=later) == [first, second]
    assert _pks([first, second], before=later - timedelta(days=30)) == []
    assert _pks([first, fourth], word="member3") == [fourth]
    assert _pks([first, fourth], word="member0") == [first]


def test_an_empty_list_finds_nothing(members):
    assert _pks([]) == []


def test_pages_and_count(members):
    ids = [member.pk for member in members]
    rows = _members(ids=ids, names=[], before=None, active=False, word=None)

    assert [member.pk for member in rows[1:3]] == ids[1:3]
    assert [member.pk for member in rows[:1]] == ids[:1]
    assert [member.pk for member in rows] == ids
    assert rows.count() == 4


def test_a_reading_is_never_kept(members):
    ids = [member.pk for member in members]
    rows = _members(ids=ids, names=[], before=None, active=True, word=None)
    assert len(rows[:]) == 4

    User.objects.filter(pk=ids[0]).update(is_active=False)

    assert [member.pk for member in rows] == ids[1:]


def test_the_sql_is_written_once_per_shape(members, monkeypatch):
    written = []

    @prepared_read
    def _named(*, pk, active):
        written.append(active)
        found = User.objects.filter(pk=pk)
        return found.filter(is_active=True) if active else found

    # The suite's own check builds the read again at each call.
    monkeypatch.setattr(prepared_read, "bind", prepared_read.bind.__wrapped__)
    for member in members:
        assert _named(pk=member.pk, active=True)[:] == [member]
        assert _named(pk=member.pk, active=False)[:] == [member]

    assert written == [True, True, False, False]


def test_a_number_no_column_can_hold_asks_the_database_nothing(django_assert_num_queries):
    @prepared_read
    def _member(*, pk):
        return User.objects.filter(pk=pk)

    with django_assert_num_queries(1):
        assert _member(pk=2**63 - 1)[:] == []
    with django_assert_num_queries(0):
        assert _member(pk=2**63)[:] == []


@pytest.mark.parametrize(
    "condition",
    [
        lambda bound: Q(session_epoch=bound),
        lambda bound: Q(session_epoch__lt=bound),
        lambda bound: ~Q(session_epoch=bound),
        lambda bound: Q(session_epoch=bound) | Q(username="member3"),
    ],
)
def test_a_condition_on_a_small_number_column_is_kept(members, condition):
    @prepared_read
    def _found(*, bound):
        return User.objects.filter(condition(bound)).order_by("pk")

    for epoch, member in enumerate(members):
        User.objects.filter(pk=member.pk).update(session_epoch=epoch)

    for bound in (0, 2, 9):
        expected = list(User.objects.filter(condition(bound)).order_by("pk"))
        assert _found(bound=bound)[:] == expected


def test_a_sum_of_one_argument_is_not_taken_for_another():
    @prepared_read
    def _between(*, start, end):
        return User.objects.filter(
            date_joined__gte=start, date_joined__lt=end - timedelta(days=1)
        )

    now = timezone.now()
    with pytest.raises(ValueError, match="worked out from an argument"):
        _between(start=now, end=now)[:]


def test_a_text_equal_to_a_marker_keeps_its_place(members):
    named = User.objects.create_user(
        username="marker-10000", email="marker@example.com", password="x"
    )

    @prepared_read
    def _found(*, emails, username):
        return User.objects.filter(email__in=emails, username=username)

    assert _found(emails=["marker@example.com"], username="marker-10000")[:] == [named]
    two = _found(emails=["marker@example.com", "x@example.com"], username="marker-10000")
    assert two[:] == [named]


@pytest.mark.parametrize(
    "value", [1.5, (1, 2), {"a": 1}, [1.5], object(), datetime(2026, 1, 1)]
)
def test_a_value_it_cannot_bind_is_refused(value):
    @prepared_read
    def _any(*, value):
        return User.objects.filter(pk=value)

    with pytest.raises(TypeError, match="value"):
        _any(value=value)[:]


def test_a_value_worked_out_from_an_argument_is_refused():
    @prepared_read
    def _since(*, at):
        return User.objects.filter(date_joined__gt=at - timedelta(days=1))

    with pytest.raises(ValueError, match="worked out from an argument"):
        _since(at=timezone.now())[:]


def test_a_clock_read_inside_is_refused():
    @prepared_read
    def _joined():
        return User.objects.filter(date_joined__lt=timezone.now())

    with pytest.raises(ValueError, match="worked out from an argument"):
        _joined()[:]


def test_an_argument_that_changes_the_sql_is_refused():
    @prepared_read
    def _odd(*, pk):
        found = User.objects.filter(pk=pk)
        return found.filter(is_active=True) if pk < 15_000 else found

    with pytest.raises(ValueError, match="changes the SQL itself"):
        _odd(pk=1)[:]


def test_arguments_of_the_same_kind_keep_their_places(members):
    @prepared_read
    def _between(*, start, end, first, second):
        return User.objects.filter(
            Q(pk=second) | Q(pk=first), date_joined__gte=start, date_joined__lt=end
        ).order_by(F("pk").desc())

    old, new = datetime(2020, 1, 1, tzinfo=UTC), timezone.now() + timedelta(days=1)
    first, second = members[0], members[1]

    assert _between(start=old, end=new, first=first.pk, second=second.pk)[:] == [
        second,
        first,
    ]
    assert _between(start=new, end=old, first=first.pk, second=second.pk)[:] == []
    assert _between(start=old, end=new, first=members[3].pk, second=0)[:] == [
        members[3]
    ]
