"""USB (CONNECTION §3): watch for phones with `adb track-devices`; for each authorised one run
`adb reverse tcp:47801 tcp:47801`, so https://127.0.0.1:47801 on the phone reaches this computer through the cable.

Runs as an asyncio subprocess in the agent's event loop (Windows' Proactor loop: no Python thread). adb itself runs
its own server process, which stays up after HUD quits (other tools, Android Studio among them, share it).
`adb` is HUD's own copy next to HUD.exe (tools\\adb\\), else the one on PATH, else the Android SDK's.
"""

from __future__ import annotations

import asyncio
import logging
import os
import shutil
import sys
from pathlib import Path

log = logging.getLogger(__name__)

RESTART_S = 5.0
MAX_FRAME = 64 * 1024


def find_adb() -> str | None:
    here = Path(sys.executable).parent if getattr(sys, "frozen", False) else None
    candidates = [here / "tools" / "adb" / "adb.exe"] if here else []
    on_path = shutil.which("adb")
    if on_path:
        candidates.append(Path(on_path))
    sdk = os.environ.get("LOCALAPPDATA")
    if sdk:
        candidates.append(Path(sdk) / "Android" / "Sdk" / "platform-tools" / "adb.exe")
    for c in candidates:
        if c.is_file():
            return str(c)
    return None


async def read_frame(stream: asyncio.StreamReader, size: int) -> bytes:
    """One `adb track-devices` list of `size` bytes. adb on Windows writes its output in text mode, so each "\n" the
    length counts arrives as "\r\n": "\r" is not counted (and dropped), or the next length would be read from
    the middle of the list."""
    out = bytearray()
    while len(out) < size:
        b = await stream.readexactly(1)
        if b != b"\r":
            out += b
    return bytes(out)


def parse_devices(payload: str) -> dict[str, str]:
    """`serial\\tstate` lines → {serial: state}."""
    out = {}
    for line in payload.splitlines():
        serial, _, state = line.partition("\t")
        if serial and state:
            out[serial.strip()] = state.strip()
    return out


class UsbWatch:
    def __init__(self, port: int, adb: str | None = None):
        self.port = port
        self.adb = adb or find_adb()
        self.devices: dict[str, str] = {}  # serial → adb state ("device", "unauthorized", "offline", …)
        self.reversed: set[str] = set()
        self._task: asyncio.Task | None = None
        self._proc: asyncio.subprocess.Process | None = None

    async def start(self) -> None:
        if not self.adb:
            log.info("usb: no adb found; the phone can still use Wi-Fi")
            return
        self._task = asyncio.create_task(self._run())

    async def _adb(self, *args: str, timeout: float = 10) -> tuple[int, str]:
        p = await asyncio.create_subprocess_exec(
            self.adb, *args, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT,
            creationflags=_NO_WINDOW)
        try:
            out, _ = await asyncio.wait_for(p.communicate(), timeout)
        except TimeoutError:
            p.kill()
            return -1, "timed out"
        return p.returncode or 0, out.decode("utf-8", "replace").strip()

    async def _run(self) -> None:
        while True:
            try:
                await self._track()
            except asyncio.CancelledError:
                raise
            except Exception as e:  # adb missing or crashed: try again later
                log.info("usb: adb track-devices stopped (%s)", e)
            self.devices.clear()
            self.reversed.clear()
            await asyncio.sleep(RESTART_S)

    async def _track(self) -> None:
        assert self.adb
        self._proc = p = await asyncio.create_subprocess_exec(
            self.adb, "track-devices", stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
            creationflags=_NO_WINDOW)
        assert p.stdout
        _close_with_us(p.pid)
        try:
            while True:
                head = await p.stdout.readexactly(4)  # each list comes as a 4-digit hex length + "serial\tstate" lines
                size = int(head, 16)
                if size > MAX_FRAME:
                    raise ValueError("unexpected adb output")
                payload = (await read_frame(p.stdout, size)).decode("utf-8", "replace") if size else ""
                await self._update(parse_devices(payload))
        except asyncio.IncompleteReadError:
            pass  # adb server stopped (restart, another adb version): track again
        finally:
            if p.returncode is None:
                p.kill()
            await p.wait()

    async def _update(self, now: dict[str, str]) -> None:
        for serial, state in now.items():
            if self.devices.get(serial) != state:
                log.info("usb: phone %s %s", _short(serial), state)
        self.devices = now
        self.reversed &= {s for s, st in now.items() if st == "device"}
        for serial, state in now.items():
            if state != "device" or serial in self.reversed:
                continue
            rc, out = await self._adb("-s", serial, "reverse", f"tcp:{self.port}", f"tcp:{self.port}")
            if rc == 0:
                self.reversed.add(serial)
                log.info("usb: phone %s reaches this computer through the cable", _short(serial))
            else:
                log.warning("usb: adb reverse failed for %s: %s", _short(serial), out[:200])

    async def stop(self) -> None:
        if self._task:
            self._task.cancel()
            await asyncio.gather(self._task, return_exceptions=True)
        if self._proc and self._proc.returncode is None:
            self._proc.kill()


def _short(serial: str) -> str:
    """Serial numbers are device identifiers: log only the end."""
    return "…" + serial[-4:] if len(serial) > 4 else serial


_job = None


def _close_with_us(pid: int) -> None:
    """Put `adb track-devices` in a job that Windows closes with HUD, so it ends even when HUD is ended forcibly (Task
    Manager, a crash). Processes it starts (the adb server, which other tools share) break away from the job."""
    global _job
    if os.name != "nt":
        return
    try:
        import win32api
        import win32con
        import win32job

        if _job is None:
            job = win32job.CreateJobObject(None, "")
            info = win32job.QueryInformationJobObject(job, win32job.JobObjectExtendedLimitInformation)
            info["BasicLimitInformation"]["LimitFlags"] |= (
                win32job.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | win32job.JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK)
            win32job.SetInformationJobObject(job, win32job.JobObjectExtendedLimitInformation, info)
            _job = job  # the handle lives as long as HUD
        h = win32api.OpenProcess(win32con.PROCESS_SET_QUOTA | win32con.PROCESS_TERMINATE, False, pid)
        try:
            win32job.AssignProcessToJobObject(_job, h)
        finally:
            win32api.CloseHandle(h)
    except Exception as e:  # not fatal: a normal quit still stops it
        log.info("usb: could not tie adb to HUD (%s)", e)


_NO_WINDOW = 0x08000000 if os.name == "nt" else 0  # CREATE_NO_WINDOW: no console flashing from HUD.exe
