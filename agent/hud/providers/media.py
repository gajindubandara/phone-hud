"""media topic, album pictures and media controls (AGENT §2.3), through Windows' media session API.

Event-driven: Windows tells us when the session, the song, the play state or the timeline changes; those
callbacks only mark what changed and wake the topic. A reading between events is pure Python (the position is
worked out from the last timeline update and the clock), so polling the cached state every second costs nothing.
"""

from __future__ import annotations

import asyncio
import hashlib
import io
import logging
import time
from collections import OrderedDict
from typing import Any

log = logging.getLogger(__name__)

ART_MAX_PX = 300  # PERFORMANCE §2: album pictures resized to ≤ 300 px
ART_KEEP = 4  # pictures kept in memory (the current song and a few before it)
ART_RECHECK_S = (2.0, 5.0, 10.0, 20.0)  # a new song's picture is read again then (web players send it late)
GRACE_S = 3.0  # how long a playing app may vanish before the phone switches to another session

_PLAYING = 4  # GlobalSystemMediaTransportControlsSessionPlaybackStatus.PLAYING

# Album pictures by id, newest last. Read by GET /api/media/art.
ART: OrderedDict[str, bytes] = OrderedDict()

_APP_NAMES = {"spotify": "Spotify", "msedge": "Edge", "chrome": "Chrome", "firefox": "Firefox", "vlc": "VLC",
              "msteams": "Teams", "zunemusic": "Media Player", "microsoft.zunemusic": "Media Player"}


_shortcut_names: dict[str, str | None] = {}


def shortcut_name(aumid: str) -> str | None:
    """The Start Menu shortcut name for an app id, e.g. 'Chrome._crx_pjib…' → 'Spotify' (installed web apps report
    the browser's id plus an app code). Shortcuts store the id as UTF-16 text, so a plain byte search finds it:
    no shell/COM libraries (they cost ~4 MB). Blocking file reads: run in the pool. Cached per id."""
    if aumid in _shortcut_names:
        return _shortcut_names[aumid]
    import glob
    import os

    needle = aumid.encode("utf-16-le")
    name = None
    for var in ("APPDATA", "PROGRAMDATA"):
        root = os.path.join(os.environ.get(var, ""), "Microsoft", "Windows", "Start Menu", "Programs")
        for lnk in glob.glob(os.path.join(root, "**", "*.lnk"), recursive=True):
            try:
                if os.path.getsize(lnk) < 256 * 1024:
                    with open(lnk, "rb") as f:
                        if needle in f.read():
                            name = os.path.splitext(os.path.basename(lnk))[0]
                            break
            except OSError:
                continue
        if name:
            break
    _shortcut_names[aumid] = name
    return name


def app_name(aumid: str) -> str:
    """'Spotify.exe' → 'Spotify'; 'MSTeams_8wekyb3d8bbwe!MSTeams' → 'Teams'. Web apps: see shortcut_name()."""
    if "_crx_" in aumid:
        named = _shortcut_names.get(aumid)
        if named:
            return named
        aumid = aumid.split(".")[0]  # 'Chrome._crx_…' → 'Chrome' until the shortcut is found
    n = aumid.split("!")[-1].rsplit("\\", 1)[-1]
    if n.lower().endswith(".exe"):
        n = n[:-4]
    n = n.split("_")[0]
    return _APP_NAMES.get(n.lower(), n)


_last_playing: str | None = None  # app id of the session last seen playing


def pick(mgr):
    """The session to show and control. Windows' own "current session" is whichever app touched the media keys
    last: e.g. Teams keeps a paused session that often wins over Spotify. So: a playing session (Windows' choice
    first), else the one last seen playing, else Windows' choice."""
    global _last_playing
    sessions = list(mgr.get_sessions())
    current = mgr.get_current_session()
    playing = [x for x in sessions if x.get_playback_info().playback_status == _PLAYING]
    if playing:
        cur_id = current.source_app_user_model_id if current is not None else None
        chosen = next((x for x in playing if x.source_app_user_model_id == cur_id), playing[0])
        _last_playing = chosen.source_app_user_model_id
        return chosen
    for x in sessions:
        if x.source_app_user_model_id == _last_playing:
            return x
    # Nothing seen playing yet (e.g. HUD just started, music paused): prefer a real player, one that can skip
    # tracks, over placeholders like Teams' call session.
    def is_player(x) -> bool:
        c = x.get_playback_info().controls
        return c.is_next_enabled or c.is_previous_enabled

    if current is not None and is_player(current):
        return current
    return next((x for x in sessions if is_player(x)), current)


