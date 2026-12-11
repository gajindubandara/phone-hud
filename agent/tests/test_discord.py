"""Discord voice (providers/discord.py), with a fake Discord on the other end of the pipe."""

import json
import struct

from hud.providers import discord
from tests.test_editor import CHANGE, ORIGIN, apps, ed  # noqa: F401  (fixtures)

ID = "123456789012345678"
SECRET = "abcdefghijklmnopqrstuvwx_12-3"


class FakePipe:
    """Records what HUD sends; `answer` decides the replies to commands."""

    def __init__(self, answer=None):
        self.sent = []
        self.inbox = []
        self.answer = answer or (lambda msg: None)
        self.closed = False

    def send(self, op, obj):
        self.sent.append((op, obj))
        if op == discord.HANDSHAKE:
            self.inbox.append((discord.FRAME, {"cmd": "DISPATCH", "evt": "READY", "data": {"v": 1}}))
        elif op == discord.FRAME and "nonce" in obj:
            reply = self.answer(obj)
            if reply is not None:
                self.inbox.append((discord.FRAME, {"cmd": obj["cmd"], "nonce": obj["nonce"], **reply}))

    def poll(self):
        out, self.inbox = self.inbox, []
        return out

    def close(self):
        self.closed = True

    def cmds(self):
        return [(o.get("cmd"), o.get("evt"), o.get("args")) for op, o in self.sent if op == discord.FRAME]


def vs(uid, name, **state):
    return {"user": {"id": uid, "username": name.lower(), "global_name": name}, "nick": None,
            "voice_state": {"mute": False, "deaf": False, "self_mute": False, "self_deaf": False,
                            "suppress": False, **state}}


CHANNEL = {"id": "c1", "name": "general-vc", "guild_id": "g1",
           "voice_states": [vs("u2", "Alex"), vs("me", "Kavindu"), vs("u3", "Devon", self_mute=True)]}


def answers(msg):
    if msg["cmd"] == "GET_SELECTED_VOICE_CHANNEL":
        return {"data": CHANNEL}
    if msg["cmd"] == "GET_GUILD":
        return {"data": {"id": "g1", "name": "Squad Lobby"}}
    if msg["cmd"] == "GET_VOICE_SETTINGS":
        return {"data": {"mute": False, "deaf": False}}
    return {"data": None}


def run(voice, pipe):
    for op, msg in pipe.poll():
        voice.handle(op, msg)


def dispatch(pipe, evt, data):
    pipe.inbox.append((discord.FRAME, {"cmd": "DISPATCH", "evt": evt, "data": data}))


def test_voice_channel_people_and_speaking():
    pipe = FakePipe(answers)
    changes = []
    v = discord.Voice(pipe, lambda: changes.append(1))
    v.start("me")
    run(v, pipe)
    run(v, pipe)  # the guild's name comes in a second round
    s = v.snapshot()
    assert s["state"] == "voice" and s["channel"] == "general-vc" and s["guild"] == "Squad Lobby"
    assert [p["name"] for p in s["people"]] == ["Kavindu", "Alex", "Devon"]  # you first
    assert s["people"][0]["me"] and s["people"][2]["mute"]
    subs = {(c, e, (a or {}).get("channel_id")) for c, e, a in pipe.cmds() if c == "SUBSCRIBE"}
    assert ("SUBSCRIBE", "SPEAKING_START", "c1") in subs and ("SUBSCRIBE", "VOICE_CHANNEL_SELECT", None) in subs

    dispatch(pipe, "SPEAKING_START", {"user_id": "u2"})
    dispatch(pipe, "VOICE_CONNECTION_STATUS", {"state": "VOICE_CONNECTED", "last_ping": 18.4})
    dispatch(pipe, "VOICE_SETTINGS_UPDATE", {"mute": True, "deaf": False})
    dispatch(pipe, "VOICE_STATE_DELETE", vs("u3", "Devon"))
    dispatch(pipe, "VOICE_STATE_CREATE", vs("u4", "Sara"))
    run(v, pipe)
    s = v.snapshot()
    assert [(p["name"], p["speaking"]) for p in s["people"]] == [("Kavindu", False), ("Alex", True),
                                                                 ("Sara", False)]
    assert s["link"] == "VOICE_CONNECTED" and s["ping"] == 18 and s["mute"] is True

    # left the channel: per-channel events are dropped, nobody is listed
    dispatch(pipe, "VOICE_CHANNEL_SELECT", {"channel_id": None, "guild_id": None})
    pipe.answer = lambda msg: {"data": None}
    run(v, pipe)
    run(v, pipe)
    s = v.snapshot()
    assert s["state"] == "idle" and s["people"] == [] and s["rejoin"] and v.last_id == "c1"
    assert s["channel"] == "general-vc"  # kept for the phone's "Disconnected from #general-vc"
    assert ("UNSUBSCRIBE", "SPEAKING_START", {"channel_id": "c1"}) in pipe.cmds()


