# SPDX-License-Identifier: Apache-2.0
"""The Door ECU (testbed/apps/door) seen from its bus and console only."""
import re
import time

import pytest

from netsim import decode

PERIOD_US = 100_000
TOLERANCE_US = 1_000  # task scheduling in the ECU, not host jitter: times are ECU times


# What the Door writes on its console when the stack reports a problem (Door.c,
# Door_DetError, ErrorHook, ShutdownHook).
TROUBLE = re.compile(r"^(Det error|OS error|OS shutdown)")


@pytest.fixture(autouse=True)
def no_reported_errors(door):
    """No test may make the Door's stack report an error to Det or the OS."""
    yield
    assert not [line for line in door.console if TROUBLE.match(line)], door.console


HANG_S = 10.0  # host time: only a guard against a hang, never a test of timing


def frames(ecu, name, network, count):
    """The next `count` Frames `name` the ECU sends; fails if they don't come."""
    frame = network.frames[name]
    out = []
    deadline = time.monotonic() + HANG_S
    while len(out) < count:
        f = ecu.channels[frame["bus"]].receive(timeout=max(0.0, deadline - time.monotonic()))
        assert f is not None, f"{len(out)} of {count} {name} within {HANG_S} s of host time"
        if f.can_id == frame["id"]:
            out.append(f)
    return out


def frames_until(ecu, bus, time_us):
    """Every frame the ECU sends on `bus` until one at ECU time `time_us` or later
    (included). DoorStatus, every 100 ms, keeps the ECU clock coming."""
    out = []
    deadline = time.monotonic() + HANG_S
    while not out or out[-1].time_us < time_us:
        f = ecu.channels[bus].receive(timeout=max(0.0, deadline - time.monotonic()))
        assert f is not None, f"no frame on {bus} up to {time_us} us of ECU time (last: {out[-1:]})"
        out.append(f)
    return out


def test_door_status_every_100_ms_of_ecu_time(door, door_network):
    status = frames(door, "DoorStatus", door_network, count=10)
    assert len(status) == 10
    periods = [b.time_us - a.time_us for a, b in zip(status, status[1:])]
    assert all(abs(p - PERIOD_US) <= TOLERANCE_US for p in periods), periods


def test_door_status_initial_values(door, door_network):
    (first,) = frames(door, "DoorStatus", door_network, count=1)
    assert decode(door_network.frames["DoorStatus"], first.data) == {
        "DoorOpen": 0, "DoorLocked": 1, "DoorAngle": 0x123, "DoorTemp": 21,
    }


def test_door_sends_only_its_frames_with_their_lengths(door, door_network):
    """Everything on the bus is a Frame the Door sends, with the Frame's length."""
    own = {f["id"]: f for f in door_network.sent_by("Door")}
    seen = set()
    for f in frames_until(door, "Body", 1_500_000):  # DoorWindow goes out at 1 s
        assert f.can_id in own, f"unexpected frame id {f.can_id:#x}"
        assert len(f.data) == own[f.can_id]["length"], (own[f.can_id]["name"], f.data)
        seen.add(own[f.can_id]["name"])
    assert seen == {"DoorStatus", "DoorWindow"}


def test_door_window_is_sent_once_when_it_changes(door, door_network):
    window_id = door_network.frames["DoorWindow"]["id"]
    window = [f for f in frames_until(door, "Body", 1_600_000) if f.can_id == window_id]
    assert len(window) == 1
    assert abs(window[0].time_us - 1_000_000) <= 20_000
    assert decode(door_network.frames["DoorWindow"], window[0].data) == {"WindowPos": 512}


def test_lock_request_drives_door_locked(door, door_network, bcm):
    def door_locked():
        (f,) = frames(door, "DoorStatus", door_network, count=1)
        return decode(door_network.frames["DoorStatus"], f.data)["DoorLocked"]

    door.drain_console()
    bcm.set(LockRequest=2)
    door.wait_console(r"^LockRequest 2$")
    frames(door, "DoorStatus", door_network, count=1)  # possibly built before the request
    assert door_locked() == 0
    bcm.set(LockRequest=1)
    door.wait_console(r"^LockRequest 1$")
    frames(door, "DoorStatus", door_network, count=1)
    assert door_locked() == 1
    bcm.set(LockRequest=0)  # 0 keeps the state
    door.wait_console(r"^LockRequest 0$")
    frames(door, "DoorStatus", door_network, count=1)
    assert door_locked() == 1


def test_lock_request_times_out_when_the_bcm_goes_silent(door, bcm):
    door.wait_console(r"^LockRequest 0$")  # the Bcm's BcmCommand every 50 ms
    seen = len(door.console)
    time.sleep(0.5)
    assert "LockRequest lost" not in door.console[seen:]
    bcm.silence("Bcm")
    door.drain_console()
    door.wait_console(r"^LockRequest lost$", timeout=1.0)


def test_lock_request_timeout_repeats_while_nothing_comes(door):
    """Without the Bcm, the timeout runs again and again (every 200 ms of ECU time:
    the exact timing is checked by the com-signals Module Test)."""
    door.wait_console(r"^LockRequest lost$", timeout=1.0)
    door.wait_console(r"^LockRequest lost$", timeout=1.0)
    door.wait_console(r"^LockRequest lost$", timeout=1.0)


def test_a_record_that_lost_its_last_byte_is_dropped(door):
    """spec/bus-channel.md, vector "last group one byte short": the Door must drop it,
    not complete it with a byte left over from the record before."""
    channel = door.channels["Body"]
    door.wait_console(r"^LockRequest lost$", timeout=1.0)  # running, nothing received yet
    channel.send(0x200, bytes([0x02, 0x34, 0x12, 0x01]))
    door.wait_console(r"^LockRequest 2$")
    channel.sock.sendall(bytes.fromhex("02 01 02 02 01 01 02 04 01 01 01 05 01 34 12 00"))  # LockRequest 1, short
    # Com reads its Signals in its main function: leave it several periods before
    # the next frame overwrites the value (a host delay that can only weaken the test).
    time.sleep(0.2)
    channel.send(0x200, bytes([0x00, 0x34, 0x12, 0x01]))
    door.wait_console(r"^LockRequest 0$")
    assert "LockRequest 1" not in door.console, door.console


def test_the_door_answers_a_hello_request(door):
    """spec/bus-channel.md, version 2: a client that joins a running ECU asks for its
    hello, and the ECU sends one again."""
    channel = door.channels["Body"]
    assert channel.hello == (2, 0)
    assert channel.request_hello(timeout=HANG_S) == 0
