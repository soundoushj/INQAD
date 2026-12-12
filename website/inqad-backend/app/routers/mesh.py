"""Gateway for the BLE mesh (offline_communication module): sealed messages are uploaded when any phone regains internet."""
import uuid
from typing import Any, Dict

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from ..database import get_db
from ..deps import limiter, require_admin, require_roles
from ..models import User
from ..schemas import MeshIngestIn, SosDetailsIn
from ..services import mesh as mesh_svc, sos as sos_svc

router = APIRouter(prefix="/sos", tags=["Mesh gateway"])


@router.post("/mesh", summary="Upload sealed mesh messages (EmergencyMessage.toJson, verbatim). Per-message status; safe to retry.")
def upload_mesh(body: MeshIngestIn, user: User = Depends(require_roles("individual", "admin")), db: Session = Depends(get_db)):
    limiter.check(f"mesh:{user.id}", 120, 60)
    return {"results": sos_svc.ingest_mesh(db, user, body.messages)}


@router.post("/{sos_id}/details", summary="Rescue phone (admin account) uploads decrypted location/needs")
def upload_details(sos_id: uuid.UUID, body: SosDetailsIn, admin: User = Depends(require_admin), db: Session = Depends(get_db)):
    s = sos_svc.attach_details(db, admin, sos_id, body)
    return sos_svc.sos_out(s)


@router.get("/server-key", summary="Public key to verify the `ack` returned by POST /sos/mesh (null if not configured)")
def server_key() -> Dict[str, Any]:
    return {"public_key": mesh_svc.server_public_key(), "ack_format": "Ed25519 signature (base64) of 'INQAD-ACK <message id>'"}
