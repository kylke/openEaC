# SPDX-License-Identifier: Apache-2.0
# Signals of many widths, positions, byte orders and signs, each alone in a Frame
# the Unit sends and in one it receives; and Neighbours, three Signals side by side.
load("../../../../domains/communication/network.star", "bus", "frame", "network", "signal")

# (byte_order, bits, start_bit, signed). The start bit is the least significant bit's.
# 57 bits off a byte boundary, 63 and 64 bits touch all 8 bytes of a Frame.
_LAYOUTS = [
    ("little", 7, 1, True),
    ("little", 12, 6, True),
    ("little", 16, 8, False),
    ("little", 24, 4, True),
    ("little", 32, 0, True),
    ("little", 33, 31, False),
    ("little", 57, 3, True),
    ("little", 64, 0, False),
    ("little", 63, 0, True),
    ("big", 7, 1, True),
    ("big", 12, 20, True),
    ("big", 16, 8, False),
    ("big", 24, 28, True),
    ("big", 32, 24, True),
    ("big", 33, 39, False),
    ("big", 57, 58, True),
    ("big", 64, 56, False),
    ("big", 63, 56, True),
]

def _frame(prefix, id, sender, receiver, layout):
    byte_order, bits, start_bit, signed = layout
    name = "%s%s%dAt%d" % (prefix, byte_order.capitalize(), bits, start_bit)
    return frame(name = name, bus = "Bus", id = id, sender = sender, send = "on_change", signals = [
        signal(name = name, start_bit = start_bit, bits = bits, byte_order = byte_order, signed = signed, receivers = [receiver]),
    ])

NETWORK = network(
    language = 1,
    contributor = "com-test",
    buses = [bus(name = "Bus", bitrate = 500000)],
    ecus = ["Unit", "Peer"],
    frames = [
        _frame("Tx", 0x100 + i, "Unit", "Peer", layout)
        for i, layout in enumerate(_LAYOUTS)
    ] + [
        _frame("Rx", 0x200 + i, "Peer", "Unit", layout)
        for i, layout in enumerate(_LAYOUTS)
    ] + [
        frame(name = "Neighbours", bus = "Bus", id = 0x300, sender = "Unit", send = "on_change", signals = [
            signal(name = "Before", start_bit = 0, bits = 3, receivers = ["Peer"]),
            signal(name = "Middle", start_bit = 3, bits = 10, receivers = ["Peer"]),
            signal(name = "After", start_bit = 13, bits = 51, receivers = ["Peer"]),
        ]),
    ],
)
