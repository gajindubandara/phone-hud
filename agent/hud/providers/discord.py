"""Discord voice (AGENT §2.8, SECURITY §6): the voice channel you are in, who talks, and mute / deafen / leave.

Through Discord's local RPC: the Discord app on this computer listens on the named pipe `discord-ipc-N`. Voice
needs the scopes rpc, rpc.voice.read and rpc.voice.write, which Discord gives only to approved apps, their owner and
up to 50 testers; so each person makes their **own** Discord application once (SETUP) and enters its id and secret
in the editor. "Connect" then asks Discord (a pop-up in the Discord app) and swaps the answer for a token at
discord.com. The secret and the tokens are sealed with Windows' DPAPI for this user (discord.bin) and never leave
the computer; the phone only gets names and states.

One worker thread owns the pipe while the topic runs. It looks for frames every 150 ms (PeekNamedPipe: a cheap
call, no read is ever left waiting, so writes from the same thread never block) and wakes the hub on each change.
"""

from __future__ import annotations

import json
import logging
import re
import struct
import threading
import time
import urllib.parse
import urllib.request
import uuid
from collections import OrderedDict
from concurrent.futures import Future
from typing import Any, Callable

from .. import settings

log = logging.getLogger(__name__)

PIPE = r"\\.\pipe\discord-ipc-{}"
SCOPES = ["rpc", "rpc.voice.read", "rpc.voice.write"]
REDIRECT = "http://127.0.0.1"  # must be one of the app's Redirects in Discord's developer portal (SETUP)
TOKEN_URL = "https://discord.com/api/oauth2/token"
HANDSHAKE, FRAME, CLOSE, PING, PONG = range(5)
MAX_FRAME = 1024 * 1024  # a bigger frame means something is wrong: drop the connection
MAX_PEOPLE = 25
POLL_S = 0.15
RETRY_S = 10.0  # Discord not running, or no set-up yet: look again this often
AUTHORIZE_S = 120.0  # how long the user has to answer Discord's pop-up
AVATAR_URL = "https://cdn.discordapp.com/avatars/{}/{}.png?size=64"
AVATAR_HASH = re.compile(r"^(a_)?[0-9a-f]{32}$")
USER_ID = re.compile(r"^\d{15,22}$")
MAX_AVATAR = 256 * 1024
AVATARS_KEPT = 40  # in memory, about 3–8 KB each


class DiscordError(Exception):
    pass


# --- the sealed credentials (DPAPI) -------------------------------------------------------------------------------


def _path():
    return settings.data_dir() / "discord.bin"


def load_creds() -> dict[str, Any]:
    """{clientId, secret, access, refresh, expires, user} or {} when not set up."""
    try:
        blob = _path().read_bytes()
    except FileNotFoundError:
        return {}
    try:
        import win32crypt

        data = win32crypt.CryptUnprotectData(blob, None, None, None, 0)[1]
        out = json.loads(data)
        return out if isinstance(out, dict) else {}
    except Exception as e:  # another user's file, or damaged: start over
        log.warning("discord.bin unreadable (%s)", type(e).__name__)
        return {}


def save_creds(creds: dict[str, Any]) -> None:
    import win32crypt

    p = _path()
    p.parent.mkdir(parents=True, exist_ok=True)
    blob = win32crypt.CryptProtectData(json.dumps(creds).encode(), "HUD Discord", None, None, None, 0)
    tmp = p.with_suffix(".tmp")
    tmp.write_bytes(blob)
    tmp.replace(p)


def forget_creds() -> None:
    _path().unlink(missing_ok=True)


