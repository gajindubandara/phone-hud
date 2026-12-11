from hud.providers import capabilities, media, temps

# A trimmed copy of LibreHardwareMonitor's data.json layout (root › computer › hardware › group › sensor).
LHM = {
    "id": 0, "Text": "Sensor", "Children": [{
        "id": 1, "Text": "MY-LAPTOP", "Children": [
            {"id": 2, "Text": "Intel Core i5", "Children": [
                {"id": 3, "Text": "Temperatures", "Children": [
                    {"id": 4, "Text": "CPU Package", "Value": "52.0 °C", "SensorId": "/intelcpu/0/temperature/0",
                     "Type": "Temperature", "Children": []},
                    {"id": 5, "Text": "Core #1", "Value": "49,5 °C", "SensorId": "/intelcpu/0/temperature/1",
                     "Type": "Temperature", "Children": []},
                ]},
                {"id": 6, "Text": "Load", "Children": [
                    {"id": 7, "Text": "CPU Total", "Value": "12.0 %", "SensorId": "/intelcpu/0/load/0",
                     "Type": "Load", "Children": []},
                ]},
            ]},
            {"id": 8, "Text": "Samsung SSD", "Children": [
                {"id": 9, "Text": "Temperatures", "Children": [
                    # an older version: no Type, no SensorId
                    {"id": 10, "Text": "Temperature", "Value": "38.0 °C", "Children": []},
                ]},
            ]},
        ],
    }],
}


def test_lhm_parse_keeps_only_temperatures():
    got = temps.parse(LHM)
    assert got == [
        {"id": "/intelcpu/0/temperature/0", "name": "CPU Package", "hw": "Intel Core i5", "c": 52.0},
        {"id": "/intelcpu/0/temperature/1", "name": "Core #1", "hw": "Intel Core i5", "c": 49.5},
        {"id": "Samsung SSD/Temperature", "name": "Temperature", "hw": "Samsung SSD", "c": 38.0},
    ]


def test_lhm_parse_survives_junk():
    assert temps.parse({}) == []
    assert temps.parse({"Children": [{"Children": [{"Text": "x", "Value": "n/a"}]}]}) == []


def test_temps_unavailable_is_cheap(monkeypatch):
    calls = []
    monkeypatch.setattr(temps, "listening", lambda: calls.append(1) or False)
    s = temps.TempsSampler()
    s.open()
    assert s.sample() == {"available": False, "sensors": []}
    for _ in range(5):
        s.sample()
    assert len(calls) == 1  # no new probe until RETRY_S has passed


def test_app_names():
    assert media.app_name("Spotify.exe") == "Spotify"
    assert media.app_name("MSTeams_8wekyb3d8bbwe!MSTeams") == "Teams"
    assert media.app_name("msedge.exe") == "Edge"
    assert media.app_name("308046B0AF4A39CB") == "308046B0AF4A39CB"  # unknown ids stay as they are


def test_gpu_kind():
    assert capabilities.gpu_kind(["NVIDIA GeForce RTX 4070", "Intel(R) UHD Graphics"]) == "nvidia"
    assert capabilities.gpu_kind(["AMD Radeon RX 7800"]) == "amd"
    assert capabilities.gpu_kind(["Intel(R) Graphics"]) == "intel"
    assert capabilities.gpu_kind([]) == "none"


def test_web_app_name_from_shortcut(tmp_path, monkeypatch):
    folder = tmp_path / "Microsoft" / "Windows" / "Start Menu" / "Programs" / "Chrome Apps"
    folder.mkdir(parents=True)
    aumid = "Chrome._crx_pjibgcllelbfgfagdaldikeohf"
    (folder / "Spotify.lnk").write_bytes(b"\x4c\x00\x00\x00junk" + aumid.encode("utf-16-le") + b"\x00\x00more")
    (folder / "Other.lnk").write_bytes(b"\x4c\x00\x00\x00nothing here")
    monkeypatch.setenv("APPDATA", str(tmp_path))
    monkeypatch.setenv("PROGRAMDATA", str(tmp_path / "none"))
    media._shortcut_names.clear()
    assert media.app_name(aumid) == "Chrome"  # before the lookup
    assert media.shortcut_name(aumid) == "Spotify"
    assert media.app_name(aumid) == "Spotify"
    assert media.shortcut_name("Chrome._crx_unknown") is None
    assert media.app_name("Chrome._crx_unknown") == "Chrome"


def test_media_holds_a_playing_app_through_a_short_dropout(monkeypatch):
    import asyncio

    spotify = {"active": True, "app": "Spotify", "title": "A", "playing": True}
    teams = {"active": True, "app": "Teams", "title": "Microsoft Teams", "playing": False}
    readings = [spotify, teams, teams, {**spotify, "title": "B"}, teams, teams]
    clock = [0.0]
    monkeypatch.setattr(media.time, "monotonic", lambda: clock[0])

    async def go():
        s = media.MediaSampler()
        s.shown, s.playing_seen, s.session_dirty = None, 0.0, False

        async def fake_read():
            return readings.pop(0)

        s._read = fake_read
        clock[0] = 10.0
        assert (await s.sample())["title"] == "A"
        clock[0] = 10.5
        assert (await s.sample())["title"] == "A"  # Spotify vanished for a moment: still shown
        clock[0] = 11.0
        assert (await s.sample())["title"] == "A"
        clock[0] = 11.5
        assert (await s.sample())["title"] == "B"  # back, next song
        clock[0] = 12.0
        assert (await s.sample())["title"] == "B"
        clock[0] = 20.0
        assert (await s.sample())["app"] == "Teams"  # gone for longer than the grace period: switch

    asyncio.run(go())
