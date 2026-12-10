import asyncio

import pytest

from hud import topics
from hud.topics import Hub, TopicSpec, diff


class Counter:
    """A fake sampler: counts opens/closes, returns an increasing value plus a dict that grows."""

    opened = 0
    closed = 0

    def open(self):
        Counter.opened += 1
        self.n = 0

    def sample(self):
        self.n += 1
        return {"n": self.n, "same": 1, "names": {str(i): f"p{i}" for i in range(self.n)}}

    def close(self):
        Counter.closed += 1


@pytest.fixture(autouse=True)
def reset():
    Counter.opened = Counter.closed = 0


def make_hub(stop_delay=0.2):
    return Hub({"t": TopicSpec(0.05, f"{__name__}:Counter")}, stop_delay=stop_delay)


def test_diff_patches_dicts_one_level():
    old = {"a": 1, "b": [1], "d": {"x": 1, "y": 2}}
    new = {"a": 1, "b": [1, 2], "d": {"x": 1, "y": 3, "z": 4}}
    assert diff(old, new) == {"b": [1, 2], "d": {"y": 3, "z": 4}}
    assert diff(new, new) == {}
    assert diff({}, new) == new


def test_subscriber_merges_patches_without_losing_entries():
    async def go():
        sub = topics.Subscriber(frozenset({"t"}))
        sub.push("t", {"n": 1, "names": {"1": "a"}})
        sub.push("t", {"n": 2, "names": {"2": "b"}})
        assert sub.take() == {"t": {"n": 2, "names": {"1": "a", "2": "b"}}}
        assert sub.take() == {}

    asyncio.run(go())


def test_sampler_starts_on_subscribe_and_stops_after_delay():
    async def go():
        hub = make_hub(stop_delay=0.2)
        assert Counter.opened == 0  # nothing runs without a subscriber
        sub = hub.subscribe(frozenset({"t"}))
        await asyncio.sleep(0.15)
        assert Counter.opened == 1
        got = sub.take()["t"]
        assert got["n"] >= 2 and "same" in got
        hub.unsubscribe(sub)
        await asyncio.sleep(0.1)
        assert hub.report()["t"]["running"]  # still running inside the stop delay
        await asyncio.sleep(0.25)
        assert not hub.report()["t"]["running"]
        assert Counter.closed == 1
        await hub.close()

    asyncio.run(go())


def test_resubscribe_within_delay_keeps_one_sampler_and_new_subscriber_gets_full_state():
    async def go():
        hub = make_hub(stop_delay=0.3)
        a = hub.subscribe(frozenset({"t"}))
        await asyncio.sleep(0.12)
        hub.unsubscribe(a)
        await asyncio.sleep(0.05)
        b = hub.subscribe(frozenset({"t"}))
        first = b.take()["t"]
        assert set(first) == {"n", "same", "names"}  # full last reading, not a patch
        assert len(first["names"]) == first["n"]
        await asyncio.sleep(0.12)
        patch = b.take()["t"]
        assert "same" not in patch  # unchanged keys are not resent
        assert Counter.opened == 1  # one sampler, shared and not restarted
        await hub.close()
        assert Counter.closed == 1

    asyncio.run(go())


def test_two_subscribers_share_one_sampler():
    async def go():
        hub = make_hub()
        a = hub.subscribe(frozenset({"t"}))
        b = hub.subscribe(frozenset({"t"}))
        await asyncio.sleep(0.12)
        assert Counter.opened == 1
        assert a.take()["t"]["n"] == b.take()["t"]["n"]
        await hub.close()

    asyncio.run(go())


def test_unknown_topic_is_refused():
    async def go():
        hub = make_hub()
        with pytest.raises(KeyError):
            hub.subscribe(frozenset({"t", "nope"}))
        assert Counter.opened == 0

    asyncio.run(go())


def test_on_idle_runs_once_when_the_last_topic_stops():
    calls = []

    async def go():
        hub = Hub({"a": TopicSpec(0.05, f"{__name__}:Counter"), "b": TopicSpec(0.05, f"{__name__}:Counter")},
                  stop_delay=0.1, on_idle=lambda: calls.append(1))
        sub = hub.subscribe(frozenset({"a", "b"}))
        await asyncio.sleep(0.1)
        hub.unsubscribe(sub)
        await asyncio.sleep(0.3)
        assert calls == [1]  # both topics stopped together: one call, not two
        sub = hub.subscribe(frozenset({"a"}))
        await asyncio.sleep(0.1)
        hub.unsubscribe(sub)
        await asyncio.sleep(0.3)
        assert calls == [1, 1]
        await hub.close()
        assert calls == [1, 1]  # nothing started since: no extra call at shutdown

    asyncio.run(go())


class AsyncWaker:
    """An async, event-driven fake: its value changes when poked from another thread."""

    instance = None

    async def open(self):
        AsyncWaker.instance = self
        self.value = 0

    async def sample(self):
        return {"v": self.value}

    async def close(self):
        pass


def test_async_sampler_and_wake_from_another_thread():
    import threading

    async def go():
        hub = Hub({"w": TopicSpec(60, f"{__name__}:AsyncWaker")}, stop_delay=0.1)
        sub = hub.subscribe(frozenset({"w"}))
        await asyncio.sleep(0.05)
        assert sub.take() == {"w": {"v": 0}}
        s = AsyncWaker.instance

        def poke():
            s.value = 7
            s.wake()

        threading.Thread(target=poke).start()
        await asyncio.wait_for(sub.ready.wait(), 1)  # far sooner than the 60 s interval
        assert sub.take() == {"w": {"v": 7}}
        await hub.close()

    asyncio.run(go())
