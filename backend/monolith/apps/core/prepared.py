"""Reads whose SQL is written once per process.

Django writes a queryset's SQL again on every request. For the reads behind the
app's main screens that costs the server more than the read itself. A function
under `prepared_read` builds its queryset once for each shape of its arguments;
later calls put their own values into the same SQL.

Bound at each call: a whole number, a time, and a non-empty list of whole numbers
or of texts. A yes/no, a single text, `None`, an empty list and the slice are part
of the shape, since the SQL is written differently for them; at most 64 shapes are
kept, so a text with many values goes in a list. Where Django finds that no row
can match and asks the database nothing, it is left to do so.

The function must take everything it depends on as an argument: a switch or a
clock read inside it would stay as it was the first time. `_prepare` refuses what
it can see of that, and the test suite compares the SQL of every call with a
freshly built one (`conftest.py`).

A call answers a `Rows`: read it with `list(rows)` or `rows[:20]`. It is not a
queryset, because another filter could not reach the SQL.
"""

from __future__ import annotations

import copy
import re
from datetime import UTC, datetime, timedelta
from functools import lru_cache, update_wrapper

from django.core.exceptions import EmptyResultSet
from django.db import connections
from django.db.models import Prefetch

_PLACEHOLDER = re.compile(r"%[%s]")


def _kind(name: str, value) -> str | None:
    """How the value is bound; `None` when it is part of the shape."""

    if isinstance(value, datetime) and value.tzinfo:
        return "time"
    if type(value) is int:
        return "number"
    if isinstance(value, list) and value and type(value[0]) in (int, str):
        return "numbers" if type(value[0]) is int else "texts"
    if value is None or value == [] or isinstance(value, (bool, str)):
        return None
    raise TypeError(f"{name}: a {type(value).__name__} cannot be put into prepared SQL")


def _marker(kind: str, number: int, again: bool):
    """Stands for argument `number`, to find where it lands in the SQL.

    Small enough for every number column: Django leaves out a condition its
    column cannot meet. The two builds space them differently, so no sum of one
    argument passes for another.
    """

    whole = 20_000 + 307 * number if again else 10_000 + 211 * number
    if kind == "time":
        return datetime(1900, 1, 1, tzinfo=UTC) + timedelta(seconds=whole, microseconds=1)
    if kind == "texts":
        return [f"marker-{whole}"]
    return [whole] if kind == "numbers" else whole


class Rows:
    """A prepared read with its values. Every reading runs the SQL again."""

    def __init__(self, read: prepared_read, values: dict):
        self._read = read
        self._values = values

    def __getitem__(self, page: slice) -> list:
        bound = self._read.bind(page, self._values)
        if bound is None:
            return list(self._read.fresh(page, self._values))
        queryset, compiler = bound
        reader = queryset._chain()
        reader.query.get_compiler = lambda *args, **kwargs: compiler
        return list(reader)

    def __iter__(self):
        return iter(self[:])

    def count(self) -> int:
        return self._read.build(**self._values).count()


class prepared_read:  # noqa: N801 - used as a decorator
    def __init__(self, build):
        self.build = build
        self._shape = lru_cache(maxsize=64)(self._prepare)
        update_wrapper(self, build)

    def __call__(self, **values) -> Rows:
        return Rows(self, values)

    def fresh(self, page: slice, values: dict):
        """The queryset as Django would build it for this call."""

        return self.build(**values)[page]

    def bind(self, page: slice, values: dict):
        """The queryset kept for this shape, and a compiler with this call's SQL.

        `None` when Django must write this call itself: no SQL to keep, or a
        number no column can hold, which Postgres would look for row by row.
        """

        if any(type(value) is int and value.bit_length() > 63 for value in values.values()):
            return None
        kinds = {name: _kind(name, value) for name, value in values.items()}
        kept = self._shape(
            page,
            tuple(
                (name, kind, None if kind else () if values[name] == [] else values[name])
                for name, kind in kinds.items()
            ),
        )
        if kept is None:
            return None
        queryset, prepared, pieces, slots = kept
        sql, params = [pieces[0]], []
        for piece, (name, cast, constant) in zip(pieces[1:], slots, strict=True):
            if name is None:
                found = (constant,)
            elif isinstance(values[name], list):
                found = tuple(map(cast, dict.fromkeys(values[name])))
            else:
                found = (cast(values[name]),)
            params.extend(found)
            sql += (", ".join(["%s"] * len(found)), piece)
        written = "".join(sql), tuple(params)
        compiler = copy.copy(prepared)
        compiler.connection = connections[prepared.using]
        compiler.as_sql = lambda *args, **kwargs: written
        return queryset, compiler

    def _prepare(self, page, shape):
        """Build twice with two sets of markers: only the markers may differ."""

        versions = []
        for again in (False, True):
            marked = {
                name: _marker(kind, position, again)
                for position, (name, kind, _) in enumerate(shape)
                if kind
            }
            fixed = {name: [] if value == () else value for name, kind, value in shape if not kind}
            queryset = self.fresh(page, marked | fixed)
            compiler = queryset.query.get_compiler(queryset.db)
            try:
                versions.append((queryset, compiler, *compiler.as_sql(), marked))
            except EmptyResultSet:
                return None
        first, second = versions
        queryset, compiler, sql, params, marked = first
        queryset_again, _, sql_again, params_again, marked_again = second
        # By both markers: a value equal to one of them is not the argument.
        names = {(_first(marked[name]), _first(marked_again[name])): name for name in marked}
        slots = []
        for value, other in zip(params, params_again, strict=True):
            name = names.get((value, other)) if isinstance(value, (int, str, datetime)) else None
            # By their text: two equal JSON wrappers do not compare equal.
            if name is None and repr(value) != repr(other):
                raise ValueError(f"{self.build.__name__}: {value!r} is worked out from an argument")
            # psycopg wraps a number in its column's width; keep that wrapper.
            cast = type(value) if isinstance(value, int) else _same
            slots.append((name, cast, value))
        if sql != sql_again or prefetches(queryset) != prefetches(queryset_again):
            raise ValueError(f"{self.build.__name__}: an argument changes the SQL itself")
        pieces, start = [], 0
        for found in _PLACEHOLDER.finditer(sql):
            if found.group() == "%s":
                pieces.append(sql[start : found.start()])
                start = found.end()
        return queryset, compiler, (*pieces, sql[start:]), slots


def _same(value):
    return value


def _first(marker):
    return marker[0] if isinstance(marker, list) else marker


def attach_children(parents, relation: str, children) -> None:
    """Give rows the children just read, as `prefetch_related(relation)` would."""

    parents = {parent.pk: parent for parent in parents}
    if not parents:
        return
    foreign_key = next(iter(parents.values()))._meta.get_field(relation).field
    found = {pk: [] for pk in parents}
    for child in children:
        parent = parents[getattr(child, foreign_key.attname)]
        foreign_key.set_cached_value(child, parent)
        found[parent.pk].append(child)
    for pk, parent in parents.items():
        kept = getattr(parent, relation).get_queryset()
        kept._result_cache, kept._prefetch_done = found[pk], True
        if not hasattr(parent, "_prefetched_objects_cache"):
            parent._prefetched_objects_cache = {}
        parent._prefetched_objects_cache[relation] = kept


def prefetches(queryset) -> list:
    """The SQL of the queryset's own prefetches, which Django writes and runs itself."""

    return [
        (lookup.prefetch_to, str(lookup.queryset.query))
        if isinstance(lookup, Prefetch) and lookup.queryset is not None
        else str(lookup)
        for lookup in queryset._prefetch_related_lookups
    ]
