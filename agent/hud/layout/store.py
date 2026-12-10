"""This agent's copy of the layout document: load, check, save with a backup, merge with the phone's copy.

- First start: the defaults (Home, Processes, this machine's Resources) are written to layout.json.
- A file that doesn't parse or breaks a rule is never used and never overwritten: it is kept as
  layout.invalid-<time>.json, the problem is logged in plain words (and shown in /api/diag), and HUD carries on with
  layout.json.bak if that one is good, else with the defaults.
- Every save keeps the previous file as layout.json.bak and writes atomically (temp file + rename).
- This machine's section always exists and carries its current capabilities.
"""

from __future__ import annotations

import json
import logging
import os
import threading
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

from pydantic import ValidationError

from . import defaults, sync
from .model import Capabilities, Layout, MachineSection, SharedSection, check, check_machine, check_shared, dump, \
    load_registry, validation_messages

log = logging.getLogger(__name__)


def now_stamp() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class LayoutError(Exception):
    def __init__(self, problems: list[str]):
        super().__init__("; ".join(problems))
        self.problems = problems


class LayoutStore:
    def __init__(self, folder: Path, machine_id: str, machine_name: str,
                 registry: dict[str, dict[str, Any]] | None = None):
        self.folder = folder
        self.path = folder / "layout.json"
        self.bak = folder / "layout.json.bak"
        self.machine_id = machine_id
        self.machine_name = machine_name
        self.registry = registry or load_registry()
        self.lock = threading.Lock()
        self.problem: str | None = None  # why the file on disk was not used, if it wasn't
        self.on_change: Callable[[dict[str, Any]], None] | None = None  # gets revisions(); set by the server
        self.doc: dict[str, Any] = {}
        self.new_machine = False  # this machine's section was created by this run (capabilities not known yet)

    # --- loading ---------------------------------------------------------------------------------------------

    def parse(self, raw: str | bytes) -> dict[str, Any]:
        """Text → a checked layout dict, or LayoutError with every problem."""
        try:
            model = Layout.model_validate_json(raw)
        except ValidationError as e:
            raise LayoutError(validation_messages(e)) from None
        problems = check(model, self.registry)
        if problems:
            raise LayoutError(problems)
        return dump(model)

    def load(self) -> None:
        """Blocking; run once at start (in the pool)."""
        with self.lock:
            self.folder.mkdir(parents=True, exist_ok=True)
            doc = None
            if self.path.exists():
                try:
                    doc = self.parse(self.path.read_bytes())
                except LayoutError as e:
                    self._set_aside(e.problems)
                    if self.bak.exists():
                        try:
                            doc = self.parse(self.bak.read_bytes())
                            log.warning("layout: using layout.json.bak instead")
                        except LayoutError:
                            log.warning("layout: layout.json.bak is no good either; starting from the defaults")
            if doc is None:
                doc = dump(defaults.layout(self.registry, self.machine_id, self.machine_name, Capabilities()))
                log.info("layout: created with the pre-built screens")
                self.new_machine = True
            self.doc = doc
            if self.machine_id not in self.doc["machines"]:
                self.doc["machines"][self.machine_id] = dump(defaults.machine_section(
                    self.registry, self.machine_id, self.machine_name, Capabilities()))
                self.new_machine = True
            self._write()

    def _set_aside(self, problems: list[str]) -> None:
        stamp = time.strftime("%Y%m%d-%H%M%S")
        kept = self.folder / f"layout.invalid-{stamp}.json"
        try:
            os.replace(self.path, kept)
        except OSError:
            kept = self.path
        self.problem = (f"layout.json was not used (kept as {kept.name}): " + "; ".join(problems[:5])
                        + (f" (and {len(problems) - 5} more)" if len(problems) > 5 else ""))
        log.error("layout: %s", self.problem)

    def _write(self) -> None:
        text = json.dumps(self.doc, indent=1, ensure_ascii=False)
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(text, encoding="utf-8")
        if self.path.exists():
            os.replace(self.path, self.bak)
        os.replace(tmp, self.path)

    # --- reading ---------------------------------------------------------------------------------------------

    def snapshot(self) -> dict[str, Any]:
        with self.lock:
            return json.loads(json.dumps(self.doc))

    def revisions(self) -> dict[str, Any]:
        with self.lock:
            return {"shared": self.doc["shared"]["revision"],
                    "machines": {mid: m["revision"] for mid, m in self.doc["machines"].items()}}

    def _changed(self) -> None:
        self._write()
        if self.on_change:
            self.on_change(self.revisions_unlocked())

    def revisions_unlocked(self) -> dict[str, Any]:
        return {"shared": self.doc["shared"]["revision"],
                "machines": {mid: m["revision"] for mid, m in self.doc["machines"].items()}}

    # --- writing ---------------------------------------------------------------------------------------------

    def _next_revision(self, section: dict[str, Any]) -> None:
        section["revision"] = section.get("revision", 0) + 1
        section["updatedAt"] = now_stamp()
        section["updatedBy"] = self.machine_id

    def set_capabilities(self, caps: dict[str, Any]) -> bool:
        """This machine's capabilities; bumps its section only if they changed. True if they did."""
        checked = dump(Capabilities.model_validate(caps))
        with self.lock:
            mine = self.doc["machines"][self.machine_id]
            if mine.get("capabilities") == checked:
                return False
            mine["capabilities"] = checked
            if self.new_machine:
                # The section was just made without knowing the hardware: build Resources for it now
                # (e.g. the Battery tile on a laptop). Only once, before anyone could have edited it.
                self.new_machine = False
                caps = Capabilities.model_validate(checked)
                fresh_res = dump(defaults.resources(self.registry, self.machine_id, caps))
                mine["screens"] = [fresh_res if x.get("builtIn") == "resources" else x for x in mine["screens"]]
            self._next_revision(mine)
            self._changed()
            return True

    def save_section(self, kind: str, section: dict[str, Any], machine_id: str | None = None) -> dict[str, Any]:
        """One section; see save_sections."""
        if kind == "shared":
            return self.save_sections(section, {})["shared"]
        assert machine_id is not None
        return self.save_sections(None, {machine_id: section})["machines"][machine_id]

    def save_sections(self, shared: dict[str, Any] | None, machines: dict[str, dict[str, Any]]) -> dict[str, Any]:
        """An edit from the editor: the given sections are checked, then saved together (a screen moved between
        shared and a machine changes two). Only sections whose content changed get a new revision. The whole
        document must still hold together. LayoutError, and nothing saved, if anything is wrong. → the document."""
        with self.lock:
            incoming: dict[str, Any] = {}
            if shared is not None:
                incoming["shared"] = dump(self._parse_shared(shared))
            parsed = {mid: dump(self._parse_machine(mid, sec)) for mid, sec in machines.items()}
            doc = json.loads(json.dumps(self.doc))
            changed = False
            if "shared" in incoming:
                changed |= self._apply_edit(doc, "shared", None, incoming["shared"])
            for mid, sec in parsed.items():
                if mid not in doc["machines"] and len(doc["machines"]) >= 8:
                    raise LayoutError(["Too many machines in the layout (at most 8)"])
                changed |= self._apply_edit(doc, "machine", mid, sec)
            problems = check(Layout.model_validate(doc), self.registry)
            if problems:
                raise LayoutError(problems)
            if changed:
                self.doc = doc
                self._changed()
            return json.loads(json.dumps(self.doc))

    def _apply_edit(self, doc: dict[str, Any], kind: str, mid: str | None, new: dict[str, Any]) -> bool:
        current = doc["shared"] if kind == "shared" else doc["machines"].get(mid or "")
        if current is not None and kind != "shared":
            new["capabilities"] = current.get("capabilities", new["capabilities"])  # written by the machine only
        meta = ("revision", "updatedAt", "updatedBy")
        if current is not None and {k: v for k, v in new.items() if k not in meta} == \
                {k: v for k, v in current.items() if k not in meta}:
            return False  # nothing changed in this section: keep its revision
        new["revision"] = (current or {}).get("revision", 0)
        self._next_revision(new)
        if kind == "shared":
            doc["shared"] = new
        else:
            doc["machines"][mid] = new
        return True

    def import_doc(self, raw: str | bytes) -> dict[str, Any]:
        """A layout file from Export (maybe from the other computer): checked whole, then saved as an edit of every
        section in it, so the phone carries it everywhere. Machine sections only in this agent's copy stay."""
        doc = self.parse(raw)
        return self.save_sections(doc["shared"], doc["machines"])

    def _parse_shared(self, section: dict[str, Any]) -> SharedSection:
        try:
            model = SharedSection.model_validate(section)
        except ValidationError as e:
            raise LayoutError(["shared › " + m for m in validation_messages(e)]) from None
        problems = check_shared(model, self.registry)
        if problems:
            raise LayoutError(problems)
        return model

    def _parse_machine(self, machine_id: str, section: dict[str, Any]) -> MachineSection:
        try:
            model = MachineSection.model_validate(section)
        except ValidationError as e:
            raise LayoutError([f"machines › {machine_id} › " + m for m in validation_messages(e)]) from None
        problems = check_machine(machine_id, model, self.registry)
        if problems:
            raise LayoutError(problems)
        return model

    # --- syncing with the phone (CONNECTION §6) ---------------------------------------------------------------

    def merge(self, shared: dict[str, Any] | None, machines: dict[str, dict[str, Any]]) -> dict[str, Any]:
        """The phone's sections → keep the newer ones; answer with the sections this agent has newer (or that the
        phone lacks). Every incoming section is checked first; one bad section refuses the whole sync
        (LayoutError) and nothing is stored."""
        with self.lock:
            incoming: dict[str, Any] = {}
            if shared is not None:
                incoming["shared"] = dump(self._parse_shared(shared))
            parsed_machines = {mid: dump(self._parse_machine(mid, sec)) for mid, sec in machines.items()}

            changed = False
            reply: dict[str, Any] = {"machines": {}}
            if "shared" in incoming:
                keep = sync.winner(self.doc["shared"], incoming["shared"])
                if keep is incoming["shared"] and not sync.same(keep, self.doc["shared"]):
                    self.doc["shared"] = keep
                    changed = True
                elif not sync.same(self.doc["shared"], incoming["shared"]):
                    reply["shared"] = self.doc["shared"]
            else:
                reply["shared"] = self.doc["shared"]

            for mid, theirs in parsed_machines.items():
                ours = self.doc["machines"].get(mid)
                if ours is None:
                    if len(self.doc["machines"]) >= 8:
                        raise LayoutError(["Too many machines in the layout (at most 8)"])
                    self.doc["machines"][mid] = theirs
                    changed = True
                    continue
                keep = sync.winner(ours, theirs)
                if keep is theirs and not sync.same(ours, theirs):
                    if mid == self.machine_id and theirs.get("capabilities") != ours.get("capabilities"):
                        # Capabilities are written only by this machine: keep ours, and stamp a newer revision so
                        # the phone takes the corrected section back.
                        theirs = dict(theirs, capabilities=ours["capabilities"])
                        self._next_revision(theirs)
                        reply["machines"][mid] = theirs
                    self.doc["machines"][mid] = theirs
                    changed = True
                elif not sync.same(ours, theirs):
                    reply["machines"][mid] = ours
            for mid, ours in self.doc["machines"].items():
                if mid not in parsed_machines:
                    reply["machines"][mid] = ours  # the phone hasn't seen this machine's section yet

            # The whole document must still hold together (e.g. screen ids unique across sections).
            problems = check(Layout.model_validate(self.doc), self.registry)
            if problems:
                self.doc = json.loads(self.path.read_text(encoding="utf-8"))  # undo: back to what is on disk
                raise LayoutError(problems)
            if changed:
                self._changed()
            return json.loads(json.dumps(reply))
