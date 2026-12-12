"""Pure security helpers (no framework imports): password hashing, JWT, HMAC tokens, medical encryption."""
import base64
import hashlib
import hmac
import os
import re
import secrets
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional

import jwt
from cryptography.fernet import Fernet, InvalidToken, MultiFernet

from .config import get_settings

# ---------------------------------------------------------------- passwords (scrypt, stdlib)
_N, _R, _P = 2 ** 15, 8, 1


def hash_password(password: str) -> str:
    salt = os.urandom(16)
    dk = hashlib.scrypt(password.encode(), salt=salt, n=_N, r=_R, p=_P, maxmem=128 * 1024 * 1024, dklen=32)
    return "scrypt$%d$%d$%d$%s$%s" % (_N, _R, _P, base64.b64encode(salt).decode(), base64.b64encode(dk).decode())


def verify_password(password: str, stored: str) -> bool:
    try:
        scheme, n, r, p, salt, dk = stored.split("$")
        if scheme != "scrypt":
            return False
        calc = hashlib.scrypt(password.encode(), salt=base64.b64decode(salt), n=int(n), r=int(r), p=int(p),
                              maxmem=128 * 1024 * 1024, dklen=32)
        return hmac.compare_digest(calc, base64.b64decode(dk))
    except Exception:
        return False


def password_problems(password: str) -> list:
    """Same rules as the website sign-up form."""
    out = []
    if len(password) < 10:
        out.append("at least 10 characters")
    if not (re.search(r"[A-Z]", password) and re.search(r"[a-z]", password) and re.search(r"\d", password)):
        out.append("uppercase, lowercase and a number")
    if not re.search(r"[^A-Za-z0-9\s]", password):
        out.append("at least one special symbol")
    return out


# ---------------------------------------------------------------- JWT
def _now() -> datetime:
    return datetime.now(timezone.utc)


def create_jwt(sub: str, token_type: str, expires: timedelta, extra: Optional[Dict[str, Any]] = None) -> str:
    s = get_settings()
    payload = {"sub": sub, "typ": token_type, "iat": _now(), "exp": _now() + expires, "jti": secrets.token_hex(8)}
    payload.update(extra or {})
    return jwt.encode(payload, s.jwt_secret or "dev-insecure-secret-change-me-0123456789", algorithm=s.jwt_algorithm)


def decode_jwt(token: str, expected_type: str) -> Dict[str, Any]:
    s = get_settings()
    data = jwt.decode(token, s.jwt_secret or "dev-insecure-secret-change-me-0123456789",
                      algorithms=[s.jwt_algorithm], options={"require": ["exp", "sub", "typ"]})
    if data.get("typ") != expected_type:
        raise jwt.InvalidTokenError("wrong token type")
    return data


# ---------------------------------------------------------------- HMAC hashing for OTP / opaque tokens
def _hmac_key() -> bytes:
    return (get_settings().otp_hmac_key or "dev-insecure-hmac-key").encode()


def hmac_hash(value: str) -> str:
    return hmac.new(_hmac_key(), value.encode(), hashlib.sha256).hexdigest()


def new_numeric_code(length: int = 6) -> str:
    return "".join(str(secrets.randbelow(10)) for _ in range(length))


def new_opaque_token() -> str:
    return secrets.token_urlsafe(48)


# ---------------------------------------------------------------- medical encryption (Fernet / MultiFernet)
class MedicalCipherError(Exception):
    pass


def _fernet() -> MultiFernet:
    raw = get_settings().medical_encryption_keys
    if not raw:
        if get_settings().is_production:
            raise MedicalCipherError("MEDICAL_ENCRYPTION_KEYS not configured")
        # Deterministic dev/test key so local data survives restarts. Never used in production.
        raw = base64.urlsafe_b64encode(hashlib.sha256(b"inqad-dev-medical-key").digest()).decode()
    return MultiFernet([Fernet(k.strip().encode()) for k in raw.split(",") if k.strip()])


def encrypt_medical(plaintext: str, aad: str = "") -> str:
    # Bind ciphertext to its owner so a row copied between users cannot be decrypted as theirs.
    return _fernet().encrypt(f"{aad}\n{plaintext}".encode()).decode()


def decrypt_medical(token: str, aad: str = "") -> str:
    try:
        text = _fernet().decrypt(token.encode()).decode()
    except InvalidToken as exc:
        raise MedicalCipherError("cannot decrypt medical record") from exc
    prefix, _, body = text.partition("\n")
    if prefix != aad:
        raise MedicalCipherError("medical record ownership mismatch")
    return body
