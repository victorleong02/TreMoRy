"""TreMoRy reference tremor algorithm: the 'answer key' for the C++ port.

Input : DataFrame with columns t_ms, ax, ay, az (g), gx, gy, gz (deg/s)
Output: one row of features per analysis window (one result every HOP_S seconds)

Every value in the CONFIG section must be copied exactly into the firmware.
"""
import numpy as np
import pandas as pd
from scipy import signal

# ============================ CONFIG ============================
FS_HZ = 100.0          # sampling rate
BAND_LOW_HZ = 3.0      # tremor band lower edge (voluntary movement is below ~3 Hz)
BAND_HIGH_HZ = 12.0    # tremor band upper edge
FILTER_ORDER = 2       # Butterworth band-pass; order 2 gives 2 biquad sections
WINDOW_S = 4.0         # FFT window length (CLAUDE.md: 2.5-5 s)
HOP_S = 0.5            # new result every 0.5 s = 2 Hz (matches BLE update rate)
NFFT = 512             # FFT size; 400 samples are zero-padded to 512
TOTAL_LOW_HZ = 0.5     # 'total power' ignores below this (offset/drift leakage)
SETTLE_S = 1.0         # skip the band-pass filter's start-up transient

# Detection rule (A2, 3 Dec 2026, from the F3 recordings; TBC with volunteer recordings)
DETECT_MIN_FRACTION = 0.4        # at least 40 % of the movement energy is in 3-12 Hz
DETECT_MIN_RMS_G = 0.015         # above sensor noise, table bumps (7 mg), physiological tremor (14 mg)
DETECT_MIN_CONCENTRATION = 0.7   # one narrow peak holds >= 70 % of the band power (rhythmic)
PEAK_HALF_WIDTH_BINS = 2         # "narrow peak" = peak bin +/- 2 bins (+/- 0.39 Hz)
# ================================================================

ACC_COLS = ["ax", "ay", "az"]
GYRO_COLS = ["gx", "gy", "gz"]
REQUIRED_COLS = ["t_ms"] + ACC_COLS + GYRO_COLS


def load_csv(path) -> pd.DataFrame:
    """Read a recording and check it has the expected columns."""
    df = pd.read_csv(path)
    missing = [c for c in REQUIRED_COLS if c not in df.columns]
    if missing:
        raise ValueError(f"{path}: missing columns {missing}")
    return df


def check_timing(t_ms: np.ndarray) -> dict:
    """Check the samples are evenly spaced at FS_HZ (Phase 1 gate)."""
    dt = np.diff(t_ms.astype(float))
    expected = 1000.0 / FS_HZ
    return {
        "samples": int(t_ms.size),
        "duration_s": float((t_ms[-1] - t_ms[0]) / 1000.0),
        "mean_dt_ms": float(dt.mean()),
        "std_dt_ms": float(dt.std()),
        "min_dt_ms": float(dt.min()),
        "max_dt_ms": float(dt.max()),
        "actual_fs_hz": float(1000.0 / dt.mean()),
        "gaps": int(np.sum(dt > 1.5 * expected)),       # missed samples
        "bad_order": int(np.sum(dt <= 0)),              # repeated / backwards time
    }


def bandpass_sos() -> np.ndarray:
    """Butterworth band-pass as second-order sections (biquads).
    The firmware will run these exact coefficients."""
    return signal.butter(FILTER_ORDER, [BAND_LOW_HZ, BAND_HIGH_HZ],
                         btype="bandpass", fs=FS_HZ, output="sos")


def apply_bandpass(x: np.ndarray) -> np.ndarray:
    """Filter each column. Causal (sosfilt, not filtfilt) so it behaves
    exactly like the real-time firmware, which cannot see the future."""
    return signal.sosfilt(bandpass_sos(), x, axis=0)


def hann_window(n: int) -> np.ndarray:
    """Periodic Hann window, written out so the C++ port is obvious:
    w[i] = 0.5 - 0.5*cos(2*pi*i/n)."""
    i = np.arange(n)
    return 0.5 - 0.5 * np.cos(2 * np.pi * i / n)


