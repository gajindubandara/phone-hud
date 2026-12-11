"""Where HUD keeps its files, and this agent's id and name (ARCHITECTURE §2)."""

from __future__ import annotations

import json
import logging
import os
import socket
import uuid
from dataclasses import asdict, dataclass, field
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


MAX_GAMES = 100  # the user's own game list (exe names)


@dataclass
class Settings:
    id: str
    name: str
    wifi: bool = True  # False: listen on 127.0.0.1 only (USB) and send no beacon (SECURITY §9)
    usb: bool = True  # False: don't run adb (CONNECTION §3)
    games: list[str] = field(default_factory=list)  # exe names that count as games (providers/game.py)
    updates: bool = True  # look for a new HUD once a day (updates.py)
    skip_version: str = ""  # "Later" for this version: no banner or tray item until a newer one


def load() -> Settings:
    """Read settings.json, creating it (new id, computer name) on first start."""
    path = data_dir() / "settings.json"
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        games = raw.get("games", [])
        return Settings(id=str(raw["id"]), name=str(raw["name"]), wifi=raw.get("wifi", True) is not False,
                        usb=raw.get("usb", True) is not False, updates=raw.get("updates", True) is not False,
                        skip_version=str(raw.get("skip_version", ""))[:20],
                        games=[str(g) for g in games][:MAX_GAMES] if isinstance(games, list) else [])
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
