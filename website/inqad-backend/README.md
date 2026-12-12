# INQAD backend

FastAPI + SQLAlchemy 2 + Alembic on Neon PostgreSQL. Serves the React website (`inqad`), the APC admin dashboard,
and the Flutter app including the offline/BLE-mesh gateway (`offline_communication`). All routes live under **`/api/v1`**.

## What was found in the two ZIPs (and what was reused)
| Input | Finding | Decision |
|---|---|---|
| `inqad` (React/Vite) | No backend. `src/services/*.js` document the exact contract (`/auth/login`, `/auth/register-association` multipart, `/organization/*`, `/admin/*`, cookies with `credentials: 'include'`, errors as `{message}`, 401 → `#/login`). | Backend implements those contracts **unchanged** – the UI needs only `VITE_AUTH_API_URL=https://<host>/api/v1`. No frontend file was modified. |
| `offline_communication` (Flutter) | BLE store-and-forward. `EmergencyMessage` (UUID id, Ed25519 `senderId`/`signature`, X25519+AES-GCM `sealed` location/needs, 24 h life, ≤10 hops, ≤2048 B), a rescue phone with a pinned public key, SQLite queue. No HTTP code exists yet. | `POST /sos/mesh` accepts `EmergencyMessage.toJson()` **verbatim**, re-implements `MessageValidator` and the exact signed bytes, verifies Ed25519, dedupes by message id, never sees plaintext. Rescue phone (admin account) may upload decrypted details. See `FLUTTER_API_INTEGRATION.md`. |
| Flutter app (not uploaded) | – | Specification taken from the task list; every decision is in the table below. |

## Documented decisions
* **Roles**: `individual` (mobile), `organization` (= website “Association”, locked until an APC admin approves), `admin` (= website “APC Admin”, scoped to one APC; `apc_id = NULL` = national admin).
* **Website login** `role: association|apc` maps to `organization|admin`; a wrong role returns the same 401 as a wrong password.
* **Website auth** = HttpOnly cookie session (+ Origin check on state-changing cookie requests = CSRF defence). **Mobile auth** = Bearer access token (30 min) + rotating refresh token (reuse detection). Both are backed by a revocable `auth_sessions` row.
* **Family count** (`profiles.family_count`) is typed by the user and never computed from `family_members`.
* **Medical data**: own table, whole record Fernet-encrypted (`MEDICAL_ENCRYPTION_KEYS`, rotation supported), ciphertext bound to `user_id:subject`, readable only by the owner. Admin/organization endpoints never query it; deleting a family member erases their record.
* **Contacts** have no UI in the website; implemented as the app’s emergency contacts (max 20, de-duplicated by normalised phone).
* **IDs**: mobile entities use client-generated UUIDs (idempotent create). Website-facing entities also have a public `ref` (`REQ-…`, `BEN-…`, `SOS-…`, `ORG-…`, `VER-…`, `DON-…`, `RES-…`, `CALL-…`).
* **Money**: the website sample shows DZD values per organization; no price data exists in any form, so `/admin/statistics` returns delivered *units* in that `value` field.
* **No seed data**: create the first administrator with the CLI.
* **Not implemented because nothing in the inputs defines it**: payment/pricing, push notifications, the contact-form (the site uses `mailto:`), per-resource allocation (`allocated` is returned as stored, default 0).

## Setup
```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env            # fill it in; keys: python scripts/gen_keys.py
alembic upgrade head            # creates the schema on the database in DATABASE_URL
python -m app.cli create-admin --email admin@apc-bejaia.dz --name "Karim Mansouri" \
    --apc-name "APC Béjaïa" --wilaya "Béjaïa" --commune "Béjaïa"
python -m app.cli seed-demo    # optional: test accounts for every role (local SQLite only, see ../../README.md)
uvicorn app.main:app --reload   # Swagger UI: http://localhost:8000/docs
pytest                          # automated tests (SQLite in memory)
```
**Neon**: copy the connection string from the Neon console (`…neon.tech/neondb?sslmode=require`). Both `postgres://` and `postgresql://` are accepted and rewritten to the `psycopg` v3 driver. Run migrations with the **direct** (non-pooled) endpoint. Keep Neon’s autosuspend in mind: the engine uses `pool_pre_ping`.

