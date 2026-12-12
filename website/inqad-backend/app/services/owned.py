"""CRUD for user-owned data. Shared by REST routers and the offline sync engine so both obey the same rules:
ownership, validation, optimistic versioning (base_version / force), soft-delete tombstones, duplicate prevention."""
import json
import uuid
from typing import Any, Dict, List, Optional, Tuple

from pydantic import ValidationError
from sqlalchemy import func
from sqlalchemy.orm import Session

from ..errors import ApiError
from ..models import AidRequest, Contact, EmergencyCall, FamilyMember, MedicalRecord, Profile, User
from ..schemas import AidRequestIn, ContactIn, ContactPatch, EmergencyCallIn, FamilyIn, FamilyPatch, MedicalIn, ProfileIn
from ..security import decrypt_medical, encrypt_medical
from ..utils import aware, make_ref, utcnow
from .auth import resolve_apc

MAX_FAMILY, MAX_CONTACTS = 50, 20


class Conflict(Exception):
    """Stale base_version. `current` is the server state the client should merge against."""
    def __init__(self, current: Dict[str, Any]):
        self.current = current


def parse(model, data: Dict[str, Any]):
    try:
        return model(**data)
    except ValidationError as exc:
        e = exc.errors()[0]
        field = ".".join(str(p) for p in e["loc"])
        raise ApiError(422, "validation_error", f"{field}: {e['msg']}" if field else e["msg"])


def _check(version: int, base: Optional[int], force: bool, current: Dict[str, Any]) -> None:
    if base is not None and base != version and not force:
        raise Conflict(current)


# ------------------------------------------------------------------ serializers
def profile_out(p: Profile, user: User) -> Dict[str, Any]:
    return {"ref": p.ref, "full_name": p.full_name, "phone": user.phone, "email": user.email, "birth_date": p.birth_date,
            "gender": p.gender, "address": p.address, "wilaya": p.wilaya, "commune": p.commune, "latitude": p.latitude,
            "longitude": p.longitude, "language": p.language, "family_count": p.family_count, "household": p.household,
            "verification_status": p.verification_status, "version": p.version, "updated_at": p.updated_at}


def family_out(m: FamilyMember) -> Dict[str, Any]:
    return {"id": m.id, "full_name": m.full_name, "relationship": m.relationship_, "birth_date": m.birth_date,
            "gender": m.gender, "phone": m.phone, "notes": m.notes, "version": m.version,
            "deleted": m.deleted_at is not None, "updated_at": m.updated_at}


def contact_out(c: Contact) -> Dict[str, Any]:
    return {"id": c.id, "name": c.name, "phone": c.phone, "relationship": c.relationship_, "is_primary": c.is_primary,
            "version": c.version, "deleted": c.deleted_at is not None, "updated_at": c.updated_at}


def aid_out(a: AidRequest) -> Dict[str, Any]:
    return {"id": a.id, "ref": a.ref, "category": a.category, "items": a.items, "description": a.description,
            "people": a.people, "area": a.area, "priority": a.priority, "status": a.status, "latitude": a.latitude,
            "longitude": a.longitude, "version": a.version, "created_at": a.created_at, "updated_at": a.updated_at}


def call_out(c: EmergencyCall) -> Dict[str, Any]:
    return {"id": c.id, "ref": c.ref, "service": c.service, "location": c.location, "called_at": c.called_at, "version": c.version}


# ------------------------------------------------------------------ profile
def get_profile(db: Session, user: User) -> Profile:
    p = db.get(Profile, user.id)
    if p is None:
        p = Profile(user_id=user.id, ref=make_ref("BEN"))
        db.add(p)
        db.flush()
    return p


def update_profile(db: Session, user: User, data: Dict[str, Any], base_version: Optional[int] = None, force: bool = False) -> Profile:
    p = get_profile(db, user)
    _check(p.version, base_version, force, profile_out(p, user))
    changes = parse(ProfileIn, {**data, "base_version": None}).model_dump(exclude_unset=True)
    changes.pop("base_version", None)
    for k, v in changes.items():
        setattr(p, k, v)
    if "wilaya" in changes or "commune" in changes:
        p.apc_id = resolve_apc(db, p.wilaya, p.commune)
    p.version += 1
    db.flush()
    return p


# ------------------------------------------------------------------ generic soft-delete helpers
def _owned(db: Session, model, user: User, entity_id: uuid.UUID):
    obj = db.get(model, entity_id)
    if obj is None or obj.user_id != user.id:
        return None  # same answer for "missing" and "someone else's": no existence leak
    return obj


def _not_found():
    return ApiError(404, "not_found", "Record not found.")


# ------------------------------------------------------------------ family
def list_family(db: Session, user: User, include_deleted: bool = False) -> List[FamilyMember]:
    q = db.query(FamilyMember).filter(FamilyMember.user_id == user.id)
    if not include_deleted:
        q = q.filter(FamilyMember.deleted_at.is_(None))
    return q.order_by(FamilyMember.created_at).all()


