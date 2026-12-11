"""Release signing for HUD's update check (SECURITY §8, SETUP §7).

    python scripts/release_sign.py key                     make the key pair once (prints the public key)
    python scripts/release_sign.py manifest <version> <setup.exe> <app.apk> <notes.txt> <out-dir>
                                                           write latest.json and latest.json.sig

The private key lives in %USERPROFILE%\\.hud-signing\\release-ed25519.pem (or HUD_SIGNING_DIR), next to the APK key,
never in the repo. Back that folder up: without the key, no installed HUD will accept a new version. The public key
is in agent/hud/updates.py (PUBLIC_KEY); a new key means every HUD must be updated by hand once.
"""

from __future__ import annotations

import base64
import datetime
import hashlib
import json
import os
import re
import sys
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey


def key_path() -> Path:
    base = os.environ.get("HUD_SIGNING_DIR") or os.path.join(os.path.expanduser("~"), ".hud-signing")
    return Path(base) / "release-ed25519.pem"


def public_b64(key: Ed25519PrivateKey) -> str:
    raw = key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return base64.b64encode(raw).decode()


def load_key() -> Ed25519PrivateKey:
    k = serialization.load_pem_private_key(key_path().read_bytes(), password=None)
    assert isinstance(k, Ed25519PrivateKey)
    return k


def make_key() -> None:
    p = key_path()
    if p.exists():
        print(f"Key already there: {p}\nPublic key: {public_b64(load_key())}")
        return
    p.parent.mkdir(parents=True, exist_ok=True)
    k = Ed25519PrivateKey.generate()
    p.write_bytes(k.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                  serialization.NoEncryption()))
    print(f"Made {p} (back this folder up)\nPublic key: {public_b64(k)}")


def file_entry(path: Path) -> dict:
    data = path.read_bytes()
    return {"name": path.name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def manifest(version: str, setup: Path, apk: Path, notes: Path, out: Path) -> None:
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise SystemExit("version must be x.y.z")
    doc = {
        "version": version,
        "date": datetime.date.today().isoformat(),
        "notes": notes.read_text(encoding="utf-8").strip()[:2000],
        "files": {"windows": file_entry(setup), "android": file_entry(apk)},
    }
    body = json.dumps(doc, indent=1, ensure_ascii=False).encode()
    out.mkdir(parents=True, exist_ok=True)
    (out / "latest.json").write_bytes(body)
    (out / "latest.json.sig").write_text(base64.b64encode(load_key().sign(body)).decode())
    print(f"Signed latest.json for {version} in {out}")


if __name__ == "__main__":
    if sys.argv[1:2] == ["key"]:
        make_key()
    elif sys.argv[1:2] == ["manifest"] and len(sys.argv) == 7:
        manifest(sys.argv[2], *(Path(a) for a in sys.argv[3:7]))
    else:
        raise SystemExit(__doc__)
