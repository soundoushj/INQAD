"""Endpoints for the mobile app (role: individual): profile, family, contacts, medical, requests, SOS, offline sync."""
import uuid
from datetime import datetime
from typing import List, Optional

from fastapi import APIRouter, Depends, Query, Response
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import require_individual
from ..errors import ApiError
from ..models import Device, User
from ..schemas import (AidRequestIn, AidRequestOut, ContactIn, ContactOut, ContactPatch, DeviceIn, EmergencyCallIn,
                       EmergencyCallOut, FamilyIn, FamilyOut, FamilyPatch, MedicalIn, MedicalOut, OnlineSosIn, ProfileIn,
                       ProfileOut, SosOut, SyncPushIn)
from ..services import mesh, owned, sos as sos_svc, sync as sync_svc
from ..utils import aware, utcnow

router = APIRouter(dependencies=[], tags=["Mobile app"])
U = Depends(require_individual)


def _created(response: Response, status: str) -> None:
    response.status_code = 201 if status == "applied" else 200


# ------------------------------------------------------------------ profile
@router.get("/profile", response_model=ProfileOut, tags=["Profile"])
def get_profile(user: User = U, db: Session = Depends(get_db)):
    p = owned.get_profile(db, user)
    db.commit()
    return owned.profile_out(p, user)


@router.patch("/profile", response_model=ProfileOut, tags=["Profile"], summary="Update profile (partial). family_count is stored independently of family members.")
@router.put("/profile", response_model=ProfileOut, tags=["Profile"], include_in_schema=False)
def update_profile(body: ProfileIn, user: User = U, db: Session = Depends(get_db)):
    data = body.model_dump(exclude_unset=True)
    base = data.pop("base_version", None)
    p = owned.update_profile(db, user, data, base)
    db.commit()
    return owned.profile_out(p, user)


# ------------------------------------------------------------------ family
@router.get("/family", response_model=List[FamilyOut], tags=["Family"])
def list_family(user: User = U, db: Session = Depends(get_db)):
    return [owned.family_out(m) for m in owned.list_family(db, user)]


@router.post("/family", response_model=FamilyOut, status_code=201, tags=["Family"], summary="Add a member. 200 (not 201) when it already exists (duplicate prevention).")
def add_family(body: FamilyIn, response: Response, user: User = U, db: Session = Depends(get_db)):
    st, m = owned.create_family(db, user, body)
    db.commit()
    _created(response, st)
    return owned.family_out(m)


@router.patch("/family/{member_id}", response_model=FamilyOut, tags=["Family"])
@router.put("/family/{member_id}", response_model=FamilyOut, tags=["Family"], include_in_schema=False)
def update_family(member_id: uuid.UUID, body: FamilyPatch, user: User = U, db: Session = Depends(get_db)):
    data = body.model_dump(exclude_unset=True)
    base = data.pop("base_version", None)
    m = owned.update_family(db, user, member_id, data, base)
    db.commit()
    return owned.family_out(m)


@router.delete("/family/{member_id}", status_code=204, tags=["Family"], summary="Delete a member (also deletes that member's medical record)")
def delete_family(member_id: uuid.UUID, base_version: Optional[int] = Query(default=None, ge=1), user: User = U, db: Session = Depends(get_db)):
    owned.delete_family(db, user, member_id, base_version)
    db.commit()
    return Response(status_code=204)


# ------------------------------------------------------------------ contacts
@router.get("/contacts", response_model=List[ContactOut], tags=["Contacts"])
def list_contacts(user: User = U, db: Session = Depends(get_db)):
    return [owned.contact_out(c) for c in owned.list_contacts(db, user)]


@router.post("/contacts", response_model=ContactOut, status_code=201, tags=["Contacts"])
def add_contact(body: ContactIn, response: Response, user: User = U, db: Session = Depends(get_db)):
    st, c = owned.create_contact(db, user, body)
    db.commit()
    _created(response, st)
    return owned.contact_out(c)


@router.patch("/contacts/{contact_id}", response_model=ContactOut, tags=["Contacts"])
@router.put("/contacts/{contact_id}", response_model=ContactOut, tags=["Contacts"], include_in_schema=False)
def update_contact(contact_id: uuid.UUID, body: ContactPatch, user: User = U, db: Session = Depends(get_db)):
    data = body.model_dump(exclude_unset=True)
    base = data.pop("base_version", None)
    c = owned.update_contact(db, user, contact_id, data, base)
    db.commit()
    return owned.contact_out(c)


@router.delete("/contacts/{contact_id}", status_code=204, tags=["Contacts"])
def delete_contact(contact_id: uuid.UUID, base_version: Optional[int] = Query(default=None, ge=1), user: User = U, db: Session = Depends(get_db)):
    owned.delete_contact(db, user, contact_id, base_version)
    db.commit()
    return Response(status_code=204)


# ------------------------------------------------------------------ medical (owner only, encrypted at rest)
@router.get("/medical/me", response_model=MedicalOut, tags=["Medical"])
def get_my_medical(user: User = U, db: Session = Depends(get_db)):
    return owned.get_medical(db, user, "self")


