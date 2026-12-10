import pytest


@pytest.fixture(autouse=True)
def hud_home(tmp_path, monkeypatch):
    """Every test gets its own HUD folder: nothing touches the real %APPDATA%\\HUD."""
    monkeypatch.setenv("HUD_HOME", str(tmp_path / "hud-home"))
    return tmp_path / "hud-home"


def pair(client, device: str = "test-phone") -> str:
    """Pair a phone through the real route and make [client] send its key from now on."""
    auth = client.app.state.auth
    auth.open_pairing()
    r = client.post("/api/pair", json={"code": auth.pairing_status()["code"], "device": device})
    assert r.status_code == 200, r.text
    key = r.json()["key"]
    client.headers["Authorization"] = f"Bearer {key}"
    return key
