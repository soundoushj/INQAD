# Connected Relief — Beneficiary Mobile App (Member 1) — Handoff Manual

## STATUS (update after every task)
- **Project status:** Phases 0-2 done. Audit/fix program for the Samsung (Android 16) test started: **Phase A written** (name, auth modes, session gate). Phases B-F pending.
- **Last completed task:** Phase A — visible name INQAD (Dart side), `AuthMode` (mock = dev only, unconfigured = production placeholder), `SessionManager` + secure session store, router gate (all routes except splash/login/otp need a valid session), splash decides the start route, `ProfileRepository.savedPhone()`. Written, NOT verified on Flutter (see "Verified" below).
- **Current task:** User applies Phase A, adds the Android label change, runs `flutter analyze` + `flutter test`, tests on the device.
- **Next phases (one at a time, wait for approval):** B location service (geolocator) · C Profile screen · D Contacts (+ DB migration v3: explain before adding) · E Home incl. **SOS flow + queue integration + tests** + connectivity/Wi-Fi status · F Bluetooth (adapter state, permissions, scan).
- **Blockers:** `pubspec.yaml`, `AndroidManifest.xml`, `android/app/build.gradle.kts` not yet received (needed for the launcher name, B, E, F). Claude's sandbox cannot run Flutter/Android.
- **Verified in Claude's sandbox (Dart 3.14.3, pure Dart, minimal flutter_test shim):** `auth_mode_test` 3/3, `session_manager_test` 20/20 pass; shim confirmed to detect a deliberately broken test. `dart format` syntax check: all changed files parse. **NOT run:** `flutter analyze`, any widget/DB test (`session_gate_test`, `auth_test`, `profile_saved_phone_test`, etc.), the app on a device.
- **Last verified by user (after Task 2.2):** `flutter test` 70 passed; `flutter analyze` 26 infos (24 material.dart deprecations + 2 prefer_initializing_formals).

## 0. Ecosystem integration (2026-12-11)
- **Backend connected.** `--dart-define=API_BASE_URL=https://host/api/v1` selects `AuthMode.backend` (`auth_mode.dart`); without it the old
  mock/unconfigured behaviour is unchanged. `core/network/api_client.dart` (dart:io, Bearer + one refresh on 401, `ApiOffline` on network errors).
- **Sign-in:** `BackendAuthService` → `/auth/otp/request|verify` with `purpose: mobile` (server creates the account on first use). `AuthSession`
  now also stores `refreshToken`, `userId`, `accessExpiresAt` (old saved sessions still parse).
- **Sync** (`features/sync/`): `SyncCoordinator` runs every 30 s + after sign-in/registration/profile edits/SOS: delivers the outbox
  (`OutboxSender` → `POST /sos`, `/aid-requests`, queued id = server id), uploads the registration (`ProfileSync`: profile incl. wilaya/commune,
  family, medical → `/medical/me` only, contacts; skipped when the SHA-256 of the snapshot is unchanged), links the device and forwards mesh messages.
- **SOS is live** (Home): confirm dialog + needs → location (offline module `LocationService`, ≤12 s) → outbox → server; if offline the SOS is
  sealed into the **Bluetooth mesh** (`MeshBridge`, uses `offline_communication` as a path dependency, unchanged protocol) with the same id.
  Home shows real Location / Connection status and pending alerts.
- **DB v4:** `beneficiary_profile.wilaya`, `commune` (optional fields in Personal step + profile edit) → routes alerts to the right APC.
- **Android:** BLE permissions added, label `INQAD`, cleartext HTTP allowed in **debug** builds only. Bluetooth permission step now requests
  scan/connect/advertise.
- **E2E test against a live server:** `flutter test test/backend_e2e_test.dart --dart-define=E2E_API=http://127.0.0.1:8000/api/v1 --dart-define=E2E_SMS_LOG=<uvicorn log>`.

## 1. Overview
Connected Relief = humanitarian relief platform (DevFest 2026 Algiers, Challenge 02). 3 parts: beneficiary mobile app (this doc), admin website, organization website. Rules: mock data only (no real personal data), disclose all open-source packages, Arabic RTL required, must work offline.

