"""SECURITY §11: pairing, keys, lock-outs, TLS identity, discovery packets (phase 6)."""

import asyncio
import json
import logging
import re
import socket

import pytest
from starlette.testclient import TestClient

from hud import auth as auth_mod
from hud import discovery, tls
from hud.auth import Auth
from hud.editor_server import create_editor_app
from hud.server import create_app
from hud.settings import Settings
from tests.conftest import pair

TOKEN = "t" * 43
EDITOR = {"Origin": "http://127.0.0.1:47803", "X-HUD-Editor": TOKEN}


class Clock:
    def __init__(self):
        self.t = 1000.0

    def __call__(self):
        return self.t


@pytest.fixture
def clock():
    return Clock()


@pytest.fixture
def apps(hud_home, clock):
    a = Auth(hud_home, clock=clock)
    phone = create_app(Settings(id="abc", name="test-pc"), auth=a, allowed_hosts={"127.0.0.1", "192.168.1.10"})
    editor = create_editor_app(phone, 47803, TOKEN)
    with TestClient(phone, base_url="https://127.0.0.1:47801") as p:
        yield p, TestClient(editor, base_url="http://127.0.0.1:47803"), a


def code(a: Auth) -> str:
    return a.pairing_status()["code"]


# --- keys --------------------------------------------------------------------------------------------------------

def test_only_info_and_pair_are_open(apps):
    p, _, _ = apps
    assert p.get("/api/info").status_code == 200
    assert p.post("/api/pair", json={"code": "000000", "device": "x"}).status_code == 403  # closed, but reachable
    for method, path in [("GET", "/api/layout"), ("GET", "/api/processes"), ("GET", "/api/stream?topics=cpu"),
                         ("POST", "/api/processes/1234/end"), ("POST", "/api/media/toggle"), ("GET", "/api/diag"),
                         ("GET", "/api/capabilities"), ("POST", "/api/phone/hello"), ("GET", "/nope")]:
        r = p.request(method, path)
        assert r.status_code == 401, (method, path, r.status_code)
        assert r.headers["www-authenticate"] == "Bearer"


def test_key_works_wrong_key_and_removed_key_do_not(apps):
    p, ed, a = apps
    key = pair(p)
    assert p.get("/api/layout").status_code == 200
    assert p.get("/api/layout", headers={"Authorization": "Bearer " + key[:-1] + "x"}).status_code == 401
    assert p.get("/api/layout", headers={"Authorization": key}).status_code == 401  # no "Bearer"
    phone_id = a.phones[0].id
    assert ed.delete(f"/api/editor/phones/{phone_id}", headers=EDITOR).status_code == 200
    assert p.get("/api/layout").status_code == 401


def test_twenty_failures_lock_the_address_out(apps, clock):
    p, _, _ = apps
    key = pair(p)
    good = {"Authorization": f"Bearer {key}"}
    for _ in range(19):
        assert p.get("/api/layout", headers={"Authorization": "Bearer wrong"}).status_code == 401
    assert p.get("/api/layout", headers=good).status_code == 200
    assert p.get("/api/layout", headers={"Authorization": "Bearer wrong"}).status_code == 401  # the 20th
    assert p.get("/api/layout", headers=good).status_code == 429  # even the right key, for 5 minutes
    assert p.get("/api/info").status_code == 200  # info stays open
    clock.t += auth_mod.KEY_BLOCK_S + 1
    assert p.get("/api/layout", headers=good).status_code == 200


def test_failures_spread_over_time_do_not_lock(apps, clock):
    p, _, _ = apps
    key = pair(p)
    for _ in range(40):
        p.get("/api/layout", headers={"Authorization": "Bearer wrong"})
        clock.t += 4  # 15 a minute
    assert p.get("/api/layout", headers={"Authorization": f"Bearer {key}"}).status_code == 200


def test_removing_a_phone_ends_its_stream(apps):
    p, ed, a = apps
    pair(p)
    lines = []
    with p.stream("GET", "/api/stream?topics=system") as r:
        assert r.status_code == 200
        it = r.iter_lines()
        lines.append(next(it))  # "retry: 3000": the stream is open
        assert ed.delete(f"/api/editor/phones/{a.phones[0].id}", headers=EDITOR).status_code == 200
        lines.extend(it)  # ends instead of waiting forever
    assert lines[0].startswith("retry")


# --- pairing -----------------------------------------------------------------------------------------------------

