from typing import Optional

from fastapi import APIRouter, Depends, Request, Response
from fastapi.concurrency import run_in_threadpool
from sqlalchemy.orm import Session

from ..config import get_settings
from ..database import get_db
from ..deps import ACCESS_COOKIE, REFRESH_COOKIE, client_ip, current_session, current_user, limiter
from ..errors import ApiError
from ..models import AuthSession, User
from ..schemas import (ChangePasswordIn, LoginIn, OtpRequestIn, OtpVerifyIn, PasswordResetConfirmIn, PasswordResetRequestIn,
                       RefreshIn, RegisterIndividualIn, TokenOut, UserOut)
from ..security import hash_password, verify_password
from ..services import auth as svc
from ..services import org as org_svc
from ..services import storage
from ..utils import aware, utcnow

router = APIRouter(prefix="/auth", tags=["Authentication"])


def _set_cookies(resp: Response, sess: AuthSession, cookie_jwt: str, refresh: str, persistent: bool) -> None:
    s = get_settings()
    age = max(int((aware(sess.expires_at) - utcnow()).total_seconds()), 1) if persistent else None
    common = dict(httponly=True, secure=s.cookie_secure, samesite=s.cookie_samesite, domain=s.cookie_domain or None)
    resp.set_cookie(ACCESS_COOKIE, cookie_jwt, max_age=age, path="/", **common)
    resp.set_cookie(REFRESH_COOKIE, refresh, max_age=age, path="/api/v1/auth", **common)


def _clear_cookies(resp: Response) -> None:
    s = get_settings()
    resp.delete_cookie(ACCESS_COOKIE, path="/", domain=s.cookie_domain or None)
    resp.delete_cookie(REFRESH_COOKIE, path="/api/v1/auth", domain=s.cookie_domain or None)


@router.post("/login", response_model=TokenOut, summary="Sign in (website: email+role, mobile: phone or email)")
def login(body: LoginIn, request: Request, response: Response, db: Session = Depends(get_db)):
    ident = (body.email or body.phone or "").lower()
    limiter.check(f"login-ip:{client_ip(request)}", 60, 60)
    limiter.check(f"login-id:{ident}", 10, 60)
    client = body.client or ("web" if body.role in ("association", "apc") else "mobile")
    user = svc.authenticate(db, body.email, body.phone, body.password, body.role)
    data, sess, cookie_jwt, refresh = svc.token_response(db, user, client, body.remember, request.headers.get("user-agent"))
    if client == "web":
        _set_cookies(response, sess, cookie_jwt, refresh, body.remember)
    return data


@router.post("/refresh", response_model=TokenOut, summary="Exchange a refresh token for new tokens (rotation)")
def refresh(request: Request, response: Response, body: Optional[RefreshIn] = None, db: Session = Depends(get_db)):
    token = (body.refresh_token if body else None) or request.cookies.get(REFRESH_COOKIE)
    if not token:
        raise ApiError(401, "invalid_refresh", "Session expired. Please sign in again.")
    if request.cookies.get(REFRESH_COOKIE) and not (body and body.refresh_token):
        from ..deps import _check_origin
        _check_origin(request)
    limiter.check(f"refresh:{client_ip(request)}", 60, 60)
    data, sess, cookie_jwt, new_refresh = svc.rotate_refresh(db, token)
    if sess.client == "web":
        _set_cookies(response, sess, cookie_jwt, new_refresh, True)
    return data


@router.post("/logout", summary="Revoke the current session (always 200)")
def logout(request: Request, response: Response, db: Session = Depends(get_db)):
    try:
        sess = current_session(request, db)
        sess.revoked_at = utcnow()
        db.commit()
    except ApiError as e:
        if e.code == "csrf_blocked":
            return {"ok": True}  # a foreign site must not be able to sign the user out
    _clear_cookies(response)
    return {"ok": True}


@router.get("/me", response_model=UserOut)
def me(user: User = Depends(current_user), db: Session = Depends(get_db)):
    return svc.user_out(user, db)


@router.post("/otp/request", summary="Send an SMS code (register | login | password_reset | mobile)")
def otp_request(body: OtpRequestIn, request: Request, db: Session = Depends(get_db)):
    limiter.check(f"otp-ip:{client_ip(request)}", 20, 3600)
    limiter.check(f"otp-phone:{body.phone}", 5, 3600)
    svc.request_otp(db, body.phone, body.purpose)
    return {"ok": True, "message": "If the number is eligible, a code has been sent."}


