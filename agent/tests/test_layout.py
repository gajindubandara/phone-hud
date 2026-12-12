import copy
import json

import pytest

from hud.layout import defaults, sync
from hud.layout.model import Capabilities, Layout, check, dump, load_registry
from hud.layout.store import LayoutError, LayoutStore

REG = load_registry()
ME = "aaaa1111"
OTHER = "bbbb2222"


def fresh(tmp_path, mid=ME, name="Laptop") -> LayoutStore:
    s = LayoutStore(tmp_path, mid, name, REG)
    s.load()
    return s


# --- registry and defaults ---------------------------------------------------------------------------------------


def test_registry_has_the_12_widgets_with_valid_defaults():
    assert set(REG) == {"clock", "machine-switcher", "weather", "music", "process-list", "cpu", "memory", "gpu",
                        "temperatures", "disks", "network", "battery"}
    for spec in REG.values():
        lo, hi, d = spec["minSize"], spec["maxSize"], spec["defaultSize"]
        assert lo["w"] <= d["w"] <= hi["w"] and lo["h"] <= d["h"] <= hi["h"], spec["type"]
        assert spec["topics"] or not spec["needsMachine"], spec["type"]


@pytest.mark.parametrize("battery", [True, False])
def test_defaults_pass_every_rule(battery):
    doc = defaults.layout(REG, ME, "Laptop", Capabilities(battery=battery))
    assert check(doc, REG) == []
    res = doc.machines[ME].screens[0]
    assert res.builtIn == "resources"
    assert [w.type for w in res.widgets] == ["cpu", "memory", "disks", "network"]  # the mockup's four cards


# --- the rules -----------------------------------------------------------------------------------------------------


def problems_after(change) -> list[str]:
    doc = dump(defaults.layout(REG, ME, "Laptop", Capabilities()))
    change(doc)
    return check(Layout.model_validate(doc), REG)


def home(doc):
    return doc["shared"]["screens"][0]  # one clock


def procs(doc):
    return doc["shared"]["screens"][1]  # cpu, memory, process list


def test_rule_inside_the_grid():
    def go(d):
        home(d)["widgets"][0]["portrait"] = {"x": 2, "y": 0, "w": 4, "h": 3}
    assert any("goes past the 4×8 grid" in p for p in problems_after(go))


def test_rule_no_overlaps():
    def go(d):
        procs(d)["widgets"][1]["portrait"] = {"x": 0, "y": 3, "w": 4, "h": 1}  # into the process list
    assert any("overlaps widget" in p and "proc-" in p for p in problems_after(go))


def test_rule_sizes_within_min_max():
    def go(d):
        home(d)["widgets"][0]["landscape"] = {"x": 0, "y": 3, "w": 1, "h": 1}  # clock min is 2×1
    assert any("outside 2×1" in p for p in problems_after(go))


def test_rule_known_types_and_settings():
    def go(d):
        w = home(d)["widgets"]
        w[0]["settings"]["hour24"] = "yes"
        w[0]["settings"]["font"] = "comic"
        w[0]["settings"]["nope"] = 1
        procs(d)["widgets"][2]["type"] = "toaster"
    found = " | ".join(problems_after(go))
    assert 'setting "hour24" must be true or false' in found
    assert 'setting "font" must be one of plain, digital' in found
    assert 'unknown setting "nope"' in found
    assert "unknown widget type 'toaster'" in found


def test_rule_one_machine_slot_and_prebuilt_screens():
    def go(d):
        d["shared"]["screens"] = [s for s in d["shared"]["screens"] if s.get("kind") != "machineSlot"]
        d["shared"]["screens"] = [s for s in d["shared"]["screens"] if s.get("builtIn") != "processes"]
        d["machines"][ME]["screens"] = []
    found = " | ".join(problems_after(go))
    assert "exactly one machine-screens slot (found 0)" in found
    assert '"Processes" screen is missing' in found
    assert 'exactly one pre-built "Resources" screen (found 0)' in found


def test_rule_hidden_orientation_is_fine():
    def go(d):
        procs(d)["widgets"][2]["landscape"] = None
    assert problems_after(go) == []


def test_unknown_fields_and_long_text_refused():
    doc = dump(defaults.layout(REG, ME, "Laptop", Capabilities()))
    doc["shared"]["screens"][0]["name"] = "x" * 41
    doc["shared"]["evil"] = True
    with pytest.raises(Exception):
        Layout.model_validate(doc)


# --- the store: files ----------------------------------------------------------------------------------------------


def test_fresh_start_creates_layout_json(tmp_path):
    s = fresh(tmp_path)
    doc = json.loads((tmp_path / "layout.json").read_text(encoding="utf-8"))
    names = [x.get("name") for x in doc["shared"]["screens"]]
    assert names == ["Home", "Processes", None]  # None: the machine slot
    assert list(doc["machines"]) == [ME] and doc["machines"][ME]["name"] == "Laptop"
    assert s.problem is None


