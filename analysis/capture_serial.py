"""Record the board's CSV output from the serial port into analysis/data/.

Usage (close the PlatformIO Serial Monitor first, only one program can use the port):
    .\\.venv\\Scripts\\python.exe capture_serial.py COM3 70 sim_board
    -> data/sim_board.csv                  raw samples
    -> data/sim_board_board_features.csv   features computed on the board (if any)

The board is reset when recording starts, so the recording begins from boot.
Column names come from the header lines the firmware prints at start-up.
Lines starting with '#' (firmware reports) are printed here, not saved.
"""
import sys
import time
from pathlib import Path

import serial

BAUD = 921600  # must match kSerialBaud in firmware/src/config.h


def is_numeric_line(line: str, n_fields: int) -> bool:
    """True for a complete CSV line of numbers (skips boot text and cut-off lines)."""
    parts = line.split(",")
    if len(parts) != n_fields:
        return False
    try:
        [float(p) for p in parts]
        return True
    except ValueError:
        return False


class CsvStream:
    """One output file. The first line received becomes its header."""

    def __init__(self, path: Path):
        self.path = path
        self.file = None
        self.n_fields = 0
        self.rows = 0

    def add(self, line: str) -> bool:
        if self.file is None:  # header line
            self.file = self.path.open("w", newline="")
            self.file.write(line + "\n")
            self.n_fields = len(line.split(","))
            return True
        if is_numeric_line(line, self.n_fields):
            self.file.write(line + "\n")
            self.rows += 1
            return True
        return False

    def close(self):
        if self.file:
            self.file.close()


def main():
    if len(sys.argv) != 4:
        print(__doc__)
        sys.exit(1)
    port, seconds, name = sys.argv[1], float(sys.argv[2]), sys.argv[3]
    data_dir = Path(__file__).parent / "data"
    data_dir.mkdir(exist_ok=True)
    samples = CsvStream(data_dir / f"{name}.csv")
    features = CsvStream(data_dir / f"{name}_board_features.csv")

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

    ignored = 0
    print(f"Recording {seconds:.0f} s from {port} at {BAUD} baud ...")
    t_end = time.time() + seconds
    while time.time() < t_end:
        raw = ser.readline()
        if not raw:
            continue
        line = raw.decode("ascii", errors="replace").strip()
        if line.startswith("#"):
            print(line)  # firmware report
        elif line.startswith("F,"):
            if not features.add(line[2:]):  # drop the "F," marker
                ignored += 1
        elif samples.file is None and not (line.startswith("n,") or line.startswith("t_ms,")):
            ignored += 1  # boot messages before the header
        elif not samples.add(line):
            ignored += 1  # partial or corrupted lines
    ser.close()
    samples.close()
    features.close()

    if samples.file is None:
        print(f"No header line received. Is the board running the right firmware at {BAUD} baud?")
    print(f"Saved {samples.rows} samples to {samples.path}")
    if features.file:
        print(f"Saved {features.rows} board results to {features.path}")
    print(f"({ignored} other lines ignored)")


if __name__ == "__main__":
    main()