def _token(form: dict[str, str]) -> dict[str, Any]:
    """POST to Discord's token endpoint (the only request HUD makes to Discord's servers)."""
    body = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(TOKEN_URL, data=body, method="POST",
                                 headers={"Content-Type": "application/x-www-form-urlencoded",
                                          "User-Agent": "HUD (local desk panel)"})
    try:
        with urllib.request.urlopen(req, timeout=10) as r:  # noqa: S310 (fixed https URL)
            data = json.loads(r.read(64 * 1024))
    except urllib.error.HTTPError as e:
        raise DiscordError(f"Discord refused the token request ({e.code})") from None
    if not isinstance(data, dict) or not data.get("access_token"):
        raise DiscordError("Discord sent no token")
    return data


def _store_token(creds: dict[str, Any], data: dict[str, Any]) -> dict[str, Any]:
    creds = dict(creds)
    creds["access"] = str(data["access_token"])
    creds["refresh"] = str(data.get("refresh_token") or creds.get("refresh") or "")
    creds["expires"] = int(time.time()) + int(data.get("expires_in") or 604800)
    return creds


def refresh_token(creds: dict[str, Any]) -> dict[str, Any]:
    data = _token({"grant_type": "refresh_token", "refresh_token": creds["refresh"],
                   "client_id": creds["clientId"], "client_secret": creds["secret"]})
    creds = _store_token(creds, data)
    save_creds(creds)
    return creds


# --- the pipe -----------------------------------------------------------------------------------------------------


class Pipe:
    """One connection to Discord's pipe. Not thread-safe: one thread uses it."""

    def __init__(self):
        import pywintypes
        import win32file

        self.handle = None
        for n in range(10):
            try:
                self.handle = win32file.CreateFile(PIPE.format(n), win32file.GENERIC_READ | win32file.GENERIC_WRITE,
                                                   0, None, win32file.OPEN_EXISTING, 0, None)
                break
            except pywintypes.error:
                continue
        if self.handle is None:
            raise DiscordError("Discord is not running")
        self.buf = b""

    def send(self, op: int, obj: dict[str, Any]) -> None:
        import win32file

        data = json.dumps(obj).encode()
        win32file.WriteFile(self.handle, struct.pack("<II", op, len(data)) + data)

    def poll(self) -> list[tuple[int, Any]]:
        """The frames that have arrived; never waits."""
        import win32file
        import win32pipe

        avail = win32pipe.PeekNamedPipe(self.handle, 0)[1]
        if avail:
            self.buf += win32file.ReadFile(self.handle, min(avail, 256 * 1024))[1]
        return parse_frames(self)

    def close(self) -> None:
        if self.handle is not None:
            try:
                self.handle.Close()
            except Exception:
                pass
            self.handle = None


def parse_frames(p) -> list[tuple[int, Any]]:
    """Cut whole frames (op, length, JSON) off p.buf."""
    out = []
    while len(p.buf) >= 8:
        op, n = struct.unpack_from("<II", p.buf)
        if n > MAX_FRAME:
            raise DiscordError("frame too big")
        if len(p.buf) < 8 + n:
            break
        raw, p.buf = p.buf[8:8 + n], p.buf[8 + n:]
        try:
            out.append((op, json.loads(raw)))
        except ValueError:
            raise DiscordError("bad frame") from None
    return out


