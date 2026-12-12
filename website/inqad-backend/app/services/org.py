"""Organization (association) side: registration, dashboard, resources, APC requests."""
import re
from collections import defaultdict
from datetime import date
from typing import Any, Dict, List, Optional

from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..config import get_settings
from ..errors import ApiError
from ..models import Apc, AidRequest, Assignment, Organization, OrganizationDocument, ResourceItem, User
from ..schemas import AdjustIn, FulfillIn, OrgProfileIn, ResourceIn
from ..security import hash_password
from ..utils import make_ref, utcnow
from . import storage
from .auth import check_password_policy, resolve_apc

TYPES = ["National", "Interwilayas", "Wilaya", "Communal"]
DOC_LABELS = {"receipt": "Registration Receipt (Récépissé)", "statutes": "Association Statutes (Statuts)",
              "constitutiveMinutes": "Constitutive Assembly Minutes", "addressProof": "Proof of Registered Address",
              "boardList": "Executive Board List"}


def ver_ref(org: Organization) -> str:
    return "VER-" + org.ref[4:]


def stock_status(units: int) -> str:
    if units <= 0:
        return "out"
    return "low" if units < get_settings().low_stock_below else "in"


def short_name(name: str) -> str:
    return " ".join(name.split()[:2])


def initials(name: str) -> str:
    words = [w for w in re.split(r"[\s-]+", name) if w and w.lower() not in {"association", "de", "des", "du", "la", "le", "for", "of", "the"}]
    return "".join(w[0].upper() for w in words[:2]) or name[:2].upper()


# ------------------------------------------------------------------ registration
def register_association(db: Session, f: Dict[str, str], files: Dict[str, Any]) -> Organization:
    from email_validator import EmailNotValidError, validate_email
    errs = {}
    for k in ("name", "regNumber", "type", "regDate", "activity", "address", "wilaya", "commune", "president", "legalRep", "officialEmail", "phone", "accountEmail", "password"):
        if not (f.get(k) or "").strip():
            errs[k] = "required"
    if errs:
        k = next(iter(errs))
        raise ApiError(422, "validation_error", f"{k}: required", {"errors": [{"field": a, "message": b} for a, b in errs.items()]})
    name, reg = f["name"].strip(), f["regNumber"].strip()
    if len(name) < 3 or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9\-/ ]{3,59}", reg):
        raise ApiError(422, "validation_error", "regNumber: enter a valid registration number.")
    if f["type"] not in TYPES:
        raise ApiError(422, "validation_error", "type: select a valid association type.")
    try:
        reg_date = date.fromisoformat(f["regDate"])
    except ValueError:
        raise ApiError(422, "validation_error", "regDate: invalid date.")
    if reg_date > date.today():
        raise ApiError(422, "validation_error", "regDate: the date cannot be in the future.")
    for key in ("officialEmail", "accountEmail"):
        try:
            f[key] = validate_email(f[key].strip(), check_deliverability=False).normalized.lower()
        except EmailNotValidError:
            raise ApiError(422, "validation_error", f"{key}: enter a valid email address.")
    digits = re.sub(r"\D", "", f["phone"])
    if not re.fullmatch(r"\+?[\d\s().-]+", f["phone"].strip()) or not 8 <= len(digits) <= 15:
        raise ApiError(422, "validation_error", "phone: enter a valid phone number.")
    check_password_policy(f["password"])
    missing = [k for k in storage.DOC_KINDS if k not in files]
    if missing:
        raise ApiError(422, "validation_error", f"{missing[0]}: this document is required.")
    if db.query(User.id).filter(func.lower(User.email) == f["accountEmail"]).first():
        raise ApiError(409, "already_registered", "An account with this email already exists.")
    if db.query(Organization.id).filter(func.lower(Organization.reg_number) == reg.lower()).first():
        raise ApiError(409, "already_registered", "This registration number is already registered.")
    wilaya = re.sub(r"\s*\(\d+\)\s*$", "", f["wilaya"]).strip()
    prepared = {k: (*storage.validate_upload(k, fn, content), fn, content) for k, (fn, content) in files.items() if k in storage.DOC_KINDS}
    user = User(role="organization", email=f["accountEmail"], password_hash=hash_password(f["password"]), full_name=f["president"].strip())
    db.add(user)
    try:
        db.flush()
        org = Organization(ref=make_ref("ORG"), owner_id=user.id, apc_id=resolve_apc(db, wilaya, f["commune"]), name=name,
                           reg_number=reg, type=f["type"], reg_date=reg_date, activity=f["activity"].strip()[:200],
                           address=f["address"].strip()[:255], wilaya=wilaya, commune=f["commune"].strip(),
                           president=f["president"].strip(), legal_rep=f["legalRep"].strip(), email=f["officialEmail"],
                           phone=f["phone"].strip())
        db.add(org)
        db.flush()
        for kind, (ctype, sha, fn, content) in prepared.items():
            blob, path = storage.save(content)
            db.add(OrganizationDocument(organization_id=org.id, kind=kind, filename=fn[:255], content_type=ctype,
                                        size=len(content), sha256=sha, content=blob, storage_path=path))
        db.commit()
    except IntegrityError:
        db.rollback()
        raise ApiError(409, "already_registered", "This association or email is already registered.")
    return org


