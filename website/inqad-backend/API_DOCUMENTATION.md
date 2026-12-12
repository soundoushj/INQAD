# INQAD API reference
Base URL `https://<host>/api/v1` · JSON · interactive docs at `/docs` (non-production) · schema `/api/v1/openapi.json`.

## Conventions
**Auth** – `Authorization: Bearer <access_token>` (mobile) or the HttpOnly cookie `inqad_access` set by the website login (state-changing cookie requests must carry an allowed `Origin`).
**Errors** – always `{"code": "...", "message": "human text", "detail": "same text", "errors": [{"field","message"}]?, "current": {...}?}`

| HTTP | code | meaning |
|---|---|---|
| 401 | `not_authenticated`, `invalid_token`, `session_revoked`, `invalid_credentials`, `invalid_refresh`, `refresh_reuse` | sign in again |
| 403 | `forbidden`, `account_pending`, `account_rejected`, `account_disabled`, `csrf_blocked` | not allowed |
| 404 | `not_found` | missing **or not yours** |
| 409 | `version_conflict` (`current` = server state), `id_taken`, `already_registered`, `duplicate_contact`, `already_answered`, `already_decided` | conflict |
| 413/422 | `file_too_large`, `invalid_file_type`, `validation_error`, `weak_password`, `limit_reached`, `insufficient_stock`, `note_required` | invalid input |
| 429 | `rate_limited`, `otp_too_soon`, `account_locked` | slow down |
| 502 | `sms_failed` | SMS provider down |

**Creation is idempotent**: `POST` of an entity with a client `id` that already belongs to the caller returns **200** with the stored object (new objects: **201**). **Optimistic locking**: send `base_version` in the body (or `?base_version=` on DELETE); mismatch → 409 `version_conflict` with `current`.
Phones are normalised to `+<digits>` (`0555218409` → `+213555218409`). Timestamps are ISO-8601 UTC.

---
## 1. Authentication
| Method & path | Body | Success |
|---|---|---|
| `POST /auth/otp/request` | `{"phone","purpose":"register\|login\|password_reset\|mobile"}` (`mobile` = app sign-in, see below) | `200 {"ok":true,"message"}` (same answer whether or not the number is eligible) |
| `POST /auth/otp/verify` | `{"phone","purpose":"register\|login\|mobile","code":"123456"}` | register → `{"verification_token","expires_in":900}`; login → Token response; mobile → Token response + `is_new_account` (beneficiary account created on first use) |
| `POST /auth/register` | `{"phone","password","full_name","email"?,"verification_token"}` | `201` Token response |
| `POST /auth/login` | `{"phone"\|"email","password","remember"?,"role"?:"association\|apc\|individual\|organization\|admin","client"?:"web\|mobile"}` | Token response (+ cookies when `client=web`; defaults to web for role `association`/`apc`) |
| `POST /auth/refresh` | `{"refresh_token"}` (or refresh cookie) | Token response; the old refresh token is dead (reuse revokes the session) |
| `POST /auth/logout` | – | `200 {"ok":true}` always; clears cookies |
| `GET /auth/me` | – | `{"id","role","email","phone","phone_verified","full_name"}` |
| `POST /auth/change-password` | `{"current_password","new_password"}` | `{"ok":true}`; other sessions revoked |
| `POST /auth/password-reset` | `{"email"}` | `200` always (no account enumeration); emails `<WEBSITE_BASE_URL>/#/reset-password?token=…` |
| `POST /auth/password-reset/confirm` | `{"new_password","token"}` or `{"new_password","phone","code"}` | `{"ok":true}`; all sessions revoked |
| `POST /auth/register-association` | multipart: `name, regNumber, type(National\|Interwilayas\|Wilaya\|Communal), regDate(YYYY-MM-DD), activity, address, wilaya, commune, president, legalRep, officialEmail, phone, accountEmail, password` + files `receipt, statutes, constitutiveMinutes, addressProof, boardList` (PDF/JPG/PNG ≤ 10 MB, type verified by content) | `201 {"reference":"VER-…","status":"pending","message"}` |

Token response: `{"access_token","refresh_token","token_type":"bearer","expires_in":1800,"user":{id,role,email,phone,phone_verified,full_name}}`.
Password rules: ≥10 chars, upper+lower+digit, one symbol. OTP: 6 digits, 10 min, 5 attempts, 60 s resend gap. 8 failed logins lock the account 15 min.
Organizations cannot log in until approved: `403 account_pending` / `account_rejected` (message contains the admin’s note).

