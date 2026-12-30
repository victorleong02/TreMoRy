# TreMoRy BLE Protocol

Version: **3** (30 Dec 2026). v3 = new Cup test (`START_CUP`), requested by the IPPT doctor.
v2 (9 Dec 2026) = new first test step `GOTO_REST`; test phases 30 s (clinic request).
Firmware (ESP32, NimBLE) and app (Flutter, flutter_blue_plus) MUST both follow this file.
Any change here = bump the version number and update both sides.

## 1. Connection

| Item | Value |
|---|---|
| Role | ESP32 = peripheral (server), phone = central (client) |
| Advertised name | `TreMoRy-XXXX` (XXXX = last 4 hex digits of the ESP32 MAC, so two boards can be told apart) |
| Connections | One phone at a time. Device advertises again after disconnect. |
| MTU | App requests MTU >= 64 after connecting (firmware sets preferred MTU 247). Messages are at most 60 bytes. |
| On disconnect | Device stops monitoring or test and returns to IDLE. |
| Advertising | Name only (`TreMoRy-XXXX`); the 128-bit service UUID does not fit in the 31-byte packet with the name. The app finds the device by the name prefix `TreMoRy-`. |

## 2. Service and characteristics

Service UUID: `b6f20001-3c8a-4e5d-9f17-2a4c6e8d0b31`

| Name | UUID | Properties | Direction | Content |
|---|---|---|---|---|
| LIVE | `b6f20002-3c8a-4e5d-9f17-2a4c6e8d0b31` | Notify | device -> phone | Live result, 2 Hz while monitoring or testing |
| TEST_RESULT | `b6f20003-3c8a-4e5d-9f17-2a4c6e8d0b31` | Notify, Read | device -> phone | Result of each test phase |
| STATUS | `b6f20004-3c8a-4e5d-9f17-2a4c6e8d0b31` | Notify, Read | device -> phone | Device state, test progress, errors |
| COMMAND | `b6f20005-3c8a-4e5d-9f17-2a4c6e8d0b31` | Write | phone -> device | Commands |
| INFO | `b6f20006-3c8a-4e5d-9f17-2a4c6e8d0b31` | Read | device -> phone | Protocol/firmware version, sensor, battery |

## 3. Message format (all characteristics)

- ASCII text, fields separated by `,`, no spaces, no newline at the end.
- First field = message type (one letter).
- Decimal point is `.`. Number of decimals is fixed per field (below).
- One message per notification. Maximum 60 bytes.

## 4. LIVE: live result (type `R`)

Sent every 0.5 s (2 Hz) while state is MON or TEST. One message per analysis window
(4 s window, 0.5 s step, same as `analysis/tremor.py`).

```
R,<seq>,<t_ms>,<freq_hz>,<rms_acc_mg>,<rms_gyro_dps>,<band_pct>,<tremor>,<severity>
```

| Field | Type | Unit / range | Meaning |
|---|---|---|---|
| seq | integer | 0, 1, 2 ... | Counter; a gap means a message was lost |
| t_ms | integer | ms since device boot | Time at the end of the analysis window |
| freq_hz | 2 decimals | Hz, 3.00-12.00 | Dominant frequency in the tremor band |
| rms_acc_mg | 1 decimal | milli-g | RMS of band-passed acceleration (3-axis magnitude) |
| rms_gyro_dps | 1 decimal | deg/s | RMS of band-passed gyro (3-axis magnitude) |
| band_pct | integer | 0-100 % | Tremor-band power / total power |
| tremor | integer | 0 or 1 | 1 = tremor detected in this window |
| severity | integer | 0 | Reserved, always 0 (no severity scale: clinic, 9 Dec 2026) |

Example: `R,152,76000,5.08,34.2,7.9,97,1,0`

**App rule:** when `tremor` = 0, show "--" for frequency (the value is noise).

## 5. COMMAND: phone -> device

Plain uppercase text, written with response.

| Command | Allowed in state | Effect |
|---|---|---|
| `START_MON` | IDLE | Start continuous monitoring -> state MON |
| `START_TEST` | IDLE | Start flexion/extension test -> state TEST |
| `START_CUP` | IDLE | Start Cup test -> state TEST |
| `STOP` | any | Stop monitoring or abort test -> state IDLE |
| `BEEP` | any | Short buzzer beep (hardware check) |

