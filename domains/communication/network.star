# SPDX-License-Identifier: Apache-2.0
# Network Description built-ins (adr/0008): buses, ECUs, Frames and Signals of a
# vehicle network, as a plain Starlark value.
#
# Pure Starlark on purpose: no natives of the Config Generator and no type
# annotations, so any Starlark engine can load a Network Description and read it
# as dicts and lists (the Config Generator through implements(network = ...), bus-side
# tools directly). Each constructor checks its own fields and network() the rules
# between objects; errors are fail()s, so the traceback points at the file and line
# of the faulty call.
#
# A Network Description loads this file and defines one value:
#
#   load("../domains/communication/network.star", "network", "bus", "frame", "signal")
#   BODY = network(buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
#       frame(name = "DoorStatus", bus = "Body", id = 0x120, sender = "Door", period_ms = 100, signals = [
#           signal(name = "DoorOpen", start_bit = 0, bits = 1, receivers = ["Bcm"]),
#       ]),
#   ])
#
# Frames are classic CAN frames (11-bit ids, up to 8 bytes). The value:
#   {"buses": [{"name", "bitrate"}], "ecus": [name],
#    "frames": [{"name", "bus", "id", "sender", "length", "send", "period_ms",
#                "signals": [{"name", "start_bit", "bits", "byte_order", "signed", "init", "receivers"}]}]}

SEND = ["periodic", "on_change", "mixed"]
BYTE_ORDERS = ["little", "big"]

_FIRST = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"
_REST = _FIRST + "0123456789"

def _is_c_identifier(name):
    if type(name) != "string" or name == "" or name[0] not in _FIRST:
        return False
    for c in name.elems():
        if c not in _REST:
            return False
    return True

def _name(kind, name):
    if not _is_c_identifier(name):
        fail("%s `%s`: the name must be a C identifier" % (kind, name))

def _pow2(n):
    """2 to the power n. Not 1 << n: starlark-rust, the engine of the Config
    Generator and of starlark-pyo3, gives a negative number when a shift result
    falls between 2^31 and 2^32 (1 << 31 == -2147483648)."""
    value = 1
    for _ in range(n):
        value = value * 2
    return value

def _int(what, value):
    if type(value) != "int":
        fail("%s must be an integer, got %r" % (what, value))

def bus(*, name, bitrate = 500000):
    """A CAN bus of the network. bitrate in bit/s."""
    _name("bus", name)
    _int("bus `%s`: bitrate" % name, bitrate)
    if bitrate <= 0:
        fail("bus `%s`: bitrate must be positive" % name)
    return {"name": name, "bitrate": bitrate}

