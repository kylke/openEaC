# SPDX-License-Identifier: Apache-2.0
# The network of the pdur-routing Module Test: the ECU under test (Unit) sends two
# Frames and receives two, so each direction has more than one route. Not a
# Delivery: it belongs to the test.

load("../../../../domains/communication/network.star", "bus", "frame", "network", "signal")

NETWORK = network(
    language = 1,
    contributor = "pdur-test",
    buses = [bus(name = "Bus", bitrate = 500000)],
    ecus = ["Unit", "Peer"],
    frames = [
        frame(name = "TxLong", bus = "Bus", id = 0x100, sender = "Unit", send = "periodic", period_ms = 100, signals = [
            signal(name = "A", start_bit = 0, bits = 8, receivers = ["Peer"]),
        ]),
        frame(name = "TxShort", bus = "Bus", id = 0x101, sender = "Unit", length = 2, send = "on_change", signals = [
            signal(name = "B", start_bit = 0, bits = 16, receivers = ["Peer"]),
        ]),
        frame(name = "RxLong", bus = "Bus", id = 0x200, sender = "Peer", length = 4, send = "periodic", period_ms = 50, signals = [
            signal(name = "C", start_bit = 0, bits = 32, receivers = ["Unit"]),
        ]),
        frame(name = "RxShort", bus = "Bus", id = 0x201, sender = "Peer", length = 1, send = "on_change", signals = [
            signal(name = "D", start_bit = 0, bits = 8, receivers = ["Unit"]),
        ]),
    ],
)