A command that is not allowed in the current state gets `E,BUSY`. An unknown command gets `E,UNKNOWN_CMD`.

## 6. STATUS: device state (types `S` and `E`)

Sent on every state change, and every 1 s during a test. Readable at any time (returns the latest message).

Errors (`E,...`) are only notified; a READ of STATUS returns the latest `S,...` message, so the
phone can always find out the current state.

```
S,IDLE
S,MON
S,TEST,<step>,<seconds_left>
E,<code>
```

Flexion/extension test (`START_TEST`), steps in order:

| Step | Meaning | Buzzer cue |
|---|---|---|
| `GOTO_REST` | 5 s get-ready countdown before the rest phase | 2 short beeps |
| `REST` | Rest baseline, arm relaxed (30 s) | 1 long beep at start |
| `GOTO_FLEX` | 5 s countdown to move into flexion (posture check: see note below) | 2 short beeps |
| `HOLD_FLEX` | Holding flexion (30 s) | 1 long beep at start |
| `GOTO_EXT` | 5 s countdown to move into extension (posture check: see note below) | 2 short beeps |
| `HOLD_EXT` | Holding extension (30 s) | 1 long beep at start |
| `DONE` | Test finished, all results sent | 3 beeps |

Cup test (`START_CUP`), steps in order. There is no posture check in this test:

| Step | Meaning | Buzzer cue |
|---|---|---|
| `GOTO_EMPTY` | 10 s to get ready, elbow bent, no cup | 2 short beeps |
| `HOLD_EMPTY` | Hold the empty hand still, for comparison (30 s) | 1 long beep at start |
| `GOTO_CUP` | 10 s to rest, then pick up the empty cup by the handle | 2 short beeps |
| `HOLD_CUP` | Hold the cup still in front of the body (30 s) | 1 long beep at start |
| `GOTO_MOUTH` | 10 s to rest, then lift the cup near the mouth | 2 short beeps |
| `HOLD_MOUTH` | Hold the cup still near the mouth, no drinking (30 s) | 1 long beep at start |
| `DONE` | Test finished, all results sent | 3 beeps |

Rule for the patient: 2 short beeps = get ready, 1 long beep = measuring starts, 3 beeps = done.

`seconds_left` = seconds left in the current step.
For GOTO steps: seconds left of the countdown (5 s, or 10 s in the Cup test). `GOTO_REST` and all
Cup test GOTO steps then start the next phase at once.

**Posture check: planned, not active in firmware 0.7.0.** The firmware always accepts the posture, so
the hold starts right after the countdown and `E,POSTURE_TIMEOUT` is never sent. The physiotherapist
confirms the arm position. The rules below apply once the check is added:
`GOTO_FLEX` / `GOTO_EXT` start the hold as soon as the posture is confirmed; while waiting, the
device keeps sending `seconds_left` = 0.
If the posture is not reached 15 s after a GOTO_FLEX / GOTO_EXT step began, the device sends `E,POSTURE_TIMEOUT`.

Error codes:

| Code | Meaning |
|---|---|
| `BUSY` | Command not allowed in the current state |
| `UNKNOWN_CMD` | Command not recognised |
| `SENSOR` | Sensor not found (answer to `START_MON`), or stopped responding during a session (device returns to IDLE, reset needed) |
| `POSTURE_TIMEOUT` | Arm did not reach the posture in time; test aborted -> IDLE (not sent by firmware 0.7.0) |

## 7. TEST_RESULT: result of each phase (type `H`)

Sent once at the end of each measured phase: REST, HOLD_FLEX, HOLD_EXT, or in the Cup test
HOLD_EMPTY, HOLD_CUP, HOLD_MOUTH.

```
H,<phase>,<mean_freq_hz>,<rms_acc_mg>,<peak_power>,<stability_pct>,<valid_s>
```

| Field | Type | Unit | Meaning |
|---|---|---|---|
| phase | text | `REST`, `FLEX`, `EXT`, or `EMPTY`, `CUP`, `MOUTH` | Which phase |
| mean_freq_hz | 2 decimals | Hz | Mean dominant frequency over the analysed part |
| rms_acc_mg | 1 decimal | milli-g | Mean RMS over the analysed part |
| peak_power | 1 decimal | arbitrary units | Mean spectral peak height (same formula as `tremor.py`) |
| stability_pct | 1 decimal | % | Coefficient of variation of window RMS (std / mean x 100). Lower = steadier |
| valid_s | 1 decimal | s | Seconds actually analysed (phase minus the first 2 s of settling; 28.0 with 30 s phases) |

