"""Framework-free checks of the security and mesh-protocol code."""
import base64
import os
import time
import uuid
from datetime import timedelta

import pytest

from app import security, utils
from app.services import mesh
from tests.conftest import Device


def test_password_hash_roundtrip():
    h = security.hash_password("Str0ng!Passw0rd")
    assert security.verify_password("Str0ng!Passw0rd", h) and not security.verify_password("x", h)
    assert security.password_problems("short") and not security.password_problems("Str0ng!Passw0rd")


def test_jwt_type_is_enforced():
    t = security.create_jwt("u", "access", timedelta(minutes=1))
    assert security.decode_jwt(t, "access")["sub"] == "u"
    with pytest.raises(Exception):
        security.decode_jwt(t, "refresh")


def test_medical_cipher_bound_to_owner():
    c = security.encrypt_medical('{"blood_type":"O+"}', "u1:self")
    assert "O+" not in c
    assert security.decrypt_medical(c, "u1:self") == '{"blood_type":"O+"}'
    with pytest.raises(security.MedicalCipherError):
        security.decrypt_medical(c, "u2:self")


def test_phone_normalisation():
    assert utils.normalize_phone("0555 21 84 09") == "+213555218409"
    assert utils.normalize_phone("+213-555-218-409") == "+213555218409"
    with pytest.raises(ValueError):
        utils.normalize_phone("abc")


def test_dart_signature_format_verifies_and_detects_tampering():
    d = Device()
    m = d.message()
    mesh.validate_mesh_message(m)
    with pytest.raises(mesh.MeshRejected) as e:
        mesh.validate_mesh_message({**m, "severity": "low"})
    assert e.value.reason == "bad signature"


@pytest.mark.parametrize("patch,reason", [({"latitude": 1.0, "longitude": 2.0}, "not encrypted"), ({"hopCount": 11}, "bad hop count"),
                                          ({"id": "nope"}, "bad id"), ({"type": "x"}, "bad type")])
def test_mesh_validation_reasons(patch, reason):
    m = Device().message(**patch)
    with pytest.raises(mesh.MeshRejected) as e:
        mesh.validate_mesh_message(m)
    assert e.value.reason == reason


def test_expired_and_too_long_lifetime():
    d, now = Device(), int(time.time() * 1000)
    with pytest.raises(mesh.MeshRejected) as e:
        mesh.validate_mesh_message(d.message(createdAt=now - 7200_000, expiresAt=now - 3600_000))
    assert e.value.reason == "expired"
    with pytest.raises(mesh.MeshRejected) as e:
        mesh.validate_mesh_message(d.message(expiresAt=now + 49 * 3600_000))
    assert e.value.reason == "lifetime too long"


def test_device_possession_proof():
    d = Device()
    uid = str(uuid.uuid4())
    assert mesh.verify_device_possession(d.id, d.possession_proof(uid), uid)
    assert not mesh.verify_device_possession(d.id, d.possession_proof(uid), str(uuid.uuid4()))
