"""APC administrator side. Every query is scoped to the admin's APC (apc_id NULL = national admin sees all).
Beneficiary medical records, family details and contacts are never read here."""
import re
from collections import defaultdict
from datetime import date, datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

from sqlalchemy import and_, func, or_
from sqlalchemy.orm import Session

from ..config import get_settings
from ..errors import ApiError
from ..models import (Apc, AidRequest, Assignment, AuditLog, EmergencyCall, Organization, Profile, ResourceItem, SosAlert, User)
from ..schemas import AdminSettingsIn, StaffIn
from ..security import hash_password
from ..utils import aware, make_ref, norm_place, time_ago, utcnow
from . import messaging
from .auth import check_password_policy, revoke_user_sessions
from .org import DOC_LABELS, initials, short_name, stock_status, ver_ref

TONES = ["red", "tl", "red", "tl", "brown", "red", "tl", "brown", "slate"]
PIPE = [("New Requests", ["new"], "peach"), ("Under Review", ["review"], "peach"), ("Approved", ["accepted"], "tl"),
        ("Sent to Organizations", ["sent"], "grey"), ("Partially Fulfilled", ["partial"], "peach"), ("Fulfilled", ["fulfilled"], "green")]
NEED_LABEL = {"medical": "Medical", "water": "Water", "food": "Food", "shelter": "Shelter"}


def n(x: int) -> str:
    return f"{x:,}"


def scope(q, col, admin: User):
    return q if admin.apc_id is None else q.filter(col == admin.apc_id)


def org_scope(db: Session, admin: User, q=None):
    """Organizations an admin may review. Registrations whose commune matched no APC (apc_id NULL) stay visible
    to the APCs of the same wilaya, so they are never stranded; the approving APC then takes them over."""
    q = db.query(Organization) if q is None else q
    if admin.apc_id is None:
        return q
    apc = db.get(Apc, admin.apc_id)
    wilaya = norm_place(apc.wilaya if apc else "")
    unassigned = [oid for oid, w in db.query(Organization.id, Organization.wilaya).filter(Organization.apc_id.is_(None))
                  if wilaya and norm_place(w) == wilaya]
    return q.filter(or_(Organization.apc_id == admin.apc_id, Organization.id.in_(unassigned)))


def audit(db: Session, admin: User, action: str, record: Optional[str] = None) -> None:
    db.add(AuditLog(actor_id=admin.id, apc_id=admin.apc_id, action=action[:200], record=record))


def month_start(now: datetime) -> datetime:
    return now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)


def pct_note(cur: int, prev: int) -> str:
    if prev == 0:
        return f"{cur}"
    d = round(100 * (cur - prev) / prev)
    return f"{cur} ({'+' if d >= 0 else ''}{d}%)"


def apc_of(db: Session, admin: User) -> Optional[Apc]:
    return db.get(Apc, admin.apc_id) if admin.apc_id else None


def _area_filter(area: Optional[str]) -> Optional[str]:
    return None if not area or area.startswith("All Areas") else area


def _coords(lat, lng) -> str:
    if lat is None or lng is None:
        return "Location not available"
    return f"{abs(lat):.4f}° {'N' if lat >= 0 else 'S'}, {abs(lng):.4f}° {'E' if lng >= 0 else 'W'}"


def _names(db: Session, user_ids) -> Dict[Any, Profile]:
    ids = [i for i in set(user_ids) if i]
    return {p.user_id: p for p in db.query(Profile).filter(Profile.user_id.in_(ids)).all()} if ids else {}


def _areas(db: Session, admin: User) -> List[str]:
    rows = scope(db.query(Profile.commune).filter(Profile.commune.isnot(None)), Profile.apc_id, admin).distinct().all()
    rows += scope(db.query(AidRequest.area).filter(AidRequest.area.isnot(None)), AidRequest.apc_id, admin).distinct().all()
    return sorted({r[0] for r in rows if r[0]})


