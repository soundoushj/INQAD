"""SQLAlchemy models. Alembic migration 0001 mirrors this file (tests/test_migrations.py checks drift)."""
import uuid
from datetime import date, datetime
from typing import Any, Dict, List, Optional

from sqlalchemy import (JSON, Boolean, Date, DateTime, Float, ForeignKey, Index, Integer, LargeBinary, String, Text,
                        UniqueConstraint, Uuid)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from .database import Base
from .utils import utcnow

JSONType = JSON().with_variant(JSONB(), "postgresql")
Pk = lambda: mapped_column(Uuid, primary_key=True, default=uuid.uuid4)  # noqa: E731
Created = lambda: mapped_column(DateTime(timezone=True), default=utcnow, nullable=False)  # noqa: E731
Updated = lambda: mapped_column(DateTime(timezone=True), default=utcnow, onupdate=utcnow, nullable=False, index=True)  # noqa: E731


class Apc(Base):
    """Municipality (APC). Admin accounts and beneficiaries are scoped to one."""
    __tablename__ = "apcs"
    id: Mapped[uuid.UUID] = Pk()
    name: Mapped[str] = mapped_column(String(160), nullable=False)
    wilaya: Mapped[str] = mapped_column(String(80), nullable=False)
    commune: Mapped[str] = mapped_column(String(80), nullable=False)
    address: Mapped[Optional[str]] = mapped_column(String(255))
    language: Mapped[str] = mapped_column(String(2), default="en", nullable=False)
    center_lat: Mapped[Optional[float]] = mapped_column(Float)
    center_lng: Mapped[Optional[float]] = mapped_column(Float)
    created_at: Mapped[datetime] = Created()
    __table_args__ = (UniqueConstraint("wilaya", "commune", name="uq_apc_area"),)


class User(Base):
    __tablename__ = "users"
    id: Mapped[uuid.UUID] = Pk()
    role: Mapped[str] = mapped_column(String(16), nullable=False, index=True)  # individual|organization|admin
    email: Mapped[Optional[str]] = mapped_column(String(254), unique=True)
    phone: Mapped[Optional[str]] = mapped_column(String(20), unique=True)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    phone_verified: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    email_verified: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    failed_logins: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    locked_until: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))
    last_login_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = Created()
    updated_at: Mapped[datetime] = Updated()
    # admin-only
    apc_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("apcs.id"), index=True)
    full_name: Mapped[Optional[str]] = mapped_column(String(120))  # display name for admins/org owners
    staff_role: Mapped[Optional[str]] = mapped_column(String(60))
    is_apc_owner: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)


class AuthSession(Base):
    """One row per login. Refresh tokens are stored hashed; revoking the row kills access tokens too."""
    __tablename__ = "auth_sessions"
    id: Mapped[uuid.UUID] = Pk()
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    refresh_hash: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    prev_refresh_hash: Mapped[Optional[str]] = mapped_column(String(64))
    client: Mapped[str] = mapped_column(String(8), default="mobile", nullable=False)  # web|mobile
    user_agent: Mapped[Optional[str]] = mapped_column(String(255))
    created_at: Mapped[datetime] = Created()
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    revoked_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))


class OtpCode(Base):
    __tablename__ = "otp_codes"
    id: Mapped[uuid.UUID] = Pk()
    phone: Mapped[str] = mapped_column(String(20), nullable=False, index=True)
    purpose: Mapped[str] = mapped_column(String(20), nullable=False)  # register|login|password_reset
    code_hash: Mapped[str] = mapped_column(String(64), nullable=False)
    attempts: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    created_at: Mapped[datetime] = Created()
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    consumed_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))


class ResetToken(Base):
    __tablename__ = "reset_tokens"
    id: Mapped[uuid.UUID] = Pk()
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    token_hash: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    created_at: Mapped[datetime] = Created()
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))


