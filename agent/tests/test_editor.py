"""The editor listener (SECURITY §5) and its routes."""

import copy
import json

import pytest
from starlette.testclient import TestClient

from hud import editor_server
from hud.editor_server import create_editor_app
from hud.server import create_app
from tests.conftest import pair
from hud.settings import Settings

TOKEN = "test-token-123"
BASE = "http://127.0.0.1:47803"
ORIGIN = {"Origin": BASE}
CHANGE = {"Origin": BASE, "X-HUD-Editor": TOKEN}


@pytest.fixture
def apps():
    phone = create_app(Settings(id="abc", name="test-pc"))
    editor = create_editor_app(phone, 47803, TOKEN)
    with TestClient(phone, base_url="http://127.0.0.1:47801") as p:  # runs the lifespan: loads the layout
        pair(p)
        e = TestClient(editor, base_url=BASE)
        yield p, e


@pytest.fixture
def ed(apps):
    return apps[1]


def test_page_carries_the_token_and_strict_headers(ed):
    r = ed.get("/editor/")
    assert r.status_code == 200 and TOKEN in r.text and "{{TOKEN}}" not in r.text
    csp = r.headers["content-security-policy"]
    assert "script-src 'self'" in csp and "frame-ancestors 'none'" in csp
    assert r.headers["x-frame-options"] == "DENY"
    assert "access-control-allow-origin" not in r.headers
    assert ed.get("/", follow_redirects=False).headers["location"] == "/editor/"


def test_static_files_and_nothing_else(ed):
    assert ed.get("/editor/editor.js").headers["content-type"].startswith("text/javascript")
    assert ed.get("/editor/vendor/gridstack/gridstack-all.js").status_code == 200
    assert ed.get("/editor/../server.py").status_code == 404
    assert ed.get("/editor/vendor/gridstack/VERSION").status_code == 404


def test_host_must_be_the_editor_address(ed):
    assert ed.get("/api/editor/layout", headers={"Host": "evil.example:47803"}).status_code == 421
    assert ed.get("/api/editor/layout", headers={"Host": "127.0.0.1:47801"}).status_code == 421  # the phone port
    assert ed.get("/api/editor/layout", headers={"Host": "localhost:47803"}).status_code == 200


def test_changes_need_same_origin_and_token(ed):
    doc = ed.get("/api/editor/layout").json()
    body = {"shared": doc["shared"]}
    assert ed.put("/api/editor/layout", json=body).status_code == 403                     # no Origin, no token
    assert ed.put("/api/editor/layout", json=body, headers=ORIGIN).status_code == 403     # no token
    assert ed.put("/api/editor/layout", json=body,
                  headers={"Origin": "http://evil.example", "X-HUD-Editor": TOKEN}).status_code == 403
    assert ed.put("/api/editor/layout", json=body,
                  headers={"Origin": BASE, "X-HUD-Editor": "wrong"}).status_code == 403
    assert ed.put("/api/editor/layout", json=body, headers=CHANGE).status_code == 200
    assert ed.get("/api/editor/layout", headers={"Origin": "http://evil.example"}).status_code == 403


def test_save_bumps_only_changed_sections_and_reaches_the_phone(apps):
    phone, ed = apps
    doc = ed.get("/api/editor/layout").json()
    mid = "abc"
    machine_rev = doc["machines"][mid]["revision"]
    shared = copy.deepcopy(doc["shared"])
    shared["screens"][0]["name"] = "Start"
    r = ed.put("/api/editor/layout", json={"shared": shared, "machines": {mid: doc["machines"][mid]}}, headers=CHANGE)
    assert r.status_code == 200
    saved = r.json()
    assert saved["shared"]["revision"] == doc["shared"]["revision"] + 1
    assert saved["machines"][mid]["revision"] == machine_rev  # sent unchanged: same revision
    assert phone.get("/api/layout").json()["shared"]["screens"][0]["name"] == "Start"