def create_family(db: Session, user: User, payload: FamilyIn) -> Tuple[str, FamilyMember]:
    if payload.id:
        existing = db.get(FamilyMember, payload.id)
        if existing:
            if existing.user_id != user.id:
                raise ApiError(409, "id_taken", "This id is already in use.")
            return "duplicate", existing
    live = db.query(FamilyMember).filter(FamilyMember.user_id == user.id, FamilyMember.deleted_at.is_(None))
    same_birth = FamilyMember.birth_date.is_(None) if payload.birth_date is None else FamilyMember.birth_date == payload.birth_date
    dup = live.filter(func.lower(FamilyMember.full_name) == payload.full_name.lower(),
                      func.lower(FamilyMember.relationship_) == payload.relationship.lower(), same_birth).first()
    if dup:
        return "duplicate", dup
    if live.count() >= MAX_FAMILY:
        raise ApiError(422, "limit_reached", f"At most {MAX_FAMILY} family members are allowed.")
    m = FamilyMember(id=payload.id or uuid.uuid4(), user_id=user.id, full_name=payload.full_name,
                     relationship_=payload.relationship, birth_date=payload.birth_date, gender=payload.gender,
                     phone=payload.phone, notes=payload.notes)
    db.add(m)
    db.flush()
    return "applied", m


def update_family(db: Session, user: User, member_id: uuid.UUID, data: Dict[str, Any], base_version: Optional[int] = None, force: bool = False) -> FamilyMember:
    m = _owned(db, FamilyMember, user, member_id)
    if m is None:
        raise _not_found()
    _check(m.version, base_version, force, family_out(m))
    if m.deleted_at is not None:
        raise Conflict(family_out(m))
    changes = parse(FamilyPatch, {**data, "base_version": None}).model_dump(exclude_unset=True)
    changes.pop("base_version", None)
    if "relationship" in changes:
        m.relationship_ = changes.pop("relationship") or m.relationship_
    for k, v in changes.items():
        if k == "full_name" and not v:
            continue
        setattr(m, k, v)
    m.version += 1
    db.flush()
    return m


def delete_family(db: Session, user: User, member_id: uuid.UUID, base_version: Optional[int] = None, force: bool = False) -> bool:
    m = _owned(db, FamilyMember, user, member_id)
    if m is None or m.deleted_at is not None:
        return False  # idempotent
    _check(m.version, base_version, force, family_out(m))
    m.deleted_at = utcnow()
    m.version += 1
    db.query(MedicalRecord).filter(MedicalRecord.user_id == user.id, MedicalRecord.subject_key == str(m.id)).delete()
    db.flush()
    return True


# ------------------------------------------------------------------ contacts
def list_contacts(db: Session, user: User, include_deleted: bool = False) -> List[Contact]:
    q = db.query(Contact).filter(Contact.user_id == user.id)
    if not include_deleted:
        q = q.filter(Contact.deleted_at.is_(None))
    return q.order_by(Contact.created_at).all()


def _clear_other_primaries(db: Session, user: User, keep: uuid.UUID) -> None:
    for c in db.query(Contact).filter(Contact.user_id == user.id, Contact.is_primary.is_(True), Contact.deleted_at.is_(None), Contact.id != keep):
        c.is_primary = False
        c.version += 1


def create_contact(db: Session, user: User, payload: ContactIn) -> Tuple[str, Contact]:
    if payload.id:
        existing = db.get(Contact, payload.id)
        if existing:
            if existing.user_id != user.id:
                raise ApiError(409, "id_taken", "This id is already in use.")
            return "duplicate", existing
    live = db.query(Contact).filter(Contact.user_id == user.id, Contact.deleted_at.is_(None))
    dup = live.filter(Contact.phone == payload.phone).first()
    if dup:
        return "duplicate", dup
    if live.count() >= MAX_CONTACTS:
        raise ApiError(422, "limit_reached", f"At most {MAX_CONTACTS} contacts are allowed.")
    c = Contact(id=payload.id or uuid.uuid4(), user_id=user.id, name=payload.name, phone=payload.phone,
                relationship_=payload.relationship, is_primary=payload.is_primary)
    db.add(c)
    db.flush()
    if c.is_primary:
        _clear_other_primaries(db, user, c.id)
    return "applied", c


def update_contact(db: Session, user: User, contact_id: uuid.UUID, data: Dict[str, Any], base_version: Optional[int] = None, force: bool = False) -> Contact:
    c = _owned(db, Contact, user, contact_id)
    if c is None:
        raise _not_found()
    _check(c.version, base_version, force, contact_out(c))
    if c.deleted_at is not None:
        raise Conflict(contact_out(c))
    changes = parse(ContactPatch, {**data, "base_version": None}).model_dump(exclude_unset=True)
    changes.pop("base_version", None)
    if changes.get("phone"):
        clash = db.query(Contact).filter(Contact.user_id == user.id, Contact.deleted_at.is_(None), Contact.phone == changes["phone"], Contact.id != c.id).first()
        if clash:
            raise ApiError(409, "duplicate_contact", "A contact with this phone number already exists.")
    if "relationship" in changes:
        c.relationship_ = changes.pop("relationship")
    for k, v in changes.items():
        if v is None and k in ("name", "phone", "is_primary"):
            continue
        setattr(c, k, v)
    c.version += 1
    db.flush()
    if c.is_primary:
        _clear_other_primaries(db, user, c.id)
    return c


