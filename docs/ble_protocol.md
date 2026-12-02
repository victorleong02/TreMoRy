# TreMoRy BLE Protocol

Version: **1** (draft, 2 Dec 2026)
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
| severity | integer | 0-10 | 0 until severity is calibrated; after calibration 0 = no tremor, 1-10 = severity |

Example: `R,152,76000,5.08,34.2,7.9,97,1,0`

**App rule:** when `tremor` = 0, show "--" for frequency (the value is noise).

## 5. COMMAND: phone -> device

Plain uppercase text, written with response.

| Command | Allowed in state | Effect |
|---|---|---|
| `START_MON` | IDLE | Start continuous monitoring -> state MON |
| `START_TEST` | IDLE | Start posture-hold test -> state TEST |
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

Test steps, in order:

| Step | Meaning | Buzzer cue (TBC) |
|---|---|---|
| `REST` | Rest baseline, arm relaxed | 1 beep at start |
| `GOTO_FLEX` | Waiting for the arm to reach the flexion posture (tilt check) | 2 beeps |
| `HOLD_FLEX` | Holding flexion | 1 long beep when the hold starts |
| `GOTO_EXT` | Waiting for the arm to reach the extension posture | 2 beeps |
| `HOLD_EXT` | Holding extension | 1 long beep when the hold starts |
| `DONE` | Test finished, all results sent | 3 beeps |

`seconds_left` = seconds left in the current step.
For GOTO steps: seconds left of the 5 s move time. When it reaches 0 the hold starts as soon as
the posture is confirmed; while waiting, the device keeps sending `seconds_left` = 0.
If the posture is not reached 15 s after the GOTO step began, the device sends `E,POSTURE_TIMEOUT`.
After `DONE` the device returns to IDLE and sends `S,IDLE`.

Error codes:

| Code | Meaning |
|---|---|
| `BUSY` | Command not allowed in the current state |
| `UNKNOWN_CMD` | Command not recognised |
| `SENSOR` | Sensor not found (answer to `START_MON`), or stopped responding during a session (device returns to IDLE, reset needed) |
| `POSTURE_TIMEOUT` | Arm did not reach the posture in time; test aborted -> IDLE |

## 7. TEST_RESULT: result of each phase (type `H`)

Sent once at the end of REST, HOLD_FLEX and HOLD_EXT.

```
H,<phase>,<mean_freq_hz>,<rms_acc_mg>,<peak_power>,<stability_pct>,<valid_s>
```

| Field | Type | Unit | Meaning |
|---|---|---|---|
| phase | text | `REST`, `FLEX`, `EXT` | Which phase |
| mean_freq_hz | 2 decimals | Hz | Mean dominant frequency over the analysed part |
| rms_acc_mg | 1 decimal | milli-g | Mean RMS over the analysed part |
| peak_power | 1 decimal | arbitrary units | Mean spectral peak height (same formula as `tremor.py`) |
| stability_pct | 1 decimal | % | Coefficient of variation of window RMS (std / mean x 100). Lower = steadier |
| valid_s | 1 decimal | s | Seconds actually analysed (hold minus discarded settling time) |

Example: `H,FLEX,5.12,41.7,20.3,8.4,8.0`

## 8. INFO (type `I`)

```
I,<protocol_version>,<firmware_version>,<sensor>,<battery_mv>
```

| Field | Values |
|---|---|
| protocol_version | `1` |
| firmware_version | e.g. `0.1.0` |
| sensor | `MPU6050`, `MPU6500`, `SIM` (simulated signal, set by `kForceSimSensor` for bench tests), `NONE` (no sensor found) |
| battery_mv | millivolts, or `-1` if not measured |

| battery_mv | millivolts, or `-1` if not measured |

`NONE` = no sensor found at start-up; `START_MON` then answers `E,SENSOR`. If the sensor stops
answering during a session, the device sends `E,SENSOR`, returns to IDLE and needs a reset.

Example: `I,1,0.1.0,SIM,-1`

## 9. Test timing (TBC with clinic)

| Parameter | Value |
|---|---|
| Rest baseline | 10 s |
| Hold duration | 10 s each |
| Discarded settling time | first 2 s of each hold |
| Move time (GOTO steps) | 5 s, shown as a countdown |
| Posture timeout | 15 s from the start of a GOTO step |
| Posture tilt thresholds | TBC (measured once the sensor arrives) |
| Joint moved | Elbow assumed, TBC with clinic |

## 10. Example session

```
phone connects, requests MTU, subscribes to LIVE, STATUS, TEST_RESULT
phone reads INFO        <- I,1,0.1.0,SIM,-1
phone reads STATUS      <- S,IDLE
phone writes START_MON
                        <- S,MON
                        <- R,0,12500,5.08,34.2,7.9,97,1,0
                        <- R,1,13000,5.08,34.5,7.9,96,1,0   (every 0.5 s)
phone writes STOP       <- S,IDLE
phone writes START_TEST
                        <- S,TEST,REST,10 ... S,TEST,REST,1
                        <- H,REST,4.20,3.1,0.1,12.0,10.0
                        <- S,TEST,GOTO_FLEX,5
                        <- S,TEST,HOLD_FLEX,10 ... S,TEST,HOLD_FLEX,1
                        <- H,FLEX,5.12,41.7,20.3,8.4,8.0
                        <- S,TEST,GOTO_EXT,5
                        <- S,TEST,HOLD_EXT,10 ... S,TEST,HOLD_EXT,1
                        <- H,EXT,5.30,38.2,18.9,9.1,8.0
                        <- S,TEST,DONE,0
                        <- S,IDLE
```

## 11. Testing with nRF Connect (before the app exists)

1. Scan, connect to `TreMoRy-XXXX`.
2. Menu -> Request MTU -> 247 (if values look cut off).
3. Open the service `b6f20001-...`, tap the triple-arrow (subscribe) icon on LIVE and STATUS.
4. On COMMAND, tap the up-arrow (write), choose **Text (UTF-8)**, send `START_MON`.
5. LIVE should show `R,...` messages twice a second.