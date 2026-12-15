<h1 align="center">MediRoutine Next</h1>

<p align="center">
  <b>Family medication companion for Android — Flutter client and hardened FastAPI backend (<code>BackendNext</code>) for dose reminders, prescription review, doctor &amp; pharmacy search, voice assistance, and a QR-shared medical vault.</b>
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-Android-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-Flutter%20Client-0175C2?logo=dart&logoColor=white">
  <img alt="Python" src="https://img.shields.io/badge/Python-3.12-3776AB?logo=python&logoColor=white">
  <img alt="FastAPI" src="https://img.shields.io/badge/FastAPI-BackendNext-009688?logo=fastapi&logoColor=white">
  <img alt="Firebase" src="https://img.shields.io/badge/Firebase-Auth%20%2B%20Firestore-FFCA28?logo=firebase&logoColor=black">
</p>

---

## Overview

**MediRoutine Next** is the streamlined, production-hardened iteration of [MediRoutine](https://github.com/dhruvsarohaa/MediRoutine). It pairs a native Android Flutter client (`flutter_app/`) with a dedicated FastAPI service (`BackendNext/`) handling authenticated search, prescription parsing, voice assistance, and temporary QR-beamed medical vault sharing.

| Capability | What it covers |
|---|---|
| **Family schedule & reminders** | Daily dose timeline, family member filters, dosage/frequency/time scheduling, and Firestore-backed family sync (`family_invite.py`) |
| **Prescription scanner** | Server-side prescription image review and structured medication extraction (`prescription.py`, `gemini.py`) |
| **Voice assistant & live transcription** | Spoken medication and health queries with policy guardrails and WebSocket live transcription (`voice.py`, `claude_voice.py`, `voice_policy.py`, `live_transcription.py`) |
| **Doctor, pharmacy & camp discovery** | Area and specialty search backed by OpenStreetMap India datasets, published sources, pharmacy stock checks, and health camps (`doctors.py`, `pharmacies.py`, `pharmacy_stock.py`, `camps.py`, `places.py`) |
| **Medical vault & QR sharing** | Encrypted record storage, backups, and temporary QR web viewer for sharing selected records (`vault.py`, `vault_store.py`, `vault_backup.py`, `vault_web/`) |
| **Government schemes & privacy controls** | Searchable Indian healthcare schemes plus dedicated privacy policy & account-deletion endpoints (`privacy.py`, `privacy_web/`) |

---

## Inside the app

| Home | Add medicine | Government schemes |
|:---:|:---:|:---:|
| <img src="docs/screenshots/home.png" width="254" alt="Home screen with next medicine and today's schedule"> | <img src="docs/screenshots/add-medicine.png" width="254" alt="Medicine form with dosage, frequency and reminder time"> | <img src="docs/screenshots/schemes.png" width="254" alt="Search and filters for government schemes"> |

| Family schedule | Find doctors | Medical vault |
|:---:|:---:|:---:|
| <img src="docs/screenshots/schedule.png" width="254" alt="Schedule in dark mode with family filters"> | <img src="docs/screenshots/doctors.png" width="254" alt="Doctor search by area and specialty in dark mode"> | <img src="docs/screenshots/vault.png" width="254" alt="Empty medical vault in dark mode"> |

These screenshots are rendered by the [Flutter golden widget tests](flutter_app/test/golden/parity_renders_test.dart) using synthetic profiles and a fixed clock.

---

## Repository structure

```text
.
├── BackendNext/
│   ├── app.py                 FastAPI application factory & routes
│   ├── auth.py                Firebase Auth token verification
│   ├── prescription.py        Prescription scanning & structured extraction
│   ├── voice.py               Voice query pipeline, policy & live transcription
│   ├── doctors.py             Doctor directory search (OSM India + published sources)
│   ├── pharmacies.py          Pharmacy search & stock lookup
│   ├── camps.py               Health camp discovery
│   ├── vault.py               Encrypted medical vault, backups & QR web beam
│   ├── family_invite.py       Family group invite & sync support
│   ├── privacy.py             Privacy policy & account deletion routes
│   ├── settings.py            Environment configuration
│   ├── Dockerfile             Python 3.12-slim container build
│   └── tests/                 Pytest suites across all backend modules
├── flutter_app/               Flutter Android client (backendNext flavor, golden tests, Firestore rules)
├── docs/screenshots/          Widget-rendered application screenshots
└── .github/dependabot.yml     Weekly dependency updates (Python, Dart, Android)
```

---

## Run locally

Requires **Python 3.12**, a **Flutter SDK** matching [`flutter_app/pubspec.yaml`](flutter_app/pubspec.yaml), **JDK 21**, and an **Android SDK**.

### 1. BackendNext (FastAPI)

```powershell
# PowerShell (Windows)
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r BackendNext/requirements-dev.txt
.\.venv\Scripts\python.exe -m pytest BackendNext/tests
.\.venv\Scripts\python.exe -m uvicorn BackendNext.app:create_app --factory --host 127.0.0.1 --port 8100 --no-access-log
```

```bash
# macOS / Linux
python3.12 -m venv .venv
source .venv/bin/activate
pip install -r BackendNext/requirements-dev.txt
pytest BackendNext/tests
uvicorn BackendNext.app:create_app --factory --host 127.0.0.1 --port 8100 --no-access-log
```

Verify the server at `http://127.0.0.1:8100/health`.

- Set `FIREBASE_AUTH_PROJECT` to your Firebase development project before starting authenticated services.
- Configure optional AI and integration keys via the server environment variables documented in [`BackendNext/settings.py`](BackendNext/settings.py), or point `MEDIROUTINE_NEXT_ENV_FILE` to a protected `.env` outside this checkout.
- Keep all provider keys server-side and use a development vault directory outside the repository.

### 2. Android client (Flutter)

1. Register `com.mediroutine.mediroutine.backendnext` in your Firebase development project, enable anonymous sign-in, and deploy [`flutter_app/firestore.rules`](flutter_app/firestore.rules).
2. Place your development `google-services.json` at `flutter_app/android/app/src/backendNext/google-services.json` (the analyzer and widget tests can run without it).
3. In a second terminal with an Android device connected over USB:

```bash
cd flutter_app
flutter pub get --enforce-lockfile
flutter analyze
flutter test
adb reverse tcp:8100 tcp:8100
flutter run --flavor backendNext --dart-define=API_BASE_URL=http://127.0.0.1:8100 --dart-define=USE_FAMILY_BACKEND=false
```

Use an HTTPS backend URL for release builds and live voice transcription. Release signing requires local signing properties and a private keystore (not distributed in this repository).

---

## Security & sensitive data

- Use synthetic data for tests, screenshots, and issue reports; never commit prescriptions, medical records, account identifiers, logs, or vault backups.
- Run `gitleaks git . --redact` before pushing and review staged files and images.
- Dependabot checks Python, Dart, and Android manifests weekly (`.github/dependabot.yml`).
- Production credentials, deployment configs, signing keys, and release binaries are intentionally excluded.

## Related repositories

- [MediRoutine](https://github.com/dhruvsarohaa/MediRoutine) — full multi-platform hackathon repository (Flutter + FastAPI + Graphiti + GLM-OCR)
- [medalert-swift](https://github.com/dhruvsarohaa/medalert-swift) — native SwiftUI / SwiftData iOS port

## Credits

Directory data includes [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) under the Open Database License (ODbL). Nunito is distributed under the [SIL Open Font License](flutter_app/assets/fonts/nunito/OFL.txt).

## Author

**Dhruv Saroha** · [@dhruvsarohaa](https://github.com/dhruvsarohaa)
