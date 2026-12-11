"""The phone listener (AGENT §1): a plain Starlette app.

FastAPI was dropped in phase 1: its import alone cost ~12 MB of RAM (mostly OpenAPI models HUD never serves),
which put the idle agent over its 60 MB budget. Request bodies are still checked by pydantic models.

Phase 6: HTTPS (tls.py) on the network and over USB; every request except /api/info and /api/pair needs a paired
phone's key (auth.py, SECURITY §3). Before the key is looked at, the Guard also refuses Host headers that aren't this
computer (DNS rebinding) and any request carrying an Origin header: the phone app never sends one, a web page always
does on a POST.
"""

from __future__ import annotations

import asyncio
import json
import logging
import socket
import time
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any, AsyncIterator, Literal

from pydantic import BaseModel, ConfigDict, Field, ValidationError
from starlette.applications import Starlette
from starlette.exceptions import HTTPException
from starlette.requests import Request
from starlette.responses import JSONResponse, Response, StreamingResponse
from starlette.routing import Route

from . import __version__, diagnostics, pool
from .auth import Auth
from .settings import Settings
from .topics import Hub

log = logging.getLogger(__name__)

MAX_BODY = 64 * 1024  # SECURITY §6
MAX_BODY_FOR = {"/api/layout/sync": 1024 * 1024}  # layout save/sync: 1 MB (SECURITY §6)
MAX_STREAMS = 8  # SECURITY §6
MAX_TOPICS_PARAM = 200
OPEN_PATHS = frozenset({"/api/info", "/api/pair"})  # the only routes that need no key (SECURITY §3)
ADDRESS_REFRESH_S = 30.0
KEEPALIVE_S = 15


def _json(data: Any) -> str:
    return json.dumps(data, separators=(",", ":"), ensure_ascii=False)


class EndBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    name: str = Field(min_length=1, max_length=260)
    tree: bool = False


class SeekBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    position: float = Field(ge=0, le=86_400)  # seconds from the start of the song


class SyncBody(BaseModel):
    """The phone's copy of the layout sections (checked section by section by the store)."""

    model_config = ConfigDict(extra="forbid")
    shared: dict[str, Any] | None = None
    machines: dict[str, dict[str, Any]] = Field(default_factory=dict, max_length=8)


class HelloBody(BaseModel):
    """The phone's screen (physical pixels), so the editor can draw its frame with the same shape."""

    model_config = ConfigDict(extra="forbid")
    width: int = Field(ge=100, le=10_000)
    height: int = Field(ge=100, le=10_000)
    pixelRatio: float = Field(ge=0.5, le=10)
    orientation: Literal["portrait", "landscape"]
    appVersion: str = Field(max_length=20)


class PairBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    code: str = Field(pattern=r"^[0-9]{6}$")
    device: str = Field(min_length=1, max_length=40, pattern=r"^[^\x00-\x1f\x7f]+$")


class OnBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    on: bool


class VolumeBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    level: int | None = Field(default=None, ge=0, le=100)
    muted: bool | None = None


async def parse_body(request: Request, model: type[BaseModel]) -> Any:
    """JSON body → pydantic model; 422 with the reasons if it doesn't fit."""
    if request.headers.get("content-type", "").split(";")[0].strip().lower() != "application/json":
        raise HTTPException(415, "expected application/json")
    raw = await request.body()
    try:
        return model.model_validate_json(raw)
    except ValidationError as e:
        reasons = [{"loc": list(err["loc"]), "msg": err["msg"]} for err in e.errors()]
        raise HTTPException(422, _json(reasons)) from None


def _choice(request: Request, key: str, allowed: tuple[str, ...], default: str) -> str:
    value = request.query_params.get(key, default)
    if value not in allowed:
        raise HTTPException(422, f"{key} must be one of {', '.join(allowed)}")
    return value


