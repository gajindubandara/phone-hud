"""Updates (updates.py): only a manifest signed with the release key counts, and only a matching installer runs."""

import base64
import hashlib
import json

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

from hud import updates
from tests.test_editor import CHANGE, ORIGIN, apps, ed  # noqa: F401  (fixtures)

KEY = Ed25519PrivateKey.generate()
PUB = base64.b64encode(KEY.public_key().public_bytes(serialization.Encoding.Raw,
                                                     serialization.PublicFormat.Raw)).decode()
SETUP = b"MZ fake installer"
APK = b"PK fake apk"


def entry(name, data):
    return {"name": name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def release(version="0.10.0", key=KEY, setup=SETUP):
    body = json.dumps({"version": version, "date": "2026-12-12", "notes": "New things",
                       "files": {"windows": entry(f"HUD-Setup-{version}.exe", setup),
                                 "android": entry(f"HUD-{version}.apk", APK)}}).encode()
    return body, base64.b64encode(key.sign(body)).decode()


def fake_github(body, sig, setup=SETUP):
    asked = []

    def fetch(url, limit):
        asked.append(url)
        if url.endswith("latest.json"):
            return body
        if url.endswith("latest.json.sig"):
            return sig.encode()
        if url.endswith(".exe"):
            return setup
        raise AssertionError(url)

    return fetch, asked


def test_versions_compare_as_numbers():
    assert updates.newer("0.10.0", "0.9.1") and not updates.newer("0.9.1", "0.10.0")
    assert not updates.newer("1.0.0", "1.0.0")


def test_a_signed_newer_release_is_offered_and_installed(tmp_path, hud_home):
    body, sig = release()
    fetch, asked = fake_github(body, sig)
    u = updates.Updates(fetch, PUB, current="0.9.1")
    assert u.check() is True
    st = u.state()
    assert st["available"] and st["latest"]["version"] == "0.10.0" and st["latest"]["notes"] == "New things"
    assert asked[0] == updates.LATEST + "latest.json"
    ran = []
    u.install(run=ran.append)
    assert ran and ran[0].name == "HUD-Setup-0.10.0.exe" and ran[0].read_bytes() == SETUP
    assert asked[-1] == "https://github.com/gajindubandara/phone-hud/releases/download/v0.10.0/HUD-Setup-0.10.0.exe"
    assert u.status == "installing"


def test_nothing_offered_when_up_to_date():
    body, sig = release("0.9.1")
    u = updates.Updates(fake_github(body, sig)[0], PUB, current="0.9.1")
    assert u.check() is False and u.state()["available"] is False and u.status == "idle"


def test_a_wrong_signature_or_changed_manifest_is_refused():
    body, _ = release()
    _, other = release(key=Ed25519PrivateKey.generate())  # signed by someone else
    u = updates.Updates(fake_github(body, other)[0], PUB, current="0.9.1")
    assert u.check() is False and u.status == "error" and "signature" in u.error
    body, sig = release()
    changed = body.replace(b"0.10.0", b"0.10.1")  # same signature, other bytes
    u = updates.Updates(fake_github(changed, sig)[0], PUB, current="0.9.1")
    assert u.check() is False and "signature" in u.error


def test_a_changed_installer_is_not_run(hud_home):
    body, sig = release()
    u = updates.Updates(fake_github(body, sig, setup=b"MZ something else")[0], PUB, current="0.9.1")
    assert u.check()
    ran = []
    u.install(run=ran.append)
    assert ran == [] and u.status == "error" and "doesn't match" in u.error


def test_bad_names_in_a_signed_manifest_are_refused():
    body = json.dumps({"version": "0.10.0", "files": {"windows": entry("..\\evil.exe", SETUP),
                                                       "android": entry("HUD-0.10.0.apk", APK)}}).encode()
    sig = base64.b64encode(KEY.sign(body)).decode()
    u = updates.Updates(fake_github(body, sig)[0], PUB, current="0.9.1")
    assert u.check() is False and "description" in u.error


def test_editor_update_routes(apps, monkeypatch):
    _, e = apps
    body, sig = release()
    u = updates.Updates(fake_github(body, sig)[0], PUB, current="0.9.1")
    monkeypatch.setattr(updates, "UPDATES", u)
    assert e.get("/api/editor/update", headers=ORIGIN).json()["available"] is False
    r = e.post("/api/editor/update/check", headers=CHANGE)
    assert r.status_code == 200 and r.json()["latest"]["version"] == "0.10.0"
    r = e.post("/api/editor/update/later", headers=CHANGE)
    assert r.json()["later"] == "0.10.0"
    r = e.post("/api/editor/update/auto", headers=CHANGE, json={"on": False})
    assert r.json()["auto"] is False
    assert e.post("/api/editor/update/install", headers=ORIGIN).status_code == 403  # no token