Example: `H,FLEX,5.12,41.7,20.3,8.4,28.0`

## 8. INFO (type `I`)

```
I,<protocol_version>,<firmware_version>,<sensor>,<battery_mv>
```

| Field | Values |
|---|---|
| protocol_version | `3` |
| firmware_version | e.g. `0.7.0` |
| sensor | `MPU6050`, `MPU6500`, `SIM` (simulated signal, set by `kForceSimSensor` for bench tests), `NONE` (no sensor found) |
| battery_mv | millivolts, or `-1` if not measured |

`NONE` = no sensor found at start-up; `START_MON` then answers `E,SENSOR`. If the sensor stops
answering during a session, the device sends `E,SENSOR`, returns to IDLE and needs a reset.

Example: `I,3,0.7.0,MPU6050,-1`

## 9. Test timing

Flexion/extension test (clinic, 9 Dec 2026):

| Parameter | Value |
|---|---|
| Get-ready countdown (GOTO steps) | 5 s before each phase |
| Rest baseline | 30 s |
| Hold duration | 30 s each |
| Discarded settling time | first 2 s of every phase (28 s analysed) |
| Posture timeout | 15 s from the start of GOTO_FLEX / GOTO_EXT (posture check not active yet) |
| Posture tilt thresholds | TBC (sensor position: wrist, joint TBC) |
| Total test time | about 1 min 45 s |

Cup test (team decision, 30 Dec 2026; positions to be confirmed with the doctor):

| Parameter | Value |
|---|---|
| Countdown before each phase | 10 s (time to rest and pick up the cup) |
| Hold duration | 30 s each |
| Discarded settling time | first 2 s of every phase (28 s analysed) |
| Posture check | none |
| Total test time | 2 min |

## 10. Example session

```
phone connects, requests MTU, subscribes to LIVE, STATUS, TEST_RESULT
phone reads INFO        <- I,3,0.7.0,MPU6050,-1
phone reads STATUS      <- S,IDLE
phone writes START_MON
                        <- S,MON
                        <- R,0,12500,5.08,34.2,7.9,97,1,0
                        <- R,1,13000,5.08,34.5,7.9,96,1,0   (every 0.5 s)
phone writes STOP       <- S,IDLE
phone writes START_TEST
                        <- S,TEST,GOTO_REST,5 ... S,TEST,GOTO_REST,1
                        <- S,TEST,REST,30 ... S,TEST,REST,1
                        <- H,REST,4.20,3.1,0.1,12.0,28.0
                        <- S,TEST,GOTO_FLEX,5 ... S,TEST,GOTO_FLEX,1
                        <- S,TEST,HOLD_FLEX,30 ... S,TEST,HOLD_FLEX,1
                        <- H,FLEX,5.12,41.7,20.3,8.4,28.0
                        <- S,TEST,GOTO_EXT,5 ... S,TEST,GOTO_EXT,1
                        <- S,TEST,HOLD_EXT,30 ... S,TEST,HOLD_EXT,1
                        <- H,EXT,5.30,38.2,18.9,9.1,28.0
                        <- S,TEST,DONE,0
                        <- S,IDLE
phone writes START_CUP
                        <- S,TEST,GOTO_EMPTY,10 ... S,TEST,GOTO_EMPTY,1
                        <- S,TEST,HOLD_EMPTY,30 ... S,TEST,HOLD_EMPTY,1
                        <- H,EMPTY,5.02,20.0,12.0,9.5,28.0
                        ... then GOTO_CUP, HOLD_CUP, H,CUP and GOTO_MOUTH, HOLD_MOUTH, H,MOUTH
                        <- S,TEST,DONE,0
                        <- S,IDLE
```

## 11. Testing with nRF Connect (before the app exists)

1. Scan, connect to `TreMoRy-XXXX`.
2. Menu -> Request MTU -> 247 (if values look cut off).
3. Open the service `b6f20001-...`, tap the triple-arrow (subscribe) icon on LIVE and STATUS.
4. On COMMAND, tap the up-arrow (write), choose **Text (UTF-8)**, send `START_MON`.
5. LIVE should show `R,...` messages twice a second.