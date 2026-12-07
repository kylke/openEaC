# SPDX-License-Identifier: Apache-2.0
# Com Module Generator: a Tx I-PDU's initial bytes, with Signals whose set bits
# lie only beyond the first bytes of the Frame.

load("../../../../domains/communication/network.star", "bus", "frame", "network", "signal")
load("../../../generator_tests.star", "a_target")

NET = network(
    language = 1,
    contributor = "oem",
    buses = [bus(name = "Body")],
    ecus = ["Door", "Bcm"],
    frames = [
        frame(name = "High", bus = "Body", id = 0x130, sender = "Door", send = "on_change", signals = [
            # little endian, bits 32 to 47: 0x45 in byte 4, 0x23 in byte 5
            signal(name = "Mid", start_bit = 32, bits = 16, init = 0x2345),
            # big endian from bit 56: 0xBC in byte 7, then 0xA in the low bits of byte 6
            signal(name = "Last", start_bit = 56, bits = 12, byte_order = "big", init = 0xABC),
        ]),
        # Com needs a Frame the Door receives too.
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", length = 1, period_ms = 50, signals = [
            signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"]),
        ]),
    ],
)

def test_initial_bytes_beyond_the_first_ones():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = NET, ecu = "Door", buses = {"Body": "CAN0"})
    high = [p for p in generate("Com")["Com_Cfg.h"][1]["tx_ipdus"] if p["name"] == "High"][0]
    assert_eq(high["init"], [0, 0, 0, 0, 0x45, 0x23, 0x0A, 0xBC])
