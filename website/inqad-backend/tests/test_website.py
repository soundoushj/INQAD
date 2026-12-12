import io

from tests.conftest import API, ORIGIN, PW, login_web, make_admin

PDF = b"%PDF-1.4\n" + b"x" * 200
PNG = b"\x89PNG\r\n\x1a\n" + b"x" * 200


def form(email="contact@el-amel.dz", reg="AG-16-2021-0482", commune="Béjaïa", **over):
    f = {"name": "Association El-Amel", "regNumber": reg, "type": "Wilaya", "regDate": "2021-03-02", "activity": "Humanitarian relief",
         "address": "14 Rue Didouche Mourad", "wilaya": "Béjaïa (6)", "commune": commune, "president": "Yacine Benali", "legalRep": "Yacine Benali",
         "officialEmail": email, "phone": "+213 21 63 44 19", "accountEmail": email, "password": PW}
    f.update(over)
    return f


def files():
    return {k: (f"{k}.pdf", io.BytesIO(PDF), "application/pdf") for k in ("receipt", "statutes", "constitutiveMinutes", "addressProof", "boardList")}


def register_org(client, **kw):
    return client.post(f"{API}/auth/register-association", data=form(**kw), files=files())


def approve(client, db, org_email="contact@el-amel.dz"):
    admin = make_admin(db)  # idempotent
    assert login_web(client, admin.email, "apc").status_code == 200
    d = client.get(f"{API}/admin/organizations").json()
    ver = d["verifications"][0]
    assert ver["received"] == 5 and ver["required"] == 5
    r = client.post(f"{API}/admin/organizations/verifications/{ver['id']}/decision", json={"decision": "approve", "note": ""}, headers=ORIGIN)
    assert r.status_code == 200, r.text
    client.post(f"{API}/auth/logout", headers=ORIGIN)
    client.cookies.clear()
    return admin


def test_association_signup_pending_then_approved(client, db, sent):
    make_admin(db)
    r = register_org(client)
    assert r.status_code == 201 and r.json()["reference"].startswith("VER-")
    blocked = login_web(client, "contact@el-amel.dz", "association")
    assert blocked.status_code == 403 and "approval" in blocked.json()["message"]
    approve(client, db)
    ok = login_web(client, "contact@el-amel.dz", "association")
    assert ok.status_code == 200
    d = client.get(f"{API}/organization/dashboard").json()
    assert d["profile"]["status"] == "approved" and d["profile"]["regNumber"] == "AG-16-2021-0482"
    assert d["organization"]["apc"] == "APC Béjaïa" and len(d["accreditation"]) == 5


def test_signup_validation(client, db):
    assert register_org(client, password="weak").status_code == 422
    bad_files = files()
    bad_files["receipt"] = ("evil.pdf", io.BytesIO(b"MZ\x90\x00 not a pdf"), "application/pdf")
    assert client.post(f"{API}/auth/register-association", data=form(), files=bad_files).status_code == 422
    missing = files()
    missing.pop("boardList")
    assert client.post(f"{API}/auth/register-association", data=form(), files=missing).status_code == 422
    assert register_org(client).status_code == 201
    assert register_org(client).status_code == 409  # same registration number / email
    # png is accepted too
    f2 = files()
    f2["statutes"] = ("s.png", io.BytesIO(PNG), "image/png")
    assert client.post(f"{API}/auth/register-association", data=form(email="b@x.dz", reg="AG-16-2022-0001"), files=f2).status_code == 201


def test_reject_requires_note(client, db):
    make_admin(db)
    register_org(client)
    login_web(client, "admin@apc-bejaia.dz", "apc")
    ver = client.get(f"{API}/admin/organizations").json()["verifications"][0]["id"]
    assert client.post(f"{API}/admin/organizations/verifications/{ver}/decision", json={"decision": "reject", "note": ""}, headers=ORIGIN).status_code == 422
    assert client.post(f"{API}/admin/organizations/verifications/{ver}/decision", json={"decision": "reject", "note": "Missing seal"}, headers=ORIGIN).status_code == 200
    client.cookies.clear()
    r = login_web(client, "contact@el-amel.dz", "association")
    assert r.status_code == 403 and "Missing seal" in r.json()["message"]


