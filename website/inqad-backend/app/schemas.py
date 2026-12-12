"""Pydantic request/response models (Pydantic v2)."""
import re
import uuid
from datetime import date, datetime
from typing import Any, Dict, List, Literal, Optional

from pydantic import AfterValidator, BaseModel, ConfigDict, EmailStr, Field, field_validator, model_validator
from typing_extensions import Annotated

from .utils import normalize_phone


class Base(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


def _phone(v: Optional[str]) -> Optional[str]:
    if v in (None, ""):
        return None
    try:
        return normalize_phone(v)
    except ValueError:
        raise ValueError("invalid phone number")


def _phone_required(v: str) -> str:
    out = _phone(v)
    if not out:
        raise ValueError("phone number required")
    return out


Phone = Annotated[str, AfterValidator(_phone_required)]
OptPhone = Annotated[Optional[str], AfterValidator(_phone)]


def _check_pair(self):
    if (self.latitude is None) != (self.longitude is None):
        raise ValueError("latitude and longitude must be provided together")
    return self


# ------------------------------------------------------------------ auth
class LoginIn(Base):
    email: Optional[EmailStr] = None
    phone: OptPhone = None
    password: str = Field(min_length=1, max_length=200)
    remember: bool = False
    role: Optional[Literal["association", "apc", "individual", "organization", "admin"]] = None
    client: Optional[Literal["web", "mobile"]] = None


class OtpRequestIn(Base):
    phone: Phone
    # mobile = passwordless phone sign-in used by the INQAD app (signs in, or creates the beneficiary account on first use)
    purpose: Literal["register", "login", "password_reset", "mobile"]


class OtpVerifyIn(OtpRequestIn):
    code: str = Field(pattern=r"^\d{6}$")


class RegisterIndividualIn(Base):
    phone: Phone
    password: str = Field(min_length=10, max_length=200)
    full_name: str = Field(min_length=2, max_length=120)
    email: Optional[EmailStr] = None
    verification_token: str


class PasswordResetRequestIn(Base):
    email: EmailStr


class PasswordResetConfirmIn(Base):
    new_password: str = Field(min_length=10, max_length=200)
    token: Optional[str] = None  # emailed link token
    phone: OptPhone = None  # or phone + SMS code
    code: Optional[str] = Field(default=None, pattern=r"^\d{6}$")


class RefreshIn(Base):
    refresh_token: Optional[str] = None


class ChangePasswordIn(Base):
    current_password: str
    new_password: str = Field(min_length=10, max_length=200)


class UserOut(BaseModel):
    id: uuid.UUID
    role: str
    email: Optional[str] = None
    phone: Optional[str] = None
    phone_verified: bool
    full_name: Optional[str] = None


class TokenOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserOut


# ------------------------------------------------------------------ profile
class ProfileIn(Base):
    full_name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    birth_date: Optional[date] = None
    gender: Optional[Literal["male", "female"]] = None
    address: Optional[str] = Field(default=None, max_length=255)
    wilaya: Optional[str] = Field(default=None, max_length=80)
    commune: Optional[str] = Field(default=None, max_length=80)
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    language: Optional[Literal["ar", "fr", "en"]] = None
    family_count: Optional[int] = Field(default=None, ge=0, le=100)
    household: Optional[str] = Field(default=None, max_length=255)
    base_version: Optional[int] = Field(default=None, ge=1)

    @field_validator("birth_date")
    @classmethod
    def _bd(cls, v):
        if v and (v > date.today() or v.year < 1900):
            raise ValueError("invalid birth date")
        return v


# ------------------------------------------------------------------ family / contacts
class FamilyIn(Base):
    id: Optional[uuid.UUID] = None
    full_name: str = Field(min_length=2, max_length=120)
    relationship: str = Field(min_length=2, max_length=40)
    birth_date: Optional[date] = None
    gender: Optional[Literal["male", "female"]] = None
    phone: OptPhone = None
    notes: Optional[str] = Field(default=None, max_length=500)
    base_version: Optional[int] = Field(default=None, ge=1)

    @field_validator("birth_date")
    @classmethod
    def _bd(cls, v):
        if v and (v > date.today() or v.year < 1900):
            raise ValueError("invalid birth date")
        return v


class FamilyPatch(Base):
    full_name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    relationship: Optional[str] = Field(default=None, min_length=2, max_length=40)
    birth_date: Optional[date] = None
    gender: Optional[Literal["male", "female"]] = None
    phone: OptPhone = None
    notes: Optional[str] = Field(default=None, max_length=500)
    base_version: Optional[int] = Field(default=None, ge=1)


class ContactIn(Base):
    id: Optional[uuid.UUID] = None
    name: str = Field(min_length=2, max_length=120)
    phone: Phone
    relationship: Optional[str] = Field(default=None, max_length=40)
    is_primary: bool = False
    base_version: Optional[int] = Field(default=None, ge=1)


class ContactPatch(Base):
    name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    phone: OptPhone = None
    relationship: Optional[str] = Field(default=None, max_length=40)
    is_primary: Optional[bool] = None
    base_version: Optional[int] = Field(default=None, ge=1)


# ------------------------------------------------------------------ medical
class MedicalIn(Base):
    blood_type: Optional[Literal["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"]] = None
    allergies: List[str] = Field(default_factory=list, max_length=50)
    conditions: List[str] = Field(default_factory=list, max_length=50)
    medications: List[str] = Field(default_factory=list, max_length=50)
    disabilities: List[str] = Field(default_factory=list, max_length=20)
    doctor_name: Optional[str] = Field(default=None, max_length=120)
    doctor_phone: OptPhone = None
    emergency_notes: Optional[str] = Field(default=None, max_length=1000)
    base_version: Optional[int] = Field(default=None, ge=1)

    @field_validator("allergies", "conditions", "medications", "disabilities")
    @classmethod
    def _items(cls, v):
        for i in v:
            if not isinstance(i, str) or not i.strip() or len(i) > 120:
                raise ValueError("entries must be non-empty strings up to 120 characters")
        return [i.strip() for i in v]


# ------------------------------------------------------------------ aid requests / SOS / calls
Need = Literal["medical", "water", "food", "shelter"]


class AidRequestIn(Base):
    id: Optional[uuid.UUID] = None
    category: str = Field(min_length=2, max_length=80)
    items: str = Field(min_length=2, max_length=300)
    description: Optional[str] = Field(default=None, max_length=2000)
    people: int = Field(default=1, ge=1, le=100)
    area: Optional[str] = Field(default=None, max_length=80)
    priority: Literal["urgent", "high", "standard"] = "standard"
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)

    pair_check = model_validator(mode="after")(_check_pair)