# ------------------------------------------------------------------ overview
def overview(db: Session, admin: User, period: Optional[str], area: Optional[str]) -> Dict[str, Any]:
    now = utcnow()
    apc = apc_of(db, admin)
    area = _area_filter(area)
    p = period or ""
    since = None if p.startswith("All") else (datetime(now.year, 1, 1, tzinfo=timezone.utc) if p.startswith("This Year") else month_start(now))

    reqs = scope(db.query(AidRequest), AidRequest.apc_id, admin)
    sos = scope(db.query(SosAlert), SosAlert.apc_id, admin)
    calls = scope(db.query(EmergencyCall), EmergencyCall.apc_id, admin)
    bens = scope(db.query(Profile), Profile.apc_id, admin)
    if area:
        reqs, bens = reqs.filter(AidRequest.area == area), bens.filter(Profile.commune == area)
        sos, calls = sos.filter(SosAlert.place == area), calls.filter(EmergencyCall.location == area)
    r_in = reqs.filter(AidRequest.created_at >= since) if since else reqs
    s_in = sos.filter(SosAlert.received_at >= since) if since else sos
    c_in = calls.filter(EmergencyCall.called_at >= since) if since else calls
    ms = month_start(now)
    new_cnt, rev_cnt = reqs.filter(AidRequest.status == "new").count(), reqs.filter(AidRequest.status == "review").count()
    active_sos = sos.filter(SosAlert.status == "active").count()
    orgs = scope(db.query(Organization).filter(Organization.status == "active"), Organization.apc_id, admin)
    org_ids = [o.id for o in orgs]
    with_stock = (db.query(func.count(func.distinct(ResourceItem.organization_id))).filter(ResourceItem.organization_id.in_(org_ids), ResourceItem.units > 0).scalar() if org_ids else 0)
    new_bens = bens.filter(Profile.created_at >= ms).count()

    stats = [
        {"label": "Beneficiaries", "value": n(bens.count()), "note": f"+{new_bens} this month", "noteTone": "ok", "icon": "groups", "tone": "grey"},
        {"label": "Incoming Requests", "value": n(r_in.count()), "note": f"+{reqs.filter(AidRequest.created_at >= ms).count()} this month", "noteTone": "mut", "icon": "inbox", "tone": "red"},
        {"label": "Pending Requests", "value": n(new_cnt + rev_cnt), "note": f"{new_cnt} new · {rev_cnt} review", "noteTone": "warn", "icon": "hourglass_top", "tone": "peach"},
        {"label": "SOS Alerts Received", "value": n(s_in.count()), "note": f"{active_sos} active · triage", "noteTone": "red", "icon": "sos", "tone": "red", "hot": True},
        {"label": "Emergency Calls", "value": n(c_in.count()), "note": "Statistical count", "noteTone": "mut", "icon": "call", "tone": "red"},
        {"label": "Local Organizations", "value": n(len(org_ids)), "note": f"{with_stock} with donations", "noteTone": "tl", "icon": "apartment", "tone": "tl"},
    ]

    # map pins (most recent first; coordinates only where known)
    pins: List[Dict[str, Any]] = []
    pm = _names(db, [r.user_id for r in reqs.order_by(AidRequest.created_at.desc()).limit(40)] +
                [s.user_id for s in sos.order_by(SosAlert.received_at.desc()).limit(40)])
    for r in reqs.filter(AidRequest.latitude.isnot(None)).order_by(AidRequest.created_at.desc()).limit(40):
        pr = pm.get(r.user_id)
        pins.append({"id": r.ref, "type": "requests", "lat": r.latitude, "lng": r.longitude,
                     "popup": {"ref": r.ref, "badge": r.status.title(), "title": "Assistance Request", "place": r.area or "—",
                               "date": r.created_at.isoformat(), "who": f"{pr.full_name if pr and pr.full_name else 'Beneficiary'} (Family of {r.people})"}})
    for s in sos.filter(SosAlert.latitude.isnot(None)).order_by(SosAlert.received_at.desc()).limit(40):
        pr = pm.get(s.user_id)
        pins.append({"id": s.ref, "type": "sos", "lat": s.latitude, "lng": s.longitude,
                     "popup": {"ref": s.ref, "badge": "Active" if s.status == "active" else s.status.title(), "title": "SOS Alert",
                               "place": s.place or "—", "date": s.received_at.isoformat(), "who": pr.full_name if pr and pr.full_name else "Unknown sender"}})
    for c in calls.filter(EmergencyCall.latitude.isnot(None)).order_by(EmergencyCall.called_at.desc()).limit(40):
        pins.append({"id": c.ref, "type": "calls", "lat": c.latitude, "lng": c.longitude,
                     "popup": {"ref": c.ref, "badge": "Logged", "title": "Emergency Call", "place": c.location or "—", "date": c.called_at.isoformat(), "who": c.service}})
    for b in bens.filter(Profile.latitude.isnot(None)).order_by(Profile.created_at.desc()).limit(40):
        pins.append({"id": b.ref, "type": "beneficiaries", "lat": b.latitude, "lng": b.longitude,
                     "popup": {"ref": b.ref, "badge": b.verification_status.title(), "title": "Beneficiary", "place": b.commune or "—",
                               "date": b.created_at.isoformat(), "who": f"{b.full_name or 'Beneficiary'}" + (f" (Family of {b.family_count})" if b.family_count else "")}})
    center = {"lat": apc.center_lat, "lng": apc.center_lng} if apc and apc.center_lat is not None else (
        {"lat": pins[0]["lat"], "lng": pins[0]["lng"]} if pins else {"lat": 36.7538, "lng": 3.0588})
    selected = next((x["id"] for x in pins if x["type"] == "requests"), None)

    counts: Dict[str, int] = {}
    for st, c in reqs.with_entities(AidRequest.status, func.count()).group_by(AidRequest.status).all():
        counts[st] = c
    recent_rows = reqs.order_by(AidRequest.created_at.desc()).limit(8).all()
    rp = _names(db, [r.user_id for r in recent_rows])
    prev_ms = month_start(ms - timedelta(days=1))

    items: Dict[str, int] = defaultdict(int)
    last_upd = None
    if org_ids:
        for r in db.query(ResourceItem).filter(ResourceItem.organization_id.in_(org_ids)):
            items[r.category] += r.units
            last_upd = max(last_upd, aware(r.updated_at)) if last_upd else aware(r.updated_at)
    top = max(items.values()) if items else 0
    name = admin.full_name or "Administrator"
    return {
        "admin": {"name": name, "firstName": name.split()[0], "initials": initials(name)},
        "apc": {"name": apc.name if apc else "National", "workspace": "Isolated Municipality Workspace" if apc else "National Workspace"},
        "date": now.date().isoformat(),
        "periods": [f"This Month ({now.strftime('%b %Y')})", f"This Year ({now.year})", "All Time"],
        "areas": [f"All Areas ({apc.commune if apc else 'National'})"] + _areas(db, admin),
        "badges": {"requests": new_cnt + rev_cnt, "notifications": active_sos},
        "alert": {"count": active_sos, "text": (lambda s: f"Latest alert from {s.place or 'unknown location'} ({'via Bluetooth mesh relay' if s.channel == 'mesh' else 'online'}) · {s.severity} severity." if s else "No active SOS alerts.")(sos.filter(SosAlert.status == 'active').order_by(SosAlert.received_at.desc()).first())},
        "stats": stats,
        "map": {"center": center, "selected": selected, "pins": pins},
        "pipeline": [[lbl, sum(counts.get(k, 0) for k in keys), tone] for lbl, keys, tone in PIPE],
        "recent": [{"id": r.ref, "beneficiary": (rp.get(r.user_id).full_name if rp.get(r.user_id) else None) or "Beneficiary", "category": r.category,
                    "location": r.area or "—", "priority": r.priority, "date": r.created_at.isoformat(), "status": r.status} for r in recent_rows],
        "sos": {"active": active_sos, "month": pct_note(sos.filter(SosAlert.received_at >= ms).count(), sos.filter(SosAlert.received_at >= prev_ms, SosAlert.received_at < ms).count())},
        "calls": {"total": calls.count(), "month": pct_note(calls.filter(EmergencyCall.called_at >= ms).count(), calls.filter(EmergencyCall.called_at >= prev_ms, EmergencyCall.called_at < ms).count()), "year": now.year},
        "donations": {"orgs": with_stock, "updated": time_ago(last_upd) if last_upd else "never",
                      "items": [{"name": k, "qty": v, "pct": round(100 * v / top) if top else 0, "tone": TONES[i % len(TONES)]}
                                for i, (k, v) in enumerate(sorted(items.items(), key=lambda x: -x[1]))]},
    }


