import pytest
from starlette.testclient import TestClient

from hud.server import create_app
from hud.settings import Settings


@pytest.fixture
def client():
    app = create_app(Settings(id="abc", name="test-pc"))
    with TestClient(app, base_url="http://127.0.0.1:47801") as c:
        yield c


def test_info(client):
    assert client.get("/api/info").json() == {"id": "abc", "name": "test-pc", "version": client.get("/api/info").json()["version"]}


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
