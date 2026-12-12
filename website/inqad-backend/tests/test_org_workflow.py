"""Organization verification lifecycle, document review, map data, SOS resolve and staff management (website admin)."""
from tests.conftest import API, ORIGIN, PW, login_web, make_admin
from tests.test_website import register_org


def _admin(client, db, **kw):
    a = make_admin(db, **kw)
    assert login_web(client, a.email, "apc").status_code == 200
    return a


def test_unmatched_commune_is_visible_to_wilaya_apc_and_claimed_on_approval(client, db):
    register_org(client, commune="Akbou")  # no APC exists for Akbou: apc_id stays NULL
    _admin(client, db)
    d = client.get(f"{API}/admin/organizations").json()
    ver = d["verifications"][0]
    assert ver["orgId"].startswith("ORG-") and ver["type"] == "Wilaya" and ver["legalRep"] == "Yacine Benali"
    assert [x["kind"] for x in ver["documents"]] == ["receipt", "statutes", "constitutiveMinutes", "addressProof", "boardList"]
    doc = client.get(f"{API}/admin/organizations/{ver['orgId']}/documents/receipt", params={"inline": "true"})
    assert doc.status_code == 200 and doc.headers["content-type"] == "application/pdf" and doc.headers["content-disposition"].startswith("inline")
    assert client.post(f"{API}/admin/organizations/verifications/{ver['id']}/decision", json={"decision": "approve"}, headers=ORIGIN).status_code == 200
    org = client.get(f"{API}/admin/organizations").json()["organizations"][0]
    assert org["status"] == "active" and all(x["status"] == "verified" for x in org["documents"])
    other = make_admin(db, "o@apc.dz", wilaya="Alger", commune="Alger Centre")
    client.cookies.clear()
    login_web(client, other.email, "apc")
    assert client.get(f"{API}/admin/organizations").json()["organizations"] == []


def test_suspend_reactivate_and_login_effects(client, db):
    register_org(client)
    _admin(client, db)
    org_id = client.get(f"{API}/admin/organizations").json()["organizations"][0]["id"]
    assert client.patch(f"{API}/admin/organizations/{org_id}/status", json={"status": "suspended"}, headers=ORIGIN).status_code == 409  # pending
    assert client.patch(f"{API}/admin/organizations/{org_id}/status", json={"status": "active"}, headers=ORIGIN).json()["status"] == "active"
    assert client.patch(f"{API}/admin/organizations/{org_id}/status", json={"status": "suspended"}, headers=ORIGIN).status_code == 422  # note
    assert client.patch(f"{API}/admin/organizations/{org_id}/status", json={"status": "suspended", "note": "Audit pending"}, headers=ORIGIN).status_code == 200
    client.cookies.clear()
    r = login_web(client, "contact@el-amel.dz", "association")
    assert r.status_code == 403 and r.json()["code"] == "account_suspended" and "Audit pending" in r.json()["message"]
    _admin(client, db)
    o = client.get(f"{API}/admin/organizations").json()["organizations"][0]
    assert o["status"] == "suspended" and o["decisionNote"] == "Audit pending"
    client.patch(f"{API}/admin/organizations/{org_id}/status", json={"status": "active"}, headers=ORIGIN)
    client.cookies.clear()
    assert login_web(client, "contact@el-amel.dz", "association").status_code == 200


def test_requests_carry_map_and_assignment_data(client, db, user_a):
    register_org(client)
    _admin(client, db)
    ver = client.get(f"{API}/admin/organizations").json()["verifications"][0]["id"]
    client.post(f"{API}/admin/organizations/verifications/{ver}/decision", json={"decision": "approve"}, headers=ORIGIN)
    client.patch(f"{API}/profile", json={"wilaya": "Béjaïa", "commune": "Béjaïa", "full_name": "Samira Khelifi", "latitude": 36.75, "longitude": 5.05}, headers=user_a)
    client.post(f"{API}/aid-requests", json={"category": "Shelter", "items": "tents", "people": 3}, headers=user_a)
    r = client.get(f"{API}/admin/requests").json()["requests"][0]
    assert (r["lat"], r["lng"]) == (36.75, 5.05) and r["assignments"] == []
    cand = r["organizations"][0]
    assert cand["match"] is False  # no stock yet, still selectable
    client.post(f"{API}/admin/requests/{r['id']}/assign", json={"organizationId": cand["id"]}, headers=ORIGIN)
    r = client.get(f"{API}/admin/requests").json()["requests"][0]
    assert r["assignments"][0]["status"] == "awaiting" and r["assignments"][0]["organizationId"] == cand["id"]
    assert client.patch(f"{API}/admin/requests/{r['id']}/status", json={"status": "review"}, headers=ORIGIN).json()["status"] == "review"
    b = client.get(f"{API}/admin/beneficiaries").json()["beneficiaries"][0]
    assert (b["lat"], b["lng"]) == (36.75, 5.05)