# ------------------------------------------------------------------ requests
def _terms(text: str) -> set:
    return {w for w in re.split(r"[^a-z]+", text.lower()) if len(w) > 3 and w not in {"packs", "pack", "items", "kits", "with", "other"}}


def candidate_orgs(db: Session, req: AidRequest) -> List[Dict[str, Any]]:
    want = _terms(f"{req.category} {req.items}")
    q = db.query(Organization).filter(Organization.status == "active")
    if req.apc_id:
        q = q.filter(Organization.apc_id == req.apc_id)
    out, others = [], []
    for o in q.all():
        res = db.query(ResourceItem).filter(ResourceItem.organization_id == o.id, ResourceItem.units > 0).all()
        match = [r for r in res if want & _terms(f"{r.category} {r.name}")] if want else res
        if not match:
            others.append({"id": o.ref, "name": o.name, "match": False, "right": "No matching stock",
                           "details": f"{o.commune} · {o.phone} · no matching stock reported"})
            continue
        done = db.query(Assignment).filter(Assignment.organization_id == o.id, Assignment.status.in_(["delivered", "partial"])).count()
        asked = db.query(Assignment).filter(Assignment.organization_id == o.id, Assignment.status != "awaiting").count()
        d = {"id": o.ref, "name": o.name, "match": True, "details": f"{match[0].depot} · " + ", ".join(f"{r.name} ({r.units})" for r in match[:3])}
        if asked:
            d["fulfillment"] = round(100 * done / asked)
        else:
            d["right"] = ", ".join(f"{r.name} ({r.units})" for r in match[:2])
        out.append(d)
    return out + others


