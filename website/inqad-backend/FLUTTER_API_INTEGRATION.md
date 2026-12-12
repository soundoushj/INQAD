# Flutter integration guide
Base URL: `https://<host>/api/v1`. Add `http` (or `dio`) and keep tokens in `flutter_secure_storage` (already in `pubspec.yaml`).
Everything below is the contract in `API_DOCUMENTATION.md`; this file shows how to wire it to the existing offline module.

## 1. Auth flow
**INQAD beneficiary app (implemented):** passwordless – `POST /auth/otp/request {"phone","purpose":"mobile"}` then
`POST /auth/otp/verify {"phone","purpose":"mobile","code"}` → token response + `is_new_account` (the account is created on first use;
existing accounts of the same phone are reused). Staff accounts cannot sign in this way. Code: `INQAD/apps/mobile/lib/features/authentication/data/backend_auth_service.dart`,
sync: `lib/features/sync/`. The password flow below stays available for other clients.

1. `POST /auth/otp/request {"phone":"0555218409","purpose":"register"}` → SMS.
2. `POST /auth/otp/verify {"phone","purpose":"register","code"}` → `verification_token`.
3. `POST /auth/register {"phone","password","full_name","verification_token"}` → tokens.
4. Later: `POST /auth/login {"phone","password"}`. Store `access_token` + `refresh_token`.
5. On any `401` (`invalid_token`/`session_revoked`) call `POST /auth/refresh {"refresh_token"}` **once**, save **both** new tokens (the old refresh token becomes invalid), retry the request. If refresh also returns 401 → sign out.
```dart
Future<http.Response> api(String method, String path, {Object? body}) async {
  Future<http.Response> send() async {
    final req = http.Request(method, Uri.parse('$base$path'))
      ..headers['Content-Type'] = 'application/json'
      ..headers['Authorization'] = 'Bearer ${await tokens.access}';
    if (body != null) req.body = jsonEncode(body);
    return http.Response.fromStream(await req.send());
  }
  var r = await send();
  if (r.statusCode == 401 && await tokens.refresh()) r = await send();
  return r;
}
```
Errors: always `{"code","message",...}` – show `message`, branch on `code` / HTTP status. `409 version_conflict` carries `current`.

## 2. Online CRUD
Generate ids on the phone (`const Uuid().v4()`, already a dependency) for family members, contacts, aid requests, calls and SOS. Then create is safe to retry (200 = already stored).
```
GET/PATCH /profile          GET/POST /family  PATCH/DELETE /family/{id}
GET/POST /contacts          PATCH/DELETE /contacts/{id}
GET/PUT/DELETE /medical/me  GET/PUT/DELETE /medical/family/{id}
POST /aid-requests          POST /emergency-calls         POST /sos
```
`family_count` (profile) is a free number the user types; do not derive it from the family list.
Keep each row’s `version`; send it back as `base_version` on updates.

## 3. Offline queue → `/sync/push`
Create a local SQLite table (same `sqflite` helper as `database_helper.dart`):
`outbox(op_id TEXT PK, entity TEXT, action TEXT, entity_id TEXT, base_version INTEGER, data TEXT, created_at INTEGER, state TEXT)`.
When offline, write the change to the local tables **and** append an outbox row with a fresh `op_id` (`Uuid().v4()`). When connectivity returns (or on app start / every 30 s while online and non-empty):
```dart
final ops = await outbox.pending(limit: 100);          // oldest first – order matters
final r = await api('POST', '/sync/push', body: {'device_id': await EncryptionService.deviceId(),
  'operations': [for (final o in ops) {'op_id': o.opId, 'entity': o.entity, 'action': o.action,
    if (o.entityId != null) 'entity_id': o.entityId, if (o.baseVersion != null) 'base_version': o.baseVersion,
    'data': jsonDecode(o.data), 'client_time': o.createdAt.toUtc().toIso8601String()}]});
if (r.statusCode == 200) for (final res in jsonDecode(r.body)['results']) { ... }
```
Handle each result:
| `status` | what to do |
|---|---|
| `applied` / `duplicate` | delete from outbox; overwrite the local row with `data` (it has the authoritative `version`) |
| `conflict` | show/merge `data` (server state). To keep the user’s edit: re-queue the same change with a **new** `op_id`, `base_version: data.version` (or `force: true`) |
| `rejected` | fix the payload per `error.message`, or drop the op; do not retry unchanged |
Network error / 5xx / 429: keep everything and retry later with the **same** `op_id`s (replays return `replayed: true`, never double-apply). Back off 5 s → 5 min.
Pull on login/reconnect: `GET /sync/pull?cursor=<url-encoded saved cursor>` (omit the first time), apply `changes` (rows with `deleted:true` → delete locally), save `cursor`. Add `&include_medical=true` only on the medical screen.
Entities/actions: `profile` (update), `family_member` / `contact` (create, update, delete, upsert), `medical` (`entity_id` = `self` or family member id; update/delete), `aid_request`, `emergency_call`, `sos` (create).

