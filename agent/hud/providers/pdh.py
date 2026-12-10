"""Small wrapper over Windows performance counters (win32pdh): one query, opened once and refreshed."""

from __future__ import annotations

import win32pdh


class Query:
    def __init__(self, paths: list[str]):
        self._q = win32pdh.OpenQuery()
        self._c = {p: win32pdh.AddEnglishCounter(self._q, p) for p in paths}
        win32pdh.CollectQueryData(self._q)  # rate counters need two collections; this is the first

    def collect(self) -> None:
        win32pdh.CollectQueryData(self._q)

    def value(self, path: str) -> float:
        return win32pdh.GetFormattedCounterValue(self._c[path], win32pdh.PDH_FMT_DOUBLE)[1]

    def array(self, path: str, large: bool = False) -> dict[str, float]:
        """Wildcard counter: {instance name: value}. Instances may come and go between calls."""
        fmt = win32pdh.PDH_FMT_LARGE if large else win32pdh.PDH_FMT_DOUBLE
        try:
            return win32pdh.GetFormattedCounterArray(self._c[path], fmt)
        except win32pdh.error:  # e.g. no instances right now, or a counter not ready yet
            return {}

    def close(self) -> None:
        win32pdh.CloseQuery(self._q)
