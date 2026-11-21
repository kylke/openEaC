# SPDX-License-Identifier: Apache-2.0
# Network Extension of the Door supplier (adr/0009): what it adds to the vehicle
# maker's body network for the Door ECU it builds. Applications implementing the
# Door load DOOR.

load("../oem/body.star", "BODY")
load("../../../domains/communication/network.star", "extend", "receiver")

DOOR = extend(
    BODY,
    contributor = "door-supplier",
    ecus = ["Door"],
    # The Door treats the lock request as lost after 200 ms without BcmCommand.
    receivers = {"LockRequest": {"Door": receiver(timeout_ms = 200)}},
)
