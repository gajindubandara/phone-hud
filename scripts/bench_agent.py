"""Load test for the HUD agent against PERFORMANCE §1.1 (run through bench-agent.ps1).

Starts its own agent (the source one, or HUD.exe with --exe) in a throwaway data folder on ports 47831/47833 with
Wi-Fi access and USB off, so an installed HUD can keep running. Pairs like a phone (pairing opened through the editor
API, the code sent to /api/pair), subscribes to every topic for N seconds like a phone on the busiest screen would,
and records the agent's CPU, RAM and threads every 5 s. Exits 1 if a budget is broken.
Budgets used: the "phone on the Processes screen" column (every topic at once is at least that heavy).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from pathlib import Path

import httpx
import psutil

BUDGET = {"cpu_avg_pct": 1.5, "rss_max_mb": 90.0, "threads_max": 16, "hud_threads": 4, "kb_per_s": 6.0 + 2.0}
TOPICS = "cpu,memory,gpu,disks,network,battery,system,processes,temps,media,volume"
PORT, EDITOR_PORT = 47831, 47833
BASE = f"https://127.0.0.1:{PORT}"
EDITOR = f"http://127.0.0.1:{EDITOR_PORT}"


def pair() -> str:
    """Open pairing as the editor's button does, then pair as a phone would; returns the key."""
    page = httpx.get(f"{EDITOR}/editor/", timeout=5).text
    token = re.search(r'name="hud-token" content="([^"]+)"', page).group(1)
    status = httpx.post(f"{EDITOR}/api/editor/pairing/open", timeout=5,
                        headers={"X-HUD-Editor": token, "Origin": EDITOR}).json()
    # The agent's certificate is self-signed and this is a loopback test: not checked here (the phone pins it).
    r = httpx.post(f"{BASE}/api/pair", json={"code": status["code"], "device": "bench"}, verify=False, timeout=5)
    r.raise_for_status()
    return r.json()["key"]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("seconds", type=int, nargs="?", default=300)
    ap.add_argument("--exe", help="HUD.exe to measure instead of the source agent")
    a = ap.parse_args()

    home = Path(tempfile.mkdtemp(prefix="hud-bench-"))
    (home / "settings.json").write_text(json.dumps(
        {"id": uuid.uuid4().hex, "name": "bench", "wifi": False, "usb": False}), encoding="utf-8")
    env = {**os.environ, "HUD_HOME": str(home)}
    ports = ["--port", str(PORT), "--editor-port", str(EDITOR_PORT)]
    agent = Path(__file__).resolve().parent.parent / "agent"
    cmd = [a.exe, *ports] if a.exe else [str(agent / ".venv" / "Scripts" / "pythonw.exe"), "-m", "hud", *ports]
    launcher = subprocess.Popen(cmd, cwd=agent, env=env)
    try:
        return run(a.seconds, launcher)
    finally:
        if launcher.poll() is None:
            for p in psutil.Process(launcher.pid).children():
                p.terminate()
            launcher.terminate()
            launcher.wait(5)
        shutil.rmtree(home, ignore_errors=True)


def run(seconds: int, launcher: subprocess.Popen) -> int:
    for _ in range(200):
        try:
            httpx.get(f"{BASE}/api/info", verify=False, timeout=2)
            break
        except httpx.TransportError:
            time.sleep(0.05)
    else:
        print("agent did not start")
        return 1
    time.sleep(0.5)
    kids = psutil.Process(launcher.pid).children()
    target = kids[0] if kids else psutil.Process(launcher.pid)  # a venv's pythonw is a launcher
    auth = {"Authorization": f"Bearer {pair()}"}
    client = httpx.Client(base_url=BASE, timeout=5, verify=False, headers=auth)

    received = [0]
    stop = threading.Event()

    def reader() -> None:
        try:
            with httpx.Client(base_url=BASE, timeout=None, verify=False, headers=auth) as c, \
                    c.stream("GET", f"/api/stream?topics={TOPICS}") as s:
                for chunk in s.iter_raw():
                    received[0] += len(chunk)
                    if stop.is_set():
                        return
        except httpx.HTTPError:
            if not stop.is_set():
                raise  # the stream broke while measuring: a real failure

    th = threading.Thread(target=reader, daemon=True)
    th.start()
    time.sleep(5)  # let every topic start before measuring
    cores = psutil.cpu_count() or 1
    c0, w0, b0 = sum(target.cpu_times()[:2]), time.time(), received[0]
    rss, priv, thr, peaks = [], [], [], []
    last_c, last_w = c0, w0
    while time.time() - w0 < seconds:
        time.sleep(5)
        cc, ww = sum(target.cpu_times()[:2]), time.time()
        peaks.append((cc - last_c) / (ww - last_w) / cores * 100)
        last_c, last_w = cc, ww
        mi = target.memory_info()
        rss.append(mi.rss / 1048576)
        priv.append(mi.private / 1048576)
        thr.append(target.num_threads())
    elapsed = time.time() - w0
    diag = client.get("/api/diag").json()
    result = {
        "agent": "HUD.exe" if target.name().lower() == "hud.exe" else "source",
        "seconds": seconds,
        "cpu_avg_pct": round((sum(target.cpu_times()[:2]) - c0) / elapsed / cores * 100, 3),
        "cpu_peak_5s_pct": round(max(peaks), 3),
        "rss_avg_mb": round(sum(rss) / len(rss), 1),
        "rss_max_mb": round(max(rss), 1),
        "private_max_mb": round(max(priv), 1),
        "threads_max": max(thr),
        "kb_per_s": round((received[0] - b0) / elapsed / 1024, 2),
        "hud_threads": len(diag["agent"]["pythonThreads"]),
        "hud_thread_names": diag["agent"]["pythonThreads"],
        "topics": {k: {"lastMs": v["lastMs"], "maxMs": v["maxMs"]} for k, v in diag["topics"].items()},
    }
    stop.set()
    print(json.dumps(result, indent=1))
    failed = [k for k, limit in BUDGET.items() if result[k] > limit]
    for k in failed:
        print(f"OVER BUDGET: {k} = {result[k]} (limit {BUDGET[k]})")
    print("PASS" if not failed else "FAIL")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