@router.put("/medical/me", response_model=MedicalOut, tags=["Medical"])
def put_my_medical(body: MedicalIn, user: User = U, db: Session = Depends(get_db)):
    data = body.model_dump(exclude_unset=True)
    base = data.pop("base_version", None)
    out = owned.put_medical(db, user, "self", data, base)
    db.commit()
    return out


@router.delete("/medical/me", status_code=204, tags=["Medical"])
def delete_my_medical(user: User = U, db: Session = Depends(get_db)):
    owned.delete_medical(db, user, "self")
    db.commit()
    return Response(status_code=204)


@router.get("/medical/family/{member_id}", response_model=MedicalOut, tags=["Medical"])
def get_family_medical(member_id: uuid.UUID, user: User = U, db: Session = Depends(get_db)):
    return owned.get_medical(db, user, str(member_id))


@router.put("/medical/family/{member_id}", response_model=MedicalOut, tags=["Medical"])
def put_family_medical(member_id: uuid.UUID, body: MedicalIn, user: User = U, db: Session = Depends(get_db)):
    data = body.model_dump(exclude_unset=True)
    base = data.pop("base_version", None)
    out = owned.put_medical(db, user, str(member_id), data, base)
    db.commit()
    return out


@router.delete("/medical/family/{member_id}", status_code=204, tags=["Medical"])
def delete_family_medical(member_id: uuid.UUID, user: User = U, db: Session = Depends(get_db)):
    owned.delete_medical(db, user, str(member_id))
    db.commit()
    return Response(status_code=204)


# ------------------------------------------------------------------ aid requests, calls, online SOS
@router.post("/aid-requests", response_model=AidRequestOut, status_code=201, tags=["Requests & SOS"])
def create_aid_request(body: AidRequestIn, response: Response, user: User = U, db: Session = Depends(get_db)):
    st, a = owned.create_aid_request(db, user, body)
    db.commit()
    _created(response, st)
    return owned.aid_out(a)


@router.get("/aid-requests", response_model=List[AidRequestOut], tags=["Requests & SOS"])
def list_aid_requests(user: User = U, db: Session = Depends(get_db)):
    return [owned.aid_out(a) for a in owned.list_aid_requests(db, user)]


@router.get("/aid-requests/{req_id}", response_model=AidRequestOut, tags=["Requests & SOS"])
def get_aid_request(req_id: uuid.UUID, user: User = U, db: Session = Depends(get_db)):
    return owned.aid_out(owned.get_aid_request(db, user, req_id))


@router.post("/emergency-calls", response_model=EmergencyCallOut, status_code=201, tags=["Requests & SOS"], summary="Log an emergency call made from the app")
def log_call(body: EmergencyCallIn, response: Response, user: User = U, db: Session = Depends(get_db)):
    st, c = owned.create_call(db, user, body)
    db.commit()
    _created(response, st)
    return owned.call_out(c)


@router.post("/sos", response_model=SosOut, status_code=201, tags=["Requests & SOS"], summary="Send an SOS while online (plaintext). Offline/mesh SOS use POST /sos/mesh.")
def create_sos(body: OnlineSosIn, response: Response, user: User = U, db: Session = Depends(get_db)):
    st, s = sos_svc.create_online(db, user, body)
    db.commit()
    _created(response, st)
    return sos_svc.sos_out(s)


@router.get("/sos", response_model=List[SosOut], tags=["Requests & SOS"], summary="My SOS history")
def my_sos(user: User = U, db: Session = Depends(get_db)):
    return [sos_svc.sos_out(s) for s in sos_svc.my_sos(db, user)]


# ------------------------------------------------------------------ devices
@router.post("/devices", status_code=201, tags=["Offline sync"], summary="Link this phone's mesh signing key to the account (proof of possession required)")
def register_device(body: DeviceIn, user: User = U, db: Session = Depends(get_db)):
    if not mesh.verify_device_possession(body.public_key, body.signature, str(user.id)):
        raise ApiError(422, "bad_signature", "Signature does not prove possession of the device key.")
    dev = db.query(Device).filter(Device.public_key == body.public_key).one_or_none()
    if dev and dev.user_id != user.id:
        raise ApiError(409, "device_taken", "This device is linked to another account.")
    if dev is None:
        dev = Device(user_id=user.id, public_key=body.public_key)
        db.add(dev)
    dev.name, dev.platform, dev.last_seen_at = body.name, body.platform, utcnow()
    db.commit()
    return {"id": str(dev.id), "public_key": dev.public_key}


# ------------------------------------------------------------------ offline sync
@router.post("/sync/push", tags=["Offline sync"],
             summary="Replay the offline queue. Idempotent per op_id; returns one result per operation, in order.")
def sync_push(body: SyncPushIn, user: User = U, db: Session = Depends(get_db)):
    results = sync_svc.process_batch(db, user, body.device_id, body.operations)
    summary = {k: sum(1 for r in results if r["status"] == k) for k in ("applied", "duplicate", "conflict", "rejected")}
    return {"results": results, "summary": summary, "server_time": utcnow().isoformat()}


@router.get("/sync/pull", tags=["Offline sync"], summary="Fetch everything changed since the cursor (tombstones included)")
def sync_pull(cursor: Optional[datetime] = Query(default=None), include_medical: bool = False, user: User = U, db: Session = Depends(get_db)):
    return sync_svc.pull_changes(db, user, aware(cursor), include_medical)
