# TreMoRy

Wearable tremor monitoring prototype (TreMoRy = Tremor Monitoring & Summary) with the Android
app **TremorTrack**. USM capstone, School of Electrical and Electronic Engineering, Group 40,
Semester 1 2026/2027. A monitoring prototype, **not a diagnostic device**.

## What it does
- An MPU-6050 motion sensor at the wrist, read 100 times per second by an ESP32.
- The ESP32 filters the signal to the tremor band (3-12 Hz) and, every 0.5 s, computes the
  dominant tremor frequency (Hz) and amplitude (mg = milli-g, thousandths of Earth's gravity).
- Results go to the phone over Bluetooth Low Energy and are also shown on the device's 1.3" OLED.
- Two guided tests with buzzer cues, 30 s per phase; results as a table, CSV and PDF:
  - **Flexion/extension test:** rest, flexion, extension (about 1 min 45 s)
  - **Cup test:** empty hand, cup in front, cup near the mouth (2 min)
- The app works fully offline.

## Folders

| Folder | Contents |
|---|---|
| `firmware/` | ESP32 firmware (PlatformIO, Arduino framework) |
| `app/` | TremorTrack Android app (Flutter) |
| `analysis/` | Python reference algorithm, recordings, validation scripts |
| `hardware/` | KiCad schematic (rev 4) and PCB, 3D-printed enclosure (`enclosure/v2`) |
| `docs/` | BLE protocol, measurements, app handover, schematic PDFs |

## Getting started
Open `TreMoRy.code-workspace` in VS Code and install the recommended extensions.

**App** (Flutter 3.50+ and Android Studio). Demo mode works without the device:
```
cd app
flutter pub get
flutter run
```
Install on a phone: `flutter run --release`. The app and firmware must use the same protocol version.

**Firmware** (PlatformIO extension): open a file from the `firmware` section of the workspace,
click Upload (->), then the Serial Monitor (921600 baud).

**Analysis** (Python 3):
```
cd analysis
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
```

## Key documents
- `docs/ble_protocol.md`: device <-> app protocol (version 3)
- `docs/handover_app.md`: app structure (written 9 Dec 2026, before the Cup test)
- `docs/handover_ai_summary.md`: record of the AI summary, now removed
- `hardware/enclosure/v2/TreMoRy_3D_viewer.html`: 3D view of the enclosure, opens in a browser
- `docs/tremory_rev4.pdf`: schematic
- `docs/power_measurements.md`, `docs/tilt_measurements.md`: bench measurements
- `CLAUDE.md`: full project notes and decisions

## Status (30 Dec 2026)
Firmware 0.7.0, protocol v3, schematic rev 4, enclosure v2. Both guided tests work with the app and
the real device. Board frequency matches a phone IMU within 0.0015 Hz (3-6 Hz).
- The Cup test was added at the request of the IPPT doctor.
- An AI summary was built and tested, then removed on a doctor's advice (Git tag `with-ai-summary`).
- The arm position is confirmed by the physiotherapist; an automatic posture check is future work.

## Team
- Victor Leong Yue Soon (Lead, Software)
- Liong Jin Fu (PCB, Wiring)
- Mohamad Zaim Bin Mohd Zu (AI Integration)
- Sajidah Binti Afaq Ahmed (Administration)
- Muhammad Faizulhakim Bin Mohd Faizam (Enclosure)