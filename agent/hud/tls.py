"""The agent's own HTTPS certificate (SECURITY §4).

Created once, on first start, in %APPDATA%\\HUD\\tls\\: an ECDSA P-256 key and a self-signed certificate valid for
10 years. The phone pins the certificate's SHA-256 fingerprint at pairing, so nothing in the certificate (names,
addresses) needs to match how the phone reaches the computer.

`cryptography` is imported only when a certificate is created; on every other start the files are just read
(the fingerprint comes from the standard `ssl` and `hashlib` modules), which keeps the agent's RAM down.
"""

from __future__ import annotations

import hashlib
import logging
import os
import ssl
from dataclasses import dataclass
from pathlib import Path

log = logging.getLogger(__name__)

CERT_FILE = "cert.pem"
KEY_FILE = "key.pem"


@dataclass(frozen=True)
class Identity:
    cert: Path
    key: Path
    fingerprint: str  # SHA-256 of the certificate (DER), 64 lowercase hex characters

    @property
    def check_code(self) -> str:
        """What the tray, the editor and the phone show to compare: the fingerprint's first 8 characters."""
        f = self.fingerprint[:8].upper()
        return f"{f[:4]} {f[4:]}"


def fingerprint_of(cert_pem: bytes) -> str:
    return hashlib.sha256(ssl.PEM_cert_to_DER_cert(cert_pem.decode("ascii"))).hexdigest()


def load_or_create(folder: Path, name: str) -> Identity:
    """The certificate in [folder], made first if either file is missing or unreadable."""
    cert, key = folder / CERT_FILE, folder / KEY_FILE
    try:
        return Identity(cert, key, fingerprint_of(cert.read_bytes())) if key.is_file() else _create(folder, name)
    except (OSError, ValueError) as e:
        log.warning("certificate unreadable (%s): making a new one; phones must pair again", e)
        return _create(folder, name)


def _create(folder: Path, name: str) -> Identity:
    import datetime

    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.x509.oid import NameOID

    folder.mkdir(parents=True, exist_ok=True)
    pk = ec.generate_private_key(ec.SECP256R1())
    subject = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, f"HUD {name}"[:64])])
    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(subject)
        .public_key(pk.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=3650))
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .sign(pk, hashes.SHA256())
    )
    key_pem = pk.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                               serialization.NoEncryption())
    cert_pem = cert.public_bytes(serialization.Encoding.PEM)
    key_path, cert_path = folder / KEY_FILE, folder / CERT_FILE
    _write_private(key_path, key_pem)
    tmp = cert_path.with_suffix(".tmp")
    tmp.write_bytes(cert_pem)
    os.replace(tmp, cert_path)
    ident = Identity(cert_path, key_path, fingerprint_of(cert_pem))
    log.info("new HTTPS certificate created (check code %s)", ident.check_code)
    return ident


def _write_private(path: Path, data: bytes) -> None:
    """Write the private key readable by the current user only (SECURITY §4)."""
    tmp = path.with_suffix(".tmp")
    tmp.write_bytes(data)
    restrict_to_user(tmp)
    os.replace(tmp, path)


def restrict_to_user(path: Path) -> None:
    """Replace the file's ACL with one entry: full control for the current user (no inherited entries)."""
    if os.name != "nt":
        os.chmod(path, 0o600)
        return
    import ntsecuritycon as con
    import win32api
    import win32security

    token = win32security.OpenProcessToken(win32api.GetCurrentProcess(), win32security.TOKEN_QUERY)
    user = win32security.GetTokenInformation(token, win32security.TokenUser)[0]
    dacl = win32security.ACL()
    dacl.AddAccessAllowedAce(win32security.ACL_REVISION, con.FILE_ALL_ACCESS, user)
    win32security.SetNamedSecurityInfo(
        str(path), win32security.SE_FILE_OBJECT,
        win32security.DACL_SECURITY_INFORMATION | win32security.PROTECTED_DACL_SECURITY_INFORMATION,
        None, None, dacl, None)