def test_invalid_file_is_refused_kept_and_bak_used(tmp_path):
    s = fresh(tmp_path)
    s.set_capabilities({"gpu": "intel", "battery": True})  # a second save: layout.json.bak now holds a good copy
    broken = json.loads((tmp_path / "layout.json").read_text(encoding="utf-8"))
    broken["shared"]["screens"][0]["widgets"][0]["portrait"]["w"] = 9
    (tmp_path / "layout.json").write_text(json.dumps(broken), encoding="utf-8")

    s2 = fresh(tmp_path)
    assert s2.problem and "goes past the 4×8 grid" in s2.problem and "kept as layout.invalid-" in s2.problem
    assert list(tmp_path.glob("layout.invalid-*.json"))  # the user's file is kept, not overwritten
    assert check(Layout.model_validate(s2.doc), REG) == []


def test_unreadable_file_and_no_backup_falls_back_to_defaults(tmp_path):
    (tmp_path / "layout.json").write_text("{ not json", encoding="utf-8")
    s = fresh(tmp_path)
    assert s.problem and "Invalid JSON" in s.problem
    assert [x.get("name") for x in s.doc["shared"]["screens"]][:2] == ["Home", "Processes"]


def test_capabilities_bump_only_when_changed(tmp_path):
    s = fresh(tmp_path)
    rev = s.doc["machines"][ME]["revision"]
    assert s.set_capabilities({"gpu": "intel", "drives": ["C:"]})
    assert s.doc["machines"][ME]["revision"] == rev + 1
    assert not s.set_capabilities({"gpu": "intel", "drives": ["C:"]})
    assert s.doc["machines"][ME]["revision"] == rev + 1


def test_save_section_bumps_revision_and_refuses_bad(tmp_path):
    s = fresh(tmp_path)
    shared = copy.deepcopy(s.doc["shared"])
    shared["screens"][0]["name"] = "Start"
    saved = s.save_section("shared", shared)
    assert saved["revision"] == 1 and saved["updatedBy"] == ME and saved["updatedAt"].endswith("Z")
    shared["screens"] = shared["screens"][1:]  # delete Home: allowed
    assert s.save_section("shared", shared)["revision"] == 2
    shared["screens"] = [x for x in shared["screens"] if x.get("kind") != "machineSlot"]
    with pytest.raises(LayoutError) as e:
        s.save_section("shared", shared)
    assert "machine-screens slot" in str(e.value)
    assert s.doc["shared"]["revision"] == 2  # unchanged


# --- merging (CONNECTION §6) ---------------------------------------------------------------------------------------


def sec(rev, at="2026-12-10T10:00:00Z", by="a", **extra):
    return {"revision": rev, "updatedAt": at, "updatedBy": by, **extra}


def test_winner_rules():
    assert sync.winner(sec(3), sec(2))["revision"] == 3
    assert sync.winner(sec(2), sec(3))["revision"] == 3
    later = sec(2, at="2026-12-10T11:00:00Z", x=1)
    assert sync.winner(sec(2, x=2), later) is later
    assert sync.winner(later, sec(2, x=2)) is later
    first = sec(2, by="a", x=1)
    assert sync.winner(sec(2, by="b", x=2), first) is first
    assert sync.winner(first, sec(2, by="b", x=2)) is first
    a, b = sec(2, x=1), sec(2, x=2)  # same everything but content: both sides still agree
    assert sync.winner(a, b) is sync.winner(b, a)


def test_phone_brings_newer_shared_and_gets_what_it_lacks(tmp_path):
    s = fresh(tmp_path)
    phone_shared = copy.deepcopy(s.doc["shared"])
    phone_shared["screens"][0]["name"] = "Start"
    phone_shared.update(revision=5, updatedAt="2026-12-10T12:00:00Z", updatedBy=OTHER)
    reply = s.merge(phone_shared, {})
    assert s.doc["shared"]["screens"][0]["name"] == "Start"
    assert "shared" not in reply
    assert ME in reply["machines"]  # the phone hadn't seen this machine's section


def test_theme_set_on_the_phone_travels_and_bad_themes_are_refused(tmp_path):
    s = fresh(tmp_path)
    assert s.doc["shared"]["phone"]["theme"] == "aurora"  # the default
    phone_shared = copy.deepcopy(s.doc["shared"])
    phone_shared["phone"]["theme"] = "sunset"
    phone_shared.update(revision=phone_shared["revision"] + 1, updatedAt="2026-12-11T12:00:00Z", updatedBy="phone")
    s.merge(phone_shared, {})
    assert s.doc["shared"]["phone"]["theme"] == "sunset"
    bad = copy.deepcopy(s.doc["shared"])
    bad["phone"]["theme"] = "neon"
    bad["revision"] += 1
    with pytest.raises(LayoutError):
        s.merge(bad, {})
    assert s.doc["shared"]["phone"]["theme"] == "sunset"


def test_dark_off_defaults_and_limits():
    doc = dump(defaults.layout(REG, ME, "Laptop", Capabilities()))
    assert doc["shared"]["phone"]["darkOff"] == {"enabled": False, "minutes": 5, "darkLux": 3}
    for bad in ({"minutes": 0}, {"minutes": 61}, {"darkLux": 0}, {"darkLux": 201}, {"evil": 1}):
        d = copy.deepcopy(doc)
        d["shared"]["phone"]["darkOff"].update(bad)
        with pytest.raises(Exception):
            Layout.model_validate(d)


