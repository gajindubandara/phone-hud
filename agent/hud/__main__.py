"""Start the HUD agent: `python -m hud` (or `pythonw -m hud` for no console window).

  --no-tray   run without the tray icon (Ctrl+C to stop)
  --dev       also serve the /dev live-data page and log to the console
  --port N    phone listener port (default 47801)
"""

from __future__ import annotations

import argparse
import logging
import sys
import threading
from logging.handlers import RotatingFileHandler

from . import __version__, settings

PORT = 47801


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
    args = ap.parse_args(argv)

    setup_logging(console=args.dev or args.no_tray)
    log = logging.getLogger("hud")
    s = settings.load()

    import uvicorn

    from .server import create_app

    config = uvicorn.Config(
        create_app(s, dev=args.dev),
        host="127.0.0.1",  # phase 1: this computer only. Phase 4 opens it to the network, phase 6 adds HTTPS.
        port=args.port,
        log_config=None,
        access_log=False,
        loop="asyncio",
        http="h11",
        ws="none",
        lifespan="on",
        timeout_graceful_shutdown=2,
    )
    server = uvicorn.Server(config)
    log.info("starting HUD %s", __version__)

    if args.no_tray:
        server.run()
        return 0

    from .tray import Tray

    def quit_() -> None:
        log.info("quit from the tray")
        server.should_exit = True

    icon = Tray(f"HUD {__version__}: {s.name}", quit_)

    def serve() -> None:
        try:
            server.run()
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
