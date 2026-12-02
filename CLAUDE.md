# TreMoRy: Project Handover for Claude Code

Wearable tremor monitoring prototype. USM capstone (School of Electrical and Electronic
Engineering, EEK425/EEE424/EEM425), Group 40, Semester 1 2026/2027.
TreMoRy = Tremor Monitoring & Summary. Companion Android app = TremorTrack.

Save this file as `CLAUDE.md` in the project root so it loads every session.

---

## 1. Context and constraints

- **Status:** proposal submitted 13 Nov 2026 (do not rewrite it). Now building the prototype.
- **Deadline:** final demo and report around **9 Jan 2027**. As of 1 Dec 2026, about 5.5 weeks remain.
- **Budget:** RM300 for the prototype.
- **End users:** physiotherapists at the Rehabilitation Clinic, Pusat Kanser Tun Abdullah
  Ahmad Badawi, USM (Dr Syamimi, Mr Akasyah, Mr Chin). They agreed to the direction.
- **Framing:** a *monitoring prototype*, NOT a diagnostic device.
- **Ethics:** use healthy student volunteers only (real patient data likely needs ethics approval).
- **Team:** Victor Leong Yue Soon (lead, software), Liong Jin Fu (integration, purchasing),
  Muhammad Faizulhakim (enclosure/mechanical), Sajidah binti Afaq Ahmed (algorithms),
  Mohamad Zaim (power circuit, budget).

## 2. What the device does

**Function 1: Continuous monitoring**
- Sensor on the forearm detects tremor; live results shown in the app.
- Outputs: dominant frequency, amplitude (RMS), tremor-band power fraction,
  severity index 1-10, % time with tremor, episode count, episode start time and duration.
- Optional alarm (buzzer) if severity is critical.

**Function 2: Test mode (standardised posture-hold assessment, not a "stress test")**
- Sequence: short rest baseline, then flexion hold ~10 s, then extension hold ~10 s.
- Buzzer beeps cue each step (patient cannot watch a screen during holds).
- Use accelerometer tilt to confirm the arm reached the target posture before the hold timer starts.
- Discard the first 1-2 s of each hold as settling time.
- Per hold: mean frequency, RMS, peak power, stability (variation of RMS).
- App shows a results screen, then PDF export.
- Confirm with the clinic which joint is moved (elbow assumed; a wrist movement would not be
  seen properly by a forearm sensor).

## 3. Hardware (current decisions)

| Item | Decision |
|---|---|
| MCU | Generic "ESP32 ESP-WROOM-32 with 0.96 inch OLED" dev board (Wemos/Lolin32-style clone). Built-in OLED, Micro-USB. |
| Sensor | Plan: GY-521 **MPU-6050** for the prototype. Team also owns a GY-6500 **MPU-6500**. |
| Sensor 1 | Forearm (anterior), AD0 = GND, address **0x68** |
| Sensor 2 (optional, add later) | Index finger, AD0 = 3V3, address **0x69**, same I2C bus |
| I2C buses | Two separate buses (the ESP32 has two I2C controllers). **Sensors: SDA = GPIO13, SCL = GPIO14** (`Wire1`, 100 kHz). **OLED: SDA = GPIO5, SCL = GPIO4** (`Wire`, used by U8g2; its Wire1 mode is an empty stub on ESP32). Separate so OLED redraws (36.5 ms per full frame at 400 kHz, measured) never block 100 Hz sampling. GPIO21/22 are not broken out on this board. |
| Display | Onboard 0.96 inch OLED (SSD1306) at **0x3C**, SDA GPIO5 / SCL GPIO4 (confirmed by I2C scan, 2 Dec 2026). GPIO16 pulsed LOW then HIGH at start-up as OLED reset (harmless if not needed). |
| Broken-out pins | Left: SVP(36, ADC1), 25, 26, SD1(8)/CMD(11)/SD0(7)/CLK(6) (flash, never use), 3V3, GND, 5V. Right: SVN(39, ADC1), 16, 5, 4, 0, 2, 14, 12, 13, 15, RX(3), TX(1), 3V3, GND, GND, Vin(5V, check it is the same net as the left 5V). USB chip: CP210x. |
| Buzzer | **TMB12A05** active magnetic buzzer (5 V, ~2.4 kHz, ~30 mA, 12 mm) on **GPIO25** via NPN transistor (2N2222A or BC547), 1 kOhm base resistor, 10 kOhm base pull-down. Active = built-in oscillator: firmware switches it on/off (no PWM tones). Coil type, so keep flyback diode D1. |
| Power | **4 x AA alkaline** via SPST switch and series diode **D2 (1N4001)** to the dev board **5V pin**: ~5.6 V fresh, ~4.4 V when cells reach 1.3 V. Changed from 3 x AA (3 Dec 2026): the board's regulator is an AMS1117-3.3 ("1117 33" on the back), which needs ~4.4 V in; 3 x AA (3.6-4.5 V) would brown out early. D2 drops ~0.7 V so fresh cells stay below ~5.7 V, and also blocks reverse polarity and USB back-feeding. Never connect USB and battery at the same time. Never feed the battery to the 3V3 pin. |
| Mounting | ESP32 + battery on the upper arm (velcro). Thin flexible wire to the forearm sensor across the elbow, with strain relief and a removable 4-pin connector. Short twisted SDA/SCL pairs, I2C at 100 kHz. |

