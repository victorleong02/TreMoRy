# TreMoRy: Project Handover for Claude Code

Wearable tremor monitoring prototype. USM capstone (School of Electrical and Electronic
Engineering, EEK425/EEE424/EEM425), Group 40, Semester 1 2026/2027.
TreMoRy = Tremor Monitoring & Summary. Companion Android app = TremorTrack.

Save this file as `CLAUDE.md` in the project root so it loads every session.

---

## 1. Context and constraints

- **Status:** proposal submitted 13 Nov 2026 (do not rewrite it). Prototype built; code freeze 4 Jan 2027.
- **Deadlines:** design competition **6 Jan 2027**; individual presentation 4-8 Jan; report, minutes and
  logbook **8 Jan 2027**.
- **Budget:** RM300 for the prototype.
- **End users:** physiotherapists at the Rehabilitation Clinic, Pusat Kanser Tun Abdullah
  Ahmad Badawi, USM (Dr Syamimi, Mr Akasyah, Mr Chin). They agreed to the direction.
- **Framing:** a *monitoring prototype*, NOT a diagnostic device.
- **Ethics:** use healthy student volunteers only (real patient data likely needs ethics approval).
- **Team:** Victor Leong Yue Soon (Lead, Software), Liong Jin Fu (PCB, Wiring), Mohamad Zaim Bin Mohd Zu (AI Integration), Sajidah Binti Afaq Ahmed (Administration), Muhammad Faizulhakim Bin Mohd Faizam (Enclosure)

## 2. What the device does

**Function 1: Continuous monitoring**
- One sensor at the wrist detects tremor; live results shown in the app.
- Outputs: dominant frequency (Hz), amplitude (RMS, mg = milli-g), tremor-band power fraction,
  % time with tremor, episode count. No severity scale (clinic, 9 Dec 2026: the doctor interprets).

**Function 2: Flexion/extension test (standardised posture-hold assessment, not a "stress test")**
- Sequence (clinic, 9 Dec 2026): 5 s get ready, rest 30 s, 5 s get ready, flexion hold 30 s,
  5 s get ready, extension hold 30 s (about 1 min 45 s).
- Buzzer cues: 2 short = get ready, 1 long = measuring starts, 3 = done.
- The physiotherapist confirms the arm position. Automatic posture check by tilt (F6) is a stub that
  always passes: future work, do not add before the demo.
- Discard the first 2 s of each phase as settling time (28 s analysed).
- Per hold: mean frequency, RMS, peak power, stability (variation of RMS).
- App shows a results screen, then PDF export.
- Confirm with the clinic which joint is moved (elbow assumed; a wrist movement would not be
  seen properly by a forearm sensor).

**Function 3: Cup test (requested by the IPPT Bertam doctor, Dec 2026; separate from Function 2)**
- Sequence: 10 s get ready, empty hand 30 s, 10 s break, cup in front 30 s, 10 s break, cup near the
  mouth 30 s (2 min). No drinking, no posture check. Same buzzer cues, first 2 s discarded.
- Results per hold as in Function 2, compared with the empty hand. No score.
- Cup: ordinary empty porcelain mug, held by the handle, same mug every time; record its weight.
- The sensor measures the wrist, not the cup. Positions, mug and hand: to be confirmed with the doctor.

## 3. Hardware (current decisions)

