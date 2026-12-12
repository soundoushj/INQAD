"""Authentication logic: sessions/tokens, OTP, login, registration, password reset."""
import uuid
from datetime import timedelta
from typing import Optional, Tuple

import jwt
from sqlalchemy import func, or_
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..config import get_settings
from ..errors import ApiError
from ..models import Apc, AuthSession, Organization, OtpCode, Profile, ResetToken, User
from ..security import (create_jwt, decode_jwt, hash_password, hmac_hash, new_numeric_code, new_opaque_token,
                        password_problems, verify_password)
from ..utils import aware, make_ref, norm_place, utcnow
from . import messaging

ROLE_MAP = {"association": "organization", "apc": "admin", "organization": "organization",
            "admin": "admin", "individual": "individual"}
_DUMMY_HASH = hash_password("dummy-password-for-timing")


def user_out(user: User, db: Session) -> dict:
    name = user.full_name
    if user.role == "individual":
        p = db.get(Profile, user.id)
        name = p.full_name if p else None
    return {"id": user.id, "role": user.role, "email": user.email, "phone": user.phone,
            "phone_verified": user.phone_verified, "full_name": name}


def check_password_policy(pw: str) -> None:
    problems = password_problems(pw)
    if problems:
        raise ApiError(422, "weak_password", "Password must include: " + "; ".join(problems) + ".")


# ------------------------------------------------------------------ sessions & tokens
def create_session(db: Session, user: User, client: str, remember: bool, ua: Optional[str]) -> Tuple[AuthSession, str, str, str, int]:
    """Returns (session, access_jwt, refresh_token, cookie_jwt, access_expires_in_seconds)."""
    s = get_settings()
    if client == "web":
        life = timedelta(days=s.web_session_remember_days) if remember else timedelta(hours=s.web_session_hours)
    else:
        life = timedelta(days=s.refresh_token_days)
    refresh = new_opaque_token()
    sess = AuthSession(user_id=user.id, refresh_hash=hmac_hash(refresh), client=client,
                       user_agent=(ua or "")[:255] or None, expires_at=utcnow() + life)
    db.add(sess)
    db.flush()
    access_ttl = timedelta(minutes=s.access_token_minutes)
    extra = {"sid": str(sess.id), "role": user.role}
    access = create_jwt(str(user.id), "access", access_ttl, extra)
    cookie_jwt = create_jwt(str(user.id), "access", life, extra) if client == "web" else access
    return sess, access, refresh, cookie_jwt, int(access_ttl.total_seconds())


def token_response(db: Session, user: User, client: str, remember: bool, ua: Optional[str]):
    sess, access, refresh, cookie_jwt, expires_in = create_session(db, user, client, remember, ua)
    user.last_login_at = utcnow()
    db.commit()
    return ({"access_token": access, "refresh_token": refresh, "token_type": "bearer", "expires_in": expires_in,
             "user": user_out(user, db)}, sess, cookie_jwt, refresh)


def rotate_refresh(db: Session, refresh_token: str):
    h = hmac_hash(refresh_token)
    sess = db.query(AuthSession).filter(or_(AuthSession.refresh_hash == h, AuthSession.prev_refresh_hash == h)).first()
    if not sess or sess.revoked_at or aware(sess.expires_at) <= utcnow():
        raise ApiError(401, "invalid_refresh", "Session expired. Please sign in again.")
    if sess.prev_refresh_hash == h and sess.refresh_hash != h:
        # An already-rotated token was replayed: assume theft, kill the whole session.
        sess.revoked_at = utcnow()
        db.commit()
        raise ApiError(401, "refresh_reuse", "Session expired. Please sign in again.")
    user = db.get(User, sess.user_id)
    if not user or not user.is_active:
        raise ApiError(401, "account_disabled", "This account is not active.")
    s = get_settings()
    new_refresh = new_opaque_token()
    sess.prev_refresh_hash, sess.refresh_hash = sess.refresh_hash, hmac_hash(new_refresh)
    ttl = timedelta(minutes=s.access_token_minutes)
    extra = {"sid": str(sess.id), "role": user.role}
    access = create_jwt(str(user.id), "access", ttl, extra)
    remaining = aware(sess.expires_at) - utcnow()
    cookie_jwt = create_jwt(str(user.id), "access", remaining, extra) if sess.client == "web" else access
    db.commit()
    return ({"access_token": access, "refresh_token": new_refresh, "token_type": "bearer",
             "expires_in": int(ttl.total_seconds()), "user": user_out(user, db)}, sess, cookie_jwt, new_refresh)