def own_addresses() -> set[str]:
    """This computer's IP addresses (lowercase, IPv6 in brackets as in a Host header)."""
    import psutil

    out = {"127.0.0.1", "localhost", "[::1]"}
    for addrs in psutil.net_if_addrs().values():
        for a in addrs:
            if a.family == socket.AF_INET:
                out.add(a.address)
            elif a.family == socket.AF_INET6:
                out.add(f"[{a.address.split('%')[0].lower()}]")
    return out


class Guard:
    """Pure ASGI middleware, in this order: Host check, Origin refusal, key check (with lock-out), body size limit.

    The phone found by its key is put in scope["state"]["phone"] for the routes."""

    def __init__(self, app, auth: Auth, allowed_hosts: set[str] | None = None):
        self.app = app
        self.auth = auth
        self._fixed_hosts = allowed_hosts  # tests pass a fixed set
        self._hosts = allowed_hosts or own_addresses()
        self._hosts_at = time.monotonic()

    def _host_ok(self, hostname: str) -> bool:
        if hostname in self._hosts:
            return True
        # An address added since the last look (Wi-Fi joined, DHCP renewed): look again, at most every 30 s.
        if self._fixed_hosts is None and time.monotonic() - self._hosts_at > ADDRESS_REFRESH_S:
            self._hosts = own_addresses()
            self._hosts_at = time.monotonic()
            return hostname in self._hosts
        return False

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        headers = {k.decode("latin-1").lower(): v.decode("latin-1") for k, v in scope["headers"]}
        host = headers.get("host", "")
        hostname = host.rsplit(":", 1)[0] if not host.startswith("[") else host.split("]")[0] + "]"
        if not self._host_ok(hostname.lower()):
            return await _reject(send, 421, "unknown host")
        if "origin" in headers:
            return await _reject(send, 403, "cross-site request refused")
        path = scope.get("path", "")
        if path not in OPEN_PATHS:
            addr = scope["client"][0] if scope.get("client") else "?"
            if self.auth.blocked(addr):
                return await _reject(send, 429, "too many failed attempts; try again later")
            auth = headers.get("authorization", "")
            key = auth[7:].strip() if auth[:7].lower() == "bearer " else None
            phone = self.auth.check(key, addr)
            if phone is None:
                return await _reject(send, 401, "not paired", [(b"www-authenticate", b"Bearer")])
            scope.setdefault("state", {})["phone"] = phone
        limit = MAX_BODY_FOR.get(path, MAX_BODY)
        length = headers.get("content-length")
        if length is not None and (not length.isdigit() or int(length) > limit):
            return await _reject(send, 413, "request too large")

        received = 0

        async def limited_receive():
            nonlocal received
            msg = await receive()
            if msg["type"] == "http.request":
                received += len(msg.get("body", b""))
                if received > limit:
                    raise HTTPException(413, "request too large")
            return msg

        return await self.app(scope, limited_receive, send)


async def _reject(send, status: int, message: str, extra: list[tuple[bytes, bytes]] | None = None) -> None:
    body = _json({"detail": message}).encode()
    await send({"type": "http.response.start", "status": status,
                "headers": [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode()),
                            *(extra or [])]})
    await send({"type": "http.response.body", "body": body})


async def _http_error(request: Request, exc: Exception) -> Response:
    assert isinstance(exc, HTTPException)
    detail: Any = exc.detail
    if exc.status_code == 422 and detail.startswith("["):
        detail = json.loads(detail)  # pydantic reasons, kept as a list
    return JSONResponse({"detail": detail}, status_code=exc.status_code)


