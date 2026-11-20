# SPDX-License-Identifier: Apache-2.0
"""Signal values <-> frame bytes, with the Communication Domain's meaning:
start_bit is the least significant bit (bit b of byte n is n * 8 + b) for both
byte orders; a big-endian ("Motorola") Signal grows towards the first byte."""


def signal_bits(s):
    """Frame bit numbers of Signal s, least significant first (network.star)."""
    if s["byte_order"] == "little":
        return list(range(s["start_bit"], s["start_bit"] + s["bits"]))
    out = []
    p = s["start_bit"]
    for _ in range(s["bits"]):
        out.append(p)
        p = p + 1 if p % 8 != 7 else (p // 8 - 1) * 8
    return out


def encode(frame, values=None):
    """Bytes of frame with values (signal name -> int); other Signals at init."""
    values = values or {}
    data = bytearray(frame["length"])
    for s in frame["signals"]:
        raw = values.get(s["name"], s["init"]) & ((1 << s["bits"]) - 1)
        for i, b in enumerate(signal_bits(s)):
            if (raw >> i) & 1:
                data[b // 8] |= 1 << (b % 8)
    return bytes(data)


def decode(frame, data):
    """Signal name -> value of every Signal of frame in data."""
    values = {}
    for s in frame["signals"]:
        raw = 0
        for i, b in enumerate(signal_bits(s)):
            if b // 8 < len(data) and (data[b // 8] >> (b % 8)) & 1:
                raw |= 1 << i
        if s["signed"] and raw & (1 << (s["bits"] - 1)):
            raw -= 1 << s["bits"]
        values[s["name"]] = raw
    return values