class Profile(Base):
    """Non-medical personal data. Medical data lives in MedicalRecord only."""
    __tablename__ = "profiles"
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    full_name: Mapped[Optional[str]] = mapped_column(String(120))
    birth_date: Mapped[Optional[date]] = mapped_column(Date)
    gender: Mapped[Optional[str]] = mapped_column(String(16))
    address: Mapped[Optional[str]] = mapped_column(String(255))
    wilaya: Mapped[Optional[str]] = mapped_column(String(80))
    commune: Mapped[Optional[str]] = mapped_column(String(80))
    latitude: Mapped[Optional[float]] = mapped_column(Float)
    longitude: Mapped[Optional[float]] = mapped_column(Float)
    language: Mapped[str] = mapped_column(String(2), default="ar", nullable=False)
    # Entered manually by the user; deliberately NOT derived from family_members.
    family_count: Mapped[Optional[int]] = mapped_column(Integer)
    household: Mapped[Optional[str]] = mapped_column(String(255))
    apc_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("apcs.id"), index=True)
    ref: Mapped[str] = mapped_column(String(16), unique=True, nullable=False)  # BEN-XXXXXXXX
    verification_status: Mapped[str] = mapped_column(String(12), default="pending", nullable=False)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    created_at: Mapped[datetime] = Created()
    updated_at: Mapped[datetime] = Updated()


class _Owned:
    """Columns shared by user-owned, syncable rows (soft delete keeps tombstones for sync)."""
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    deleted_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = Created()
    updated_at: Mapped[datetime] = Updated()


class FamilyMember(Base, _Owned):
    __tablename__ = "family_members"
    id: Mapped[uuid.UUID] = Pk()  # client may supply it (offline create)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    full_name: Mapped[str] = mapped_column(String(120), nullable=False)
    relationship_: Mapped[str] = mapped_column("relationship", String(40), nullable=False)
    birth_date: Mapped[Optional[date]] = mapped_column(Date)
    gender: Mapped[Optional[str]] = mapped_column(String(16))
    phone: Mapped[Optional[str]] = mapped_column(String(20))
    notes: Mapped[Optional[str]] = mapped_column(String(500))
    __table_args__ = (Index("ix_family_user_updated", "user_id", "updated_at"),)


class Contact(Base, _Owned):
    __tablename__ = "contacts"
    id: Mapped[uuid.UUID] = Pk()
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    phone: Mapped[str] = mapped_column(String(20), nullable=False)
    relationship_: Mapped[Optional[str]] = mapped_column("relationship", String(40))
    is_primary: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    __table_args__ = (Index("ix_contacts_user_updated", "user_id", "updated_at"),
                      Index("ix_contacts_user_phone", "user_id", "phone"))


class MedicalRecord(Base):
    """Encrypted at rest (Fernet). subject_key = 'self' or the family member's UUID string."""
    __tablename__ = "medical_records"
    id: Mapped[uuid.UUID] = Pk()
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    subject_key: Mapped[str] = mapped_column(String(36), nullable=False)
    data_encrypted: Mapped[str] = mapped_column(Text, nullable=False)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    created_at: Mapped[datetime] = Created()
    updated_at: Mapped[datetime] = Updated()
    __table_args__ = (UniqueConstraint("user_id", "subject_key", name="uq_medical_subject"),)


class Device(Base):
    """Links a phone's mesh signing key (EncryptionService.deviceId) to a user."""
    __tablename__ = "devices"
    id: Mapped[uuid.UUID] = Pk()
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False)
    public_key: Mapped[str] = mapped_column(String(64), unique=True, nullable=False)
    name: Mapped[Optional[str]] = mapped_column(String(80))
    platform: Mapped[Optional[str]] = mapped_column(String(16))
    created_at: Mapped[datetime] = Created()
    last_seen_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))


class Organization(Base):
    __tablename__ = "organizations"
    id: Mapped[uuid.UUID] = Pk()
    ref: Mapped[str] = mapped_column(String(16), unique=True, nullable=False)  # ORG-XXXXXXXX (VER- uses same suffix)
    owner_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), unique=True, nullable=False)
    apc_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("apcs.id"), index=True)
    name: Mapped[str] = mapped_column(String(200), nullable=False)
    reg_number: Mapped[str] = mapped_column(String(60), unique=True, nullable=False)
    type: Mapped[str] = mapped_column(String(20), nullable=False)
    reg_date: Mapped[date] = mapped_column(Date, nullable=False)
    activity: Mapped[str] = mapped_column(String(200), nullable=False)
    address: Mapped[str] = mapped_column(String(255), nullable=False)
    wilaya: Mapped[str] = mapped_column(String(80), nullable=False)
    commune: Mapped[str] = mapped_column(String(80), nullable=False)
    president: Mapped[str] = mapped_column(String(120), nullable=False)
    legal_rep: Mapped[str] = mapped_column(String(120), nullable=False)
    email: Mapped[str] = mapped_column(String(254), nullable=False)
    phone: Mapped[str] = mapped_column(String(24), nullable=False)
    status: Mapped[str] = mapped_column(String(12), default="pending", nullable=False, index=True)
    decision_note: Mapped[Optional[str]] = mapped_column(Text)
    decided_by: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("users.id"))
    decided_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = Created()
    updated_at: Mapped[datetime] = Updated()
    documents: Mapped[List["OrganizationDocument"]] = relationship(back_populates="organization", cascade="all, delete-orphan")