class OnlineSosIn(Base):
    id: Optional[uuid.UUID] = None
    type: Literal["sos", "aidRequest"] = "sos"
    severity: Literal["low", "medium", "high", "critical"] = "critical"
    needs: List[Need] = Field(default_factory=list, max_length=4)
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    message: Optional[str] = Field(default=None, max_length=500)
    created_at: Optional[datetime] = None

    pair_check = model_validator(mode="after")(_check_pair)


class MeshIngestIn(Base):
    messages: List[Dict[str, Any]] = Field(min_length=1, max_length=50)


class SosDetailsIn(Base):
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    needs: List[Need] = Field(default_factory=list, max_length=4)
    receipt: Optional[str] = None


class DeviceIn(Base):
    public_key: str = Field(min_length=40, max_length=64)  # EncryptionService.deviceId()
    signature: str  # Ed25519 signature of "INQAD-DEVICE:<user id>" with the device key
    name: Optional[str] = Field(default=None, max_length=80)
    platform: Optional[Literal["android", "ios"]] = None


class EmergencyCallIn(Base):
    id: Optional[uuid.UUID] = None
    service: Literal["Civil Protection", "Police", "Municipality", "Ambulance", "Fire Brigade", "Gendarmerie"]
    location: Optional[str] = Field(default=None, max_length=160)
    latitude: Optional[float] = Field(default=None, ge=-90, le=90)
    longitude: Optional[float] = Field(default=None, ge=-180, le=180)
    called_at: Optional[datetime] = None


# ------------------------------------------------------------------ sync
class SyncOp(Base):
    op_id: str = Field(min_length=8, max_length=64, pattern=r"^[A-Za-z0-9_-]+$")
    entity: Literal["profile", "family_member", "contact", "medical", "aid_request", "emergency_call", "sos"]
    action: Literal["create", "update", "delete", "upsert"]
    entity_id: Optional[str] = Field(default=None, max_length=36)
    base_version: Optional[int] = Field(default=None, ge=1)
    force: bool = False  # client_wins: apply even when base_version is stale
    data: Dict[str, Any] = Field(default_factory=dict)
    client_time: Optional[datetime] = None


class SyncPushIn(Base):
    device_id: Optional[str] = Field(default=None, max_length=64)
    operations: List[SyncOp] = Field(min_length=1, max_length=100)


