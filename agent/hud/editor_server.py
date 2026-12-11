"""The screen editor's listener (ARCHITECTURE §3, SECURITY §5): http://127.0.0.1:47803/editor/, this computer only.

It runs in the same event loop as the phone listener and works on the same layout store. Protection, because any
web page open in this computer's browser could try to reach it:

- the Host header must be exactly 127.0.0.1:<port> or localhost:<port> (DNS rebinding), else 421;
- a request with an Origin header from anywhere else is refused (403);
- changes (anything but GET/HEAD) also need the X-HUD-Editor token, which is written into the page when it is
  served: another site can neither read the page nor guess the token (403 without it);
- no CORS headers, and the page may not be framed (CSP frame-ancestors 'none', X-Frame-Options DENY).
"""

from __future__ import annotations

import hmac
import json
import logging
import mimetypes
import secrets
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Annotated, Any

from pydantic import BaseModel, ConfigDict, Field, StringConstraints
from starlette.applications import Starlette
from starlette.exceptions import HTTPException
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse, RedirectResponse, Response
from starlette.routing import Route

from . import __version__, pool
from .layout.model import registry_path
from .layout.store import LayoutError
from .server import _http_error, _reject, parse_body

log = logging.getLogger(__name__)

EDITOR_PORT = 47803
EDITOR_DIR = Path(__file__).parent / "editor"
MAX_BODY = 64 * 1024
MAX_BODY_FOR = {"/api/editor/layout": 1024 * 1024, "/api/editor/import": 1024 * 1024}  # SECURITY §6
SAFE_METHODS = {"GET", "HEAD"}
CSP = ("default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; "
       "connect-src 'self'; font-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")


class EditorGuard:
    """Pure ASGI middleware with the checks above, plus the security headers on every answer."""

    def __init__(self, app, port: int, token: str):
        self.app = app
        self.token = token
        self.hosts = {f"127.0.0.1:{port}", f"localhost:{port}"}
        self.origins = {f"http://{h}" for h in self.hosts}

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        headers = {k.decode("latin-1").lower(): v.decode("latin-1") for k, v in scope["headers"]}
        if headers.get("host", "").lower() not in self.hosts:
            return await _reject(send, 421, "unknown host")
        origin = headers.get("origin")
        if origin is not None and origin.lower() not in self.origins:
            return await _reject(send, 403, "cross-site request refused")
        if scope["method"] not in SAFE_METHODS:
            if origin is None or not hmac.compare_digest(headers.get("x-hud-editor", ""), self.token):
                return await _reject(send, 403, "editor token missing or wrong: reload the editor page")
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

        async def secured_send(msg):
            if msg["type"] == "http.response.start":
                extra = [(b"x-frame-options", b"DENY"), (b"x-content-type-options", b"nosniff"),
                         (b"referrer-policy", b"no-referrer"), (b"content-security-policy", CSP.encode()),
                         (b"cache-control", b"no-store")]
                msg = dict(msg, headers=[*msg.get("headers", []), *extra])
            await send(msg)

        return await self.app(scope, limited_receive, secured_send)


class SaveBody(BaseModel):
    """The sections the editor changed; saved together."""

    model_config = ConfigDict(extra="forbid")
    shared: dict[str, Any] | None = None
    machines: dict[str, dict[str, Any]] = Field(default_factory=dict, max_length=8)


class GamesBody(BaseModel):
    """The user's own game list: exe names (providers/game.py)."""

    model_config = ConfigDict(extra="forbid")
    games: list[Annotated[str, StringConstraints(pattern=r"^[^\\/:*?\"<>|]{1,80}\.exe$")]] = Field(max_length=100)


class OnBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    on: bool


class DiscordBody(BaseModel):
    """The user's own Discord application (providers/discord.py). The secret may be left out to keep the saved one."""

    model_config = ConfigDict(extra="forbid")
    clientId: Annotated[str, StringConstraints(pattern=r"^\d{15,22}$")]
    clientSecret: Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9_\-]{16,128}$")] | None = None