## 2. Responsibility (Member 1)
Flutter beneficiary app only. Code in `apps/mobile/`, docs in `docs/mobile.md`. Do not edit root README.

## 3. Decisions (approved by user)
1. Auth = phone + SMS OTP only (no password). Mock = development only; a saved profile NEVER skips authentication (valid session required).
2. Official services = Police, Civil Protection, Municipality; config-driven list so Ambulance can be added. Numbers = placeholders until verified.
3. Include permissions screens (Location, Wi-Fi, Bluetooth) + 4-step registration (Personal, Family, Medical, Review).
4. Visible product name: **INQAD** (since Phase A). Dart package, Android application ID, DB file and secure-storage keys deliberately KEEP the `connected_relief` names so existing installs keep their data.
5. Bluetooth = permission UI only; no mesh/discovery yet.
6. Tab order (from screenshots): **Contacts | Home | Profile**, start on Home. No My Requests tab.

## 4. Environment
- Flutter 3.50.2, Dart 3.14.2 (user machine). Android SDK being installed.
- Setup (from repo root):
  `flutter create apps/mobile --org dz.connectedrelief --project-name connected_relief --platforms android`
  then copy Claude's files over it, then:
  `cd apps/mobile && flutter pub add flutter_riverpod go_router`
- Run: `flutter run` | Analyze: `flutter analyze` | Test: `flutter test`

## 5. Dependencies (disclosed)
| Package | Purpose | Status |
|---|---|---|
| flutter_riverpod | State management | added (Phase 0) |
| go_router | Routing + bottom-nav shell | added (Phase 0) |
| permission_handler | Runtime location permission (Bluetooth later) | added (Task 1.2) |
| sqflite | Local SQLite database | added (Task 2.1) |
| uuid | UUID v4 IDs (local keys, idempotency keys) | added (Task 2.1) |
| path | Build the database file path | added (Task 2.1) |
| sqflite_common_ffi (dev) | Run database tests on the desktop (no device) | added (Task 2.1) |
| flutter_secure_storage | Holds the medical-data encryption key (Android Keystore) | added (Task 2.2) |
| cryptography | AES-256-GCM encryption (pure Dart) | added (Task 2.2) |
Planned (add only when needed): geolocator, connectivity_plus, flutter_secure_storage, url_launcher, flutter_localizations/intl.

## 6. Structure
```
apps/mobile/lib/
  main.dart                      ProviderScope + runApp
  app/app.dart                   MaterialApp.router
  app/router.dart                GoRouter, 3-branch shell
  core/constants/app_constants.dart
  core/theme/app_colors.dart     colors (approx. from screenshots)
  core/theme/app_theme.dart      Material 3 light theme
  features/{home,profile,contacts}/presentation/*_screen.dart  (placeholders)
  shared/widgets/main_shell.dart        NavigationBar (3 tabs)
  shared/widgets/placeholder_screen.dart
  core/utils/phone_validator.dart
  core/permissions/{permission_service,platform_permission_service,permission_providers}.dart
  features/permissions/presentation/permissions_screen.dart
  core/utils/age_utils.dart                      shared/widgets/status_pill.dart
  core/utils/id_generator.dart                   UUID v4 wrapper
  core/storage/{db_schema,app_database,storage_providers}.dart   SQLite (Task 2.1)
  core/security/{encryption_key_store,medical_cipher}.dart       key + AES-GCM (Task 2.2)
  features/profile/{profile_providers.dart, domain/profile_repository.dart,
      data/{local_profile_repository,deferred_profile_repository}.dart}   (Task 2.3)
  features/registration/data/local_registration_repository.dart        (Task 2.3)
  features/offline/{offline_providers.dart, domain/{queued_request,request_queue_repository,retry_policy,queue_payload_guard}.dart,
      data/local_request_queue_repository.dart}                        (Task 2.3)
  features/medical/{medical_providers.dart, domain/medical_store.dart,
      data/{medical_info_codec,encrypted_medical_store}.dart}     (Task 2.2)
  features/registration/{registration_providers.dart,
      domain/{registration_models,registration_validators}.dart,
      domain/registration_repository.dart, data/mock_registration_repository.dart,
      presentation/{registration_screen,personal_info_step,family_info_step,medical_info_step,review_step}.dart,
      presentation/widgets/registration_scaffold.dart}
  features/authentication/{auth_providers.dart, domain/auth_service.dart, data/mock_auth_service.dart,
      presentation/{splash,login,otp}_screen.dart}
apps/mobile/test/{support/{in_memory,throwing}_key_store.dart, local_profile_repository_test.dart, request_queue_repository_test.dart, review_notice_test.dart, medical_cipher_test.dart, encryption_key_store_test.dart, encrypted_medical_store_test.dart, app_database_test.dart, widget_test.dart, auth_test.dart, permissions_test.dart, registration_test.dart, registration_review_test.dart}
```
Folders to add later: core/{network,storage,permissions,localization,utils}, features/{authentication,sos,aid_requests,offline}.