**Sensor driver rule:** use **register-level `Wire1` reads** (sensor bus), not the Adafruit MPU6050 library.
Accept WHO_AM_I (reg 0x75) = **0x68 (MPU-6050) or 0x70 (MPU-6500)**, since cheap "6050"
modules are often 6500s and the Adafruit library rejects 0x70. Data registers 0x3B-0x48 are the
same on both. Low-pass config differs slightly (6500 has ACCEL_CONFIG2 at 0x1D).

**Avoid these GPIOs:** strapping pins 0, 2, 12, 15; flash pins 6-11 (S1/CM/S0/CL); 34-39 are input only;
4, 5, 16 belong to the OLED. Free: 25 (buzzer), 26, 13/14 (sensor I2C). Battery divider: GPIO34 is not
broken out, use GPIO36 (SVP) or GPIO39 (SVN), TBC.

## 4. Schematic (KiCad, done except pin confirmation)

Located in `hardware/`. Drawn with the ESP32-WROOM-32 module symbol (stand-in for the dev
board) and MPU-6050 chip symbols as stand-ins for the GY-521 modules.
- Power: BT1 (4xAA) -> SW2 -> +5V (note: to dev board 5V pin), BT1 negative -> GND.
- U1 VDD = +3V3 (dev board regulator output), feeds U2/U3 VDD and VLOGIC.
- I2C: sensor bus labels SDA (IO13) and SCL (IO14) shared by U1, U2, U3. The OLED bus (IO5/IO4) is
  inside the dev board, not drawn (add a note).
- U2 (forearm) AD0 -> GND; U3 (finger) AD0 -> +3V3; unused sensor pins no-connect.
- Buzzer: +5V -> BZ1 -> Q1 collector, Q1 emitter -> GND, IO25 (BUZ_CTRL) -> R1 1k -> Q1 base.
- Power: BT1 (4xAA alkaline) -> SW2 -> D2 (1N4001, cathode to +5V) -> +5V (dev board 5V pin).
- Buzzer: TMB12A05 with D1 (1N4148) across it; Q1 2N2222A, R1 1k, R2 10k base pull-down.
- PWR_FLAGs on +5V, GND, +3V3. ERC: 0 errors, 0 warnings (3 Dec 2026). PDF in docs/tremory.pdf.
- Optional later: J1 connector for the forearm cable; battery divider into IO36/IO39.
- 5V pin, add notes (onboard OLED on IO5/IO4 inside the dev board), change the SDA/SCL labels to IO13/IO14, export PDF.
- Claude Code should NOT edit the KiCad files.

## 5. Firmware plan (PlatformIO, Arduino framework)

