"""Analyse one recording: timing check, features table, summary, plots.

Usage:
    .\\.venv\\Scripts\\python.exe analyse_recording.py data\\<file>.csv
"""
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np

import tremor


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)

    path = Path(sys.argv[1])
    df = tremor.load_csv(path)

    # ---- 1. Timing check ----
    timing = tremor.check_timing(df["t_ms"].to_numpy())
    print("\n=== Timing check ===")
    for k, v in timing.items():
        print(f"  {k:14s}: {v:.3f}" if isinstance(v, float) else f"  {k:14s}: {v}")

    # ---- 2. Features per window ----
    results = tremor.analyse(df)
    print("\n=== Features (every 4th window = every 2 s) ===")
    print(results.iloc[::4].round(4).to_string(index=False))

    out_csv = path.with_name(path.stem + "_features.csv")
    results.to_csv(out_csv, index=False)
    print(f"\nAll {len(results)} windows saved to {out_csv}")

    # ---- 3. Summary ----
    print("\n=== Summary ===")
    for k, v in tremor.summarise(results).items():
        print(f"  {k:28s}: {v:.3f}" if isinstance(v, float) else f"  {k:28s}: {v}")

    # ---- 4. Plots ----
    t_s = (df["t_ms"].to_numpy() - df["t_ms"].iloc[0]) / 1000.0
    acc = df[tremor.ACC_COLS].to_numpy(dtype=float)
    acc_bp = tremor.apply_bandpass(acc)

    fig, axs = plt.subplots(4, 1, figsize=(11, 10), sharex=True)
    fig.suptitle(path.name)

    for i, name in enumerate(tremor.ACC_COLS):
        axs[0].plot(t_s, acc[:, i], lw=0.7, label=name)
    axs[0].set_ylabel("Raw accel (g)")
    axs[0].legend(loc="upper right")

    for i, name in enumerate(tremor.ACC_COLS):
        axs[1].plot(t_s, acc_bp[:, i], lw=0.7, label=name)
    axs[1].set_ylabel(f"Band-passed\n{tremor.BAND_LOW_HZ:g}-{tremor.BAND_HIGH_HZ:g} Hz (g)")

    colours = np.where(results["tremor"], "tab:red", "tab:gray")
    axs[2].scatter(results["t_end_s"], results["dom_freq_hz"], c=colours, s=12)
    axs[2].set_ylabel("Dominant freq (Hz)\nred = tremor")
    axs[2].set_ylim(0, 15)

    axs[3].plot(results["t_end_s"], results["rms_acc_g"], label="RMS accel (g)")
    axs[3].axhline(tremor.DETECT_MIN_RMS_G, ls="--", c="gray", lw=0.8)
    ax3b = axs[3].twinx()
    ax3b.plot(results["t_end_s"], results["band_fraction"], c="tab:orange",
              label="band fraction")
    ax3b.set_ylim(0, 1.05)
    ax3b.set_ylabel("Band fraction", color="tab:orange")
    axs[3].set_ylabel("RMS accel (g)")
    axs[3].set_xlabel("Time (s)")

    for a in axs:
        a.grid(alpha=0.3)
    fig.tight_layout()

    # Spectrum of the window with the strongest tremor
    best = int(results["rms_acc_g"].idxmax())
    end_idx = int(round(results.loc[best, "t_end_s"] * tremor.FS_HZ)) + 1
    win = int(round(tremor.WINDOW_S * tremor.FS_HZ))
    freqs, power = tremor.combined_spectrum(acc[end_idx - win:end_idx])

    fig2, ax = plt.subplots(figsize=(8, 4))
    ax.plot(freqs, power)
    ax.axvspan(tremor.BAND_LOW_HZ, tremor.BAND_HIGH_HZ, alpha=0.15, color="tab:red",
               label="tremor band")
    ax.set_xlim(0, 20)
    ax.set_xlabel("Frequency (Hz)")
    ax.set_ylabel("Power (arb. units)")
    ax.set_title(f"Spectrum, window ending {results.loc[best, 't_end_s']:.1f} s "
                 f"(peak {results.loc[best, 'dom_freq_hz']:.2f} Hz)")
    ax.legend()
    ax.grid(alpha=0.3)
    fig2.tight_layout()

    fig.savefig(path.with_name(path.stem + "_overview.png"), dpi=120)
    fig2.savefig(path.with_name(path.stem + "_spectrum.png"), dpi=120)
    print(f"Plots saved next to {path.name}")
    plt.show()


if __name__ == "__main__":
    main()