## 6b. Authentication (Task 1.1)
- Flow: `/splash` → Get Started → `/login` (phone) → `/otp` → `/permissions` → `/register` (Personal → Family → Medical → Review) → `/home` (no session/auth gate yet).
- `AuthService` (features/authentication/domain) = replaceable contract: `isMock`, `requestOtp(phoneE164)`, `verifyOtp(phoneE164, code)` → `OtpVerifyResult`.
- `MockAuthService`: NO SMS is sent; accepts code `123456`. OTP screen shows a MOCK MODE banner when `isMock` is true. Switch implementation in `auth_providers.dart`.
- Phone rule (`core/utils/phone_validator.dart`): Algerian mobile = 9 digits starting 5/6/7, one leading 0 accepted, normalized to `+213XXXXXXXXX`.
- Resend: 30 s cooldown (`AppConstants.otpResendSeconds`), calls `requestOtp` again.
- Not implemented: secure session/token storage, "remember session", auto-redirect if already logged in, OTP expiry/attempt limits (backend concern).

## 6b2. Sessions, auth modes and the startup gate (Phase A)
- **Modes** (`domain/auth_mode.dart`): `--dart-define=AUTH_MODE=mock` = development login (no SMS, code `123456`). Default (no define): `mock` in debug/profile builds, `unconfigured` in release builds. Any other value = `unconfigured` (fail closed). Demo APK: `flutter build apk --dart-define=AUTH_MODE=mock`.
- `UnconfiguredAuthService`: every call throws `AuthNotConfiguredException` ("No SMS verification service is connected to this build."). Login shows a banner: DEVELOPMENT MODE (mock) or "SMS verification is not available in this build" (unconfigured).
- `AuthService.createSession(phone)` (new) is called after a successful `verifyOtp`; a real backend will put its token in `AuthSession.token`. Mock sessions are `isDevelopment: true`, 30 days (`AppConstants.sessionLifetimeDays`).
- `SessionManager` (pure Dart): `currentSession()`, `hasValidSession()`, `start()`, `signOut()`. Fails closed: unreadable storage, expired session, or a development session in a non-mock build = signed out (and removed). `start()` refuses a dev session in a non-mock build. If saving fails the session lasts only for this run. `signOut()` always drops memory and rethrows a storage error. Persisted by `SecureSessionStore` (flutter_secure_storage, key `connected_relief.session.v1`).
- **Gate:** `createAppRouter(isAuthenticated:)`: routes other than `/splash`, `/login`, `/otp` redirect to `/login` without a valid session. `SplashScreen` shows "Preparing your emergency profile...", then: valid session + saved profile of the SAME phone -> `/home`; valid session + no profile -> `/permissions` (onboarding continues); otherwise "Get Started". Storage/DB errors -> signed out.
- **After OTP success** (`routeAfterAuthentication`): no saved profile -> `/permissions`; saved profile with the same phone -> `/home`; saved profile with ANOTHER phone -> blocked with a message, no session created, nothing deleted or shown (decision pending: how to let a different person register on a used device; today: clear app data).
- `ProfileRepository.savedPhone()` (new): reads only the `phone` column; never decrypts medical data. No schema change.
- Not implemented: Log out button (needs the Profile screen, Phase C; `signOut()` is ready), session refresh/revocation (needs a backend).
- Tests: `auth_mode_test`, `session_manager_test` (pure), `session_gate_test` (widgets), `profile_saved_phone_test` (SQLite), updated `auth_test`. Test doubles: `test/support/{in_memory_session_store,fake_profile_repository}.dart`.