def create_app(settings: Settings, hub: Hub | None = None, store=None, auth: Auth | None = None,
               allowed_hosts: set[str] | None = None, discovery_port: int | None = None, port: int = 47801,
               usb: bool = False, updates: bool = False):
    """discovery_port: send the Wi-Fi beacon on this UDP port (None: no beacon, as in tests or with Wi-Fi off).
    usb: watch for phones on USB and point their 127.0.0.1:port at this computer (adb reverse)."""
    from .layout.store import LayoutError, LayoutStore
    from .settings import data_dir

    hub = hub or Hub(on_idle=diagnostics.trim)
    store = store or LayoutStore(data_dir(), settings.id, settings.name)
    auth = auth or Auth(data_dir())
    streams = 0
    # Open streams per phone, so removing a phone closes its stream at once (SECURITY §3).
    phone_streams: dict[str, set[asyncio.Event]] = {}

    def close_streams(phone_id: str) -> None:
        for ev in phone_streams.get(phone_id, ()):
            ev.set()

    auth.on_removed.append(close_streams)

    def phone_of(request: Request):
        return request.scope["state"]["phone"]

    async def info(request: Request) -> Response:
        revs = store.revisions()
        return JSONResponse({"id": settings.id, "name": settings.name, "version": __version__,
                             "sharedRevision": revs["shared"],
                             "machineRevision": revs["machines"].get(settings.id, 0),
                             "pairing": auth.pairing_open})

    async def pair(request: Request) -> Response:
        body: PairBody = await parse_body(request, PairBody)
        r = auth.pair(body.code, body.device)
        if r.status == 200:
            r.body.update(machine={"id": settings.id, "name": settings.name})
        return JSONResponse(r.body, status_code=r.status)

    async def get_layout(request: Request) -> Response:
        return JSONResponse(await pool.run(store.snapshot))

    async def layout_sync(request: Request) -> Response:
        body: SyncBody = await parse_body(request, SyncBody)
        try:
            reply = await pool.run(store.merge, body.shared, body.machines)
        except LayoutError as e:
            log.warning("layout sync refused: %s", e)
            return JSONResponse({"detail": "layout refused", "problems": e.problems}, status_code=422)
        return JSONResponse(reply)

    async def stream(request: Request) -> Response:
        nonlocal streams
        topics = request.query_params.get("topics", "")
        if len(topics) > MAX_TOPICS_PARAM:
            raise HTTPException(422, "topics too long")
        names = frozenset(t for t in topics.split(",") if t)
        if not names:
            raise HTTPException(400, "no topics")
        unknown = names - hub.specs.keys()
        if unknown:
            raise HTTPException(400, f"unknown topics: {', '.join(sorted(unknown))}")
        if streams >= MAX_STREAMS:
            raise HTTPException(503, "too many open streams")
        phone_id = phone_of(request).id

        async def events() -> AsyncIterator[str]:
            # Subscribe inside the generator, so a client that leaves before the first byte leaks nothing.
            nonlocal streams
            streams += 1
            sub = hub.subscribe(names)
            gone = asyncio.Event()
            phone_streams.setdefault(phone_id, set()).add(gone)
            try:
                yield "retry: 3000\n\n"
                while not gone.is_set():
                    ready = asyncio.ensure_future(sub.ready.wait())
                    removed = asyncio.ensure_future(gone.wait())
                    try:
                        done, _ = await asyncio.wait({ready, removed}, timeout=KEEPALIVE_S,
                                                     return_when=asyncio.FIRST_COMPLETED)
                    finally:  # also when the stream is closed mid-wait, or asyncio logs "Task was destroyed"
                        ready.cancel()
                        removed.cancel()
                    if gone.is_set():
                        break  # the phone was removed: end the stream; its next request gets 401
                    if not done:
                        yield ": keep-alive\n\n"
                        continue
                    for topic, data in sub.take().items():
                        yield f"event: {topic}\ndata: {_json(data)}\n\n"
            finally:
                streams -= 1
                hub.unsubscribe(sub)
                s = phone_streams.get(phone_id)
                if s is not None:
                    s.discard(gone)
                    if not s:
                        del phone_streams[phone_id]

        return StreamingResponse(events(), media_type="text/event-stream",
                                 headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})

    async def processes(request: Request) -> Response:
        from .providers import processes as p

        sort = _choice(request, "sort", ("cpu", "mem", "name"), "cpu")
        group = _choice(request, "group", ("0", "1"), "0") == "1"
        rows = await pool.run(p.TABLE.fresh)
        return JSONResponse(p.shape(rows, sort, group))

    async def end_process(request: Request) -> Response:
        from .providers import processes as p

        pid: int = request.path_params["pid"]
        if not 0 < pid < 2**32:
            raise HTTPException(400, "bad pid")
        body: EndBody = await parse_body(request, EndBody)
        who = f"{phone_of(request).name} ({request.client.host if request.client else '?'})"
        r = await pool.run(p.end, pid, body.name, body.tree, who)
        return JSONResponse({"detail": r.message, "ended": r.ended}, status_code=r.status)

    async def media_art(request: Request) -> Response:
        from .providers import media

        art_id = request.query_params.get("id", "")
        data = media.ART.get(art_id) if len(art_id) <= 32 else None
        if data is None:
            raise HTTPException(404, "no such picture")
        # The id is a hash of title/artist/album, so a picture never changes under its id: cache it for a day.
        return Response(data, media_type="image/jpeg", headers={"Cache-Control": "private, max-age=86400"})

    async def media_control(request: Request) -> Response:
        from .providers import media

        action = request.path_params["action"]
        if action not in media.ACTIONS:
            raise HTTPException(404, "unknown action")
        try:
            ok = await media.control(action)
        except Exception as e:
            log.info("media %s failed: %s", action, e)
            ok = False
        return JSONResponse({"ok": ok}, status_code=200 if ok else 409)

    async def media_seek(request: Request) -> Response:
        from .providers import media

        body: SeekBody = await parse_body(request, SeekBody)
        try:
            ok = await media.seek(body.position)
        except Exception as e:
            log.info("media seek failed: %s", e)
            ok = False
        return JSONResponse({"ok": ok}, status_code=200 if ok else 409)

    async def volume(request: Request) -> Response:
        from .providers import volume as v

        body: VolumeBody = await parse_body(request, VolumeBody)
        if body.level is None and body.muted is None:
            raise HTTPException(422, "give level or muted")
        state = await pool.run(v.set_volume, body.level, body.muted)
        return JSONResponse(state)

    async def discord_control(request: Request) -> Response:
        """Mute, deafen or leave the voice channel (AGENT §2.8)."""
        import asyncio

        from .providers import discord

        action = request.path_params["action"]
        if action == "leave":
            cmd, args = "SELECT_VOICE_CHANNEL", {"channel_id": None}
        elif action == "rejoin":  # the channel left last (the phone's Reconnect)
            cmd, args = "REJOIN", {}
        elif action in ("mute", "deaf"):
            body: OnBody = await parse_body(request, OnBody)
            cmd, args = "SET_VOICE_SETTINGS", {action: body.on}
        else:
            raise HTTPException(404, "unknown action")
        try:
            await asyncio.wait_for(asyncio.wrap_future(discord.command(cmd, args)), 5)
            ok = True
        except Exception as e:
            log.info("discord %s failed: %s", action, e)
            ok = False
        return JSONResponse({"ok": ok}, status_code=200 if ok else 409)

    avatar_slots = None

    async def discord_avatar(request: Request) -> Response:
        """A profile picture of someone in the call (AGENT §2.8), fetched once from Discord and kept in memory."""
        import asyncio

        from .providers import discord

        nonlocal avatar_slots
        uid, h = request.query_params.get("user", ""), request.query_params.get("hash", "")
        if not (discord.USER_ID.match(uid) and discord.AVATAR_HASH.match(h)) or not discord.in_call(uid, h):
            raise HTTPException(404, "no such picture")
        if avatar_slots is None:
            avatar_slots = asyncio.Semaphore(2)
        async with avatar_slots:  # its own threads: a slow download must not hold the pool
            data = await asyncio.to_thread(discord.avatar, uid, h)
        if data is None:
            raise HTTPException(404, "no such picture")
        return Response(data, media_type="image/png", headers={"Cache-Control": "private, max-age=86400"})

    async def capabilities(request: Request) -> Response:
        from .providers import capabilities as c

        return JSONResponse(await pool.run(c.collect))

    async def phone_hello(request: Request) -> Response:
        body: HelloBody = await parse_body(request, HelloBody)
        info = body.model_dump()
        # Physical pixels, portrait first (the editor turns it for landscape).
        info["width"], info["height"] = sorted((body.width, body.height))
        info["seen"] = time.time()
        if info != {**(app.state.phone or {}), "seen": info["seen"]}:
            await pool.run(_save_phone, info)
        app.state.phone = info
        return JSONResponse({"ok": True})

    def diag_data() -> dict[str, Any]:
        return {"version": __version__, "time": time.time(), "agent": diagnostics.own_usage(),
                "streams": streams, "topics": hub.report(), "layoutProblem": store.problem}

    async def diag(request: Request) -> Response:
        return JSONResponse(diag_data())

    routes = [
        Route("/api/info", info),
        Route("/api/pair", pair, methods=["POST"]),
        Route("/api/layout", get_layout),
        Route("/api/layout/sync", layout_sync, methods=["POST"]),
        Route("/api/stream", stream),
        Route("/api/processes", processes),
        Route("/api/processes/{pid:int}/end", end_process, methods=["POST"]),
        Route("/api/media/art", media_art),
        Route("/api/media/seek", media_seek, methods=["POST"]),
        Route("/api/media/{action}", media_control, methods=["POST"]),
        Route("/api/volume", volume, methods=["POST"]),
        Route("/api/discord/avatar", discord_avatar),
        Route("/api/discord/{action}", discord_control, methods=["POST"]),
        Route("/api/capabilities", capabilities),
        Route("/api/phone/hello", phone_hello, methods=["POST"]),
        Route("/api/diag", diag),
    ]
    async def record_capabilities() -> None:
        from .providers import capabilities

        try:
            caps = await pool.run(capabilities.collect)
            if await pool.run(store.set_capabilities, caps):
                log.info("layout: capabilities updated")
        except Exception:
            log.exception("capabilities could not be recorded")

    @asynccontextmanager
    async def lifespan(app):
        loop = asyncio.get_running_loop()
        await pool.run(store.load)
        # The store changes in pool threads; the stream lives on the loop.
        store.on_change = lambda revs: loop.call_soon_threadsafe(hub.broadcast, "layout", revs)
        caps_task = asyncio.create_task(record_capabilities())
        beacon = None
        if discovery_port is not None:
            from .discovery import Beacon

            beacon = Beacon(settings.id, settings.name, port, discovery_port)
            await beacon.start()
        watch = None
        if usb:
            from .usb import UsbWatch

            watch = UsbWatch(port)
            await watch.start()
        log.info("HUD %s listening (machine %r, id %s)", __version__, settings.name, settings.id)
        upd_task = None
        if updates:  # the daily look for a new HUD (updates.py); not in tests
            from . import updates as upd

            await pool.run(upd.cleanup)
            upd_task = asyncio.create_task(upd.daily(lambda: app.state.settings))
        yield
        if upd_task:
            upd_task.cancel()
        caps_task.cancel()
        if beacon:
            await beacon.stop()
        if watch:
            await watch.stop()
        for ids in list(phone_streams.values()):
            for ev in ids:
                ev.set()
        await hub.close()

    app = Starlette(routes=routes, lifespan=lifespan, exception_handlers={HTTPException: _http_error})
    # Shared with the editor listener (editor_server.py), which runs in the same event loop.
    app.state.hub = hub
    app.state.store = store
    app.state.settings = settings
    app.state.diag = diag_data
    app.state.phone = _load_phone()
    app.state.auth = auth
    guard = Guard(app, auth, allowed_hosts)
    guard.state = app.state
    return guard


def _phone_file() -> Path:
    from .settings import data_dir

    return data_dir() / "phone.json"


def _load_phone() -> dict[str, Any] | None:
    """The last phone's screen, kept so the editor has the right frame even before the phone connects."""
    try:
        return json.loads(_phone_file().read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _save_phone(info: dict[str, Any]) -> None:
    f = _phone_file()
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(json.dumps(info), encoding="utf-8")
