"""The layout document (SCREENS-AND-WIDGETS §6): pydantic models for its shape, and `check()` for its rules.

The models reject unknown fields and limit every text; `check()` then applies the rules that need the widget
registry or the whole document: known widget types, inside the grid, no overlaps, sizes within min/max, settings
that fit the registry, exactly one machine slot, the pre-built screens present, unique ids. Every problem comes
back as one plain sentence naming the screen and widget, for the editor and the log.
"""

from __future__ import annotations

import builtins
import json
import re
from pathlib import Path
from typing import Annotated, Any, Literal

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

Id = Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9_-]{1,64}$")]
Name = Annotated[str, StringConstraints(min_length=1, max_length=40)]
Color = Annotated[str, StringConstraints(pattern=r"^#[0-9A-Fa-f]{6}$")]
Stamp = Annotated[str, StringConstraints(max_length=40)]  # ISO-8601 UTC, e.g. 2026-12-10T14:03:11Z

# Phone grid (SCREENS-AND-WIDGETS §1): columns × rows, for the Huawei's 18:9 screen. Phones with another shape are
# a backlog item: rows will then come from the phone's aspect ratio.
GRID = {"portrait": (4, 8), "landscape": (8, 4)}

MAX_SCREENS = 30
MAX_WIDGETS = 40  # per screen; the editor warns above ~12 (PLAN risks)


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class Placement(_Strict):
    x: int = Field(ge=0, le=15)
    y: int = Field(ge=0, le=15)
    w: int = Field(ge=1, le=16)
    h: int = Field(ge=1, le=16)


class Widget(_Strict):
    id: Id
    type: Annotated[str, StringConstraints(max_length=40)]
    portrait: Placement | None = None  # None: hidden in this orientation
    landscape: Placement | None = None
    settings: dict[Annotated[str, StringConstraints(max_length=40)], Any] = Field(default_factory=dict,
                                                                                  max_length=40)


class Screen(_Strict):
    id: Id
    name: Name
    builtIn: Literal["processes", "resources"] | None = None
    hidden: bool = False
    background: Color = "#000000"
    showTopBar: bool = False
    widgets: list[Widget] = Field(default_factory=list, max_length=MAX_WIDGETS)


class MachineSlot(_Strict):
    """Marks where the selected machine's screens go among the shared screens."""

    id: Id = "machine-screens"
    kind: Literal["machineSlot"]


class Weather(_Strict):
    name: Annotated[str, StringConstraints(max_length=80)]
    lat: float = Field(ge=-90, le=90)
    lon: float = Field(ge=-180, le=180)
    units: Literal["metric", "imperial"] = "metric"


class NightDim(_Strict):
    enabled: bool = False
    start: Annotated[str, StringConstraints(pattern=r"^([01]\d|2[0-3]):[0-5]\d$")] = Field("23:00", alias="from")
    to: Annotated[str, StringConstraints(pattern=r"^([01]\d|2[0-3]):[0-5]\d$")] = "07:00"
    brightness: int = Field(10, ge=0, le=100)

    model_config = ConfigDict(extra="forbid", populate_by_name=True)


class DarkOff(_Strict):
    """Screen off after `minutes` in the dark, on again when the light comes back (SCREENS-AND-WIDGETS §5)."""
    enabled: bool = False
    minutes: int = Field(5, ge=1, le=60)
    darkLux: int = Field(3, ge=1, le=200)  # below this the room is dark; above it the screen comes on again


class BatteryCare(_Strict):
    """The phone's heat guard and charge reminder (SCREENS-AND-WIDGETS §5): warn (dim) at `warnC`, screen off at `offC`
    until it has cooled 2 degrees below `warnC`; optionally remind to unplug at `unplugAt` % and plug in at `plugAt` %."""
    heat: bool = True
    warnC: int = Field(40, ge=30, le=50)
    offC: int = Field(45, ge=35, le=60)
    reminder: bool = False
    unplugAt: int = Field(80, ge=50, le=100)
    plugAt: int = Field(50, ge=5, le=80)

    @model_validator(mode="after")
    def _ordered(self):
        if self.offC <= self.warnC:
            raise ValueError("offC must be above warnC")
        if self.plugAt >= self.unplugAt:
            raise ValueError("plugAt must be below unplugAt")
        return self


class PhoneOptions(_Strict):
    rotation: Literal["auto", "portrait", "landscape"] = "auto"
    homeAfterSeconds: int = Field(0, ge=0, le=3600)  # 0: off
    nightDim: NightDim = Field(default_factory=NightDim)
    # The mockup's colour sets: the two background glows and the accent (SCREENS-AND-WIDGETS §5). Set in the
    # editor or on the phone; it travels with the shared section.
    theme: Literal["aurora", "sunset", "ocean"] = "aurora"
    darkOff: DarkOff = Field(default_factory=DarkOff)
    battery: BatteryCare = Field(default_factory=BatteryCare)