## 6c. Permissions (Task 1.2)
- `core/permissions/`: `PermissionService` interface (`request(AppPermission)`, `openSettings()`), `PlatformPermissionService` (real), `permissionServiceProvider`. Outcomes: granted / denied / permanentlyDenied / unsupported.
- One screen `PermissionsScreen` manages the 3 steps internally (Location → Wi-Fi → Bluetooth). Status pills: Allowed / Denied / Later / Current / Next / Pending.
- Denied: error message + "Continue without this permission" (user is never blocked). Permanently denied: primary button becomes "Open app settings". Re-check on return from settings is NOT implemented.
- Required Android manifest entries (`android/app/src/main/AndroidManifest.xml`, inside `<manifest>` before `<application>`):
  `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION` (`android.permission.*`). Bluetooth permissions deliberately not added yet.
- Screenshot's map preview not built (would need map package/tiles; not worth it offline).
- Tests use `FakePermissionService` (test/permissions_test.dart); the real service is untested.

## 6d. Registration (Tasks 1.3-1.4) — FINAL DECISIONS (confirmed by user)
- Personal: ID number optional, email optional; full name, DOB, gender, nationality (and the verified phone) required.
- Family: counts typed manually, independent of the optional member list (list never changes the counts). Counts are only cross-checked against each other (children + elderly <= members; disabilities <= members).
- Medical: every field optional; user can continue with nothing; "I prefer not to provide" checkbox kept (flag only).
- Review: consent required; the banner text at the top of Review comes from `RegistrationRepository.reviewNotice`: mock = "MOCK MODE: registration is not sent to a server and is not saved after the app closes."; local = "Saved on this device only. Sending to relief teams is not connected yet."
- Flutter gotcha: never put a `ListTile`/`CheckboxListTile` inside a `Container` with a `color`/decoration; wrap it in `Material(color: ...)` (or use a `Card`).

(Task 1.3 notes follow)
- Route `/register`, `RegistrationScreen` hosts steps; shared frame `RegistrationScaffold` (header "Step n of 4", 4 progress bars, Back/Next). Steps 3-4 will reuse it.
- Draft: `registrationDraftProvider` (Riverpod `NotifierProvider`, in-memory). OTP success calls `setPhone`; Personal step saves on Next; Family saves on Next and on Back (tolerant of incomplete input). Going back keeps data.
- Models (`features/registration/domain/registration_models.dart`): `PersonalInfo(fullName, dateOfBirth, gender, nationality, phone[E.164], email, idNumber)`, `FamilyInfo(membersCount, childrenCount, elderlyCount, disabilitiesCount, members)`, `FamilyMember(id[local key only], name, relationship, age, note)`, enums `Gender{female,male}`, `Relationship{son,daughter,mother,father,brother,sister,spouse,grandparent,other}`. `RegistrationDraft` = personal + family (medical added in 1.4). Empty string = field not provided (email, idNumber, note).
- Validation (`registration_validators.dart`, pure + unit-tested): name >= 2 chars; DOB required, not future, age <= 120; gender required; nationality required (prefilled "Algerian", editable); email optional but valid; **ID number optional (decision: people may lose documents in a disaster; user can change)**; counts 0-30 (members >= 1); children + elderly <= members; disabilities <= members; member name required, age 0-120.
- Age = `ageFromDob` (full years). Counts are entered by the user, not auto-derived from the member list.
- Medical (`MedicalInfo`: bloodType?, conditions, allergies, medications, specialNeeds, declinedToProvide): all optional, max 300 chars/field. The "prefer not" checkbox only records a flag; fields stay editable. SENSITIVE: never log/print it. Not yet encrypted/stored (in-memory draft only). Medical documents not implemented.
- Review: summaries + Edit buttons (`edit_personal/family/medical`). After Edit, the step shows "Save & Review" and returns to Review. Confirm requires the consent checkbox; calls `RegistrationRepository.submit(draft)` then goes to `/home`. Banner = `reviewNotice` (see above).
- `RegistrationRepository` (domain) is replaceable via `registrationRepositoryProvider`. Default since Task 2.3 = `LocalRegistrationRepository` (saves on the device, sends nothing). `MockRegistrationRepository` (in-memory) is kept for tests. Real backend contract not available: no endpoints invented.
- Uses `DropdownButtonFormField.initialValue` (not deprecated `value`).

