"""Open the screen editor in its own window: Edge's app mode (no address bar or tabs, its own taskbar entry with the
HUD icon). HUD only starts Edge, which runs as its own process while the window is open, so HUD's CPU and RAM don't
change. No Edge found → the default browser, as a normal tab.
"""

from __future__ import annotations

import logging
import os
import subprocess
import webbrowser
from pathlib import Path

log = logging.getLogger(__name__)

WINDOW_SIZE = "1400,900"


def find_edge() -> str | None:
    try:
        import winreg

        for root in (winreg.HKEY_CURRENT_USER, winreg.HKEY_LOCAL_MACHINE):
            try:
                with winreg.OpenKey(root, r"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe") as k:
                    path = winreg.QueryValue(k, None)
                    if path and Path(path).is_file():
                        return path
            except OSError:
                pass
    except ImportError:  # not Windows
        return None
    for base in (os.environ.get("ProgramFiles(x86)"), os.environ.get("ProgramFiles")):
        if base:
            p = Path(base) / "Microsoft" / "Edge" / "Application" / "msedge.exe"
            if p.is_file():
                return str(p)
    return None


def open_editor(url: str) -> None:
    edge = find_edge()
    if edge:
        try:
            subprocess.Popen([edge, f"--app={url}", f"--window-size={WINDOW_SIZE}"],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        except OSError as e:
            log.info("could not start Edge (%s); opening the browser", e)
    webbrowser.open(url)
