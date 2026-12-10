"""temps topic (AGENT §2.2): temperatures from LibreHardwareMonitor's web server, if it is running.

Windows has no safe built-in way to read CPU temperature, and HUD installs no driver. LibreHardwareMonitor
(optional) serves its sensors at http://127.0.0.1:8085/data.json. The standard library's urllib is used, not httpx,
to keep the agent's memory down. When it isn't reachable, the topic says so and checks again every 30 s with a
quick probe (on Windows, connecting to a closed local port takes ~1 s of retries; the probe gives up after 0.25 s).
"""

from __future__ import annotations

import json
import socket
import time
import urllib.request
from typing import Any

URL = "http://127.0.0.1:8085/data.json"
HOST, PORT = "127.0.0.1", 8085
TIMEOUT_S = 1.0
PROBE_S = 0.25
RETRY_S = 30.0


def _celsius(value: str) -> float | None:
    """'45.0 °C' → 45.0; anything else → None."""
    v = value.strip()
    if not v.endswith("°C"):
        return None
    try:
        return float(v[:-2].strip().replace(",", "."))
    except ValueError:
        return None


def parse(tree: dict[str, Any]) -> list[dict[str, Any]]:
    """Walk LibreHardwareMonitor's tree: computer › hardware › sensor group › sensor. Returns
    [{"id", "name", "hw", "c"}] for every temperature sensor. Works with versions with and without "Type"."""
    out: list[dict[str, Any]] = []

    def walk(node: dict[str, Any], hw: str, depth: int) -> None:
        children = node.get("Children") or []
        if depth == 2:  # hardware level (depth 0: root, 1: computer)
            hw = node.get("Text", "")
        if not children:
            kind = node.get("Type")
            if kind not in (None, "Temperature"):
                return
            c = _celsius(str(node.get("Value", "")))
            if c is None:
                return
            sid = node.get("SensorId") or f"{hw}/{node.get('Text', '')}"
            out.append({"id": sid, "name": node.get("Text", ""), "hw": hw, "c": round(c, 1)})
            return
        for child in children:
            walk(child, hw, depth + 1)

    walk(tree, "", 0)
    return out


def listening() -> bool:
    try:
        socket.create_connection((HOST, PORT), timeout=PROBE_S).close()
        return True
    except OSError:
        return False


def read(probe: bool = True) -> list[dict[str, Any]] | None:
    """The sensors, or None when LibreHardwareMonitor isn't reachable."""
    if probe and not listening():
        return None
    try:
        with urllib.request.urlopen(URL, timeout=TIMEOUT_S) as r:  # noqa: S310 (fixed local URL)
            return parse(json.load(r))
    except (OSError, ValueError):
        return None


class TempsSampler:
    def open(self) -> None:
        self.retry_at = 0.0
        self.last: dict[str, Any] = {"available": False, "sensors": []}

    def sample(self) -> dict[str, Any]:
        now = time.monotonic()
        if not self.last["available"] and now < self.retry_at:
            return self.last
        sensors = read(probe=not self.last["available"])  # probe only while it was away
        if sensors is None:
            self.retry_at = now + RETRY_S
            self.last = {"available": False, "sensors": []}
        else:
            self.last = {"available": True, "sensors": sensors}
        return self.last

    def close(self) -> None:
        pass
