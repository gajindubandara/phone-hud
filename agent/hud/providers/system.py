"""cpu, memory, disks, network, battery and system topics (AGENT §2.1). Event formats: AGENT §3.1."""

from __future__ import annotations

import platform
import socket
import sys
import time
from typing import Any

import psutil

MB = 1024 * 1024
GB = 1024 * MB


class _Base:
    def open(self) -> None:
        pass

    def close(self) -> None:
        pass


class CpuSampler(_Base):
    """Total and per-core load; the real clock speed from '% Processor Performance' (psutil's is fixed on Windows)."""

    PERF = r"\Processor Information(_Total)\% Processor Performance"

    def open(self) -> None:
        from .pdh import Query

        # Own previous per-core times instead of psutil.cpu_percent()'s shared module state, which gave an
        # all-zero first reading when other samplers started at the same moment.
        self.prev = psutil.cpu_times(percpu=True)
        freq = psutil.cpu_freq()
        self.base_mhz = (freq.max or freq.current) if freq else 0  # base clock; performance % scales it
        try:
            self.q: Any = Query([self.PERF])
        except Exception:
            self.q = None
        time.sleep(0.5)  # so the first reading measures half a second, not a few microseconds

    def _percents(self) -> list[float]:
        cur = psutil.cpu_times(percpu=True)
        out = []
        for a, b in zip(self.prev, cur):
            total = sum(b) - sum(a)
            idle = b.idle - a.idle
            out.append(min(max((total - idle) / total * 100, 0.0), 100.0) if total > 0 else 0.0)
        self.prev = cur
        return out

    def sample(self) -> dict[str, Any]:
        cores = self._percents()
        mhz = self.base_mhz
        if self.q is not None:
            self.q.collect()
            try:
                mhz = self.base_mhz * self.q.value(self.PERF) / 100
            except Exception:
                pass
        return {
            "total": round(sum(cores) / len(cores), 1),
            "cores": [round(c) for c in cores],
            "mhz": round(mhz),
        }

    def close(self) -> None:
        if self.q is not None:
            self.q.close()


class MemorySampler(_Base):
    def sample(self) -> dict[str, Any]:
        m = psutil.virtual_memory()
        return {"used": round(m.used / MB), "total": round(m.total / MB), "pct": round(m.percent, 1)}


class DisksSampler(_Base):
    """Per drive letter: used/total (GB). Per physical disk: read/write speed (KB/s)."""

    def open(self) -> None:
        self.prev = psutil.disk_io_counters(perdisk=True) or {}
        self.prev_t = time.monotonic()
        self.mounts: list[str] = []
        self.mounts_at = 0.0

    def _drives(self) -> list[str]:
        now = time.monotonic()
        if now - self.mounts_at > 30:  # drives rarely change: look again every 30 s
            self.mounts = [
                p.mountpoint for p in psutil.disk_partitions(all=False) if p.fstype and "cdrom" not in p.opts
            ]
            self.mounts_at = now
        return self.mounts

    def sample(self) -> dict[str, Any]:
        drives = []
        for mount in self._drives():
            try:
                u = psutil.disk_usage(mount)
            except OSError:
                continue
            drives.append({"mount": mount.rstrip("\\"), "used": round(u.used / GB, 1), "total": round(u.total / GB, 1)})
        now = time.monotonic()
        cur = psutil.disk_io_counters(perdisk=True) or {}
        dt = max(now - self.prev_t, 1e-3)
        io = []
        for disk, c in cur.items():
            p = self.prev.get(disk)
            if p is None:
                continue
            io.append({
                "disk": disk,
                "read": round(max(c.read_bytes - p.read_bytes, 0) / 1024 / dt, 1),
                "write": round(max(c.write_bytes - p.write_bytes, 0) / 1024 / dt, 1),
            })
        self.prev, self.prev_t = cur, now
        return {"drives": drives, "io": io}


def local_ip() -> str:
    """The address of the interface used for the default route. A UDP 'connect' sends no packet."""
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("192.0.2.1", 9))  # TEST-NET-1: never routed anywhere, nothing is sent
            return s.getsockname()[0]
    except OSError:
        return ""


class NetworkSampler(_Base):
    """Download and upload speed (KB/s) over all interfaces, and the local IP."""

    def open(self) -> None:
        self.prev = psutil.net_io_counters()
        self.prev_t = time.monotonic()
        self.ip = local_ip()
        self.ip_at = self.prev_t

    def sample(self) -> dict[str, Any]:
        now = time.monotonic()
        cur = psutil.net_io_counters()
        dt = max(now - self.prev_t, 1e-3)
        down = max(cur.bytes_recv - self.prev.bytes_recv, 0) / 1024 / dt
        up = max(cur.bytes_sent - self.prev.bytes_sent, 0) / 1024 / dt
        self.prev, self.prev_t = cur, now
        if now - self.ip_at > 30:
            self.ip, self.ip_at = local_ip(), now
        return {"down": round(down, 1), "up": round(up, 1), "ip": self.ip}


class BatterySampler(_Base):
    def sample(self) -> dict[str, Any]:
        b = psutil.sensors_battery()
        if b is None:
            return {"present": False}
        secs = b.secsleft if isinstance(b.secsleft, int) and b.secsleft >= 0 else None
        return {"present": True, "pct": round(b.percent), "plugged": bool(b.power_plugged), "secsLeft": secs}


def windows_name() -> str:
    if sys.platform != "win32":
        return platform.platform()
    v = sys.getwindowsversion()
    major = "11" if v.major == 10 and v.build >= 22000 else platform.release()
    return f"Windows {major} (build {v.build})"


class SystemSampler(_Base):
    def open(self) -> None:
        self.boot = psutil.boot_time()
        self.static = {"name": socket.gethostname(), "os": windows_name()}

    def sample(self) -> dict[str, Any]:
        return {**self.static, "uptime": round(time.time() - self.boot)}