`firmware/platformio.ini` (current):
```ini
[env:esp32dev]
platform = espressif32
board = esp32dev
framework = arduino
monitor_speed = 921600
upload_speed = 115200
monitor_filters = esp32_exception_decoder
lib_deps =
    olikraus/U8g2@^2.35.0
    kosme/arduinoFFT@^2.0.0
    h2zero/NimBLE-Arduino@^2.1.0
```
Add libraries only when needed: `h2zero/NimBLE-Arduino` (BLE), `kosme/arduinoFFT` (FFT),
`olikraus/U8g2` (OLED). Do not add the Adafruit MPU6050 library.

Upload: click the -> button in VS Code; hold BOOT if it hangs at "Connecting...".
Install CH340 or CP210x driver if no COM port appears. Use a data USB cable.

**Signal chain:**
1. Fixed **100 Hz** sampling via hardware timer or `vTaskDelayUntil` (not `delay()`).
2. Sensor internal low-pass on; accelerometer range +/-4 g, gyro +/-500 dps, DLPF_CFG 3 (~44 Hz).
3. Band-pass about **3-12 Hz** (tremor band; voluntary movement is below ~3 Hz).
4. Hann window, FFT on a **2.5-5 s sliding window**.
5. Features: dominant frequency, RMS of band-passed accel plus gyro RMS, tremor-band power
   fraction, severity 1-10 (calibrated later with volunteers).
6. Send results to the phone at **1-2 Hz** over BLE.
7. OLED redraws must never block sampling (use a separate task or low update rate).

**Firmware structure (as built):**
- `samplingTask` (priority 5, core 1): `vTaskDelayUntil` every 10 ms, reads the sensor
  (MPU-6050/6500 via mpu.h on Wire1; SimSensor only if kForceSimSensor = true), sends `ImuSample` (n, t_us, accel g, gyro dps) to a queue.
- `processingTask` (priority 2, core 1): handles BLE commands (the only task that changes the
  device state), band-pass (`bandpass.h`), 400-sample ring buffer + features every 50 samples
  from n = 499 (`features.h`), sends `R` messages while monitoring.
- NimBLE runs on core 0 (`ble_link.h`); BLE callbacks only post commands to a queue.
- Settings in `config.h`, copied from `analysis/tremor.py` CONFIG (keep identical).
- Serial at 921600 baud. `kSerialRawLog = true` prints raw CSV + `F` lines for
  `capture_serial.py` / `compare_features.py`; `false` prints a readable log.

**Firmware steps, in order:**
1. ~~"TreMoRy is alive" serial test + I2C scanner~~ Done 2 Dec 2026: OLED found at 0x3C on SDA5/SCL4
   (GPIO16 pulsed as OLED reset). OLED hello with U8g2 also works (36.5 ms per full frame at 400 kHz).
   Sensor 0x68 + WHO_AM_I still to confirm on SDA13/SCL14 after soldering.
2. WHO_AM_I read + raw accel/gyro logging at 100 Hz to serial as CSV
   (`t_ms,ax,ay,az,gx,gy,gz` in g and dps). Check timestamps are evenly spaced.
3. ~~Port the validated Python algorithm to C++~~ Done 2 Dec 2026 (simulated sensor): band-pass
   matches SciPy within 8 µg; all 129 windows give identical frequency and tremor flag vs
   tremor.analyse(); features take 6.0 ms per 0.5 s window. Scripts: capture_serial.py,
   compare_filter.py, compare_features.py.
4. ~~BLE service (NimBLE)~~ Done 2 Dec 2026 for monitoring (simulated sensor), tested with nRF
   Connect on iOS: START_MON/STOP/errors/disconnect all correct. BLE notifications add up to
   0.7 ms sampling jitter (no lost samples). START_TEST answers E,UNKNOWN_CMD until step 5.
5. Test mode state machine with buzzer cues.
6. OLED display, second sensor, battery voltage reading (optional divider into GPIO36 or GPIO39, TBC).

## 6. BLE (replaces Wi-Fi/MQTT from the proposal)

