"""This machine's capabilities (AGENT §2.6), for the editor's pickers: GPU kind, battery, drives, sensors.

Phase 2 serves them at GET /api/capabilities; phase 3 writes them into this machine's section of the layout at
start and when they change.
"""

from __future__ import annotations

from typing import Any

import psutil


def gpu_kind(names: list[str]) -> str:
    low = " ".join(names).lower()
    for kind in ("nvidia", "amd", "intel"):
        if kind in low or (kind == "amd" and "radeon" in low):
            return kind
    return "other" if names else "none"


def collect() -> dict[str, Any]:
    """Blocking (a local HTTP call to LibreHardwareMonitor at most); run in the pool."""
    from . import temps
    from .gpu import adapter_names

    gpus = adapter_names()
    sensors = temps.read()
    return {
        "gpu": gpu_kind(gpus),
        "gpus": gpus,
        "cores": psutil.cpu_count() or 1,
        "battery": psutil.sensors_battery() is not None,
        "drives": [p.mountpoint.rstrip("\\") for p in psutil.disk_partitions(all=False)
                   if p.fstype and "cdrom" not in p.opts],
        "sensors": {
            "available": sensors is not None,
            "list": [{"id": s["id"], "name": s["name"], "hw": s["hw"]} for s in sensors or []],
        },
        "media": True,
        "volume": True,
    }
