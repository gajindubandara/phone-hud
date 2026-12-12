"""Updates (AGENT §6, SECURITY §8): is there a newer HUD on GitHub, and install it when the user asks.

- Each release carries `latest.json` (version, notes, the installer's and the APK's name, size and SHA-256) and
  `latest.json.sig`, an Ed25519 signature made with the release key that only the developer holds
  (scripts/release_sign.py). HUD believes a manifest only if the signature checks out with PUBLIC_KEY below, so a
  changed file on GitHub (or a taken-over account) can't make HUD run anything.
- Checked once a day (and when the settings page asks), if the user leaves "check for updates" on. Only these two
  small files are fetched; nothing about the user is sent.
- "Update" (a click on the settings page, never by itself): the installer is downloaded, its size and SHA-256 must
  match the signed manifest, then it runs quietly. It stops this HUD, installs, and starts the new one; settings,
  pairing and the firewall rules stay, so Windows asks nothing.
"""

from __future__ import annotations

import base64
import hashlib
import json
import logging
import re
import subprocess
import threading
import time
import urllib.request
from pathlib import Path
from typing import Any, Callable

from . import __version__, settings

log = logging.getLogger(__name__)

REPO = "gajindubandara/phone-hud"
LATEST = f"https://github.com/{REPO}/releases/latest/download/"
DOWNLOAD = f"https://github.com/{REPO}/releases/download/v{{version}}/{{name}}"
PUBLIC_KEY = "WhNCMhiTKw2OSkiX+ixaFGUtJJDqSq0J95DdEQ3cwJk="  # scripts/release_sign.py key
VERSION = re.compile(r"^\d{1,4}\.\d{1,4}\.\d{1,4}$")
SETUP_NAME = re.compile(r"^HUD-Setup-\d{1,4}\.\d{1,4}\.\d{1,4}\.exe$")
APK_NAME = re.compile(r"^HUD-\d{1,4}\.\d{1,4}\.\d{1,4}\.apk$")
MAX_MANIFEST = 64 * 1024
MAX_SETUP = 200 * 1024 * 1024
EVERY_S = 24 * 3600
FIRST_AFTER_S = 60


class UpdateError(Exception):
    pass


def version_tuple(v: str) -> tuple[int, ...]:
    return tuple(int(x) for x in v.split("."))


def newer(a: str, b: str) -> bool:
    """a is a later version than b."""
    return version_tuple(a) > version_tuple(b)


def verify(body: bytes, sig_b64: str, public_key: str = PUBLIC_KEY) -> dict[str, Any]:
    """The manifest, if the release key signed exactly these bytes; else UpdateError."""
    from cryptography.exceptions import InvalidSignature
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

    try:
        key = Ed25519PublicKey.from_public_bytes(base64.b64decode(public_key))
        key.verify(base64.b64decode(sig_b64.strip(), validate=True), body)
    except (InvalidSignature, ValueError):
        raise UpdateError("the update's signature is not right") from None
    doc = json.loads(body)
    files = doc.get("files") if isinstance(doc, dict) else None
    win = (files or {}).get("windows") or {}
    apk = (files or {}).get("android") or {}
    if (not VERSION.match(str(doc.get("version", ""))) or not SETUP_NAME.match(str(win.get("name", "")))
            or not APK_NAME.match(str(apk.get("name", "")))):
        raise UpdateError("the update's description is not right")
    for f in (win, apk):
        if not (isinstance(f.get("size"), int) and 0 < f["size"] <= MAX_SETUP
                and re.fullmatch(r"[0-9a-f]{64}", str(f.get("sha256", "")))):
            raise UpdateError("the update's description is not right")
    return doc


def _get(url: str, limit: int, timeout: float = 15) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": f"HUD/{__version__}"})
    with urllib.request.urlopen(req, timeout=timeout) as r:  # noqa: S310 (fixed https URLs)
        data = r.read(limit + 1)
    if len(data) > limit:
        raise UpdateError("the download is bigger than it should be")
    return data