def test_bad_save_lists_problems_and_saves_nothing(ed):
    doc = ed.get("/api/editor/layout").json()
    shared = copy.deepcopy(doc["shared"])
    shared["screens"][0]["widgets"][0]["portrait"] = {"x": 3, "y": 0, "w": 4, "h": 3}
    r = ed.put("/api/editor/layout", json={"shared": shared}, headers=CHANGE)
    assert r.status_code == 422 and any("goes past" in p for p in r.json()["problems"])
    assert ed.get("/api/editor/layout").json()["shared"]["revision"] == doc["shared"]["revision"]


def test_moving_a_screen_between_sections_saves_both(ed):
    doc = ed.get("/api/editor/layout").json()
    shared, mine = copy.deepcopy(doc["shared"]), copy.deepcopy(doc["machines"]["abc"])
    home = shared["screens"].pop(0)
    mine["screens"].append(home)
    r = ed.put("/api/editor/layout", json={"shared": shared, "machines": {"abc": mine}}, headers=CHANGE)
    assert r.status_code == 200
    out = r.json()
    assert [s["id"] for s in out["machines"]["abc"]["screens"]][-1] == "home"
    # The same screen id in two sections is refused.
    shared2 = copy.deepcopy(out["shared"])
    shared2["screens"].insert(0, home)
    r = ed.put("/api/editor/layout", json={"shared": shared2}, headers=CHANGE)
    assert r.status_code == 422 and any('"home" is used twice' in p for p in r.json()["problems"])


def test_export_import_round_trip(ed):
    exported = ed.get("/api/editor/export")
    assert "attachment" in exported.headers["content-disposition"]
    doc = json.loads(exported.content)
    doc["shared"]["screens"][0]["name"] = "Imported"
    r = ed.post("/api/editor/import", content=json.dumps(doc), headers={**CHANGE, "Content-Type": "application/json"})
    assert r.status_code == 200 and r.json()["shared"]["screens"][0]["name"] == "Imported"
    r = ed.post("/api/editor/import", content=b'{"version": 1}', headers={**CHANGE, "Content-Type": "application/json"})
    assert r.status_code == 422 and r.json()["problems"]
    big = b"{" + b" " * (1024 * 1024 + 10) + b"}"
    assert ed.post("/api/editor/import", content=big,
                   headers={**CHANGE, "Content-Type": "application/json"}).status_code == 413


def test_builtin_screens_for_reset(ed):
    assert ed.get("/api/editor/builtin/processes").json()["builtIn"] == "processes"
    assert ed.get("/api/editor/builtin/resources?machine=abc").json()["id"] == "res-abc"
    assert ed.get("/api/editor/builtin/resources?machine=nope").status_code == 404
    assert ed.get("/api/editor/builtin/other").status_code == 404


def test_weather_search(ed, monkeypatch):
    monkeypatch.setattr(editor_server, "_weather_search",
                        lambda q: [{"name": "Kandy", "where": "Central Province, Sri Lanka", "lat": 7.29, "lon": 80.63}])
    assert ed.get("/api/editor/weather/search?q=Kandy").json()[0]["name"] == "Kandy"
    assert ed.get("/api/editor/weather/search?q=K").status_code == 422


def test_phone_hello_gives_the_editor_its_frame(apps):
    phone, ed = apps
    assert ed.get("/api/editor/phone").json() == {}
    hello = {"width": 1440, "height": 720, "pixelRatio": 2.0, "orientation": "landscape", "appVersion": "0.1.0"}
    assert phone.post("/api/phone/hello", json=hello).status_code == 200
    got = ed.get("/api/editor/phone").json()
    assert (got["width"], got["height"]) == (720, 1440)  # portrait first
    assert phone.post("/api/phone/hello", json={**hello, "extra": 1}).status_code == 422


def test_editor_routes_are_not_on_the_phone_listener(apps):
    phone, _ = apps
    assert phone.get("/api/editor/layout").status_code == 404
    assert phone.get("/editor/").status_code == 404


def test_widgets_and_diag(ed):
    assert len(ed.get("/api/editor/widgets").json()["widgets"]) == 12
    d = ed.get("/api/editor/diag").json()
    assert "topics" in d and "agent" in d