@router.post("/otp/verify", summary="Verify an SMS code. purpose=register -> verification_token; purpose=login|mobile -> tokens")
def otp_verify(body: OtpVerifyIn, request: Request, response: Response, db: Session = Depends(get_db)):
    limiter.check(f"otpv-ip:{client_ip(request)}", 30, 3600)
    if body.purpose == "password_reset":
        raise ApiError(422, "validation_error", "Use /auth/password-reset/confirm with phone and code.")
    svc.consume_otp(db, body.phone, body.purpose, body.code)
    if body.purpose == "mobile":
        user, created = svc.mobile_sign_in(db, body.phone)
        data, _, _, _ = svc.token_response(db, user, "mobile", False, request.headers.get("user-agent"))
        return {**data, "is_new_account": created}
    if body.purpose == "register":
        return {"verification_token": svc.otp_verification_token(body.phone, "register"), "expires_in": 900}
    user = db.query(User).filter(User.phone == body.phone).first()
    if not user or not user.is_active or user.role != "individual":
        raise ApiError(401, "invalid_credentials", "Incorrect phone number or code.")
    user.phone_verified = True
    data, _, _, _ = svc.token_response(db, user, "mobile", False, request.headers.get("user-agent"))
    return data


@router.post("/register", response_model=TokenOut, status_code=201, summary="Register an individual (after OTP verification)")
def register(body: RegisterIndividualIn, request: Request, db: Session = Depends(get_db)):
    limiter.check(f"reg-ip:{client_ip(request)}", 20, 3600)
    user = svc.register_individual(db, body.phone, body.password, body.full_name, body.email, body.verification_token)
    data, _, _, _ = svc.token_response(db, user, "mobile", False, request.headers.get("user-agent"))
    return data


@router.post("/register-association", status_code=201, summary="Association sign-up (multipart/form-data, 5 documents)")
async def register_association(request: Request, db: Session = Depends(get_db)):
    limiter.check(f"regorg-ip:{client_ip(request)}", 10, 3600)
    s = get_settings()
    if int(request.headers.get("content-length") or 0) > (s.max_upload_mb * 5 + 2) * 1024 * 1024:
        raise ApiError(413, "file_too_large", "The upload is too large.")
    form = await request.form()
    fields = {k: v for k, v in form.items() if isinstance(v, str)}
    files = {}
    for kind in storage.DOC_KINDS:
        f = form.get(kind)
        if f is not None and hasattr(f, "read"):
            content = await f.read(s.max_upload_mb * 1024 * 1024 + 1)
            files[kind] = (f.filename or kind, content)
    org = await run_in_threadpool(org_svc.register_association, db, fields, files)
    return {"reference": org_svc.ver_ref(org), "status": "pending",
            "message": "Registration received. Access stays locked until the APC administrator approves it."}


@router.post("/password-reset", summary="Request a reset link by email (always 200)")
def password_reset(body: PasswordResetRequestIn, request: Request, db: Session = Depends(get_db)):
    limiter.check(f"pr-ip:{client_ip(request)}", 10, 3600)
    limiter.check(f"pr-id:{body.email.lower()}", 3, 3600)
    svc.request_email_reset(db, body.email)
    return {"ok": True, "message": "If an account exists for this email, a reset link is on its way."}


@router.post("/password-reset/confirm", summary="Set a new password (email token, or phone + SMS code)")
def password_reset_confirm(body: PasswordResetConfirmIn, request: Request, db: Session = Depends(get_db)):
    limiter.check(f"prc-ip:{client_ip(request)}", 20, 3600)
    svc.confirm_reset(db, body.new_password, body.token, body.phone, body.code)
    return {"ok": True}


@router.post("/change-password", summary="Change password; other sessions are revoked")
def change_password(body: ChangePasswordIn, sess: AuthSession = Depends(current_session), user: User = Depends(current_user), db: Session = Depends(get_db)):
    if not verify_password(body.current_password, user.password_hash):
        raise ApiError(400, "invalid_password", "Current password is incorrect.")
    svc.check_password_policy(body.new_password)
    user.password_hash = hash_password(body.new_password)
    svc.revoke_user_sessions(db, user.id, except_id=sess.id)
    db.commit()
    return {"ok": True}