# ------------------------------------------------------------------ organization
class OrgProfileIn(Base):
    name: str = Field(min_length=3, max_length=200)
    president: str = Field(min_length=3, max_length=120)
    phone: str
    email: EmailStr
    address: str = Field(min_length=5, max_length=255)

    @field_validator("phone")
    @classmethod
    def _ph(cls, v):
        d = re.sub(r"\D", "", v)
        if not re.fullmatch(r"\+?[\d\s().-]+", v.strip()) or not 8 <= len(d) <= 15:
            raise ValueError("invalid phone number")
        return v


class ResourceIn(Base):
    name: str = Field(min_length=2, max_length=160)
    category: str = Field(min_length=2, max_length=60)
    status: Literal["in", "low", "out"] = "in"
    quantity: int = Field(ge=0, le=10_000_000)
    unit: Optional[str] = Field(default=None, max_length=30)
    depot: str = Field(min_length=2, max_length=160)
    expiry: Optional[date] = None
    notes: Optional[str] = Field(default=None, max_length=500)


class AdjustIn(Base):
    delta: int = Field(ge=-1_000_000, le=1_000_000)


class RespondIn(Base):
    decision: Literal["accept", "decline"]
    reason: Optional[str] = Field(default=None, max_length=200)


class FulfillIn(Base):
    delivered_units: int = Field(default=0, ge=0)
    partial: bool = False


# ------------------------------------------------------------------ admin
class AssignIn(Base):
    organizationId: str


class BeneficiaryStatusIn(Base):
    status: Literal["verified", "pending"]


class RequestStatusIn(Base):
    status: Literal["new", "review", "accepted", "fulfilled", "declined"]


class VerificationDecisionIn(Base):
    decision: Literal["approve", "reject"]
    note: Optional[str] = Field(default=None, max_length=1000)


class OrgStatusIn(Base):
    status: Literal["active", "suspended", "rejected"]
    note: Optional[str] = Field(default=None, max_length=1000)


class StaffIn(Base):
    full_name: str = Field(min_length=3, max_length=120)
    email: EmailStr
    role: str = Field(min_length=2, max_length=60)
    password: str = Field(min_length=10, max_length=200)


class AdminSettingsIn(Base):
    name: str = Field(min_length=3, max_length=160)
    address: str = Field(min_length=3, max_length=255)
    language: Literal["ar", "fr", "en"]


class NewsIn(Base):
    title: str = Field(min_length=3, max_length=200)
    description: str = Field(default="", max_length=4000)
    category: str = Field(min_length=3, max_length=30)
    image: Optional[str] = Field(default=None, max_length=500)
    source: Optional[str] = Field(default=None, max_length=160)
    url: Optional[str] = Field(default=None, max_length=500, pattern=r"^https?://")
    published_at: Optional[datetime] = None


# ------------------------------------------------------------------ response models (documented in OpenAPI)
class Out(BaseModel):
    model_config = ConfigDict(from_attributes=True)


class ProfileOut(Out):
    ref: str
    full_name: Optional[str] = None
    phone: Optional[str] = None
    email: Optional[str] = None
    birth_date: Optional[date] = None
    gender: Optional[str] = None
    address: Optional[str] = None
    wilaya: Optional[str] = None
    commune: Optional[str] = None
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    language: str
    family_count: Optional[int] = None
    household: Optional[str] = None
    verification_status: str
    version: int
    updated_at: datetime


class FamilyOut(Out):
    id: uuid.UUID
    full_name: str
    relationship: str
    birth_date: Optional[date] = None
    gender: Optional[str] = None
    phone: Optional[str] = None
    notes: Optional[str] = None
    version: int
    deleted: bool = False
    updated_at: datetime


class ContactOut(Out):
    id: uuid.UUID
    name: str
    phone: str
    relationship: Optional[str] = None
    is_primary: bool
    version: int
    deleted: bool = False
    updated_at: datetime


class MedicalOut(Out):
    subject: str  # "self" or family member id
    exists: bool
    blood_type: Optional[str] = None
    allergies: List[str] = []
    conditions: List[str] = []
    medications: List[str] = []
    disabilities: List[str] = []
    doctor_name: Optional[str] = None
    doctor_phone: Optional[str] = None
    emergency_notes: Optional[str] = None
    version: int
    updated_at: Optional[datetime] = None


class AidRequestOut(Out):
    id: uuid.UUID
    ref: str
    category: str
    items: str
    description: Optional[str] = None
    people: int
    area: Optional[str] = None
    priority: str
    status: str
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    version: int
    created_at: datetime
    updated_at: datetime


class SosOut(Out):
    id: uuid.UUID
    ref: str
    channel: str
    type: str
    severity: str
    status: str
    needs: List[str] = []
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    received_at: datetime


class EmergencyCallOut(Out):
    id: uuid.UUID
    ref: str
    service: str
    location: Optional[str] = None
    called_at: datetime
    version: int
