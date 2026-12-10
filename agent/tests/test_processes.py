"""Ending processes is tested on fakes or on a child process this test starts: nothing real is touched."""

import os
import subprocess
import sys
import time

import psutil
import pytest

from hud.providers import processes as p


@pytest.mark.parametrize("name", ["svchost.exe", "SVCHOST.EXE", "csrss", "lsass.exe", "dwm.exe", "HUD.exe",
                                  "System", "Registry", "winlogon.exe"])
def test_protected_names(name):
    assert p.is_protected(name)


@pytest.mark.parametrize("name", ["notepad.exe", "chrome.exe", "explorer.exe", "python.exe"])
def test_unprotected_names(name):
    assert not p.is_protected(name)


class FakeProc:
    def __init__(self, pid, name):
        self.pid, self._name = pid, name

    def name(self):
        return self._name

    def terminate(self):
        raise AssertionError("must not be ended")

    kill = terminate


def test_protected_process_is_refused(monkeypatch):
    monkeypatch.setattr(psutil, "Process", lambda pid: FakeProc(pid, "svchost.exe"))
    r = p.end(1234, "svchost.exe")
    assert r.status == 403 and r.ended == []


def test_name_mismatch_is_refused(monkeypatch):
    monkeypatch.setattr(psutil, "Process", lambda pid: FakeProc(pid, "chrome.exe"))
    r = p.end(1234, "notepad.exe")
    assert r.status == 409 and r.ended == []


@pytest.mark.parametrize("pid", [0, 4, os.getpid(), os.getppid()])
def test_hud_and_system_pids_are_refused(pid):
    assert p.end(pid, "anything.exe").status == 403


def test_gone_process_is_404():
    child = subprocess.Popen([sys.executable, "-c", "pass"])
    child.wait()
    time.sleep(0.2)
    assert p.end(child.pid, "python.exe").status in (404, 409)  # 409 if Windows already reused the pid


def test_ends_own_child_process_and_its_children():
    code = "import subprocess,sys,time; subprocess.Popen([sys.executable,'-c','import time;time.sleep(60)']); time.sleep(60)"
    child = subprocess.Popen([sys.executable, "-c", code])
    time.sleep(1.0)
    grandkids = psutil.Process(child.pid).children()
    assert grandkids
    r = p.end(child.pid, psutil.Process(child.pid).name(), tree=True)
    assert r.status == 200
    assert child.pid in r.ended and grandkids[0].pid in r.ended
    assert child.wait(timeout=5) is not None


def test_table_and_shape():
    t = p.ProcessTable()
    t.refresh()
    time.sleep(0.2)
    rows = t.refresh()
    assert any(r[0] == os.getpid() for r in rows)
    assert all(0 <= r[2] <= 100 and r[3] >= 0 for r in rows)
    grouped = p.shape(rows, "mem", group=True)
    assert grouped["cols"] == ["pids", "name", "cpu", "mem", "count"]
    mems = [r[3] for r in grouped["rows"]]
    assert mems == sorted(mems, reverse=True)
    by_name = p.shape(rows, "name")["rows"]
    assert [r[1].lower() for r in by_name] == sorted(r[1].lower() for r in by_name)