def test_full_coordination_flow(client, db, user_a):
    make_admin(db)
    register_org(client)
    approve(client, db)
    # beneficiary in the APC area asks for aid
    client.patch(f"{API}/profile", json={"wilaya": "Béjaïa", "commune": "Béjaïa", "family_count": 5, "full_name": "Samira Khelifi", "latitude": 36.75, "longitude": 5.05}, headers=user_a)
    client.post(f"{API}/aid-requests", json={"category": "Food & Medical", "items": "2 food packs, insulin", "people": 5, "priority": "urgent"}, headers=user_a)
    # association stocks resources
    login_web(client, "contact@el-amel.dz", "association")
    res = client.post(f"{API}/organization/resources", json={"name": "Family Food Packs", "category": "Food & Water", "status": "in", "quantity": 120, "unit": "Packs", "depot": "Warehouse A"}, headers=ORIGIN)
    rid = res.json()["resource"]["id"]
    adj = client.post(f"{API}/organization/resources/{rid}/adjust", json={"delta": -100}, headers=ORIGIN).json()["resource"]
    assert adj == {"id": rid, "units": 20, "status": "low"}
    assert client.post(f"{API}/organization/resources/{rid}/adjust", json={"delta": -999}, headers=ORIGIN).status_code == 422
    client.cookies.clear()
    # admin triages
    login_web(client, "admin@apc-bejaia.dz", "apc")
    reqs = client.get(f"{API}/admin/requests").json()
    r0 = reqs["requests"][0]
    assert r0["beneficiary"] == "Samira Khelifi" and r0["status"] == "new" and r0["organizations"][0]["name"] == "Association El-Amel"
    org_id = r0["organizations"][0]["id"]
    assert client.post(f"{API}/admin/requests/{r0['id']}/assign", json={"organizationId": org_id}, headers=ORIGIN).status_code == 200
    assert client.get(f"{API}/admin/requests").json()["requests"][0]["status"] == "sent"
    ov = client.get(f"{API}/admin/dashboard").json()
    assert ov["stats"][0]["label"] == "Beneficiaries" and ov["pipeline"][3][1] == 1 and ov["map"]["pins"]
    for p in ("beneficiaries", "organizations", "donations", "statistics", "settings"):
        assert client.get(f"{API}/admin/{p}").status_code == 200
    assert client.get(f"{API}/admin/reports/export", params={"format": "xlsx"}).headers["content-type"].startswith("application/vnd.openxmlformats")
    b = client.get(f"{API}/admin/beneficiaries").json()["beneficiaries"][0]
    assert b["family"] == 5 and b["status"] == "pending"
    assert client.patch(f"{API}/admin/beneficiaries/{b['id']}/status", json={"status": "verified"}, headers=ORIGIN).status_code == 200
    client.cookies.clear()
    # association answers
    login_web(client, "contact@el-amel.dz", "association")
    d = client.get(f"{API}/organization/dashboard").json()
    don = d["requests"][0]
    assert don["status"] == "awaiting" and don["priority"] is True and d["stats"]["awaiting"] == 1
    assert client.post(f"{API}/organization/requests/{don['id']}/respond", json={"decision": "accept"}, headers=ORIGIN).status_code == 200
    assert client.post(f"{API}/organization/requests/{don['id']}/respond", json={"decision": "accept"}, headers=ORIGIN).status_code == 200  # idempotent
    assert client.post(f"{API}/organization/requests/{don['id']}/respond", json={"decision": "decline"}, headers=ORIGIN).status_code == 409
    assert client.post(f"{API}/organization/requests/{don['id']}/fulfill", json={"delivered_units": 40}, headers=ORIGIN).status_code == 200
    assert client.get(f"{API}/organization/dashboard").json()["stats"]["delivered"] == 40
    # the beneficiary sees the request fulfilled
    assert client.get(f"{API}/aid-requests", headers=user_a).json()[0]["status"] == "fulfilled"


def test_admin_scope_isolation(client, db, user_a):
    a = make_admin(db, "a@apc.dz", wilaya="Béjaïa", commune="Béjaïa")
    b = make_admin(db, "b@apc.dz", wilaya="Alger", commune="Alger Centre")
    client.patch(f"{API}/profile", json={"wilaya": "Béjaïa", "commune": "Béjaïa", "full_name": "Samira Khelifi"}, headers=user_a)
    client.post(f"{API}/aid-requests", json={"category": "Food", "items": "pack", "people": 2}, headers=user_a)
    login_web(client, "a@apc.dz", "apc")
    assert len(client.get(f"{API}/admin/requests").json()["requests"]) == 1
    client.cookies.clear()
    login_web(client, "b@apc.dz", "apc")
    assert client.get(f"{API}/admin/requests").json()["requests"] == []
    assert client.get(f"{API}/admin/beneficiaries").json()["beneficiaries"] == []


def test_org_cannot_use_admin_or_mobile_endpoints(client, db):
    make_admin(db)
    register_org(client)
    approve(client, db)
    login_web(client, "contact@el-amel.dz", "association")
    assert client.get(f"{API}/admin/requests").status_code == 403
    assert client.get(f"{API}/profile").status_code == 403


def test_news_public(client, db):
    make_admin(db)
    login_web(client, "admin@apc-bejaia.dz", "apc")
    client.post(f"{API}/admin/news", json={"title": "Water deliveries", "category": "Floods", "source": "Civil Relief"}, headers=ORIGIN)
    client.cookies.clear()
    assert client.get(f"{API}/news").json()[0]["title"] == "Water deliveries"
