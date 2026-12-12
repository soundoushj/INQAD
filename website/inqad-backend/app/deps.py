"""Authentication dependencies: Bearer JWT (mobile) or HttpOnly cookie (website); role checks; CSRF origin check."""
import uuid
from typing import Callable, Optional

import jwt
from fastapi import Depends, Request
from sqlalchemy.orm import Session

from .config import get_settings
from .database import get_db
from .errors import ApiError
from .models import AuthSession, User
from .security import decode_jwt
from .utils import aware, utcnow

ACCESS_COOKIE = "inqad_access"
REFRESH_COOKIE = "inqad_refresh"
SAFE_METHODS = {"GET", "HEAD", "OPTIONS"}


def _token_from(request: Request) -> tuple:
    auth = request.headers.get("authorization", "")
    if auth.lower().startswith("bearer "):
        return auth[7:].strip(), False
    cookie = request.cookies.get(ACCESS_COOKIE)
    return (cookie, True) if cookie else (None, False)


def _check_origin(request: Request) -> None:
    """Cookie-authenticated state changes must come from an allowed website origin (CSRF defence)."""
    origin = request.headers.get("origin") or ""
    if not origin:
        ref = request.headers.get("referer", "")
        origin = "/".join(ref.split("/")[:3]) if ref else ""
    if origin.rstrip("/") not in get_settings().cors_list:
        raise ApiError(403, "csrf_blocked", "Request origin is not allowed.")


def current_session(request: Request, db: Session = Depends(get_db)) -> AuthSession:
    token, from_cookie = _token_from(request)
    if not token:
        raise ApiError(401, "not_authenticated", "Authentication required.")
    try:
        data = decode_jwt(token, "access")
        sid = uuid.UUID(data["sid"])
    except (jwt.PyJWTError, KeyError, ValueError):
        raise ApiError(401, "invalid_token", "Your session has expired. Please sign in again.")
    if from_cookie and request.method not in SAFE_METHODS:
        _check_origin(request)
    sess = db.get(AuthSession, sid)
    if not sess or sess.revoked_at or aware(sess.expires_at) <= utcnow() or str(sess.user_id) != data["sub"]:
        raise ApiError(401, "session_revoked", "Your session has expired. Please sign in again.")
    return sess


def current_user(sess: AuthSession = Depends(current_session), db: Session = Depends(get_db)) -> User:
    user = db.get(User, sess.user_id)
    if not user or not user.is_active:
        raise ApiError(401, "account_disabled", "This account is not active.")
    if user.role == "organization":
        from .models import Organization
        org = db.query(Organization).filter(Organization.owner_id == user.id).one_or_none()
        if not org or org.status != "active":
            if org and org.status in ("suspended", "rejected"):
                raise ApiError(403, f"account_{org.status}", f"Your association account is {org.status}.")
            raise ApiError(403, "account_pending", "Your association account is not approved yet.")
    return user


def require_roles(*roles: str) -> Callable:
    def dep(user: User = Depends(current_user)) -> User:
        if user.role not in roles:
            raise ApiError(403, "forbidden", "You do not have access to this resource.")
        return user
    return dep


require_individual = require_roles("individual")
require_org = require_roles("organization")
require_admin = require_roles("admin")


def get_org(user: User = Depends(require_org), db: Session = Depends(get_db)):
    from .models import Organization
    return db.query(Organization).filter(Organization.owner_id == user.id).one()


class _Limiter:
    """Small in-process sliding-window limiter (per instance). Put a gateway limiter in front for multi-instance."""
    def __init__(self) -> None:
        self.hits: dict = {}

    def check(self, key: str, limit: int, window: int) -> None:
        import time
        now = time.monotonic()
        q = [t for t in self.hits.get(key, []) if now - t < window]
        if len(q) >= limit:
            raise ApiError(429, "rate_limited", "Too many attempts. Please wait and try again.")
        q.append(now)
        self.hits[key] = q
        if len(self.hits) > 50000:
            self.hits.clear()

    def reset(self) -> None:
        self.hits.clear()


limiter = _Limiter()


def client_ip(request: Request) -> str:
    fwd = request.headers.get("x-forwarded-for")
    return fwd.split(",")[0].strip() if fwd else (request.client.host if request.client else "unknown")