def requests_view(db: Session, admin: User) -> Dict[str, Any]:
    q = scope(db.query(AidRequest), AidRequest.apc_id, admin)
    counts = {st: c for st, c in q.with_entities(AidRequest.status, func.count()).group_by(AidRequest.status).all()}
    rows = q.order_by(AidRequest.created_at.desc()).limit(300).all()
    pm = _names(db, [r.user_id for r in rows])
    open_states = {"new", "review", "accepted", "sent", "partial"}
    asg: Dict[Any, List[Dict[str, Any]]] = defaultdict(list)
    if rows:
        for a, o in (db.query(Assignment, Organization).join(Organization, Organization.id == Assignment.organization_id)
                     .filter(Assignment.request_id.in_([r.id for r in rows])).order_by(Assignment.sent_at)):
            asg[a.request_id].append({"id": a.ref, "organization": o.name, "organizationId": o.ref, "status": a.status,
                                      "reason": a.reason, "delivered": a.delivered_units, "sentAt": a.sent_at.isoformat()})
    return {
        "summary": [["Total", sum(counts.values()), "ink"], ["New", counts.get("new", 0), "red"], ["Under Review", counts.get("review", 0), "brown"],
                    ["Approved", counts.get("accepted", 0), "tl"], ["Sent to Orgs", counts.get("sent", 0), "ink"],
                    ["Partial", counts.get("partial", 0), "brown"], ["Fulfilled", counts.get("fulfilled", 0), "ok"]],
        "areas": _areas(db, admin),
        "requests": [{"id": r.ref, "beneficiary": (pm.get(r.user_id).full_name if pm.get(r.user_id) else None) or "Beneficiary",
                      "category": r.category, "items": r.items, "people": r.people, "area": r.area or "—", "status": r.status,
                      "priority": r.priority, "phone": r.phone or "—", "date": r.created_at.isoformat(),
                      "requested": r.description or f"{r.category} ({r.items})." + (f" GPS: {_coords(r.latitude, r.longitude)}." if r.latitude is not None else ""),
                      "lat": r.latitude, "lng": r.longitude, "assignments": asg[r.id],
                      "organizations": candidate_orgs(db, r) if r.status in open_states else []} for r in rows],
    }


def _req(db: Session, admin: User, ref: str) -> AidRequest:
    r = scope(db.query(AidRequest), AidRequest.apc_id, admin).filter(AidRequest.ref == ref).one_or_none()
    if r is None:
        raise ApiError(404, "not_found", "Request not found.")
    return r


def assign(db: Session, admin: User, ref: str, org_ref: str) -> Dict[str, Any]:
    r = _req(db, admin, ref)
    if r.status in ("fulfilled", "declined"):
        raise ApiError(409, "request_closed", "This request is already closed.")
    org = scope(db.query(Organization).filter(Organization.ref == org_ref, Organization.status == "active"), Organization.apc_id, admin).one_or_none()
    if org is None:
        raise ApiError(404, "not_found", "Organization not found.")
    existing = db.query(Assignment).filter(Assignment.request_id == r.id, Assignment.organization_id == org.id).one_or_none()
    if existing:
        if existing.status == "declined":
            existing.status, existing.reason, existing.responded_at = "awaiting", None, None
        else:
            return {"assignment": existing.ref}  # idempotent
        a = existing
    else:
        a = Assignment(ref=make_ref("DON"), request_id=r.id, organization_id=org.id)
        db.add(a)
    if r.status in ("new", "review", "accepted"):
        r.status = "sent"
    r.version += 1
    audit(db, admin, f"Assigned request to {org.name}", r.ref)
    db.commit()
    return {"assignment": a.ref}


def set_request_status(db: Session, admin: User, ref: str, status: str) -> Dict[str, Any]:
    r = _req(db, admin, ref)
    r.status, r.version = status, r.version + 1
    audit(db, admin, f"Set request status to {status}", r.ref)
    db.commit()
    return {"status": r.status}