def test_ping_is_answered_and_close_ends():
    pipe = FakePipe()
    v = discord.Voice(pipe)
    v.handle(discord.PING, {"x": 1})
    assert pipe.sent[-1] == (discord.PONG, {"x": 1})
    try:
        v.handle(discord.CLOSE, {"code": 4000, "message": "bye"})
        raise AssertionError("no error")
    except discord.DiscordError as e:
        assert "bye" in str(e)


def test_frames_are_cut_and_bounded():
    class B:
        buf = b""

    b = B()
    one = json.dumps({"a": 1}).encode()
    b.buf = struct.pack("<II", 1, len(one)) + one + struct.pack("<II", 1, 10) + b"{"
    assert discord.parse_frames(b) == [(1, {"a": 1})] and len(b.buf) == 9  # the half frame waits
    b.buf = struct.pack("<II", 1, discord.MAX_FRAME + 1)
    try:
        discord.parse_frames(b)
        raise AssertionError("no error")
    except discord.DiscordError:
        pass


def test_authorize_saves_sealed_tokens(hud_home):
    def ans(msg):
        if msg["cmd"] == "AUTHORIZE":
            assert msg["args"]["scopes"] == discord.SCOPES
            return {"data": {"code": "the-code"}}
        if msg["cmd"] == "AUTHENTICATE":
            return {"data": {"user": {"id": "me", "username": "kav", "global_name": "Kavindu"}}}

    pipe = FakePipe(ans)
    forms = []

    def token(form):
        forms.append(form)
        return {"access_token": "acc", "refresh_token": "ref", "expires_in": 600}

    assert discord.authorize(ID, SECRET, lambda: pipe, token) == {"user": "Kavindu"}
    assert pipe.closed and forms[0]["code"] == "the-code" and forms[0]["redirect_uri"] == discord.REDIRECT
    raw = (hud_home / "discord.bin").read_bytes()
    assert b"acc" not in raw and SECRET.encode() not in raw  # sealed, not plain
    c = discord.load_creds()
    assert c["access"] == "acc" and c["refresh"] == "ref" and c["secret"] == SECRET and c["user"] == "Kavindu"


def test_editor_discord_setup(apps):
    p, e = apps
    r = e.get("/api/editor/discord", headers=ORIGIN)
    assert r.status_code == 200 and r.json()["clientId"] == "" and not r.json()["hasSecret"]
    r = e.put("/api/editor/discord", headers=CHANGE, json={"clientId": ID, "clientSecret": SECRET})
    assert r.status_code == 200 and r.json()["hasSecret"] and SECRET not in r.text  # never sent back
    assert SECRET not in e.get("/api/editor/discord", headers=ORIGIN).text
    for bad in ({"clientId": "12ab"}, {"clientId": ID, "clientSecret": "short"},
                {"clientId": ID, "clientSecret": SECRET + "<"}, {"clientId": ID, "x": 1}):
        assert e.put("/api/editor/discord", headers=CHANGE, json=bad).status_code == 422
    assert e.put("/api/editor/discord", headers=ORIGIN, json={"clientId": ID}).status_code == 403  # no token
    assert e.delete("/api/editor/discord", headers=CHANGE).status_code == 200
    assert discord.load_creds() == {}
    # the phone's controls: refused while no Discord connection runs
    assert p.post("/api/discord/mute", json={"on": True}).status_code == 409
    assert p.post("/api/discord/leave").status_code == 409
    assert p.post("/api/discord/rejoin").status_code == 409
    assert p.post("/api/discord/mute", json={}).status_code == 422
    assert p.post("/api/discord/other").status_code == 404


def test_profile_pictures_only_for_people_in_the_call(apps, monkeypatch):
    p, _ = apps
    uid, h = "111111111111111111", "a" * 32
    monkeypatch.setattr(discord, "status", lambda: {"state": "voice", "people": [{"id": uid, "avatar": h}]})
    urls = []

    def fetch(url):
        urls.append(url)
        return b"\x89PNG fake"

    monkeypatch.setattr(discord, "_fetch_avatar", fetch)
    r = p.get(f"/api/discord/avatar?user={uid}&hash={h}")
    assert r.status_code == 200 and r.content == b"\x89PNG fake" and r.headers["content-type"] == "image/png"
    assert p.get(f"/api/discord/avatar?user={uid}&hash={h}").status_code == 200
    assert urls == [f"https://cdn.discordapp.com/avatars/{uid}/{h}.png?size=64"]  # fetched once, then kept
    assert p.get(f"/api/discord/avatar?user=222222222222222222&hash={h}").status_code == 404  # not in the call
    assert p.get(f"/api/discord/avatar?user={uid}&hash=../x").status_code == 404
    v = discord.Voice(FakePipe())
    v._person({"user": {"id": uid, "username": "x", "avatar": h}, "voice_state": {}}, publish=False)
    v._person({"user": {"id": "222222222222222222", "username": "y", "avatar": "bad"}, "voice_state": {}},
              publish=False)
    assert [x["avatar"] for x in v.people.values()] == [h, None]
