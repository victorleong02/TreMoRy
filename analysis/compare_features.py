"""Compare the board's tremor features with the Python reference, window by window.

Usage:
    .\\.venv\\Scripts\\python.exe compare_features.py data\\features_check.csv

Needs both files from capture_serial.py:
    data\\features_check.csv                  raw samples recorded from the board
    data\\features_check_board_features.csv   features computed ON the board
Python runs tremor.analyse() on the raw samples and matches its windows to the
board's results by sample number (first window ends at n = 499, then every 50).
"""
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

import tremor

# Allowed differences (CSV rounding of the raw values makes tiny differences unavoidable)
TOLERANCE = {"rms_acc_g": 1e-4, "rms_gyro_dps": 0.01, "band_fraction": 1e-3,
             "peak_concentration": 1e-3}
PEAK_REL_TOLERANCE = 1e-3  # peak power, relative, checked in tremor windows


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)
    path = Path(sys.argv[1])
    raw = pd.read_csv(path)
    board = pd.read_csv(path.with_name(path.stem + "_board_features.csv"))

    # Windows only line up if the recording starts at n = 0 with nothing missing
    n = raw["n"].to_numpy()
    gaps = int(np.sum(np.diff(n) != 1))
    if n[0] != 0 or gaps:
        print(f"Recording is not continuous from n = 0 (first n = {n[0]}, gaps = {gaps}). "
              "Record again.")
        sys.exit(1)

    py = tremor.analyse(raw)
    first = int(round((tremor.SETTLE_S + tremor.WINDOW_S) * tremor.FS_HZ)) - 1  # 499
    hop = int(round(tremor.HOP_S * tremor.FS_HZ))                                 # 50
    py["n"] = first + hop * np.arange(len(py))
    m = py.merge(board, on="n", suffixes=("_py", "_board"))  # windows present in both

    tremor_py = m["tremor_py"].astype(bool).to_numpy()
    same_freq = np.isclose(m["dom_freq_hz_py"], m["dom_freq_hz_board"], atol=1e-3)
    same_flag = m["tremor_py"].astype(int).to_numpy() == m["tremor_board"].astype(int).to_numpy()

    print(f"\n{len(m)} windows compared (Python {len(py)}, board {len(board)})\n")
    print(f"dominant freq : {same_freq.sum()}/{len(m)} identical "
          f"(tremor windows: {same_freq[tremor_py].sum()}/{tremor_py.sum()})")
    print(f"tremor flag   : {same_flag.sum()}/{len(m)} identical")

    all_ok = bool(same_freq[tremor_py].all() and same_flag.all())
    for col, tol in TOLERANCE.items():
        if f"{col}_board" not in m.columns:
            print(f"{col:14s}: not in this board file (older firmware), skipped")
            continue
        worst = float(np.max(np.abs(m[f"{col}_py"] - m[f"{col}_board"])))
        ok = worst <= tol
        all_ok = all_ok and ok
        print(f"{col:14s}: max diff {worst:.6f}  (tolerance {tol:g})  {'PASS' if ok else 'FAIL'}")

    pp, pb = m["peak_power_py"][tremor_py], m["peak_power_board"][tremor_py]
    worst_rel = float(np.max(np.abs(pb - pp) / pp)) if len(pp) else 0.0
    ok = worst_rel <= PEAK_REL_TOLERANCE
    all_ok = all_ok and ok
    print(f"{'peak_power':14s}: max relative diff {worst_rel:.6f}  "
          f"(tolerance {PEAK_REL_TOLERANCE:g}, tremor windows)  {'PASS' if ok else 'FAIL'}")
    print(f"\nOverall: {'PASS' if all_ok else 'FAIL'}")
    if not same_freq.all():
        print("Note: frequency differences in NON-tremor windows are allowed (noise-only "
              "spectra can have two almost equal peaks).")

    # Plot: board vs Python for frequency, RMS and band fraction
    t_s = (m["n"] + 1) / tremor.FS_HZ
    fig, axs = plt.subplots(3, 1, figsize=(11, 8), sharex=True)
    fig.suptitle(f"{path.name}: features, board (C++) vs Python")
    axs[0].plot(t_s, m["dom_freq_hz_py"], "o", ms=6, mfc="none", label="Python")
    axs[0].plot(t_s, m["dom_freq_hz_board"], ".", ms=4, label="Board")
    axs[0].set_ylabel("Dominant freq (Hz)")
    axs[0].legend(loc="upper left")
    axs[1].plot(t_s, m["rms_acc_g_py"], lw=2.0, label="Python")
    axs[1].plot(t_s, m["rms_acc_g_board"], lw=0.8, ls="--", label="Board")
    axs[1].set_ylabel("RMS accel (g)")
    axs[2].plot(t_s, m["band_fraction_py"], lw=2.0, label="Python")
    axs[2].plot(t_s, m["band_fraction_board"], lw=0.8, ls="--", label="Board")
    axs[2].axhline(tremor.DETECT_MIN_FRACTION, color="gray", ls=":", lw=1)
    axs[2].set_ylabel("Band fraction")
    axs[2].set_xlabel("Time (s)")
    for a in axs:
        a.grid(alpha=0.3)
    fig.tight_layout()

    out_png = path.with_name(path.stem + "_features_check.png")
    fig.savefig(out_png, dpi=120)
    print(f"Plot saved to {out_png}")
    plt.show()


if __name__ == "__main__":
    main()