async def _manager():
    from winrt.windows.media.control import GlobalSystemMediaTransportControlsSessionManager as M

    return await M.request_async()


async def _read_art(thumb) -> bytes | None:
    """The session's thumbnail → JPEG ≤ 300 px."""
    from winrt.windows.storage.streams import Buffer, InputStreamOptions

    stream = await thumb.open_read_async()
    try:
        size = min(stream.size, 8 * 1024 * 1024)
        buf = Buffer(size)
        await stream.read_async(buf, size, InputStreamOptions.READ_AHEAD)
        raw = bytes(buf)
    finally:
        stream.close()
    if not raw:
        return None
    from PIL import Image

    img = Image.open(io.BytesIO(raw))
    img.thumbnail((ART_MAX_PX, ART_MAX_PX))
    out = io.BytesIO()
    img.convert("RGB").save(out, "JPEG", quality=85)
    return out.getvalue()


class MediaSampler:
    wake: Any
    recheck_at: list[float] = []  # when to read the song's picture again (see _load_props)

    async def open(self) -> None:
        self.mgr = await _manager()
        self.session = None
        self.tokens: list[tuple[Any, str, Any]] = []
        self.session_dirty = True
        self.props_dirty = True
        self.props: dict[str, Any] = {}
        self.art_id: str | None = None
        self.recheck_at = []
        self.shown: dict[str, Any] | None = None  # the last reading sent
        self.playing_seen = 0.0  # when a session was last seen playing
        self.watch: list[tuple[Any, str, Any]] = []  # play/pause listeners on every session
        self.mgr_tokens = [
            ("current_session_changed", self.mgr.add_current_session_changed(self._on_session)),
            ("sessions_changed", self.mgr.add_sessions_changed(self._on_session)),
        ]

    # Windows calls these on its own threads: only flag and wake.
    def _on_session(self, *_):
        self.session_dirty = True
        self.wake()

    def _on_props(self, *_):
        self.props_dirty = True
        self.wake()

    def _on_change(self, *_):
        self.wake()

    @staticmethod
    def _remove(tokens: list[tuple[Any, str, Any]]) -> None:
        for obj, name, tok in tokens:
            try:
                getattr(obj, f"remove_{name}")(tok)
            except Exception:
                pass

    def _detach(self) -> None:
        self._remove(self.tokens)
        self._remove(self.watch)
        self.tokens, self.watch = [], []

    def _attach(self) -> None:
        """Choose the session again (pick) and listen: play/pause on every session (another app may start
        playing), song and timeline on the chosen one."""
        before = self.session.source_app_user_model_id if self.session is not None else None
        self._detach()
        self.watch = [(x, "playback_info_changed", x.add_playback_info_changed(self._on_session))
                      for x in self.mgr.get_sessions()]
        self.session = pick(self.mgr)
        if self.session is not None:
            s = self.session
            self.tokens = [
                (s, "media_properties_changed", s.add_media_properties_changed(self._on_props)),
                (s, "timeline_properties_changed", s.add_timeline_properties_changed(self._on_change)),
            ]
        now = self.session.source_app_user_model_id if self.session is not None else None
        if now != before:
            self.props_dirty = True

    async def _load_props(self) -> None:
        """The song and its picture. The picture is read again on every change and kept by its own hash, not the
        song's: Chrome (Spotify and other web players) first gives its own logo and the cover a moment later, under
        the same title. A song that just changed is read again at ART_RECHECK_S, as Chrome sends no event when the
        cover arrives."""
        self.props_dirty = False
        p = await self.session.try_get_media_properties_async()
        title, artist, album = p.title or "", p.artist or "", p.album_title or ""
        song = {"title": title, "artist": artist, "album": album}
        same_song = song == self.props
        if not same_song:
            now = time.monotonic()
            self.recheck_at = [now + t for t in ART_RECHECK_S]
        self.props = song
        art_id = None
        if p.thumbnail is not None:
            try:
                data = await _read_art(p.thumbnail)
            except Exception as e:
                log.info("album picture unavailable: %s", e)
                data = None
            if data:
                art_id = hashlib.sha1(data).hexdigest()[:16]
                if art_id not in ART:
                    ART[art_id] = data
                    while len(ART) > ART_KEEP:
                        ART.popitem(last=False)
                else:
                    ART.move_to_end(art_id)
        if same_song and art_id and art_id != self.art_id:
            self.recheck_at = []  # the cover came: no more checks for this song
        self.art_id = art_id

    async def sample(self) -> dict[str, Any]:
        """The reading, held for up to GRACE_S while a playing app's session briefly drops out: e.g. Chrome removes
        a web app's (Spotify PWA) session for under a second while the song changes, which would otherwise flash
        another session (Teams) on the phone."""
        if self.recheck_at and time.monotonic() >= self.recheck_at[0]:
            self.recheck_at.pop(0)
            self.props_dirty = True
        out = await self._read()
        now = time.monotonic()
        prev = self.shown
        if prev is not None and prev.get("playing") and not out.get("playing") and (
                not out.get("active") or out.get("app") != prev.get("app")):
            if now - self.playing_seen < GRACE_S:
                self.session_dirty = True  # choose again at the next reading
                return prev
        if out.get("playing"):
            self.playing_seen = now
        self.shown = out
        return out

    async def _read(self) -> dict[str, Any]:
        if self.session_dirty:
            self.session_dirty = False
            self._attach()
            aumid = self.session.source_app_user_model_id if self.session else ""
            if aumid and "_crx_" in aumid and aumid not in _shortcut_names:
                from .. import pool

                await pool.run(shortcut_name, aumid)
        if self.session is None:
            return {"active": False}
        if self.props_dirty:
            try:
                await self._load_props()
            except Exception as e:  # the session may have just gone away
                log.info("media properties unavailable: %s", e)
                self.session_dirty = True
                return {"active": False}
        s = self.session
        info = s.get_playback_info()
        tl = s.get_timeline_properties()
        playing = info.playback_status == _PLAYING
        duration = tl.end_time.total_seconds() - tl.start_time.total_seconds()
        position = tl.position.total_seconds()
        if playing and duration > 0:
            # The app updates its timeline only now and then: move on from the last update by the clock.
            since = time.time() - tl.last_updated_time.timestamp()
            if 0 < since < 24 * 3600:
                position += since * (info.playback_rate or 1.0)
        c = info.controls
        return {
            "active": True,
            "app": app_name(s.source_app_user_model_id or ""),
            **self.props,
            "artId": self.art_id,
            "playing": playing,
            "position": round(min(max(position, 0), duration)) if duration > 0 else None,
            "duration": round(duration) if duration > 0 else None,
            "can": {"play": c.is_play_enabled, "pause": c.is_pause_enabled, "next": c.is_next_enabled,
                    "previous": c.is_previous_enabled, "seek": c.is_playback_position_enabled},
        }

    async def close(self) -> None:
        self._detach()
        self._remove([(self.mgr, name, tok) for name, tok in self.mgr_tokens])
        self.mgr = self.session = None


# --- controls (work whether or not the media topic is running) ------------------------------------------------

ACTIONS = ("play", "pause", "toggle", "next", "previous")


async def control(action: str) -> bool:
    """True if the app accepted it. False when there's no session or the app refused. Goes to the same session the
    media topic shows (pick)."""
    session = pick(await asyncio.wait_for(_manager(), 5))
    if session is None:
        return False
    op = {
        "play": session.try_play_async,
        "pause": session.try_pause_async,
        "toggle": session.try_toggle_play_pause_async,
        "next": session.try_skip_next_async,
        "previous": session.try_skip_previous_async,
    }[action]
    return bool(await asyncio.wait_for(op(), 5))


async def seek(position: float) -> bool:
    session = pick(await asyncio.wait_for(_manager(), 5))
    if session is None:
        return False
    tl = session.get_timeline_properties()
    ticks = int((tl.start_time.total_seconds() + position) * 10_000_000)  # 100 ns units
    return bool(await asyncio.wait_for(session.try_change_playback_position_async(ticks), 5))