# ------------------------------------------------------------------ beneficiaries
def beneficiaries(db: Session, admin: User) -> Dict[str, Any]:
    q = scope(db.query(Profile), Profile.apc_id, admin)
    rows = q.order_by(Profile.created_at.desc()).limit(500).all()
    users = {u.id: u for u in db.query(User).filter(User.id.in_([p.user_id for p in rows])).all()} if rows else {}
    now = utcnow()
    total = q.count()
    sizes = [p.family_count for p in rows if p.family_count]
    hist: Dict[Any, List[AidRequest]] = defaultdict(list)
    sos_c: Dict[Any, int] = defaultdict(int)
    call_c: Dict[Any, int] = defaultdict(int)
    if rows:
        ids = [p.user_id for p in rows]
        for r in db.query(AidRequest).filter(AidRequest.user_id.in_(ids)).order_by(AidRequest.created_at.desc()):
            if len(hist[r.user_id]) < 5:
                hist[r.user_id].append(r)
        for uid, c in db.query(SosAlert.user_id, func.count()).filter(SosAlert.user_id.in_(ids)).group_by(SosAlert.user_id):
            sos_c[uid] = c
        for uid, c in db.query(EmergencyCall.user_id, func.count()).filter(EmergencyCall.user_id.in_(ids)).group_by(EmergencyCall.user_id):
            call_c[uid] = c
    areas = _areas(db, admin)
    return {
        "stats": [["Total Beneficiaries", n(total), "Registered in your APC", "ok"],
                  ["Newly Registered (30d)", n(q.filter(Profile.created_at >= now - timedelta(days=30)).count()), "Last 30 days", "ok"],
                  ["Verified", n(q.filter(Profile.verification_status == "verified").count()), "Identity verified by APC", "mut"],
                  ["Average Family Size", f"{sum(sizes) / len(sizes):.1f}" if sizes else "—", "Declared by beneficiaries", "mut"]],
        "areas": areas,
        "beneficiaries": [{
            "id": p.ref, "name": p.full_name or "—", "phone": users[p.user_id].phone or "—", "family": p.family_count or 0,
            "area": p.commune or "—", "status": p.verification_status, "registered": p.created_at.date().isoformat(),
            "household": p.household or (f"{p.family_count} members" if p.family_count else "Not declared"),
            "location": p.address or p.commune or "—", "lat": p.latitude, "lng": p.longitude,
            "history": [{"ref": r.ref, "label": r.category, "status": r.status} for r in hist[p.user_id]],
            "records": (f"{sos_c[p.user_id]} SOS alert(s) and {call_c[p.user_id]} emergency call(s) logged." if sos_c[p.user_id] or call_c[p.user_id] else "No SOS or call records."),
        } for p in rows],
    }


def set_beneficiary_status(db: Session, admin: User, ref: str, status: str) -> None:
    p = scope(db.query(Profile), Profile.apc_id, admin).filter(Profile.ref == ref).one_or_none()
    if p is None:
        raise ApiError(404, "not_found", "Beneficiary not found.")
    p.verification_status, p.version = status, p.version + 1
    audit(db, admin, f"Marked beneficiary as {status}", p.ref)
    db.commit()


# ------------------------------------------------------------------ organizations
def _docs(o: Organization) -> List[Dict[str, Any]]:
    order = list(DOC_LABELS)
    return [{"kind": x.kind, "name": DOC_LABELS.get(x.kind, x.kind), "status": x.status, "filename": x.filename, "size": x.size,
             "contentType": x.content_type} for x in sorted(o.documents, key=lambda x: order.index(x.kind) if x.kind in order else 99)]


def organizations(db: Session, admin: User) -> Dict[str, Any]:
    orgs = org_scope(db, admin).order_by(Organization.created_at.desc()).all()
    stock: Dict[Any, List[ResourceItem]] = defaultdict(list)
    if orgs:
        for r in db.query(ResourceItem).filter(ResourceItem.organization_id.in_([o.id for o in orgs])):
            stock[r.organization_id].append(r)
    out, vers = [], []
    for o in orgs:
        res = stock[o.id]
        asg = db.query(Assignment.status, func.count()).filter(Assignment.organization_id == o.id).group_by(Assignment.status).all()
        c = dict(asg)
        total = sum(c.values())
        d = {"id": o.ref, "name": o.name, "contact": o.president, "location": o.commune,
             "categories": ", ".join(sorted({r.category for r in res})) or "—", "status": o.status, "phone": o.phone, "email": o.email, "address": o.address,
             "wilaya": o.wilaya, "reg": o.reg_number, "registered": o.created_at.date().isoformat(), "decisionNote": o.decision_note,
             "decidedAt": o.decided_at.isoformat() if o.decided_at else None, "documents": _docs(o)}
        if res:
            d["stock"] = [[r.name, r.units] for r in res]
        if total:
            acc = c.get("accepted", 0) + c.get("delivered", 0) + c.get("partial", 0)
            done = c.get("delivered", 0) + c.get("partial", 0)
            d["cooperation"] = f"{total} requests received · {acc} accepted · {done} fulfilled ({round(100 * done / acc) if acc else 0}% rate)."
        if o.status == "pending":
            d["verificationId"] = ver_ref(o)
            vers.append({"id": ver_ref(o), "orgId": o.ref, "name": o.name, "area": o.commune, "location": f"{o.commune}, {o.wilaya}", "reg": o.reg_number,
                         "type": o.type, "regDate": o.reg_date.isoformat(), "activity": o.activity, "legalRep": o.legal_rep, "phone": o.phone,
                         "president": o.president, "email": o.email, "address": o.address, "submitted": o.created_at.date().isoformat(),
                         "received": len(o.documents), "required": len(DOC_LABELS), "documents": _docs(o)})
        out.append(d)
    return {"stats": [["Total Organizations", len(orgs), "ink"], ["Active Partners", sum(o.status == "active" for o in orgs), "ok"],
                      ["Pending Approvals", len(vers), "brown"], ["With Available Stock", sum(any(r.units > 0 for r in stock[o.id]) for o in orgs), "tl"]],
            "organizations": out, "verifications": vers, "documentNames": list(DOC_LABELS.values())}


