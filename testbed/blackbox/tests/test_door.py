# SPDX-License-Identifier: Apache-2.0
"""The Door ECU (testbed/apps/door) seen from its bus and console only."""
import time

from harness import decode

PERIOD_US = 100_000
TOLERANCE_US = 1_000  # task scheduling in the ECU, not host jitter: times are ECU times


def frames(ecu, name, network, count=None, seconds=None):
    """Frames `name` the ECU sends, until count of them or seconds have passed."""
    frame = network.frames[name]
    out = []
    deadline = time.monotonic() + (seconds if seconds is not None else 5.0)
    while time.monotonic() < deadline and (count is None or len(out) < count):
        f = ecu.channels[frame["bus"]].receive(timeout=max(0.0, deadline - time.monotonic()))
        if f is not None and f.can_id == frame["id"]:
            out.append(f)
    return out


def test_door_status_every_100_ms_of_ecu_time(door, door_network):
    status = frames(door, "DoorStatus", door_network, count=10)
    assert len(status) == 10
    periods = [b.time_us - a.time_us for a, b in zip(status, status[1:])]
    assert all(abs(p - PERIOD_US) <= TOLERANCE_US for p in periods), periods


def test_door_status_initial_values(door, door_network):
    first = frames(door, "DoorStatus", door_network, count=1)[0]
    assert decode(door_network.frames["DoorStatus"], first.data) == {
        "DoorOpen": 0, "DoorLocked": 1, "DoorAngle": 0x123, "DoorTemp": 21,
    }


def test_door_window_is_sent_once_when_it_changes(door, door_network):
    window = frames(door, "DoorWindow", door_network, seconds=1.6)
    assert len(window) == 1
    assert abs(window[0].time_us - 1_000_000) <= 20_000
    assert decode(door_network.frames["DoorWindow"], window[0].data) == {"WindowPos": 512}


def test_lock_request_drives_door_locked(door, door_network, bcm):
    def door_locked():
        f = frames(door, "DoorStatus", door_network, count=1)[0]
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
