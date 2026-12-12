from tests.conftest import API, ORIGIN, PW, login_web, make_admin, register_user


def test_otp_register_login_refresh_logout(client, sent):
    headers, body = register_user(client, sent)
    assert body["user"]["role"] == "individual" and body["user"]["phone"] == "+213555218409"
    assert client.get(f"{API}/auth/me", headers=headers).json()["full_name"] == "Samira Khelifi"
    r = client.post(f"{API}/auth/login", json={"phone": "0555218409", "password": PW})
    assert r.status_code == 200
    old = r.json()["refresh_token"]
    r2 = client.post(f"{API}/auth/refresh", json={"refresh_token": old})
    assert r2.status_code == 200 and r2.json()["refresh_token"] != old
    # replaying the rotated token is theft -> whole session revoked
    assert client.post(f"{API}/auth/refresh", json={"refresh_token": old}).status_code == 401
    assert client.post(f"{API}/auth/refresh", json={"refresh_token": r2.json()["refresh_token"]}).status_code == 401
    h = {"Authorization": "Bearer " + body["access_token"]}
    client.post(f"{API}/auth/logout", headers=h)
    assert client.get(f"{API}/auth/me", headers=h).status_code == 401


def test_register_requires_valid_otp_and_strong_password(client, sent):
    client.post(f"{API}/auth/otp/request", json={"phone": "0555218409", "purpose": "register"})
    assert client.post(f"{API}/auth/otp/verify", json={"phone": "0555218409", "purpose": "register", "code": "000000"}).status_code == 400
    r = client.post(f"{API}/auth/register", json={"phone": "0555218409", "password": PW, "full_name": "Ab", "verification_token": "bad"})
    assert r.status_code in (400, 422)


def test_wrong_password_and_lockout(client, sent):
    register_user(client, sent)
    for _ in range(3):
        assert client.post(f"{API}/auth/login", json={"phone": "0555218409", "password": "wrong"}).status_code == 401
    assert client.post(f"{API}/auth/login", json={"phone": "0555218409", "password": PW}).status_code == 200


def test_password_reset_by_email_revokes_sessions(client, sent, db):
    admin = make_admin(db)
    token_h = client.post(f"{API}/auth/login", json={"email": admin.email, "password": PW}).json()["access_token"]
    assert client.post(f"{API}/auth/password-reset", json={"email": "ghost@x.dz"}).status_code == 200  # no enumeration
    assert not sent["email"]
    client.post(f"{API}/auth/password-reset", json={"email": admin.email})
    token = sent["email"][-1][2].split("token=")[1].split()[0]
    assert client.post(f"{API}/auth/password-reset/confirm", json={"token": token, "new_password": "N3w!Passw0rd#"}).status_code == 200
    assert client.post(f"{API}/auth/password-reset/confirm", json={"token": token, "new_password": "N3w!Passw0rd#"}).status_code == 400
    assert client.get(f"{API}/auth/me", headers={"Authorization": "Bearer " + token_h}).status_code == 401
    assert client.post(f"{API}/auth/login", json={"email": admin.email, "password": "N3w!Passw0rd#"}).status_code == 200


def test_role_separation_and_web_cookie_session(client, db):
    admin = make_admin(db)
    assert login_web(client, admin.email, "association").status_code == 401  # admin cannot log in as association
    r = login_web(client, admin.email, "apc")
    assert r.status_code == 200 and "inqad_access" in r.cookies
    assert client.get(f"{API}/admin/requests").status_code == 200  # cookie auth (GET)
    assert client.post(f"{API}/auth/logout", headers={"Origin": "http://evil.example"}).status_code == 200
    # state-changing cookie request from a foreign origin is blocked
    assert client.post(f"{API}/admin/news", json={"title": "Hello news", "category": "Floods"}, headers={"Origin": "http://evil.example"}).status_code == 403
    assert client.post(f"{API}/admin/news", json={"title": "Hello news", "category": "Floods"}, headers=ORIGIN).status_code == 201


def test_error_shape_has_message(client):
    r = client.post(f"{API}/auth/login", json={"email": "nope", "password": "x"})
    assert r.status_code == 422 and r.json()["message"] and r.json()["code"] == "validation_error"


def _mobile_code(client, sent, phone):
    n = len(sent["sms"])
    assert client.post(f"{API}/auth/otp/request", json={"phone": phone, "purpose": "mobile"}).status_code == 200
    assert len(sent["sms"]) == n + 1
    return sent["sms"][-1][1].split("code: ")[1][:6]


def test_mobile_passwordless_sign_in_creates_then_reuses_account(client, sent, monkeypatch):
    from app.config import get_settings
    monkeypatch.setattr(get_settings(), "otp_resend_seconds", 0)
    code = _mobile_code(client, sent, "0555300400")
    r = client.post(f"{API}/auth/otp/verify", json={"phone": "0555300400", "purpose": "mobile", "code": code})
    assert r.status_code == 200, r.text
    first = r.json()
    assert first["is_new_account"] is True and first["user"]["role"] == "individual" and first["user"]["phone"] == "+213555300400"
    h = {"Authorization": "Bearer " + first["access_token"]}
    assert client.patch(f"{API}/profile", json={"full_name": "Amina Saadi", "wilaya": "Béjaïa", "commune": "Akbou"}, headers=h).status_code == 200
    # wrong code is refused, the same phone signs in again into the same account
    code = _mobile_code(client, sent, "0555300400")
    assert client.post(f"{API}/auth/otp/verify", json={"phone": "0555300400", "purpose": "mobile", "code": "000000" if code != "000000" else "111111"}).status_code == 400
    again = client.post(f"{API}/auth/otp/verify", json={"phone": "0555300400", "purpose": "mobile", "code": code}).json()
    assert again["is_new_account"] is False and again["user"]["id"] == first["user"]["id"] and again["user"]["full_name"] == "Amina Saadi"
    # refresh works for the mobile session
    assert client.post(f"{API}/auth/refresh", json={"refresh_token": again["refresh_token"]}).status_code == 200


def test_mobile_sign_in_reaches_existing_password_account(client, sent, monkeypatch):
    from app.config import get_settings
    monkeypatch.setattr(get_settings(), "otp_resend_seconds", 0)
    _, reg = register_user(client, sent, "0555218409", "Samira Khelifi")
    code = _mobile_code(client, sent, "0555218409")
    r = client.post(f"{API}/auth/otp/verify", json={"phone": "0555218409", "purpose": "mobile", "code": code}).json()
    assert r["is_new_account"] is False and r["user"]["id"] == reg["user"]["id"]