Reason: lower power, simpler pairing, no router or internet needed in a clinic.

**Full specification: `docs/ble_protocol.md` (version 1, draft 2 Dec 2026).** Firmware and app
must both follow that file. Any change there = bump the protocol version and update both sides.

Summary:
- ESP32 = BLE peripheral (NimBLE), phone = central (flutter_blue_plus). One phone at a time.
- Advertised name `TreMoRy-XXXX` (last 4 hex digits of the MAC).
- Advertising contains the name only (name + 128-bit UUID exceed 31 bytes); the app finds the
  device by the name prefix `TreMoRy-`. XXXX = last 4 hex digits of the Bluetooth MAC.
- One service `b6f20001-3c8a-4e5d-9f17-2a4c6e8d0b31` with five characteristics:
  - LIVE (notify): live result `R,...` at 2 Hz while monitoring or testing
  - TEST_RESULT (notify, read): result of each test phase `H,...`
  - STATUS (notify, read): state, test step and countdown, errors `S,...` / `E,...`
  - COMMAND (write): `START_MON`, `START_TEST`, `STOP`, `BEEP`
  - INFO (read): protocol/firmware version, sensor type (`MPU6050`/`MPU6500`/`SIM`/`NONE`), battery
- Format: ASCII text, comma-separated, type letter first, max 60 bytes per message.
  App must request MTU >= 64 (firmware prefers 247).
- Live result fields: seq, t_ms, freq (Hz), RMS accel (mg), RMS gyro (dps), band power (%),
  tremor flag (0/1), severity (0 until calibrated, then 1-10).
- App shows "--" for frequency when the tremor flag is 0.
- On disconnect the device stops and returns to IDLE.
- Test timing (rest 10 s, move 5 s, holds 10 s, discard 2 s, posture timeout 15 s) is TBC with the clinic.

## 7. App (Flutter, Android)

Packages in use: `fl_chart`, `sqflite` + `path`, `share_plus` + `path_provider`.
Still to add: `flutter_blue_plus` + `permission_handler` (real device), `pdf` + `printing` (report).
State is handled with plain StatefulWidgets (no provider/riverpod), kept simple on purpose.
Test on a real phone for BLE (emulator has no Bluetooth).

Built so far (with a mock device that sends real protocol strings): live monitoring (values,
30 s charts, % time with tremor, episodes, lost messages, elapsed clock), test mode (steps,
countdown, results), history (SQLite, swipe to delete, detail screens), CSV export via the
Share sheet. Still to do: scan/connect screen + real BLE source, PDF export.
Keep it simple for physiotherapists and caregivers.

Setup (Windows): Flutter 3.50, Android Studio, VS Code, Git, PlatformIO installed; NDK
28.2.13676358 installed; emulator Medium_Phone_API_37.0 works. Analysis: run the app's
CSV export through `analysis/analyse_app_export.py`.

## 8. Analysis (Python)

Purpose: design and prove the algorithm on the PC before porting it, and produce report results.
Tools: numpy, scipy, pandas, matplotlib (or Jupyter).
- Load CSV logs, apply band-pass, FFT, compute features, plot signals and spectra.
- Serve as the reference ("answer key") for the C++ port.
- Calibrate the 1-10 severity scale from volunteer recordings.
- Validation: known-frequency source (vibration motor or speaker platform at 3-12 Hz),
  comparison with a phone IMU app, volunteers mimicking tremor to a metronome.
  Report frequency error and repeatability.

## 9. Project folder layout

```
TreMoRy/
  CLAUDE.md
  README.md
  firmware/   PlatformIO project
  app/        Flutter project (flutter create app)
  analysis/   Python scripts, CSV logs
  hardware/   KiCad schematic, wiring diagrams
  docs/       ble_protocol.md, report notes, photos
```
Add a `.gitignore` for `.pio/`, `build/`, `.dart_tool/`, `.idea/`, `*.lock` files as appropriate.

## 10. Timeline (work back from 9 Jan 2027)

