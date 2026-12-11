# PyInstaller spec for HUD.exe: a folder (onedir) with no console window. Built by scripts\build-agent.ps1.
# SETUP §3. Paths are relative to this file (SPECPATH).

import os
import sys

from PyInstaller.utils.hooks import collect_submodules

agent = SPECPATH
root = os.path.dirname(agent)
build = os.path.join(root, "build", "agent")
os.makedirs(build, exist_ok=True)

# The icon: hud/editor/icon.png (scripts/make_icons.py), saved as .ico.
sys.path.insert(0, agent)
from hud.tray import _icon_image  # noqa: E402

icon = os.path.join(build, "hud.ico")
_icon_image().save(icon, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])

hidden = (
    collect_submodules("hud.providers")  # loaded by name when a topic starts (topics.py)
    + collect_submodules("uvicorn")      # uvicorn loads its loop, protocol and lifespan modules by name
    + ["pystray._win32"]                 # pystray picks its backend at run time
)

a = Analysis(
    [os.path.join(agent, "hud_main.py")],
    pathex=[agent],
    datas=[
        (os.path.join(agent, "hud", "editor"), os.path.join("hud", "editor")),
        (os.path.join(root, "shared", "widgets.json"), "hud"),  # layout/model.py looks next to the package
    ],
    hiddenimports=hidden,
    excludes=["tkinter", "unittest", "pydoc", "pytest", "IPython"],
    noarchive=False,
    optimize=0,
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="HUD",
    icon=icon,
    console=False,
    upx=False,
)
coll = COLLECT(exe, a.binaries, a.datas, name="HUD", upx=False)
