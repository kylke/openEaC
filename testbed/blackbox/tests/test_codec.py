# SPDX-License-Identifier: Apache-2.0
"""The Signal codec gives the bytes the com-signals Module Test checks on target
(same Signal shapes as DoorStatus)."""
from harness import decode, encode, physical, raw


def test_initial_values(body):
    status = body.frames["DoorStatus"]
    assert encode(status)[:4] == bytes.fromhex("020000d8")


def test_little_big_endian_and_signed_signals(body):
    status = body.frames["DoorStatus"]
    values = {"DoorOpen": 1, "DoorLocked": 1, "DoorAngle": 0xABC, "DoorTemp": -5}
    data = encode(status, values)
    assert data[:4] == bytes.fromhex("030abcfb")
    assert decode(status, data) == values


def test_command(body):
    command = body.frames["BcmCommand"]
    assert encode(command, {"LockRequest": 2, "VehicleSpeed": 0x1234}) == bytes.fromhex("02341200")


def test_physical_values(body):
    speed = body.signals["VehicleSpeed"]
    assert physical(speed, 5000) == 50.0
    assert raw(speed, 50.0) == 5000
    door_open = body.signals["DoorOpen"]
    assert physical(door_open, 1) == "open"
    assert raw(door_open, "closed") == 0
    assert physical(body.signals["DoorAngle"], 7) == 7
