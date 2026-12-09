# TreMoRy

Wearable tremor monitoring prototype (TreMoRy = Tremor Monitoring & Summary) with the Android
app **TremorTrack**. USM capstone, School of Electrical and Electronic Engineering, Group 40,
Semester 1 2026/2027. A monitoring prototype, **not a diagnostic device**.

## What it does
- An MPU-6050 motion sensor at the wrist, read 100 times per second by an ESP32.
- The ESP32 filters the signal to the tremor band (3-12 Hz) and, every 0.5 s, computes the
  dominant tremor frequency (Hz) and amplitude (mg = milli-g, thousandths of Earth's gravity).
- Results go to the phone over Bluetooth Low Energy and are also shown on the device's 1.3" OLED.
- Test mode: a guided posture-hold test (rest, flexion, extension; 30 s each) with buzzer cues;
  results as a table, CSV and PDF.

## Folders

| Folder | Contents |
|---|---|
| `firmware/` | ESP32 firmware (PlatformIO, Arduino framework) |
| `app/` | TremorTrack Android app (Flutter) |
| `analysis/` | Python reference algorithm, recordings, validation scripts |
| `hardware/` | KiCad schematic (rev 4) |
| `docs/` | BLE protocol, measurements, app handover, schematic PDFs |

## Getting started
Open `TreMoRy.code-workspace` in VS Code and install the recommended extensions.

**App** (Flutter 3.50+ and Android Studio). Demo mode works without the device:
```
cd app
flutter pub get
flutter run
```

**Firmware** (PlatformIO extension): open a file from the `firmware` section of the workspace,
click Upload (->), then the Serial Monitor (921600 baud).

**Analysis** (Python 3):
```
cd analysis
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
```

## Key documents
- `docs/ble_protocol.md`: device <-> app protocol (version 2)
- `docs/handover_app.md`: app structure and rules for new app features
- `docs/tremory_rev4.pdf`: schematic
- `docs/power_measurements.md`, `docs/tilt_measurements.md`: bench measurements
- `CLAUDE.md`: full project notes and decisions

## Status (9 Dec 2026)
Firmware 0.6.0, protocol v2, schematic rev 4. Board frequency matches a phone IMU within
0.0015 Hz (3-6 Hz). In progress: PCB (Liong Jin Fu), enclosure (Muhammad Faizulhakim),
AI summary in the app (Mohamad Zaim).

## Team
- Victor Leong Yue Soon (Lead, Software)
- Liong Jin Fu (PCB, Wiring)
- Mohamad Zaim Bin Mohd Zu (AI Integration)
- Sajidah Binti Afaq Ahmed (Administration)
- Muhammad Faizulhakim Bin Mohd Faizam (Enclosure)