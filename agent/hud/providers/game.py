"""game topic (AGENT §2.6): is a game running in front, and which one. Home on the phone switches to Gaming while one
is (SCREENS-AND-WIDGETS §5).

Every 2 s, about 0.1 ms: the foreground window's process, and whether it is a game:
- the user's own list (settings.json `games`: exe names), or
- Windows' Game Bar knows it (HKCU\\System\\GameConfigStore\\Children: games Windows has seen, read every 10 min), or
- it lives in a game library folder (Steam, Epic, Xbox, GOG, …), or
- it runs fullscreen with Direct3D (SHQueryUserNotificationState) and is not a browser or video player.
While a game runs, its frame rate comes from RivaTuner (MSI Afterburner) when that runs (rtss.py), else `fps` is null.
Once found, the game stays "playing" while its process runs, even behind other windows (Alt+Tab to a chat), so
Home does not jump around. The process is held by a handle, so a reused process id can't be mistaken for it.
"""

from __future__ import annotations

import ctypes
import logging
import os
import time
from ctypes import wintypes
from typing import Any

log = logging.getLogger(__name__)

_user32 = ctypes.WinDLL("user32", use_last_error=True)
_kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
_shell32 = ctypes.WinDLL("shell32", use_last_error=True)

_user32.GetForegroundWindow.restype = wintypes.HWND
_user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
_user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
_kernel32.OpenProcess.restype = wintypes.HANDLE
_kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
_kernel32.QueryFullProcessImageNameW.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR,
                                                 ctypes.POINTER(wintypes.DWORD)]
_kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
_kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
_shell32.SHQueryUserNotificationState.argtypes = [ctypes.POINTER(ctypes.c_int)]

PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
SYNCHRONIZE = 0x00100000
WAIT_TIMEOUT = 0x102
QUNS_RUNNING_D3D_FULL_SCREEN = 3
STORE_REFRESH_S = 600

# Folders game launchers install into (lower case, with the separators around them).
LIBRARY_FOLDERS = ("\\steamapps\\common\\", "\\epic games\\", "\\xboxgames\\", "\\gog games\\", "\\gog galaxy\\games\\",
                   "\\riot games\\", "\\ea games\\", "\\ubisoft game launcher\\games\\", "\\battle.net\\games\\",
                   "\\windowsapps\\microsoft.minecraft")
# Never games, even fullscreen with Direct3D or in a library folder (launchers, browsers, players, Windows).
NOT_GAMES = frozenset({
    "steam.exe", "steamwebhelper.exe", "epicgameslauncher.exe", "galaxyclient.exe", "eadesktop.exe",
    "battle.net.exe", "riotclientservices.exe", "riotclientux.exe", "upc.exe", "ubisoftconnect.exe",
    "xboxpcapp.exe", "gamebar.exe", "explorer.exe", "msedge.exe", "chrome.exe", "firefox.exe", "brave.exe",
    "opera.exe", "vivaldi.exe", "vlc.exe", "mpc-hc64.exe", "mpv.exe", "potplayermini64.exe", "wmplayer.exe",
    "video.ui.exe", "applicationframehost.exe", "spotify.exe", "discord.exe", "obs64.exe", "hud.exe",
    "python.exe", "pythonw.exe", "code.exe", "devenv.exe", "powerpnt.exe", "teams.exe", "ms-teams.exe",
    "zoom.exe", "lockapp.exe", "searchhost.exe", "startmenuexperiencehost.exe", "shellexperiencehost.exe",
})


def foreground() -> tuple[int, str]:
    """(process id, window title) of the window in front; (0, "") when there is none."""
    hwnd = _user32.GetForegroundWindow()
    if not hwnd:
        return 0, ""
    pid = wintypes.DWORD()
    _user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    buf = ctypes.create_unicode_buffer(256)
    _user32.GetWindowTextW(hwnd, buf, 256)
    return pid.value, buf.value


def exe_path(handle) -> str:
    buf = ctypes.create_unicode_buffer(1024)
    size = wintypes.DWORD(1024)
    if not _kernel32.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
        return ""
    return buf.value


def d3d_fullscreen() -> bool:
    state = ctypes.c_int(0)
    return _shell32.SHQueryUserNotificationState(ctypes.byref(state)) == 0 and \
        state.value == QUNS_RUNNING_D3D_FULL_SCREEN


