"""One HUD per data folder (ROADMAP phase 8): a named Windows mutex. A second start (Start menu, a double-click on
HUD.exe) finds it taken, opens the running HUD's editor instead and exits. Named after the data folder, so test agents
with their own HUD_HOME can still run beside it.
"""

from __future__ import annotations

import hashlib
from pathlib import Path

_held: dict[str, object] = {}  # mutex handles, kept for the life of the process


def mutex_name(folder: Path) -> str:
    digest = hashlib.sha256(str(folder.resolve()).lower().encode()).hexdigest()[:16]
    return f"Local\\HUD-{digest}"


def acquire(folder: Path) -> bool:
    """True if this is the only HUD for `folder` (in this Windows session)."""
    import win32api
    import win32event
    import winerror

    name = mutex_name(folder)
    if name in _held:
        return False
    handle = win32event.CreateMutex(None, False, name)
    if win32api.GetLastError() == winerror.ERROR_ALREADY_EXISTS:
        win32api.CloseHandle(handle)
        return False
    _held[name] = handle
    return True
