"""Entry point for the packaged HUD.exe (PyInstaller needs a script, not `-m hud`)."""

import sys

from hud.__main__ import main

if __name__ == "__main__":
    sys.exit(main())
