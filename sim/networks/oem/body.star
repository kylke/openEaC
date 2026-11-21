# SPDX-License-Identifier: Apache-2.0
# Network Description of a small body network: a door ECU and a body controller
# on one CAN bus, delivered by the vehicle maker (delivery.toml). Never edited
# here: Contributors extend it (adr/0009), e.g. ../door-supplier/door.star.

load("../../../domains/communication/network.star", "bus", "frame", "linear", "network", "signal", "values")

BODY = network(
    language = 1,
    contributor = "oem",
    buses = [bus(name = "Body", bitrate = 500000)],
    ecus = ["Door", "Bcm"],
    frames = [
        # Door -> Bcm, every 100 ms.
        frame(name = "DoorStatus", bus = "Body", id = 0x120, sender = "Door", send = "periodic", period_ms = 100, signals = [
            signal(name = "DoorOpen", start_bit = 0, bits = 1, receivers = ["Bcm"], conversion = values({0: "closed", 1: "open"})),
            signal(name = "DoorLocked", start_bit = 1, bits = 1, init = 1, receivers = ["Bcm"]),
            # Motorola: least significant bit at byte 2 bit 0, most significant bits in byte 1.
            signal(name = "DoorAngle", start_bit = 16, bits = 12, byte_order = "big", receivers = ["Bcm"]),
            signal(name = "DoorTemp", start_bit = 24, bits = 8, signed = True, init = -40, receivers = ["Bcm"], conversion = linear(unit = "degC")),
        ]),
        # Door -> Bcm, when the window position changes.
        frame(name = "DoorWindow", bus = "Body", id = 0x121, sender = "Door", length = 2, send = "on_change", signals = [
            signal(name = "WindowPos", start_bit = 0, bits = 10, receivers = ["Bcm"]),
        ]),
        # Bcm -> Door, every 50 ms and on change.
        frame(name = "BcmCommand", bus = "Body", id = 0x200, sender = "Bcm", length = 4, send = "mixed", period_ms = 50, signals = [
            signal(name = "LockRequest", start_bit = 0, bits = 2, receivers = ["Door"]),
            signal(name = "VehicleSpeed", start_bit = 8, bits = 16, receivers = ["Door"], conversion = linear(factor = 0.01, unit = "km/h")),
        ]),
    ],
)
