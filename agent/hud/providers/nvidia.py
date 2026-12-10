"""NVIDIA extras through NVML (AGENT §2.1): temperature, power, fan, VRAM, load.

Only used when an NVIDIA adapter is present; `nvidia-ml-py` is imported then, not at start-up.
"""

from __future__ import annotations

import logging
from typing import Any

log = logging.getLogger(__name__)

MB = 1024 * 1024


class Nvml:
    def __init__(self) -> None:
        import pynvml

        self.nv = pynvml
        pynvml.nvmlInit()
        self.handles = [pynvml.nvmlDeviceGetHandleByIndex(i) for i in range(pynvml.nvmlDeviceGetCount())]
        self.names = [self._safe(pynvml.nvmlDeviceGetName, h) or "NVIDIA GPU" for h in self.handles]

    @staticmethod
    def _safe(fn, *args):
        """Some readings aren't supported on every card (e.g. fan on laptops): None instead of an error."""
        try:
            return fn(*args)
        except Exception:
            return None

    def read(self) -> list[dict[str, Any]]:
        nv, s = self.nv, self._safe
        out = []
        for h, name in zip(self.handles, self.names):
            mem = s(nv.nvmlDeviceGetMemoryInfo, h)
            util = s(nv.nvmlDeviceGetUtilizationRates, h)
            power = s(nv.nvmlDeviceGetPowerUsage, h)  # milliwatts
            out.append({
                "name": name,
                "temp": s(nv.nvmlDeviceGetTemperature, h, nv.NVML_TEMPERATURE_GPU),
                "power": round(power / 1000, 1) if power is not None else None,
                "fan": s(nv.nvmlDeviceGetFanSpeed, h),
                "load": util.gpu if util is not None else None,
                "used": round(mem.used / MB) if mem is not None else None,
                "total": round(mem.total / MB) if mem is not None else None,
            })
        return out

    def close(self) -> None:
        self._safe(self.nv.nvmlShutdown)


def open_if_present(adapter_names: list[str]) -> Nvml | None:
    if not any("nvidia" in n.lower() for n in adapter_names):
        return None
    try:
        return Nvml()
    except Exception as e:
        log.warning("NVIDIA adapter found but NVML failed to start: %s", e)
        return None