def combined_spectrum(acc_raw_win: np.ndarray):
    """Power spectrum summed over the 3 accel axes.
    Summing the axes makes the result independent of how the sensor is rotated."""
    x = acc_raw_win - acc_raw_win.mean(axis=0)      # remove gravity + offset per axis
    w = hann_window(x.shape[0])[:, None]
    X = np.fft.rfft(x * w, n=NFFT, axis=0)
    power = np.sum(np.abs(X) ** 2, axis=1)
    freqs = np.fft.rfftfreq(NFFT, d=1.0 / FS_HZ)
    return freqs, power


def window_features(acc_raw_win, acc_bp_win, gyro_bp_win) -> dict:
    """All features for one window."""
    freqs, power = combined_spectrum(acc_raw_win)

    band = (freqs >= BAND_LOW_HZ) & (freqs <= BAND_HIGH_HZ)
    total = freqs >= TOTAL_LOW_HZ
    band_power = power[band].sum()
    total_power = power[total].sum()

    band_idx = np.flatnonzero(band)          # FFT bin numbers inside 3-12 Hz
    k = band_idx[np.argmax(power[band])]     # bin of the strongest peak
    dom_freq = freqs[k]
    peak_power = power[k]

    # Peak concentration: share of the band power in the peak bin +/- PEAK_HALF_WIDTH_BINS.
    # Rhythmic tremor = one narrow peak (high); jerky movement, physiological tremor and
    # noise spread over many peaks (low). Kept inside the band at the edges.
    lo = max(k - PEAK_HALF_WIDTH_BINS, band_idx[0])
    hi = min(k + PEAK_HALF_WIDTH_BINS, band_idx[-1])
    peak_conc = power[lo:hi + 1].sum() / band_power if band_power > 0 else 0.0

    # RMS of the band-passed signal, combined over the 3 axes (vector magnitude)
    rms_acc = np.sqrt(np.mean(np.sum(acc_bp_win ** 2, axis=1)))
    rms_gyro = np.sqrt(np.mean(np.sum(gyro_bp_win ** 2, axis=1)))

    return {
        "dom_freq_hz": float(dom_freq),
        "rms_acc_g": float(rms_acc),
        "rms_gyro_dps": float(rms_gyro),
        "band_fraction": float(band_power / total_power) if total_power > 0 else 0.0,
        "peak_power": float(peak_power),   # arbitrary units, only for comparing
        "peak_concentration": float(peak_conc),
    }


def is_tremor(f: dict) -> bool:
    """Detection rule: all three conditions must hold."""
    return bool(f["band_fraction"] >= DETECT_MIN_FRACTION
                and f["rms_acc_g"] >= DETECT_MIN_RMS_G
                and f["peak_concentration"] >= DETECT_MIN_CONCENTRATION)


def analyse(df: pd.DataFrame) -> pd.DataFrame:
    """Slide a window over the recording; one row of features per step."""
    acc = df[ACC_COLS].to_numpy(dtype=float)
    gyro = df[GYRO_COLS].to_numpy(dtype=float)
    acc_bp = apply_bandpass(acc)
    gyro_bp = apply_bandpass(gyro)

    win = int(round(WINDOW_S * FS_HZ))
    hop = int(round(HOP_S * FS_HZ))
    first = int(round(SETTLE_S * FS_HZ))
    if NFFT < win:
        raise ValueError("NFFT must be >= window length")

    t_s = (df["t_ms"].to_numpy() - df["t_ms"].iloc[0]) / 1000.0
    rows = []
    for start in range(first, len(df) - win + 1, hop):
        end = start + win
        f = window_features(acc[start:end], acc_bp[start:end], gyro_bp[start:end])
        f["t_end_s"] = float(t_s[end - 1])     # result is available at window end
        f["tremor"] = is_tremor(f)
        rows.append(f)

    cols = ["t_end_s", "dom_freq_hz", "rms_acc_g", "rms_gyro_dps",
            "band_fraction", "peak_power", "peak_concentration", "tremor"]
    return pd.DataFrame(rows)[cols]


def summarise(results: pd.DataFrame) -> dict:
    """Session-level numbers."""
    tremor_rows = results[results["tremor"]]
    return {
        "windows": len(results),
        "percent_time_tremor": 100.0 * results["tremor"].mean() if len(results) else 0.0,
        "mean_freq_during_tremor_hz": (float(tremor_rows["dom_freq_hz"].mean())
                                       if len(tremor_rows) else float("nan")),
        "mean_rms_during_tremor_g": (float(tremor_rows["rms_acc_g"].mean())
                                     if len(tremor_rows) else float("nan")),
    }