def decide_verification(db: Session, admin: User, vref: str, decision: str, note: Optional[str]) -> None:
    if not vref.startswith("VER-"):
        raise ApiError(404, "not_found", "Verification not found.")
    org = org_scope(db, admin).filter(Organization.ref == "ORG-" + vref[4:]).one_or_none()
    if org is None:
        raise ApiError(404, "not_found", "Verification not found.")
    if org.status != "pending":
        raise ApiError(409, "already_decided", "This association was already reviewed.")
    if decision == "reject" and not (note or "").strip():
        raise ApiError(422, "note_required", "A note is required when rejecting an association.")
    org.status = "active" if decision == "approve" else "rejected"
    org.decision_note, org.decided_by, org.decided_at = (note or None), admin.id, utcnow()
    for d in org.documents:
        d.status = "verified" if decision == "approve" else "rejected"
    if org.apc_id is None:
        org.apc_id = admin.apc_id
    audit(db, admin, f"{'Approved' if decision == 'approve' else 'Rejected'} association {org.name}", org.ref)
    db.commit()
    try:
        messaging.send_email(org.email, "INQAD association registration " + ("approved" if decision == "approve" else "rejected"),
                             "Your association has been approved. You can now sign in." if decision == "approve" else f"Your registration was rejected.\nReason: {note}")
    except messaging.DeliveryError:
        pass


STATUS_VERB = {"active": "Reactivated", "suspended": "Suspended", "rejected": "Rejected"}


def set_organization_status(db: Session, admin: User, org_ref: str, status: str, note: Optional[str]) -> Dict[str, Any]:
    """Change an already reviewed organization's status (reactivate / suspend / reject). Pending ones go through the decision flow."""
    org = org_scope(db, admin).filter(Organization.ref == org_ref).one_or_none()
    if org is None:
        raise ApiError(404, "not_found", "Organization not found.")
    note = (note or "").strip() or None
    if org.status == "pending":
        if status == "suspended":
            raise ApiError(409, "not_reviewed", "Approve or reject this registration first.")
        decide_verification(db, admin, ver_ref(org), "approve" if status == "active" else "reject", note)
        return {"status": org.status}
    if org.status == status:
        return {"status": status}  # idempotent
    if status != "active" and not note:
        raise ApiError(422, "note_required", "A reason is required to suspend or reject an organization.")
    org.status, org.decision_note, org.decided_by, org.decided_at = status, note, admin.id, utcnow()
    for d in org.documents:
        d.status = "verified" if status == "active" else d.status
    if status == "active" and org.apc_id is None:
        org.apc_id = admin.apc_id
    if status != "active":
        revoke_user_sessions(db, org.owner_id)  # signs the association out everywhere
    audit(db, admin, f"{STATUS_VERB[status]} association {org.name}", org.ref)
    db.commit()
    try:
        messaging.send_email(org.email, f"INQAD association account {STATUS_VERB[status].lower()}",
                             "Your association account is active again. You can sign in." if status == "active"
                             else f"Your association account was {status} by the APC administrator.\nReason: {note}")
    except messaging.DeliveryError:
        pass
    return {"status": org.status}


def document_for_review(db: Session, admin: User, org_ref: str, kind: str):
    org = org_scope(db, admin).filter(Organization.ref == org_ref).one_or_none()
    doc = next((d for d in org.documents if d.kind == kind), None) if org else None
    if doc is None:
        raise ApiError(404, "not_found", "Document not found.")
    return doc


# ------------------------------------------------------------------ donations
def donations(db: Session, admin: User) -> Dict[str, Any]:
    q = (db.query(ResourceItem, Organization).join(Organization, Organization.id == ResourceItem.organization_id)
         .filter(Organization.status == "active"))
    q = scope(q, Organization.apc_id, admin)
    rows = q.order_by(ResourceItem.updated_at.desc()).all()
    soon = date.today() + timedelta(days=30)
    cats: Dict[str, int] = defaultdict(int)
    for r, _ in rows:
        cats[r.category] += r.units
    year_start = datetime(utcnow().year, 1, 1, tzinfo=timezone.utc)
    dq = scope(db.query(func.coalesce(func.sum(Assignment.delivered_units), 0)).join(Organization, Organization.id == Assignment.organization_id)
               .filter(Assignment.responded_at >= year_start), Organization.apc_id, admin)
    return {"stats": [["Total Available Units", n(sum(r.units for r, _ in rows)), "ink"], ["Allocated to Requests", n(sum(r.allocated for r, _ in rows)), "tl"],
                      [f"Distributed ({utcnow().year})", n(int(dq.scalar() or 0)), "ok"],
                      ["Expiring Within 30d", n(sum(r.units for r, _ in rows if r.expiry and r.expiry <= soon)), "brown"]],
            "categories": [[k, v] for k, v in sorted(cats.items(), key=lambda x: -x[1])],
            "items": [{"id": r.ref, "name": r.name, "category": r.category, "available": r.units, "allocated": r.allocated, "organization": o.name,
                       "storage": r.depot, "expiry": r.expiry.isoformat() if r.expiry else None,
                       "status": "expiring" if r.expiry and r.expiry <= soon else "available"} for r, o in rows]}


