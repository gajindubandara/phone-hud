"""Pairing and phone keys (SECURITY §2–3).

- Pairing is closed until opened from the tray or the editor; it stays open 2 minutes, for one phone.
- The 6-digit code comes from `secrets`; 5 wrong codes lock pairing for a minute and replace the code.
- A paired phone gets a 256-bit key. Only the key's SHA-256 is kept (phones.json), with the phone's name and date.
- 20 failed key checks from one address within a minute → that address is refused for 5 minutes.

Everything here runs on the event loop: the methods are quick, and phones.json is written only when a phone is
paired or removed.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import logging
import os
import secrets
import time
from collections import deque
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Callable

log = logging.getLogger(__name__)

PAIR_WINDOW_S = 120
CODE_TRIES = 5
CODE_LOCK_S = 60
MAX_PHONES = 4
KEY_FAILS = 20
KEY_FAIL_WINDOW_S = 60
KEY_BLOCK_S = 300
MAX_TRACKED = 256  # addresses with recent failures kept in memory


def _hash(key: str) -> str:
    return hashlib.sha256(key.encode("utf-8")).hexdigest()


@dataclass
class Phone:
    id: str
    name: str
    hash: str
    paired: float  # time.time()
    seen: float = field(default=0.0, compare=False)  # last request; in memory only

    def public(self) -> dict:
        return {"id": self.id, "name": self.name, "paired": self.paired, "seen": self.seen or None}


@dataclass
class PairResult:
    status: int
    body: dict


class Auth:
    def __init__(self, folder: Path, clock: Callable[[], float] = time.monotonic):
        self.file = folder / "phones.json"
        self.clock = clock
        self.phones: list[Phone] = self._load()
        self.on_removed: list[Callable[[str], None]] = []
        # pairing window
        self._code: str | None = None
        self._until = 0.0
        self._tries = 0
        self._locked_until = 0.0
        self.last_paired: str | None = None  # name of the phone paired in the current/last window
        # failed key checks per address
        self._fails: dict[str, deque[float]] = {}
        self._blocked: dict[str, float] = {}

    # --- phones file -------------------------------------------------------------------------------------------

    def _load(self) -> list[Phone]:
        try:
            raw = json.loads(self.file.read_text(encoding="utf-8"))
            return [Phone(id=str(p["id"]), name=str(p["name"]), hash=str(p["hash"]), paired=float(p["paired"]))
                    for p in raw["phones"]][:MAX_PHONES]
        except FileNotFoundError:
            return []
        except (OSError, ValueError, KeyError, TypeError) as e:
            log.error("phones.json unreadable (%s): no phone is paired until one pairs again", e)
            return []

    def _save(self) -> None:
        from .tls import restrict_to_user

        self.file.parent.mkdir(parents=True, exist_ok=True)
        rows = [{k: v for k, v in asdict(p).items() if k != "seen"} for p in self.phones]
        tmp = self.file.with_suffix(".tmp")
        tmp.write_text(json.dumps({"phones": rows}, indent=1), encoding="utf-8")
        restrict_to_user(tmp)
        os.replace(tmp, self.file)

    # --- pairing -----------------------------------------------------------------------------------------------

    def _expire(self) -> None:
        if self._code is not None and self.clock() >= self._until:
            self._code = None
            log.info("pairing closed (time is up)")

    @property
    def pairing_open(self) -> bool:
        self._expire()
        return self._code is not None

    def open_pairing(self) -> dict:
        self._code = f"{secrets.randbelow(1_000_000):06d}"
        self._until = self.clock() + PAIR_WINDOW_S
        self._tries = 0
        self._locked_until = 0.0
        self.last_paired = None
        log.info("pairing opened for %d s", PAIR_WINDOW_S)  # never the code (SECURITY §3)
        return self.pairing_status()

    def close_pairing(self) -> None:
        if self._code is not None:
            log.info("pairing closed")
        self._code = None

    def pairing_status(self) -> dict:
        self._expire()
        now = self.clock()
        return {
            "open": self._code is not None,
            "code": self._code,
            "secondsLeft": max(0, round(self._until - now)) if self._code else 0,
            "lockedSeconds": max(0, round(self._locked_until - now)),
            "lastPaired": self.last_paired,
            "phones": len(self.phones),
            "maxPhones": MAX_PHONES,
        }

    def pair(self, code: str, device: str) -> PairResult:
        if not self.pairing_open:
            return PairResult(403, {"detail": "Pairing is closed. Choose Pair a phone on the computer first."})
        now = self.clock()
        if now < self._locked_until:
            return PairResult(429, {"detail": "Too many wrong codes. Wait a minute and read the new code.",
                                    "retryAfter": round(self._locked_until - now)})
        if len(self.phones) >= MAX_PHONES:
            return PairResult(409, {"detail": f"{MAX_PHONES} phones are paired already. Remove one in the editor."})
        assert self._code is not None
        if not hmac.compare_digest(code.encode(), self._code.encode()):
            self._tries += 1
            log.warning("pairing: wrong code (%d of %d)", self._tries, CODE_TRIES)
            if self._tries >= CODE_TRIES:
                self._tries = 0
                self._locked_until = now + CODE_LOCK_S
                self._code = f"{secrets.randbelow(1_000_000):06d}"
                self._until = max(self._until, self._locked_until + 30)  # time to type the new code
                log.warning("pairing locked for %d s; new code made", CODE_LOCK_S)
            return PairResult(401, {"detail": "Wrong code."})
        key = secrets.token_urlsafe(32)
        phone = Phone(id=secrets.token_hex(8), name=device, hash=_hash(key), paired=time.time())
        self.phones.append(phone)
        self._save()
        self._code = None  # one phone per window
        self.last_paired = device
        log.info("phone paired: %r (%s)", device, phone.id)
        return PairResult(200, {"key": key, "phoneId": phone.id})

    # --- keys --------------------------------------------------------------------------------------------------

    def blocked(self, addr: str) -> bool:
        until = self._blocked.get(addr)
        if until is None:
            return False
        if self.clock() >= until:
            del self._blocked[addr]
            return False
        return True

    def check(self, key: str | None, addr: str) -> Phone | None:
        """The phone the key belongs to, or None (counted as a failure for [addr])."""
        if key:
            h = _hash(key)
            found = None
            for p in self.phones:  # compare with every entry, in constant time each
                if hmac.compare_digest(h, p.hash):
                    found = p
            if found is not None:
                found.seen = time.time()
                return found
        self._fail(addr)
        return None

    def _fail(self, addr: str) -> None:
        now = self.clock()
        q = self._fails.get(addr)
        if q is None:
            if len(self._fails) >= MAX_TRACKED:  # forget the address with the oldest last failure
                oldest = min(self._fails, key=lambda a: self._fails[a][-1] if self._fails[a] else 0)
                del self._fails[oldest]
            q = self._fails[addr] = deque(maxlen=KEY_FAILS)
        q.append(now)
        while q and now - q[0] > KEY_FAIL_WINDOW_S:
            q.popleft()
        if len(q) >= KEY_FAILS:
            self._blocked[addr] = now + KEY_BLOCK_S
            if len(self._blocked) > MAX_TRACKED:
                self._blocked.pop(next(iter(self._blocked)))
            q.clear()
            log.warning("%d failed key checks from %s in a minute: refused for %d s", KEY_FAILS, addr, KEY_BLOCK_S)

    def remove(self, phone_id: str) -> bool:
        before = len(self.phones)
        gone = [p for p in self.phones if p.id == phone_id]
        self.phones = [p for p in self.phones if p.id != phone_id]
        if len(self.phones) == before:
            return False
        self._save()
        log.info("phone removed: %r (%s)", gone[0].name, phone_id)
        for cb in self.on_removed:
            cb(phone_id)
        return True

    def list(self) -> list[dict]:
        return [p.public() for p in self.phones]
