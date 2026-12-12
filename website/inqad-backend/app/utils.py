import re
import secrets
import unicodedata
from datetime import datetime, timezone
from typing import Optional

from .config import get_settings

_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"  # Crockford base32


def make_ref(prefix: str) -> str:
    """Human-readable public reference, e.g. REQ-7K3QX9AB (used by the website)."""
    return f"{prefix}-" + "".join(secrets.choice(_ALPHABET) for _ in range(8))


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def aware(dt: Optional[datetime]) -> Optional[datetime]:
    """SQLite returns naive datetimes; treat them as UTC."""
    if dt is None:
        return None
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def normalize_phone(raw: str) -> str:
    """Return +<digits> (E.164-like). Local Algerian numbers (0555...) get the default country code."""
    s = re.sub(r"[\s().-]", "", raw or "")
    if s.startswith("00"):
        s = "+" + s[2:]
    if s.startswith("+"):
        digits = s[1:]
    elif s.startswith("0"):
        digits = get_settings().default_country_code + s[1:]
    else:
        digits = s
    if not digits.isdigit() or not (8 <= len(digits) <= 15):
        raise ValueError("invalid phone number")
    return "+" + digits


def time_ago(dt: datetime) -> str:
    secs = int((utcnow() - aware(dt)).total_seconds())
    if secs < 60:
        return "just now"
    if secs < 3600:
        return f"{secs // 60}m ago"
    if secs < 86400:
        return f"{secs // 3600}h ago"
    return f"{secs // 86400}d ago"


def norm_place(name: Optional[str]) -> str:
    """Comparable wilaya/commune key: 'Béjaïa (6)', 'BEJAIA', ' bejaia ' -> 'bejaia'. Accents, case, wilaya codes,
    hyphens/apostrophes and repeated spaces are ignored so APC routing does not depend on how a name was typed."""
    s = re.sub(r"\s*\(\d+\)\s*$", "", name or "")
    s = re.sub(r"^\s*\d+\s*[-.]\s*", "", s)
    s = "".join(c for c in unicodedata.normalize("NFKD", s) if not unicodedata.combining(c))
    return " ".join(re.sub(r"[-'’`_]", " ", s).lower().split())
