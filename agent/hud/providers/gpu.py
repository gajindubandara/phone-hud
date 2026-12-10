"""gpu topic (AGENT §2.1): load and memory of every GPU from Windows' counters, plus NVML extras on NVIDIA.

Load is computed the way Task Manager does it: for each engine of an adapter, add up the per-process utilisation;
the adapter's load is its busiest engine.
"""

from __future__ import annotations

import re
from typing import Any

from .pdh import Query

MB = 1024 * 1024

ENGINE = r"\GPU Engine(*)\Utilization Percentage"
DEDICATED = r"\GPU Adapter Memory(*)\Dedicated Usage"
SHARED = r"\GPU Adapter Memory(*)\Shared Usage"

# e.g. pid_11064_luid_0x00000000_0x000103CE_phys_0_eng_3_engtype_3D
_ENGINE_RE = re.compile(r"luid_(0x[0-9A-Fa-f]+_0x[0-9A-Fa-f]+)_phys_(\d+)_eng_(\d+)")
_ADAPTER_RE = re.compile(r"luid_(0x[0-9A-Fa-f]+_0x[0-9A-Fa-f]+)_phys_(\d+)")


def adapter_names() -> list[str]:
    """Display adapter names (e.g. 'Intel(R) Graphics'), without duplicates."""
    import win32api

    names: list[str] = []
    i = 0
    while True:
        try:
            d = win32api.EnumDisplayDevices(None, i)
        except Exception:
            break
        if d.DeviceString and d.DeviceString not in names:
            names.append(d.DeviceString)
        i += 1
    return names


def adapter_loads(engines: dict[str, float]) -> dict[str, float]:
    per_engine: dict[tuple[str, str], float] = {}
    for inst, val in engines.items():
        m = _ENGINE_RE.search(inst)
        if m:
            key = (f"{m[1]}_{m[2]}", m[3])
            per_engine[key] = per_engine.get(key, 0.0) + val
    loads: dict[str, float] = {}
    for (adapter, _), val in per_engine.items():
        loads[adapter] = max(loads.get(adapter, 0.0), val)
    return {a: min(v, 100.0) for a, v in loads.items()}


def _by_adapter(arr: dict[str, float]) -> dict[str, float]:
    out: dict[str, float] = {}
    for inst, val in arr.items():
        m = _ADAPTER_RE.search(inst)
        if m:
            out[f"{m[1]}_{m[2]}"] = val
    return out


class GpuSampler:
    def open(self) -> None:
        self.names = adapter_names()
        self.q = Query([ENGINE, DEDICATED, SHARED])
        from .nvidia import open_if_present

        self.nvml = open_if_present(self.names)

    def sample(self) -> dict[str, Any]:
        self.q.collect()
        loads = adapter_loads(self.q.array(ENGINE))
        ded = _by_adapter(self.q.array(DEDICATED, large=True))
        shr = _by_adapter(self.q.array(SHARED, large=True))
        adapters = []
        for a in sorted(set(loads) | set(ded) | set(shr)):
            d, s = ded.get(a, 0) / MB, shr.get(a, 0) / MB
            if a not in loads and d + s < 1:  # an idle placeholder adapter (e.g. Basic Render): skip it
                continue
            adapters.append({"id": a, "load": round(loads.get(a, 0.0), 1), "ded": round(d), "shr": round(s)})
        # Headline numbers: the busiest adapter's load; the memory of the adapter using the most memory.
        out: dict[str, Any] = {
            "name": self.names[0] if len(self.names) == 1 else ", ".join(self.names),
            "load": max((x["load"] for x in adapters), default=0.0),
            "ded": 0,
            "shr": 0,
            "adapters": adapters,
        }
        if adapters:
            biggest = max(adapters, key=lambda x: x["ded"] + x["shr"])
            out["ded"], out["shr"] = biggest["ded"], biggest["shr"]
        if self.nvml is not None:
            out["nv"] = self.nvml.read()
        return out

    def close(self) -> None:
        self.q.close()
        if self.nvml is not None:
            self.nvml.close()
