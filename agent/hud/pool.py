"""The one small thread pool for blocking Windows calls (PERFORMANCE §2: max 2 threads)."""

from __future__ import annotations

import asyncio
from concurrent.futures import ThreadPoolExecutor
from typing import Callable, TypeVar

T = TypeVar("T")

POOL = ThreadPoolExecutor(max_workers=2, thread_name_prefix="hud-pool")


async def run(fn: Callable[..., T], *args) -> T:
    return await asyncio.get_running_loop().run_in_executor(POOL, fn, *args)
