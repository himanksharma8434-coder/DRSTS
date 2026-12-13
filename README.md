# EMBER — Offline BLE Mesh & Disaster Relief Logistics Platform

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B%20(Dart%203.10%2B)-02569B?logo=flutter)](https://flutter.dev/)
[![FastAPI](https://img.shields.io/badge/Backend-FastAPI%20%2B%20SQLite-047857?logo=fastapi)](backend/app.py)

**EMBER** (implemented in the `bitmsg` Flutter app + `backend/` FastAPI server) is an **offline-first disaster communications and relief-supply chain platform**. When earthquakes, floods, or infrastructure blackouts knock out cellular towers and mobile data, devices continue communicating over **Bluetooth Low Energy (BLE) multi-hop mesh**, capture real **Satellite GNSS/GPS coordinates** directly from overhead satellites, verify relief shipments offline via **Camera QR scanning**, and bridge updates between dead zones and central authorities via **Delay-Tolerant "Data Mule" + Edge Gateway synchronization**.

---

## How EMBER Works End-to-End

```text
┌─────────────────────────────────────────────────────────────────────────┐
│                    ZERO-SIGNAL DISASTER ZONE (CAMP)                     │
│                                                                         │
│  [Victim Phone]  ◄──── BLE Mesh (TTL=6 hops) ────►  [Camp Manager]      │
│   • 1-Tap SOS                                        • Confirms Receipt │
│   • Linked Supply Status Pills                       • Tracks Camp Stock│
└────────────────────────────────────▲────────────────────────────────────┘
                                     │
         BLE Hop (~30–100m) / Entering Rescue Vehicle / Perimeter Phone
                                     │
┌────────────────────────────────────▼────────────────────────────────────┐
│                TRUCK / VOLUNTEER IN TRANSIT (OFFLINE + 4G POCKETS)      │
│                                                                         │
│  • Reads Satellite GPS directly via Android LocationManager / CoreLoc   │
│  • Scans Package QR with Offline CameraX + ZXing (auto-adds unknown)    │
│  • Plots Origin -> Stops In Between -> Destination + Haversine km       │
│  • Buffers updates in SQLite & bursts when brief 4G/Starlink appears    │
└────────────────────────────────────▲────────────────────────────────────┘
                                     │
                     REST API (`POST /api/packages/sync`)
                                     │
┌────────────────────────────────────▼────────────────────────────────────┐
│               CENTRAL COMMAND SERVER (`backend/packages.db`)            │
│                                                                         │
│  • FastAPI + SQLite master ledger (port 8000, Swagger at /docs)         │
│  • Any gateway phone pulling new updates automatically rebroadcasts     │
│    them back out into the offline BLE mesh (`Edge Gateway Bridge`)      │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Core Capabilities

### 1. Offline Dual-Role Bluetooth LE Mesh Messaging
- **Zero-Internet & Zero-Server Messaging:** Nearby phones discover each other and exchange messages directly over BLE without cell towers, Wi-Fi routers, or accounts.
- **Simultaneous Central + Peripheral Architecture:** Every node advertises and scans concurrently using custom GATT UUIDs (`6269746d-7367-4000-8000-000000000001` service, `...0002` write, `...0003` notify):
  - **Android:** `flutter_blue_plus` (Central) + native Kotlin `BluetoothGattServer` & `BleForegroundService` (`BleGattServer.kt`, `BleMethodChannelHandler.kt`).
  - **iOS:** Native Swift CoreBluetooth `CBCentralManager` + `CBPeripheralManager` (`BleCoreBluetoothManager.swift`).
- **Multi-Hop Managed Flooding + Security:**
  - Envelopes (`ttl = 6` hops) are serialized to binary **CBOR**, split into MTU-safe **90-byte** `MessageChunk` packets (`Chunker` / `Reassembler`), and deduplicated (`DedupCache` LRU + time-window) by `RelayEngine`.
  - **Cryptographic Identity:** Local **Ed25519** signing keypairs + **X25519** key exchange keypairs with **ChaCha20-Poly1305** AEAD end-to-end encryption for direct 1-to-1 chats.
  - **Store-and-Forward Outbox:** Messages sent when no peer is in range stay in SQLite (`pending_messages`) and automatically flush when any peer comes into BLE range.

### 2. Disaster & SOS Hub (`CrisisHubScreen`)
- **Emergency Beacons (`[CRISIS_RELIEF_V1]:`):** Broadcast **1-Tap Quick SOS** alerts (injured count, headcount, shelter landmarks) or structured supply requests/offers across **Medical**, **Food**, **Water**, **Shelter**, **Rescue**, **Power**, and **Other**.
- **SOS-to-Package Linking (`linkedBeaconId`):** Dispatch teams tap **Dispatch Package** directly inside an SOS beacon card to pre-fill a relief shipment; victims and responders automatically see live status pills linked onto that SOS card without needing to remember tracking IDs.

### 3. Role-Gated Relief Package Tracking
- **4 Operational Roles:** `Admin`, `Warehouse`, `Volunteer`, and `Camp Mgr` with strict transition and action enforcement (`PackageLifecycle` in Dart + `backend/lifecycle.py`).
- **Full Lifecycle + Exceptions:**
  - *Primary flow:* `Registered` -> `Ready for Pickup` -> `Picked Up` -> `In Transit` -> `Reached Destination` -> `Delivered` -> `Distribution Completed`
  - *Exceptions:* `Delivery Delayed`, `Damaged`, `Missing`, `Delivery Failed`, `Returned to Warehouse`
- **Accountability Safeguards:** Duplicate delivery confirmations are blocked; camp beneficiary distribution prevents issuing more units than `remainingStock`.
- **Chat Integration (`[PACKAGE_TRACK_V1]:`):** Every package creation, checkpoint, confirmation, and distribution broadcasts over the mesh and renders inline as interactive tracker cards in chat.

### 4. Offline Native Satellite GNSS/GPS + Spatial Route Plot
- **No Internet Required for GPS:** `OfflineGpsService` (`com.bitmsg/offline_gps`) invokes Android `LocationManager.GPS_PROVIDER` (`OfflineGpsHandler.kt` with 6s live fix timeout and 30-min cached fallback) and iOS `CLLocationManager` (`OfflineGpsHandler.swift`)—explicitly gated on user permission and never faking coordinates on failure or desktop.
- **1-Tap Capture & Auto-GPS:** Volunteers tap **Capture Satellite GPS** or enable **Auto-GPS** before status transitions (with an optional collapsible **Enter manual coords** override).
- **Visual Route Journey (`PackageRouteJourneyCard` & `PackageRouteStrip`):**
  - Displays a horizontal **Origin ──► Intermediate Stops ──► Destination** arrow diagram plus connected vertical checkpoint steps.
  - **Offline GPS Spatial Plot:** Pure Dart `CustomPaint` + great-circle **Haversine** math plots numbered lat/lng pins, arrowed legs, leg distances (`m`/`km`), North compass indicator, and total tracked distance with zero external map tiles.

### 5. Offline CameraX QR Scanner, Auto-Import & Printable PNG Labels
- **Live Camera & Gallery Scanning (`com.bitmsg/package_qr`):**
  - Android uses bundled `CameraX` (`1.4.1`) + `com.google.zxing:core:3.5.3` (`QrScannerActivity.kt`, `QrPackageChannelHandler.kt`) with flashlight torch toggle and gallery PNG/photo QR decoding—no internet or dynamic Google Play downloads required.
  - iOS counterpart implemented with `AVCaptureSession` + `CIDetector` (`QrPackageChannelHandler.swift`).
- **Privacy-Safe Self-Contained Offline Auto-Import:**
  - `qrPayloadUrl` (`relieftrack://pkg/PKG-YYYY-NNN?t=...`) and `qrScanPayload` omit personal donor and volunteer names (strict non-PII design).
  - Scanning an unknown `relieftrack://pkg/...` QR payload from another device/screen calls `scanAndAutoImportPackage()`, automatically importing the package offline into local SQLite, queuing backend sync, and relaying on BLE mesh.
- **High-Res Printable QR PNG Export:** `PackageQrService` renders a 1024×1240 white shipment label PNG (Tracking ID, Priority, Item/Quantity, Route Arrow, QR code) and saves it to phone Gallery (`Pictures/BitmsgQR/`) via Android `MediaStore`.

### 6. Central FastAPI Backend & Edge Gateway BLE Bridge
- **Server (`backend/`):** Lightweight Python FastAPI + SQLite REST server (`backend/app.py`, `backend/database.py`, `backend/packages.db`) with idempotent sync and transactional safeguards.
- **Opportunistic 15s Auto-Sync + Gateway Re-Broadcast:** Phones queue local changes in `package_sync_queue`. Whenever any device briefly reaches Wi-Fi, 4G, Starlink, or USB `adb reverse`, `MeshService.syncWithBackend()` uploads queued packages, pulls remote updates, detects strictly newer server changes (`applyFullRemoteRecord` returns `changed`), and **automatically rebroadcasts updated `[PACKAGE_TRACK_V1]:` packets into the offline BLE mesh** for nearby victims.

---

## Project Structure

```text
D:\BLUEMsg\
├── lib/
│   ├── main.dart                                # App entrypoint & desktop SQLite FFI setup
│   ├── protocol/
│   │   ├── cache/dedup_cache.dart               # LRU + time-window loop prevention
│   │   ├── crypto/mesh_crypto.dart              # Ed25519 signing, X25519 ECDH, ChaCha20-Poly1305
│   │   ├── identity/                            # Keypair generation & secure key storage
│   │   ├── models/
│   │   │   ├── message_envelope.dart            # Signed CBOR packet with TTL
│   │   │   ├── crisis_supply_payload.dart       # [CRISIS_RELIEF_V1]: SOS & supply schema
│   │   │   └── relief_package.dart              # Packages, lifecycle state machine, non-PII QR
│   │   ├── relay/relay_engine.dart              # Flooding & signature verification matrix
│   │   ├── serialization/envelope_serializer.dart
│   │   └── transport/                           # 90-byte BLE chunking & stream reassembly
│   ├── services/
│   │   ├── mesh_service.dart                    # Core state engine, 15s auto-sync & Gateway BLE Bridge
│   │   ├── offline_gps_service.dart             # Native satellite GNSS wrapper (`com.bitmsg/offline_gps`)
│   │   ├── package_qr_service.dart              # Camera/gallery QR scanner & 1024x1240 PNG generator
│   │   └── package_api_client.dart              # REST client syncing with FastAPI server
│   ├── storage/
│   │   ├── database_helper.dart                 # SQLite v4 schema (messages, peers, outbox, packages, sync_queue)
│   │   └── repositories/                        # Transactional repos (`package_repository.dart`, etc.)
│   ├── transport/
│   │   ├── android/                             # flutter_blue_plus Central + Kotlin GATT Peripheral
│   │   ├── ios/                                 # Swift CoreBluetooth transport wrapper
│   │   └── mock_transport.dart                  # Desktop & unit test transport
│   └── ui/
│       ├── theme/app_theme.dart                 # Light Field UI design system (`#F6F7F9` canvas / `#FFFFFF` cards)
│       ├── widgets/                             # `LiquidGlass`, `CrisisBeaconCard`, `PackageRouteGraphic`
│       └── screens/                             # 9 screens (Onboarding, Home, Radar, Chat, Crisis Hub, Diagnostics, Package Hub/Register/Detail)
├── android/app/src/main/kotlin/com/bitmsg/bitmsg/
│   ├── MainActivity.kt                          # Wires BLE, Satellite GPS, and Package QR channels
│   ├── BleGattServer.kt & BleMethodChannelHandler.kt & BleForegroundService.kt
│   ├── OfflineGpsHandler.kt                     # Hardware LocationManager.GPS_PROVIDER channel
│   ├── QrScannerActivity.kt                     # Offline CameraX + ZXing QR viewfinder & gallery decoder
│   └── QrPackageChannelHandler.kt               # MediaStore PNG saver (`Pictures/BitmsgQR/`)
├── ios/Runner/                                  # Swift CoreBluetooth, OfflineGpsHandler & QrPackageChannelHandler
├── backend/
│   ├── server.py                                # Uvicorn launcher (0.0.0.0:8000)
│   ├── app.py                                   # FastAPI endpoints & CORS middleware
│   ├── database.py & lifecycle.py               # SQLite persistence mirroring mobile lifecycle rules
│   ├── requirements.txt                         # fastapi, uvicorn, pydantic, httpx, pytest
│   └── tests/test_package_backend.py            # Backend integration tests
└── test/                                        # 72 Flutter unit + widget tests
```

---

## Backend REST API Endpoints (`backend/app.py`)

Interactive Swagger docs are served automatically at **`http://127.0.0.1:8000/docs`** when running `backend/server.py`.

| Method | Endpoint | Purpose |
| :--- | :--- | :--- |
| `GET` | `/health` | Server health + total stored package count |
| `GET` | `/api/packages` | Filter by query (`q`), `status`, `linked_beacon_id`, or pull full bundles (`include_details=true`) |
| `POST` | `/api/packages` | Register a new relief package server-side |
| `GET` | `/api/packages/scan?code=...` | Verify scanned QR / tracking ID (enforces `403` on token mismatch) |
| `POST` | `/api/packages/sync` | Idempotently merge offline package, history & distribution events from mobile nodes |
| `GET` | `/api/packages/{identifier}` | Retrieve package details, checkpoint history & distributions |
| `PATCH` | `/api/packages/{identifier}/status` | Role-gated status transition with optional GPS coordinates & notes |
| `POST` | `/api/packages/{identifier}/confirm-delivery` | Record received/damaged/missing quantities (blocks duplicate confirmation) |
| `POST` | `/api/packages/{identifier}/distribute` | Record camp beneficiary distribution (prevents over-distribution) |

---

## Getting Started & Running Locally

### 1. Start the Central FastAPI Backend (Optional Sync Server)

```powershell
pip install -r backend/requirements.txt
python backend/server.py
```

The server listens on `http://0.0.0.0:8000` (with interactive docs at `http://127.0.0.1:8000/docs`).

### 2. Run & Build the Flutter App

> **Prerequisites:** Flutter SDK `3.10.1+` (verified on `3.47.3`), Android SDK (`API 23+`), Python `3.11+` for backend.

```powershell
# Fetch Dart dependencies (or add --offline if working disconnected)
flutter pub get

# Build & install Debug APK on a USB-connected Android phone
flutter build apk --debug
adb install -r build\app\outputs\flutter-apk\app-debug.apk

# Forward phone port 8000 to your laptop backend over USB (optional; or use Wi-Fi LAN IP in app settings)
adb reverse tcp:8000 tcp:8000

# Launch the app
adb shell am start -n com.bitmsg.bitmsg/.MainActivity
```

---

## Automated Verification Suite

All tests pass cleanly against simulated BLE transports, in-memory/temp SQLite nodes, mocked native GPS/QR channels, and an in-process FastAPI test client:

```powershell
# Static analyzer (0 errors; 2 pre-existing dependency lint infos in main.dart & mesh_identity.dart)
flutter analyze --no-fatal-infos --no-pub

# All 72 Flutter protocol, storage, gateway-bridge, and widget tests
# (Set NO_PROXY if a local HTTP proxy is active on Windows)
$env:NO_PROXY='127.0.0.1,localhost'; $env:no_proxy='127.0.0.1,localhost'
flutter test --no-pub

# All 3 FastAPI backend tests
python -m pytest backend/tests -v
```

---

## Honest Engineering Notes & Physical Limits

1. **Physical BLE Range:** Standard phone Bluetooth Low Energy covers roughly **10–100m** depending on obstacles. Long empty disaster highways without bystanders rely on offline Satellite GPS logging + Delay-Tolerant "Data Mule" transfers across passing rescue vehicles + brief highway 4G/Starlink sync pockets bridged into camp via the Edge Gateway BLE Bridge. Multi-kilometer RF links in dead zones would pair an external **LoRa / Meshtastic** transceiver over BLE.
2. **GPS Capture Model:** Hardware Satellite GNSS works offline anywhere outdoors; coordinates are currently captured on explicit **`Capture Satellite GPS`** tap or alongside lifecycle transitions (**`Auto-GPS`**) rather than running an unprompted continuous highway timer.
3. **Platform Verification Status:** Android native Kotlin code (`BleGattServer`, `OfflineGpsHandler`, `QrScannerActivity`) compiles and runs on Android hardware (`API 36` verified). iOS native Swift handlers (`BleCoreBluetoothManager.swift`, `OfflineGpsHandler.swift`, `QrPackageChannelHandler.swift`) match the channel contracts but were authored on Windows without Xcode compilation.

---

## License

Released under the [MIT License](LICENSE).
