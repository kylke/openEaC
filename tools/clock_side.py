#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""A small clock side (spec/step-protocol.md): lets an ECU Application run without the
Network Simulator, for instance to debug it (<app>-debug), one Step of 1 ms after the
other, as fast as it goes, until the ECU ends.

    clock_side.py <build>/apps/<app> [--frame <can id>:<data>:<period in ms>]...

It may start before or after the ECU. It sends the given frames, for instance
--frame 0x200:01000000:50, on CAN controller 0, and prints each frame of the ECU: its
time in ms, CAN id and data. The test door-step (door.py) uses its classes."""
import argparse
import itertools
import os
import pathlib
import struct
import sys
import time

HELLO, FRAME, HELLO_REQUEST, RUN, DONE = range(5)
PROTOCOL_VERSION = 1
MS = 1_000_000  # ns


def encode(record):
    out, code = bytearray(1), 0
    for byte in record:
        if byte == 0:
            out[code] = len(out) - code
            code = len(out)
        out.append(byte)
    out[code] = len(out) - code
    return bytes(out) + b"\0"


def decode(run):
    out, at = bytearray(), 0
    while at < len(run):
        code = run[at]
        out += run[at + 1 : at + code]
        at += code
        if at < len(run):
            out.append(0)
    return bytes(out)


def run_until(until_ns):
    return encode(struct.pack("<BQ", RUN, until_ns))


def hello_request(token):
    return encode(struct.pack("<BI", HELLO_REQUEST, token))


def can_frame(can_id, data, controller=0):
    return encode(struct.pack("<BBBIBBI", FRAME, controller, 1, can_id, 0, len(data), 0) + data)


class ClockSide:
    """The two pipes, and the records that come out of the ECU."""

    def __init__(self, app):
        app = pathlib.Path(app).resolve()
        self.reader = open(app / f"{app.name}.step.out", "rb", buffering=0)
        self.writer = open(app / f"{app.name}.step.in", "wb", buffering=0)
        self.pending = b""
        self.tokens = itertools.count(int.from_bytes(os.urandom(3), "little") << 8)

    def close(self):
        self.reader.close()
        self.writer.close()

    def bytes_until_zero(self):
        while b"\0" not in self.pending:
            data = self.reader.read(4096)
            if not data:
                raise EOFError("the emulator ended")
            self.pending += data
        run, self.pending = self.pending.split(b"\0", 1)
        return run

    def record(self):
        while not (run := self.bytes_until_zero()):
            pass
        return decode(run)

    def hello(self):
        record = self.record()
        assert record[0] == HELLO and len(record) == 18 and record[14:] == bytes(4), record
        return struct.unpack("<BIQ", record[1:14])

    def step(self, until_ns, frames=b""):
        """One Step: the frames of the ECU, as (time_us, can_id, data), and when it stopped."""
        self.writer.write(frames + run_until(until_ns))
        return self.finish()

    def finish(self):
        sent = []
        while (record := self.record())[0] != DONE:
            kind, controller, inner, can_id, flags, length, time_us = struct.unpack("<BBBIBBI", record[:13])
            assert (kind, controller, inner, flags, length) == (FRAME, 0, 1, 0, len(record) - 13), record
            sent.append((time_us, can_id, record[13:].hex()))
        return sent, struct.unpack("<Q", record[1:])[0]

    def take_over(self):
        token = next(self.tokens)
        self.writer.write(hello_request(token))
        # First the rest of what an earlier clock side left.
        while (record := self.record())[:1] + record[14:] != struct.pack("<BI", HELLO, token):
            pass
        return struct.unpack("<BIQ", record[1:14])


def sent_frame(text):
    """<can id>:<data>:<period in ms>, as (record, period)."""
    can_id, data, period_ms = text.split(":")
    can_id, data, period_ms = int(can_id, 0), bytes.fromhex(data), int(period_ms)
    if not 0 <= can_id <= 0x7FF or len(data) > 8 or period_ms < 1:
        raise ValueError(text)
    return can_frame(can_id, data), period_ms


def write(line):
    try:
        print(line, flush=True)
    except BrokenPipeError:  # nobody reads any more (| head)
        os._exit(0)


def main():
    parser = argparse.ArgumentParser(description="Let an ECU Application run, without the Network Simulator.")
    parser.add_argument("app", type=pathlib.Path, help="<build>/apps/<app>, where the ECU's pipes are")
    parser.add_argument("--frame", type=sent_frame, action="append", default=[], metavar="ID:DATA:PERIOD_MS")
    args = parser.parse_args()
    app = args.app.resolve()
    if not (app / f"{app.name}.elf").exists():
        parser.error(f"no {app.name}.elf in {app}: build it first")
    try:
        # The ECU's script makes the pipes; opening them waits for the ECU.
        while not (app / f"{app.name}.step.in").exists() or not (app / f"{app.name}.step.out").exists():
            time.sleep(0.05)
        clock = ClockSide(app)
        version, _, now_ns = clock.take_over()
        if version != PROTOCOL_VERSION:
            sys.exit(f"clock_side.py: the ECU speaks version {version} of the step protocol, not {PROTOCOL_VERSION}")
        for ms in itertools.count(now_ns // MS):
            frames = b"".join(record for record, period_ms in args.frame if ms % period_ms == 0)
            for time_us, can_id, data in clock.step((ms + 1) * MS, frames)[0]:
                write(f"{time_us / 1000:.3f} {can_id:#05x} {data}")
    except (EOFError, BrokenPipeError):
        write("the ECU ended")
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
