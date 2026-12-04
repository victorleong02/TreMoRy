"""Validation: compare the TreMoRy board with a phone accelerometer (phyphox app).

The GY-521 and the phone are fixed together and shaken at one steady rate. The phone is an
independent reference sensor: if both report the same frequency, the board measures correctly.
Both recordings go through the same algorithm (tremor.py); the phone data is resampled to 100 Hz.

Usage (from the analysis folder):
    .\\.venv\\Scripts\\python.exe compare_phone.py data\\real_val_4hz.csv data\\real_val_4hz_phone.csv 4
      1: board recording (capture_serial.py)
      2: phyphox "Acceleration with g" CSV export
      3: metronome rate in Hz (optional)
Each run adds one row to data/real_val_phone_summary.csv (table for the report).
"""
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

import tremor

G = 9.80665  # m/s^2 per g (phyphox gives m/s^2, the board gives g)
DATA = Path(__file__).parent / "data"


def load_phone(path):
    """phyphox CSV (time + x, y, z in m/s^2) -> same columns as a board recording, at 100 Hz."""
    raw = pd.read_csv(path)
    if raw.shape[1] < 4:
        raise ValueError(f"{path}: expected time + 3 acceleration columns, got {list(raw.columns)}")
    t = raw.iloc[:, 0].to_numpy(dtype=float)          # s, the phone's own (uneven) timing
    acc = raw.iloc[:, 1:4].to_numpy(dtype=float) / G  # m/s^2 -> g
    fs_phone = (len(t) - 1) / (t[-1] - t[0])

    # Resample onto an even 100 Hz grid so exactly the same algorithm can be used
    t_new = np.arange(t[0], t[-1], 1.0 / tremor.FS_HZ)
    df = pd.DataFrame({"t_ms": (t_new - t_new[0]) * 1000.0})
    for i, c in enumerate(tremor.ACC_COLS):
        df[c] = np.interp(t_new, t, acc[:, i])
    for c in tremor.GYRO_COLS:
        df[c] = 0.0  # the phyphox file has no gyro data
    return df, fs_phone


def fine_frequency(df, res):
    """Frequency of the whole tremor part to ~0.01 Hz: one long FFT with heavy zero-padding.
    (The device itself uses 4 s windows, 0.195 Hz bins; this is the 'true' rate for comparison.)"""
    tr = res[res["tremor"]]
    if len(tr) == 0:
        return float("nan")
    t_s = (df["t_ms"] - df["t_ms"].iloc[0]).to_numpy() / 1000.0
    sel = (t_s >= tr["t_end_s"].min() - tremor.WINDOW_S) & (t_s <= tr["t_end_s"].max())
    acc_bp = tremor.apply_bandpass(df[tremor.ACC_COLS].to_numpy(dtype=float))[sel]
    nfft = 1 << 16  # 65536 points -> 0.0015 Hz per bin
    w = np.hanning(len(acc_bp))
    spec = sum(np.abs(np.fft.rfft(acc_bp[:, k] * w, nfft)) ** 2 for k in range(3))  # all 3 axes
    f = np.fft.rfftfreq(nfft, 1.0 / tremor.FS_HZ)
    band = (f >= tremor.BAND_LOW_HZ) & (f <= tremor.BAND_HIGH_HZ)
    return float(f[band][np.argmax(spec[band])])


def describe(df, res):
    tr = res[res["tremor"]]
    return {
        "windows": len(res),
        "tremor_windows": len(tr),
        "freq_mean_hz": tr["dom_freq_hz"].mean(),       # what the app shows, averaged
        "freq_sd_hz": tr["dom_freq_hz"].std(ddof=0),     # window-to-window spread
        "freq_fine_hz": fine_frequency(df, res),
        "rms_mean_mg": tr["rms_acc_g"].mean() * 1000.0,
    }


def main():
    if len(sys.argv) not in (3, 4):
        print(__doc__)
        sys.exit(1)
    board_path, phone_path = Path(sys.argv[1]), Path(sys.argv[2])
    metronome = float(sys.argv[3]) if len(sys.argv) == 4 else float("nan")

    board = tremor.load_csv(board_path)
    phone, fs_phone = load_phone(phone_path)
    res_b, res_p = tremor.analyse(board), tremor.analyse(phone)
    b, p = describe(board, res_b), describe(phone, res_p)

    print(f"\nPhone sampled at {fs_phone:.1f} Hz, resampled to {tremor.FS_HZ:.0f} Hz")
    print(pd.DataFrame([b, p], index=["board (MPU-6050)", "phone (phyphox)"]).round(3).to_string())
    print(f"\nBoard - phone, fine frequency  : {b['freq_fine_hz'] - p['freq_fine_hz']:+.3f} Hz")
    print(f"Board - phone, mean of windows : {b['freq_mean_hz'] - p['freq_mean_hz']:+.3f} Hz")
    if not np.isnan(metronome):
        print(f"Board - metronome ({metronome:g} Hz), fine: {b['freq_fine_hz'] - metronome:+.3f} Hz")

    # One row per recording, collected for the report
    row = {"recording": board_path.stem, "metronome_hz": metronome,
           "board_fine_hz": b["freq_fine_hz"], "phone_fine_hz": p["freq_fine_hz"],
           "diff_fine_hz": b["freq_fine_hz"] - p["freq_fine_hz"],
           "board_mean_hz": b["freq_mean_hz"], "board_sd_hz": b["freq_sd_hz"],
           "phone_mean_hz": p["freq_mean_hz"], "phone_sd_hz": p["freq_sd_hz"],
           "board_tremor_windows": b["tremor_windows"], "phone_tremor_windows": p["tremor_windows"],
           "board_rms_mg": b["rms_mean_mg"], "phone_rms_mg": p["rms_mean_mg"]}
    out = DATA / "real_val_phone_summary.csv"
    pd.DataFrame([row]).to_csv(out, mode="a", header=not out.exists(), index=False)
    print(f"Row added to {out}")

    # Plot: frequency of each tremor window (time axes are NOT synchronised between devices)
    fig, ax = plt.subplots(figsize=(10, 4))
    for name, res in (("board", res_b), ("phone", res_p)):
        tr = res[res["tremor"]]
        ax.plot(tr["t_end_s"], tr["dom_freq_hz"], "o", ms=4, label=name)
    if not np.isnan(metronome):
        ax.axhline(metronome, color="gray", ls=":", label="metronome")
    ax.set_xlabel("Time since each recording started (s)")
    ax.set_ylabel("Dominant frequency (Hz)")
    ax.set_title(f"{board_path.stem}: board vs phone (tremor windows only)")
    ax.grid(alpha=0.3)
    ax.legend()
    fig.tight_layout()
    fig.savefig(board_path.with_name(board_path.stem + "_vs_phone.png"), dpi=120)
    plt.show()


if __name__ == "__main__":
    main()