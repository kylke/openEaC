# SPDX-License-Identifier: Apache-2.0
# Com Module Generator: each value buffer's size in bytes (its bufferSize) is
# its number of values times the bytes of its C type, 64-bit values included.

load("../../../../domains/communication/network.star", "bus", "frame", "network", "signal")
load("../../../generator_tests.star", "a_target")

NET = network(
    language = 1,
    contributor = "oem",
    buses = [bus(name = "Body")],
    ecus = ["Door", "Bcm"],
    frames = [
        frame(name = "Mixed", bus = "Body", id = 0x130, sender = "Door", send = "on_change", signals = [
            signal(name = "Flag", start_bit = 0, bits = 1),
            signal(name = "Byte", start_bit = 8, bits = 8),
            signal(name = "Word", start_bit = 16, bits = 16),
            signal(name = "Long", start_bit = 32, bits = 32),
        ]),
        frame(name = "Wide", bus = "Body", id = 0x131, sender = "Door", send = "on_change", signals = [
            signal(name = "Odometer", start_bit = 0, bits = 64),
        ]),
        frame(name = "Clock", bus = "Body", id = 0x200, sender = "Bcm", period_ms = 50, signals = [
            signal(name = "Time", start_bit = 0, bits = 64, receivers = ["Door"]),
        ]),
    ],
)

def test_buffer_bytes_are_values_times_the_width_of_their_type():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = NET, ecu = "Door", buses = {"Body": "CAN0"})
    buffers = generate("Com")["Com_PBcfg.c"][1]["buffers"]
    assert_eq([(b["kind"], b["c_type"], b["size"], b["bytes"]) for b in buffers], [
        ("bool", "boolean", 1, 1),
        ("8", "uint8", 1, 1),
        ("16", "uint16", 1, 2),
        ("32", "uint32", 1, 4),
        ("64", "uint64", 2, 16),
    ])
