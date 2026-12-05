# Power measurements

## DevKit regulator and VIN (6 Dec 2026, USB power only, no battery connected)

Board: 30-pin ESP32 DevKit (USB-C, CP2102, silkscreen "V1302").

| Item | Result |
|---|---|
| Regulator marking | `1117C 33 D550`, 3-pin SOT-223 next to the USB-C connector |
| Regulator type | 1117-family 3.3 V low-dropout regulator (exact maker unknown; "33" = 3.3 V) |
| VIN on USB | **5.04 V** (multimeter, VIN to GND, firmware running, OLED on) |
| 3V3 on USB | **3.25 V** (3V3 to GND) |

Findings:
- VIN sits essentially on the USB 5 V (little or no diode drop between USB and VIN).
- 3V3 is 1.5 % below nominal: normal regulator tolerance plus meter accuracy.
- A 1117 needs about 1.0-1.2 V of headroom, so about **4.4 V at VIN** is the practical minimum.
  - 3 x AA (3.6-4.5 V) is not enough: confirmed rejection.
  - 4 x AA through the 1N4001 (about 0.7 V drop): about 5.7 V fresh, usable down to about
    1.28 V per cell (4 x 1.28 - 0.7 = 4.4 V).
- Because VIN is tied to the USB 5 V, a battery connected together with USB could push
  current back into the PC. Rule: switch the battery off before plugging in USB.

## On battery: 4 x AA alkaline + switch + 1N4001 (6 Dec 2026, USB unplugged)

Fresh alkaline cells. Firmware running, OLED on, no phone connected.

| Measured (to GND) | Value |
|---|---|
| Pack, unloaded (holder leads, nothing connected) | **6.25 V** (1.56 V per cell) |
| Pack, loaded (1N4001 anode) | **5.88 V** (sag 0.37 V: cells + holder springs + switch) |
| VIN (1N4001 cathode) | **5.10 V** |
| 3V3 | **3.25 V** (same as on USB) |

Findings:
- Measured diode drop: 5.88 - 5.10 = **0.78 V** (slightly above the 0.7 V assumed).
- Minimum loaded pack voltage: 4.4 V (1117 minimum at VIN) + 0.78 V = **5.18 V**, about
  1.30 V per cell while running. With fresh cells the headroom is about 0.7 V.
- The device starts and runs normally on battery (OLED on).

Not measured yet: supply current, runtime, VIN with the phone connected and monitoring running.