# ------------------------------------------------------------------ dashboard
def resource_out(r: ResourceItem) -> Dict[str, Any]:
    d = {"id": r.ref, "name": r.name, "category": r.category, "depot": r.depot, "units": r.units, "status": r.status}
    if len(r.name.split()) > 3:
        d["shortName"] = " ".join(r.name.split()[-2:])
    return d


def assignment_out(a: Assignment, req: AidRequest, apc: Optional[Apc]) -> Dict[str, Any]:
    ui = {"awaiting": "awaiting", "declined": "declined"}.get(a.status, "accepted")
    d = {"id": a.ref, "apc": apc.name if apc else "APC", "zone": req.area or "—", "detail": f"{req.people} affected people",
         "item": req.items, "sentAt": a.sent_at.isoformat(), "status": ui, "stage": a.status, "delivered": a.delivered_units}
    if req.priority in ("urgent", "high"):
        d["priority"] = True
    if a.status == "declined" and a.reason:
        d["reason"] = a.reason
    return d


def dashboard(db: Session, org: Organization) -> Dict[str, Any]:
    apc = db.get(Apc, org.apc_id) if org.apc_id else None
    resources = db.query(ResourceItem).filter(ResourceItem.organization_id == org.id).order_by(ResourceItem.created_at).all()
    rows = (db.query(Assignment, AidRequest).join(AidRequest, AidRequest.id == Assignment.request_id)
            .filter(Assignment.organization_id == org.id).order_by(Assignment.sent_at.desc()).all())
    counts: Dict[str, int] = defaultdict(int)
    for a, _ in rows:
        counts[a.status] += 1
    done = counts["delivered"] + counts["partial"]
    accepted_all = counts["accepted"] + done
    by_cat: Dict[str, int] = defaultdict(int)
    for r in resources:
        by_cat[r.category] += r.units
    top = [c for c, _ in sorted(by_cat.items(), key=lambda x: -x[1])[:3]]
    docs = {d.kind: d for d in org.documents}
    return {
        "organization": {"name": org.name, "shortName": short_name(org.name), "initials": initials(org.name),
                         "apc": apc.name if apc else "Unassigned", "apcName": apc.name if apc else "Unassigned"},
        "depots": sorted({r.depot for r in resources}),
        "resources": [resource_out(r) for r in resources],
        "profile": {"name": org.name, "regNumber": org.reg_number, "wilaya": org.wilaya, "authority": apc.name if apc else "Unassigned",
                    "status": "approved" if org.status == "active" else org.status, "initials": initials(org.name),
                    "president": org.president, "phone": org.phone, "email": org.email, "address": org.address},
        "accreditation": [{"label": DOC_LABELS[k], "status": "verified" if org.status == "active" or docs[k].status == "verified" else "pending"}
                          for k in DOC_LABELS if k in docs],
        "stats": {"total": len(rows), "awaiting": counts["awaiting"], "accepted": accepted_all, "declined": counts["declined"],
                  "delivered": sum(a.delivered_units for a, _ in rows),
                  "fulfillmentRate": round(100 * done / accepted_all) if accepted_all else 0,
                  "kits": sum(r.units for r in resources), "kitsSummary": " & ".join(top) if top else "No stock yet"},
        "requests": [assignment_out(a, r, apc) for a, r in rows],
    }


