import pytest
from starlette.testclient import TestClient

from hud.server import create_app
from hud.settings import Settings
from tests.conftest import pair


@pytest.fixture
def client():
    app = create_app(Settings(id="abc", name="test-pc"))
    with TestClient(app, base_url="http://127.0.0.1:47801") as c:
        pair(c)
        yield c


def test_info(client):
    info = client.get("/api/info").json()
    assert info["id"] == "abc" and info["name"] == "test-pc" and info["version"]
    assert info["sharedRevision"] == 0 and info["machineRevision"] >= 0


def test_unknown_host_refused(client):
    # DNS rebinding: a web page that points evil.example at 127.0.0.1 still sends Host: evil.example
    assert client.get("/api/info", headers={"Host": "evil.example"}).status_code == 421


def test_foreign_origin_refused(client):
    r = client.post("/api/processes/1234/end", json={"name": "x.exe"}, headers={"Origin": "http://evil.example"})
    assert r.status_code == 403


def test_body_limits(client):
    r = client.post("/api/processes/1234/end", content=b"{" + b" " * 70_000 + b"}",
                    headers={"Content-Type": "application/json"})
    assert r.status_code == 413
    assert client.post("/api/processes/1234/end", json={"name": "x.exe", "extra": 1}).status_code == 422
    assert client.post("/api/processes/1234/end", json={"name": "x" * 300}).status_code == 422
    assert client.post("/api/processes/0/end", json={"name": "x.exe"}).status_code == 400


def test_stream_validation(client):
    assert client.get("/api/stream?topics=").status_code == 400
    assert client.get("/api/stream?topics=cpu,nope").status_code == 400
    assert client.get("/api/stream?topics=" + "cpu," * 100).status_code == 422


def test_no_docs(client):
    for path in ("/docs", "/redoc", "/openapi.json", "/dev"):
        assert client.get(path).status_code == 404


def test_processes_query(client):
    r = client.get("/api/processes?sort=mem&group=1")
    assert r.status_code == 200 and r.json()["cols"][0] == "pids"
    assert client.get("/api/processes?sort=evil").status_code == 422
    assert client.get("/api/processes?group=2").status_code == 422


def test_layout_routes(client):
    doc = client.get("/api/layout").json()
    assert doc["version"] == 1 and "abc" in doc["machines"]
    shared = doc["shared"]
    shared["screens"][0]["name"] = "Start"
    shared.update(revision=7, updatedAt="2026-12-10T12:00:00Z", updatedBy="phone")
    r = client.post("/api/layout/sync", json={"shared": shared, "machines": {}})
    assert r.status_code == 200 and "abc" in r.json()["machines"]
    assert client.get("/api/layout").json()["shared"]["screens"][0]["name"] == "Start"
    assert client.get("/api/info").json()["sharedRevision"] == 7


def test_layout_sync_refuses_bad_and_unknown(client):
    shared = client.get("/api/layout").json()["shared"]
    shared["screens"] = []
    r = client.post("/api/layout/sync", json={"shared": shared})
    assert r.status_code == 422 and any("machine-screens slot" in p for p in r.json()["problems"])
    assert client.post("/api/layout/sync", json={"shared": None, "extra": 1}).status_code == 422


def test_layout_sync_body_limit_is_1mb(client):
    big = {"shared": None, "machines": {}, "pad": "x" * 200_000}  # over 64 KB, under 1 MB: reaches validation
    assert client.post("/api/layout/sync", json=big).status_code == 422
    huge = b'{"shared": null, "pad": "' + b"x" * 1_100_000 + b'"}'
    assert client.post("/api/layout/sync", content=huge, headers={"Content-Type": "application/json"}).status_code == 413
    assert client.post("/api/processes/1/end", json={"name": "x" * 100_000}).status_code == 413  # others stay 64 KB


def test_layout_event_reaches_every_stream():
    import asyncio

    from hud.topics import Hub, TopicSpec

    async def go():
        hub = Hub({"t": TopicSpec(60, "tests.test_topics:Counter")})
        a, b = hub.subscribe(frozenset({"t"})), hub.subscribe(frozenset({"t"}))
        a.take(), b.take()
        hub.broadcast("layout", {"shared": 3, "machines": {"abc": 1}})
        assert a.take()["layout"] == b.take()["layout"] == {"shared": 3, "machines": {"abc": 1}}
        await hub.close()

    asyncio.run(go())
