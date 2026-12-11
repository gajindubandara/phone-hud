"""Topics: one sampler per topic, run only while someone is subscribed (PERFORMANCE §2).

- A topic's sampler starts when the first subscriber arrives and stops `stop_delay` seconds after the last one
  leaves, so quick re-subscribes (swiping between screens) don't restart it.
- Several subscribers share one reading.
- Each event is a patch: only the top-level keys that changed since the last reading. A value that is a dict is
  patched one level down (only its new or changed entries are sent; entries are never removed by a patch).
  Lists and plain values are replaced whole. A new subscriber first gets the full last reading.
- Subscribers don't have queues that can grow: pending changes are merged per topic until the stream sends them,
  so a slow phone gets the latest values, not a backlog.
"""

from __future__ import annotations

import asyncio
import importlib
import inspect
import logging
import time
from dataclasses import dataclass, field
from typing import Any, Protocol

from . import pool

log = logging.getLogger(__name__)


class Sampler(Protocol):
    """A provider. open/sample/close are either all blocking (run in the thread pool) or all `async def` (run on
    the event loop, for APIs like winrt that are async already).

    Event-driven providers (media, volume) call `self.wake()` from any thread when something changes: the hub then
    takes a reading at once instead of waiting for the interval. The hub sets `wake` before `open`."""

    wake: Any

    def open(self) -> None: ...
    def sample(self) -> dict[str, Any]: ...
    def close(self) -> None: ...


@dataclass(frozen=True)
class TopicSpec:
    interval: float  # seconds between readings
    factory: str  # "module:Class", imported only when the topic first starts (lazy imports)


# AGENT §3.
TOPICS: dict[str, TopicSpec] = {
    "cpu": TopicSpec(1, "hud.providers.system:CpuSampler"),
    "memory": TopicSpec(2, "hud.providers.system:MemorySampler"),
    "gpu": TopicSpec(1, "hud.providers.gpu:GpuSampler"),
    "disks": TopicSpec(2, "hud.providers.system:DisksSampler"),
    "network": TopicSpec(1, "hud.providers.system:NetworkSampler"),
    "battery": TopicSpec(30, "hud.providers.system:BatterySampler"),
    "processes": TopicSpec(2, "hud.providers.processes:ProcessesSampler"),
    "system": TopicSpec(60, "hud.providers.system:SystemSampler"),
    "temps": TopicSpec(2, "hud.providers.temps:TempsSampler"),
    # Event-driven: the interval is only how often a cached reading is looked at (cheap); changes wake it at once.
    "media": TopicSpec(1, "hud.providers.media:MediaSampler"),
    "volume": TopicSpec(10, "hud.providers.volume:VolumeSampler"),
    "game": TopicSpec(2, "hud.providers.game:GameSampler"),
    "discord": TopicSpec(5, "hud.providers.discord:DiscordSampler"),
}


class Subscriber:
    def __init__(self, topics: frozenset[str]):
        self.topics = topics
        self.pending: dict[str, dict[str, Any]] = {}
        self.ready = asyncio.Event()

    def push(self, topic: str, data: dict[str, Any]) -> None:
        pend = self.pending.setdefault(topic, {})
        for k, v in data.items():
            old = pend.get(k)
            if isinstance(v, dict) and isinstance(old, dict):
                old.update(v)  # merge two patches of a dict value, so no entry is lost
            else:
                pend[k] = dict(v) if isinstance(v, dict) else v
        self.ready.set()

    def take(self) -> dict[str, dict[str, Any]]:
        out, self.pending = self.pending, {}
        self.ready.clear()
        return out


@dataclass
class _Stats:
    samples: int = 0
    errors: int = 0
    last_ms: float = 0.0  # wall time of the sample call, in its thread (not counting waits for the pool)
    max_ms: float = 0.0
    cpu_ms: float = 0.0  # CPU time used by sample calls, total


@dataclass
class _Topic:
    name: str
    spec: TopicSpec
    subs: set[Subscriber] = field(default_factory=set)
    task: asyncio.Task | None = None
    stop_handle: asyncio.TimerHandle | None = None
    last: dict[str, Any] = field(default_factory=dict)
    stats: _Stats = field(default_factory=_Stats)


def _load_factory(path: str):
    module, cls = path.split(":")
    return getattr(importlib.import_module(module), cls)


