"""Draws HUD's icon and writes every size the two apps need (run again after changing the drawing):

- Phone: Android launcher icons, legacy (mipmap-*/ic_launcher.png) and adaptive (Android 8+: a full-bleed background
  with the glows, and the gauge as the foreground inside the 66 dp safe zone).
- Computer: agent/hud/editor/icon.png (256 px), used by the editor page, the tray and HUD.exe's .ico (hud.spec).

The look follows the app (2026-12-11 mockup): near-black tile, soft indigo and emerald glows, and a gauge whose arc
runs from sky to emerald, with a white needle. Pillow only:  agent\\.venv\\Scripts\\python scripts\\make_icons.py
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "app" / "android" / "app" / "src" / "main" / "res"

BG = (11, 13, 19, 255)
SKY = (56, 189, 248)
EMERALD = (52, 211, 153)
SS = 4  # drawn this many times larger, then scaled down: smooth edges


def _mix(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def _background(s: int, rounded: bool) -> Image.Image:
    """The tile: near-black, two soft glows, and (rounded) a faint white edge."""
    img = Image.new("RGBA", (s, s), BG)
    glow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    g = ImageDraw.Draw(glow)
    g.ellipse((-0.35 * s, -0.35 * s, 0.55 * s, 0.55 * s), fill=(99, 102, 241, 120))
    g.ellipse((0.45 * s, 0.45 * s, 1.35 * s, 1.35 * s), fill=(16, 185, 129, 105))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(s * 0.14)))
    if not rounded:
        return img
    mask = Image.new("L", (s, s), 0)
    r = round(s * 0.225)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, s - 1, s - 1), radius=r, fill=255)
    out = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    edge = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle((0, 0, s - 1, s - 1), radius=r, outline=(255, 255, 255, 34),
                                           width=max(1, round(s * 0.012)))
    out.alpha_composite(edge)
    return out


def _gauge(img: Image.Image, cx: float, cy: float, radius: float, width: float) -> None:
    """A 270° gauge open at the bottom: a faint track, a sky → emerald arc to 75 %, and a needle pointing at its end."""
    d = ImageDraw.Draw(img)
    box = (cx - radius, cy - radius, cx + radius, cy + radius)
    start, sweep, value = 135.0, 270.0, 0.75
    w = round(width)

    def cap(angle, color):
        a = math.radians(angle)
        x, y = cx + (radius - width / 2) * math.cos(a), cy + (radius - width / 2) * math.sin(a)
        d.ellipse((x - width / 2, y - width / 2, x + width / 2, y + width / 2), fill=color)

    track = (255, 255, 255, 34)
    d.arc(box, start, start + sweep, fill=track, width=w)
    cap(start + sweep, track)
    end = start + sweep * value
    steps = 180
    for i in range(steps):
        a0 = start + (end - start) * i / steps
        a1 = start + (end - start) * (i + 1) / steps + 0.6  # a little overlap: no seams
        d.arc(box, a0, a1, fill=_mix(SKY, EMERALD, i / steps) + (255,), width=w)
    cap(start, SKY + (255,))
    cap(end, EMERALD + (255,))
    # The needle: from the centre towards the arc's end, a white hub over its root.
    a = math.radians(end)
    length = radius - width * 1.55
    nx, ny = cx + length * math.cos(a), cy + length * math.sin(a)
    nw = width * 0.42
    d.line((cx, cy, nx, ny), fill=(255, 255, 255, 245), width=round(nw))
    d.ellipse((nx - nw / 2, ny - nw / 2, nx + nw / 2, ny + nw / 2), fill=(255, 255, 255, 245))
    hub = width * 0.62
    d.ellipse((cx - hub, cy - hub, cx + hub, cy + hub), fill=(255, 255, 255, 255))


def tile(size: int, margin: float = 0.0) -> Image.Image:
    """The whole icon: rounded tile with the gauge (desktop, legacy Android)."""
    s = size * SS
    inner = round(s * (1 - 2 * margin))
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    t = _background(inner, rounded=True)
    _gauge(t, inner / 2, inner * 0.53, inner * 0.33, inner * 0.105)
    img.alpha_composite(t, (round(s * margin), round(s * margin)))
    return img.resize((size, size), Image.LANCZOS)


def adaptive_background(size: int) -> Image.Image:
    return _background(size * SS, rounded=False).resize((size, size), Image.LANCZOS)


def adaptive_foreground(size: int) -> Image.Image:
    """The gauge alone, sized for the 66 dp safe zone of the 108 dp adaptive canvas."""
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    _gauge(img, s / 2, s * 0.515, s * 0.215, s * 0.07)
    return img.resize((size, size), Image.LANCZOS)


DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def main() -> None:
    for name, k in DENSITIES.items():
        folder = RES / f"mipmap-{name}"
        folder.mkdir(exist_ok=True)
        tile(round(48 * k), margin=1 / 48).save(folder / "ic_launcher.png", optimize=True)
        adaptive_background(round(108 * k)).save(folder / "ic_launcher_background.png", optimize=True)
        adaptive_foreground(round(108 * k)).save(folder / "ic_launcher_foreground.png", optimize=True)
    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@mipmap/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        '</adaptive-icon>\n',
        encoding="utf-8",
    )
    tile(256).save(ROOT / "agent" / "hud" / "editor" / "icon.png", optimize=True)
    print("icons written")


if __name__ == "__main__":
    main()
