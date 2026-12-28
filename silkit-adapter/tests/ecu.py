#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""An ECU of the step protocol without an emulator, for adapter.rs.

    ecu.py <pipes> run|crash|restart|refuse|many|clean

In each Step it prints "<until ms> <id>:<step in its data> ..." for the Frames it
got, and sends the Frame 0x120 with the number of the Step. In its Step 100 it
crashes, or starts again; it starts again in its Step 150 too.
With `clean` it takes a while to clean up when it is stopped.
With `many` it is on two buses, sends MANY Frames in each Step, with the same id
in 11 and in 29 bits, and prints them as "<controller>:<id>[x]:<number>"."""
import os
import signal
import struct
import sys
import time

MANY = 5000  # more than a pipe holds
pipes, mode = sys.argv[1:]
if mode == "refuse":
    sys.exit("already runs")


def clean_up(_signal, _frame):
    time.sleep(0.3)
    print("cleaned", flush=True)
    sys.exit()


if mode == "clean":
    signal.signal(signal.SIGTERM, clean_up)
for end in (".in", ".out"):
    if not os.path.exists(pipes + end):
        os.mkfifo(pipes + end)
source, sink = open(pipes + ".in", "r+b", 0), open(pipes + ".out", "r+b", 0)


def send(record):
    groups = record.split(b"\0")
    sink.write(b"".join(bytes([len(g) + 1]) + g for g in groups) + b"\0")


def records():
    buffer = b""
    while True:
        buffer += source.read(4096)
        *runs, buffer = buffer.split(b"\0")
        for run in filter(None, runs):
            groups = []
            while run:
                groups.append(run[1 : run[0]])
                run = run[run[0] :]
            yield b"\0".join(groups)


def hello(time_ns, token):
    send(struct.pack("<BBIQI", 0, 1, 3 if mode == "many" else 1, time_ns, token))


hello(2000, 0)
step, got = 0, []
for record in records():
    if record[0] == 1:
        controller, _, can_id, extended = struct.unpack_from("<BBIB", record, 1)
        number = int.from_bytes(record[14:16], "little")
        got.append(f"{controller}:{can_id:x}{'x' * extended}:{number}" if mode == "many" else f"{can_id:x}:{number}")
    elif record[0] == 2:
        hello(0, *struct.unpack("<I", record[1:]))
    elif record[0] == 3:
        (until_ns,) = struct.unpack("<Q", record[1:])
        print(f"{until_ns / 1e6:g}", *got, flush=True)
        step, got = step + 1, []
        if step == 100 and mode == "crash":
            sys.exit(3)
        if step in (100, 150) and mode == "restart":
            hello(2000, 0)
            continue
        if mode == "many":
            for i in range(MANY):
                send(struct.pack("<BBBIBBIBH", 1, i % 2, 1, 0x123, i // 2 % 2, 3, 0, 2, i))
        else:
            send(struct.pack("<BBBIBBIBH", 1, 0, 1, 0x120, 0, 3, 0, 2, step - 1))
        send(struct.pack("<BQ", 4, until_ns + 40))