def _static_files() -> dict[str, tuple[bytes, str]]:
    """The editor's files (not index.html), read once: a few hundred KB, served from memory, no thread per file."""
    out = {}
    for f in EDITOR_DIR.rglob("*"):
        if f.is_file() and f.name != "index.html" and f.suffix in {".js", ".css", ".svg", ".png", ".ico"}:
            kind = mimetypes.guess_type(f.name)[0] or "application/octet-stream"
            if f.suffix == ".js":
                kind = "text/javascript"
            out[f.relative_to(EDITOR_DIR).as_posix()] = (f.read_bytes(), kind)
    return out


def _weather_search(q: str) -> list[dict[str, Any]]:
    """Open-Meteo geocoding (no key). Only the typed place name is sent."""
    url = "https://geocoding-api.open-meteo.com/v1/search?" + urllib.parse.urlencode(
        {"name": q, "count": 8, "language": "en", "format": "json"})
    with urllib.request.urlopen(url, timeout=6) as r:  # noqa: S310 (fixed https URL)
        data = json.loads(r.read(512 * 1024))
    out = []
    for p in data.get("results") or []:
        where = ", ".join(x for x in (p.get("admin1"), p.get("country")) if x)
        out.append({"name": str(p.get("name", ""))[:60], "where": where[:80],
                    "lat": round(float(p["latitude"]), 4), "lon": round(float(p["longitude"]), 4)})
    return out


