#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""door-gdb: debug the Door without a terminal, with gdb commands only, while
tools/clock_side.py lets it run: it stops at a breakpoint, shows a variable, steps and
goes on, and its frames still come. Not checked: their times, which a stop moves a
little (the Target's mcal/README.md, Debugging).
    gdb.py <build>/apps/door"""
import os
import pathlib
import socket
import subprocess
import sys

APP = pathlib.Path(sys.argv[1]).resolve()
CLOCK_SIDE = pathlib.Path(__file__).resolve().parents[7] / "tools/clock_side.py"
COMMANDS = [
    "tbreak Com_RxIndication",
    "continue",
    "print PduInfoPtr->SduLength",
    "backtrace 1",
    *["next"] * 3,
    *["stepi"] * 5,
    "finish",
    # Let it run on, for 8 more frames: 400 ms.
    "break Door_LockRequestReceived",
    "ignore 2 8",
    "continue",
    "info breakpoints",
]


def free_port():
    with socket.socket() as s:
        s.bind(("", 0))
        return s.getsockname()[1]


def main():
    clock = subprocess.Popen(
        [sys.executable, CLOCK_SIDE, APP, "--frame", "0x200:01000000:50"], stdout=subprocess.PIPE, text=True
    )
    try:
        gdb = subprocess.run(
            [APP / "door-debug", "-batch", *(arg for command in COMMANDS for arg in ("-ex", command))],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=40,
            env={**os.environ, "EAC_GDB_PORT": str(free_port())},
        )
        print(gdb.stdout)
        # The clock side ends with the ECU.
        trace = clock.communicate(timeout=10)[0]
    finally:
        clock.kill()
    print(trace)
    assert gdb.returncode == 0, gdb.returncode
    assert "$1 = 4\n" in gdb.stdout, "the Frame's length is not shown"
    assert "#0  Com_RxIndication (" in gdb.stdout, "no stop in Com_RxIndication"
    assert "breakpoint already hit 9 times" in gdb.stdout, "it did not run on"
    *frames, end = trace.splitlines()
    assert end == "the ECU ended", end
    status = [line.split()[2] for line in frames if line.split()[1] == "0x120"]
    assert len(status) >= 4 and set(status) == {"0201231500000000"}, status


if __name__ == "__main__":
    main()