# ------------------------------------------------------------------ SOS
def sos_view(db: Session, admin: User) -> Dict[str, Any]:
    now = utcnow()
    ms = month_start(now)
    q = scope(db.query(SosAlert), SosAlert.apc_id, admin)
    cq = scope(db.query(EmergencyCall), EmergencyCall.apc_id, admin)
    active = q.filter(SosAlert.status == "active")
    queue_rows = active.order_by(SosAlert.received_at.desc()).limit(50).all()
    alert_rows = q.order_by(SosAlert.received_at.desc()).limit(50).all()
    call_rows = cq.order_by(EmergencyCall.called_at.desc()).limit(50).all()
    pm = _names(db, [s.user_id for s in queue_rows + alert_rows] + [c.user_id for c in call_rows])

    def ben(uid):
        p = pm.get(uid)
        return p.ref if p else "—"

    def text(s: SosAlert) -> str:
        if s.message:
            return s.message
        if s.needs:
            return f"{' + '.join(NEED_LABEL.get(x, x) for x in s.needs)} needed. Severity: {s.severity}."
        return "Details are encrypted until the rescue device decrypts them." if s.sealed and not s.details_at else f"Severity: {s.severity}."

    active_n = active.count()
    apc = apc_of(db, admin)
    return {
        "apc": apc.name if apc else "National",
        "alert": {"count": active_n, "text": "All citizen SOS alerts within your APC's covered area arrive here first for triage and donation request dispatch to local organizations."},
        "stats": [["Active SOS Alerts", active_n, "red", True], ["SOS Alerts This Month", q.filter(SosAlert.received_at >= ms).count(), "ink"],
                  ["Converted to Org Requests", q.filter(SosAlert.status == "converted").count(), "ok"],
                  ["Emergency Calls This Month", cq.filter(EmergencyCall.called_at >= ms).count(), "brown"]],
        "queue": [{"id": s.ref, "age": time_ago(s.received_at), "channel": "mesh" if s.channel == "mesh" else "gps",
                   "who": (pm.get(s.user_id).full_name if pm.get(s.user_id) else None) or "Unidentified device",
                   "place": s.place or "Location pending", "text": text(s), "coords": _coords(s.latitude, s.longitude),
                   "lat": s.latitude, "lng": s.longitude, "severity": s.severity} for s in queue_rows],
        "alerts": [{"id": s.ref, "date": s.received_at.isoformat(), "location": s.place or "—", "beneficiary": ben(s.user_id),
                    "category": ", ".join(NEED_LABEL.get(x, x) for x in (s.needs or [])) or "Unspecified", "active": s.status == "active",
                    "status": s.status} for s in alert_rows],
        "calls": [{"id": c.ref, "date": c.called_at.isoformat(), "location": c.location or "—", "beneficiary": ben(c.user_id), "service": c.service} for c in call_rows],
    }


def resolve_sos(db: Session, admin: User, ref: str) -> Dict[str, Any]:
    s = scope(db.query(SosAlert), SosAlert.apc_id, admin).filter(SosAlert.ref == ref).one_or_none()
    if s is None:
        raise ApiError(404, "not_found", "SOS not found.")
    if s.status == "active":
        s.status = "resolved"
        audit(db, admin, "Closed SOS alert as resolved", s.ref)
        db.commit()
    return {"status": s.status}


def donation_request_from_sos(db: Session, admin: User, ref: str) -> Dict[str, Any]:
    s = scope(db.query(SosAlert), SosAlert.apc_id, admin).filter(SosAlert.ref == ref).one_or_none()
    if s is None:
        raise ApiError(404, "not_found", "SOS not found.")
    existing = db.query(AidRequest).filter(AidRequest.sos_id == s.id).first()
    if existing:
        return {"request": existing.ref}
    prof = db.get(Profile, s.user_id) if s.user_id else None
    user = db.get(User, s.user_id) if s.user_id else None
    cat = " & ".join(NEED_LABEL.get(x, x) for x in (s.needs or [])) or "Emergency assistance"
    r = AidRequest(ref=make_ref("REQ"), user_id=s.user_id, apc_id=s.apc_id or admin.apc_id, sos_id=s.id, category=cat,
                   items=cat, description=s.message, people=(prof.family_count if prof and prof.family_count else 1), area=s.place,
                   phone=user.phone if user else None, latitude=s.latitude, longitude=s.longitude,
                   priority="urgent" if s.severity in ("critical", "high") else "high", status="review")
    db.add(r)
    s.status = "converted"
    audit(db, admin, "Converted SOS to donation request", s.ref)
    db.commit()
    return {"request": r.ref}


