"""Wi-Fi discovery (CONNECTION §2): a small UDP beacon every 3 s on port 47802, and an answer to the phone's probe.

Runs in the agent's event loop (an asyncio datagram endpoint): no thread. The beacon holds only app, id, name,
port and version (SECURITY §9). It goes to each IPv4 network's own broadcast address, since a plain
255.255.255.255 leaves Windows on one adapter only.
"""

from __future__ import annotations

import asyncio
import ipaddress
import json
import logging
import socket
import time

log = logging.getLogger(__name__)

PORT = 47802
EVERY_S = 3.0
TARGETS_REFRESH_S = 30.0
MAX_PACKET = 512
REPLY_GAP_S = 1.0  # at most one probe answer per address per second


def beacon(agent_id: str, name: str, port: int) -> bytes:
    return json.dumps({"app": "hud", "id": agent_id, "name": name[:40], "port": port, "v": 1},
                      separators=(",", ":"), ensure_ascii=False).encode()


def broadcast_targets() -> list[str]:
    """Directed broadcast address of every IPv4 network this computer is on (no loopback, no link-local)."""
    import psutil

    out: set[str] = set()
    for addrs in psutil.net_if_addrs().values():
        for a in addrs:
            if a.family != socket.AF_INET or not a.netmask:
                continue
            try:
                net = ipaddress.IPv4Network(f"{a.address}/{a.netmask}", strict=False)
            except ValueError:
                continue
            if net.is_loopback or net.is_link_local or net.prefixlen >= 31:
                continue
            out.add(str(net.broadcast_address))
    return sorted(out) or ["255.255.255.255"]


def is_probe(data: bytes) -> bool:
    if len(data) > MAX_PACKET:
        return False
    try:
        msg = json.loads(data)
    except ValueError:
        return False
    return isinstance(msg, dict) and msg.get("app") == "hud" and msg.get("probe") == 1


class _Protocol(asyncio.DatagramProtocol):
    def __init__(self, payload: bytes):
        self.payload = payload
        self.transport: asyncio.DatagramTransport | None = None
        self._replied: dict[str, float] = {}

    def connection_made(self, transport) -> None:
        self.transport = transport  # type: ignore[assignment]

    def datagram_received(self, data: bytes, addr) -> None:
        if not is_probe(data) or self.transport is None:
            return
        now = time.monotonic()
        host = addr[0]
        if now - self._replied.get(host, 0.0) < REPLY_GAP_S:
            return
        if len(self._replied) > 64:
            self._replied.clear()
        self._replied[host] = now
        self.transport.sendto(self.payload, addr)

    def error_received(self, exc: Exception) -> None:
        log.debug("discovery: %s", exc)


class Beacon:
    def __init__(self, agent_id: str, name: str, port: int, udp_port: int = PORT):
        self.payload = beacon(agent_id, name, port)
        self.udp_port = udp_port
        self._task: asyncio.Task | None = None
        self._transport: asyncio.DatagramTransport | None = None

    async def start(self) -> None:
        loop = asyncio.get_running_loop()
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        try:
            sock.bind(("0.0.0.0", self.udp_port))
        except OSError as e:
            sock.close()
            log.error("discovery: UDP port %d unavailable (%s); the phone needs the address typed in", self.udp_port, e)
            return
        self._transport, _ = await loop.create_datagram_endpoint(lambda: _Protocol(self.payload), sock=sock)
        self._task = asyncio.create_task(self._run())
        log.info("discovery beacon on UDP %d", self.udp_port)

    async def _run(self) -> None:
        targets: list[str] = []
        refreshed = 0.0
        while True:
            now = time.monotonic()
            if now - refreshed > TARGETS_REFRESH_S:
                try:
                    targets = broadcast_targets()
                except Exception as e:  # never let the beacon die over a network change
                    log.debug("discovery targets: %s", e)
                refreshed = now
            for t in targets:
                try:
                    assert self._transport is not None
                    self._transport.sendto(self.payload, (t, self.udp_port))
                except OSError as e:  # adapter went away; refreshed soon
                    log.debug("beacon to %s: %s", t, e)
                    refreshed = 0.0
            await asyncio.sleep(EVERY_S)

    async def stop(self) -> None:
        if self._task:
            self._task.cancel()
            await asyncio.gather(self._task, return_exceptions=True)
        if self._transport:
            self._transport.close()