class OrganizationDocument(Base):
    __tablename__ = "organization_documents"
    id: Mapped[uuid.UUID] = Pk()
    organization_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("organizations.id", ondelete="CASCADE"), index=True, nullable=False)
    kind: Mapped[str] = mapped_column(String(30), nullable=False)
    filename: Mapped[str] = mapped_column(String(255), nullable=False)
    content_type: Mapped[str] = mapped_column(String(60), nullable=False)
    size: Mapped[int] = mapped_column(Integer, nullable=False)
    sha256: Mapped[str] = mapped_column(String(64), nullable=False)
    content: Mapped[Optional[bytes]] = mapped_column(LargeBinary)
    storage_path: Mapped[Optional[str]] = mapped_column(String(255))
    status: Mapped[str] = mapped_column(String(10), default="pending", nullable=False)
    created_at: Mapped[datetime] = Created()
    organization: Mapped[Organization] = relationship(back_populates="documents")
    __table_args__ = (UniqueConstraint("organization_id", "kind", name="uq_org_doc_kind"),)


class ResourceItem(Base):
    __tablename__ = "resource_items"
    id: Mapped[uuid.UUID] = Pk()
    ref: Mapped[str] = mapped_column(String(16), unique=True, nullable=False)  # RES-XXXXXXXX
    organization_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("organizations.id", ondelete="CASCADE"), index=True, nullable=False)
    name: Mapped[str] = mapped_column(String(160), nullable=False)
    category: Mapped[str] = mapped_column(String(60), nullable=False)
    unit_type: Mapped[Optional[str]] = mapped_column(String(30))
    depot: Mapped[str] = mapped_column(String(160), nullable=False)
    units: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    allocated: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    status: Mapped[str] = mapped_column(String(4), default="in", nullable=False)  # in|low|out
    expiry: Mapped[Optional[date]] = mapped_column(Date)
    notes: Mapped[Optional[str]] = mapped_column(String(500))
    created_at: Mapped[datetime] = Created()
    updated_at: Mapped[datetime] = Updated()


class AidRequest(Base):
    __tablename__ = "aid_requests"
    id: Mapped[uuid.UUID] = Pk()  # client may supply it (offline create)
    ref: Mapped[str] = mapped_column(String(16), unique=True, nullable=False)  # REQ-XXXXXXXX
    user_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), index=True)
    apc_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("apcs.id"), index=True)
    sos_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("sos_alerts.id", ondelete="SET NULL"))
    category: Mapped[str] = mapped_column(String(80), nullable=False)
    items: Mapped[str] = mapped_column(String(300), nullable=False)
    description: Mapped[Optional[str]] = mapped_column(Text)
    people: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    area: Mapped[Optional[str]] = mapped_column(String(80))
    phone: Mapped[Optional[str]] = mapped_column(String(24))
    latitude: Mapped[Optional[float]] = mapped_column(Float)
    longitude: Mapped[Optional[float]] = mapped_column(Float)
    priority: Mapped[str] = mapped_column(String(10), default="standard", nullable=False)
    status: Mapped[str] = mapped_column(String(12), default="new", nullable=False, index=True)
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    created_at: Mapped[datetime] = Created()
    updated_at: Mapped[datetime] = Updated()
    __table_args__ = (Index("ix_aid_apc_status", "apc_id", "status"),)


class Assignment(Base):
    """A donation request sent by an APC to an organization (website ref DON-...)."""
    __tablename__ = "assignments"
    id: Mapped[uuid.UUID] = Pk()
    ref: Mapped[str] = mapped_column(String(16), unique=True, nullable=False)
    request_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("aid_requests.id", ondelete="CASCADE"), index=True, nullable=False)
    organization_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("organizations.id", ondelete="CASCADE"), index=True, nullable=False)
    status: Mapped[str] = mapped_column(String(10), default="awaiting", nullable=False)  # awaiting|accepted|declined|delivered|partial
    reason: Mapped[Optional[str]] = mapped_column(String(200))
    delivered_units: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    sent_at: Mapped[datetime] = Created()
    responded_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))
    updated_at: Mapped[datetime] = Updated()
    __table_args__ = (UniqueConstraint("request_id", "organization_id", name="uq_assignment_once"),)