def wait_reply(pipe, nonce: str, timeout: float, on_other: Callable[[int, Any], None] | None = None) -> Any:
    """Poll until the answer with this nonce arrives (for the few calls made before the event loop runs)."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        for op, msg in pipe.poll():
            if op == CLOSE:
                raise DiscordError(_close_text(msg))
            if op == PING:
                pipe.send(PONG, msg)
            elif isinstance(msg, dict) and msg.get("nonce") == nonce:
                if msg.get("evt") == "ERROR":
                    raise DiscordError(str((msg.get("data") or {}).get("message", "error"))[:200])
                return msg.get("data")
            elif on_other:
                on_other(op, msg)
        time.sleep(0.05)
    raise DiscordError("Discord did not answer")


def _close_text(msg: Any) -> str:
    if isinstance(msg, dict):
        return f"Discord closed the connection: {str(msg.get('message', ''))[:120]} ({msg.get('code')})"
    return "Discord closed the connection"


def call(pipe, cmd: str, args: dict[str, Any] | None = None, timeout: float = 10.0, **kw) -> Any:
    nonce = uuid.uuid4().hex
    pipe.send(FRAME, {"cmd": cmd, "args": args or {}, "nonce": nonce})
    return wait_reply(pipe, nonce, timeout, **kw)


def handshake(pipe, client_id: str) -> None:
    pipe.send(HANDSHAKE, {"v": 1, "client_id": client_id})
    end = time.monotonic() + 10
    while time.monotonic() < end:
        for op, msg in pipe.poll():
            if op == CLOSE:
                raise DiscordError(_close_text(msg))
            if isinstance(msg, dict) and msg.get("evt") == "READY":
                return
        time.sleep(0.05)
    raise DiscordError("Discord did not answer")


def authorize(client_id: str, secret: str, pipe_factory=Pipe, token=_token) -> dict[str, Any]:
    """The editor's Connect: Discord asks the user; the code is swapped for tokens, saved sealed. Blocks up to
    AUTHORIZE_S. Returns {user}."""
    pipe = pipe_factory()
    try:
        handshake(pipe, client_id)
        data = call(pipe, "AUTHORIZE", {"client_id": client_id, "scopes": SCOPES}, timeout=AUTHORIZE_S)
        code = (data or {}).get("code")
        if not code:
            raise DiscordError("Discord sent no code")
        tok = token({"grant_type": "authorization_code", "code": code, "redirect_uri": REDIRECT,
                     "client_id": client_id, "client_secret": secret})
        creds = _store_token({"clientId": client_id, "secret": secret}, tok)
        who = call(pipe, "AUTHENTICATE", {"access_token": creds["access"]})
        creds["user"] = user_name((who or {}).get("user") or {})
        save_creds(creds)
        return {"user": creds["user"]}
    finally:
        pipe.close()


def user_name(u: dict[str, Any], nick: str | None = None) -> str:
    name = nick or u.get("global_name") or u.get("username") or "?"
    return str(name).strip()[:32] or "?"


# --- the voice state ----------------------------------------------------------------------------------------------


class Voice:
    """The connection's state and the event handling; the pipe is passed in, so tests can use a fake Discord."""

    def __init__(self, pipe, changed: Callable[[], None] = lambda: None):
        self.pipe = pipe
        self.changed = changed
        self.replies: dict[str, Callable[[Any, str | None], None]] = {}
        self.channel_id: str | None = None
        self.guild_id: str | None = None
        self.last_id: str | None = None  # the channel left last, for the phone's Reconnect
        self.guilds: dict[str, str] = {}
        self.me = ""
        self.state: dict[str, Any] = {"state": "idle", "mute": False, "deaf": False}
        self.people: dict[str, dict[str, Any]] = {}

    # -- sending
    def send(self, cmd: str, args: dict[str, Any] | None = None, evt: str | None = None,
             then: Callable[[Any, str | None], None] | None = None) -> None:
        nonce = uuid.uuid4().hex
        msg: dict[str, Any] = {"cmd": cmd, "args": args or {}, "nonce": nonce}
        if evt:
            msg["evt"] = evt
        if then:
            self.replies[nonce] = then
        self.pipe.send(FRAME, msg)

    def start(self, me: str) -> None:
        """After AUTHENTICATE: listen for the channel, the settings and the connection; read where we are."""
        self.me = me
        for evt in ("VOICE_CHANNEL_SELECT", "VOICE_SETTINGS_UPDATE", "VOICE_CONNECTION_STATUS"):
            self.send("SUBSCRIBE", evt=evt)
        self.send("GET_VOICE_SETTINGS", then=lambda d, err: d and self._settings(d))
        self.send("GET_SELECTED_VOICE_CHANNEL", then=lambda d, err: self._channel(d))

    # -- receiving
    def handle(self, op: int, msg: Any) -> None:
        if op == PING:
            self.pipe.send(PONG, msg)
            return
        if op == CLOSE:
            raise DiscordError(_close_text(msg))
        if not isinstance(msg, dict):
            return
        nonce = msg.get("nonce")
        if nonce and nonce in self.replies:
            then = self.replies.pop(nonce)
            data = msg.get("data")
            err = str((data or {}).get("message", "error"))[:200] if msg.get("evt") == "ERROR" else None
            then(None if err else data, err)
            return
        if msg.get("cmd") != "DISPATCH":
            return
        evt, data = msg.get("evt"), msg.get("data") or {}
        if not isinstance(data, dict):
            return
        if evt == "VOICE_CHANNEL_SELECT":
            if data.get("channel_id") != self.channel_id:
                self.send("GET_SELECTED_VOICE_CHANNEL", then=lambda d, err: self._channel(d))
        elif evt == "VOICE_SETTINGS_UPDATE":
            self._settings(data)
        elif evt == "VOICE_CONNECTION_STATUS":
            st = str(data.get("state", ""))[:30]
            ping = data.get("last_ping") or data.get("average_ping")
            self._set(link=st, ping=round(ping) if isinstance(ping, (int, float)) and 0 <= ping < 10000 else None)
        elif evt in ("VOICE_STATE_CREATE", "VOICE_STATE_UPDATE"):
            self._person(data)
        elif evt == "VOICE_STATE_DELETE":
            uid = str((data.get("user") or {}).get("id", ""))
            if self.people.pop(uid, None) is not None:
                self._publish()
        elif evt in ("SPEAKING_START", "SPEAKING_STOP"):
            p = self.people.get(str(data.get("user_id", "")))
            on = evt == "SPEAKING_START"
            if p is not None and p["speaking"] != on:
                p["speaking"] = on
                self._publish()

    def _settings(self, d: dict[str, Any]) -> None:
        upd = {k: bool(d[k]) for k in ("mute", "deaf") if k in d}
        if upd:
            self._set(**upd)

    def _channel(self, ch: Any) -> None:
        """A new voice channel (or none): swap the per-channel subscriptions and read who is there."""
        old = self.channel_id
        if old:
            for evt in CHANNEL_EVENTS:
                self.send("UNSUBSCRIBE", {"channel_id": old}, evt=evt)
        self.people = {}
        if not isinstance(ch, dict) or not ch.get("id"):
            if old:
                self.last_id = old
            self.channel_id = self.guild_id = None
            self.state.update(state="idle", link="", ping=None, rejoin=bool(self.last_id))
            self._publish()
            return
        self.channel_id = str(ch["id"])
        self.guild_id = str(ch["guild_id"]) if ch.get("guild_id") else None
        for evt in CHANNEL_EVENTS:
            self.send("SUBSCRIBE", {"channel_id": self.channel_id}, evt=evt)
        for vs in (ch.get("voice_states") or [])[:MAX_PEOPLE]:
            if isinstance(vs, dict):
                self._person(vs, publish=False)
        guild = self.guilds.get(self.guild_id or "", "") if self.guild_id else "Call"
        self.state.update(state="voice", channel=str(ch.get("name") or "")[:40], guild=guild, rejoin=False)
        if self.guild_id and self.guild_id not in self.guilds:
            gid = self.guild_id
            self.send("GET_GUILD", {"guild_id": gid}, then=lambda d, err: self._guild(gid, d))
        self._publish()

    def _guild(self, gid: str, d: Any) -> None:
        name = str((d or {}).get("name") or "")[:40]
        self.guilds[gid] = name
        if gid == self.guild_id:
            self._set(guild=name)

    def _person(self, vs: dict[str, Any], publish: bool = True) -> None:
        u = vs.get("user") or {}
        uid = str(u.get("id", ""))
        if not uid:
            return
        st = vs.get("voice_state") or {}
        old = self.people.get(uid)
        if old is None and len(self.people) >= MAX_PEOPLE:
            return
        av = u.get("avatar")
        self.people[uid] = {
            "id": uid, "name": user_name(u, vs.get("nick")), "me": uid == self.me,
            "avatar": av if isinstance(av, str) and AVATAR_HASH.match(av) and USER_ID.match(uid) else None,
            "speaking": bool(old and old["speaking"]),
            "mute": bool(st.get("mute") or st.get("self_mute") or st.get("suppress")),
            "deaf": bool(st.get("deaf") or st.get("self_deaf")),
        }
        if publish:
            self._publish()

    def _set(self, **kw) -> None:
        if any(self.state.get(k) != v for k, v in kw.items()):
            self.state.update(kw)
            self.changed()

    def _publish(self) -> None:
        self.changed()

    def snapshot(self) -> dict[str, Any]:
        people = sorted(self.people.values(), key=lambda p: not p["me"])  # you first, then in joining order
        out = dict(self.state)
        out["people"] = [dict(p) for p in people] if out.get("state") == "voice" else []
        return out


