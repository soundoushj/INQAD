from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import get_org
from ..models import Organization
from ..schemas import AdjustIn, FulfillIn, OrgProfileIn, RespondIn, ResourceIn
from ..services import org as svc

router = APIRouter(prefix="/organization", tags=["Organization (website)"])


@router.get("/dashboard", summary="Everything the association dashboard renders")
def dashboard(org: Organization = Depends(get_org), db: Session = Depends(get_db)):
    return svc.dashboard(db, org)


@router.post("/requests/{ref}/respond", summary="Accept or decline an APC donation request")
def respond(ref: str, body: RespondIn, org: Organization = Depends(get_org), db: Session = Depends(get_db)):
    return svc.respond(db, org, ref, body.decision, body.reason)


@router.post("/requests/{ref}/fulfill", summary="Mark an accepted request as delivered (or partially delivered)")
def fulfill(ref: str, body: FulfillIn, org: Organization = Depends(get_org), db: Session = Depends(get_db)):
    return svc.fulfill(db, org, ref, body)


@router.post("/resources", status_code=201)
def create_resource(body: ResourceIn, org: Organization = Depends(get_org), db: Session = Depends(get_db)):
    return svc.create_resource(db, org, body)


@router.post("/resources/{ref}/adjust")
def adjust_resource(ref: str, body: AdjustIn, org: Organization = Depends(get_org), db: Session = Depends(get_db)):
    return svc.adjust_resource(db, org, ref, body)


@router.put("/profile")
def update_profile(body: OrgProfileIn, org: Organization = Depends(get_org), db: Session = Depends(get_db)):
    return svc.update_profile(db, org, body)
