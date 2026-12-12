# offline_communication — INQAD Bluetooth mesh

Store-and-forward SOS over Bluetooth Low Energy: a victim phone seals its alert (X25519 + AES-GCM, only the rescue
phone can read location/needs), signs it (Ed25519) and hands it to nearby phones, which relay it (≤10 hops, 24 h).

Used two ways:
* **Inside the INQAD beneficiary app** (`INQAD/apps/mobile`, path dependency): offline SOS go into the mesh with the same
  id as the app's outbox entry, so the server stores them once.
* **Standalone relay / rescue app** (`flutter run` here). Home → *INQAD server*: enter the API address
  (`https://host/api/v1`, or `--dart-define=API_BASE_URL=...`) and an INQAD account. Every phone signed in uploads what it
  holds whenever it has internet (`lib/sync/backend_gateway.dart` → `POST /sos/mesh`; server-confirmed messages stop being
  relayed). Sign the **rescue phone** in with the APC admin email: it also uploads the decrypted location and needs
  (`POST /sos/{id}/details`), so they appear on the APC map.

The rescue key in `lib/security/rescue_public_key.dart` must equal the server's `RESCUE_PUBLIC_KEY`.
