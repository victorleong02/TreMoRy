"""Compare the board's band-pass output with the Python reference filter.

Usage:
    .\\.venv\\Scripts\\python.exe compare_filter.py data\\filter_check.csv

Python filters the board's RAW columns with tremor.apply_bandpass() and compares the
result with the board's FILTERED columns (fax ... fgz). Both filters must start from
zero at the same sample, so the recording must begin at n = 0 with no missing samples
(capture_serial.py resets the board, so this is normally true).
"""
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

import tremor

RAW_COLS = tremor.ACC_COLS + tremor.GYRO_COLS  # ax ay az gx gy gz
BOARD_COLS = ["f" + c for c in RAW_COLS]       # fax fay faz fgx fgy fgz

# Allowed difference. The CSV rounds values (accel 5 decimals, gyro 3), so the two sides
# can never match perfectly. These limits are still far below the sensor noise
# (about 0.004 g and 0.3 deg/s).
TOLERANCE = {"ax": 1e-4, "ay": 1e-4, "az": 1e-4, "gx": 0.01, "gy": 0.01, "gz": 0.01}


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)
    path = Path(sys.argv[1])
    df = pd.read_csv(path)

    # Both filters must start at the same sample: n must be 0, 1, 2, ... with no gaps
    n = df["n"].to_numpy()
    gaps = int(np.sum(np.diff(n) != 1))
    if n[0] != 0 or gaps:
        print(f"Recording is not continuous from n = 0 (first n = {n[0]}, gaps = {gaps}). "
              "Record again.")
        sys.exit(1)

    python_out = tremor.apply_bandpass(df[RAW_COLS].to_numpy(dtype=float))
    board_out = df[BOARD_COLS].to_numpy(dtype=float)
    err = np.abs(board_out - python_out)

    print(f"\n{len(df)} samples compared (n = 0 to {n[-1]})\n")
    print(f"{'axis':5s} {'max |board - python|':>22s} {'tolerance':>12s}  result")
    all_ok = True
    for i, col in enumerate(RAW_COLS):
        unit = "g" if col in tremor.ACC_COLS else "dps"
        worst = err[:, i].max()
        ok = worst <= TOLERANCE[col]
        all_ok = all_ok and ok
        print(f"{col:5s} {worst:18.6f} {unit:3s} {TOLERANCE[col]:12.4f}  {'PASS' if ok else 'FAIL'}")
    print(f"\nOverall: {'PASS' if all_ok else 'FAIL'}")

    # Plot one axis: both filter outputs on top of each other, and their difference
    t_s = (df["t_ms"] - df["t_ms"].iloc[0]) / 1000.0
    fig, axs = plt.subplots(2, 1, figsize=(11, 6), sharex=True)
    fig.suptitle(f"{path.name}: band-pass on ax, board (C++) vs Python (scipy)")
    axs[0].plot(t_s, python_out[:, 0], lw=2.0, label="Python (scipy)")
    axs[0].plot(t_s, board_out[:, 0], lw=0.8, ls="--", label="Board (C++)")
    axs[0].set_ylabel("Filtered ax (g)")
    axs[0].legend(loc="upper right")
    axs[1].plot(t_s, board_out[:, 0] - python_out[:, 0], lw=0.7)
    axs[1].set_ylabel("Board - Python (g)")
    axs[1].set_xlabel("Time (s)")
    for a in axs:
        a.grid(alpha=0.3)
    fig.tight_layout()

    out_png = path.with_name(path.stem + "_filter_check.png")
    fig.savefig(out_png, dpi=120)
    print(f"Plot saved to {out_png}")
    plt.show()


if __name__ == "__main__":
    main()