def revoke_user_sessions(db: Session, user_id: uuid.UUID, except_id: Optional[uuid.UUID] = None) -> None:
    q = db.query(AuthSession).filter(AuthSession.user_id == user_id, AuthSession.revoked_at.is_(None))
    for sess in q:
        if sess.id != except_id:
            sess.revoked_at = utcnow()


# ------------------------------------------------------------------ login
def authenticate(db: Session, email: Optional[str], phone: Optional[str], password: str, role: Optional[str]) -> User:
    if not email and not phone:
        raise ApiError(422, "validation_error", "Provide an email or a phone number.")
    s = get_settings()
    q = db.query(User)
    user = q.filter(func.lower(User.email) == email.lower()).first() if email else q.filter(User.phone == phone).first()
    bad = ApiError(401, "invalid_credentials", "Incorrect email/phone or password.")
    if not user:
        verify_password(password, _DUMMY_HASH)  # equalise timing
        raise bad
    if user.locked_until and aware(user.locked_until) > utcnow():
        raise ApiError(429, "account_locked", "Too many failed attempts. Try again later.")
    if not verify_password(password, user.password_hash):
        user.failed_logins += 1
        if user.failed_logins >= s.max_failed_logins:
            user.locked_until = utcnow() + timedelta(minutes=s.lockout_minutes)
            user.failed_logins = 0
        db.commit()
        raise bad
    if role and ROLE_MAP[role] != user.role:
        raise bad  # do not reveal that the account exists under another role
    if not user.is_active:
        raise ApiError(403, "account_disabled", "This account is not active.")
    user.failed_logins, user.locked_until = 0, None
    if user.role == "organization":
        org = db.query(Organization).filter(Organization.owner_id == user.id).one_or_none()
        if org is None or org.status == "pending":
            raise ApiError(403, "account_pending", "Your association is awaiting approval by the APC administrator.")
        if org.status == "rejected":
            raise ApiError(403, "account_rejected", "Your association registration was rejected."
                           + (f" Reason: {org.decision_note}" if org.decision_note else ""))
        if org.status == "suspended":
            raise ApiError(403, "account_suspended", "Your association account has been suspended by the APC administrator."
                           + (f" Reason: {org.decision_note}" if org.decision_note else ""))
    return user


# ------------------------------------------------------------------ OTP
def request_otp(db: Session, phone: str, purpose: str) -> None:
    s = get_settings()
    now = utcnow()
    last = db.query(OtpCode).filter(OtpCode.phone == phone, OtpCode.purpose == purpose).order_by(OtpCode.created_at.desc()).first()
    if last and (now - aware(last.created_at)).total_seconds() < s.otp_resend_seconds:
        raise ApiError(429, "otp_too_soon", f"Please wait {s.otp_resend_seconds} seconds before requesting another code.")
    exists = db.query(User.id).filter(User.phone == phone).first() is not None
    # Anti-enumeration: same response whether or not we actually send.
    if (purpose == "register" and exists) or (purpose in ("login", "password_reset") and not exists):
        return
    if purpose == "mobile" and exists and db.query(User.id).filter(User.phone == phone, User.role != "individual").first():
        return  # staff accounts never sign in through the beneficiary app
    for old in db.query(OtpCode).filter(OtpCode.phone == phone, OtpCode.purpose == purpose, OtpCode.consumed_at.is_(None)):
        old.consumed_at = now
    code = new_numeric_code(6)
    db.add(OtpCode(phone=phone, purpose=purpose, code_hash=hmac_hash(f"{phone}:{purpose}:{code}"),
                   expires_at=now + timedelta(minutes=s.otp_ttl_minutes)))
    db.commit()
    try:
        messaging.send_sms(phone, f"INQAD code: {code}. Valid for {s.otp_ttl_minutes} minutes. Do not share it.")
    except messaging.DeliveryError:
        raise ApiError(502, "sms_failed", "Could not send the SMS right now. Please try again.")


def consume_otp(db: Session, phone: str, purpose: str, code: str) -> None:
    s = get_settings()
    row = (db.query(OtpCode).filter(OtpCode.phone == phone, OtpCode.purpose == purpose, OtpCode.consumed_at.is_(None))
           .order_by(OtpCode.created_at.desc()).first())
    bad = ApiError(400, "invalid_code", "The code is incorrect or has expired.")
    if not row or aware(row.expires_at) <= utcnow() or row.attempts >= s.otp_max_attempts:
        raise bad
    row.attempts += 1
    if hmac_hash(f"{phone}:{purpose}:{code}") != row.code_hash:
        db.commit()
        raise bad
    row.consumed_at = utcnow()
    db.commit()


def otp_verification_token(phone: str, purpose: str) -> str:
    return create_jwt(phone, "otp", timedelta(minutes=15), {"purpose": purpose})