def _assignment(db: Session, org: Organization, ref: str) -> Assignment:
    a = db.query(Assignment).filter(Assignment.ref == ref, Assignment.organization_id == org.id).one_or_none()
    if a is None:
        raise ApiError(404, "not_found", "Request not found.")
    return a


def respond(db: Session, org: Organization, ref: str, decision: str, reason: Optional[str]) -> Dict[str, Any]:
    a = _assignment(db, org, ref)
    target = "accepted" if decision == "accept" else "declined"
    if a.status == target:
        return {"status": target}  # idempotent retry
    if a.status != "awaiting":
        raise ApiError(409, "already_answered", "This request has already been answered.")
    a.status, a.responded_at = target, utcnow()
    if target == "declined":
        a.reason = (reason or "Declined by the association")[:200]
        req = db.get(AidRequest, a.request_id)
        live = db.query(Assignment).filter(Assignment.request_id == req.id, Assignment.id != a.id,
                                           Assignment.status.in_(["awaiting", "accepted", "delivered", "partial"])).count()
        if not live and req.status == "sent":
            req.status, req.version = "review", req.version + 1  # back to the APC for re-assignment
    db.commit()
    return {"status": target}


def fulfill(db: Session, org: Organization, ref: str, p: FulfillIn) -> Dict[str, Any]:
    a = _assignment(db, org, ref)
    if a.status not in ("accepted", "partial"):
        raise ApiError(409, "not_accepted", "Only accepted requests can be marked as delivered.")
    a.status = "partial" if p.partial else "delivered"
    a.delivered_units += p.delivered_units
    req = db.get(AidRequest, a.request_id)
    req.status, req.version = ("partial" if p.partial else "fulfilled"), req.version + 1
    db.commit()
    return {"status": a.status, "delivered_units": a.delivered_units}


def create_resource(db: Session, org: Organization, p: ResourceIn) -> Dict[str, Any]:
    status = "out" if p.quantity == 0 else p.status
    r = ResourceItem(ref=make_ref("RES"), organization_id=org.id, name=p.name, category=p.category, unit_type=p.unit,
                     depot=p.depot, units=p.quantity, status=status, expiry=p.expiry, notes=p.notes)
    db.add(r)
    db.commit()
    return {"resource": resource_out(r)}


def adjust_resource(db: Session, org: Organization, ref: str, p: AdjustIn) -> Dict[str, Any]:
    r = db.query(ResourceItem).filter(ResourceItem.ref == ref, ResourceItem.organization_id == org.id).with_for_update().one_or_none()
    if r is None:
        raise ApiError(404, "not_found", "Resource not found.")
    if r.units + p.delta < 0:
        raise ApiError(422, "insufficient_stock", "Stock cannot go below zero.")
    r.units += p.delta
    r.status = stock_status(r.units)
    db.commit()
    return {"resource": {"id": r.ref, "units": r.units, "status": r.status}}


def update_profile(db: Session, org: Organization, p: OrgProfileIn) -> Dict[str, Any]:
    org.name, org.president, org.phone, org.email, org.address = p.name, p.president, p.phone, str(p.email).lower(), p.address
    db.commit()
    return {"profile": {"name": org.name, "president": org.president, "phone": org.phone, "email": org.email, "address": org.address}}
