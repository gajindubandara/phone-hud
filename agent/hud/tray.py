"""Tray icon (pystray on the main thread, as Windows needs): name, Update to … (when one is out), Settings, Pair a
phone, Quit."""

from __future__ import annotations

from typing import Callable


def _icon_image():
    """HUD's icon (drawn by scripts/make_icons.py), the same file the editor page uses."""
    from pathlib import Path

    from PIL import Image

    return Image.open(Path(__file__).parent / "editor" / "icon.png").convert("RGBA")


class Tray:
    """Show the icon and block in run() until Quit is chosen or stop() is called (from any thread)."""

    def __init__(self, title: str, on_quit: Callable[[], None], on_edit: Callable[[], None] | None = None,
                 on_pair: Callable[[], None] | None = None, update_label: Callable[[], str | None] | None = None,
                 on_update: Callable[[], None] | None = None):
        self.title = title
        self.update_label = update_label or (lambda: None)
        self.on_update = on_update
        self.on_quit = on_quit
        self.on_edit = on_edit
        self.on_pair = on_pair
        self._icon = None
        self._stopped = False

    def run(self) -> None:
        import pystray

        def quit_(icon, _item):
            self.on_quit()
            icon.stop()

        def edit(_icon, _item):
            if self.on_edit:
                self.on_edit()

        def pair(_icon, _item):
            if self.on_pair:
                self.on_pair()

        def update(_icon, _item):
            if self.on_update:
                self.on_update()

        menu = pystray.Menu(
            pystray.MenuItem(self.title, None, enabled=False),
            pystray.MenuItem(lambda _item: self.update_label() or "", update,
                             visible=lambda _item: self.update_label() is not None),
            pystray.Menu.SEPARATOR,
            # Default item: a double-click on the icon opens the settings page (the editor).
            pystray.MenuItem("Settings…", edit, default=True, visible=self.on_edit is not None),
            pystray.MenuItem("Pair a phone…", pair, visible=self.on_pair is not None),
            pystray.Menu.SEPARATOR,
            pystray.MenuItem("Quit", quit_),
        )
        self._icon = pystray.Icon("HUD", _icon_image(), self.title, menu)
        if not self._stopped:
            self._icon.run()

    def refresh(self) -> None:
        """Redraw the menu (an update was found); from any thread."""
        if self._icon is not None:
            try:
                self._icon.update_menu()
            except Exception:
                pass

    def stop(self) -> None:
        self._stopped = True
        if self._icon is not None:
            self._icon.stop()