**Development vs production** is `APP_ENV`. In `production` the app refuses to start without `DATABASE_URL`, `JWT_SECRET` (≥32 chars), `MEDICAL_ENCRYPTION_KEYS`, `OTP_HMAC_KEY`, real SMS/email providers and `COOKIE_SECURE=true`; SQLite is refused and `/docs` is hidden.
Cross-site website + API (different domains) needs `COOKIE_SAMESITE=none`, `COOKIE_SECURE=true`, and the site origin in `CORS_ORIGINS`.

**Website**: set `VITE_AUTH_API_URL=https://api.example.dz/api/v1` and, for the landing page news, `VITE_NEWS_API_URL=https://api.example.dz/api/v1/news` (articles are published by admins via `POST /admin/news`; the list is empty until you add some).

Docker: `docker build -t inqad-api . && docker run --env-file .env -p 8000:8000 inqad-api` (runs migrations first).

## Running the whole INQAD ecosystem locally
| Part | Command | Talks to |
|---|---|---|
| API | `uvicorn app.main:app --host 0.0.0.0 --port 8000` (set `RESCUE_PUBLIC_KEY` = `rescueKey` of `offline_communication/lib/security/rescue_public_key.dart`) | Neon / SQLite |
| Website + APC admin | `cd ../inqad && npm ci && npm run dev` (proxies `/api` to `VITE_DEV_API_PROXY`, default `http://127.0.0.1:8000`) | API (cookies) |
| Beneficiary app | `cd INQAD/apps/mobile && flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1` (emulator; use the PC's LAN IP on a phone) | API (Bearer) + BLE mesh |
| Mesh relay / rescue app | `cd offline_communication && flutter run` → *INQAD server* screen: API address + account (APC admin email on the rescue phone) | other phones (BLE) + API |

Data flow: the app signs in with an SMS code (`/auth/otp/* purpose=mobile`, account created on first use), mirrors the registration
(profile incl. wilaya/commune → APC routing, family, medical, contacts) and sends SOS online (`POST /sos`). Without internet the SOS
is kept in the app's outbox **and** sealed into the Bluetooth mesh with the same id; whichever phone reaches the internet first uploads it
(`POST /sos/mesh`), the outbox replay is then recognised as a duplicate. The APC sees it on the dashboard, SOS page and activity map;
mesh alerts show location/needs once the rescue phone uploads the decrypted details.
Place names are compared without accents/case/wilaya codes (`Béjaïa (6)` = `bejaia`). An APC created after its residents registered
takes over their profiles and open records (`create-admin`).

## Security notes
scrypt password hashes; JWT type-checked + session revocation; OTP/reset tokens stored as HMAC; login lockout; in-process rate limits (add a gateway limiter when running several instances); uniform 404 for “not yours”; responses `Cache-Control: no-store`; uploads magic-byte checked; errors never include medical data; OTP codes are only ever logged by the `console` SMS provider, which production forbids.

## Verification status (read this)
**Update:** `pytest` now runs and passes (52 tests, Python 3.14). Originally the build sandbox had **no network**, so FastAPI/SQLAlchemy/Alembic could not be installed and `pytest` could **not** be run against the full app. What *was* executed: syntax and import-resolution checks on every file; the security module (hashing, JWT, medical encryption, phone parsing) and the whole mesh protocol (Dart-compatible signed bytes, validation reasons, device proof, receipts, server acks) with real Ed25519/Fernet. The framework-level test-suite in `tests/` (auth, data, medical privacy, sync, mesh, website flows, migration-vs-models drift) is complete but **unrun** – run `pytest` first and expect to fix small integration slips.
