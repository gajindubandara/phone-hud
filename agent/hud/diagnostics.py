"""HUD's own CPU, RAM and threads, for the editor's Diagnostics panel (PERFORMANCE §4)."""

from __future__ import annotations

import logging
import threading
from typing import Any

import psutil

_me = psutil.Process()
_cores = psutil.cpu_count() or 1
_lock = threading.Lock()


def trim() -> None:
    """Called once when the last topic stops: free Python garbage, then let Windows take back the pages HUD is
    not using (they come back on demand if needed). Keeps the idle working set within its budget."""
    import ctypes
    import gc

    gc.collect()
    k32 = ctypes.WinDLL("kernel32")
    k32.GetCurrentProcess.restype = ctypes.c_void_p
    k32.SetProcessWorkingSetSize.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_size_t]
    k32.SetProcessWorkingSetSize(k32.GetCurrentProcess(), ctypes.c_size_t(-1), ctypes.c_size_t(-1))
    logging.getLogger(__name__).info("idle: memory trimmed")


def own_usage() -> dict[str, Any]:
    """CPU % (of the whole computer) since the previous call, working set and private memory, thread count."""
    with _lock:
        with _me.oneshot():
            cpu = _me.cpu_percent() / _cores
            mem = _me.memory_info()
            threads = _me.num_threads()
    return {
        "cpu": round(cpu, 2),
        "rssMb": round(mem.rss / 1048576, 1),
        "privateMb": round(getattr(mem, "private", 0) / 1048576, 1),
        "threads": threads,
        "pythonThreads": [t.name for t in threading.enumerate()],
    }