class SosAlert(Base):
    """SOS / aid message. id = the message UUID created on the phone (idempotency key)."""
    __tablename__ = "sos_alerts"
    id: Mapped[uuid.UUID] = Pk()
    ref: Mapped[str] = mapped_column(String(16), unique=True, nullable=False)  # SOS-XXXXXXXX
    channel: Mapped[str] = mapped_column(String(8), nullable=False)  # mesh|online
    sender_key: Mapped[Optional[str]] = mapped_column(String(64), index=True)
    user_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), index=True)
    uploaded_by: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
    apc_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("apcs.id"), index=True)
    type: Mapped[str] = mapped_column(String(10), nullable=False)  # sos|aidRequest
    severity: Mapped[str] = mapped_column(String(10), nullable=False)
    needs: Mapped[Optional[List[str]]] = mapped_column(JSONType)
    latitude: Mapped[Optional[float]] = mapped_column(Float)
    longitude: Mapped[Optional[float]] = mapped_column(Float)
    message: Mapped[Optional[str]] = mapped_column(String(500))
    place: Mapped[Optional[str]] = mapped_column(String(160))
    sealed: Mapped[Optional[str]] = mapped_column(Text)
    signature: Mapped[Optional[str]] = mapped_column(String(100))
    hop_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    device_created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    received_at: Mapped[datetime] = Created()
    status: Mapped[str] = mapped_column(String(12), default="active", nullable=False, index=True)  # active|converted|resolved
    delivery_receipt: Mapped[Optional[str]] = mapped_column(String(100))
    details_at: Mapped[Optional[datetime]] = mapped_column(DateTime(timezone=True))
    updated_at: Mapped[datetime] = Updated()
    __table_args__ = (Index("ix_sos_apc_received", "apc_id", "received_at"),)


class EmergencyCall(Base):
    __tablename__ = "emergency_calls"
    id: Mapped[uuid.UUID] = Pk()  # client may supply it
    ref: Mapped[str] = mapped_column(String(16), unique=True, nullable=False)  # CALL-XXXXXXXX
    user_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), index=True)
    apc_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("apcs.id"), index=True)
    service: Mapped[str] = mapped_column(String(40), nullable=False)
    location: Mapped[Optional[str]] = mapped_column(String(160))
    latitude: Mapped[Optional[float]] = mapped_column(Float)
    longitude: Mapped[Optional[float]] = mapped_column(Float)
    called_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, index=True)
    created_at: Mapped[datetime] = Created()
    version: Mapped[int] = mapped_column(Integer, default=1, nullable=False)


class SyncOperation(Base):
    """Idempotency ledger for offline queue replay: one row per (user, client op id)."""
    __tablename__ = "sync_operations"
    id: Mapped[uuid.UUID] = Pk()
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False)
    op_id: Mapped[str] = mapped_column(String(64), nullable=False)
    entity: Mapped[str] = mapped_column(String(24), nullable=False)
    action: Mapped[str] = mapped_column(String(10), nullable=False)
    status: Mapped[str] = mapped_column(String(10), nullable=False)
    result: Mapped[Optional[Dict[str, Any]]] = mapped_column(JSONType)
    device_id: Mapped[Optional[str]] = mapped_column(String(64))
    created_at: Mapped[datetime] = Created()
    __table_args__ = (UniqueConstraint("user_id", "op_id", name="uq_sync_user_op"),)


class AuditLog(Base):
    __tablename__ = "audit_logs"
    id: Mapped[uuid.UUID] = Pk()
    actor_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), index=True)
    apc_id: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("apcs.id"), index=True)
    action: Mapped[str] = mapped_column(String(200), nullable=False)
    record: Mapped[Optional[str]] = mapped_column(String(40))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False, index=True)


class NewsArticle(Base):
    __tablename__ = "news_articles"
    id: Mapped[uuid.UUID] = Pk()
    title: Mapped[str] = mapped_column(String(200), nullable=False)
    description: Mapped[str] = mapped_column(Text, default="", nullable=False)
    category: Mapped[str] = mapped_column(String(30), nullable=False)
    image: Mapped[Optional[str]] = mapped_column(String(500))
    source: Mapped[Optional[str]] = mapped_column(String(160))
    url: Mapped[Optional[str]] = mapped_column(String(500))
    published_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, nullable=False, index=True)
    created_by: Mapped[Optional[uuid.UUID]] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