## 6e. Local database (Task 2.1, v2 since Task 2.2)
- Files: `core/storage/db_schema.dart` (SQL + enums), `app_database.dart` (open, create, migrate), `storage_providers.dart` (`appDatabaseProvider`, `idGeneratorProvider`). DB file: `connected_relief.db` in the sqflite databases directory. `PRAGMA foreign_keys = ON` is set on every open. Schema version = `DbSchema.version` (2); `baseStatements` = frozen v1; `createStatements` = v1 + all migrations; future changes go in `DbSchema.migrations` (key = target version) and are never edited once released.
- Conventions: primary keys = UUID v4 strings; timestamps = INTEGER epoch ms UTC; date of birth = TEXT `YYYY-MM-DD`.
- `beneficiary_profile` (one row expected, enforced by the future repository): id, phone, full_name, date_of_birth, gender, nationality, email, id_number ('' = not provided), members/children/elderly/disabilities counts (CHECK >= 0, members >= 1), created_at, updated_at.
- `family_members`: id, profile_id (FK, ON DELETE CASCADE), name, relationship, age (CHECK 0-120), note, created_at. Index on profile_id.
- `request_queue` (offline outbox): id (UUID = idempotency key, sent unchanged on every retry; PRIMARY KEY blocks queuing the same ID twice), type (`sos` | `aid_request`), payload (JSON text), status (`pending` | `sending` | `sent` | `failed`, default pending), attempts, last_error, latitude, longitude, created_at, updated_at, next_attempt_at, sent_at. Index on (status, created_at).
- `medical_profile` (v2): profile_id (PK, FK, ON DELETE CASCADE), ciphertext BLOB, updated_at. **No plaintext medical column exists; never add one.** Do not put plaintext medical data in `request_queue.payload`; decide in Phase 3 how SOS attaches it (e.g. send a reference, or read the decrypted data at send time).
- Not implemented yet: repositories/DAOs, queue worker/retry policy, persisting the registration draft, stale `sending` row recovery after an app crash.
- Tests: `test/app_database_test.dart` uses `sqflite_common_ffi` with an in-memory DB (plus one temp-file reopen test). If Windows reports a missing `sqlite3.dll`, see Known limitations.