## 2. Profile (role `individual`)
`GET /profile` → `PATCH /profile` (partial; `PUT` is an alias)
```json
{"full_name":"Samira Khelifi","birth_date":"1990-05-01","gender":"female","address":"Rue de la Gare","wilaya":"Béjaïa","commune":"Akbou",
 "latitude":36.45,"longitude":4.53,"language":"ar","family_count":5,"household":"2 children, 1 elderly","base_version":1}
```
Response: same fields + `ref` (`BEN-…`), `phone`, `email`, `verification_status` (`pending|verified`, set by the APC), `version`, `updated_at`.
`wilaya`+`commune` route your requests/SOS to the matching APC. **`family_count` is what the user typed; it never changes when family members are added or removed.** No medical field exists here.

## 3. Family
`GET /family` → `[Family]` · `POST /family` · `PATCH /family/{id}` (`PUT` alias) · `DELETE /family/{id}[?base_version=n]` → `204`
```json
{"id":"uuid (optional, client generated)","full_name":"Meriem Khelifi","relationship":"daughter","birth_date":"2015-04-02","gender":"female","phone":"0555…","notes":"…","base_version":1}
```
Response `Family`: `{id,full_name,relationship,birth_date,gender,phone,notes,version,deleted,updated_at}`. Same name+relationship+birth date is treated as the same person (200, existing object). Max 50. Deleting also erases that member’s medical record.

## 4. Contacts (emergency contacts)
`GET /contacts` · `POST /contacts` `{"id"?,"name","phone","relationship"?,"is_primary"?}` · `PATCH /contacts/{id}` · `DELETE /contacts/{id}` → `204`
Response: `{id,name,phone,relationship,is_primary,version,deleted,updated_at}`. Same phone → 200 duplicate. Only one primary. Max 20.

## 5. Medical (owner only, encrypted at rest)
`GET|PUT|DELETE /medical/me` · `GET|PUT|DELETE /medical/family/{member_id}`
```json
PUT {"blood_type":"O+","allergies":["penicillin"],"conditions":["asthma"],"medications":["salbutamol"],"disabilities":[],
     "doctor_name":"Dr Ziani","doctor_phone":"0555…","emergency_notes":"…","base_version":1}
→ {"subject":"self","exists":true,"version":2,"updated_at":"…", ...same fields}
```
`GET` on an empty record returns `{"exists":false,"version":0,...empty lists}` (not 404). `blood_type` ∈ A±,B±,AB±,O±. `PUT` replaces the whole record. These routes accept `individual` tokens only; admins/organizations get 403 and no other endpoint returns medical data.

## 6. Requests, calls, SOS (individual)
* `POST /aid-requests` `{"id"?,"category","items","description"?,"people":5,"area"?,"priority":"urgent|high|standard","latitude"?,"longitude"?}` → `{id,ref,category,items,description,people,area,priority,status,latitude,longitude,version,created_at,updated_at}`; `status`: `new|review|accepted|sent|partial|fulfilled|declined`. `GET /aid-requests`, `GET /aid-requests/{id}`.
* `POST /emergency-calls` `{"id"?,"service":"Civil Protection|Police|Municipality|Ambulance|Fire Brigade|Gendarmerie","location"?,"latitude"?,"longitude"?,"called_at"?}` → `{id,ref,service,location,called_at,version}`.
* `POST /sos` (online) `{"id"?,"type":"sos|aidRequest","severity":"low|medium|high|critical","needs":["medical","water","food","shelter"],"latitude"?,"longitude"?,"message"?,"created_at"?}` → `{id,ref,channel,type,severity,status,needs,latitude,longitude,received_at}`; `GET /sos` = my history.
* `POST /devices` `{"public_key":"<EncryptionService.deviceId()>","signature":"<Ed25519 sig of 'INQAD-DEVICE:<user id>'>","name"?,"platform"?:"android|ios"}` → `201 {"id","public_key"}` links the phone’s mesh identity to the account (so mesh SOS show the right beneficiary).

