"""Pre-built screens (SCREENS-AND-WIDGETS §5): Home and Processes (shared), Resources (per machine).

Placements are given for both orientations (portrait 4×8, landscape 8×4) as (x, y, w, h).
"""

from __future__ import annotations

from typing import Any

from .model import (Capabilities, Layout, MachineSection, MachineSlot, Placement, Screen, SharedSection, Widget,
                    default_settings)

P = tuple[int, int, int, int]


def _widget(registry: dict[str, dict[str, Any]], wid: str, wtype: str, portrait: P | None, landscape: P | None,
            **settings: Any) -> Widget:
    def place(p: P | None) -> Placement | None:
        return Placement(x=p[0], y=p[1], w=p[2], h=p[3]) if p else None

    return Widget(id=wid, type=wtype, portrait=place(portrait), landscape=place(landscape),
                  settings={**default_settings(registry[wtype]), **settings})


def home(registry) -> Screen:
    """The user's mockup (2026-12-11): the top bar (weather, Full Clock / Now Playing, computer, battery, settings)
    over a screen-filling 12-hour clock, which makes room for the music bar only while the computer plays."""
    clock = dict(hour24=False, dateFormat="EEEE, MMM d")
    return Screen(id="home", name="Home", showTopBar=True, widgets=[
        _widget(registry, "home-clock", "clock", (0, 0, 4, 8), (0, 0, 8, 4), **clock),
    ])


def processes(registry) -> Screen:
    """The mockup's task monitor: CPU and memory cards with their charts over the process list."""
    return Screen(id="processes", name="Processes", builtIn="processes", showTopBar=True, widgets=[
        _widget(registry, "proc-cpu", "cpu", (0, 0, 4, 1), (0, 0, 4, 1), showCores=False),
        _widget(registry, "proc-memory", "memory", (0, 1, 4, 1), (4, 0, 4, 1)),
        _widget(registry, "proc-list", "process-list", (0, 2, 4, 6), (0, 1, 8, 3)),
    ])


def resources(registry, machine_id: str, caps: Capabilities) -> Screen:
    """This machine's Resources screen, the mockup's four cards: CPU (with its cores), memory, storage, network.
    GPU, temperatures and battery are in the editor's widget list for whoever wants them."""
    del caps  # the same four cards on every machine
    return Screen(id=f"res-{machine_id}", name="Resources", builtIn="resources", showTopBar=True, widgets=[
        _widget(registry, "res-cpu", "cpu", (0, 0, 4, 2), (0, 0, 4, 2), showCores=True),
        _widget(registry, "res-memory", "memory", (0, 2, 4, 2), (4, 0, 4, 2)),
        _widget(registry, "res-disks", "disks", (0, 4, 4, 2), (0, 2, 4, 2)),
        _widget(registry, "res-network", "network", (0, 6, 4, 2), (4, 2, 4, 2)),
    ])


def shared_section(registry) -> SharedSection:
    return SharedSection(screens=[home(registry), processes(registry), MachineSlot(kind="machineSlot")])


def machine_section(registry, machine_id: str, name: str, caps: Capabilities) -> MachineSection:
    return MachineSection(name=name[:40] or "Computer", capabilities=caps,
                          screens=[resources(registry, machine_id, caps)])


def layout(registry, machine_id: str, name: str, caps: Capabilities) -> Layout:
    return Layout(shared=shared_section(registry),
                  machines={machine_id: machine_section(registry, machine_id, name, caps)})
