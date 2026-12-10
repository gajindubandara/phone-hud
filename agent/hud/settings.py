"""Where HUD keeps its files, and this agent's id and name (ARCHITECTURE §2)."""

from __future__ import annotations

import json
import logging
import os
import socket
import uuid
from dataclasses import asdict, dataclass
from pathlib import Path

log = logging.getLogger(__name__)


def data_dir() -> Path:
    """%APPDATA%\\HUD (settings, layout). HUD_HOME overrides it, for tests."""
    base = os.environ.get("HUD_HOME") or os.path.join(os.environ.get("APPDATA", "."), "HUD")
    return Path(base)


def log_dir() -> Path:
    """%LOCALAPPDATA%\\HUD (log). HUD_HOME overrides it, for tests."""
    base = os.environ.get("HUD_HOME") or os.path.join(os.environ.get("LOCALAPPDATA", "."), "HUD")
    return Path(base)


@dataclass
class Settings:
    id: str
    name: str
    wifi: bool = True  # False: listen on 127.0.0.1 only (USB) and send no beacon (SECURITY §9)
    usb: bool = True  # False: don't run adb (CONNECTION §3)


def load() -> Settings:
    """Read settings.json, creating it (new id, computer name) on first start."""
    path = data_dir() / "settings.json"
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        return Settings(id=str(raw["id"]), name=str(raw["name"]), wifi=raw.get("wifi", True) is not False,
                        usb=raw.get("usb", True) is not False)
    except FileNotFoundError:
        pass
    except (ValueError, KeyError, TypeError) as e:
        log.warning("settings.json unreadable (%s); creating a new one", e)
    s = Settings(id=uuid.uuid4().hex, name=socket.gethostname())
    save(s)
    return s


def save(s: Settings) -> None:
    path = data_dir() / "settings.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(asdict(s), indent=2), encoding="utf-8")
    os.replace(tmp, path)