## 7. Offline sync
`POST /sync/push`
```json
{"device_id":"<deviceId>","operations":[
 {"op_id":"uuid-or-hex (8-64 chars, unique per queued operation)","entity":"profile|family_member|contact|medical|aid_request|emergency_call|sos",
  "action":"create|update|delete|upsert","entity_id":"uuid | 'self' for medical | omitted for profile",
  "base_version":3,"force":false,"data":{...same fields as the REST body...},"client_time":"…"}]}   // 1..100 operations, processed in order
```
→ `{"results":[{"op_id","replayed":false,"status":"applied|duplicate|conflict|rejected","entity_id","version","data":{server state},"error":{"code","message"}|null}],"summary":{applied,duplicate,conflict,rejected},"server_time"}`
* Same `op_id` again → stored result, `replayed:true` (retries are safe). `duplicate` = entity/person already exists or delete already done.
* `conflict` (stale `base_version`) → `data` is the server state, nothing changed; resend with `force:true` (client wins) or merge and use the new version. Conflicts are final per `op_id`: resend with a **new** `op_id`.
* `rejected` = invalid payload/unsupported; not stored, fix and resend with the same `op_id`.
* Medical `update` is a whole-record replace. `delete` of family member removes its medical record.
`GET /sync/pull?cursor=<ISO, URL-encoded>&include_medical=false` → `{"cursor":"…","changes":{"profile","family_members","contacts","aid_requests","emergency_calls","medical"?}}` (rows changed since the cursor; tombstones have `deleted:true`; store the returned cursor).

## 8. Mesh gateway (BLE messages)
* `POST /sos/mesh` (individual or admin) `{"messages":[EmergencyMessage.toJson(), …≤50]}` → `{"results":[{"id","status":"accepted|duplicate|rejected","reason":null|"expired|bad signature|not encrypted|bad hop count|bad id|bad sender|lifetime too long|bad dates|id conflict|…","ack":"base64|null"}]}`.
* `GET /sos/server-key` → `{"public_key":"base64|null"}`; `ack` = Ed25519 signature over `INQAD-ACK <id>`.
* `POST /sos/{id}/details` (admin = rescue phone) `{"latitude","longitude","needs":[…],"receipt"?}` after decrypting locally.

## 9. Organization (website, role `organization`, approved)
| Request | Response |
|---|---|
| `GET /organization/dashboard` | `{organization,depots,resources[],profile,accreditation[],stats,requests[]}` exactly as `dashboardSample.js` |
| `POST /organization/requests/{DON-ref}/respond` `{"decision":"accept\|decline","reason"?}` | `{"status"}` (idempotent; answered twice differently → 409) |
| `POST /organization/requests/{DON-ref}/fulfill` `{"delivered_units":40,"partial":false}` | `{"status","delivered_units"}` |
| `POST /organization/resources` `{name,category,status,quantity,unit,depot,expiry?,notes?}` | `201 {"resource":{id,name,category,depot,units,status}}` |
| `POST /organization/resources/{id}/adjust` `{"delta":-10}` | `{"resource":{id,units,status}}` (status derived: 0 out, <`LOW_STOCK_BELOW` low) |
| `PUT /organization/profile` `{name,president,phone,email,address}` | `{"profile":{…}}` |

## 10. APC admin (website, role `admin`; data scoped to the admin’s APC)
`GET /admin/dashboard?period=&area=` · `GET /admin/requests` · `POST /admin/requests/{REQ-ref}/assign {"organizationId":"ORG-…"}` → `{"assignment":"DON-…"}` · `PATCH /admin/requests/{ref}/status {"status":"new|review|accepted|fulfilled|declined"}` · `GET /admin/beneficiaries` · `PATCH /admin/beneficiaries/{BEN-ref}/status {"status":"verified|pending"}` · `GET /admin/organizations` · `POST /admin/organizations/verifications/{VER-ref}/decision {"decision":"approve|reject","note":"required on reject"}` · `GET /admin/organizations/{ORG-ref}/documents/{receipt|statutes|constitutiveMinutes|addressProof|boardList}` (file download) · `GET /admin/donations` · `GET /admin/sos` · `POST /admin/sos/{SOS-ref}/donation-request` → `{"request":"REQ-…"}` · `GET /admin/statistics?view=year|month&year=&month=&area=` · `GET /admin/reports/export?format=pdf|xlsx&…` (file) · `GET|PUT /admin/settings` `{name,address,language}` · `POST /admin/news`.
Response shapes equal `src/config/adminSample.js`. Beneficiary lists expose name, phone, area, family count, request history and SOS/call counts – **never** medical data, family members or contacts.

## 11. Public
`GET /news` → `[{id,title,description,category,image,source,url,date}]` · `GET /health`.