def test_sos_resolve_and_staff(client, db, user_a):
    _admin(client, db)
    client.patch(f"{API}/profile", json={"wilaya": "Béjaïa", "commune": "Béjaïa"}, headers=user_a)
    client.post(f"{API}/sos", json={"needs": ["water"], "latitude": 36.7, "longitude": 5.0}, headers=user_a)
    q = client.get(f"{API}/admin/sos").json()
    assert q["apc"] == "APC Béjaïa" and q["queue"][0]["lat"] == 36.7
    ref = q["queue"][0]["id"]
    assert client.post(f"{API}/admin/sos/{ref}/resolve", headers=ORIGIN).json()["status"] == "resolved"
    assert client.get(f"{API}/admin/sos").json()["queue"] == []
    assert client.get(f"{API}/sos", headers=user_a).json()[0]["status"] == "resolved"  # mobile history reflects it
    body = {"full_name": "Lynda Bouzid", "email": "l.bouzid@apc.dz", "role": "Request Manager", "password": PW}
    assert client.post(f"{API}/admin/staff", json=body, headers=ORIGIN).status_code == 201
    assert client.post(f"{API}/admin/staff", json=body, headers=ORIGIN).status_code == 409
    assert any(s["email"] == "l.bouzid@apc.dz" for s in client.get(f"{API}/admin/settings").json()["staff"])
    client.cookies.clear()
    assert login_web(client, "l.bouzid@apc.dz", "apc").status_code == 200
    assert client.post(f"{API}/admin/staff", json={**body, "email": "x@apc.dz"}, headers=ORIGIN).status_code == 403  # not owner


def test_org_dashboard_exposes_delivery_stage(client, db, user_a):
    register_org(client)
    _admin(client, db)
    ver = client.get(f"{API}/admin/organizations").json()["verifications"][0]["id"]
    client.post(f"{API}/admin/organizations/verifications/{ver}/decision", json={"decision": "approve"}, headers=ORIGIN)
    client.patch(f"{API}/profile", json={"wilaya": "Béjaïa", "commune": "Béjaïa"}, headers=user_a)
    client.post(f"{API}/aid-requests", json={"category": "Food", "items": "pack", "people": 2}, headers=user_a)
    r = client.get(f"{API}/admin/requests").json()["requests"][0]
    client.post(f"{API}/admin/requests/{r['id']}/assign", json={"organizationId": r["organizations"][0]["id"]}, headers=ORIGIN)
    client.cookies.clear()
    login_web(client, "contact@el-amel.dz", "association")
    don = client.get(f"{API}/organization/dashboard").json()["requests"][0]
    assert don["stage"] == "awaiting"
    client.post(f"{API}/organization/requests/{don['id']}/respond", json={"decision": "accept"}, headers=ORIGIN)
    client.post(f"{API}/organization/requests/{don['id']}/fulfill", json={"delivered_units": 5, "partial": True}, headers=ORIGIN)
    don = client.get(f"{API}/organization/dashboard").json()["requests"][0]
    assert don["status"] == "accepted" and don["stage"] == "partial" and don["delivered"] == 5


def test_sync_pull_with_cursor_includes_calls(client, user_a):
    cursor = client.get(f"{API}/sync/pull", headers=user_a).json()["cursor"]
    client.post(f"{API}/emergency-calls", json={"service": "Police"}, headers=user_a)
    ch = client.get(f"{API}/sync/pull", params={"cursor": cursor}, headers=user_a).json()["changes"]
    assert len(ch["emergency_calls"]) == 1


def test_place_names_match_regardless_of_accents_case_and_wilaya_code(client, db):
    """APC 'Bejaia' (typed without accents) must see an association registered as 'Béjaïa (6)' / ' BÉJAÏA '."""
    register_org(client, wilaya="Béjaïa (6)", commune=" BÉJAÏA ")
    _admin(client, db, wilaya="Bejaia", commune="bejaia")
    d = client.get(f"{API}/admin/organizations").json()
    assert len(d["verifications"]) == 1
    ver = d["verifications"][0]["id"]
    assert client.post(f"{API}/admin/organizations/verifications/{ver}/decision", json={"decision": "approve"}, headers=ORIGIN).status_code == 200
    client.cookies.clear()
    assert login_web(client, "contact@el-amel.dz", "association").status_code == 200
