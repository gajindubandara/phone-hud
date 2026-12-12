import asyncio
import threading
import time

import pytest

from hud import pool


def test_once_returns_raises_and_leaves_no_thread():
    async def main():
        assert await pool.once(lambda a, b: a + b, 2, 3) == 5
        with pytest.raises(ValueError):
            await pool.once(lambda: (_ for _ in ()).throw(ValueError("x")))

    asyncio.run(main())
    deadline = time.time() + 2
    while any(t.name == "hud-job" for t in threading.enumerate()) and time.time() < deadline:
        time.sleep(0.01)
    assert not any(t.name == "hud-job" for t in threading.enumerate())
