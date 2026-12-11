"""FPS from RivaTuner Statistics Server (RTSS, installed with MSI Afterburner), for the game topic (AGENT §2.6).

RTSS measures the frame rate of every 3D app for its overlay and publishes it in a named shared memory block,
"RTSSSharedMemoryV2", that any program of the same user may read. HUD only reads it: no driver, no admin, no
injection, no cost when RTSS is not running (the block simply does not exist).

Layout (RTSSSharedMemory.h from the RTSS SDK, version 2.x): a header, then `dwAppArrSize` app entries of
`dwAppEntrySize` bytes from `dwAppArrOffset`. Each entry starts with:
    DWORD dwProcessID; char szName[260]; DWORD dwFlags; DWORD dwTime0; DWORD dwTime1; DWORD dwFrames;
    DWORD dwFrameTime;
dwFrames frames were shown between dwTime0 and dwTime1 (ms): fps = 1000 · frames / (time1 − time0), the number the
overlay shows.
"""

from __future__ import annotations

import ctypes
import struct
from ctypes import wintypes

NAME = "RTSSSharedMemoryV2"
SIGNATURE = 0x52545353  # 'RTSS'
MIN_VERSION = 0x00020000
FILE_MAP_READ = 0x0004
HEADER = struct.Struct("<8I")  # signature, version, app entry size, app offset, app count, osd entry size, …
ENTRY = struct.Struct("<I260sIIIII")  # pid, name, flags, time0, time1, frames, frame time (µs)
MAX_ENTRIES = 256

_kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
_kernel32.OpenFileMappingW.restype = wintypes.HANDLE
_kernel32.OpenFileMappingW.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.LPCWSTR]
_kernel32.MapViewOfFile.restype = ctypes.c_void_p
_kernel32.MapViewOfFile.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, ctypes.c_size_t]
_kernel32.UnmapViewOfFile.argtypes = [ctypes.c_void_p]
_kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
_kernel32.VirtualQuery.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t]


class _MBI(ctypes.Structure):
    _fields_ = [("BaseAddress", ctypes.c_void_p), ("AllocationBase", ctypes.c_void_p),
                ("AllocationProtect", wintypes.DWORD), ("PartitionId", wintypes.WORD),
                ("RegionSize", ctypes.c_size_t), ("State", wintypes.DWORD), ("Protect", wintypes.DWORD),
                ("Type", wintypes.DWORD)]


def fps_from(read, size: int, pid: int) -> float | None:
    """The frame rate RTSS shows for process `pid`; None if it has none. read(offset, n) gives n bytes of the shared
    memory (`size` bytes long): only the header, each entry's process id and the one matching entry are read, never
    the whole block (its entries are large)."""
    if size < HEADER.size:
        return None
    sig, ver, entry_size, offset, count = HEADER.unpack(read(0, HEADER.size))[:5]
    if sig != SIGNATURE or ver < MIN_VERSION or entry_size < ENTRY.size:
        return None
    for i in range(min(count, MAX_ENTRIES)):
        at = offset + i * entry_size
        if at + ENTRY.size > size:
            break
        if struct.unpack("<I", read(at, 4))[0] != pid:
            continue
        _pid, _name, _flags, t0, t1, frames, frame_us = ENTRY.unpack(read(at, ENTRY.size))
        if t1 > t0 and frames:
            return 1000.0 * frames / (t1 - t0)
        if frame_us:
            return 1_000_000.0 / frame_us
        return None
    return None


class Reader:
    """Keeps the shared memory open while a game runs; opens it again if RTSS was started later."""

    def __init__(self) -> None:
        self.handle = None
        self.view = None
        self.size = 0

    def _open(self) -> bool:
        h = _kernel32.OpenFileMappingW(FILE_MAP_READ, False, NAME)
        if not h:
            return False
        v = _kernel32.MapViewOfFile(h, FILE_MAP_READ, 0, 0, 0)
        if not v:
            _kernel32.CloseHandle(h)
            return False
        mbi = _MBI()
        _kernel32.VirtualQuery(v, ctypes.byref(mbi), ctypes.sizeof(mbi))
        self.handle, self.view, self.size = h, v, int(mbi.RegionSize)
        return True

    def fps(self, pid: int) -> float | None:
        if self.view is None and not self._open():
            return None
        view = self.view

        def read(offset: int, n: int) -> bytes:
            return ctypes.string_at(view + offset, n)

        try:
            if struct.unpack("<I", read(0, 4))[0] != SIGNATURE:  # RTSS closing: look again next time
                self.close()
                return None
            return fps_from(read, self.size, pid)
        except OSError:
            self.close()
            return None

    def close(self) -> None:
        if self.view:
            _kernel32.UnmapViewOfFile(self.view)
        if self.handle:
            _kernel32.CloseHandle(self.handle)
        self.handle = self.view = None
        self.size = 0