CHANNEL_EVENTS = ("VOICE_STATE_CREATE", "VOICE_STATE_UPDATE", "VOICE_STATE_DELETE", "SPEAKING_START",
                  "SPEAKING_STOP")


# --- the worker ---------------------------------------------------------------------------------------------------


class Worker:
    """The thread that keeps the pipe while the topic runs, and runs the phone's commands."""

    def __init__(self, changed: Callable[[], None]):
        self.changed = changed
        self.stop = threading.Event()
        self.kick = threading.Event()  # set by the editor after a new set-up: try at once
        self.voice: Voice | None = None
        self.status: dict[str, Any] = {"state": "off"}
        self.todo: list[tuple[str, dict[str, Any], Future]] = []
        self.lock = threading.Lock()
        self.thread = threading.Thread(target=self._run, name="hud-discord", daemon=True)

    def snapshot(self) -> dict[str, Any]:
        v = self.voice
        return v.snapshot() if v is not None else dict(self.status)

    def command(self, cmd: str, args: dict[str, Any]) -> Future:
        f: Future = Future()
        with self.lock:
            if self.voice is None:
                f.set_exception(DiscordError("not connected to Discord"))
            elif cmd == "REJOIN":
                if self.voice.last_id is None:
                    f.set_exception(DiscordError("no channel to go back to"))
                else:
                    self.todo.append(("SELECT_VOICE_CHANNEL", {"channel_id": self.voice.last_id}, f))
            else:
                self.todo.append((cmd, args, f))
        return f

    def _set_status(self, state: str, detail: str = "") -> None:
        new = {"state": state, "detail": detail} if detail else {"state": state}
        if new != self.status or self.voice is not None:
            self.voice = None
            self.status = new
            self.changed()

    def _run(self) -> None:
        while not self.stop.is_set():
            wait = RETRY_S
            creds = load_creds()
            if not creds.get("access"):
                self._set_status("setup")
            else:
                try:
                    self._session(creds)
                except DiscordError as e:
                    self._set_status("closed", str(e))
                except Exception as e:  # pipe broken (Discord quit) and the like
                    log.info("discord: %s", e)
                    self._set_status("closed", "Discord is not running")
                    wait = 3.0
            self.kick.wait(wait)
            self.kick.clear()

    def _session(self, creds: dict[str, Any]) -> None:
        pipe = Pipe()
        try:
            handshake(pipe, creds["clientId"])
            if creds.get("expires", 0) - time.time() < 86400 and creds.get("refresh"):
                creds = refresh_token(creds)
            try:
                who = call(pipe, "AUTHENTICATE", {"access_token": creds["access"]})
            except DiscordError:
                if not creds.get("refresh"):
                    raise
                creds = refresh_token(creds)  # the token may have been revoked or expired early
                who = call(pipe, "AUTHENTICATE", {"access_token": creds["access"]})
            me = str(((who or {}).get("user") or {}).get("id", ""))
            voice = Voice(pipe, self.changed)
            voice.start(me)
            with self.lock:
                self.voice = voice
            log.info("discord connected")
            self.changed()
            while not self.stop.is_set():
                with self.lock:
                    todo, self.todo = self.todo, []
                for cmd, args, f in todo:
                    voice.send(cmd, args, then=lambda d, err, f=f: f.set_exception(DiscordError(err)) if err
                               else f.set_result(d))
                for op, msg in pipe.poll():
                    voice.handle(op, msg)
                self.stop.wait(POLL_S)
        finally:
            with self.lock:
                for _, _, f in self.todo:
                    f.set_exception(DiscordError("not connected to Discord"))
                self.todo = []
                for then in (self.voice.replies.values() if self.voice else []):
                    try:
                        then(None, "not connected to Discord")
                    except Exception:
                        pass
                self.voice = None
            pipe.close()


