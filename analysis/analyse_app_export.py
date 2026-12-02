"""Read a CSV exported from the TremorTrack app (History -> Export CSV).

Monitoring export: prints metadata + summary, plots frequency and amplitude.
Test export:       prints metadata + the per-phase table.

Usage:
    .\\.venv\\Scripts\\python.exe analyse_app_export.py data\\<file>.csv
"""
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import pandas as pd


def read_export(path):
    """Return (metadata dict from the '#' lines, DataFrame of the data)."""
    meta = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if not line.startswith("#"):
                break
            text = line[1:].strip()
            if ":" in text:
                key, value = text.split(":", 1)   # split once: timestamps contain ':'
                meta[key.strip()] = value.strip()
    df = pd.read_csv(path, comment="#")
    return meta, df


def summarise_monitoring(df):
    """Same numbers as the app's monitoring summary, worked out independently."""
    tremor = df["tremor"] == 1
    episode_starts = tremor & ~tremor.shift(fill_value=False)
    gaps = df["seq"].diff().fillna(1) - 1
    return {
        "results": len(df),
        "duration_s": float(df["t_s"].iloc[-1]) if len(df) else 0.0,
        "percent_time_tremor": 100.0 * tremor.mean() if len(df) else 0.0,
        "episodes": int(episode_starts.sum()),
        "lost_messages": int(gaps[gaps > 0].sum()),
        "median_freq_hz": float(df.loc[tremor, "freq_hz"].median()) if tremor.any() else float("nan"),
        "mean_rms_tremor_mg": float(df.loc[tremor, "rms_acc_mg"].mean()) if tremor.any() else float("nan"),
        "max_rms_mg": float(df["rms_acc_mg"].max()) if len(df) else float("nan"),
    }


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)

    path = Path(sys.argv[1])
    meta, df = read_export(path)

    print("\n=== Metadata ===")
    for k, v in meta.items():
        print(f"  {k:10s}: {v}")

    kind = meta.get("kind", "")
    if kind == "test":
        print("\n=== Test phases ===")
        print(df.to_string(index=False))
        return

    print("\n=== Summary ===")
    for k, v in summarise_monitoring(df).items():
        print(f"  {k:20s}: {v:.2f}" if isinstance(v, float) else f"  {k:20s}: {v}")

    tremor = df["tremor"] == 1
    fig, axs = plt.subplots(2, 1, figsize=(10, 6), sharex=True)
    fig.suptitle(f"{path.name}  (volunteer {meta.get('volunteer') or '-'})")

    axs[0].scatter(df.loc[tremor, "t_s"], df.loc[tremor, "freq_hz"], s=10, c="tab:red")
    axs[0].set_ylabel("Dominant freq (Hz)\n(tremor windows)")
    axs[0].set_ylim(0, 15)

    axs[1].plot(df["t_s"], df["rms_acc_mg"])
    axs[1].set_ylabel("RMS accel (mg)")
    axs[1].set_xlabel("Time (s)")

    for a in axs:
        a.grid(alpha=0.3)
    fig.tight_layout()
    out = path.with_name(path.stem + "_plot.png")
    fig.savefig(out, dpi=120)
    print(f"\nPlot saved to {out}")
    plt.show()


if __name__ == "__main__":
    main()