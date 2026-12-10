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
    return Screen(id="home", name="Home", widgets=[
        _widget(registry, "home-clock", "clock", (0, 0, 4, 3), (0, 0, 5, 3)),
        _widget(registry, "home-switcher", "machine-switcher", (0, 3, 4, 1), (0, 3, 5, 1)),
        _widget(registry, "home-weather", "weather", (0, 4, 4, 2), (5, 0, 3, 2)),
        _widget(registry, "home-music", "music", (0, 6, 4, 2), (5, 2, 3, 2)),
    ])


def processes(registry) -> Screen:
    return Screen(id="processes", name="Processes", builtIn="processes", widgets=[
        _widget(registry, "proc-list", "process-list", (0, 0, 4, 6), (0, 0, 6, 4)),
        _widget(registry, "proc-cpu", "cpu", (0, 6, 2, 2), (6, 0, 2, 2), showCores=False),
        _widget(registry, "proc-memory", "memory", (2, 6, 2, 2), (6, 2, 2, 2)),
    ])


def resources(registry, machine_id: str, caps: Capabilities) -> Screen:
    """This machine's Resources screen: a Battery tile only on machines with a battery."""
    widgets = [
        _widget(registry, "res-cpu", "cpu", (0, 0, 4, 2), (0, 0, 4, 2)),
        _widget(registry, "res-memory", "memory", (0, 2, 2, 2), (4, 0, 2, 2)),
        _widget(registry, "res-gpu", "gpu", (2, 2, 2, 2), (6, 0, 2, 2)),
        _widget(registry, "res-temps", "temperatures", (0, 4, 2, 2), (0, 2, 2, 2)),
        _widget(registry, "res-disks", "disks", (2, 4, 2, 2), (2, 2, 2, 2)),
    ]
    if caps.battery:
        widgets += [
            _widget(registry, "res-network", "network", (0, 6, 2, 2), (4, 2, 2, 2)),
            _widget(registry, "res-battery", "battery", (2, 6, 2, 2), (6, 2, 2, 2)),
        ]
    else:
        widgets.append(_widget(registry, "res-network", "network", (0, 6, 4, 2), (4, 2, 4, 2)))
    return Screen(id=f"res-{machine_id}", name="Resources", builtIn="resources", widgets=widgets)


def shared_section(registry) -> SharedSection:
    return SharedSection(screens=[home(registry), processes(registry), MachineSlot(kind="machineSlot")])


def machine_section(registry, machine_id: str, name: str, caps: Capabilities) -> MachineSection:
    return MachineSection(name=name[:40] or "Computer", capabilities=caps,
                          screens=[resources(registry, machine_id, caps)])


def layout(registry, machine_id: str, name: str, caps: Capabilities) -> Layout:
    return Layout(shared=shared_section(registry),
                  machines={machine_id: machine_section(registry, machine_id, name, caps)})