# --- profile pictures ---------------------------------------------------------------------------------------------

_avatars: OrderedDict[str, bytes] = OrderedDict()
_avatar_lock = threading.Lock()


def in_call(uid: str, avatar: str) -> bool:
    """Only the pictures of people in the call now: the phone can't make HUD fetch anyone else's."""
    return any(p.get("id") == uid and p.get("avatar") == avatar for p in status().get("people", []))


def avatar(uid: str, h: str, fetch=None) -> bytes | None:
    """A 64 px PNG from Discord's picture server, kept in memory (the hash changes when the picture does)."""
    key = f"{uid}/{h}"
    with _avatar_lock:
        if key in _avatars:
            _avatars.move_to_end(key)
            return _avatars[key]
    data = (fetch or _fetch_avatar)(AVATAR_URL.format(uid, h))
    if not data:
        return None
    with _avatar_lock:
        _avatars[key] = data
        while len(_avatars) > AVATARS_KEPT:
            _avatars.popitem(last=False)
    return data


def _fetch_avatar(url: str) -> bytes | None:
    req = urllib.request.Request(url, headers={"User-Agent": "HUD (local desk panel)"})
    try:
        with urllib.request.urlopen(req, timeout=6) as r:  # noqa: S310 (fixed https host)
            data = r.read(MAX_AVATAR + 1)
    except Exception as e:
        log.info("discord picture not loaded: %s", type(e).__name__)
        return None
    if len(data) > MAX_AVATAR or not data.startswith(b"\x89PNG"):
        return None
    return data


_worker: Worker | None = None
_wakes: set[Callable[[], None]] = set()
_lock = threading.Lock()


def _changed() -> None:
    for w in list(_wakes):
        w()


def kick() -> None:
    """After the editor changed the set-up: reconnect at once."""
    w = _worker
    if w is not None:
        w.kick.set()


def command(cmd: str, args: dict[str, Any]) -> Future:
    w = _worker
    if w is None:
        f: Future = Future()
        f.set_exception(DiscordError("not connected to Discord"))
        return f
    return w.command(cmd, args)


def status() -> dict[str, Any]:
    w = _worker
    return w.snapshot() if w is not None else {"state": "off"}


class DiscordSampler:
    """The `discord` topic: event-driven (the worker wakes the hub); the interval only re-reads the snapshot."""

    wake: Any

    def open(self) -> None:
        global _worker
        with _lock:
            _wakes.add(self.wake)
            if _worker is None:
                _worker = Worker(_changed)
                _worker.thread.start()

    def sample(self) -> dict[str, Any]:
        return status()

    def close(self) -> None:
        global _worker
        with _lock:
            _wakes.discard(self.wake)
            if not _wakes and _worker is not None:
                _worker.stop.set()
                _worker.kick.set()
                _worker = None