def test_battery_care_defaults_and_limits():
    doc = dump(defaults.layout(REG, ME, "Laptop", Capabilities()))
    assert doc["shared"]["phone"]["battery"] == {
        "heat": True, "warnC": 40, "offC": 45, "reminder": False, "unplugAt": 80, "plugAt": 50}
    bad_sets = ({"warnC": 29}, {"warnC": 51}, {"offC": 61}, {"offC": 40}, {"unplugAt": 49}, {"plugAt": 4},
                {"plugAt": 80, "unplugAt": 80}, {"evil": 1})
    for bad in bad_sets:
        d = copy.deepcopy(doc)
        d["shared"]["phone"]["battery"].update(bad)
        with pytest.raises(Exception):
            Layout.model_validate(d)


def test_agent_answers_with_its_newer_section(tmp_path):
    s = fresh(tmp_path)
    shared = copy.deepcopy(s.doc["shared"])
    shared["screens"][0]["name"] = "Mine"
    s.save_section("shared", shared)
    old = copy.deepcopy(s.doc["shared"])
    old.update(revision=0, updatedAt="", updatedBy="")
    old["screens"][0]["name"] = "Home"
    reply = s.merge(old, {ME: s.doc["machines"][ME]})
    assert reply["shared"]["screens"][0]["name"] == "Mine"
    assert reply["machines"] == {}  # same machine section on both: nothing to send


def test_phone_carries_another_machines_section(tmp_path):
    s = fresh(tmp_path)
    other = dump(defaults.machine_section(REG, OTHER, "Desktop", Capabilities(gpu="nvidia")))
    other.update(revision=3, updatedAt="2026-12-10T12:00:00Z", updatedBy=OTHER)
    s.merge(None, {OTHER: other})
    assert s.doc["machines"][OTHER]["name"] == "Desktop"
    assert json.loads((tmp_path / "layout.json").read_text(encoding="utf-8"))["machines"][OTHER]["revision"] == 3


def test_own_capabilities_survive_an_edit_made_elsewhere(tmp_path):
    s = fresh(tmp_path)
    s.set_capabilities({"gpu": "intel", "battery": True, "drives": ["C:", "D:"]})
    theirs = copy.deepcopy(s.doc["machines"][ME])
    theirs["screens"][0]["name"] = "Laptop stats"  # edited on the desktop's editor…
    theirs["capabilities"] = {"gpu": "none"}  # …with an old copy of the capabilities
    theirs.update(revision=theirs["revision"] + 1, updatedAt="2026-12-10T23:00:00Z", updatedBy=OTHER)
    reply = s.merge(None, {ME: theirs})
    mine = s.doc["machines"][ME]
    assert mine["screens"][0]["name"] == "Laptop stats"  # the edit is kept
    assert mine["capabilities"]["drives"] == ["C:", "D:"]  # the machine's own capabilities too
    assert reply["machines"][ME]["revision"] == theirs["revision"] + 1  # and the phone gets the corrected copy


def test_bad_section_refuses_the_whole_sync(tmp_path):
    s = fresh(tmp_path)
    before = copy.deepcopy(s.doc)
    good = copy.deepcopy(s.doc["shared"])
    good.update(revision=9)
    bad = dump(defaults.machine_section(REG, OTHER, "Desktop", Capabilities()))
    bad["screens"] = []  # no Resources screen
    with pytest.raises(LayoutError) as e:
        s.merge(good, {OTHER: bad})
    assert "Resources" in str(e.value)
    assert s.doc == before  # nothing stored


def test_screen_ids_must_stay_unique_across_sections(tmp_path):
    s = fresh(tmp_path)
    clash = dump(defaults.machine_section(REG, OTHER, "Desktop", Capabilities()))
    clash["screens"][0]["id"] = "home"  # same id as the shared Home screen
    clash.update(revision=1)
    with pytest.raises(LayoutError) as e:
        s.merge(None, {OTHER: clash})
    assert 'Screen id "home" is used twice' in str(e.value)
    assert OTHER not in s.doc["machines"]


def test_new_machines_resources_follow_its_hardware(tmp_path):
    s = fresh(tmp_path)
    screen = lambda st: st.doc["machines"][ME]["screens"][0]  # noqa: E731
    s.set_capabilities({"gpu": "intel", "battery": True})
    assert s.doc["machines"][ME]["capabilities"]["battery"] is True
    assert check(Layout.model_validate(s.doc), REG) == []
    # Later capability changes never rebuild a screen the user may have edited.
    screen(s)["name"] = "Mine"
    screen(s)["widgets"].pop()
    s.set_capabilities({"gpu": "intel", "battery": False})
    assert screen(s)["name"] == "Mine" and len(screen(s)["widgets"]) == 3
    # And on the next start (section already exists) nothing is rebuilt either.
    s2 = fresh(tmp_path)
    s2.set_capabilities({"gpu": "nvidia", "battery": False})
    assert len(screen(s2)["widgets"]) == 3