def test_pairing_closed_wrong_codes_lock_and_code_is_one_use(apps, clock):
    p, _, a = apps
    assert p.post("/api/pair", json={"code": "123456", "device": "x"}).status_code == 403
    a.open_pairing()
    first = code(a)
    wrong = "000000" if first != "000000" else "111111"
    for _ in range(4):
        assert p.post("/api/pair", json={"code": wrong, "device": "x"}).status_code == 401
    assert p.post("/api/pair", json={"code": wrong, "device": "x"}).status_code == 401  # 5th: lock
    r = p.post("/api/pair", json={"code": first, "device": "x"})
    assert r.status_code == 429  # locked, and the old code is gone anyway
    clock.t += auth_mod.CODE_LOCK_S + 1
    assert code(a) != first or code(a) is None
    assert p.post("/api/pair", json={"code": first, "device": "x"}).status_code in (401, 403)
    new = code(a)
    r = p.post("/api/pair", json={"code": new, "device": "phone 1"})
    assert r.status_code == 200 and r.json()["machine"] == {"id": "abc", "name": "test-pc"}
    assert p.post("/api/pair", json={"code": new, "device": "phone 2"}).status_code == 403  # one use: closed


def test_pairing_window_closes_after_two_minutes(apps, clock):
    p, _, a = apps
    a.open_pairing()
    c = code(a)
    clock.t += auth_mod.PAIR_WINDOW_S + 1
    assert p.post("/api/pair", json={"code": c, "device": "x"}).status_code == 403


def test_at_most_four_phones(apps):
    p, _, a = apps
    for i in range(4):
        pair(p, f"phone {i}")
    a.open_pairing()
    assert p.post("/api/pair", json={"code": code(a), "device": "fifth"}).status_code == 409


def test_pair_body_is_strict(apps):
    p, _, a = apps
    a.open_pairing()
    c = code(a)
    for body in ({"code": "12345", "device": "x"}, {"code": "abcdef", "device": "x"}, {"code": c, "device": ""},
                 {"code": c, "device": "x" * 41}, {"code": c, "device": "a\nb"}, {"code": c, "device": "x", "k": 1}):
        assert p.post("/api/pair", json=body).status_code == 422, body
    assert a.pairing_open  # bad bodies don't use up the code


def test_only_hashes_are_stored_and_nothing_secret_is_logged(apps, hud_home, caplog):
    p, ed, a = apps
    caplog.set_level(logging.DEBUG)
    a.open_pairing()
    c = code(a)
    key = p.post("/api/pair", json={"code": c, "device": "my phone"}).json()["key"]
    stored = (hud_home / "phones.json").read_text(encoding="utf-8")
    assert key not in stored and "my phone" in stored
    assert key not in caplog.text and c not in caplog.text
    listed = ed.get("/api/editor/phones").json()["phones"]
    assert listed[0]["name"] == "my phone" and "hash" not in listed[0] and key not in json.dumps(listed)
    # A new Auth reads the same phones back.
    assert Auth(hud_home).check(key, "x").name == "my phone"


def test_editor_pairing_routes_need_the_token(apps):
    _, ed, a = apps
    assert ed.post("/api/editor/pairing/open").status_code == 403
    assert ed.post("/api/editor/pairing/open", headers={"Origin": "http://127.0.0.1:47803"}).status_code == 403
    r = ed.post("/api/editor/pairing/open", headers=EDITOR)
    assert r.status_code == 200 and r.json()["open"] and len(r.json()["code"]) == 6
    assert ed.get("/api/editor/pairing").json()["secondsLeft"] == auth_mod.PAIR_WINDOW_S
    assert ed.post("/api/editor/pairing/close", headers=EDITOR).json()["open"] is False
    assert ed.delete("/api/editor/phones/nope", headers=EDITOR).status_code == 404


def test_editor_token_is_no_phone_key_and_phone_key_is_no_editor_token(apps):
    p, ed, _ = apps
    key = pair(p)
    del p.headers["Authorization"]
    assert p.get("/api/layout", headers={"X-HUD-Editor": TOKEN}).status_code == 401
    r = ed.put("/api/editor/layout", json={}, headers={"Origin": "http://127.0.0.1:47803",
                                                        "Authorization": f"Bearer {key}"})
    assert r.status_code == 403


# --- host and origin ---------------------------------------------------------------------------------------------

