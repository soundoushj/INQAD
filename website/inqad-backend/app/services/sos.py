"""SOS / aid messages: mesh uploads (sealed, signed by the phone) and online (plaintext) creation."""
import uuid
from datetime import timedelta
from typing import Any, Dict, List, Optional

from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..errors import ApiError
from ..models import Device, Profile, SosAlert, User
from ..schemas import OnlineSosIn, SosDetailsIn
from ..utils import aware, make_ref, utcnow
from . import mesh
from .owned import get_profile


def _scope_ok(admin: User, sos: SosAlert) -> bool:
    return admin.apc_id is None or sos.apc_id == admin.apc_id


def sos_out(s: SosAlert) -> Dict[str, Any]:
    return {"id": s.id, "ref": s.ref, "channel": s.channel, "type": s.type, "severity": s.severity, "status": s.status,
            "needs": s.needs or [], "latitude": s.latitude, "longitude": s.longitude, "received_at": s.received_at}


def ingest_mesh(db: Session, uploader: User, messages: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    results = []
    for m in messages:
        mid = str(m.get("id", ""))
        try:
            mesh.validate_mesh_message(m)
        except mesh.MeshRejected as exc:
            results.append({"id": mid, "status": "rejected", "reason": exc.reason, "ack": None})
            continue
        sid = uuid.UUID(mid)
        status = "accepted"
        try:
            with db.begin_nested():
                existing = db.get(SosAlert, sid)
                if existing is not None:
                    dev0 = db.query(Device).filter(Device.public_key == m["senderId"]).first()
                    same_owner = existing.channel == "online" and dev0 is not None and dev0.user_id == existing.user_id
                    if existing.sender_key != m["senderId"] and not same_owner:
                        raise mesh.MeshRejected("id conflict")
                    status = "duplicate"
                    sos = existing
                else:
                    dev = db.query(Device).filter(Device.public_key == m["senderId"]).first()
                    apc_id = None
                    if dev:
                        prof = db.get(Profile, dev.user_id)
                        apc_id = prof.apc_id if prof else None
                    if apc_id is None and uploader.role == "admin":
                        apc_id = uploader.apc_id
                    sos = SosAlert(id=sid, ref=make_ref("SOS"), channel="mesh", sender_key=m["senderId"],
                                   user_id=dev.user_id if dev else None, uploaded_by=uploader.id, apc_id=apc_id,
                                   type=m["type"], severity=m["severity"], sealed=m["sealed"], signature=m["signature"],
                                   hop_count=m["hopCount"], device_created_at=mesh.millis_to_dt(m["createdAt"]),
                                   expires_at=mesh.millis_to_dt(m["expiresAt"]))
                    db.add(sos)
                    db.flush()
                receipt = m.get("receipt")
                if receipt and not sos.delivery_receipt and mesh.verify_receipt(mid, receipt):
                    sos.delivery_receipt = receipt
                    db.flush()
        except mesh.MeshRejected as exc:
            results.append({"id": mid, "status": "rejected", "reason": exc.reason, "ack": None})
            continue
        except IntegrityError:
            status = "duplicate"  # concurrent upload of the same message by another relay
        results.append({"id": mid, "status": status, "reason": None, "ack": mesh.server_ack(mid)})
    db.commit()
    return results


def create_online(db: Session, user: User, p: OnlineSosIn):
    if p.id:
        existing = db.get(SosAlert, p.id)
        if existing:
            if existing.user_id != user.id:
                raise ApiError(409, "id_taken", "This id is already in use.")
            return "duplicate", existing
    prof = get_profile(db, user)
    created = aware(p.created_at) or utcnow()
    if created > utcnow() + timedelta(minutes=10):
        raise ApiError(422, "validation_error", "created_at cannot be in the future.")
    s = SosAlert(id=p.id or uuid.uuid4(), ref=make_ref("SOS"), channel="online", user_id=user.id, uploaded_by=user.id,
                 apc_id=prof.apc_id, type=p.type, severity=p.severity, needs=list(p.needs), latitude=p.latitude,
                 longitude=p.longitude, message=p.message, place=prof.commune, hop_count=0, device_created_at=created,
                 expires_at=created + timedelta(hours=24))
    db.add(s)
    db.flush()
    return "applied", s


def attach_details(db: Session, admin: User, sos_id: uuid.UUID, p: SosDetailsIn) -> SosAlert:
    """The rescue phone decrypted `sealed` locally and uploads the readable details (admin accounts only)."""
    s = db.get(SosAlert, sos_id)
    if s is None or not _scope_ok(admin, s):
        raise ApiError(404, "not_found", "SOS not found.")
    if s.channel != "mesh":
        raise ApiError(409, "not_mesh", "Only mesh messages carry sealed details.")
    if (p.latitude is None) != (p.longitude is None):
        raise ApiError(422, "validation_error", "latitude and longitude must be provided together.")
    s.latitude, s.longitude, s.needs, s.details_at = p.latitude, p.longitude, list(p.needs), utcnow()
    if s.apc_id is None:
        s.apc_id = admin.apc_id
    if p.receipt and mesh.verify_receipt(str(s.id), p.receipt):
        s.delivery_receipt = p.receipt
    db.commit()
    return s


def my_sos(db: Session, user: User) -> List[SosAlert]:
    return db.query(SosAlert).filter(SosAlert.user_id == user.id).order_by(SosAlert.received_at.desc()).limit(100).all()
