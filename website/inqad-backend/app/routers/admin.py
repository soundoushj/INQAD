from typing import Optional

from fastapi import APIRouter, Depends, Query
from fastapi.responses import Response
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import require_admin
from ..errors import ApiError
from ..models import NewsArticle, User
from ..schemas import (AdminSettingsIn, AssignIn, BeneficiaryStatusIn, NewsIn, OrgStatusIn, RequestStatusIn, StaffIn,
                       VerificationDecisionIn)
from ..services import admin as svc, reports, storage
from ..utils import aware, utcnow

router = APIRouter(prefix="/admin", tags=["APC admin (website)"])
A = Depends(require_admin)


@router.get("/dashboard")
def dashboard(period: Optional[str] = None, area: Optional[str] = None, admin: User = A, db: Session = Depends(get_db)):
    return svc.overview(db, admin, period, area)


@router.get("/requests")
def requests(admin: User = A, db: Session = Depends(get_db)):
    return svc.requests_view(db, admin)


@router.post("/requests/{ref}/assign")
def assign(ref: str, body: AssignIn, admin: User = A, db: Session = Depends(get_db)):
    return svc.assign(db, admin, ref, body.organizationId)


@router.patch("/requests/{ref}/status")
def request_status(ref: str, body: RequestStatusIn, admin: User = A, db: Session = Depends(get_db)):
    return svc.set_request_status(db, admin, ref, body.status)


@router.get("/beneficiaries")
def beneficiaries(admin: User = A, db: Session = Depends(get_db)):
    return svc.beneficiaries(db, admin)


@router.patch("/beneficiaries/{ref}/status")
def beneficiary_status(ref: str, body: BeneficiaryStatusIn, admin: User = A, db: Session = Depends(get_db)):
    svc.set_beneficiary_status(db, admin, ref, body.status)
    return {}


@router.get("/organizations")
def organizations(admin: User = A, db: Session = Depends(get_db)):
    return svc.organizations(db, admin)


@router.post("/organizations/verifications/{vref}/decision")
def decision(vref: str, body: VerificationDecisionIn, admin: User = A, db: Session = Depends(get_db)):
    svc.decide_verification(db, admin, vref, body.decision, body.note)
    return {}


@router.patch("/organizations/{org_ref}/status", summary="Reactivate, suspend or reject an organization (note required unless active)")
def organization_status(org_ref: str, body: OrgStatusIn, admin: User = A, db: Session = Depends(get_db)):
    return svc.set_organization_status(db, admin, org_ref, body.status, body.note)


@router.get("/organizations/{org_ref}/documents/{kind}", summary="Download (or view with ?inline=true) a submitted legal document")
def download_document(org_ref: str, kind: str, inline: bool = False, admin: User = A, db: Session = Depends(get_db)):
    doc = svc.document_for_review(db, admin, org_ref, kind)
    data = storage.load(doc.content, doc.storage_path)
    ext = {"application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png"}[doc.content_type]
    return Response(data, media_type=doc.content_type, headers={
        "Content-Disposition": f'{"inline" if inline else "attachment"}; filename="{kind}.{ext}"', "X-Content-Type-Options": "nosniff",
        "Cache-Control": "no-store"})


@router.get("/donations")
def donations(admin: User = A, db: Session = Depends(get_db)):
    return svc.donations(db, admin)


@router.get("/sos")
def sos(admin: User = A, db: Session = Depends(get_db)):
    return svc.sos_view(db, admin)


@router.post("/sos/{ref}/resolve", summary="Close an active SOS alert without creating a request")
def sos_resolve(ref: str, admin: User = A, db: Session = Depends(get_db)):
    return svc.resolve_sos(db, admin, ref)


@router.post("/sos/{ref}/donation-request")
def sos_to_request(ref: str, admin: User = A, db: Session = Depends(get_db)):
    return svc.donation_request_from_sos(db, admin, ref)


@router.get("/statistics")
def statistics(view: Optional[str] = Query(default=None, pattern="^(year|month)$"), year: Optional[int] = Query(default=None, ge=2000, le=2100),
               month: Optional[int] = Query(default=None, ge=1, le=12), area: Optional[str] = None, admin: User = A, db: Session = Depends(get_db)):
    return svc.statistics(db, admin, view, year, month, area)


@router.get("/reports/export", summary="Download the statistics report (pdf | xlsx)")
def export(format: str = Query(pattern="^(pdf|xlsx)$"), view: Optional[str] = Query(default=None, pattern="^(year|month)$"),
           year: Optional[int] = Query(default=None, ge=2000, le=2100), month: Optional[int] = Query(default=None, ge=1, le=12),
           area: Optional[str] = None, admin: User = A, db: Session = Depends(get_db)):
    data = svc.statistics(db, admin, view, year, month, area)
    content, ctype, name = reports.build(format, data, f"INQAD statistics {data['year']}")
    return Response(content, media_type=ctype, headers={"Content-Disposition": f'attachment; filename="{name}"', "Cache-Control": "no-store"})


@router.get("/settings")
def get_settings_(admin: User = A, db: Session = Depends(get_db)):
    return svc.settings_view(db, admin)


@router.put("/settings")
def put_settings(body: AdminSettingsIn, admin: User = A, db: Session = Depends(get_db)):
    svc.save_settings(db, admin, body)
    return {}


@router.post("/staff", status_code=201, summary="Add an administrator account to the same APC (owner only)")
def add_staff(body: StaffIn, admin: User = A, db: Session = Depends(get_db)):
    return svc.add_staff(db, admin, body)


@router.post("/news", status_code=201, summary="Publish a news article shown on the public website")
def create_news(body: NewsIn, admin: User = A, db: Session = Depends(get_db)):
    n = NewsArticle(title=body.title, description=body.description, category=body.category, image=body.image, source=body.source,
                    url=body.url, published_at=aware(body.published_at) or utcnow(), created_by=admin.id)
    db.add(n)
    svc.audit(db, admin, f"Published news: {body.title[:80]}")
    db.commit()
    return {"id": str(n.id)}
