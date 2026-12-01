"""Make a fake 60 s recording with KNOWN tremor, in the same CSV format the
firmware will log: t_ms,ax,ay,az,gx,gy,gz (accel in g, gyro in deg/s).

Segments (so we know the right answers):
   0-20 s : rest, sensor noise only            -> expect NO tremor
  20-40 s : 5 Hz tremor, 0.05 g                -> expect ~5 Hz
  40-60 s : 8 Hz tremor, 0.10 g, plus slow     -> expect ~8 Hz; band-pass
            0.5 Hz voluntary arm movement          should remove the 0.5 Hz part
"""
from pathlib import Path

import numpy as np
import pandas as pd

FS_HZ = 100.0
DURATION_S = 60.0
ACC_NOISE_G = 0.004      # roughly MPU-6050 accel noise at 100 Hz
GYRO_NOISE_DPS = 0.3     # roughly MPU-6050 gyro noise at 100 Hz

rng = np.random.default_rng(seed=42)   # fixed seed: same file every run
t = np.arange(int(DURATION_S * FS_HZ)) / FS_HZ

seg_5hz = (t >= 20) & (t < 40)
seg_8hz = t >= 40

# Tremor signal (one waveform, spread over the axes below)
tremor = np.zeros_like(t)
tremor[seg_5hz] = 0.05 * np.sin(2 * np.pi * 5.0 * t[seg_5hz])
tremor[seg_8hz] = 0.10 * np.sin(2 * np.pi * 8.0 * t[seg_8hz])

# Slow voluntary movement (below the tremor band) in the last segment
voluntary = np.zeros_like(t)
voluntary[seg_8hz] = 0.05 * np.sin(2 * np.pi * 0.5 * t[seg_8hz])

# Accelerometer: gravity on Y (sensor lying along the forearm), tremor on all axes
ax = 0.8 * tremor + voluntary
ay = -1.0 + 0.2 * tremor
az = 0.5 * tremor

# Gyroscope: rotation that goes with the tremor (scale chosen to look realistic)
gx = 200.0 * tremor
gy = np.zeros_like(t)
gz = 100.0 * tremor

# Add sensor noise
ax, ay, az = (a + rng.normal(0, ACC_NOISE_G, t.size) for a in (ax, ay, az))
gx, gy, gz = (g + rng.normal(0, GYRO_NOISE_DPS, t.size) for g in (gx, gy, gz))

df = pd.DataFrame({
    "t_ms": np.round(t * 1000).astype(int),
    "ax": ax, "ay": ay, "az": az,
    "gx": gx, "gy": gy, "gz": gz,
})

out_dir = Path(__file__).parent / "data"
out_dir.mkdir(exist_ok=True)
out_path = out_dir / "synthetic_rest_5Hz_8Hz.csv"
df.to_csv(out_path, index=False, float_format="%.5f")

print(f"Wrote {len(df)} samples ({DURATION_S:.0f} s at {FS_HZ:.0f} Hz) to {out_path}")
print("Expected: 0-20 s no tremor | 20-40 s ~5 Hz | 40-60 s ~8 Hz")