"""Operations CLI:  python -m app.cli create-admin ...
                    python -m app.cli seed-demo     (judge/test accounts, local SQLite only)."""
import argparse
import getpass
import sys

from sqlalchemy import func

from .database import SessionLocal
from .models import AidRequest, Apc, EmergencyCall, Profile, SosAlert, User
from .security import hash_password, password_problems
from .utils import norm_place, utcnow


def claim_unassigned(db, apc: Apc) -> int:
    """Beneficiaries who registered before their APC existed (apc_id NULL) and their open records join the new APC."""
    w, c = norm_place(apc.wilaya), norm_place(apc.commune)
    profiles = [p for p in db.query(Profile).filter(Profile.apc_id.is_(None)) if norm_place(p.wilaya) == w and norm_place(p.commune) == c]
    ids = [p.user_id for p in profiles]
    for p in profiles:
        p.apc_id = apc.id
    if ids:
        for model in (AidRequest, SosAlert, EmergencyCall):
            db.query(model).filter(model.user_id.in_(ids), model.apc_id.is_(None)).update({model.apc_id: apc.id}, synchronize_session=False)
    return len(profiles)


def create_admin(a) -> int:
    pw = a.password or getpass.getpass("Password: ")
    problems = password_problems(pw)
    if problems:
        print("Weak password: " + "; ".join(problems))
        return 1
    db = SessionLocal()
    try:
        if db.query(User).filter(func.lower(User.email) == a.email.lower()).first():
            print("An account with this email exists.")
            return 1
        apc = None
        if a.apc_name:
            apc = next((x for x in db.query(Apc) if norm_place(x.wilaya) == norm_place(a.wilaya)
                        and norm_place(x.commune) == norm_place(a.commune)), None)
            if apc is None:
                apc = Apc(name=a.apc_name, wilaya=a.wilaya, commune=a.commune, address=a.address)
                db.add(apc)
                db.flush()
                claimed = claim_unassigned(db, apc)
                if claimed:
                    print(f"Attached {claimed} existing beneficiary profile(s) of {a.commune} to this APC.")
        db.add(User(role="admin", email=a.email.lower(), password_hash=hash_password(pw), full_name=a.name, staff_role=a.staff_role,
                    apc_id=apc.id if apc else None, is_apc_owner=True, email_verified=True))
        db.commit()
        print(f"Admin created ({'APC ' + apc.name if apc else 'national scope'}).")
        return 0
    finally:
        db.close()


DEMO_PASSWORD = "Inqad@Demo2026"
DEMO_PLACE = {"wilaya": "Béjaïa", "commune": "Béjaïa"}
# Smallest file the upload check accepts as a PDF (magic bytes), for the 5 required documents.
DEMO_PDF = b"%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n"


def _demo_association(db, email: str, name: str, reg: str):
    from .models import Organization
    from .services.org import register_association
    user = db.query(User).filter(func.lower(User.email) == email).first()
    if user is not None:
        return db.query(Organization).filter(Organization.owner_id == user.id).one()
    from .services import storage
    return register_association(db, {
        "name": name, "regNumber": reg, "type": "Communal", "regDate": "2019-03-14",
        "activity": "Food aid, shelter and first aid", "address": "12 Rue de la Liberté, Béjaïa",
        **DEMO_PLACE, "president": "Yacine Haddad", "legalRep": "Yacine Haddad",
        "officialEmail": email, "phone": "034 21 00 00", "accountEmail": email, "password": DEMO_PASSWORD,
    }, {k: (f"{k}.pdf", DEMO_PDF) for k in storage.DOC_KINDS})


def seed_demo(a) -> int:
    """Test accounts for every role, created through the real registration/approval code. Idempotent."""
    from .config import get_settings
    from .services.admin import decide_verification
    from .services.auth import mobile_sign_in, resolve_apc
    from .services.org import ver_ref
    from .utils import normalize_phone
    url = get_settings().db_url
    if not url.startswith("sqlite") and not a.allow_remote:
        print("Refusing: seed-demo creates accounts with public passwords. DATABASE_URL is not SQLite;"
              " pass --allow-remote only for a throwaway test database.")
        return 1
    db = SessionLocal()
    try:
        apc = next((x for x in db.query(Apc) if norm_place(x.wilaya) == norm_place(DEMO_PLACE["wilaya"])
                    and norm_place(x.commune) == norm_place(DEMO_PLACE["commune"])), None)
        if apc is None:
            apc = Apc(name="APC Béjaïa", address="Place du 1er Novembre, Béjaïa", center_lat=36.7509, center_lng=5.0567, **DEMO_PLACE)
            db.add(apc)
            db.flush()
        for email, name, apc_id, staff in (("national.admin@demo.inqad.dz", "Nadia Ferhat", None, "National Administrator"),
                                           ("apc.admin@demo.inqad.dz", "Karim Mansouri", apc.id, "Municipality Admin")):
            if not db.query(User).filter(func.lower(User.email) == email).first():
                db.add(User(role="admin", email=email, password_hash=hash_password(DEMO_PASSWORD), full_name=name,
                            staff_role=staff, apc_id=apc_id, is_apc_owner=apc_id is not None, email_verified=True))
        db.commit()
        admin = db.query(User).filter(User.email == "apc.admin@demo.inqad.dz").one()

        active = _demo_association(db, "association@demo.inqad.dz", "Croissant Solidaire Béjaïa", "ASSO-06-2019-0142")
        if active.status == "pending":
            decide_verification(db, admin, ver_ref(active), "approve", None)
        _demo_association(db, "association.pending@demo.inqad.dz", "Les Mains Tendues", "ASSO-06-2021-0377")

        user, _ = mobile_sign_in(db, normalize_phone("0555000001"))
        prof = db.get(Profile, user.id)
        if not prof.full_name:
            prof.full_name, prof.gender, prof.family_count = "Amina Benali", "female", 4
            prof.wilaya, prof.commune = DEMO_PLACE["wilaya"], DEMO_PLACE["commune"]
            prof.address, prof.latitude, prof.longitude = "Cité 1000 logements, Béjaïa", 36.7525, 5.0643
            prof.apc_id = resolve_apc(db, prof.wilaya, prof.commune)
        db.commit()
        print("Demo accounts ready (password for email accounts: %s):" % DEMO_PASSWORD)
        print("  national admin   national.admin@demo.inqad.dz")
        print("  APC admin        apc.admin@demo.inqad.dz        (APC Béjaïa)")
        print("  association      association@demo.inqad.dz      (approved)")
        print("  association      association.pending@demo.inqad.dz (waiting for approval)")
        print("  beneficiary      0555 00 00 01 (mobile app, SMS code printed in the API console)")
        return 0
    finally:
        db.close()


def main() -> int:
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("create-admin")
    c.add_argument("--email", required=True)
    c.add_argument("--name", required=True)
    c.add_argument("--password")
    c.add_argument("--staff-role", default="Municipality Admin")
    c.add_argument("--apc-name", help="omit for a national administrator")
    c.add_argument("--wilaya", default="")
    c.add_argument("--commune", default="")
    c.add_argument("--address", default=None)
    d = sub.add_parser("seed-demo", help="test accounts for every role (local SQLite only)")
    d.add_argument("--allow-remote", action="store_true", help="also allow a non-SQLite (throwaway) database")
    a = p.parse_args()
    if a.cmd == "seed-demo":
        return seed_demo(a)
    if a.cmd == "create-admin":
        if a.apc_name and not (a.wilaya and a.commune):
            print("--wilaya and --commune are required with --apc-name")
            return 1
        return create_admin(a)
    return 1


if __name__ == "__main__":
    sys.exit(main())
