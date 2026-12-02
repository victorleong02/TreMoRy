"""Record the board's CSV output from the serial port into analysis/data/.

Usage (close the PlatformIO Serial Monitor first, only one program can use the port):
    .\\.venv\\Scripts\\python.exe capture_serial.py COM3 70 sim_board
    -> saves data/sim_board.csv  (port, seconds, file name)

The board is reset when recording starts, so the recording begins from boot.
Lines starting with '#' (firmware reports) are printed here, not saved.
"""
import sys
import time
from pathlib import Path

import serial

HEADER = "t_ms,ax,ay,az,gx,gy,gz"
N_FIELDS = 7


def is_data_line(line: str) -> bool:
    """True for a complete CSV line of 7 numbers (skips boot text and cut-off lines)."""
    parts = line.split(",")
    if len(parts) != N_FIELDS:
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
    ser.baudrate = 115200
    ser.timeout = 1
    ser.dtr = False  # set before opening so the board isn't held in reset / boot mode
    ser.rts = False
    ser.open()

    # Reset the board (RTS is wired to EN on this board), so the recording starts from boot
    ser.rts = True
    time.sleep(0.1)
    ser.rts = False

    rows = 0
    ignored = 0
    print(f"Recording {seconds:.0f} s from {port} ...")
    with out.open("w", newline="") as f:
        f.write(HEADER + "\n")
        t_end = time.time() + seconds
        while time.time() < t_end:
            raw = ser.readline()
            if not raw:
                continue
            line = raw.decode("ascii", errors="replace").strip()
            if line.startswith("#"):
                print(line)  # firmware report (timing, dropped samples)
            elif is_data_line(line):
                f.write(line + "\n")
                rows += 1
            else:
                ignored += 1  # boot messages, the header line, partial lines
    ser.close()
    print(f"Saved {rows} samples to {out} ({ignored} other lines ignored)")


if __name__ == "__main__":
    main()