class Hub:
    def __init__(self, specs: dict[str, TopicSpec] | None = None, stop_delay: float = 10.0, on_idle=None):
        self.specs = TOPICS if specs is None else specs
        self.on_idle = on_idle  # blocking callable, run in the pool once the last topic has stopped
        self._idle_pending = False  # set when a topic starts; on_idle runs once, then it is cleared
        self.stop_delay = stop_delay
        self._topics = {name: _Topic(name, spec) for name, spec in self.specs.items()}
        self.subscribers: set[Subscriber] = set()

    def last(self, name: str) -> dict[str, Any]:
        """The topic's latest reading ({} while it is not running)."""
        t = self._topics.get(name)
        return dict(t.last) if t else {}

    # --- subscribing -------------------------------------------------------------------------------------------

    def subscribe(self, names: frozenset[str]) -> Subscriber:
        unknown = names - self._topics.keys()
        if unknown:
            raise KeyError(", ".join(sorted(unknown)))
        sub = Subscriber(names)
        self.subscribers.add(sub)
        for name in names:
            t = self._topics[name]
            t.subs.add(sub)
            if t.stop_handle:
                t.stop_handle.cancel()
                t.stop_handle = None
            if t.task is None:
                self._idle_pending = True
                t.task = asyncio.create_task(self._run(t), name=f"topic-{name}")
            elif t.last:
                sub.push(name, dict(t.last))
        return sub

    def broadcast(self, event: str, data: dict[str, Any]) -> None:
        """An event for every open stream, whatever its topics (e.g. `layout` when a section changes)."""
        for sub in self.subscribers:
            sub.push(event, data)

    def unsubscribe(self, sub: Subscriber) -> None:
        self.subscribers.discard(sub)
        loop = asyncio.get_running_loop()
        for name in sub.topics:
            t = self._topics[name]
            t.subs.discard(sub)
            if not t.subs and t.task is not None and t.stop_handle is None:
                t.stop_handle = loop.call_later(self.stop_delay, self._stop, t)

    def _stop(self, t: _Topic) -> None:
        t.stop_handle = None
        if t.subs or t.task is None:
            return
        t.task.cancel()
        t.task = None
        t.last = {}

    async def close(self) -> None:
        tasks = []
        for t in self._topics.values():
            if t.stop_handle:
                t.stop_handle.cancel()
                t.stop_handle = None
            if t.task:
                t.task.cancel()
                tasks.append(t.task)
                t.task = None
        await asyncio.gather(*tasks, return_exceptions=True)

    # --- sampling ----------------------------------------------------------------------------------------------

    async def _run(self, t: _Topic) -> None:
        sampler: Sampler | None = None
        try:
            sampler = _load_factory(t.spec.factory)()
            is_async = inspect.iscoroutinefunction(sampler.sample)
            loop = asyncio.get_running_loop()
            woken = asyncio.Event()
            sampler.wake = lambda: loop.call_soon_threadsafe(woken.set)
            if is_async:
                await sampler.open()
            else:
                await pool.run(sampler.open)
            log.info("topic %s started", t.name)
            next_at = time.monotonic()
            while True:
                st = t.stats
                try:
                    if is_async:
                        w = time.perf_counter()
                        data = await sampler.sample()
                        ms = cpu_ms = (time.perf_counter() - w) * 1000
                    else:
                        data, ms, cpu_ms = await pool.run(_timed, sampler.sample)
                    st.samples += 1
                    st.last_ms = ms
                    st.max_ms = max(st.max_ms, ms)
                    st.cpu_ms += cpu_ms
                except Exception:
                    st.errors += 1
                    if st.errors <= 3:  # quiet logging: don't fill the log with one recurring error
                        log.exception("topic %s: sample failed", t.name)
                    data = None
                if data is not None:
                    self._publish(t, data)
                next_at += t.spec.interval
                delay = next_at - time.monotonic()
                if delay < 0:  # fell behind (sleep, slow call): don't try to catch up
                    next_at = time.monotonic()
                    delay = 0
                try:
                    await asyncio.wait_for(woken.wait(), delay)
                    next_at = time.monotonic()  # woken early: the next regular reading counts from now
                except TimeoutError:
                    pass
                woken.clear()
        except asyncio.CancelledError:
            pass
        except Exception:
            log.exception("topic %s: could not start", t.name)
        finally:
            if t.task is asyncio.current_task():  # ended by itself (error), not stopped: allow a restart
                t.task = None
                t.last = {}
            if sampler is not None:
                try:
                    if inspect.iscoroutinefunction(sampler.close):
                        await asyncio.shield(sampler.close())
                    else:
                        await asyncio.shield(pool.run(sampler.close))
                except BaseException:
                    log.debug("topic %s: close failed", t.name, exc_info=True)
            log.info("topic %s stopped", t.name)
            if self.on_idle is not None and self._idle_pending and not any(x.task for x in self._topics.values()):
                self._idle_pending = False
                try:
                    await asyncio.shield(pool.run(self.on_idle))
                except BaseException:
                    log.debug("on_idle failed", exc_info=True)

    def _publish(self, t: _Topic, data: dict[str, Any]) -> None:
        changed = diff(t.last, data)
        t.last = data
        if not changed:
            return
        for sub in t.subs:
            sub.push(t.name, changed)

    # --- diagnostics -------------------------------------------------------------------------------------------

    def report(self) -> dict[str, Any]:
        out = {}
        for name, t in self._topics.items():
            st = t.stats
            out[name] = {
                "running": t.task is not None,
                "subscribers": len(t.subs),
                "samples": st.samples,
                "errors": st.errors,
                "lastMs": round(st.last_ms, 2),
                "maxMs": round(st.max_ms, 2),
                "cpuMsPerSample": round(st.cpu_ms / st.samples, 2) if st.samples else 0,
            }
        return out


_MISSING = object()


def diff(old: dict[str, Any], new: dict[str, Any]) -> dict[str, Any]:
    """The patch from old to new (see the module docstring)."""
    out: dict[str, Any] = {}
    for k, v in new.items():
        o = old.get(k, _MISSING)
        if isinstance(v, dict) and isinstance(o, dict):
            sub = {kk: vv for kk, vv in v.items() if o.get(kk, _MISSING) != vv}
            if sub:
                out[k] = sub
        elif o != v:
            out[k] = v
    return out


def _timed(fn):
    """Run fn in a pool thread and measure it there: wall ms and CPU ms of that thread."""
    w, c = time.perf_counter(), time.thread_time()
    result = fn()
    return result, (time.perf_counter() - w) * 1000, (time.thread_time() - c) * 1000