def test_hosts_and_origins(apps):
    p, _, _ = apps
    pair(p)
    assert p.get("/api/layout", headers={"Host": "192.168.1.10:47801"}).status_code == 200  # the LAN address
    assert p.get("/api/layout", headers={"Host": "evil.example:47801"}).status_code == 421
    # Any Origin is refused, even this computer's own (the phone app never sends one).
    assert p.get("/api/layout", headers={"Origin": "https://127.0.0.1:47801"}).status_code == 403


def test_end_process_log_names_the_phone(apps, caplog, monkeypatch):
    from hud.providers import processes

    p, _, _ = apps
    pair(p, "Huawei")
    caplog.set_level(logging.INFO)
    r = p.post("/api/processes/4000000000/end", json={"name": "nothing.exe"})
    assert r.status_code in (404, 409)
    assert "by=Huawei" in caplog.text


# --- TLS identity ------------------------------------------------------------------------------------------------

def test_certificate_is_made_once_and_kept(tmp_path):
    a = tls.load_or_create(tmp_path / "tls", "pc")
    b = tls.load_or_create(tmp_path / "tls", "pc")
    assert a.fingerprint == b.fingerprint and len(a.fingerprint) == 64
    assert re.fullmatch(r"[0-9A-F]{4} [0-9A-F]{4}", a.check_code)
    assert a.check_code.replace(" ", "").lower() == a.fingerprint[:8]
    import ssl

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(a.cert, a.key)  # a usable server certificate and key
    (tmp_path / "tls" / "cert.pem").write_text("broken")
    c = tls.load_or_create(tmp_path / "tls", "pc")
    assert c.fingerprint != a.fingerprint  # unreadable → a new identity (phones must pair again)


@pytest.mark.skipif(not hasattr(__import__("os"), "add_dll_directory"), reason="Windows ACLs")
def test_private_key_is_for_this_user_only(tmp_path):
    import win32security

    ident = tls.load_or_create(tmp_path / "tls", "pc")
    sd = win32security.GetFileSecurity(str(ident.key), win32security.DACL_SECURITY_INFORMATION)
    dacl = sd.GetSecurityDescriptorDacl()
    assert dacl.GetAceCount() == 1
    assert sd.GetSecurityDescriptorControl()[0] & win32security.SE_DACL_PROTECTED


# --- discovery ---------------------------------------------------------------------------------------------------

def test_beacon_holds_only_the_five_fields():
    b = json.loads(discovery.beacon("abc", "Laptop", 47801))
    assert b == {"app": "hud", "id": "abc", "name": "Laptop", "port": 47801, "v": 1}


def test_probe_recognition():
    assert discovery.is_probe(b'{"app":"hud","probe":1}')
    assert not discovery.is_probe(b'{"app":"other","probe":1}')
    assert not discovery.is_probe(b"not json")
    assert not discovery.is_probe(b'{"app":"hud","probe":1,"pad":"' + b"x" * 600 + b'"}')


def test_probe_gets_an_answer_over_udp():
    async def run():
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.bind(("127.0.0.1", 0))
            free = s.getsockname()[1]
        b = discovery.Beacon("abc", "Laptop", 47801, free)
        await b.start()
        loop = asyncio.get_running_loop()
        got: asyncio.Future = loop.create_future()

        class P(asyncio.DatagramProtocol):
            def datagram_received(self, data, addr):
                if not got.done():
                    got.set_result(data)

        tr, _ = await loop.create_datagram_endpoint(P, local_addr=("127.0.0.1", 0))
        try:
            tr.sendto(b'{"app":"hud","probe":1}', ("127.0.0.1", free))
            data = await asyncio.wait_for(got, 3)
        finally:
            tr.close()
            await b.stop()
        return json.loads(data)

    assert asyncio.run(run())["id"] == "abc"


# --- USB ---------------------------------------------------------------------------------------------------------

def test_adb_device_list_parsing():
    from hud.usb import _short, parse_devices

    assert parse_devices("ABCD1234EFGH5678\tdevice\nemulator-5554\toffline\n") == {
        "ABCD1234EFGH5678": "device", "emulator-5554": "offline"}
    assert parse_devices("") == {}
    assert _short("ABCD1234EFGH5678") == "…5678"  # serials stay out of the log


def test_single_instance_per_data_folder(tmp_path):
    from hud import single

    a, b = tmp_path / "a", tmp_path / "b"
    assert single.acquire(a)
    assert not single.acquire(a)  # a second HUD on the same data folder
    assert single.acquire(b)  # a test agent with its own HUD_HOME