| Phase | Dates | Gate |
|---|---|---|
| 0 Setup | to 3 Dec | Board uploads code; flutter doctor clean; parts ordered |
| 1 Raw data | 4-8 Dec | Clean, evenly spaced 100 Hz CSV from the forearm sensor |
| 2 Algorithm (Python) | 7-13 Dec | Correct frequency on known recordings |
| 3 Port + BLE + minimal app | 10-20 Dec | Shake sensor, app shows frequency/amplitude live |
| 4 Test mode | 21-27 Dec | Full test runs to a results screen |
| 5 Validation + calibration + PDF | 28 Dec-3 Jan | Error and repeatability numbers |
| 6 Freeze | 4-9 Jan | No new features; rehearse demo; backup if BLE fails |

**Cut first if behind:** finger sensor, PDF export, episode count/start time, OLED polish.
**Never cut:** live frequency and amplitude, test mode flow, validation numbers.

## 11. Changes from the submitted proposal (must be justified in the report)

- BLE instead of Wi-Fi/MQTT and web dashboard.
- 4 x AA alkaline + series diode instead of LiPo + TP4056 (safer, no protection circuit needed).
- 3 x AA was planned first but rejected: the board's AMS1117 regulator needs ~4.4 V input.
- ESP32 board with built-in 0.96 inch OLED instead of a separate 1.3/2.42 inch OLED.
- Test protocol: rest baseline + flexion + extension holds, buzzer cues.
- NPN transistor buzzer driver added.
- Sensor may be MPU-6500 if used instead of MPU-6050 (pin/register compatible, lower noise).
- Known proposal errors (do not fix in proposal, just be aware): cost table RM100.35 lists
  4 sensors, 1.3 inch OLED, AA batteries; Section 4.3 text mentions a PV panel from another project.

## 12. Open items right now

1. ~~Run the I2C scan~~ Done 2 Dec 2026: OLED at 0x3C on SDA5/SCL4. Still to confirm: sensor at 0x68
   and its WHO_AM_I on SDA13/SCL14, after the headers are soldered.
2. ~~Finalise SDA/SCL~~ Decided: sensors on their own bus, SDA13/SCL14. Update the KiCad labels.
3. ~~Confirm buzzer type~~ Decided: TMB12A05 (active, magnetic, 5 V). Still to confirm:
   transistor part number (2N2222A or BC547) and its leg order.
4. Order any missing parts (~~sensors, jumper and thin flexible wire~~, ~~4xAA holder with switch~~,
   ~~transistors~~, velcro, 1N4001 diode for D2, 1N4148 diode for D1, ~~TMB12A05 buzzer~~).
5. ~~Define docs/ble_protocol.md~~ Done (v1 draft, 2 Dec 2026).
6. Check course rules on AI tool use; note usage in the report.
7. OLED screens: deferred (decide at firmware step 6). Proposal: start-up (sensor, battery), Idle
   (TreMoRy-XXXX, phone connected?), Monitoring (big freq or "--", RMS mg, TREMOR, elapsed time;
   doubles as demo backup if BLE fails), Test (step + big countdown), Errors. Own low-priority
   task, 2 Hz redraw. Open: live values vs status only, show severity, blank screen to save battery.
8. Android phone for app testing: the app cannot be built for iPhone (needs a Mac) and the
   emulator has no Bluetooth. Find a teammate's Android or plan test sessions with the borrowed
   demo phone. Firmware BLE can be tested with nRF Connect on iOS.
9. BLE notify causes up to 0.7 ms sampling jitter. Acceptable for now; if real-sensor results
   suffer, switch to the MPU's own 100 Hz clock + FIFO.

## 13. How to work with me (rules for Claude Code)

- Work in small, testable steps. I test everything on the real hardware.
- Explain the code and the reasoning so I can defend it in the report and demo.
- Do not invent pin numbers or hardware facts; mark anything unconfirmed as TBC and ask.
- Keep firmware, app and docs consistent with this file; update this file when a decision changes.
- Prefer simple, readable code over clever code.
