# SPDX-License-Identifier: Apache-2.0
"""The Signal codec gives the bytes the com-smoke Scenario checks on target."""
from harness import decode, encode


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
