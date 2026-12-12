"""Organization document storage + upload validation (PDF/JPEG/PNG, <= MAX_UPLOAD_MB, magic-byte check)."""
import hashlib
import os
import uuid
from typing import Optional, Tuple

from ..config import get_settings
from ..errors import ApiError

DOC_KINDS = {
    "receipt": "Association Registration Receipt (Récépissé d'enregistrement)",
    "statutes": "Association Statutes (Statuts)",
    "constitutiveMinutes": "Constitutive General Assembly Minutes",
    "addressProof": "Headquarters Address Proof",
    "boardList": "Founding Members and Executive Board List",
}
ALLOWED = {"application/pdf": b"%PDF", "image/jpeg": b"\xff\xd8\xff", "image/png": b"\x89PNG\r\n\x1a\n"}


def sniff(content: bytes) -> Optional[str]:
    for ctype, magic in ALLOWED.items():
        if content.startswith(magic):
            return ctype
    return None


def validate_upload(kind: str, filename: str, content: bytes) -> Tuple[str, str]:
    s = get_settings()
    if not content:
        raise ApiError(422, "validation_error", f"{kind}: the file is empty.")
    if len(content) > s.max_upload_mb * 1024 * 1024:
        raise ApiError(413, "file_too_large", f"{kind}: files must be {s.max_upload_mb} MB or smaller.")
    ctype = sniff(content)
    if ctype is None:
        raise ApiError(422, "invalid_file_type", f"{kind}: only PDF, JPG or PNG files are accepted.")
    return ctype, hashlib.sha256(content).hexdigest()


def save(content: bytes) -> Tuple[Optional[bytes], Optional[str]]:
    """Returns (db_content, storage_path). Exactly one is set."""
    s = get_settings()
    if s.storage_backend == "db":
        return content, None
    os.makedirs(s.upload_dir, exist_ok=True)
    name = uuid.uuid4().hex
    with open(os.path.join(s.upload_dir, name), "wb") as f:
        f.write(content)
    return None, name


def load(content: Optional[bytes], path: Optional[str]) -> bytes:
    if content is not None:
        return content
    base = os.path.realpath(get_settings().upload_dir)
    full = os.path.realpath(os.path.join(base, path or ""))
    if not full.startswith(base + os.sep) or not os.path.exists(full):
        raise ApiError(404, "not_found", "File not found.")
    with open(full, "rb") as f:
        return f.read()
