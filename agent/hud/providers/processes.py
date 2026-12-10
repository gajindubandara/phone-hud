"""processes topic, GET /api/processes and ending processes (AGENT §2.4, SECURITY §7)."""

from __future__ import annotations

import logging
import os
import threading
import time
from dataclasses import dataclass
from typing import Any

import psutil

log = logging.getLogger(__name__)

MB = 1024 * 1024

# Never ended, compared without ".exe" and case-insensitively. HUD itself is added by pid in `end()`.
PROTECTED = frozenset({
    "system", "idle", "system idle process", "registry", "csrss", "wininit", "winlogon", "services", "lsass",
    "smss", "svchost", "dwm", "fontdrvhost", "memory compression", "secure system", "hud",
})

COLS = ["pid", "name", "cpu", "mem"]


def _base(name: str) -> str:
    n = name.lower()
    return n[:-4] if n.endswith(".exe") else n


def is_protected(name: str) -> bool:
    return _base(name) in PROTECTED


class ProcessTable:
    """One shared table, refreshed by the topic or by the API. CPU % is the change in CPU time between two
    snapshots, so the previous snapshot is kept (keyed by pid + creation time, as pids get reused)."""

    def __init__(self) -> None:
        from .winproc import Snapshotter

        self.cores = psutil.cpu_count() or 1
        self.snap = Snapshotter()
        self.prev: dict[tuple[int, int], int] = {}
        self.prev_t = 0.0
        self.rows: list[list[Any]] = []
        self.at = 0.0
        self.lock = threading.Lock()

    def refresh(self) -> list[list[Any]]:
        """[[pid, name, cpu %, private working set MB], ...] without the System Idle Process."""
        with self.lock:
            procs = self.snap.snapshot()
            now = time.monotonic()
            span = (now - self.prev_t) * 1e7 * self.cores  # 100 ns units of CPU time available to all cores
            first = not self.prev
            cur: dict[tuple[int, int], int] = {}
            rows = []
            for p in procs:
                if p.pid == 0:  # its "CPU time" is idle time, not use
                    continue
                key = (p.pid, p.created)
                cur[key] = p.cpu_time
                before = self.prev.get(key)
                cpu = 0.0 if first or before is None else max(p.cpu_time - before, 0) * 100 / span
                rows.append([p.pid, p.name, round(min(cpu, 100.0), 1), round(p.private_ws / MB, 1)])
            self.prev, self.prev_t = cur, now
            self.rows, self.at = rows, now
            return rows

    def release(self) -> None:
        """Drop the buffers and the previous snapshot while no one shows the list (memory budget)."""
        with self.lock:
            self.snap.release()
            self.prev, self.rows, self.at = {}, [], 0.0

    def fresh(self, max_age: float = 1.5) -> list[list[Any]]:
        """Rows no older than max_age. If the table is cold, take two readings so CPU % is meaningful."""
        age = time.monotonic() - self.at
        if age <= max_age:
            return self.rows
        if age > 10:
            self.refresh()
            time.sleep(0.5)
        return self.refresh()


TABLE = ProcessTable()


def shape(rows: list[list[Any]], sort: str = "cpu", group: bool = False) -> dict[str, Any]:
    if group:
        groups: dict[str, list[Any]] = {}
        for pid, name, cpu, mem in rows:
            g = groups.get(name)
            if g is None:
                groups[name] = [[pid], name, cpu, mem]
            else:
                g[0].append(pid)
                g[2] += cpu
                g[3] += mem
        out = [[pids, name, round(cpu, 1), round(mem, 1), len(pids)] for pids, name, cpu, mem in groups.values()]
        cols = ["pids", "name", "cpu", "mem", "count"]
    else:
        out = [list(r) for r in rows]
        cols = COLS
    if sort == "name":
        out.sort(key=lambda r: r[1].lower())
    else:
        idx = 3 if sort == "mem" else 2
        out.sort(key=lambda r: r[idx], reverse=True)
    return {"cols": cols, "rows": out}


class ProcessesSampler:
    """Every 2 s, compact: "rows" = [[pid, cpu %, MB], ...] sorted by CPU, and "names" = {"pid": name}.
    Names hardly change, and the stream sends only the changed entries of a dict (topics.py), so after the
    first event each update carries just the numbers. The phone drops names whose pid left "rows"."""

    def open(self) -> None:
        TABLE.refresh()
        time.sleep(0.5)  # so the first reading has a CPU % to show

    def sample(self) -> dict[str, Any]:
        rows = sorted(TABLE.refresh(), key=lambda r: r[2], reverse=True)
        return {"rows": [[pid, cpu, mem] for pid, _, cpu, mem in rows],
                "names": {str(pid): name for pid, name, _, _ in rows}}

    def close(self) -> None:
        TABLE.release()


# --- ending -------------------------------------------------------------------------------------------------


@dataclass
class EndResult:
    status: int  # HTTP status: 200 ended, 404 gone, 409 name mismatch, 403 protected / access denied
    message: str
    ended: list[int]


def end(pid: int, name: str, tree: bool = False, who: str = "local") -> EndResult:
    """End a process the phone named by pid and name. Logged every time (SECURITY §7)."""
    r = _end(pid, name, tree)
    log.info("end process: by=%s pid=%d name=%r tree=%s -> %d %s ended=%s", who, pid, name, tree, r.status,
             r.message, r.ended)
    return r


def _end(pid: int, name: str, tree: bool) -> EndResult:
    if pid in (0, 4) or pid == os.getpid() or pid == os.getppid():
        return EndResult(403, "protected process", [])
    try:
        p = psutil.Process(pid)
        actual = p.name()
    except psutil.NoSuchProcess:
        return EndResult(404, "no such process", [])
    except psutil.AccessDenied:
        return EndResult(403, "access denied", [])
    if _base(actual) != _base(name):
        return EndResult(409, f"pid {pid} is now {actual!r}", [])
    if is_protected(actual):
        return EndResult(403, "protected process", [])
    targets = []
    if tree:
        try:
            # Children first; skip protected ones and HUD itself.
            for c in p.children(recursive=True):
                try:
                    if not is_protected(c.name()) and c.pid != os.getpid():
                        targets.append(c)
                except psutil.Error:
                    pass
        except psutil.Error:
            pass
    targets.append(p)
    denied = False
    for t in targets:
        try:
            t.terminate()
        except psutil.NoSuchProcess:
            pass
        except psutil.AccessDenied:
            denied = True
    gone, alive = psutil.wait_procs(targets, timeout=3)
    for t in alive:
        try:
            t.kill()
        except psutil.NoSuchProcess:
            pass
        except psutil.AccessDenied:
            denied = True
    if alive:
        gone2, alive = psutil.wait_procs(alive, timeout=2)
        gone += gone2
    ended = sorted(t.pid for t in gone)
    if p.pid in ended:
        return EndResult(200, "ended", ended)
    if denied:
        return EndResult(403, "access denied (the program may run as administrator)", ended)
    return EndResult(500, "could not end the process", ended)