## 6f. Encrypted medical storage (Task 2.2)
- Decision: Option A. Encrypted blob in SQLite; key in Android Keystore via `flutter_secure_storage`.
- `EncryptionKeyStore` (core/security): `getOrCreateKey()` / `deleteKey()`. `SecureEncryptionKeyStore` creates a random 32-byte key on first use, stores it base64 under `connected_relief.medical_key.v1`, shares one in-flight load (no double key creation). A malformed stored key is replaced; a read ERROR is propagated (never overwrite a key that is merely unreadable).
- `MedicalCipher`: AES-256-GCM, random 12-byte nonce per save. Blob = `[version 1][nonce 12][ciphertext][tag 16]`. Associated data = `medical_profile:<profileId>`, so a blob copied to another profile fails. All failures (wrong key, tamper, truncation, wrong profile, unknown version) throw `MedicalDecryptionException` (message never contains data).
- `MedicalInfoCodec`: `MedicalInfo` <-> UTF-8 JSON with its own `v` field (unknown blood type -> null, missing text -> '', newer version -> FormatException).
- `MedicalStore` (domain) / `EncryptedMedicalStore` (data): `save` (replaces), `load` (null if none; throws if undecryptable), `delete`. `medicalStoreProvider` is a `FutureProvider`; nothing calls it yet.
- If the key is lost (app data cleared on a restored phone, `deleteKey`), the data is unrecoverable by design: the UI (later) must offer "re-enter medical info" when `load` throws.
- Recommended in `AndroidManifest.xml`: `android:allowBackup="false"` on `<application>` so encrypted data and the key cannot be restored out of sync. `flutter_secure_storage` needs `minSdk` >= 23 (check `android/app/build.gradle*`).
- Not implemented: key rotation, biometric gate, medical documents, wiring into registration (Task 2.3).

## 6g. Profile and request queue (Task 2.3)
- **Save flow:** Review -> Confirm -> `LocalRegistrationRepository.submit` -> `ProfileRepository.saveRegistration`. The database opens lazily on the first Confirm (`DeferredProfileRepository`); `main.dart` is unchanged.
- **Atomic save:** `LocalProfileRepository.saveRegistration` runs ONE sqflite transaction: upsert profile (UPDATE if it exists, never INSERT OR REPLACE, which would cascade-delete children), replace family members, then `EncryptedMedicalStore.saveWith(txn, ...)` (encrypts, then writes the ciphertext in the same transaction). Any failure (encryption, CHECK constraint, ...) rolls everything back: the previous registration stays intact; a failed first save leaves the DB empty.
- **Replace:** one profile per device. A second save keeps the profile id and `created_at`, updates `updated_at`, replaces family and medical data.
- **Incomplete drafts** (no DOB/gender/name/nationality/phone) throw `ArgumentError`, nothing written.
- **load():** returns `RegistrationDraft?`. Throws `MedicalDecryptionException` if medical data exists but the key is lost (UI must offer "re-enter medical info"). **delete():** medical, family, profile in one transaction (the encryption key is NOT deleted).
- **Request queue** (`features/offline`): `enqueue` (UUID id = idempotency key; same id twice = no change, `created: false`), `nextPending` (due only; SOS before aid requests, then oldest), `markSending` (only from pending, so one claimer wins), `markSent` (only from sending), `markFailed` (only from sending: attempts+1, then `pending` with backoff or `failed` when exhausted), `recoverStaleSending` (crash recovery counts as a failed attempt), `requeueFailed` (manual retry), `get/list/countByStatus`.
- **RetryPolicy** defaults: 8 attempts, 30 s doubling, cap 15 min (proposal, change in one place).
- **Payload rule:** NEVER put medical data in `request_queue.payload`. `QueuePayloadGuard` rejects medical KEY names (bloodType, allergies, conditions, medications, specialNeeds, medicalInfo/Profile/Conditions, declinedToProvide; case/underscore/hyphen-insensitive, recursive) and only reports the key, never a value. It cannot inspect free text; a typed message is the user's own words. `last_error` is cut to 200 chars; never store personal data in it. Nothing in this layer logs.
- **Not implemented:** sender/worker (Phase 3/7), server communication (no contract), purge of old sent rows, returning-user gate, Profile screen.

## 7. Navigation
Routes: `/splash` (initial), `/login`, `/otp`, `/permissions`, `/register` (extra = E.164 phone). `createAppRouter({initialLocation})` builds the router. Shell routes: `/contacts`, `/home` (initial), `/profile`. Onboarding (splash → login → OTP → permissions 1-3 → registration 1-4) will live outside the shell (Phase 1).

## 8. UI rules
Primary red #B71C1C, bg #F4F5F9, navy titles #1B2A4A, white cards radius 20, buttons radius 16 height 56, pink info banners #FDE8E8, green status pills. Large touch targets. Font: default for now (screenshots look like Inter; not adding google_fonts yet). Labels hardcoded English until Phase 8 localization.

