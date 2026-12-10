"""The phone listener (AGENT §1): a plain Starlette app.

FastAPI was dropped in phase 1: its import alone cost ~12 MB of RAM (mostly OpenAPI models HUD never serves),
which put the idle agent over its 60 MB budget. Request bodies are still checked by pydantic models.

Phase 1: plain HTTP on 127.0.0.1 only, no keys yet (HTTPS, pairing and keys come in phase 6). Even so, it is
protected from web pages in the browser on this computer (DNS rebinding, cross-site POSTs): only Host headers for
this computer are accepted, and requests carrying an Origin header from another site are refused.
"""

from __future__ import annotations

import asyncio
import json
import logging
import time
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any, AsyncIterator, Literal

from pydantic import BaseModel, ConfigDict, Field, ValidationError
from starlette.applications import Starlette
from starlette.exceptions import HTTPException
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse, Response, StreamingResponse
from starlette.routing import Route

from . import __version__, diagnostics, pool
from .settings import Settings
from .topics import Hub

log = logging.getLogger(__name__)

MAX_BODY = 64 * 1024  # SECURITY §6
MAX_BODY_FOR = {"/api/layout/sync": 1024 * 1024}  # layout save/sync: 1 MB (SECURITY §6)
MAX_STREAMS = 8  # SECURITY §6
MAX_TOPICS_PARAM = 200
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


class Guard:
    """Pure ASGI middleware: Host check, foreign Origin refusal, body size limit."""

    def __init__(self, app, allowed_hosts: set[str]):
        self.app = app
        self.allowed_hosts = allowed_hosts

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        headers = {k.decode("latin-1").lower(): v.decode("latin-1") for k, v in scope["headers"]}
        host = headers.get("host", "")
        hostname = host.rsplit(":", 1)[0] if not host.startswith("[") else host.split("]")[0] + "]"
        if hostname.lower() not in self.allowed_hosts:
            return await _reject(send, 421, "unknown host")
        origin = headers.get("origin")
        if origin is not None and origin.lower() != f"http://{host.lower()}":
            return await _reject(send, 403, "cross-site request refused")
        limit = MAX_BODY_FOR.get(scope.get("path", ""), MAX_BODY)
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


async def _reject(send, status: int, message: str) -> None:
    body = _json({"detail": message}).encode()
    await send({"type": "http.response.start", "status": status,
                "headers": [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode())]})
    await send({"type": "http.response.body", "body": body})


async def _http_error(request: Request, exc: Exception) -> Response:
    assert isinstance(exc, HTTPException)
    detail: Any = exc.detail
    if exc.status_code == 422 and detail.startswith("["):
        detail = json.loads(detail)  # pydantic reasons, kept as a list
    return JSONResponse({"detail": detail}, status_code=exc.status_code)


def create_app(settings: Settings, hub: Hub | None = None, dev: bool = False, store=None):
    from .layout.store import LayoutError, LayoutStore
    from .settings import data_dir

    hub = hub or Hub(on_idle=diagnostics.trim)
    store = store or LayoutStore(data_dir(), settings.id, settings.name)
    streams = 0

    async def info(request: Request) -> Response:
        revs = store.revisions()
        return JSONResponse({"id": settings.id, "name": settings.name, "version": __version__,
                             "sharedRevision": revs["shared"],
                             "machineRevision": revs["machines"].get(settings.id, 0)})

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

        async def events() -> AsyncIterator[str]:
            # Subscribe inside the generator, so a client that leaves before the first byte leaks nothing.
            nonlocal streams
            streams += 1
            sub = hub.subscribe(names)
            try:
                yield "retry: 3000\n\n"
                while True:
                    try:
                        await asyncio.wait_for(sub.ready.wait(), KEEPALIVE_S)
                    except TimeoutError:
                        yield ": keep-alive\n\n"
                        continue
                    for topic, data in sub.take().items():
                        yield f"event: {topic}\ndata: {_json(data)}\n\n"
            finally:
                streams -= 1
                hub.unsubscribe(sub)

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
        who = request.client.host if request.client else "?"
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
        Route("/api/layout", get_layout),
        Route("/api/layout/sync", layout_sync, methods=["POST"]),
        Route("/api/stream", stream),
        Route("/api/processes", processes),
        Route("/api/processes/{pid:int}/end", end_process, methods=["POST"]),
        Route("/api/media/art", media_art),
        Route("/api/media/seek", media_seek, methods=["POST"]),
        Route("/api/media/{action}", media_control, methods=["POST"]),
        Route("/api/volume", volume, methods=["POST"]),
        Route("/api/capabilities", capabilities),
        Route("/api/phone/hello", phone_hello, methods=["POST"]),
        Route("/api/diag", diag),
    ]
    if dev:
        page = (Path(__file__).parent / "devpage.html").read_text(encoding="utf-8")

        async def devpage(request: Request) -> Response:
            return HTMLResponse(page)

        routes.append(Route("/dev", devpage))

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
        log.info("HUD %s listening (machine %r, id %s)", __version__, settings.name, settings.id)
        yield
        caps_task.cancel()
        await hub.close()

    app = Starlette(routes=routes, lifespan=lifespan, exception_handlers={HTTPException: _http_error})
    # Shared with the editor listener (editor_server.py), which runs in the same event loop.
    app.state.hub = hub
    app.state.store = store
    app.state.settings = settings
    app.state.diag = diag_data
    app.state.phone = _load_phone()
    guard = Guard(app, allowed_hosts={"127.0.0.1", "localhost"})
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
