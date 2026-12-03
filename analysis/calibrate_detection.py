"""A2: calibrate the tremor detection rule on labelled recordings.

Usage:
    .\\.venv\\Scripts\\python.exe calibrate_detection.py

Each recording is split into labelled activities (start times read from the F3 plots).
Windows whose 4 s span crosses a change of activity are left out ("mixed").
Prints how often the old and new rules flag tremor for each activity.
Wanted: close to 100 % for real tremor, 0 % for everything else.
"""
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

import tremor

DATA = Path(__file__).parent / "data"

# (file, [(start_s, activity), ...]): each activity lasts until the next start time
RECORDINGS = [
    ("real_rest.csv", [(0.0, "still on table")]),
    ("real_shake_3hz.csv", [(0.0, "held still (physiological)"),
                            (11.0, "rhythmic shake ~3.2 Hz")]),
    ("real_slow_1hz.csv", [(0.0, "held still (physiological)"),
                           (11.0, "slow jerky wave ~1 Hz")]),
]
TREMOR_ACTIVITIES = {"rhythmic shake ~3.2 Hz"}  # the only activity that should be detected

OLD_RULE = dict(fraction=0.5, rms_g=0.01, concentration=0.0)  # before A2
NEW_RULE = dict(fraction=tremor.DETECT_MIN_FRACTION, rms_g=tremor.DETECT_MIN_RMS_G,
                concentration=tremor.DETECT_MIN_CONCENTRATION)


def label_windows(results: pd.DataFrame, parts) -> list:
    """Activity of each window, or 'mixed' if the window spans two activities."""
    labels = []
    for t_end in results["t_end_s"]:
        t_start = t_end - tremor.WINDOW_S
        label = "mixed"
        for i, (start, activity) in enumerate(parts):
            end = parts[i + 1][0] if i + 1 < len(parts) else np.inf
            if t_start >= start and t_end < end:
                label = activity
        labels.append(label)
    return labels


def flag(df: pd.DataFrame, rule: dict) -> pd.Series:
    return ((df["band_fraction"] >= rule["fraction"])
            & (df["rms_acc_g"] >= rule["rms_g"])
            & (df["peak_concentration"] >= rule["concentration"]))


def main():
    frames = []
    for name, parts in RECORDINGS:
        results = tremor.analyse(tremor.load_csv(DATA / name))
        results["recording"] = name
        results["activity"] = label_windows(results, parts)
        frames.append(results)
    every = pd.concat(frames, ignore_index=True)
    w = every[every["activity"] != "mixed"].copy()
    print(f"{len(w)} windows used ({len(every) - len(w)} mixed windows left out)\n")

    # ---- 1. Feature ranges per activity ----
    print("=== Features per activity: median (5 % - 95 %) ===")
    rows = []
    for activity, g in w.groupby("activity", sort=False):
        row = {"activity": activity, "windows": len(g)}
        for col, short, scale in [("rms_acc_g", "rms_mg", 1000), ("band_fraction", "band", 1),
                                  ("peak_concentration", "conc", 1)]:
            q = (g[col] * scale).quantile([0.05, 0.5, 0.95]).to_numpy()
            row[short] = f"{q[1]:.2f} ({q[0]:.2f}-{q[2]:.2f})"
        rows.append(row)
    print(pd.DataFrame(rows).to_string(index=False))

    # ---- 2. Old rule vs new rule ----
    w["old rule %"] = flag(w, OLD_RULE) * 100.0
    w["new rule %"] = flag(w, NEW_RULE) * 100.0
    print("\n=== Windows flagged as tremor (want ~100 % for tremor, 0 % for the rest) ===")
    print(f"old: band >= {OLD_RULE['fraction']}, rms >= {OLD_RULE['rms_g'] * 1000:g} mg")
    print(f"new: band >= {NEW_RULE['fraction']}, rms >= {NEW_RULE['rms_g'] * 1000:g} mg, "
          f"concentration >= {NEW_RULE['concentration']}")
    table = w.groupby("activity", sort=False)[["old rule %", "new rule %"]].mean().round(1)
    print(table.to_string())

    # ---- 3. How sensitive is the result to the concentration threshold? ----
    is_tremor = w["activity"].isin(TREMOR_ACTIVITIES)
    others = w.loc[~is_tremor, "activity"]
    print("\n=== Concentration threshold sweep (band and RMS as in the new rule) ===")
    print(" min conc   tremor detected   worst false alarm")
    for c in [0.5, 0.6, 0.7, 0.8, 0.9]:
        f = flag(w, dict(NEW_RULE, concentration=c))
        detected = 100.0 * f[is_tremor].mean()
        false_alarm = f[~is_tremor].groupby(others).mean() * 100.0
        print(f"   {c:.1f}        {detected:5.1f} %         "
              f"{false_alarm.max():5.1f} % ({false_alarm.idxmax()})")

    # ---- 4. Plot: where each activity falls relative to the thresholds ----
    fig, axs = plt.subplots(1, 2, figsize=(13, 5))
    fig.suptitle("A2 detection calibration (F3 recordings)")
    for activity, g in w.groupby("activity", sort=False):
        axs[0].scatter(g["band_fraction"], g["peak_concentration"], s=14, label=activity)
        axs[1].scatter(g["rms_acc_g"] * 1000, g["peak_concentration"], s=14, label=activity)
    for a in axs:
        a.axhline(NEW_RULE["concentration"], color="gray", ls="--", lw=1)
        a.set_ylabel("Peak concentration")
        a.grid(alpha=0.3)
    axs[0].axvline(NEW_RULE["fraction"], color="gray", ls="--", lw=1)
    axs[0].set_xlabel("Band fraction (3-12 Hz)")
    axs[1].axvline(NEW_RULE["rms_g"] * 1000, color="gray", ls="--", lw=1)
    axs[1].set_xscale("log")
    axs[1].set_xlabel("RMS accel (mg, log scale)")
    axs[0].legend(loc="lower right", fontsize=8)
    fig.tight_layout()
    out = DATA / "detection_calibration.png"
    fig.savefig(out, dpi=120)
    print(f"\nPlot saved to {out}  (tremor = top right in both panels)")
    plt.show()


if __name__ == "__main__":
    main()