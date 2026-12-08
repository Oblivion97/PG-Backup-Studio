"""Pure helpers shared by the engine: errors, cancel check, SQL quoting, topological sort."""

from __future__ import annotations

import heapq
import math
import threading
from collections.abc import Callable, Hashable, Iterable, Mapping
from decimal import Decimal
from typing import Any, TypeVar

H = TypeVar("H", bound=Hashable)


class Cancelled(Exception):
    """Raised when a job's cancel event is set between objects or COPY chunks."""


class EngineError(Exception):
    """Base class for errors whose message is a clear sentence for the user."""


class BackupError(EngineError):
    """A backup could not be completed."""


class BackupBlockedError(BackupError):
    """The login cannot read everything the backup needs; `problems` lists each object (pre-check shape)."""

    def __init__(self, problems: list[dict]):
        self.problems = problems
        listed = " ".join(p["message"] for p in problems[:10])
        more = f" ({len(problems) - 10} more not shown.)" if len(problems) > 10 else ""
        super().__init__(f"The backup cannot start: {listed}{more} Exclude those schemas or set those tables "
                         f"to Schema only, or use a login with the missing rights.")


class LockTimeoutError(BackupError):
    """A table stayed locked by another session longer than the lock timeout; `relation` names it."""

    def __init__(self, message: str, relation: str | None = None):
        self.relation = relation
        super().__init__(message)


class RestoreError(EngineError):
    """A restore could not be completed (for example a truncated file)."""


class CycleError(EngineError):
    """Objects depend on each other in a circle; `nodes` lists the members left unsorted."""

    def __init__(self, nodes: list):
        self.nodes = nodes
        names = ", ".join(str(n) for n in nodes[:10])
        super().__init__(f"Circular dependency between objects: {names}")


PAUSE_POLL_S = 0.2


class JobControl(threading.Event):
    """A job's cancel event that can also pause it (decision 017).

    Set = cancel, exactly like a plain `threading.Event`, so `check_cancel` and `cancel_on_event` need no change.
    `pause()` closes a gate that only `pause_point` waits at: between two tables or components, never in the middle
    of one. There the worker waits with its connection, transaction, snapshot and file position kept until `resume()`
    or a cancel, then carries on with the next component. `resume()` before the gate is reached withdraws the pause.
    `on_pause` / `on_resume` are called from the worker thread when it actually stops and starts again.
    """

    def __init__(self) -> None:
        super().__init__()
        self._running = threading.Event()
        self._running.set()
        self.on_pause: Callable[[], None] | None = None
        self.on_resume: Callable[[], None] | None = None

    @property
    def pause_requested(self) -> bool:
        return not self._running.is_set()

    def pause(self) -> None:
        self._running.clear()

    def resume(self) -> None:
        self._running.set()

    def wait_if_paused(self) -> None:
        """Block while paused; raise `Cancelled` when cancelled meanwhile."""
        if self._running.is_set() or self.is_set():
            return
        if self.on_pause is not None:
            self.on_pause()
        try:
            while not self._running.wait(PAUSE_POLL_S):
                if self.is_set():
                    raise Cancelled("Cancelled by user")
        finally:
            if self.on_resume is not None:
                self.on_resume()


def check_cancel(ev: threading.Event | None) -> None:
    """Raise `Cancelled` when the cancel event is set."""
    if ev is not None and ev.is_set():
        raise Cancelled("Cancelled by user")


def pause_point(ev: threading.Event | None) -> None:
    """A boundary between two tables or components: wait here while a `JobControl` is paused, then check cancel.

    Called only where nothing is half done, so a pause never splits a table or an object (decision 017)."""
    wait = getattr(ev, "wait_if_paused", None)
    if wait is not None:
        wait()
    check_cancel(ev)


def lit(v: Any) -> str:
    """Render a Python value as an SQL literal (standard_conforming_strings = on)."""
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        if math.isnan(v):
            return "'NaN'"
        if math.isinf(v):
            return "'Infinity'" if v > 0 else "'-Infinity'"
        return repr(v)
    if isinstance(v, Decimal):
        return str(v) if v.is_finite() else f"'{v}'"
    if isinstance(v, str):
        if "\x00" in v:
            raise ValueError("SQL string literals cannot contain NUL characters")
        return "'" + v.replace("'", "''") + "'"
    raise TypeError(f"cannot render {type(v).__name__} as an SQL literal")


def ident(name: str) -> str:
    """Quote an identifier: always double-quoted, embedded quotes doubled."""
    return '"' + name.replace('"', '""') + '"'


def qname(schema: str, name: str) -> str:
    """Schema-qualified, quoted name."""
    return f"{ident(schema)}.{ident(name)}"


def stmt(sql: str) -> str:
    """Normalise one statement: stripped, exactly one trailing `;`, then a newline."""
    body = sql.strip()
    while body.endswith(";"):
        body = body[:-1].rstrip()
    return body + ";\n"


def topo_sort(nodes: Iterable[H], deps: Mapping[H, Iterable[H]],
              key: Callable[[H], Any] = repr) -> list[H]:
    """Kahn's algorithm: dependencies first, ties broken by `key`.

    `deps[n]` lists what `n` depends on; dependencies outside `nodes` and self edges are
    ignored. Raises `CycleError` listing the nodes that could not be ordered.
    """
    order = list(dict.fromkeys(nodes))
    members = set(order)
    waiting = {n: 0 for n in order}
    users: dict[H, list[H]] = {n: [] for n in order}
    for n in order:
        for d in set(deps.get(n, ())):
            if d in members and d != n:
                waiting[n] += 1
                users[d].append(n)
    seq = 0
    heap = []
    for n in order:
        if waiting[n] == 0:
            heap.append((key(n), seq, n))
            seq += 1
    heapq.heapify(heap)
    result = []
    while heap:
        _, _, n = heapq.heappop(heap)
        result.append(n)
        for u in users[n]:
            waiting[u] -= 1
            if waiting[u] == 0:
                heapq.heappush(heap, (key(u), seq, u))
                seq += 1
    if len(result) != len(order):
        left = [n for n in order if waiting[n] > 0]
        raise CycleError(sorted(left, key=key))
    return result