## 4. BLE mesh → server (uses the existing module unchanged)
Nothing in `lib/ble`, `routing`, `security` needs to change. Add one upload step so **any** phone that gets internet (victim, relay or rescue) forwards what it holds.
1. **Link the device once** (after login): sign the challenge with the same Ed25519 key that `EncryptionService.deviceId()` exposes. Add to `EncryptionService`:
```dart
static Future<String> signDeviceChallenge(String userId) async =>
    base64Encode((await _signer.sign(utf8.encode('INQAD-DEVICE:$userId'), keyPair: await _signingKey('deviceSigning'))).bytes);
```
then `POST /devices {"public_key": await EncryptionService.deviceId(), "signature": await EncryptionService.signDeviceChallenge(me.id), "platform":"android"}`.
2. **Upload**: after `RelayEngine._forward()` (or on connectivity change) read `MessageDao.getAllMessages()` where `status != expired`, and send `message.toJson()` **as is** (it already contains `sealed`+`signature`, no plaintext):
```dart
final msgs = await MessageDao().getAllMessages();
final r = await api('POST', '/sos/mesh', body: {'messages': [for (final m in msgs.take(50)) m.toJson()]});
for (final res in jsonDecode(r.body)['results']) {
  if (res['status'] == 'accepted' || res['status'] == 'duplicate') { /* server has it */ }
  // 'rejected' + reason: expired / bad signature / ... -> drop locally if 'expired', otherwise log
}
```
   `accepted` and `duplicate` both mean “stored on the platform”. Mark the row delivered locally to stop relaying it: `MessageDao.markDelivered(id, receipt)` needs a rescue-signed receipt, so for server acks add a status update instead, e.g. `updateMessageStatus(id, MessageStatus.delivered)` and keep `ack` (verify it with the key from `GET /sos/server-key`, signature over `INQAD-ACK <id>`).
   Wire format matches Dart: camelCase keys, `createdAt`/`expiresAt` epoch **milliseconds**, `type` ∈ `sos|aidRequest`, `severity` ∈ `low|medium|high|critical`.
3. **Rescue phone** (log in with an **admin** account in the app): after `EncryptionService.reveal(message)` succeeds, `POST /sos/{id}/details {"latitude","longitude","needs":["medical",…],"receipt":"<EncryptionService.signReceipt(id)>"}`. The server verifies the receipt against `RESCUE_PUBLIC_KEY` (set it to the `rescueKey` constant, e.g. `UotuYw…=.mWulPp…=`) and the APC dashboard then shows location and needs. Until then admins only see “details are encrypted”.
4. When the phone **is online**, skip the mesh and use `POST /sos` (plaintext, idempotent by `id`). Use the `EmergencyMessage.id` as that `id`: if the same SOS later reaches the server through the mesh, it is reported as `duplicate` (the device must be linked via `/devices`); an unlinked device gets `rejected / id conflict`, which the app should treat as “already delivered”.

## 5. Checklist of status codes
`200` ok/duplicate · `201` created · `204` deleted · `401` refresh then retry once · `403` role/pending · `404` missing or not yours · `409` conflict (read `current`) · `422` fix input (`errors[]`) · `429` back off · `5xx` retry later.
