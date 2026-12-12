"""Offline queue replay. Each operation is idempotent by (user, op_id): a retry returns the stored result."""
import uuid
from typing import Any, Dict, List

from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..errors import ApiError
from ..models import (AidRequest, Contact, EmergencyCall, FamilyMember, MedicalRecord, Profile, SyncOperation, User)
from ..schemas import (AidRequestIn, ContactIn, EmergencyCallIn, FamilyIn, OnlineSosIn, SyncOp)
from ..utils import aware
from . import owned, sos as sos_svc


def _uuid(v) -> uuid.UUID:
    try:
        return uuid.UUID(str(v))
    except (ValueError, TypeError):
        raise ApiError(422, "validation_error", "entity_id must be a UUID.")


def _apply(db: Session, user: User, op: SyncOp) -> Dict[str, Any]:
    """Returns {status, entity_id, version, data}. Raises ApiError / owned.Conflict."""
    e, a = op.entity, op.action
    data = dict(op.data)

    if e == "profile":
        if a == "delete" or a == "create":
            raise ApiError(422, "unsupported", "Profile supports update/upsert only.")
        p = owned.update_profile(db, user, data, op.base_version, op.force)
        return {"status": "applied", "entity_id": "profile", "version": p.version, "data": owned.profile_out(p, user)}

    if e == "family_member":
        if a in ("create", "upsert"):
            if a == "upsert" and op.entity_id:
                existing = db.get(FamilyMember, _uuid(op.entity_id))
                if existing is not None and existing.user_id == user.id:
                    m = owned.update_family(db, user, existing.id, data, op.base_version, op.force)
                    return {"status": "applied", "entity_id": str(m.id), "version": m.version, "data": owned.family_out(m)}
            if op.entity_id:
                data.setdefault("id", op.entity_id)
            st, m = owned.create_family(db, user, owned.parse(FamilyIn, data))
            return {"status": st, "entity_id": str(m.id), "version": m.version, "data": owned.family_out(m)}
        eid = _uuid(op.entity_id)
        if a == "update":
            m = owned.update_family(db, user, eid, data, op.base_version, op.force)
            return {"status": "applied", "entity_id": str(eid), "version": m.version, "data": owned.family_out(m)}
        done = owned.delete_family(db, user, eid, op.base_version, op.force)
        return {"status": "applied" if done else "duplicate", "entity_id": str(eid), "version": None, "data": None}

    if e == "contact":
        if a in ("create", "upsert"):
            if a == "upsert" and op.entity_id:
                existing = db.get(Contact, _uuid(op.entity_id))
                if existing is not None and existing.user_id == user.id:
                    c = owned.update_contact(db, user, existing.id, data, op.base_version, op.force)
                    return {"status": "applied", "entity_id": str(c.id), "version": c.version, "data": owned.contact_out(c)}
            if op.entity_id:
                data.setdefault("id", op.entity_id)
            st, c = owned.create_contact(db, user, owned.parse(ContactIn, data))
            return {"status": st, "entity_id": str(c.id), "version": c.version, "data": owned.contact_out(c)}
        eid = _uuid(op.entity_id)
        if a == "update":
            c = owned.update_contact(db, user, eid, data, op.base_version, op.force)
            return {"status": "applied", "entity_id": str(eid), "version": c.version, "data": owned.contact_out(c)}
        done = owned.delete_contact(db, user, eid, op.base_version, op.force)
        return {"status": "applied" if done else "duplicate", "entity_id": str(eid), "version": None, "data": None}

    if e == "medical":
        subject = op.entity_id or "self"
        if a == "delete":
            done = owned.delete_medical(db, user, subject)
            return {"status": "applied" if done else "duplicate", "entity_id": subject, "version": None, "data": None}
        if a == "create" and owned.get_medical(db, user, subject)["exists"] and op.base_version is None and not op.force:
            raise owned.Conflict(owned.get_medical(db, user, subject))
        out = owned.put_medical(db, user, subject, data, op.base_version, op.force)
        return {"status": "applied", "entity_id": subject, "version": out["version"], "data": out}

    if e == "aid_request":
        if a != "create" and a != "upsert":
            raise ApiError(422, "unsupported", "Aid requests can only be created offline.")
        if op.entity_id:
            data.setdefault("id", op.entity_id)
        st, r = owned.create_aid_request(db, user, owned.parse(AidRequestIn, data))
        return {"status": st, "entity_id": str(r.id), "version": r.version, "data": owned.aid_out(r)}

    if e == "emergency_call":
        if a not in ("create", "upsert"):
            raise ApiError(422, "unsupported", "Emergency calls can only be created.")
        if op.entity_id:
            data.setdefault("id", op.entity_id)
        st, c = owned.create_call(db, user, owned.parse(EmergencyCallIn, data))
        return {"status": st, "entity_id": str(c.id), "version": c.version, "data": owned.call_out(c)}

    if e == "sos":
        if a not in ("create", "upsert"):
            raise ApiError(422, "unsupported", "SOS can only be created.")
        if op.entity_id:
            data.setdefault("id", op.entity_id)
        st, s = sos_svc.create_online(db, user, owned.parse(OnlineSosIn, data))
        return {"status": st, "entity_id": str(s.id), "version": 1, "data": sos_svc.sos_out(s)}

    raise ApiError(422, "unsupported", "Unsupported entity.")