def read_verification_token(token: str, phone: str, purpose: str) -> None:
    try:
        data = decode_jwt(token, "otp")
    except jwt.PyJWTError:
        raise ApiError(400, "invalid_verification", "Phone verification expired. Request a new code.")
    if data["sub"] != phone or data.get("purpose") != purpose:
        raise ApiError(400, "invalid_verification", "Phone verification does not match.")


# ------------------------------------------------------------------ registration
def resolve_apc(db: Session, wilaya: Optional[str], commune: Optional[str]) -> Optional[uuid.UUID]:
    if not (wilaya and commune):
        return None
    w, c = norm_place(wilaya), norm_place(commune)
    if not (w and c):
        return None
    for apc in db.query(Apc).order_by(Apc.created_at):
        if norm_place(apc.wilaya) == w and norm_place(apc.commune) == c:
            return apc.id
    return None


def register_individual(db: Session, phone: str, password: str, full_name: str, email: Optional[str], token: str) -> User:
    read_verification_token(token, phone, "register")
    check_password_policy(password)
    if db.query(User.id).filter(User.phone == phone).first() or (email and db.query(User.id).filter(func.lower(User.email) == email.lower()).first()):
        raise ApiError(409, "already_registered", "An account with this phone number or email already exists.")
    user = User(role="individual", phone=phone, email=email.lower() if email else None, password_hash=hash_password(password), phone_verified=True)
    db.add(user)
    try:
        db.flush()
        db.add(Profile(user_id=user.id, full_name=full_name, ref=make_ref("BEN")))
        db.commit()
    except IntegrityError:
        db.rollback()
        raise ApiError(409, "already_registered", "An account with this phone number or email already exists.")
    return user


def mobile_sign_in(db: Session, phone: str) -> Tuple[User, bool]:
    """Phone verified by SMS (purpose=mobile): returns the beneficiary account, creating it on first use.
    The account gets an unusable random password; the app signs in with SMS codes only."""
    user = db.query(User).filter(User.phone == phone).first()
    if user is not None:
        if not user.is_active or user.role != "individual":
            raise ApiError(401, "invalid_credentials", "Incorrect phone number or code.")
        user.phone_verified = True
        return user, False
    user = User(role="individual", phone=phone, password_hash=hash_password(new_opaque_token()), phone_verified=True)
    db.add(user)
    try:
        db.flush()
        db.add(Profile(user_id=user.id, ref=make_ref("BEN")))
        db.commit()
    except IntegrityError:
        db.rollback()
        user = db.query(User).filter(User.phone == phone, User.role == "individual").first()
        if user is None:
            raise ApiError(409, "already_registered", "An account with this phone number already exists.")
        return user, False
    return user, True


# ------------------------------------------------------------------ password reset
def request_email_reset(db: Session, email: str) -> None:
    user = db.query(User).filter(func.lower(User.email) == email.lower(), User.is_active.is_(True)).first()
    if not user:
        return
    s = get_settings()
    raw = new_opaque_token()
    db.add(ResetToken(user_id=user.id, token_hash=hmac_hash(raw), expires_at=utcnow() + timedelta(minutes=s.reset_token_minutes)))
    db.commit()
    link = f"{s.website_base_url.rstrip('/')}/#/reset-password?token={raw}"
    try:
        messaging.send_email(user.email, "INQAD password reset",
                             f"Use this link to reset your password (valid {s.reset_token_minutes} minutes):\n{link}\n\n"
                             "If you did not request this, ignore this message.")
    except messaging.DeliveryError:
        pass  # never reveal delivery problems for an account lookup


def confirm_reset(db: Session, new_password: str, token: Optional[str], phone: Optional[str], code: Optional[str]) -> None:
    check_password_policy(new_password)
    user: Optional[User] = None
    if token:
        row = db.query(ResetToken).filter(ResetToken.token_hash == hmac_hash(token)).first()
        if not row or row.used_at or aware(row.expires_at) <= utcnow():
            raise ApiError(400, "invalid_token", "This reset link is invalid or has expired.")
        row.used_at = utcnow()
        user = db.get(User, row.user_id)
    elif phone and code:
        consume_otp(db, phone, "password_reset", code)
        user = db.query(User).filter(User.phone == phone).first()
    else:
        raise ApiError(422, "validation_error", "Provide a reset token, or a phone number and code.")
    if not user:
        raise ApiError(400, "invalid_token", "This reset link is invalid or has expired.")
    user.password_hash = hash_password(new_password)
    user.failed_logins, user.locked_until = 0, None
    revoke_user_sessions(db, user.id)
    db.commit()