class SensorInfo(_Strict):
    id: Annotated[str, StringConstraints(max_length=120)]
    name: Annotated[str, StringConstraints(max_length=80)]
    hw: Annotated[str, StringConstraints(max_length=80)] = ""


class Sensors(_Strict):
    available: bool = False
    list: builtins.list[SensorInfo] = Field(default_factory=builtins.list, max_length=200)


class Capabilities(_Strict):
    """Written only by the machine itself (providers/capabilities.py)."""

    gpu: Literal["nvidia", "amd", "intel", "other", "none"] = "none"
    gpus: list[Annotated[str, StringConstraints(max_length=80)]] = Field(default_factory=list, max_length=8)
    cores: int = Field(1, ge=1, le=1024)
    battery: bool = False
    drives: list[Annotated[str, StringConstraints(max_length=8)]] = Field(default_factory=list, max_length=26)
    sensors: Sensors = Field(default_factory=Sensors)
    media: bool = True
    volume: bool = True


class SectionMeta(_Strict):
    revision: int = Field(0, ge=0)
    updatedAt: Stamp = ""
    updatedBy: Annotated[str, StringConstraints(max_length=64)] = ""


class SharedSection(SectionMeta):
    screens: list[Screen | MachineSlot] = Field(max_length=MAX_SCREENS)
    weather: Weather | None = None
    phone: PhoneOptions = Field(default_factory=PhoneOptions)


class MachineSection(SectionMeta):
    name: Name
    capabilities: Capabilities = Field(default_factory=Capabilities)
    screens: list[Screen] = Field(default_factory=list, max_length=MAX_SCREENS)


class Layout(_Strict):
    version: Literal[1] = 1
    shared: SharedSection
    machines: dict[Id, MachineSection] = Field(default_factory=dict, max_length=8)


def dump(model: BaseModel) -> dict[str, Any]:
    return model.model_dump(mode="json", by_alias=True)


# --- the widget registry ---------------------------------------------------------------------------------------


def registry_path() -> Path:
    """shared/widgets.json in the source tree; next to the package when packaged (phase 7 copies it there)."""
    here = Path(__file__).resolve()
    for candidate in (here.parent.parent / "widgets.json", here.parents[3] / "shared" / "widgets.json"):
        if candidate.exists():
            return candidate
    raise FileNotFoundError("widgets.json (the widget registry) not found")


def load_registry(path: Path | None = None) -> dict[str, dict[str, Any]]:
    data = json.loads((path or registry_path()).read_text(encoding="utf-8"))
    return {w["type"]: w for w in data["widgets"]}


def default_settings(spec: dict[str, Any]) -> dict[str, Any]:
    return {s["key"]: s["default"] for s in spec.get("settings", [])}


# --- the rules -------------------------------------------------------------------------------------------------

_COLOR = re.compile(r"^#[0-9A-Fa-f]{6}$")
_DRIVE = re.compile(r"^[A-Za-z]:$")


def _check_setting(spec: dict[str, Any], value: Any) -> str | None:
    """None if value fits the setting's definition, else what is wrong."""
    kind = spec["type"]
    if kind == "bool":
        return None if isinstance(value, bool) else "must be true or false"
    if kind == "number":
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            return "must be a number"
        if not spec.get("min", value) <= value <= spec.get("max", value):
            return f"must be between {spec.get('min')} and {spec.get('max')}"
        return None
    if kind == "choice":
        return None if value in spec["options"] else f"must be one of {', '.join(map(str, spec['options']))}"
    if kind == "text":
        ok = isinstance(value, str) and len(value) <= spec.get("maxLength", 100)
        return None if ok else f"must be text of at most {spec.get('maxLength', 100)} characters"
    if kind == "color":
        return None if isinstance(value, str) and _COLOR.match(value) else "must be a colour like #FFFFFF"
    if kind == "sensors":
        ok = isinstance(value, list) and len(value) <= 50 and all(isinstance(v, str) and len(v) <= 120 for v in value)
        return None if ok else "must be a list of sensor ids"
    if kind == "drives":
        ok = isinstance(value, list) and len(value) <= 26 and all(isinstance(v, str) and _DRIVE.match(v) for v in value)
        return None if ok else 'must be a list of drive letters like "C:"'
    return f"has an unknown setting type {kind!r}"


