"""Tray icon (pystray on the main thread, as Windows needs): name, Edit screens, Pair a phone, Quit."""

from __future__ import annotations

from typing import Callable


def _icon_image():
    from PIL import Image, ImageDraw

    size = 64
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((2, 2, size - 3, size - 3), radius=14, fill=(14, 17, 23, 255), outline=(79, 195, 247, 255),
                        width=4)
    # A simple "H": two bars and a crossbar.
    c = (79, 195, 247, 255)
    d.rectangle((18, 16, 25, 47), fill=c)
    d.rectangle((38, 16, 45, 47), fill=c)
    d.rectangle((18, 28, 45, 35), fill=c)
    return img


class Tray:
    """Show the icon and block in run() until Quit is chosen or stop() is called (from any thread)."""

    def __init__(self, title: str, on_quit: Callable[[], None], on_edit: Callable[[], None] | None = None,
                 on_pair: Callable[[], None] | None = None):
        self.title = title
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

        menu = pystray.Menu(
            pystray.MenuItem(self.title, None, enabled=False),
            pystray.Menu.SEPARATOR,
            # Default item: a double-click on the icon opens the editor.
            pystray.MenuItem("Edit screens…", edit, default=True, visible=self.on_edit is not None),
            pystray.MenuItem("Pair a phone…", pair, visible=self.on_pair is not None),
            pystray.Menu.SEPARATOR,
            pystray.MenuItem("Quit", quit_),
        )
        self._icon = pystray.Icon("HUD", _icon_image(), self.title, menu)
        if not self._stopped:
            self._icon.run()

    def stop(self) -> None:
        self._stopped = True
        if self._icon is not None:
            self._icon.stop()
