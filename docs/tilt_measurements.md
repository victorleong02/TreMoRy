# Forearm tilt measurements (F6 groundwork)

Date: 4 Dec 2026. Firmware v0.5.0 + tilt log (posture.h). Volunteer: team member (healthy).
Sensor: GY-521 (MPU-6050) strapped to the palm side of the forearm, ~3-5 cm above the wrist
crease, X arrow pointing towards the hand. Seated. ESP32 on the table, USB power.

Method: tilt = 1 s average of the raw accelerometer (tremor and small movements cancel, gravity
remains). Pitch = angle of the X axis (along the forearm) above horizontal; roll = rotation around
X (palm direction). Each value read after holding the position still for >= 3 s.
Check: |g| was 0.96-1.08 g in every reading, i.e. gravity only (arm still).

Flat on the table (no arm): pitch +1.9, roll -4.5 deg (sensor offsets X +0.04 g, Y -0.08 g).

## Reference readings (run 2, use these for the report)

| # | Position                                   | Pitch (deg) | Roll (deg) | g (x, y, z)          |
|---|--------------------------------------------|-------------|------------|----------------------|
| 1 | Forearm on table, palm up                  | +8.6        | +4.1       | +0.16 +0.08 +1.06    |
| 2 | Forearm on table, palm down                | +4.9        | +54.6      | +0.09 +0.83 +0.59    |
| 3 | Elbow 90 deg flexion, forearm vertical     | +63.2       | +25.1      | +0.94 +0.20 +0.43    |
| 4 | Elbow 90 deg flexion, forearm forward      | +14.5       | +12.9      | +0.27 +0.23 +1.01    |
| 5 | Arm straight out in front                  | -3.1        | +105.4     | -0.05 +0.93 -0.26    |
| 6 | Arm hanging by side                        | -58.3       | +65.9      | -0.82 +0.46 +0.21    |
| 7a| Wrist bent up (from 5, forearm supported)  | +0.3        | +99.8      | +0.00 +0.95 -0.16    |
| 7b| Wrist bent down (from 5, forearm supported)| -2.5        | +92.3      | -0.04 +0.97 -0.04    |
| 8 | Full elbow flexion (hand to shoulder)      | +53.7       | +153.7     | +0.81 +0.26 -0.53    |

## First attempt (run 1, same day, for repeatability)

| # | 1        | 2    | 3   | 4   | 5   | 6   | 7a* | 7b* | 8   |
|---|----------|------|-----|-----|-----|-----|-----|-----|-----|
| Pitch | -3 (repeat -13) | -10 | +71 | -20 | -15 | -56 | +17 | -35 | +46 |
| Roll  | -17      | +138 | -38 | +46 | +33 | -7  | -15 | +6  | -85 |

*Run 1 wrist readings were taken with the forearm unsupported (the forearm moved too).

## Findings

1. Wrist flexion/extension with the forearm supported changes pitch by <= 3.4 deg (7a/7b vs 5):
   a forearm sensor cannot detect wrist movement. Run 1's 20-30 deg changes came from the
   forearm moving. If the clinic's test uses the wrist, the sensor must go on the back of the hand.
2. Elbow flexion is clearly detectable: forearm vertical = +63 / +71 deg, while arm out (-3 / -15),
   forearm forward (+15 / -20) and hanging (-58 / -56) are all <= +15 deg. A check such as
   "pitch >= +45 deg" has a margin of ~20 deg on both sides.
3. Well-separated positions (vertical, hanging, full flexion) repeat within ~ +/-5-8 deg.
4. Hard-to-judge positions vary more: forearm on table 22 deg spread over 3 tries (-13 to +9),
   forearm forward 35 deg (-20 / +15). Use a wide tolerance (+/-20 deg) or check holds relative to
   each person's REST-phase angle.
5. Roll depends on how far the palm is turned (palm down gave +55 / +138; arm out gave +33 / +105):
   use roll only if the clinic specifies the palm direction; otherwise check pitch only.
6. "Elbow 90 deg forearm forward" and "arm straight out" give similar pitch: a single forearm
   sensor measures the forearm's direction, not the elbow angle (limitation).
7. Pitch is limited to -90..+90 deg; near vertical (3, 8) roll becomes unreliable.