def game_bar_exes() -> frozenset[str]:
    """Full paths (lower case) of the games Windows' Game Bar has seen."""
    import winreg

    out: set[str] = set()
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"System\GameConfigStore\Children") as root:
            i = 0
            while True:
                try:
                    name = winreg.EnumKey(root, i)
                except OSError:
                    break
                i += 1
                try:
                    with winreg.OpenKey(root, name) as k:
                        path, _ = winreg.QueryValueEx(k, "MatchedExeFullPath")
                        if isinstance(path, str) and path:
                            out.add(path.lower())
                except OSError:
                    continue
    except OSError:
        pass
    return frozenset(out)


def is_game(path: str, own: frozenset[str], known: frozenset[str], fullscreen: bool) -> str | None:
    """Why `path` counts as a game ("list", "gamebar", "library", "fullscreen"), or None."""
    p = path.lower()
    exe = os.path.basename(p)
    if exe in own:
        return "list"  # the user's own list wins over NOT_GAMES
    if not exe or exe in NOT_GAMES or p.startswith(os.environ.get("SYSTEMROOT", "c:\\windows").lower()):
        return None
    if p in known:
        return "gamebar"
    if any(f in p for f in LIBRARY_FOLDERS):
        return "library"
    if fullscreen:
        return "fullscreen"
    return None


def game_name(title: str, path: str) -> str:
    """The window title ("Cyberpunk 2077"), or the exe's name without ".exe"."""
    t = " ".join(title.split())[:60]
    return t or os.path.splitext(os.path.basename(path))[0][:60]


# The user's list (settings.json `games`), read on first use; the editor replaces it when it is saved.
own_games: frozenset[str] | None = None


def set_own(games: list[str]) -> None:
    global own_games
    own_games = frozenset(g.lower() for g in games)


class GameSampler:
    wake: Any

    def __init__(self, own: list[str] | None = None):
        if own is not None:
            set_own(own)
        elif own_games is None:
            from .. import settings

            set_own(settings.load().games)
        self.known: frozenset[str] = frozenset()
        self.known_at = 0.0
        self.handle = None  # the game's process, while one runs
        self.pid = 0
        self.current: dict[str, Any] = {"active": False}
        self.rtss = None  # rtss.Reader, opened while a game runs

    def open(self) -> None:
        self.known = game_bar_exes()
        self.known_at = time.monotonic()

    def close(self) -> None:
        self._forget()
        if self.rtss:
            self.rtss.close()
            self.rtss = None

    def _forget(self) -> None:
        if self.handle:
            _kernel32.CloseHandle(self.handle)
        self.handle = None
        self.pid = 0
        self.current = {"active": False}

    def _alive(self) -> bool:
        return bool(self.handle) and _kernel32.WaitForSingleObject(self.handle, 0) == WAIT_TIMEOUT

    def sample(self) -> dict[str, Any]:
        if self.handle and not self._alive():
            log.info("game ended: %s", self.current.get("exe"))
            self._forget()
        if time.monotonic() - self.known_at > STORE_REFRESH_S:
            self.known = game_bar_exes()
            self.known_at = time.monotonic()
        pid, title = foreground()
        if pid and pid != self.pid and pid != os.getpid():
            h = _kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, False, pid)
            if h:
                path = exe_path(h)
                why = is_game(path, own_games or frozenset(), self.known, d3d_fullscreen()) if path else None
                if why:
                    self._forget()  # another game came to the front
                    self.handle, self.pid = h, pid
                    exe = os.path.basename(path)
                    self.current = {"active": True, "name": game_name(title, path), "exe": exe,
                                    "since": int(time.time()), "why": why}
                    log.info("game: %s (%s)", exe, why)
                else:
                    _kernel32.CloseHandle(h)
        if self.current.get("active"):
            if self.rtss is None:
                from .rtss import Reader

                self.rtss = Reader()
            fps = self.rtss.fps(self.pid)
            self.current["fps"] = round(fps) if fps and fps < 1000 else None
        elif self.rtss:  # no game: let go of RivaTuner's memory
            self.rtss.close()
            self.rtss = None
        return dict(self.current)