def _jsonable(obj):
    import json
    return json.loads(json.dumps(obj, default=str))


def process_batch(db: Session, user: User, device_id, ops: List[SyncOp]) -> List[Dict[str, Any]]:
    results = []
    for op in ops:
        prior = db.query(SyncOperation).filter(SyncOperation.user_id == user.id, SyncOperation.op_id == op.op_id).one_or_none()
        if prior is not None:
            r = dict(prior.result or {})
            r.update({"op_id": op.op_id, "replayed": True})
            results.append(r)
            continue
        try:
            with db.begin_nested():
                res = _apply(db, user, op)
                res = _jsonable({"op_id": op.op_id, "replayed": False, **res, "error": None})
                db.add(SyncOperation(user_id=user.id, op_id=op.op_id, entity=op.entity, action=op.action,
                                     status=res["status"], result=res, device_id=device_id))
                db.flush()
        except owned.Conflict as c:
            res = _jsonable({"op_id": op.op_id, "replayed": False, "status": "conflict", "entity_id": op.entity_id,
                             "version": None, "data": c.current,
                             "error": {"code": "version_conflict", "message": "Server data changed. Merge and resend with force or a new base_version."}})
            # Conflicts are recorded too: a retry of the same op_id must return the same answer.
            db.add(SyncOperation(user_id=user.id, op_id=op.op_id, entity=op.entity, action=op.action, status="conflict", result=res, device_id=device_id))
        except ApiError as e:
            res = _jsonable({"op_id": op.op_id, "replayed": False, "status": "rejected", "entity_id": op.entity_id,
                             "version": None, "data": None, "error": {"code": e.code, "message": e.message}})
            # Rejections are NOT stored (not final): the client may fix the payload and resend with the same op_id.
        except IntegrityError:  # savepoint already rolled back; earlier operations in the batch are kept
            res = _jsonable({"op_id": op.op_id, "replayed": False, "status": "rejected", "entity_id": op.entity_id,
                             "version": None, "data": None, "error": {"code": "integrity_error", "message": "Conflicting data. Retry."}})
        results.append(res)
    db.commit()
    return results


def pull_changes(db: Session, user: User, since, include_medical: bool) -> Dict[str, Any]:
    """Everything owned by the user changed after `since` (tombstones included). Cursor = server time of this call."""
    from ..utils import utcnow
    now = utcnow()

    def newer(model):
        q = db.query(model).filter(model.user_id == user.id)
        col = model.updated_at if hasattr(model, "updated_at") else model.created_at  # emergency calls are immutable
        return q.filter(col > since) if since else q

    prof = db.get(Profile, user.id)
    out: Dict[str, Any] = {
        "profile": owned.profile_out(prof, user) if prof and (not since or aware(prof.updated_at) > since) else None,
        "family_members": [owned.family_out(m) for m in newer(FamilyMember).all()],
        "contacts": [owned.contact_out(c) for c in newer(Contact).all()],
        "aid_requests": [owned.aid_out(a) for a in newer(AidRequest).all()],
        "emergency_calls": [owned.call_out(c) for c in newer(EmergencyCall).all()],
    }
    if include_medical:
        out["medical"] = [owned.get_medical(db, user, r.subject_key) for r in newer(MedicalRecord).all()
                          if r.subject_key == "self" or db.query(FamilyMember.id).filter(FamilyMember.id == uuid.UUID(r.subject_key), FamilyMember.deleted_at.is_(None)).first()]
    return {"cursor": now.isoformat(), "changes": out}
