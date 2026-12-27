#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""door-step: the Door ECU Application in Simulation time (spec/step-protocol.md),
driven by this small clock side, which also plays the Bcm. It uses no Network
Simulator: the protocol needs none (adr/0013).
    door.py <build>/apps/door"""
import ctypes
import itertools
import os
import pathlib
import select
import signal
import struct
import subprocess
import sys
import tempfile
import time
import unittest

HELLO, FRAME, HELLO_REQUEST, RUN, DONE = range(5)
MS = 1_000_000  # ns
# How late a Step may end (the Target's mcal/README.md).
LATE_MAX_NS = 60_000
PR_SET_PDEATHSIG = 1
TOKENS = itertools.count(0xC0DE0001)
APP = pathlib.Path(sys.argv.pop(1)).resolve()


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


def bcm_command(lock_request, controller=0):
    data = bytes([lock_request, 0, 0, 0])
    return encode(struct.pack("<BBBIBBI", FRAME, controller, 1, 0x200, 0, len(data), 0) + data)


class ClockSide:
    """The two pipes, and the records that come out of the ECU."""

    def __init__(self):
        self.reader = open(f"{APP}/door.step.out", "rb", buffering=0)
        self.writer = open(f"{APP}/door.step.in", "wb", buffering=0)
        self.pending = b""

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
        token = next(TOKENS)
        self.writer.write(hello_request(token))
        # First the rest of what an earlier clock side left.
        while (record := self.record())[:1] + record[14:] != struct.pack("<BI", HELLO, token):
            pass
        return struct.unpack("<BIQ", record[1:14])


def die_with_the_test():
    """An ECU outlives its clock side by design, not a test that ctest kills."""
    ctypes.CDLL(None).prctl(PR_SET_PDEATHSIG, signal.SIGKILL)


class Door:
    def __init__(self):
        self.console_file = tempfile.TemporaryFile()
        self.process = subprocess.Popen(
            [f"{APP}/door-run"],
            stdin=subprocess.DEVNULL,
            stdout=self.console_file,
            start_new_session=True,
            preexec_fn=die_with_the_test,
        )
        self.wait_for_the_hello()
        self.clock = ClockSide()

    def wait_for_the_hello(self):
        """Opening a pipe that no ECU opened would wait for ever."""
        out = f"{APP}/door.step.out"
        while not os.path.exists(out):
            self.check_it_runs()
            time.sleep(0.01)
        reader = os.open(out, os.O_RDONLY | os.O_NONBLOCK)
        while not select.select([reader], [], [], 0.05)[0]:
            self.check_it_runs()
        os.close(reader)

    def check_it_runs(self):
        if self.process.poll() is not None:
            raise RuntimeError(f"door-run ended with status {self.process.returncode}: {self.console()}")

    def console(self):
        self.console_file.seek(0)
        return self.console_file.read().decode().splitlines()

    def close(self):
        self.clock.close()
        if self.process.poll() is None:
            os.killpg(self.process.pid, signal.SIGKILL)
        self.process.wait()
        self.console_file.close()


def drive(door, first_ms, last_ms, silent_from_ms=None):
    """Steps of 1 ms, BcmCommand every 50 ms: everything the ECU answers."""
    log = []
    for ms in range(first_ms, last_ms):
        send = ms % 50 == 0 and (silent_from_ms is None or ms < silent_from_ms)
        log.append(door.clock.step((ms + 1) * MS, bcm_command(1 + ms // 500 % 2) if send else b""))
    return log


class StepTest(unittest.TestCase):
    def door(self):
        door = Door()
        self.addCleanup(door.close)
        version, controllers, stopped = door.clock.hello()
        self.assertEqual((version, controllers), (1, 1))
        self.assertLess(stopped, LATE_MAX_NS)
        return door

    def test_periods_and_timeouts_in_simulation_time(self):
        door = self.door()
        log = drive(door, 0, 1145, silent_from_ms=1000)
        self.assertNotIn("LockRequest lost", door.console())
        log += drive(door, 1145, 1165, silent_from_ms=1000)
        self.assertEqual(door.console()[-1], "LockRequest lost")
        log += drive(door, 1165, 1400, silent_from_ms=1000)
        for ms, (frames, stopped) in enumerate(log):
            until = (ms + 1) * MS
            self.assertGreaterEqual(stopped, until)
            self.assertLessEqual(stopped, until + LATE_MAX_NS)
            for time_us, _, _ in frames:  # sent in this Step
                self.assertLessEqual(ms * 1000, time_us)
                self.assertLessEqual(time_us * 1000, stopped)
        status = [time_us for frames, _ in log for time_us, can_id, _ in frames if can_id == 0x120]
        self.assertEqual(len(status), 14)
        for a, b in zip(status, status[1:]):
            # Once it has received a command, the Door works about 90 us longer before it sends.
            self.assertAlmostEqual(b - a, 100_000, delta=500)
        self.assertEqual(sum(can_id == 0x121 for frames, _ in log for _, can_id, _ in frames), 1)
        console = door.console()
        # 20 commands; the one at time 0 comes before the CAN controller is started and is
        # dropped (spec section 5). The last one comes at 950 ms: lost at about 1150
        # and 1350 ms.
        self.assertEqual(sum(line.startswith("LockRequest ") and line[-1] in "12" for line in console), 19)
        self.assertEqual(console.count("LockRequest lost"), 2)
        self.assertEqual([line for line in console if "rror" in line or "shutdown" in line], [])

    def test_runs_are_the_same_whatever_the_host_does(self):
        first = self.door()
        expected = drive(first, 0, 1000)
        first.close()
        second = self.door()
        log = drive(second, 0, 300)
        time.sleep(0.3)  # the clock side pauses
        log += drive(second, 300, 600)
        self.assertEqual(log, expected[:600])
        # The clock side ends in the middle of a Step; another takes over.
        second.clock.writer.write(bcm_command(2) + run_until(601 * MS))
        second.clock.close()
        time.sleep(0.05)
        second.clock = ClockSide()
        version, controllers, stopped = second.clock.take_over()
        self.assertEqual((version, controllers, stopped >= 601 * MS), (1, 1, True))
        # The ECU spent a few instructions on the hello request (spec section 2): the
        # same frames, at times that differ by less than 1 us.
        for (frames, stopped), (other_frames, other) in zip(drive(second, 601, 1000), expected[601:], strict=True):
            self.assertAlmostEqual(stopped, other, delta=1_000)
            self.assertEqual([frame[1:] for frame in frames], [frame[1:] for frame in other_frames])
            for (time_us, _, _), (other_us, _, _) in zip(frames, other_frames):
                self.assertAlmostEqual(time_us, other_us, delta=1)

    def test_a_time_already_reached_ends_at_once(self):
        door = self.door()
        _, stopped = door.clock.step(20 * MS)
        for until in (0, 20 * MS, stopped):
            frames, again = door.clock.step(until)
            self.assertEqual(frames, [])
            self.assertLess(again - stopped, LATE_MAX_NS)
            stopped = again
        _, stopped = door.clock.step(21 * MS)
        self.assertLess(stopped, 21 * MS + LATE_MAX_NS)

    def test_the_step_size_may_change(self):
        door = self.door()
        now = 0
        times = []
        for size in [100_000] * 10 + [33_333] * 30 + [5 * MS] * 4 + [500 * MS] + [1] * 5:
            now += size
            frames, stopped = door.clock.step(now)
            self.assertGreaterEqual(stopped, now)
            now = max(now, stopped)
            times += [time_us for time_us, can_id, _ in frames if can_id == 0x120]
        self.assertEqual([round(t / 100_000, 2) for t in times], [0.1, 1.1, 2.1, 3.1, 4.1, 5.1])

    def test_many_frames_and_frames_of_others(self):
        door = self.door()
        door.clock.step(50 * MS)
        # Several writes, each of at most 4096 bytes and of whole records.
        for _ in range(5):
            door.clock.writer.write(bcm_command(1) * 100)
        door.clock.writer.write(bcm_command(2) + bcm_command(1, controller=1) + encode(b"\x7f\x01") + b"\x05\x01\x02\0")
        door.clock.step(200 * MS)
        self.assertEqual(door.console()[-1], "LockRequest 2")

    def test_a_large_step_takes_no_time_from_the_os(self):
        door = self.door()
        door.clock.step(50 * MS)
        status = []
        # 60 us each: every batch takes longer than several of the OS's ticks.
        for ms in range(60, 1060, 10):
            frames, stopped = door.clock.step(ms * MS, bcm_command(1) * 60)
            self.assertLess(stopped, ms * MS + LATE_MAX_NS)
            status += [time_us for time_us, can_id, _ in frames if can_id == 0x120]
        self.assertEqual(len(status), 10)
        self.assertAlmostEqual(status[-1] - status[0], 900_000, delta=4_000)

    def test_taking_over_from_one_that_left_a_hello_unread(self):
        door = self.door()
        for left in (b"", hello_request(1) + run_until(50 * MS)):
            # ends without reading an answer, perhaps in the middle of a Step
            door.clock.writer.write(hello_request(1) + left)
            door.clock.close()
            door.clock = ClockSide()
            _, _, stopped = door.clock.take_over()
            if left:
                self.assertGreaterEqual(stopped, 50 * MS)
        _, stopped = door.clock.step(60 * MS)
        self.assertLess(abs(stopped - 60 * MS), LATE_MAX_NS)

    def test_a_second_ecu_on_the_same_pipes_is_refused(self):
        door = self.door()
        second = subprocess.run([f"{APP}/door-run"], capture_output=True, text=True, timeout=5)
        self.assertEqual(second.returncode, 1)
        self.assertIn("door-run: door already runs", second.stderr)
        door.clock.step(10 * MS)  # the first is unharmed

    def test_an_argument_is_refused(self):
        run = subprocess.run([f"{APP}/door-run", "--step"], capture_output=True, text=True, timeout=5)
        self.assertEqual((run.returncode, run.stderr), (2, "door-run: unknown argument --step\n"))

    def test_the_end_of_the_emulator_ends_the_stream(self):
        door = self.door()
        door.clock.step(10 * MS)
        os.killpg(door.process.pid, signal.SIGKILL)
        with self.assertRaises((EOFError, BrokenPipeError)):
            door.clock.step(11 * MS)


if __name__ == "__main__":
    unittest.main(verbosity=2)
