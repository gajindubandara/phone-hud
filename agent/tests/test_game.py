"""The game topic (providers/game.py) and the editor's game list."""

import json

from hud.providers import game
from tests.test_editor import CHANGE, ORIGIN, apps, ed  # noqa: F401  (fixtures)

NONE: frozenset[str] = frozenset()


def test_what_counts_as_a_game():
    steam = r"C:\Program Files (x86)\Steam\steamapps\common\Hades\Hades.exe"
    assert game.is_game(steam, NONE, NONE, False) == "library"
    assert game.is_game(r"D:\XboxGames\Forza\Content\forza.exe", NONE, NONE, False) == "library"
    assert game.is_game(r"D:\Games\Doom\doom.exe", NONE, frozenset({r"d:\games\doom\doom.exe"}), False) == "gamebar"
    assert game.is_game(r"D:\Games\Doom\doom.exe", NONE, NONE, True) == "fullscreen"
    assert game.is_game(r"D:\Games\Doom\doom.exe", NONE, NONE, False) is None
    # never games: browsers fullscreen, launchers in library folders, Windows itself
    assert game.is_game(r"C:\Program Files\Google\Chrome\Application\chrome.exe", NONE, NONE, True) is None
    assert game.is_game(r"C:\Program Files (x86)\Steam\steamapps\common\x\steam.exe", NONE, NONE, False) is None
    assert game.is_game(r"C:\Windows\System32\dwm.exe", NONE, NONE, True) is None
    # the user's own list wins, even over "never"
    assert game.is_game(r"C:\Tools\vlc.exe", frozenset({"vlc.exe"}), NONE, False) == "list"


def test_game_name_from_title_or_exe():
    assert game.game_name("  Cyberpunk   2077 ", r"C:\g\Cyberpunk2077.exe") == "Cyberpunk 2077"
    assert game.game_name("", r"C:\g\Hades.exe") == "Hades"
    assert len(game.game_name("x" * 200, "a.exe")) == 60


def test_sampler_reads_and_stays_idle_without_a_game(monkeypatch):
    monkeypatch.setattr(game, "foreground", lambda: (0, ""))
    s = game.GameSampler(own=[])
    s.open()
    assert s.sample() == {"active": False}
    s.close()


def test_editor_game_list(apps, hud_home):
    _, e = apps
    r = e.get("/api/editor/games", headers=ORIGIN)
    assert r.status_code == 200 and r.json()["games"] == []
    r = e.put("/api/editor/games", headers=CHANGE, json={"games": ["Hades.exe", "hades.exe", "My Game.exe"]})
    assert r.status_code == 200 and r.json()["games"] == ["hades.exe", "my game.exe"]
    saved = json.loads((hud_home / "settings.json").read_text(encoding="utf-8"))
    assert saved["games"] == ["hades.exe", "my game.exe"]
    assert game.own_games == frozenset({"hades.exe", "my game.exe"})
    for bad in (["..\\evil.exe"], ["noexe"], ["a/b.exe"], ["x" * 81 + ".exe"]):
        assert e.put("/api/editor/games", headers=CHANGE, json={"games": bad}).status_code == 422
    assert e.put("/api/editor/games", headers=ORIGIN, json={"games": []}).status_code == 403  # no token
    game.set_own([])  # leave the module as other tests expect it


def _rtss_block(entries, entry_size=400, offset=64, version=0x00020014):
    """A fake RTSS shared memory block: header + app entries (pid, name, flags, time0, time1, frames, frame µs)."""
    from hud.providers import rtss

    buf = bytearray(offset + entry_size * max(len(entries), 1))
    rtss.HEADER.pack_into(buf, 0, rtss.SIGNATURE, version, entry_size, offset, len(entries), 0, 0, 0)
    for i, (pid, t0, t1, frames, frame_us) in enumerate(entries):
        rtss.ENTRY.pack_into(buf, offset + i * entry_size, pid, b"game.exe", 0, t0, t1, frames, frame_us)
    return bytes(buf)


def test_fps_from_rtss_memory():
    from hud.providers import rtss

    buf = _rtss_block([(111, 0, 0, 0, 0), (4242, 10_000, 11_000, 144, 6944), (77, 0, 500, 30, 0)])
    read = lambda at, n: buf[at:at + n]  # noqa: E731
    assert rtss.fps_from(read, len(buf), 4242) == 144.0  # 144 frames in 1000 ms
    assert rtss.fps_from(read, len(buf), 77) == 60.0
    assert rtss.fps_from(read, len(buf), 999) is None  # not a 3D app RTSS knows
    only_frame_time = _rtss_block([(5, 0, 0, 0, 16_667)])
    assert round(rtss.fps_from(lambda at, n: only_frame_time[at:at + n], len(only_frame_time), 5)) == 60
    bad = bytearray(buf)
    bad[0:4] = b"\0\0\0\0"  # not RTSS
    assert rtss.fps_from(lambda at, n: bytes(bad[at:at + n]), len(bad), 4242) is None
    old = _rtss_block([(4242, 0, 1000, 60, 0)], version=0x00010000)
    assert rtss.fps_from(lambda at, n: old[at:at + n], len(old), 4242) is None


def test_reader_opens_the_named_block(monkeypatch):
    import mmap

    from hud.providers import rtss

    monkeypatch.setattr(rtss, "NAME", "HUDTestRTSS-%d" % id(monkeypatch))
    r = rtss.Reader()
    assert r.fps(4242) is None  # RTSS not running: no block
    buf = _rtss_block([(4242, 10_000, 10_500, 50, 0)])
    m = mmap.mmap(-1, len(buf), tagname=rtss.NAME)  # what RTSS creates
    m.write(buf)
    try:
        assert r.fps(4242) == 100.0
        assert r.fps(1) is None
    finally:
        r.close()
        m.close()
