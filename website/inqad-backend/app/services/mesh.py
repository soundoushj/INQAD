"""Server side of the existing BLE mesh protocol (offline_communication Flutter module).

Mirrors, byte for byte:
  * EmergencyMessage.toJson()                    (camelCase keys, epoch-millisecond dates)
  * MessageValidator.validate / validateReceived (lib/security/message_validator.dart)
  * EncryptionService._signedBytes / verify      (Ed25519 over compact JSON array)
  * EncryptionService.verifyReceipt              (rescue Ed25519 key signs "DELIVERED <id>")
The server never sees plaintext location/needs of mesh messages: they stay sealed (X25519 + AES-GCM) for
the rescue phone, which may upload the decrypted details afterwards.
"""
import base64
import json
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional, Tuple

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

from ..config import get_settings

MAX_HOPS = 10
MAX_BYTES = 2048
MAX_LIFETIME = timedelta(hours=48)
MESSAGE_TYPES = {"sos", "aidRequest"}
SEVERITIES = ["low", "medium", "high", "critical"]
NEEDS = {"medical", "water", "food", "shelter"}
STATUSES = {"pending", "stored", "delivered", "expired"}


class MeshRejected(Exception):
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


def millis_to_dt(ms: int) -> datetime:
    return datetime.fromtimestamp(ms / 1000, tz=timezone.utc)


def _b64(s: str) -> bytes:
    return base64.b64decode(s, validate=True)


def signed_bytes(m: Dict[str, Any]) -> bytes:
    """Dart: utf8.encode(jsonEncode([id, senderId, type, severity, createdAt, expiresAt, sealed]))."""
    arr = [m["id"], m["senderId"], m["type"], m["severity"], m["createdAt"], m["expiresAt"], m.get("sealed")]
    return json.dumps(arr, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def verify_signature(m: Dict[str, Any]) -> bool:
    sig, sealed = m.get("signature"), m.get("sealed")
    if not sig or not sealed:
        return False
    try:
        pub = Ed25519PublicKey.from_public_bytes(_b64(m["senderId"]))
        pub.verify(_b64(sig), signed_bytes(m))
        return True
    except (InvalidSignature, ValueError, KeyError, TypeError):
        return False


def validate_mesh_message(m: Dict[str, Any], now: Optional[datetime] = None) -> None:
    """Raises MeshRejected(reason). Reasons use the same words as the Flutter validator."""
    now = now or datetime.now(timezone.utc)
    required = ("id", "senderId", "type", "severity", "createdAt", "expiresAt", "hopCount")
    if any(k not in m for k in required):
        raise MeshRejected("missing fields")
    if len(json.dumps(m, separators=(",", ":")).encode()) > MAX_BYTES:
        raise MeshRejected("message too large")
    try:
        uuid.UUID(str(m["id"]))
    except ValueError:
        raise MeshRejected("bad id")
    if len(str(m["id"])) != 36:
        raise MeshRejected("bad id")
    if not isinstance(m["senderId"], str) or not m["senderId"] or len(m["senderId"]) > 64:
        raise MeshRejected("bad sender")
    if m["type"] not in MESSAGE_TYPES:
        raise MeshRejected("bad type")
    if m["severity"] not in SEVERITIES:
        raise MeshRejected("bad severity")
    for k in ("createdAt", "expiresAt", "hopCount"):
        if isinstance(m[k], bool) or not isinstance(m[k], int):
            raise MeshRejected(f"bad {k}")
    if not 0 <= m["hopCount"] <= MAX_HOPS:
        raise MeshRejected("bad hop count")
    try:
        created, expires = millis_to_dt(m["createdAt"]), millis_to_dt(m["expiresAt"])
    except (OverflowError, OSError, ValueError):
        raise MeshRejected("bad dates")
    if expires <= created:
        raise MeshRejected("bad dates")
    if expires - created > MAX_LIFETIME:
        raise MeshRejected("lifetime too long")
    if created > now + timedelta(minutes=10):
        raise MeshRejected("created in the future")
    if expires <= now and not get_settings().sos_accept_expired:
        raise MeshRejected("expired")
    # Mesh messages must be sealed: no readable location or needs.
    if m.get("latitude") is not None or m.get("longitude") is not None or m.get("needs"):
        raise MeshRejected("not encrypted")
    if not m.get("sealed") or not isinstance(m["sealed"], str):
        raise MeshRejected("not encrypted")
    try:
        sealed = _b64(m["sealed"])
    except ValueError:
        raise MeshRejected("bad sealed payload")
    if len(sealed) < 32 + 12 + 16:
        raise MeshRejected("bad sealed payload")
    if not verify_signature(m):
        raise MeshRejected("bad signature")


def verify_receipt(message_id: str, receipt_b64: str) -> bool:
    """Receipt = rescue phone's Ed25519 signature of 'DELIVERED <id>'. Key = second half of RESCUE_PUBLIC_KEY."""
    key = get_settings().rescue_public_key
    if key.count(".") != 1:
        return False
    try:
        Ed25519PublicKey.from_public_bytes(_b64(key.split(".")[1])).verify(
            _b64(receipt_b64), f"DELIVERED {message_id}".encode())
        return True
    except (InvalidSignature, ValueError):
        return False


# ---- server acknowledgement (optional) ---------------------------------------------------------
def _server_key() -> Optional[Ed25519PrivateKey]:
    seed = get_settings().server_signing_key
    if not seed:
        return None
    return Ed25519PrivateKey.from_private_bytes(_b64(seed))


def server_ack(message_id: str) -> Optional[str]:
    """Ed25519 signature of 'INQAD-ACK <id>' proving the platform stored the message."""
    k = _server_key()
    return base64.b64encode(k.sign(f"INQAD-ACK {message_id}".encode())).decode() if k else None


def server_public_key() -> Optional[str]:
    k = _server_key()
    if not k:
        return None
    from cryptography.hazmat.primitives import serialization
    raw = k.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return base64.b64encode(raw).decode()


def device_challenge(user_id: str) -> bytes:
    return f"INQAD-DEVICE:{user_id}".encode()


def verify_device_possession(device_public_key_b64: str, signature_b64: str, user_id: str) -> bool:
    try:
        Ed25519PublicKey.from_public_bytes(_b64(device_public_key_b64)).verify(
            _b64(signature_b64), device_challenge(user_id))
        return True
    except (InvalidSignature, ValueError):
        return False
