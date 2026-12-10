import pytest


@pytest.fixture(autouse=True)
def hud_home(tmp_path, monkeypatch):
    """Every test gets its own HUD folder: nothing touches the real %APPDATA%\\HUD."""
    monkeypatch.setenv("HUD_HOME", str(tmp_path / "hud-home"))
    return tmp_path / "hud-home"