def delete_contact(db: Session, user: User, contact_id: uuid.UUID, base_version: Optional[int] = None, force: bool = False) -> bool:
    c = _owned(db, Contact, user, contact_id)
    if c is None or c.deleted_at is not None:
        return False
    _check(c.version, base_version, force, contact_out(c))
    c.deleted_at = utcnow()
    c.version += 1
    db.flush()
    return True


# ------------------------------------------------------------------ medical (encrypted, owner only)
def _subject(db: Session, user: User, subject: str) -> str:
    if subject == "self":
        return "self"
    try:
        mid = uuid.UUID(subject)
    except ValueError:
        raise _not_found()
    m = _owned(db, FamilyMember, user, mid)
    if m is None or m.deleted_at is not None:
        raise _not_found()
    return str(mid)


def _medical_out(subject: str, rec: Optional[MedicalRecord], user: User) -> Dict[str, Any]:
    if rec is None:
        return {"subject": subject, "exists": False, "version": 0, "allergies": [], "conditions": [], "medications": [],
                "disabilities": [], "updated_at": None}
    data = json.loads(decrypt_medical(rec.data_encrypted, f"{user.id}:{subject}"))
    return {"subject": subject, "exists": True, "version": rec.version, "updated_at": rec.updated_at, **data}


def get_medical(db: Session, user: User, subject: str) -> Dict[str, Any]:
    subject = _subject(db, user, subject)
    rec = db.query(MedicalRecord).filter(MedicalRecord.user_id == user.id, MedicalRecord.subject_key == subject).one_or_none()
    return _medical_out(subject, rec, user)


def put_medical(db: Session, user: User, subject: str, data: Dict[str, Any], base_version: Optional[int] = None, force: bool = False) -> Dict[str, Any]:
    subject = _subject(db, user, subject)
    payload = parse(MedicalIn, {**data, "base_version": None})
    body = payload.model_dump(exclude={"base_version"})
    rec = db.query(MedicalRecord).filter(MedicalRecord.user_id == user.id, MedicalRecord.subject_key == subject).one_or_none()
    if base_version is not None and base_version != (rec.version if rec else 0) and not force:
        raise Conflict(_medical_out(subject, rec, user))
    blob = encrypt_medical(json.dumps(body, ensure_ascii=False, default=str), f"{user.id}:{subject}")
    if rec is None:
        rec = MedicalRecord(user_id=user.id, subject_key=subject, data_encrypted=blob)
        db.add(rec)
    else:
        rec.data_encrypted = blob
        rec.version += 1
    db.flush()
    return _medical_out(subject, rec, user)


def delete_medical(db: Session, user: User, subject: str) -> bool:
    subject = _subject(db, user, subject)
    n = db.query(MedicalRecord).filter(MedicalRecord.user_id == user.id, MedicalRecord.subject_key == subject).delete()
    db.flush()
    return n > 0


# ------------------------------------------------------------------ aid requests
def create_aid_request(db: Session, user: User, payload: AidRequestIn) -> Tuple[str, AidRequest]:
    if payload.id:
        existing = db.get(AidRequest, payload.id)
        if existing:
            if existing.user_id != user.id:
                raise ApiError(409, "id_taken", "This id is already in use.")
            return "duplicate", existing
    p = get_profile(db, user)
    a = AidRequest(id=payload.id or uuid.uuid4(), ref=make_ref("REQ"), user_id=user.id, apc_id=p.apc_id,
                   category=payload.category, items=payload.items, description=payload.description,
                   people=payload.people, area=payload.area or p.commune, phone=user.phone,
                   latitude=payload.latitude if payload.latitude is not None else p.latitude,
                   longitude=payload.longitude if payload.longitude is not None else p.longitude,
                   priority=payload.priority)
    db.add(a)
    db.flush()
    return "applied", a


def list_aid_requests(db: Session, user: User) -> List[AidRequest]:
    return db.query(AidRequest).filter(AidRequest.user_id == user.id).order_by(AidRequest.created_at.desc()).all()


def get_aid_request(db: Session, user: User, req_id: uuid.UUID) -> AidRequest:
    a = _owned(db, AidRequest, user, req_id)
    if a is None:
        raise _not_found()
    return a


# ------------------------------------------------------------------ emergency calls (log)
def create_call(db: Session, user: User, payload: EmergencyCallIn) -> Tuple[str, EmergencyCall]:
    if payload.id:
        existing = db.get(EmergencyCall, payload.id)
        if existing:
            if existing.user_id != user.id:
                raise ApiError(409, "id_taken", "This id is already in use.")
            return "duplicate", existing
    p = get_profile(db, user)
    c = EmergencyCall(id=payload.id or uuid.uuid4(), ref=make_ref("CALL"), user_id=user.id, apc_id=p.apc_id,
                      service=payload.service, location=payload.location or p.commune, latitude=payload.latitude,
                      longitude=payload.longitude, called_at=aware(payload.called_at) or utcnow())
    db.add(c)
    db.flush()
    return "applied", c