## 9. Feature status
| Feature | Status |
|---|---|
| Project skeleton, theme, router, 3-tab shell | written, not verified |
| Widget test (3 tabs, switching) | written, not verified |
| Splash, Login (phone, +213 DZ only), OTP screen, phone validation | written, not verified |
| MockAuthService (fixed code 123456, no SMS) behind `AuthService` interface | mock, written, not verified |
| Permissions screens (3 steps, `/permissions`) | written, not verified |
| Location: real OS request via permission_handler | written, not verified on device (no Android SDK yet) |
| Wi-Fi step | informational: no runtime permission exists on Android; marked Allowed without prompt |
| Bluetooth step | UI only: NO OS permission requested, pill shows "Later" (Phase 9) |
| Registration step 1 Personal Info (DOB picker, auto age, gender, nationality, read-only verified phone, optional email/ID) | written, not verified |
| Registration step 2 Family (4 counts, add/edit/remove members, composition checks) | written, not verified |
| Registration step 3 Medical (blood type, conditions, allergies, medications, special needs, "prefer not" checkbox; all optional) | written, not verified |
| Registration step 4 Review & Confirm (summaries, Edit links, required consent, Confirm) | written, not verified |
| RegistrationRepository interface + MockRegistrationRepository (in-memory, nothing sent/saved) | mock, written, not verified |
| Encrypted medical storage (AES-GCM, Keystore key) + tests (Task 2.2) | written, not verified; not wired to any screen |
| Medical documents upload | not started |
| Local SQLite foundation: schema v1, `AppDatabase`, `IdGenerator`, providers, tests (Task 2.1) | written, not verified; not wired to any screen |
| Registration saved on the device on Confirm (profile + family + encrypted medical, atomic, replace-on-resubmit) (Task 2.3) | written, not verified |
| Request queue repository + retry policy + payload guard (Task 2.3) | written, not verified; not wired to any screen |
| In-progress draft persistence (before Confirm), session storage, returning-user gate | not started |
| Home/SOS, aid form, Profile, Contacts, sync, SMS, localization/RTL | not started |
| Bluetooth/Wi-Fi Direct mesh | not started (separate advanced phase) |
| Backend integration | done: auth, registration sync, SOS online/offline, mesh gateway (see section 0) |

## 10. Phase plan
0 skeleton → 1 onboarding (mock auth) → 2 SQLite + models + queue → 3 SOS → 4 aid request + status list → 5 profile → 6 contacts → 7 sync (mock API) → 8 SMS + localization (AR/FR/EN, RTL) → 9 mesh research.

## 11. Files created
All files listed in section 6 (created by Claude, unverified).

## 12. Known limitations
- Never run by Claude. Possible API mismatches with Flutter 3.50 / latest package versions are expected; paste errors to Claude.
- Sections still to document when implemented: auth, data models, SOS/aid lifecycles, SQLite schema, offline queue, retry/duplicates, GPS, SMS, mock services, backend requirements.

- Database tests rely on `sqflite_common_ffi` finding a native SQLite library on the dev machine. Newer versions bundle it; if not, download `sqlite3.dll` into the project root or `C:\Windows\System32`. Real-device behaviour of `sqflite` is untested (no Android SDK).

## 12b. Android items to apply by hand until Claude receives the files
- Launcher name: in `android/app/src/main/AndroidManifest.xml` set `android:label="INQAD"` on the `<application>` tag (do NOT change `applicationId`/`package`). Then fully uninstall and reinstall the app (the launcher caches the old label).
- Recommended on `<application>`: `android:allowBackup="false"` (see 6f).
- Bluetooth / Wi-Fi / location manifest changes come with phases B, E, F once the manifest is shared.

## 13. Exact next task
User applies Phase A, sets the launcher label, runs `flutter analyze` + `flutter test`, tries sign-in on the device (debug build: code 123456), and reports. Then Phase B (location) after receiving `pubspec.yaml` + `AndroidManifest.xml`.
