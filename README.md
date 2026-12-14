# MediRoutine

MediRoutine helps families organize medicine reminders, review scanned prescriptions, find nearby doctors and share selected records with a temporary QR code. The Android app is built with Flutter. The FastAPI service in [BackendNext](BackendNext) handles authenticated requests for search, voice, prescription reading and the medical vault.

## Inside the app

| Home | Add medicine | Government schemes |
|:---:|:---:|:---:|
| <img src="docs/screenshots/home.png" width="254" alt="Home screen with next medicine and today's schedule"> | <img src="docs/screenshots/add-medicine.png" width="254" alt="Medicine form with dosage, frequency and reminder time"> | <img src="docs/screenshots/schemes.png" width="254" alt="Search and filters for government schemes"> |

| Family schedule | Find doctors | Medical vault |
|:---:|:---:|:---:|
| <img src="docs/screenshots/schedule.png" width="254" alt="Schedule in dark mode with family filters"> | <img src="docs/screenshots/doctors.png" width="254" alt="Doctor search by area and specialty in dark mode"> | <img src="docs/screenshots/vault.png" width="254" alt="Empty medical vault in dark mode"> |

These screenshots were rendered by the [Flutter widget tests](flutter_app/test/golden/parity_renders_test.dart) with fictional profiles and a fixed clock. Demo entries are illustrations only.

## Run locally

Use Python 3.12, a Flutter SDK that supports the [Dart constraint](flutter_app/pubspec.yaml), JDK 21 and an Android SDK. Start from the repository root. The commands below use PowerShell.

### BackendNext

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r BackendNext/requirements-dev.txt
.\.venv\Scripts\python.exe -m pytest BackendNext/tests
.\.venv\Scripts\python.exe -m uvicorn BackendNext.app:create_app --factory --host 127.0.0.1 --port 8100 --no-access-log
```

Check `http://127.0.0.1:8100/health`. Set `FIREBASE_AUTH_PROJECT` to your development project before starting authenticated services. For optional integrations, supply the corresponding server environment variables described in [settings.py](BackendNext/settings.py). You can point `MEDIROUTINE_NEXT_ENV_FILE` at a protected file outside this checkout. Keep provider keys on the server. Use a separate development vault directory outside the repository.

### Android

Register `com.mediroutine.mediroutine.backendnext` in your own Firebase development project, enable anonymous sign-in and configure Firestore with the [family access rules](flutter_app/firestore.rules). Place your development `google-services.json` in `flutter_app/android/app/src/backendNext/`. The Android app uses Firebase's native configuration. The analyzer and widget tests can run without this file.

In a second terminal with a USB device connected, run

```powershell
cd flutter_app
flutter pub get --enforce-lockfile
flutter analyze
flutter test
adb reverse tcp:8100 tcp:8100
flutter run --flavor backendNext --dart-define=API_BASE_URL=http://127.0.0.1:8100 --dart-define=USE_FAMILY_BACKEND=false
```

Use an HTTPS endpoint for release builds and live voice transcription. Release signing requires local signing properties and a private keystore. This repository does not distribute them.

## Handling sensitive data

- Use synthetic data for tests, screenshots and issue reports. Keep prescriptions, medical records, account identifiers, logs and vault backups out of Git.
- Run `gitleaks git . --redact` before pushing. Review the staged file list and all images separately.
- Dependabot checks the Python, Dart and Android dependency manifests weekly. Review updates before merging.
- This repository contains the Flutter client and BackendNext only. Production credentials, deployment configuration, binaries and prior Git history are excluded.

## Credits

Directory data includes [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) under the Open Database License. Nunito is distributed under the [SIL Open Font License](flutter_app/assets/fonts/nunito/OFL.txt).

