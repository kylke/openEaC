# SPDX-License-Identifier: Apache-2.0
# The network of the com-signals Module Test: one ECU under test (Unit) and the
# Peer it talks to, with a Frame of each kind Com handles. Not a Delivery: it
# belongs to the test.

load("../../../../domains/communication/network.star", "bus", "frame", "network", "receiver", "signal")

NETWORK = network(
    language = 1,
    contributor = "com-test",
    buses = [bus(name = "Bus", bitrate = 500000)],
    ecus = ["Unit", "Peer"],
    frames = [
        # Periodic, every 100 ms: little-endian, big-endian and signed Signals, two initial values.
        frame(name = "Status", bus = "Bus", id = 0x120, sender = "Unit", send = "periodic", period_ms = 100, signals = [
            signal(name = "Open", start_bit = 0, bits = 1, receivers = ["Peer"]),
            signal(name = "Locked", start_bit = 1, bits = 1, init = 1, receivers = ["Peer"]),
            # Motorola: least significant bit at byte 2 bit 0, most significant bits in byte 1.
            signal(name = "Angle", start_bit = 16, bits = 12, byte_order = "big", receivers = ["Peer"]),
            signal(name = "Temp", start_bit = 24, bits = 8, signed = True, init = -40, receivers = ["Peer"]),
        ]),
        # On change only.
        frame(name = "Window", bus = "Bus", id = 0x121, sender = "Unit", length = 2, send = "on_change", signals = [
            signal(name = "Position", start_bit = 0, bits = 10, receivers = ["Peer"]),
        ]),
        # Received, with a timeout on Request.
        frame(name = "Command", bus = "Bus", id = 0x200, sender = "Peer", length = 4, send = "mixed", period_ms = 50, signals = [
            signal(name = "Request", start_bit = 0, bits = 2, receivers = {"Unit": receiver(timeout_ms = 200)}),
            signal(name = "Speed", start_bit = 8, bits = 16, receivers = ["Unit"]),
        ]),
        # Received once, then lost: Level keeps its value.
        frame(name = "Tank", bus = "Bus", id = 0x201, sender = "Peer", length = 1, send = "periodic", period_ms = 50, signals = [
            signal(name = "Level", start_bit = 0, bits = 8, init = 7, receivers = {"Unit": receiver(timeout_ms = 200)}),
        ]),
    ],
)