def _check_screen(screen: Screen, where: str, registry: dict[str, dict[str, Any]], problems: list[str]) -> None:
    at = f'Screen "{screen.name}" ({where})'
    seen_ids: set[str] = set()
    for orientation, (cols, rows) in GRID.items():
        taken: dict[tuple[int, int], str] = {}
        for w in screen.widgets:
            p: Placement | None = getattr(w, orientation)
            if p is None:
                continue
            label = f'{at}: widget "{w.id}" ({w.type}), {orientation}'
            if p.x + p.w > cols or p.y + p.h > rows:
                problems.append(f"{label}: goes past the {cols}×{rows} grid (at {p.x},{p.y} size {p.w}×{p.h})")
                continue
            spec = registry.get(w.type)
            if spec:
                lo, hi = spec["minSize"], spec["maxSize"]
                if not (lo["w"] <= p.w <= hi["w"] and lo["h"] <= p.h <= hi["h"]):
                    problems.append(f"{label}: size {p.w}×{p.h} is outside {lo['w']}×{lo['h']} – {hi['w']}×{hi['h']}")
            for cx in range(p.x, p.x + p.w):
                for cy in range(p.y, p.y + p.h):
                    other = taken.get((cx, cy))
                    if other is not None:
                        problems.append(f'{label}: overlaps widget "{other}" at cell {cx},{cy}')
                        break
                    taken[(cx, cy)] = w.id
                else:
                    continue
                break
    for w in screen.widgets:
        label = f'{at}: widget "{w.id}"'
        if w.id in seen_ids:
            problems.append(f"{label}: the id is used twice on this screen")
        seen_ids.add(w.id)
        spec = registry.get(w.type)
        if spec is None:
            problems.append(f"{label}: unknown widget type {w.type!r}")
            continue
        defs = {s["key"]: s for s in spec.get("settings", [])}
        for key, value in w.settings.items():
            if key not in defs:
                problems.append(f'{label} ({w.type}): unknown setting "{key}"')
                continue
            err = _check_setting(defs[key], value)
            if err:
                problems.append(f'{label} ({w.type}): setting "{key}" {err}')


def check_shared(section: SharedSection, registry: dict[str, dict[str, Any]]) -> list[str]:
    problems: list[str] = []
    slots = [s for s in section.screens if isinstance(s, MachineSlot)]
    if len(slots) != 1:
        problems.append(f"The shared screens need exactly one machine-screens slot (found {len(slots)})")
    screens = [s for s in section.screens if isinstance(s, Screen)]
    if not any(s.builtIn == "processes" for s in screens):
        problems.append('The pre-built "Processes" screen is missing: it can be hidden, not deleted')
    if sum(s.builtIn == "processes" for s in screens) > 1:
        problems.append('There is more than one pre-built "Processes" screen')
    if any(s.builtIn == "resources" for s in screens):
        problems.append('A pre-built "Resources" screen belongs to a machine, not to the shared screens')
    for s in screens:
        _check_screen(s, "shared", registry, problems)
    return problems


def check_machine(machine_id: str, section: MachineSection, registry: dict[str, dict[str, Any]]) -> list[str]:
    problems: list[str] = []
    where = f"{section.name}'s screens"
    n = sum(s.builtIn == "resources" for s in section.screens)
    if n != 1:
        problems.append(f'{section.name} needs exactly one pre-built "Resources" screen (found {n}): '
                        "it can be hidden, not deleted")
    if any(s.builtIn == "processes" for s in section.screens):
        problems.append(f'The pre-built "Processes" screen belongs to the shared screens, not to {section.name}')
    for s in section.screens:
        _check_screen(s, where, registry, problems)
    return problems


def check(layout: Layout, registry: dict[str, dict[str, Any]]) -> list[str]:
    """Every rule; [] means the layout is good."""
    problems = check_shared(layout.shared, registry)
    for mid, section in layout.machines.items():
        problems += check_machine(mid, section, registry)
    ids: dict[str, str] = {}
    for where, screens in [("shared", layout.shared.screens)] + [
            (s.name, s.screens) for s in layout.machines.values()]:
        for s in screens:
            if s.id in ids:
                problems.append(f'Screen id "{s.id}" is used twice ({ids[s.id]} and {where})')
            ids[s.id] = where
    return problems


def validation_messages(err: Exception) -> list[str]:
    """pydantic's errors as plain sentences: 'shared › screens › 0 › name: String should have at most 40 characters'."""
    from pydantic import ValidationError

    if not isinstance(err, ValidationError):
        return [str(err)]
    out = []
    for e in err.errors()[:20]:
        loc = " › ".join(str(x) for x in e["loc"]) or "document"
        out.append(f"{loc}: {e['msg']}")
    return out
