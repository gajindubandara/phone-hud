"""Merging layout sections by revision (CONNECTION §6). The phone runs the same rules (layout_sync.dart).

For each section (`shared`, and one per machine):
    keep the one with the higher revision
    same revision but different content → keep the later updatedAt
    still equal                          → keep the one whose updatedBy sorts first

Sections are plain dicts here (the JSON form), so the rules don't depend on the models.
"""

from __future__ import annotations

import json
from datetime import datetime
from typing import Any

Section = dict[str, Any]


def _when(stamp: str) -> datetime:
    try:
        return datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    except (ValueError, AttributeError):
        return datetime.min.replace(tzinfo=None)


def _canon(section: Section) -> str:
    return json.dumps(section, sort_keys=True, separators=(",", ":"))


def winner(a: Section, b: Section) -> Section:
    """The section to keep of two copies of the same section."""
    ra, rb = a.get("revision", 0), b.get("revision", 0)
    if ra != rb:
        return a if ra > rb else b
    if _canon(a) == _canon(b):
        return a
    ta, tb = _when(a.get("updatedAt", "")), _when(b.get("updatedAt", ""))
    if ta.tzinfo is None or tb.tzinfo is None:  # an unreadable stamp loses to a readable one
        if (ta.tzinfo is None) != (tb.tzinfo is None):
            return b if ta.tzinfo is None else a
    elif ta != tb:
        return a if ta > tb else b
    ba, bb = str(a.get("updatedBy", "")), str(b.get("updatedBy", ""))
    if ba != bb:
        return a if ba < bb else b
    # Should not happen (one machine, one revision, one time, two contents), but both sides must still agree.
    return a if _canon(a) <= _canon(b) else b


def same(a: Section | None, b: Section | None) -> bool:
    return a is not None and b is not None and _canon(a) == _canon(b)
