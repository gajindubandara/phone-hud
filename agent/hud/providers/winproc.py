"""Every process in one system call, the way Task Manager reads them.

psutil needs a call per process, and for processes it may not open (services, other users) it falls back to a
scan of all processes each time: ~800 ms for one list. NtQuerySystemInformation(SystemProcessInformation) returns
pid, parent, name, CPU times, private working set and creation time of every process at once, in a few ms, with
no access rights needed.
"""

from __future__ import annotations

import ctypes
from ctypes import wintypes
from dataclasses import dataclass

SystemProcessInformation = 5
STATUS_INFO_LENGTH_MISMATCH = 0xC0000004


class UNICODE_STRING(ctypes.Structure):
    _fields_ = [("Length", wintypes.USHORT), ("MaximumLength", wintypes.USHORT), ("Buffer", ctypes.c_void_p)]


class SYSTEM_PROCESS_INFORMATION(ctypes.Structure):
    # The documented layout (winternl.h) with the fields Windows has filled in since Windows 7.
    _fields_ = [
        ("NextEntryOffset", wintypes.ULONG),
        ("NumberOfThreads", wintypes.ULONG),
        ("WorkingSetPrivateSize", ctypes.c_longlong),
        ("HardFaultCount", wintypes.ULONG),
        ("NumberOfThreadsHighWatermark", wintypes.ULONG),
        ("CycleTime", ctypes.c_ulonglong),
        ("CreateTime", ctypes.c_longlong),
        ("UserTime", ctypes.c_longlong),
        ("KernelTime", ctypes.c_longlong),
        ("ImageName", UNICODE_STRING),
        ("BasePriority", wintypes.LONG),
        ("UniqueProcessId", ctypes.c_void_p),
        ("InheritedFromUniqueProcessId", ctypes.c_void_p),
        ("HandleCount", wintypes.ULONG),
        ("SessionId", wintypes.ULONG),
        ("UniqueProcessKey", ctypes.c_void_p),
        ("PeakVirtualSize", ctypes.c_size_t),
        ("VirtualSize", ctypes.c_size_t),
        ("PageFaultCount", wintypes.ULONG),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivatePageCount", ctypes.c_size_t),
    ]


_ntdll = ctypes.WinDLL("ntdll")
_query = _ntdll.NtQuerySystemInformation
_query.argtypes = [wintypes.ULONG, ctypes.c_void_p, wintypes.ULONG, ctypes.POINTER(wintypes.ULONG)]
_query.restype = ctypes.c_ulong


@dataclass(slots=True)
class Proc:
    pid: int
    ppid: int
    name: str
    cpu_time: int  # user + kernel, 100 ns units
    private_ws: int  # private working set, bytes (Task Manager's "Memory" column)
    created: int  # 100 ns units since 1601; with pid, identifies a process (pids are reused)


class Snapshotter:
    """Keeps one buffer between calls, grown when needed."""

    def __init__(self) -> None:
        self._buf = ctypes.create_string_buffer(512 * 1024)

    def release(self) -> None:
        """Give the buffer back while nobody needs the list; the next snapshot makes a new one."""
        self._buf = ctypes.create_string_buffer(0)

    def snapshot(self) -> list[Proc]:
        need = wintypes.ULONG(0)
        if len(self._buf) == 0:
            self._buf = ctypes.create_string_buffer(512 * 1024)
        while True:
            status = _query(SystemProcessInformation, self._buf, len(self._buf), ctypes.byref(need))
            if status == STATUS_INFO_LENGTH_MISMATCH:
                self._buf = ctypes.create_string_buffer(max(need.value + 64 * 1024, len(self._buf) * 2))
                continue
            if status != 0:
                raise OSError(f"NtQuerySystemInformation failed: 0x{status:08X}")
            break
        base = ctypes.addressof(self._buf)
        out: list[Proc] = []
        offset = 0
        while True:
            p = SYSTEM_PROCESS_INFORMATION.from_address(base + offset)
            pid = p.UniqueProcessId or 0
            if pid == 0:
                name = "System Idle Process"
            elif p.ImageName.Buffer:
                name = ctypes.wstring_at(p.ImageName.Buffer, p.ImageName.Length // 2)
            else:
                name = "?"
            out.append(Proc(pid, p.InheritedFromUniqueProcessId or 0, name, p.UserTime + p.KernelTime,
                            p.WorkingSetPrivateSize, p.CreateTime))
            if p.NextEntryOffset == 0:
                break
            offset += p.NextEntryOffset
        return out
