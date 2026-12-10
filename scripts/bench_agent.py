"""Load test for the HUD agent against PERFORMANCE §1.1 (run through bench-agent.ps1).

Starts the agent (pythonw, with its tray icon), subscribes to every topic for N seconds like a phone on the busiest
screen would, and records the agent's CPU, RAM and threads every 5 s. Exits 1 if a budget is broken.
Budgets used: the "phone on the Processes screen" column (every topic at once is at least that heavy).
"""

from __future__ import annotations

import json
import subprocess
import sys
import threading
import time
from pathlib import Path

import httpx
import psutil

BUDGET = {"cpu_avg_pct": 1.5, "rss_max_mb": 90.0, "threads_max": 16, "hud_threads": 4, "kb_per_s": 6.0 + 2.0}
TOPICS = "cpu,memory,gpu,disks,network,battery,system,processes,temps,media,volume"
BASE = "http://127.0.0.1:47801"


def main() -> int:
    seconds = int(sys.argv[1]) if len(sys.argv) > 1 else 300
    agent = Path(__file__).resolve().parent.parent / "agent"
    launcher = subprocess.Popen([str(agent / ".venv" / "Scripts" / "pythonw.exe"), "-m", "hud"], cwd=agent)
    client = httpx.Client(base_url=BASE, timeout=5)
    for _ in range(200):
        try:
            client.get("/api/info")
            break
        except httpx.TransportError:
            time.sleep(0.05)
    else:
        print("agent did not start")
        return 1
    time.sleep(0.5)
    kids = psutil.Process(launcher.pid).children()
    target = kids[0] if kids else psutil.Process(launcher.pid)  # a venv's pythonw is a launcher

    received = [0]
    stop = threading.Event()

    def reader() -> None:
        try:
            with httpx.Client(base_url=BASE, timeout=None) as c, c.stream("GET", f"/api/stream?topics={TOPICS}") as s:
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
    result = {
        "seconds": seconds,
        "cpu_avg_pct": round((sum(target.cpu_times()[:2]) - c0) / elapsed / cores * 100, 3),
        "cpu_peak_5s_pct": round(max(peaks), 3),
        "rss_avg_mb": round(sum(rss) / len(rss), 1),
        "rss_max_mb": round(max(rss), 1),
        "private_max_mb": round(max(priv), 1),
        "threads_max": max(thr),
        "kb_per_s": round((received[0] - b0) / elapsed / 1024, 2),
        "hud_threads": len(client.get("/api/diag").json()["agent"]["pythonThreads"]),
        "topics": {k: {"lastMs": v["lastMs"], "maxMs": v["maxMs"]}
                   for k, v in client.get("/api/diag").json()["topics"].items()},
    }
    stop.set()
    target.terminate()
    launcher.wait(5)
    print(json.dumps(result, indent=1))
    failed = [k for k, limit in BUDGET.items() if result[k] > limit]
    for k in failed:
        print(f"OVER BUDGET: {k} = {result[k]} (limit {BUDGET[k]})")
    print("PASS" if not failed else "FAIL")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