| Item | Decision |
|---|---|
| MCU | **30-pin ESP32 DevKit** (ESP-32 module, USB-C, CP2102 USB-serial, headers soldered). Replaced the Lolin32-OLED clone on 3 Dec 2026. |
| Sensor | GY-521 **MPU-6050** (WHO_AM_I 0x68 confirmed 3 Dec 2026). Team also owns a GY-6500 **MPU-6500** (driver accepts both). |
| Sensor 1 | **Wrist** (team decision 9 Dec 2026; exact spot TBC: watch position or back of the hand), AD0 = GND, address **0x68** |
| Sensor 2 | **Dropped** 9 Dec 2026 (one sensor only; removed from the schematic in rev 4). Was: index finger, 0x69. |
| I2C buses | Two separate buses (the ESP32 has two I2C controllers). **Sensors: SDA = GPIO13, SCL = GPIO14** (`Wire1`, 100 kHz). **OLED: SDA = GPIO21, SCL = GPIO22** (`Wire`, 400 kHz). Separate so OLED redraws (36.2 ms per full frame, measured) never block 100 Hz sampling. |
| Display | External **1.3 inch 128x64 OLED** module (M130-12864-4V; pins VCC, GND, SCL, SDA; no reset pin), controller **SH1106** (U8g2 `U8G2_SH1106_128X64_NONAME_F_HW_I2C`), address **0x3C**, powered from 3V3. Confirmed by I2C scan 3 Dec 2026. |
| Broken-out pins | Left (top to bottom): EN, VP(36), VN(39), D34, D35, D32, D33, D25, D26, D27, D14, D12, D13, GND, VIN. Right: D23, D22, TX0(1), RX0(3), D21, D19, D18, D5, TX2(17), RX2(16), D4, D2, D15, GND, 3V3. Flash pins are not broken out. |
| Buzzer | **TMB12A05** active magnetic buzzer (5 V, ~2.4 kHz, ~30 mA, 12 mm) on **GPIO25** via NPN transistor (2N2222), 1 kOhm base resistor, 10 kOhm base pull-down. Active = built-in oscillator: firmware switches it on/off (no PWM tones). Coil type, so keep flyback diode D1. |
| Power | **4 x AA alkaline** via SPST switch and series diode **D2 (1N4001)** to the DevKit **VIN pin**: ~5.6 V fresh, ~4.4 V when cells reach 1.3 V. Changed from 3 x AA (3 Dec 2026): the board's regulator is a 1117-type 3.3 V LDO (marking "1117C 33", confirmed 6 Dec 2026), which needs ~4.4 V in; 3 x AA (3.6-4.5 V) would brown out early. D2 drops ~0.7 V so fresh cells stay below ~5.7 V, and also blocks reverse polarity and USB back-feeding. Never connect USB and battery at the same time. Never feed the battery to the 3V3 pin. |
| Mounting | TBC with the enclosure (Faizul) and PCB (Jin Fu). Sensor at the wrist, fixed rigidly (a loose sensor rattles and looks like tremor). Enclosure exposes the OLED, buzzer, USB-C, EN and BOOT. |

**Sensor driver rule:** use **register-level `Wire1` reads** (sensor bus), not the Adafruit MPU6050 library.
Accept WHO_AM_I (reg 0x75) = **0x68 (MPU-6050) or 0x70 (MPU-6500)**, since cheap "6050"
modules are often 6500s and the Adafruit library rejects 0x70. Data registers 0x3B-0x48 are the
same on both. Low-pass config differs slightly (6500 has ACCEL_CONFIG2 at 0x1D).

**Avoid these GPIOs:** strapping pins 0, 2, 5, 12, 15 (GPIO2 also drives the onboard LED); 1/3 are the
USB serial (TX0/RX0); 34-39 are input only. Used: 13/14 (sensor I2C), 21/22 (OLED I2C), 25 (buzzer).
Free: 4, 16, 17, 18, 19, 23, 26, 27, 32, 33. Battery divider: an ADC1 pin (GPIO34, 35, 36 or 39), TBC;
not ADC2 pins (unreliable while the radio is on).

## 4. Schematic (KiCad, rev 4, 9 Dec 2026)

Located in `hardware/`: `tremory.kicad_sch`, plus the project symbol library
`esp32_30pin_revised.kicad_sym` (listed in `sym-lib-table`). PDF: `docs/tremory_rev4.pdf` (older revisions kept as history).
- U1 = 30-pin ESP32 DevKit symbol (downloaded; pin types fixed: VIN power input, 3.3v power output,
  GND power input).
- U2_WRIST1 = MPU-6050 chip symbol standing in for the GY-521 module (one sensor, at the wrist).
  AD0 -> GND (0x68); unused sensor pins no-connect. U3 (finger, 0x69) removed in rev 4 (9 Dec 2026).
- Title-block comments (rev 4): USB/battery rule, U1 (1117 3.3 V LDO), U2 (wrist, 0x68, IO13/IO14),
  J2 (OLED, IO21/IO22).