def create_editor_app(phone_app, port: int = EDITOR_PORT, token: str | None = None, identity=None):
    """phone_app: what server.create_app returned (its state holds the store, hub, settings and auth).
    identity: the HTTPS certificate (tls.Identity), for the check code shown while pairing."""
    state = phone_app.state
    store = state.store
    auth = state.auth
    check_code = identity.check_code if identity is not None else None
    token = token or secrets.token_urlsafe(32)
    files: dict[str, tuple[bytes, str]] | None = None
    page: str | None = None

    async def root(request: Request) -> Response:
        return RedirectResponse("/editor/", status_code=307)

    async def index(request: Request) -> Response:
        nonlocal page
        if page is None:
            page = (EDITOR_DIR / "index.html").read_text(encoding="utf-8")
        return HTMLResponse(page.replace("{{TOKEN}}", token))

    async def static(request: Request) -> Response:
        nonlocal files
        if files is None:
            files = await pool.run(_static_files)
        hit = files.get(request.path_params["path"])
        if hit is None:
            raise HTTPException(404, "not found")
        return Response(hit[0], media_type=hit[1])

    async def info(request: Request) -> Response:
        s = state.settings
        return JSONResponse({"id": s.id, "name": s.name, "version": __version__, "checkCode": check_code,
                             "wifi": s.wifi})

    def pairing_state() -> dict:
        return {**auth.pairing_status(), "checkCode": check_code}

    async def pairing(request: Request) -> Response:
        return JSONResponse(pairing_state())

    async def pairing_open(request: Request) -> Response:
        auth.open_pairing()
        return JSONResponse(pairing_state())

    async def pairing_close(request: Request) -> Response:
        auth.close_pairing()
        return JSONResponse(pairing_state())

    async def games(request: Request) -> Response:
        """The game list, the games Windows' Game Bar knows (names only) and the game playing now, if any."""
        from .providers import game

        known = await pool.run(game.game_bar_exes)
        names = sorted({p.rsplit("\\", 1)[-1] for p in known})
        return JSONResponse({"games": state.settings.games, "gameBar": names, "now": hub_game()})

    async def save_games(request: Request) -> Response:
        from . import settings
        from .providers import game

        body: GamesBody = await parse_body(request, GamesBody)
        unique = list(dict.fromkeys(g.strip().lower() for g in body.games))
        state.settings.games = unique
        await pool.run(settings.save, state.settings)
        game.set_own(unique)
        log.info("game list saved (%d)", len(unique))
        return JSONResponse({"games": unique})

    def hub_game() -> dict:
        return state.hub.last("game")

    # --- updates (updates.py) ------------------------------------------------------------------------------------

    def update_state() -> dict:
        from .updates import UPDATES

        return UPDATES.state(state.settings)

    async def update_get(request: Request) -> Response:
        return JSONResponse(update_state())

    async def update_check(request: Request) -> Response:
        import asyncio

        from .updates import UPDATES

        await asyncio.to_thread(UPDATES.check)
        return JSONResponse(update_state())

    async def update_install(request: Request) -> Response:
        """Download, check and run the installer (it restarts HUD); the page waits for the new version."""
        import asyncio

        from .updates import UPDATES

        if not UPDATES.available:
            raise HTTPException(409, "no newer version")
        asyncio.get_running_loop().run_in_executor(None, UPDATES.install)
        return JSONResponse({**update_state(), "status": "downloading"})

    async def update_later(request: Request) -> Response:
        from . import settings
        from .updates import UPDATES

        if UPDATES.latest:
            state.settings.skip_version = UPDATES.latest["version"]
            await pool.run(settings.save, state.settings)
        return JSONResponse(update_state())

    async def update_auto(request: Request) -> Response:
        from . import settings

        body: OnBody = await parse_body(request, OnBody)
        state.settings.updates = body.on
        await pool.run(settings.save, state.settings)
        return JSONResponse(update_state())

    connecting = False

    def discord_state(creds: dict) -> dict:
        from .providers import discord

        return {"clientId": creds.get("clientId", ""), "hasSecret": bool(creds.get("secret")),
                "user": creds.get("user", "") if creds.get("access") else "", "redirect": discord.REDIRECT,
                "status": discord.status(), "connecting": connecting}

    async def discord_get(request: Request) -> Response:
        from .providers import discord

        return JSONResponse(discord_state(await pool.run(discord.load_creds)))

    async def discord_put(request: Request) -> Response:
        from .providers import discord

        body: DiscordBody = await parse_body(request, DiscordBody)
        creds = await pool.run(discord.load_creds)
        if creds.get("clientId") != body.clientId:
            creds = {"clientId": body.clientId}  # another application: its tokens don't fit
        if body.clientSecret:
            creds["secret"] = body.clientSecret
        await pool.run(discord.save_creds, creds)
        log.info("discord application saved")
        return JSONResponse(discord_state(creds))

    async def discord_connect(request: Request) -> Response:
        """Ask Discord (a pop-up in the Discord app); waits up to 2 minutes for the answer."""
        import asyncio

        from .providers import discord

        nonlocal connecting
        creds = await pool.run(discord.load_creds)
        if not creds.get("clientId") or not creds.get("secret"):
            raise HTTPException(409, "enter the application id and secret first")
        if connecting:
            raise HTTPException(409, "already asking Discord")
        connecting = True
        try:  # its own thread: the 2 pool threads are for quick calls
            await asyncio.to_thread(discord.authorize, creds["clientId"], creds["secret"])
        except discord.DiscordError as e:
            raise HTTPException(409, str(e)) from None
        finally:
            connecting = False
        log.info("discord connected in the editor")
        discord.kick()
        return JSONResponse(discord_state(await pool.run(discord.load_creds)))

    async def discord_forget(request: Request) -> Response:
        from .providers import discord

        await pool.run(discord.forget_creds)
        discord.kick()
        log.info("discord set-up removed")
        return JSONResponse(discord_state({}))

    async def phones(request: Request) -> Response:
        return JSONResponse({"phones": auth.list()})

    async def remove_phone(request: Request) -> Response:
        if not auth.remove(request.path_params["id"]):
            raise HTTPException(404, "no such phone")
        return JSONResponse({"phones": auth.list()})

    async def get_layout(request: Request) -> Response:
        return JSONResponse(await pool.run(store.snapshot))

    async def save_layout(request: Request) -> Response:
        body: SaveBody = await parse_body(request, SaveBody)
        try:
            doc = await pool.run(store.save_sections, body.shared, body.machines)
        except LayoutError as e:
            return JSONResponse({"detail": "not saved", "problems": e.problems}, status_code=422)
        log.info("layout saved from the editor (shared revision %s)", doc["shared"]["revision"])
        return JSONResponse(doc)

    async def widgets(request: Request) -> Response:
        return Response(await pool.run(registry_path().read_bytes), media_type="application/json")

    async def phone(request: Request) -> Response:
        return JSONResponse(state.phone or {})

    async def builtin(request: Request) -> Response:
        """A pre-built screen as it comes (for Reset); not saved here."""
        from .layout import defaults
        from .layout.model import Capabilities, dump

        kind = request.path_params["kind"]
        if kind == "processes":
            return JSONResponse(dump(defaults.processes(store.registry)))
        if kind == "resources":
            mid = request.query_params.get("machine", "")
            section = store.snapshot()["machines"].get(mid)
            if section is None:
                raise HTTPException(404, "unknown machine")
            caps = Capabilities.model_validate(section.get("capabilities", {}))
            return JSONResponse(dump(defaults.resources(store.registry, mid, caps)))
        if kind == "home":
            return JSONResponse(dump(defaults.home(store.registry)))
        raise HTTPException(404, "no such pre-built screen")

    async def weather_search(request: Request) -> Response:
        q = request.query_params.get("q", "").strip()
        if not 2 <= len(q) <= 80:
            raise HTTPException(422, "type 2 to 80 characters")
        try:
            return JSONResponse(await pool.run(_weather_search, q))
        except Exception as e:  # network down, service changed: say so, the editor shows it
            log.info("weather search failed: %s", e)
            raise HTTPException(502, "the place search (Open-Meteo) did not answer") from None

    async def export(request: Request) -> Response:
        doc = await pool.run(store.snapshot)
        return Response(json.dumps(doc, indent=1, ensure_ascii=False).encode("utf-8"), media_type="application/json",
                        headers={"Content-Disposition": 'attachment; filename="hud-layout.json"'})

    async def import_(request: Request) -> Response:
        if request.headers.get("content-type", "").split(";")[0].strip().lower() != "application/json":
            raise HTTPException(415, "expected application/json")
        raw = await request.body()
        try:
            doc = await pool.run(store.import_doc, raw)
        except LayoutError as e:
            return JSONResponse({"detail": "not imported", "problems": e.problems}, status_code=422)
        log.info("layout imported from a file")
        return JSONResponse(doc)

    async def diag(request: Request) -> Response:
        return JSONResponse(state.diag())

    routes = [
        Route("/", root),
        Route("/editor/", index),
        Route("/editor/{path:path}", static),
        Route("/api/editor/info", info),
        Route("/api/editor/layout", get_layout),
        Route("/api/editor/layout", save_layout, methods=["PUT"]),
        Route("/api/editor/widgets", widgets),
        Route("/api/editor/phone", phone),
        Route("/api/editor/builtin/{kind}", builtin),
        Route("/api/editor/weather/search", weather_search),
        Route("/api/editor/export", export),
        Route("/api/editor/import", import_, methods=["POST"]),
        Route("/api/editor/diag", diag),
        Route("/api/editor/pairing", pairing),
        Route("/api/editor/pairing/open", pairing_open, methods=["POST"]),
        Route("/api/editor/pairing/close", pairing_close, methods=["POST"]),
        Route("/api/editor/games", games),
        Route("/api/editor/games", save_games, methods=["PUT"]),
        Route("/api/editor/update", update_get),
        Route("/api/editor/update/check", update_check, methods=["POST"]),
        Route("/api/editor/update/install", update_install, methods=["POST"]),
        Route("/api/editor/update/later", update_later, methods=["POST"]),
        Route("/api/editor/update/auto", update_auto, methods=["POST"]),
        Route("/api/editor/discord", discord_get),
        Route("/api/editor/discord", discord_put, methods=["PUT"]),
        Route("/api/editor/discord", discord_forget, methods=["DELETE"]),
        Route("/api/editor/discord/connect", discord_connect, methods=["POST"]),
        Route("/api/editor/phones", phones),
        Route("/api/editor/phones/{id}", remove_phone, methods=["DELETE"]),
    ]
    app = Starlette(routes=routes, exception_handlers={HTTPException: _http_error})
    return EditorGuard(app, port, token)