def signal_bits(s):
    """The bits of Signal s as frame bit numbers (byte * 8 + bit), least
    significant first; a negative number when s goes before the first byte."""
    if s["byte_order"] == "little":
        return list(range(s["start_bit"], s["start_bit"] + s["bits"]))
    out = []
    p = s["start_bit"]
    for _ in range(s["bits"]):
        out.append(p)
        p = p + 1 if p % 8 != 7 else (p // 8 - 1) * 8
    return out

def signal(*, name, start_bit, bits, receivers = [], byte_order = "little", signed = False, init = 0):
    """A value packed in a frame. start_bit: position of its least significant bit
    (bit b of byte n is n * 8 + b), for both byte orders, as AUTOSAR numbers it.
    bits: 1 to 64. byte_order: "little" (Intel) or "big" (Motorola). receivers:
    the ECUs that read it. init: the value before anything is written or received."""
    _name("signal", name)
    _int("signal `%s`: start_bit" % name, start_bit)
    _int("signal `%s`: bits" % name, bits)
    _int("signal `%s`: init" % name, init)
    if bits < 1 or bits > 64:
        fail("signal `%s`: bits must be 1 to 64, got %d" % (name, bits))
    if byte_order not in BYTE_ORDERS:
        fail("signal `%s`: unknown byte_order `%s` (use %s)" % (name, byte_order, ", ".join(BYTE_ORDERS)))
    if type(signed) != "bool":
        fail("signal `%s`: signed must be True or False" % name)
    if signed and bits == 1:
        fail("signal `%s`: a 1-bit signal cannot be signed" % name)
    if start_bit < 0:
        fail("signal `%s`: start_bit must not be negative" % name)
    low = -_pow2(bits - 1) if signed else 0
    high = _pow2(bits - 1) - 1 if signed else _pow2(bits) - 1
    if init < low or init > high:
        fail("signal `%s`: init %d does not fit in %d %s bits" % (name, init, bits, "signed" if signed else "unsigned"))
    if type(receivers) != "list":
        fail("signal `%s`: receivers must be a list of ECU names" % name)
    return {
        "name": name,
        "start_bit": start_bit,
        "bits": bits,
        "byte_order": byte_order,
        "signed": signed,
        "init": init,
        "receivers": list(receivers),
    }

def frame(*, name, bus, id, sender, signals = [], length = 8, send = "periodic", period_ms = None):
    """A frame on a bus, sent by one ECU, carrying signals. id: 11-bit CAN id.
    length: bytes (1 to 8). send: "periodic" (every period_ms), "on_change" (when a
    Signal written by the sender changes value), or "mixed" (both)."""
    _name("frame", name)
    _int("frame `%s`: id" % name, id)
    _int("frame `%s`: length" % name, length)
    if id < 0 or id > 0x7FF:
        fail("frame `%s`: id 0x%x is not an 11-bit CAN id (extended ids are not supported yet)" % (name, id))
    if length < 1 or length > 8:
        fail("frame `%s`: length must be 1 to 8 bytes, got %d" % (name, length))
    if send not in SEND:
        fail("frame `%s`: unknown send `%s` (use %s)" % (name, send, ", ".join(SEND)))
    if send == "on_change":
        if period_ms != None:
            fail("frame `%s`: period_ms is only for periodic and mixed frames" % name)
    elif period_ms == None:
        fail("frame `%s`: a %s frame needs period_ms" % (name, send))
    else:
        _int("frame `%s`: period_ms" % name, period_ms)
        if period_ms <= 0:
            fail("frame `%s`: period_ms must be positive, got %d" % (name, period_ms))
    used = {}
    for s in signals:
        if type(s) != "dict" or "start_bit" not in s:
            fail("frame `%s`: signals must be signal(...) values" % name)
        for b in signal_bits(s):
            if b < 0 or b >= length * 8:
                fail("signal `%s`: does not fit in the %d bytes of frame `%s`" % (s["name"], length, name))
            if b in used:
                fail("signal `%s`: overlaps signal `%s` in frame `%s`" % (s["name"], used[b], name))
            used[b] = s["name"]
    return {
        "name": name,
        "bus": bus,
        "id": id,
        "sender": sender,
        "length": length,
        "send": send,
        "period_ms": period_ms,
        "signals": list(signals),
    }

def network(*, buses, ecus, frames):
    """A vehicle network: its buses, the names of its ECUs, and its frames."""
    known_buses = {}
    for b in buses:
        if type(b) != "dict" or "bitrate" not in b:
            fail("network: buses must be bus(...) values")
        if b["name"] in known_buses:
            fail("bus `%s` already declared" % b["name"])
        known_buses[b["name"]] = True
    known_ecus = {}
    for e in ecus:
        _name("ecu", e)
        if e in known_ecus:
            fail("ecu `%s` already declared" % e)
        known_ecus[e] = True
    frame_names = {}
    signal_names = {}
    ids = {}
    for f in frames:
        if type(f) != "dict" or "signals" not in f:
            fail("network: frames must be frame(...) values")
        if f["name"] in frame_names:
            fail("frame `%s` already declared" % f["name"])
        frame_names[f["name"]] = True
        if f["bus"] not in known_buses:
            fail("frame `%s`: unknown bus `%s`" % (f["name"], f["bus"]))
        if f["sender"] not in known_ecus:
            fail("frame `%s`: unknown sender `%s`" % (f["name"], f["sender"]))
        key = (f["bus"], f["id"])
        if key in ids:
            fail("frame `%s`: id 0x%x already used on bus `%s` by `%s`" % (f["name"], f["id"], f["bus"], ids[key]))
        ids[key] = f["name"]
        for s in f["signals"]:
            if s["name"] in signal_names:
                fail("signal `%s` already declared (in frame `%s`)" % (s["name"], signal_names[s["name"]]))
            signal_names[s["name"]] = f["name"]
            for r in s["receivers"]:
                if r not in known_ecus:
                    fail("signal `%s`: unknown receiver `%s`" % (s["name"], r))
                if r == f["sender"]:
                    fail("signal `%s`: `%s` sends frame `%s`, it cannot also receive it" % (s["name"], r, f["name"]))
    return {"buses": list(buses), "ecus": list(ecus), "frames": list(frames)}
