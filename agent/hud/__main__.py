"""Start the HUD agent: `python -m hud` (or `pythonw -m hud` for no console window).

  --no-tray   run without the tray icon (Ctrl+C to stop)
  --dev       also serve the /dev live-data page and log to the console
  --port N    phone listener port (default 47801)
  --editor-port N   screen editor port (default 47803, always 127.0.0.1)
"""

from __future__ import annotations

import argparse
import logging
import sys
import threading
from logging.handlers import RotatingFileHandler

from . import __version__, settings

PORT = 47801
EDITOR_PORT = 47803


def setup_logging(console: bool) -> None:
    folder = settings.log_dir()
    folder.mkdir(parents=True, exist_ok=True)
    handlers: list[logging.Handler] = [
        RotatingFileHandler(folder / "hud.log", maxBytes=1_000_000, backupCount=1, encoding="utf-8")
    ]
    if console and sys.stderr is not None:  # pythonw has no stderr
        handlers.append(logging.StreamHandler())
    logging.basicConfig(level=logging.INFO, handlers=handlers,
                        format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    logging.getLogger("uvicorn.access").disabled = True


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="hud")
    ap.add_argument("--no-tray", action="store_true")
    ap.add_argument("--dev", action="store_true")
    ap.add_argument("--port", type=int, default=PORT)
    ap.add_argument("--editor-port", type=int, default=EDITOR_PORT)
    args = ap.parse_args(argv)

    setup_logging(console=args.dev or args.no_tray)
    log = logging.getLogger("hud")
    s = settings.load()

    import asyncio

    import uvicorn

    from .editor_server import create_editor_app
    from .server import create_app

    def config(app, port: int, lifespan: str) -> uvicorn.Config:
        return uvicorn.Config(
            app,
            host="127.0.0.1",  # this computer only (the phone comes over USB); phase 6 adds the network + HTTPS
            port=port,
            log_config=None,
            access_log=False,
            loop="asyncio",
            http="h11",
            ws="none",
            lifespan=lifespan,
            timeout_graceful_shutdown=2,
        )

    phone_app = create_app(s, dev=args.dev)
    editor_app = create_editor_app(phone_app, args.editor_port)
    server = uvicorn.Server(config(phone_app, args.port, "on"))
    editor = uvicorn.Server(config(editor_app, args.editor_port, "off"))
    log.info("starting HUD %s", __version__)

    async def serve_both() -> None:
        # One event loop, two listeners: the editor starts once the phone side has loaded the layout, and when
        # either stops (Quit, Ctrl+C, a port in use) both stop.
        main = asyncio.create_task(server.serve())
        while not server.started and not main.done():
            await asyncio.sleep(0.05)
        tasks = {main}
        if not main.done():
            tasks.add(asyncio.create_task(editor.serve()))
        await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        server.should_exit = editor.should_exit = True
        await asyncio.gather(*tasks, return_exceptions=True)

    def run() -> None:
        asyncio.run(serve_both())

    if args.no_tray:
        run()
        return 0

    from .tray import Tray

    def quit_() -> None:
        log.info("quit from the tray")
        server.should_exit = editor.should_exit = True

    def edit() -> None:
        import webbrowser

        webbrowser.open(f"http://127.0.0.1:{args.editor_port}/editor/")

    icon = Tray(f"HUD {__version__}: {s.name}", quit_, edit)

    def serve() -> None:
        try:
            run()
        except BaseException:
            log.exception("server stopped with an error")
        finally:
            if not server.should_exit:  # failed to start (e.g. port in use) or crashed: don't leave a dead icon
                log.error("server stopped unexpectedly; closing HUD")
            icon.stop()

    t = threading.Thread(target=serve, name="hud-server", daemon=True)
    t.start()
    icon.run()
    server.should_exit = True
    t.join(timeout=5)
    return 0


if __name__ == "__main__":
    sys.exit(main())