- Sensor bus: labels SDA (GPIO13) and SCL (GPIO14). OLED bus: OLED_SDA (GPIO21), OLED_SCL (GPIO22).
- J2 = 1.3 inch OLED module header: 1 VCC (+3V3), 2 GND, 3 SCL, 4 SDA.
- Power: BT1 (4xAA alkaline) -> SW2 -> D2 (1N4001, cathode to +5V) -> +5V = U1 VIN.
- Buzzer: +5V -> BZ1 (TMB12A05, D1 1N4148 across it) -> Q1 2N2222 collector, emitter -> GND;
  GPIO25 (BUZ_CTRL) -> R1 1k -> base; R2 10k base pull-down.
- PWR_FLAGs on +5V and GND only (+3V3 is driven by U1's 3.3v pin). ERC: 0 errors (rev 4, 9 Dec 2026).
- Optional later: J1 sensor connector (only if the sensor sits in a separate housing); battery divider into an ADC1 pin.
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
   fraction (no severity scale).
6. Send results to the phone at **1-2 Hz** over BLE.
7. OLED redraws must never block sampling (use a separate task or low update rate).

**Firmware structure (as built):**
- `samplingTask` (priority 5, core 1): `vTaskDelayUntil` every 10 ms, reads the sensor
  (MPU-6050/6500 via mpu.h on Wire1; SimSensor only if kForceSimSensor = true), sends `ImuSample` (n, t_us, accel g, gyro dps) to a queue.
- `processingTask` (priority 2, core 1): handles BLE commands (the only task that changes the
  device state), band-pass (`bandpass.h`), 400-sample ring buffer + features every 50 samples
  from n = 499 (`features.h`), runs the test sequence (`test_mode.h`) and buzzer patterns
  (`buzzer.h`), sends `R` messages while monitoring or testing.
- NimBLE runs on core 0 (`ble_link.h`); BLE callbacks only post commands to a queue.
- `displayTask` (priority 1, core 1, `display.h`): redraws the OLED at 2 Hz from a mailbox the
  processing task fills each sample (spinlock). Frame ~37 ms, never blocks sampling.
- Settings in `config.h`, copied from `analysis/tremor.py` CONFIG (keep identical).
- Serial at 921600 baud. `kSerialRawLog = true` prints raw CSV + `F` lines for
  `capture_serial.py` / `compare_features.py`; `false` prints a readable log.

**Firmware steps, in order:**
1. ~~"TreMoRy is alive" serial test + I2C scanner~~ Done 2 Dec 2026 (Lolin board), repeated 3 Dec 2026
   on the DevKit: OLED 0x3C on SDA21/SCL22 (SH1106, 36.2 ms per frame), MPU-6050 0x68 with
   WHO_AM_I 0x68 on SDA13/SCL14.
2. ~~Real sensor at 100 Hz~~ Done 3 Dec 2026 (F1/F2, `mpu.h`): 0 dropped samples, 0 bad reads, period
   9.97-10.03 ms. At rest |a| = 1.088 g (Z offset ~+80 mg) and gyro X ~-11 dps: normal MPU-6050 offsets,
   removed by the band-pass. F3 done 3 Dec 2026: rest / ~3.2 Hz shake / ~1 Hz slow wave recorded (analysis/data/real_*.csv),
   all 10.000 ms, board = Python. Findings for A2: physiological tremor (12-14 mg, 8-10 Hz) and jerky
   slow movement (44 % of windows) are flagged; table bumps reach 7 mg; tremor near 3 Hz partly missed.
   Candidate extra rule: spectral peak concentration >= ~0.7 (rhythmic 0.95 vs others <= 0.5).
3. ~~Port the validated Python algorithm to C++~~ Done 2 Dec 2026 (simulated sensor): band-pass
   matches SciPy within 8 µg; all 129 windows give identical frequency and tremor flag vs
   tremor.analyse(); features take 6.0 ms per 0.5 s window. Scripts: capture_serial.py,
   compare_filter.py, compare_features.py. A2 rule ported 3 Dec 2026 (v0.4.0).
4. ~~BLE service (NimBLE)~~ Done 2 Dec 2026, tested with nRF Connect on iOS: START_MON/STOP/errors/
   disconnect all correct. BLE notifications add up to 0.7 ms sampling jitter (no lost samples).
5. ~~Test mode state machine with buzzer cues~~ Done 3 Dec 2026 (F4 software/F5/F7, simulated signal):
   REST -> GOTO_FLEX -> HOLD_FLEX -> GOTO_EXT -> HOLD_EXT -> DONE, H results from windows fully inside
   each analysed part. Posture check is a stub until F6 (tilt thresholds + clinic answer).
   F4 hardware done 3 Dec 2026: buzzer driver wired, full test sequence heard on USB power. 
   Test mode v2 done 9 Dec 2026 (v0.6.0, protocol v2): GOTO_REST 5 s first, all phases 30 s,
   first 2 s discarded (~48 windows per phase); Demo mode, board and beeps checked.
6. ~~OLED display~~ Done 4 Dec 2026 (F10, v0.5.0): start-up, IDLE/MON live values (freq or --,
   RMS mg, TREMOR badge, phone state / timer), TEST step + countdown, messages, sensor error.
   Live values also in IDLE, so it works without a phone (demo backup). Still to do: battery voltage reading (optional divider into GPIO36 or GPIO39, TBC).

   Cup test done 30 Dec 2026 (v0.7.0, protocol v3): `START_CUP`; `test_mode.h` is now table-driven
   (one step table per test); checked on the device and with the app.

## 6. BLE (replaces Wi-Fi/MQTT from the proposal)

Reason: lower power, simpler pairing, no router or internet needed in a clinic.

**Full specification: `docs/ble_protocol.md` (version 3, 30 Dec 2026).** Firmware and app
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
  - COMMAND (write): `START_MON`, `START_TEST`, `START_CUP`, `STOP`, `BEEP`
  - INFO (read): protocol/firmware version, sensor type (`MPU6050`/`MPU6500`/`SIM`/`NONE`), battery
- Format: ASCII text, comma-separated, type letter first, max 60 bytes per message.
  App must request MTU >= 64 (firmware prefers 247).
- Live result fields: seq, t_ms, freq (Hz), RMS accel (mg), RMS gyro (dps), band power (%),
  tremor flag (0/1), severity (reserved, always 0: no scale, clinic 9 Dec 2026).
- App shows "--" for frequency when the tremor flag is 0.
- On disconnect the device stops and returns to IDLE.
- Test timing (clinic, 9 Dec 2026): get ready 5 s before each phase, rest 30 s, holds 30 s,
  discard 2 s, posture timeout 15 s (posture check not active). Cup test: 10 s before each phase.

## 7. App (Flutter, Android)

Packages in use: `fl_chart`, `sqflite` + `path`, `share_plus` + `path_provider`, `flutter_blue_plus`
(2.x, used under License.nonprofit = educational). `permission_handler` not needed: flutter_blue_plus
asks for "Nearby devices" itself. `pdf` (test report, shared through share_plus like the CSV; `printing` not needed).
State is handled with plain StatefulWidgets (no provider/riverpod), kept simple on purpose.
Test on a real phone for BLE (emulator has no Bluetooth).

Built so far (with a mock device that sends real protocol strings): live monitoring (values,
30 s charts, % time with tremor, episodes, lost messages, elapsed clock), test mode (steps,
countdown, results), history (SQLite, swipe to delete, detail screens), CSV export via the
Share sheet. PDF export done 5 Dec 2026 (one A4 page: results table, ratios vs rest, notes;
tested on the emulator in demo mode, also from History).
Keep it simple for physiotherapists and caregivers.
9 Dec 2026: severity removed from the UI; every mg labelled milli-g (`mgNote` in utils/format.dart);
test mode v2. AI summary (Zaim, Groq API) built and tested, then removed 30 Dec 2026 on a doctor's
advice: last version = Git tag `with-ai-summary`. The app is fully offline: no internet permission, no API key.
30 Dec 2026: Cup test added (`lib/models/test_kind.dart` describes both tests; screens and PDF use it);
"Posture-hold test" renamed "Flexion/extension test". Live amplitude graph scales to the signal.
Saved-session charts: gaps up to 4 s joined with a grey dashed line, single detections shown as dots.
Last version without the Cup test = Git tag `before-cup-test`.
Install: `flutter run --release`. App and firmware must have the same protocol version.
Real BLE done 4 Dec 2026 (tested on OPPO CPH2343, Android 13): connect screen (scan TreMoRy-*,
INFO, Open / Disconnect, Demo mode = mock), BleTremorSource, disconnect -> IDLE + save offer.

Setup (Windows): Flutter 3.50, Android Studio, VS Code, Git, PlatformIO installed; NDK
28.2.13676358 installed; emulator Medium_Phone_API_37.0 works. Analysis: run the app's
CSV export through `analysis/analyse_app_export.py`.

## 8. Analysis (Python)

Purpose: design and prove the algorithm on the PC before porting it, and produce report results.
Tools: numpy, scipy, pandas, matplotlib (or Jupyter).
- Load CSV logs, apply band-pass, FFT, compute features, plot signals and spectra.
- Serve as the reference ("answer key") for the C++ port.
- ~~Calibrate the 1-10 severity scale~~ Dropped 9 Dec 2026 (no scale in the app).
  Still to do: one rest recording at the wrist to recheck the 15 mg threshold.
- Validation: known-frequency source (vibration motor or speaker platform at 3-12 Hz),
  comparison with a phone IMU app, volunteers mimicking tremor to a metronome.
  Report frequency error and repeatability.
- A2 (3 Dec 2026, calibrate_detection.py): detection = band fraction >= 0.4 AND RMS >= 15 mg AND
  peak concentration >= 0.7 (peak bin +/- 2 bins / band power). On the F3 recordings: shake 93.5 %
  detected, 0 % false alarms (was 81 % physiological, 44 % jerky wave). Margin 0.71 vs 0.65: recheck
  with volunteers at 4-8 Hz. Ported to firmware v0.4.0 (3 Dec 2026): board = Python 128/128 and 68/68 windows.
  Metronome check: steady 4 Hz shake 53/54 windows detected, mean 4.017 Hz,
  concentration 0.85-0.95; steady 2 Hz movement correctly rejected (below band).
- Phone validation (4 Dec 2026, compare_phone.py): GY-521 taped to an iPhone (phyphox, ~99.4 Hz,
  resampled to 100 Hz), hand shaken to a metronome at 3/4/5/6 Hz. Board vs phone fine frequency
  (65536-point FFT) differs by at most 0.0015 Hz (= 1 fine bin) at 3.01, 3.87, 5.00, 5.85 Hz;
  windowed frequencies track the same drifts. Frequency only: amplitude differs ~2x (lever arm,
  rotation). Hand shakes were 3-6 Hz and very strong (0.3-1.2 g); 8-12 Hz and amplitude need the motor rig.
  Summary: analysis/data/real_val_phone_summary.csv.

## 9. Project folder layout

```
TreMoRy/
  CLAUDE.md
  README.md
  firmware/   PlatformIO project
  app/        Flutter project (flutter create app)
  analysis/   Python scripts, CSV logs
  hardware/   KiCad schematic and PCB, enclosure (3D files)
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

**Cut first if behind:** ~~finger sensor~~ (dropped), PDF export (done), episode count/start time, OLED polish.
**Never cut:** live frequency and amplitude, test mode flow, validation numbers.

## 11. Changes from the submitted proposal (must be justified in the report)

- BLE instead of Wi-Fi/MQTT and web dashboard.
- 4 x AA alkaline + series diode instead of LiPo + TP4056 (safer, no protection circuit needed).
- 3 x AA was planned first but rejected: the board's 1117 regulator needs ~4.4 V input.
- 30-pin ESP32 DevKit + separate 1.3 inch OLED (as in the proposal). A Lolin32 board with a built-in
  0.96 inch OLED was used on 2-3 Dec 2026 and then replaced (reason: bigger screen, ESP not connected to display gives more control + complexity).
- Test protocol: rest baseline + flexion + extension holds, buzzer cues.
- NPN transistor buzzer driver added.
- Sensor may be MPU-6500 if used instead of MPU-6050 (pin/register compatible, lower noise).
- Known proposal errors (do not fix in proposal, just be aware): cost table RM100.35 lists
  4 sensors, 1.3 inch OLED, AA batteries; Section 4.3 text mentions a PV panel from another project.
- One sensor at the wrist instead of forearm + finger (team decision 9 Dec 2026; schematic rev 4).
- No severity scale (the doctor interprets the values).
- AI text summary built, tested and removed on a doctor's advice; the app works fully offline.
- Cup test added at the request of the IPPT doctor (30 Dec 2026).
- Automatic posture check left as future work.
- Test phases 30 s with a 5 s get-ready countdown (IPPT doctor, 9 Dec 2026).
  

## 12. Open items right now

1. ~~Run the I2C scan~~ Done: OLED 0x3C (SDA21/SCL22) and MPU-6050 0x68, WHO_AM_I 0x68 (SDA13/SCL14), 3 Dec 2026.
2. ~~Finalise SDA/SCL~~ Done: sensors SDA13/SCL14, OLED SDA21/SCL22, schematic rev 3.
3. ~~Confirm buzzer type~~ Done: TMB12A05 on GPIO25 via 2N2222 NPN driver, wired and tested
   3 Dec 2026. Leg order (flat face pointing right, top to bottom): C, B, E.
4. Order any missing parts (~~sensors, jumper and thin flexible wire~~, ~~4xAA holder with switch~~,
   ~~transistors~~, velcro, ~~1N4001 diode for D2~~, 1N4148 diode for D1, ~~TMB12A05 buzzer~~).
5. ~~Define docs/ble_protocol.md~~ Done (v1 draft, 2 Dec 2026).
6. Check course rules on AI tool use; note usage in the report.
7. ~~OLED screens~~ Done 4 Dec 2026 (live values, no severity yet, no screen blanking yet;
   blanking to save battery: revisit with the battery work).
8. ~~Android phone for app testing~~ Done: OPPO CPH2343 (Android 13, adb id b29a0fef) available
   4 Dec 2026; real BLE app tested on it. (The app cannot be built for iPhone; firmware BLE can
   still be checked with nRF Connect on iOS.)
9. BLE notify causes up to 0.7 ms sampling jitter. Acceptable for now; if real-sensor results
   suffer, switch to the MPU's own 100 Hz clock + FIFO.
10. ~~Read the DevKit's regulator marking~~ Done 6 Dec 2026: "1117C 33" (1117-type 3.3 V LDO).
    On USB: VIN 5.04 V, 3V3 3.25 V (docs/power_measurements.md). VIN is tied to USB 5 V, so
    always switch the battery off before plugging in USB. On battery 6 Dec 2026: pack 6.25 V unloaded /
    5.88 V loaded, 1N4001 drop 0.78 V, VIN 5.10 V, 3V3 3.25 V; needs >= ~1.30 V per cell while running.
11. Known limitation: if the sensor loses power briefly it restarts asleep and reads a flat signal
    ("no tremor") until the device is reset. Frozen-data detection was considered and not added.
12. Exact sensor position at the wrist (watch position or back of the hand) and the joint for
    flexion/extension: decides whether the posture check (F6) can work. Then one tilt spot check
    in the enclosure and one rest recording at the wrist (recheck 15 mg).
13. ~~AI summary wording~~ Feature removed 30 Dec 2026.
14. PCB (Jin Fu), from schematic rev 4: keep D1 1N4148, decide on a battery divider (ADC1 pin) and
    a sensor connector J1 (only if the sensor sits in a separate housing), DevKit on female headers,
    outline agreed with the enclosure; order by mid-December; breadboard = demo backup.
15. Enclosure (Faizul): v2 printed in white (`hardware/enclosure/v2`, M2 self-tapping screws). Requirements were: OLED window, buzzer hole, USB-C, EN/BOOT pinholes, power switch, battery
    door, strap slots, sensor fixed rigidly.
16. ~~Install the new release APK~~ Done 30 Dec 2026 (firmware 0.7.0, protocol v3, both tests work).
17. Still to measure: battery runtime; rest recording at the wrist (recheck 15 mg); 5-10 healthy
    volunteers with both tests (repeatability); frequency check at 8-12 Hz if a motor is available.

## 13. How to work with me (rules for Claude Code)

- Work in small, testable steps. I test everything on the real hardware.
- Explain the code and the reasoning so I can defend it in the report and demo.
- Do not invent pin numbers or hardware facts; mark anything unconfirmed as TBC and ask.
- Keep firmware, app and docs consistent with this file; update this file when a decision changes.
- Prefer simple, readable code over clever code.