class Updates:
    """The state the settings page and the tray show; check() and install() block (run them in a thread)."""

    def __init__(self, fetch: Callable[[str, int], bytes] = _get, public_key: str = PUBLIC_KEY,
                 current: str = __version__):
        self.fetch = fetch
        self.public_key = public_key
        self.current = current
        self.latest: dict[str, Any] | None = None
        self.status = "idle"  # idle, checking, downloading, installing, error
        self.error = ""
        self.checked = 0.0
        self.on_change: Callable[[], None] = lambda: None
        self._lock = threading.Lock()

    @property
    def available(self) -> bool:
        return bool(self.latest) and newer(self.latest["version"], self.current)

    def state(self, s: settings.Settings | None = None) -> dict[str, Any]:
        latest = self.latest if self.available else None
        return {
            "current": self.current,
            "available": latest is not None,
            "latest": {k: latest[k] for k in ("version", "date", "notes") if k in latest} if latest else None,
            "status": self.status, "error": self.error, "checked": int(self.checked),
            "auto": s.updates if s else True, "later": s.skip_version if s else "",
        }

    def _set(self, status: str, error: str = "") -> None:
        self.status, self.error = status, error
        try:
            self.on_change()
        except Exception:
            log.debug("update listener failed", exc_info=True)

    def check(self) -> bool:
        """Read the latest release's signed manifest. True when a newer version is out."""
        if not self._lock.acquire(blocking=False):
            return self.available
        try:
            self._set("checking")
            body = self.fetch(LATEST + "latest.json", MAX_MANIFEST)
            sig = self.fetch(LATEST + "latest.json.sig", 1024).decode("ascii", "replace")
            self.latest = verify(body, sig, self.public_key)
            self.checked = time.time()
            self._set("idle")
            if self.available:
                log.info("update available: %s", self.latest["version"])
            return self.available
        except Exception as e:
            msg = str(e) if isinstance(e, UpdateError) else f"could not reach GitHub ({type(e).__name__})"
            log.info("update check: %s", msg)
            self._set("error", msg)
            return False
        finally:
            self._lock.release()

    def download(self, folder: Path) -> Path:
        """The installer named in the signed manifest, checked against its size and SHA-256."""
        if not self.available:
            raise UpdateError("no newer version")
        f = self.latest["files"]["windows"]
        data = self.fetch(DOWNLOAD.format(version=self.latest["version"], name=f["name"]), MAX_SETUP)
        if len(data) != f["size"] or hashlib.sha256(data).hexdigest() != f["sha256"]:
            raise UpdateError("the downloaded installer doesn't match the signed release; not installed")
        folder.mkdir(parents=True, exist_ok=True)
        path = folder / f["name"]
        tmp = path.with_suffix(".part")
        tmp.write_bytes(data)
        tmp.replace(path)
        return path

    def install(self, run: Callable[[Path], None] | None = None) -> None:
        """Download, check and start the installer; it stops this HUD and starts the new one."""
        if not self._lock.acquire(blocking=False):
            return
        try:
            self._set("downloading")
            path = self.download(settings.log_dir() / "updates")
            log.info("installing update %s", self.latest["version"])
            self._set("installing")
            (run or _run_installer)(path)
        except Exception as e:
            msg = str(e) if isinstance(e, UpdateError) else f"download failed ({type(e).__name__})"
            log.warning("update: %s", msg)
            self._set("error", msg)
        finally:
            self._lock.release()


def _run_installer(path: Path) -> None:
    """Quietly, on its own (it outlives this HUD, which it stops): a progress window, no questions."""
    flags = subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP | subprocess.CREATE_BREAKAWAY_FROM_JOB
    log_file = path.with_suffix(".log")
    args = [str(path), "/SILENT", "/SUPPRESSMSGBOXES", "/NORESTART", f"/LOG={log_file}"]
    try:
        subprocess.Popen(args, creationflags=flags, close_fds=True, cwd=str(path.parent))
    except OSError:  # not allowed to leave the job: start it plainly
        subprocess.Popen(args, creationflags=flags & ~subprocess.CREATE_BREAKAWAY_FROM_JOB, close_fds=True,
                         cwd=str(path.parent))


UPDATES = Updates()


async def daily(get_settings: Callable[[], settings.Settings]) -> None:
    """Check a minute after start, then once a day, while the user leaves it on."""
    import asyncio

    await asyncio.sleep(FIRST_AFTER_S)
    while True:
        if get_settings().updates and time.time() - UPDATES.checked > EVERY_S - 60:
            from . import pool

            await pool.once(UPDATES.check)
        await asyncio.sleep(3600)


def cleanup() -> None:
    """Old downloaded installers (the update itself is done once this HUD runs)."""
    folder = settings.log_dir() / "updates"
    for p in folder.glob("HUD-Setup-*") if folder.exists() else []:
        try:
            p.unlink()
        except OSError:
            pass

