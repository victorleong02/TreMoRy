"""Record the board's CSV output from the serial port into analysis/data/.

Usage (close the PlatformIO Serial Monitor first, only one program can use the port):
    .\\.venv\\Scripts\\python.exe capture_serial.py COM3 70 sim_board
    -> saves data/sim_board.csv  (port, seconds, file name)

The board is reset when recording starts, so the recording begins from boot.
The column names come from the header line the firmware prints at start-up.
Lines starting with '#' (firmware reports) are printed here, not saved.
"""
import sys
import time
from pathlib import Path

import serial

BAUD = 921600  # must match kSerialBaud in firmware/src/config.h


def is_data_line(line: str, n_fields: int) -> bool:
    """True for a complete CSV line of numbers (skips boot text and cut-off lines)."""
    parts = line.split(",")
    if len(parts) != n_fields:
        return False
    try:
        [float(p) for p in parts]
        return True
    except ValueError:
        return False


def main():
    if len(sys.argv) != 4:
        print(__doc__)
        sys.exit(1)
    port, seconds, name = sys.argv[1], float(sys.argv[2]), sys.argv[3]
    out = Path(__file__).parent / "data" / f"{name}.csv"
    out.parent.mkdir(exist_ok=True)

    ser = serial.Serial()
    ser.port = port
    ser.baudrate = BAUD
    ser.timeout = 1
    ser.dtr = False  # set before opening so the board isn't held in reset / boot mode
    ser.rts = False
    ser.open()

    # Reset the board (RTS is wired to EN on this board), so the recording starts from boot
    ser.rts = True
    time.sleep(0.1)
    ser.rts = False

    header = None
    n_fields = 0
    rows = 0
    ignored = 0
    print(f"Recording {seconds:.0f} s from {port} at {BAUD} baud ...")
    with out.open("w", newline="") as f:
        t_end = time.time() + seconds
        while time.time() < t_end:
            raw = ser.readline()
            if not raw:
                continue
            line = raw.decode("ascii", errors="replace").strip()
            if line.startswith("#"):
                print(line)  # firmware report (timing, dropped samples)
            elif header is None:
                if line.startswith("n,") or line.startswith("t_ms,"):
                    header = line  # the firmware's column names
                    n_fields = len(header.split(","))
                    f.write(header + "\n")
                else:
                    ignored += 1  # boot messages before the header
            elif is_data_line(line, n_fields):
                f.write(line + "\n")
                rows += 1
            else:
                ignored += 1  # partial or corrupted lines
    ser.close()

    if header is None:
        print("No header line received. Is the board running the right firmware, "
              f"and is it set to {BAUD} baud?")
    print(f"Saved {rows} samples to {out} ({ignored} other lines ignored)")


if __name__ == "__main__":
    main()