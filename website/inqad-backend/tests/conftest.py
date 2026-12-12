import os

os.environ.update({"APP_ENV": "test", "DATABASE_URL": "sqlite://", "JWT_SECRET": "t" * 48, "OTP_HMAC_KEY": "test-hmac",
                   "CORS_ORIGINS": "http://localhost:5173", "STORAGE_BACKEND": "db", "RESCUE_PUBLIC_KEY": ""})

import base64  # noqa: E402
import time  # noqa: E402
import uuid  # noqa: E402

import pytest  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app import models  # noqa: E402
from app.database import Base, SessionLocal, engine  # noqa: E402
from app.deps import limiter  # noqa: E402
from app.main import app  # noqa: E402
from app.security import hash_password  # noqa: E402
from app.services import messaging  # noqa: E402

API = "/api/v1"
PW = "Str0ng!Passw0rd"
ORIGIN = {"Origin": "http://localhost:5173"}


@pytest.fixture(autouse=True)
def fresh_db(monkeypatch):
    Base.metadata.drop_all(engine)
    Base.metadata.create_all(engine)
    limiter.reset()
    sent = {"sms": [], "email": []}
    monkeypatch.setattr(messaging, "send_sms", lambda to, text: sent["sms"].append((to, text)))
    monkeypatch.setattr(messaging, "send_email", lambda to, subject, body: sent["email"].append((to, subject, body)))
    app.state.sent = sent
    yield sent


@pytest.fixture()
def sent(fresh_db):
    return fresh_db


@pytest.fixture()
def client():
    return TestClient(app)


@pytest.fixture()
def db():
    s = SessionLocal()
    yield s
    s.close()


def register_user(client, sent, phone="0555218409", name="Samira Khelifi"):
    client.post(f"{API}/auth/otp/request", json={"phone": phone, "purpose": "register"})
    code = sent["sms"][-1][1].split("code: ")[1][:6]
    vt = client.post(f"{API}/auth/otp/verify", json={"phone": phone, "purpose": "register", "code": code}).json()["verification_token"]
    r = client.post(f"{API}/auth/register", json={"phone": phone, "password": PW, "full_name": name, "verification_token": vt})
    assert r.status_code == 201, r.text
    return {"Authorization": "Bearer " + r.json()["access_token"]}, r.json()


@pytest.fixture()
def user_a(client, sent):
    return register_user(client, sent, "0555218409", "Samira Khelifi")[0]


@pytest.fixture()
def user_b(client, sent):
    return register_user(client, sent, "0555884112", "Nabil Haddad")[0]


def make_admin(db, email="admin@apc-bejaia.dz", apc=True, wilaya="Béjaïa", commune="Béjaïa"):
    existing = db.query(models.User).filter_by(email=email).first()
    db.commit()  # end the read transaction: the in-memory test database shares one connection with the app
    if existing:
        return existing
    apc_row = None
    if apc:
        apc_row = db.query(models.Apc).filter_by(wilaya=wilaya, commune=commune).first() or models.Apc(name=f"APC {commune}", wilaya=wilaya, commune=commune)
        db.add(apc_row)
        db.flush()
    u = models.User(role="admin", email=email, password_hash=hash_password(PW), full_name="Karim Mansouri", apc_id=apc_row.id if apc_row else None, is_apc_owner=True)
    db.add(u)
    db.commit()
    return u


def login_web(client, email, role):
    r = client.post(f"{API}/auth/login", json={"email": email, "password": PW, "remember": False, "role": role}, headers=ORIGIN)
    return r


class Device:
    """Mimics the Flutter EncryptionService + EmergencyMessage for protocol-level tests."""
    def __init__(self):
        self.key = Ed25519PrivateKey.generate()
        raw = self.key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        self.id = base64.b64encode(raw).decode()

    def message(self, **over):
        from app.services import mesh
        now = int(time.time() * 1000)
        m = {"id": str(uuid.uuid4()), "senderId": self.id, "type": "sos", "latitude": None, "longitude": None, "severity": "critical",
             "needs": [], "createdAt": now, "expiresAt": now + 24 * 3600 * 1000, "hopCount": 1, "status": "pending",
             "sealed": base64.b64encode(bytes(range(32)) + bytes(80)).decode()}
        m.update(over)
        m["signature"] = base64.b64encode(self.key.sign(mesh.signed_bytes(m))).decode()
        return m

    def possession_proof(self, user_id):
        from app.services import mesh
        return base64.b64encode(self.key.sign(mesh.device_challenge(str(user_id)))).decode()
