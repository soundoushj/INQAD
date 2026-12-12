"""Prints fresh secrets for .env (run once, store them in your host's secret manager)."""
import base64, secrets
from cryptography.fernet import Fernet
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization

print("JWT_SECRET=" + secrets.token_urlsafe(64))
print("OTP_HMAC_KEY=" + secrets.token_urlsafe(48))
print("MEDICAL_ENCRYPTION_KEYS=" + Fernet.generate_key().decode())
k = Ed25519PrivateKey.generate()
raw = k.private_bytes(serialization.Encoding.Raw, serialization.PrivateFormat.Raw, serialization.NoEncryption())
print("SERVER_SIGNING_KEY=" + base64.b64encode(raw).decode())
