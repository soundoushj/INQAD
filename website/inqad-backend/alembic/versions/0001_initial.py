"""initial schema

Revision ID: 0001
Revises:
"""
import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision = "0001"
down_revision = None
branch_labels = None
depends_on = None

JSONType = sa.JSON().with_variant(postgresql.JSONB(), "postgresql")


def pk():
    return sa.Column("id", sa.Uuid(), nullable=False)


def dt(name, nullable=False):
    return sa.Column(name, sa.DateTime(timezone=True), nullable=nullable)


def fk(name, target, nullable=False, ondelete=None):
    return sa.Column(name, sa.Uuid(), sa.ForeignKey(target, ondelete=ondelete), nullable=nullable)


def idx(table, *cols):
    for c in cols:
        op.create_index(op.f(f"ix_{table}_{c}"), table, [c])


def upgrade() -> None:
    op.create_table("apcs", pk(), sa.Column("name", sa.String(160), nullable=False), sa.Column("wilaya", sa.String(80), nullable=False),
                    sa.Column("commune", sa.String(80), nullable=False), sa.Column("address", sa.String(255)),
                    sa.Column("language", sa.String(2), nullable=False), sa.Column("center_lat", sa.Float()), sa.Column("center_lng", sa.Float()),
                    dt("created_at"), sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("wilaya", "commune", name="uq_apc_area"))

    op.create_table("users", pk(), sa.Column("role", sa.String(16), nullable=False), sa.Column("email", sa.String(254)), sa.Column("phone", sa.String(20)),
                    sa.Column("password_hash", sa.String(255), nullable=False), sa.Column("is_active", sa.Boolean(), nullable=False),
                    sa.Column("phone_verified", sa.Boolean(), nullable=False), sa.Column("email_verified", sa.Boolean(), nullable=False),
                    sa.Column("failed_logins", sa.Integer(), nullable=False), dt("locked_until", True), dt("last_login_at", True),
                    dt("created_at"), dt("updated_at"), fk("apc_id", "apcs.id", True), sa.Column("full_name", sa.String(120)),
                    sa.Column("staff_role", sa.String(60)), sa.Column("is_apc_owner", sa.Boolean(), nullable=False),
                    sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("email"), sa.UniqueConstraint("phone"))
    idx("users", "role", "updated_at", "apc_id")

    op.create_table("auth_sessions", pk(), fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("refresh_hash", sa.String(64), nullable=False),
                    sa.Column("prev_refresh_hash", sa.String(64)), sa.Column("client", sa.String(8), nullable=False), sa.Column("user_agent", sa.String(255)),
                    dt("created_at"), dt("expires_at"), dt("revoked_at", True), sa.PrimaryKeyConstraint("id"))
    idx("auth_sessions", "user_id", "refresh_hash")

    op.create_table("otp_codes", pk(), sa.Column("phone", sa.String(20), nullable=False), sa.Column("purpose", sa.String(20), nullable=False),
                    sa.Column("code_hash", sa.String(64), nullable=False), sa.Column("attempts", sa.Integer(), nullable=False), dt("created_at"),
                    dt("expires_at"), dt("consumed_at", True), sa.PrimaryKeyConstraint("id"))
    idx("otp_codes", "phone")

    op.create_table("reset_tokens", pk(), fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("token_hash", sa.String(64), nullable=False),
                    dt("created_at"), dt("expires_at"), dt("used_at", True), sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("token_hash"))
    idx("reset_tokens", "user_id")

    op.create_table("profiles", fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("full_name", sa.String(120)), sa.Column("birth_date", sa.Date()),
                    sa.Column("gender", sa.String(16)), sa.Column("address", sa.String(255)), sa.Column("wilaya", sa.String(80)),
                    sa.Column("commune", sa.String(80)), sa.Column("latitude", sa.Float()), sa.Column("longitude", sa.Float()),
                    sa.Column("language", sa.String(2), nullable=False), sa.Column("family_count", sa.Integer()), sa.Column("household", sa.String(255)),
                    fk("apc_id", "apcs.id", True), sa.Column("ref", sa.String(16), nullable=False),
                    sa.Column("verification_status", sa.String(12), nullable=False), sa.Column("version", sa.Integer(), nullable=False),
                    dt("created_at"), dt("updated_at"), sa.PrimaryKeyConstraint("user_id"), sa.UniqueConstraint("ref"))
    idx("profiles", "apc_id", "updated_at")

    op.create_table("family_members", pk(), fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("full_name", sa.String(120), nullable=False),
                    sa.Column("relationship", sa.String(40), nullable=False), sa.Column("birth_date", sa.Date()), sa.Column("gender", sa.String(16)),
                    sa.Column("phone", sa.String(20)), sa.Column("notes", sa.String(500)), sa.Column("version", sa.Integer(), nullable=False),
                    dt("deleted_at", True), dt("created_at"), dt("updated_at"), sa.PrimaryKeyConstraint("id"))
    idx("family_members", "updated_at")
    op.create_index("ix_family_user_updated", "family_members", ["user_id", "updated_at"])

    op.create_table("contacts", pk(), fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("name", sa.String(120), nullable=False),
                    sa.Column("phone", sa.String(20), nullable=False), sa.Column("relationship", sa.String(40)), sa.Column("is_primary", sa.Boolean(), nullable=False),
                    sa.Column("version", sa.Integer(), nullable=False), dt("deleted_at", True), dt("created_at"), dt("updated_at"), sa.PrimaryKeyConstraint("id"))
    idx("contacts", "updated_at")
    op.create_index("ix_contacts_user_updated", "contacts", ["user_id", "updated_at"])
    op.create_index("ix_contacts_user_phone", "contacts", ["user_id", "phone"])

    op.create_table("medical_records", pk(), fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("subject_key", sa.String(36), nullable=False),
                    sa.Column("data_encrypted", sa.Text(), nullable=False), sa.Column("version", sa.Integer(), nullable=False), dt("created_at"), dt("updated_at"),
                    sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("user_id", "subject_key", name="uq_medical_subject"))
    idx("medical_records", "updated_at")

    op.create_table("devices", pk(), fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("public_key", sa.String(64), nullable=False),
                    sa.Column("name", sa.String(80)), sa.Column("platform", sa.String(16)), dt("created_at"), dt("last_seen_at", True),
                    sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("public_key"))
    idx("devices", "user_id")

    op.create_table("organizations", pk(), sa.Column("ref", sa.String(16), nullable=False), fk("owner_id", "users.id", ondelete="CASCADE"),
                    fk("apc_id", "apcs.id", True), sa.Column("name", sa.String(200), nullable=False), sa.Column("reg_number", sa.String(60), nullable=False),
                    sa.Column("type", sa.String(20), nullable=False), sa.Column("reg_date", sa.Date(), nullable=False), sa.Column("activity", sa.String(200), nullable=False),
                    sa.Column("address", sa.String(255), nullable=False), sa.Column("wilaya", sa.String(80), nullable=False), sa.Column("commune", sa.String(80), nullable=False),
                    sa.Column("president", sa.String(120), nullable=False), sa.Column("legal_rep", sa.String(120), nullable=False), sa.Column("email", sa.String(254), nullable=False),
                    sa.Column("phone", sa.String(24), nullable=False), sa.Column("status", sa.String(12), nullable=False), sa.Column("decision_note", sa.Text()),
                    fk("decided_by", "users.id", True), dt("decided_at", True), dt("created_at"), dt("updated_at"),
                    sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("ref"), sa.UniqueConstraint("owner_id"), sa.UniqueConstraint("reg_number"))
    idx("organizations", "apc_id", "status", "updated_at")

    op.create_table("organization_documents", pk(), fk("organization_id", "organizations.id", ondelete="CASCADE"), sa.Column("kind", sa.String(30), nullable=False),
                    sa.Column("filename", sa.String(255), nullable=False), sa.Column("content_type", sa.String(60), nullable=False), sa.Column("size", sa.Integer(), nullable=False),
                    sa.Column("sha256", sa.String(64), nullable=False), sa.Column("content", sa.LargeBinary()), sa.Column("storage_path", sa.String(255)),
                    sa.Column("status", sa.String(10), nullable=False), dt("created_at"), sa.PrimaryKeyConstraint("id"),
                    sa.UniqueConstraint("organization_id", "kind", name="uq_org_doc_kind"))
    idx("organization_documents", "organization_id")

    op.create_table("resource_items", pk(), sa.Column("ref", sa.String(16), nullable=False), fk("organization_id", "organizations.id", ondelete="CASCADE"),
                    sa.Column("name", sa.String(160), nullable=False), sa.Column("category", sa.String(60), nullable=False), sa.Column("unit_type", sa.String(30)),
                    sa.Column("depot", sa.String(160), nullable=False), sa.Column("units", sa.Integer(), nullable=False), sa.Column("allocated", sa.Integer(), nullable=False),
                    sa.Column("status", sa.String(4), nullable=False), sa.Column("expiry", sa.Date()), sa.Column("notes", sa.String(500)), dt("created_at"), dt("updated_at"),
                    sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("ref"))
    idx("resource_items", "organization_id", "updated_at")

    # sos_alerts before aid_requests (aid_requests.sos_id references it)
    op.create_table("sos_alerts", pk(), sa.Column("ref", sa.String(16), nullable=False), sa.Column("channel", sa.String(8), nullable=False),
                    sa.Column("sender_key", sa.String(64)), fk("user_id", "users.id", True, "SET NULL"), fk("uploaded_by", "users.id", True, "SET NULL"),
                    fk("apc_id", "apcs.id", True), sa.Column("type", sa.String(10), nullable=False), sa.Column("severity", sa.String(10), nullable=False),
                    sa.Column("needs", JSONType), sa.Column("latitude", sa.Float()), sa.Column("longitude", sa.Float()), sa.Column("message", sa.String(500)),
                    sa.Column("place", sa.String(160)), sa.Column("sealed", sa.Text()), sa.Column("signature", sa.String(100)), sa.Column("hop_count", sa.Integer(), nullable=False),
                    dt("device_created_at"), dt("expires_at"), dt("received_at"), sa.Column("status", sa.String(12), nullable=False),
                    sa.Column("delivery_receipt", sa.String(100)), dt("details_at", True), dt("updated_at"), sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("ref"))
    idx("sos_alerts", "sender_key", "user_id", "apc_id", "status", "updated_at")
    op.create_index("ix_sos_apc_received", "sos_alerts", ["apc_id", "received_at"])

    op.create_table("aid_requests", pk(), sa.Column("ref", sa.String(16), nullable=False), fk("user_id", "users.id", True, "SET NULL"), fk("apc_id", "apcs.id", True),
                    fk("sos_id", "sos_alerts.id", True, "SET NULL"), sa.Column("category", sa.String(80), nullable=False), sa.Column("items", sa.String(300), nullable=False),
                    sa.Column("description", sa.Text()), sa.Column("people", sa.Integer(), nullable=False), sa.Column("area", sa.String(80)), sa.Column("phone", sa.String(24)),
                    sa.Column("latitude", sa.Float()), sa.Column("longitude", sa.Float()), sa.Column("priority", sa.String(10), nullable=False),
                    sa.Column("status", sa.String(12), nullable=False), sa.Column("version", sa.Integer(), nullable=False), dt("created_at"), dt("updated_at"),
                    sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("ref"))
    idx("aid_requests", "user_id", "apc_id", "status", "updated_at")
    op.create_index("ix_aid_apc_status", "aid_requests", ["apc_id", "status"])

    op.create_table("assignments", pk(), sa.Column("ref", sa.String(16), nullable=False), fk("request_id", "aid_requests.id", ondelete="CASCADE"),
                    fk("organization_id", "organizations.id", ondelete="CASCADE"), sa.Column("status", sa.String(10), nullable=False), sa.Column("reason", sa.String(200)),
                    sa.Column("delivered_units", sa.Integer(), nullable=False), dt("sent_at"), dt("responded_at", True), dt("updated_at"),
                    sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("ref"), sa.UniqueConstraint("request_id", "organization_id", name="uq_assignment_once"))
    idx("assignments", "request_id", "organization_id", "updated_at")

    op.create_table("emergency_calls", pk(), sa.Column("ref", sa.String(16), nullable=False), fk("user_id", "users.id", True, "SET NULL"), fk("apc_id", "apcs.id", True),
                    sa.Column("service", sa.String(40), nullable=False), sa.Column("location", sa.String(160)), sa.Column("latitude", sa.Float()), sa.Column("longitude", sa.Float()),
                    dt("called_at"), dt("created_at"), sa.Column("version", sa.Integer(), nullable=False), sa.PrimaryKeyConstraint("id"), sa.UniqueConstraint("ref"))
    idx("emergency_calls", "user_id", "apc_id", "called_at")

    op.create_table("sync_operations", pk(), fk("user_id", "users.id", ondelete="CASCADE"), sa.Column("op_id", sa.String(64), nullable=False),
                    sa.Column("entity", sa.String(24), nullable=False), sa.Column("action", sa.String(10), nullable=False), sa.Column("status", sa.String(10), nullable=False),
                    sa.Column("result", JSONType), sa.Column("device_id", sa.String(64)), dt("created_at"), sa.PrimaryKeyConstraint("id"),
                    sa.UniqueConstraint("user_id", "op_id", name="uq_sync_user_op"))

    op.create_table("audit_logs", pk(), fk("actor_id", "users.id", True, "SET NULL"), fk("apc_id", "apcs.id", True), sa.Column("action", sa.String(200), nullable=False),
                    sa.Column("record", sa.String(40)), dt("created_at"), sa.PrimaryKeyConstraint("id"))
    idx("audit_logs", "actor_id", "apc_id", "created_at")

    op.create_table("news_articles", pk(), sa.Column("title", sa.String(200), nullable=False), sa.Column("description", sa.Text(), nullable=False),
                    sa.Column("category", sa.String(30), nullable=False), sa.Column("image", sa.String(500)), sa.Column("source", sa.String(160)), sa.Column("url", sa.String(500)),
                    dt("published_at"), fk("created_by", "users.id", True, "SET NULL"), sa.PrimaryKeyConstraint("id"))
    idx("news_articles", "published_at")


def downgrade() -> None:
    for t in ["news_articles", "audit_logs", "sync_operations", "emergency_calls", "assignments", "aid_requests", "sos_alerts", "resource_items",
              "organization_documents", "organizations", "devices", "medical_records", "contacts", "family_members", "profiles", "reset_tokens",
              "otp_codes", "auth_sessions", "users", "apcs"]:
        op.drop_table(t)
