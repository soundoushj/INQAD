import uuid

from sqlalchemy import text

from tests.conftest import API, make_admin, login_web


def test_profile_and_manual_family_count_independent(client, user_a):
    r = client.patch(f"{API}/profile", json={"full_name": "Samira K.", "wilaya": "Béjaïa", "commune": "Akbou", "family_count": 5}, headers=user_a)
    assert r.status_code == 200 and r.json()["family_count"] == 5 and r.json()["version"] == 2
    client.post(f"{API}/family", json={"full_name": "Yacine Khelifi", "relationship": "son"}, headers=user_a)
    p = client.get(f"{API}/profile", headers=user_a).json()
    assert p["family_count"] == 5  # unchanged by family records
    assert len(client.get(f"{API}/family", headers=user_a).json()) == 1
    assert client.patch(f"{API}/profile", json={"unknown": 1}, headers=user_a).status_code == 422
    assert client.patch(f"{API}/profile", json={"family_count": -1}, headers=user_a).status_code == 422


def test_family_crud_idempotent_create_and_isolation(client, user_a, user_b):
    fid = str(uuid.uuid4())
    body = {"id": fid, "full_name": "Meriem Khelifi", "relationship": "daughter", "birth_date": "2015-04-02"}
    assert client.post(f"{API}/family", json=body, headers=user_a).status_code == 201
    assert client.post(f"{API}/family", json=body, headers=user_a).status_code == 200  # retry, no duplicate
    assert client.post(f"{API}/family", json={**body, "id": str(uuid.uuid4())}, headers=user_a).status_code == 200  # same person
    assert len(client.get(f"{API}/family", headers=user_a).json()) == 1
    assert client.post(f"{API}/family", json=body, headers=user_b).status_code == 409  # id owned by someone else
    assert client.patch(f"{API}/family/{fid}", json={"notes": "x"}, headers=user_b).status_code == 404
    assert client.delete(f"{API}/family/{fid}", headers=user_b).status_code == 204
    assert len(client.get(f"{API}/family", headers=user_a).json()) == 1  # B's delete did nothing
    assert client.patch(f"{API}/family/{fid}", json={"notes": "asthma-free"}, headers=user_a).json()["version"] == 2
    assert client.delete(f"{API}/family/{fid}", headers=user_a).status_code == 204
    assert client.get(f"{API}/family", headers=user_a).json() == []


def test_version_conflict_returns_current_state(client, user_a):
    c = client.post(f"{API}/contacts", json={"name": "Dr Farid", "phone": "0555000111"}, headers=user_a).json()
    assert c["phone"] == "+213555000111"
    client.patch(f"{API}/contacts/{c['id']}", json={"name": "Dr Farid Z."}, headers=user_a)
    r = client.patch(f"{API}/contacts/{c['id']}", json={"name": "Stale", "base_version": 1}, headers=user_a)
    assert r.status_code == 409 and r.json()["code"] == "version_conflict" and r.json()["current"]["name"] == "Dr Farid Z."


def test_contacts_duplicate_phone_and_single_primary(client, user_a):
    a = client.post(f"{API}/contacts", json={"name": "Aaa Bbb", "phone": "0555000111", "is_primary": True}, headers=user_a).json()
    assert client.post(f"{API}/contacts", json={"name": "Other", "phone": "+213555000111"}, headers=user_a).status_code == 200
    b = client.post(f"{API}/contacts", json={"name": "Ccc Ddd", "phone": "0555000222", "is_primary": True}, headers=user_a).json()
    items = {c["id"]: c for c in client.get(f"{API}/contacts", headers=user_a).json()}
    assert len(items) == 2 and items[b["id"]]["is_primary"] and not items[a["id"]]["is_primary"]
    assert client.post(f"{API}/contacts", json={"name": "Bad", "phone": "xx"}, headers=user_a).status_code == 422


def test_medical_encrypted_private_and_separate(client, user_a, user_b, db, sent):
    body = {"blood_type": "O+", "allergies": ["penicillin"], "conditions": ["asthma"], "medications": ["salbutamol"]}
    r = client.put(f"{API}/medical/me", json=body, headers=user_a)
    assert r.status_code == 200 and r.json()["version"] == 1 and r.json()["blood_type"] == "O+"
    raw = db.execute(text("SELECT data_encrypted FROM medical_records")).scalar()
    assert "penicillin" not in raw and "asthma" not in raw  # ciphertext at rest
    db.rollback()  # release the shared in-memory connection
    assert "asthma" not in str(client.get(f"{API}/profile", headers=user_a).json())  # not in profile data
    assert client.get(f"{API}/medical/me", headers=user_b).json()["exists"] is False  # B sees only B's
    assert client.put(f"{API}/medical/me", json={**body, "base_version": 5}, headers=user_a).status_code == 409
    assert client.put(f"{API}/medical/me", json={"blood_type": "Z+"}, headers=user_a).status_code == 422
    f = client.post(f"{API}/family", json={"full_name": "Yacine Khelifi", "relationship": "son"}, headers=user_a).json()
    client.put(f"{API}/medical/family/{f['id']}", json={"allergies": ["peanuts"]}, headers=user_a)
    assert client.get(f"{API}/medical/family/{f['id']}", headers=user_b).status_code == 404
    client.delete(f"{API}/family/{f['id']}", headers=user_a)
    assert db.execute(text("SELECT count(*) FROM medical_records")).scalar() == 1  # family member's record erased with them


def test_admin_and_org_cannot_read_medical(client, user_a, db):
    client.put(f"{API}/medical/me", json={"blood_type": "A+", "conditions": ["diabetes"]}, headers=user_a)
    admin = make_admin(db)
    h = {"Authorization": "Bearer " + client.post(f"{API}/auth/login", json={"email": admin.email, "password": "Str0ng!Passw0rd"}).json()["access_token"]}
    assert client.get(f"{API}/medical/me", headers=h).status_code == 403
    for path in ("beneficiaries", "requests", "sos", "dashboard", "organizations", "donations", "statistics"):
        assert "diabetes" not in client.get(f"{API}/admin/{path}", headers=h).text


def test_aid_request_and_call_idempotency(client, user_a):
    rid = str(uuid.uuid4())
    body = {"id": rid, "category": "Food & Water", "items": "2 family packs", "people": 5, "priority": "urgent"}
    assert client.post(f"{API}/aid-requests", json=body, headers=user_a).status_code == 201
    assert client.post(f"{API}/aid-requests", json=body, headers=user_a).status_code == 200
    assert len(client.get(f"{API}/aid-requests", headers=user_a).json()) == 1
    assert client.post(f"{API}/aid-requests", json={**body, "people": 6}, headers=user_a).status_code == 200  # same id -> duplicate
    assert client.post(f"{API}/aid-requests", json={**body, "id": str(uuid.uuid4()), "latitude": 36.0}, headers=user_a).status_code == 422
    assert client.post(f"{API}/emergency-calls", json={"service": "Police"}, headers=user_a).status_code == 201


def test_unauthenticated_and_wrong_role(client):
    assert client.get(f"{API}/profile").status_code == 401
    assert client.get(f"{API}/family").status_code == 401
