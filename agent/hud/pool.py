"""The one small thread pool for blocking Windows calls (PERFORMANCE §2: max 2 threads)."""

from __future__ import annotations

import asyncio
import threading
from concurrent.futures import ThreadPoolExecutor
from typing import Callable, TypeVar

T = TypeVar("T")

POOL = ThreadPoolExecutor(max_workers=2, thread_name_prefix="hud-pool")


async def run(fn: Callable[..., T], *args) -> T:
    return await asyncio.get_running_loop().run_in_executor(POOL, fn, *args)


async def once(fn: Callable[..., T], *args) -> T:
    """A rare, slow job (the daily update check, a download, the Discord sign-in, a profile picture) in its own thread
    that ends with the job. asyncio.to_thread would keep an idle thread for the rest of the run, above HUD's budget
    of 4 threads (PERFORMANCE §1.1)."""
    loop = asyncio.get_running_loop()
    fut: asyncio.Future[T] = loop.create_future()

    def done(ok: bool, value) -> None:
        if fut.done():  # the caller gave up (cancelled)
            return
        if ok:
            fut.set_result(value)
        else:
            fut.set_exception(value)

    def work() -> None:
        try:
            r = fn(*args)
        except BaseException as e:  # noqa: BLE001 - handed to the caller
            loop.call_soon_threadsafe(done, False, e)
        else:
            loop.call_soon_threadsafe(done, True, r)

    threading.Thread(target=work, name="hud-job", daemon=True).start()
    return await fut