# ------------------------------------------------------------------ statistics & settings
def statistics(db: Session, admin: User, view: Optional[str], year: Optional[int], month: Optional[int], area: Optional[str]) -> Dict[str, Any]:
    now = utcnow()
    year = year or now.year
    area = _area_filter(area)
    if view == "month":
        m = month or now.month
        start = datetime(year, m, 1, tzinfo=timezone.utc)
        end = datetime(year + (m == 12), (m % 12) + 1, 1, tzinfo=timezone.utc)
    else:
        start, end = datetime(year, 1, 1, tzinfo=timezone.utc), datetime(year + 1, 1, 1, tzinfo=timezone.utc)
    rq = scope(db.query(AidRequest), AidRequest.apc_id, admin).filter(AidRequest.created_at >= start, AidRequest.created_at < end)
    sq = scope(db.query(SosAlert), SosAlert.apc_id, admin).filter(SosAlert.received_at >= start, SosAlert.received_at < end)
    if area:
        rq, sq = rq.filter(AidRequest.area == area), sq.filter(SosAlert.place == area)
    total, fulfilled = rq.count(), rq.filter(AidRequest.status == "fulfilled").count()
    cats = rq.with_entities(AidRequest.category, func.count()).group_by(AidRequest.category).order_by(func.count().desc()).all()
    orgs_out, distributed = [], 0
    for o in scope(db.query(Organization).filter(Organization.status == "active"), Organization.apc_id, admin).all():
        rows = db.query(Assignment).filter(Assignment.organization_id == o.id, Assignment.sent_at >= start, Assignment.sent_at < end).all()
        if rows:
            units = sum(a.delivered_units for a in rows)
            distributed += units
            orgs_out.append({"name": o.name, "received": len(rows), "fulfilled": sum(a.status in ("delivered", "partial") for a in rows),
                             "value": f"{units:,} units"})
    tones = ["red", "tl", "brown", "green"]
    return {
        "year": year, "years": list(range(now.year, now.year - 5, -1)), "areas": _areas(db, admin),
        "stats": [["Registered Beneficiaries", n(scope(db.query(Profile), Profile.apc_id, admin).count()), "ink"],
                  [f"Assistance Requests ({year})", n(total), "ink"],
                  ["Requests Fulfilled", f"{fulfilled} ({round(100 * fulfilled / total) if total else 0}%)", "ok"],
                  ["SOS Alerts (Received)", n(sq.count()), "red"], ["Donations Coordinated", n(distributed), "ok"]],
        "categories": [{"name": c, "count": k, "pct": round(100 * k / total) if total else 0, "tone": tones[i % 4]} for i, (c, k) in enumerate(cats)],
        "organizations": orgs_out,
    }


def settings_view(db: Session, admin: User) -> Dict[str, Any]:
    apc = apc_of(db, admin)
    staff = db.query(User).filter(User.role == "admin", User.apc_id == admin.apc_id, User.is_active.is_(True)).order_by(User.created_at).all()
    logs = scope(db.query(AuditLog), AuditLog.apc_id, admin).order_by(AuditLog.created_at.desc()).limit(30).all()
    names = {u.id: u.full_name or u.email for u in db.query(User).filter(User.id.in_([l.actor_id for l in logs if l.actor_id])).all()} if logs else {}
    return {"municipality": {"name": apc.name if apc else "National", "address": (apc.address if apc else "") or ""}, "language": apc.language if apc else "en",
            "staff": [{"name": u.full_name or u.email, "email": u.email, "role": u.staff_role or "Administrator", **({"admin": True} if u.is_apc_owner else {})} for u in staff],
            "logs": [{"admin": names.get(l.actor_id, "—"), "action": l.action, "record": l.record or "—", "date": l.created_at.isoformat()} for l in logs]}


def save_settings(db: Session, admin: User, p: AdminSettingsIn) -> None:
    apc = apc_of(db, admin)
    if apc is None:
        raise ApiError(409, "no_apc", "National administrators have no municipality settings.")
    apc.name, apc.address, apc.language = p.name, p.address, p.language
    audit(db, admin, "Updated municipality settings")
    db.commit()


def add_staff(db: Session, admin: User, p: StaffIn) -> Dict[str, Any]:
    if not admin.is_apc_owner:
        raise ApiError(403, "forbidden", "Only the municipality owner account can add administrators.")
    check_password_policy(p.password)
    email = str(p.email).lower()
    if db.query(User.id).filter(func.lower(User.email) == email).first():
        raise ApiError(409, "already_registered", "An account with this email already exists.")
    u = User(role="admin", email=email, password_hash=hash_password(p.password), full_name=p.full_name, staff_role=p.role,
             apc_id=admin.apc_id, is_apc_owner=False, email_verified=True)
    db.add(u)
    audit(db, admin, f"Added administrator {p.full_name} ({p.role})", email[:40])
    db.commit()
    return {"staff": {"name": u.full_name, "email": u.email, "role": u.staff_role}}
