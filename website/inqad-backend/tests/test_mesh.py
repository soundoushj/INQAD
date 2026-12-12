import time

from tests.conftest import API, Device, PW, make_admin


def admin_headers(client, db):
    a = make_admin(db)
    return {"Authorization": "Bearer " + client.post(f"{API}/auth/login", json={"email": a.email, "password": PW}).json()["access_token"]}, a


def test_upload_dedupe_and_rejections(client, user_a):
    d = Device()
    good, dup = d.message(), None
    plain = d.message(latitude=36.7, longitude=3.0)
    tampered = {**d.message(), "severity": "low"}
    r = client.post(f"{API}/sos/mesh", json={"messages": [good, plain, tampered]}, headers=user_a).json()["results"]
    assert [x["status"] for x in r] == ["accepted", "rejected", "rejected"]
    assert r[1]["reason"] == "not encrypted" and r[2]["reason"] == "bad signature"
    again = client.post(f"{API}/sos/mesh", json={"messages": [good]}, headers=user_a).json()["results"][0]
    assert again["status"] == "duplicate"  # second relay uploading the same message


def test_sender_id_collision_is_rejected(client, user_a):
    d1, d2 = Device(), Device()
    m1 = d1.message()
    client.post(f"{API}/sos/mesh", json={"messages": [m1]}, headers=user_a)
    forged = d2.message(id=m1["id"])  # valid signature by another key, same message id
    r = client.post(f"{API}/sos/mesh", json={"messages": [forged]}, headers=user_a).json()["results"][0]
    assert r["status"] == "rejected" and r["reason"] == "id conflict"


def test_device_link_details_and_admin_view(client, user_a, db):
    me = client.get(f"{API}/auth/me", headers=user_a).json()
    d = Device()
    assert client.post(f"{API}/devices", json={"public_key": d.id, "signature": Device().possession_proof(me["id"])}, headers=user_a).status_code == 422
    assert client.post(f"{API}/devices", json={"public_key": d.id, "signature": d.possession_proof(me["id"])}, headers=user_a).status_code == 201
    admin_h, _ = admin_headers(client, db)  # APC must exist before the profile is matched to it
    client.patch(f"{API}/profile", json={"wilaya": "Béjaïa", "commune": "Béjaïa", "full_name": "Samira Khelifi"}, headers=user_a)
    m = d.message()
    client.post(f"{API}/sos/mesh", json={"messages": [m]}, headers=user_a)
    q = client.get(f"{API}/admin/sos", headers=admin_h).json()
    assert q["queue"][0]["channel"] == "mesh" and q["queue"][0]["who"] == "Samira Khelifi"
    assert "encrypted" in q["queue"][0]["text"] and q["queue"][0]["coords"] == "Location not available"
    ref = q["queue"][0]["id"]
    sid = m["id"]
    assert client.post(f"{API}/sos/{sid}/details", json={"latitude": 36.75, "longitude": 5.05, "needs": ["medical", "shelter"]}, headers=user_a).status_code == 403
    assert client.post(f"{API}/sos/{sid}/details", json={"latitude": 36.75, "longitude": 5.05, "needs": ["medical", "shelter"]}, headers=admin_h).status_code == 200
    q = client.get(f"{API}/admin/sos", headers=admin_h).json()
    assert "Medical + Shelter" in q["queue"][0]["text"] and q["queue"][0]["coords"].startswith("36.7500° N")
    r = client.post(f"{API}/admin/sos/{ref}/donation-request", headers=admin_h).json()
    assert r["request"].startswith("REQ-") and client.post(f"{API}/admin/sos/{ref}/donation-request", headers=admin_h).json() == r


def test_online_sos_idempotent(client, user_a):
    import uuid
    body = {"id": str(uuid.uuid4()), "needs": ["water"], "latitude": 36.7, "longitude": 3.0}
    assert client.post(f"{API}/sos", json=body, headers=user_a).status_code == 201
    assert client.post(f"{API}/sos", json=body, headers=user_a).status_code == 200
    assert len(client.get(f"{API}/sos", headers=user_a).json()) == 1
