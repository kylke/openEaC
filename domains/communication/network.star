# SPDX-License-Identifier: Apache-2.0
# The network model (adr/0008, adr/0009): buses, ECUs, Frames, PDUs and Signals of
# a vehicle network, as plain Starlark values. A Network Description (the vehicle
# maker's) is built with network(); each Network Extension (a Contributor's) with
# extend(), which returns a new value and never changes a fact already set.
#
# Pure Starlark on purpose: no natives of the Config Generator and no type
# annotations, so any Starlark engine can load a network and read it as dicts and
# lists (the Config Generator through implements(network = ...), bus-side tools
# directly). Constructors check their own fields; network() and extend() check the
# whole value they return. Errors are fail()s, so the traceback points at the file
# and line of the faulty call.
#
# A Network Description:
#
#   load(".../domains/communication/network.star", "bus", "frame", "network", "signal")
#   BODY = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
#       frame(name = "DoorStatus", bus = "Body", id = 0x120, sender = "Door", period_ms = 100, signals = [
#           signal(name = "DoorOpen", start_bit = 0, bits = 1, receivers = ["Bcm"]),
#       ]),
#   ])
#
# A Network Extension, by the Contributor that builds the Door ECU:
#
#   load(".../oem/body.star", "BODY")
#   DOOR = extend(BODY, contributor = "door-supplier", ecus = ["Door"],
#       receivers = {"LockRequest": {"Door": receiver(timeout_ms = 200)}},
#   )
#
# Language 1: classic CAN (11-bit ids, up to 8 bytes); a Frame carries one PDU,
# which spans the Frame (frame(signals = ...) is the shortcut for a PDU named
# like its Frame). The value, every object complete (a field left unset holds its
# default):
#   {"language", "contributors": [name],
#    "buses":  [{"name", "bitrate"}],
#    "ecus":   [{"name", "claimed_by"}],
#    "frames": [{"name", "bus", "id", "sender", "length",
#                "pdu": {"name", "send", "period_ms",
#                        "signals": [{"name", "start_bit", "bits", "byte_order", "signed", "init",
#                                     "conversion", "receivers": {ecu: {"timeout_ms"}}}]}}]}
# plus, in every object (receivers included):
#   "origin"  the Contributor that created it
#   "unset"   the optional fields not set yet (at their default): a later
#             Contributor may set each once
#   "filled"  field -> the Contributor that set it after the object was created

LANGUAGES = [1]
SEND = ["periodic", "on_change", "mixed"]
BYTE_ORDERS = ["little", "big"]

# Optional fields of each kind of object, and their default.
DEFAULTS = {
    "bus": {"bitrate": 500000},
    "frame": {"length": 8},
    "pdu": {"send": "periodic", "period_ms": None},
    "signal": {"byte_order": "little", "signed": False, "init": 0, "conversion": None},
    "receiver": {"timeout_ms": None},
}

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

def _number(what, value):
    if type(value) != "int" and type(value) != "float":
        fail("%s must be a number, got %r" % (what, value))

def _object(kind, given):
    """An object of kind: the given fields, the optional ones not given at their
    default and listed as unset."""
    obj = dict(given)
    unset = []
    for field, default in DEFAULTS[kind].items():
        if obj.get(field) == None:
            obj[field] = default
            unset.append(field)
    obj["origin"] = None
    obj["unset"] = unset
    obj["filled"] = {}
    return obj

# ---- objects --------------------------------------------------------------------

def bus(*, name, bitrate = None):
    """A CAN bus of the network. bitrate in bit/s (default 500000)."""
    _name("bus", name)
    b = _object("bus", {"name": name, "bitrate": bitrate})
    _check_bus(b)
    return b

def _check_bus(b):
    _int("bus `%s`: bitrate" % b["name"], b["bitrate"])
    if b["bitrate"] <= 0:
        fail("bus `%s`: bitrate must be positive" % b["name"])

def linear(*, factor = 1, offset = 0, unit = ""):
    """A Signal's physical value: raw * factor + offset, in unit."""
    _number("linear: factor", factor)
    _number("linear: offset", offset)
    if factor == 0:
        fail("linear: factor must not be 0")
    if type(unit) != "string":
        fail("linear: unit must be a string")
    return {"kind": "linear", "factor": factor, "offset": offset, "unit": unit}

def values(table):
    """A Signal's raw values with a name each: {0: "closed", 1: "open"}."""
    if type(table) != "dict" or not table:
        fail("values: give a dict of raw value -> name")
    for raw, name in table.items():
        _int("values: raw value", raw)
        if type(name) != "string" or name == "":
            fail("values: the name of %d must be a non-empty string" % raw)
    return {"kind": "values", "values": dict(table)}

def receiver(**fields):
    """What one receiving ECU knows of a Signal: timeout_ms, the Signal is timed
    out when it has not been received for that long. For signal(receivers = {ecu:
    receiver(...)}) and extend(receivers = ...)."""
    return {"refine": "receiver", "fields": _fields("receiver", fields)}

def refine(**fields):
    """Fields to set on an object of the base network, for extend(): each must
    still be unset there."""
    return {"refine": "any", "fields": fields}

def _fields(kind, fields):
    for f in fields:
        if f not in DEFAULTS[kind]:
            fail("%s: unknown field `%s` (the optional fields of a %s are %s)" % (kind, f, kind, ", ".join(DEFAULTS[kind])))
    return fields

def _receiver(ecu, fields, origin):
    r = _object("receiver", fields)
    r["origin"] = origin
    _check_receiver(r, ecu)
    return r

def _check_receiver(r, ecu):
    if r["timeout_ms"] != None:
        _int("receiver `%s`: timeout_ms" % ecu, r["timeout_ms"])
        if r["timeout_ms"] <= 0:
            fail("receiver `%s`: timeout_ms must be positive, got %d" % (ecu, r["timeout_ms"]))

def _receivers(what, receivers):
    """A list of ECU names, or a dict ECU -> receiver(...), as {ecu: receiver}."""
    out = {}
    if type(receivers) == "list":
        for e in receivers:
            out[e] = _receiver(e, {}, None)
    elif type(receivers) == "dict":
        for e, r in receivers.items():
            if type(r) != "dict" or r.get("refine") != "receiver":
                fail("%s: receivers must map each ECU to receiver(...)" % what)
            out[e] = _receiver(e, r["fields"], None)
    else:
        fail("%s: receivers must be a list of ECU names or a dict ECU -> receiver(...)" % what)
    return out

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

def signal(*, name, start_bit, bits, receivers = [], byte_order = None, signed = None, init = None, conversion = None):
    """A value packed in a PDU. start_bit: position of its least significant bit
    (bit b of byte n is n * 8 + b), for both byte orders, as AUTOSAR numbers it.
    bits: 1 to 64. byte_order: "little" (Intel, default) or "big" (Motorola).
    receivers: the ECUs that read it, as a list or as {ecu: receiver(...)}.
    init: the raw value before anything is written or received (default 0).
    conversion: linear(...) or values(...), the physical value of a raw value."""
    _name("signal", name)
    _int("signal `%s`: start_bit" % name, start_bit)
    _int("signal `%s`: bits" % name, bits)
    s = _object("signal", {
        "name": name,
        "start_bit": start_bit,
        "bits": bits,
        "byte_order": byte_order,
        "signed": signed,
        "init": init,
        "conversion": conversion,
    })
    s["receivers"] = _receivers("signal `%s`" % name, receivers)
    _check_signal(s)
    return s

def _check_signal(s):
    name = s["name"]
    bits = s["bits"]
    if bits < 1 or bits > 64:
        fail("signal `%s`: bits must be 1 to 64, got %d" % (name, bits))
    if s["start_bit"] < 0:
        fail("signal `%s`: start_bit must not be negative" % name)
    if s["byte_order"] not in BYTE_ORDERS:
        fail("signal `%s`: unknown byte_order `%s` (use %s)" % (name, s["byte_order"], ", ".join(BYTE_ORDERS)))
    if type(s["signed"]) != "bool":
        fail("signal `%s`: signed must be True or False" % name)
    if s["signed"] and bits == 1:
        fail("signal `%s`: a 1-bit signal cannot be signed" % name)
    _int("signal `%s`: init" % name, s["init"])
    low = -_pow2(bits - 1) if s["signed"] else 0
    high = _pow2(bits - 1) - 1 if s["signed"] else _pow2(bits) - 1
    if s["init"] < low or s["init"] > high:
        fail("signal `%s`: init %d does not fit in %d %s bits" % (name, s["init"], bits, "signed" if s["signed"] else "unsigned"))
    c = s["conversion"]
    if c != None and (type(c) != "dict" or c.get("kind") not in ["linear", "values"]):
        fail("signal `%s`: conversion must be linear(...) or values(...)" % name)
    for e, r in s["receivers"].items():
        _check_receiver(r, e)

def pdu(*, name, signals = [], send = None, period_ms = None):
    """What the communication stack sends in a Frame: its Signals and its
    transmission mode. send: "periodic" (every period_ms, default), "on_change"
    (when a Signal written by the sender changes value) or "mixed" (both)."""
    _name("pdu", name)
    if type(signals) != "list":
        fail("pdu `%s`: signals must be a list of signal(...) values" % name)
    for s in signals:
        if type(s) != "dict" or "start_bit" not in s:
            fail("pdu `%s`: signals must be signal(...) values" % name)
    p = _object("pdu", {"name": name, "send": send, "period_ms": period_ms})
    p["signals"] = [_copy_signal(s) for s in signals]
    _check_pdu(p)
    return p

def _check_pdu(p):
    name = p["name"]
    if p["send"] not in SEND:
        fail("pdu `%s`: unknown send `%s` (use %s)" % (name, p["send"], ", ".join(SEND)))
    if p["send"] == "on_change":
        if p["period_ms"] != None:
            fail("pdu `%s`: period_ms is only for periodic and mixed PDUs" % name)
    elif p["period_ms"] == None:
        fail("pdu `%s`: a %s PDU needs period_ms" % (name, p["send"]))
    else:
        _int("pdu `%s`: period_ms" % name, p["period_ms"])
        if p["period_ms"] <= 0:
            fail("pdu `%s`: period_ms must be positive, got %d" % (name, p["period_ms"]))
    for s in p["signals"]:
        _check_signal(s)

_make_pdu = pdu

def frame(*, name, bus, id, sender, length = None, pdu = None, signals = None, send = None, period_ms = None):
    """A frame on a bus, sent by one ECU. id: 11-bit CAN id. length: bytes (1 to 8,
    default 8). It carries pdu (a pdu(...) value) or, as a shortcut, a PDU named
    like the Frame made of signals, send and period_ms (see pdu())."""
    _name("frame", name)
    _int("frame `%s`: id" % name, id)
    if pdu == None:
        pdu = _make_pdu(name = name, signals = signals or [], send = send, period_ms = period_ms)
    elif signals != None or send != None or period_ms != None:
        fail("frame `%s`: give either pdu or signals, send and period_ms" % name)
    elif type(pdu) != "dict" or "signals" not in pdu:
        fail("frame `%s`: pdu must be a pdu(...) value" % name)
    f = _object("frame", {"name": name, "bus": bus, "id": id, "sender": sender, "length": length})
    f["pdu"] = _copy_pdu(pdu)
    _check_frame(f)
    return f

def _check_frame(f):
    name = f["name"]
    _int("frame `%s`: length" % name, f["length"])
    if f["id"] < 0 or f["id"] > 0x7FF:
        fail("frame `%s`: id 0x%x is not an 11-bit CAN id (extended ids are not supported yet)" % (name, f["id"]))
    if f["length"] < 1 or f["length"] > 8:
        fail("frame `%s`: length must be 1 to 8 bytes, got %d" % (name, f["length"]))
    _check_pdu(f["pdu"])
    used = {}
    for s in f["pdu"]["signals"]:
        for b in signal_bits(s):
            if b < 0 or b >= f["length"] * 8:
                fail("signal `%s`: does not fit in the %d bytes of frame `%s`" % (s["name"], f["length"], name))
            if b in used:
                fail("signal `%s`: overlaps signal `%s` in frame `%s`" % (s["name"], used[b], name))
            used[b] = s["name"]

# ---- copies (Starlark has no recursion, and loaded values are frozen) ------------

def _copy_object(o):
    c = dict(o)
    c["unset"] = list(o["unset"])
    c["filled"] = dict(o["filled"])
    return c

def _copy_signal(s):
    c = _copy_object(s)
    c["receivers"] = {e: _copy_object(r) for e, r in s["receivers"].items()}
    return c

def _copy_pdu(p):
    c = _copy_object(p)
    c["signals"] = [_copy_signal(s) for s in p["signals"]]
    return c

def _copy_frame(f):
    c = _copy_object(f)
    c["pdu"] = _copy_pdu(f["pdu"])
    return c

def _copy_network(net):
    return {
        "language": net["language"],
        "contributors": list(net["contributors"]),
        "buses": [_copy_object(b) for b in net["buses"]],
        "ecus": [dict(e) for e in net["ecus"]],
        "frames": [_copy_frame(f) for f in net["frames"]],
    }

def _stamp(f, contributor):
    """Sets the origin of f, its PDU, its Signals and their receivers, where unset."""
    for o in [f, f["pdu"]] + f["pdu"]["signals"]:
        if o["origin"] == None:
            o["origin"] = contributor
    for s in f["pdu"]["signals"]:
        for r in s["receivers"].values():
            if r["origin"] == None:
                r["origin"] = contributor

# ---- the network ------------------------------------------------------------------

def _contributor(name):
    if type(name) != "string" or name == "":
        fail("contributor must be a non-empty name, got %r" % (name,))

def network(*, language, contributor, buses, ecus, frames):
    """A Network Description: its buses, the names of its ECUs and its frames, by
    contributor (the vehicle maker), in language (a version this file knows)."""
    if language not in LANGUAGES:
        fail("network: unknown language %r (this network.star knows %s)" % (language, ", ".join([str(v) for v in LANGUAGES])))
    _contributor(contributor)
    for b in buses:
        if type(b) != "dict" or "bitrate" not in b:
            fail("network: buses must be bus(...) values")
    for f in frames:
        if type(f) != "dict" or "pdu" not in f:
            fail("network: frames must be frame(...) values")
    for e in ecus:
        _name("ecu", e)
    net = {
        "language": language,
        "contributors": [contributor],
        "buses": [_copy_object(b) for b in buses],
        "ecus": [{"name": e, "origin": contributor, "claimed_by": None} for e in ecus],
        "frames": [_copy_frame(f) for f in frames],
    }
    for b in net["buses"]:
        b["origin"] = contributor
    for f in net["frames"]:
        _stamp(f, contributor)
    _check_network(net)
    return net

def _check_network(net):
    """The rules between objects, and each object's own (fields set by extend())."""
    known_buses = {}
    for b in net["buses"]:
        if b["name"] in known_buses:
            fail("bus `%s` already declared" % b["name"])
        known_buses[b["name"]] = True
        _check_bus(b)
    known_ecus = {}
    for e in net["ecus"]:
        if e["name"] in known_ecus:
            fail("ecu `%s` already declared" % e["name"])
        known_ecus[e["name"]] = True
    frame_names = {}
    pdu_names = {}
    signal_names = {}
    ids = {}
    for f in net["frames"]:
        if f["name"] in frame_names:
            fail("frame `%s` already declared" % f["name"])
        frame_names[f["name"]] = True
        p = f["pdu"]
        if p["name"] in pdu_names:
            fail("pdu `%s` already declared (in frame `%s`)" % (p["name"], pdu_names[p["name"]]))
        pdu_names[p["name"]] = f["name"]
        if f["bus"] not in known_buses:
            fail("frame `%s`: unknown bus `%s`" % (f["name"], f["bus"]))
        if f["sender"] not in known_ecus:
            fail("frame `%s`: unknown sender `%s`" % (f["name"], f["sender"]))
        key = (f["bus"], f["id"])
        if key in ids:
            fail("frame `%s`: id 0x%x already used on bus `%s` by `%s`" % (f["name"], f["id"], f["bus"], ids[key]))
        ids[key] = f["name"]
        _check_frame(f)
        for s in p["signals"]:
            if s["name"] in signal_names:
                fail("signal `%s` already declared (in frame `%s`)" % (s["name"], signal_names[s["name"]]))
            signal_names[s["name"]] = f["name"]
            for r in s["receivers"]:
                if r not in known_ecus:
                    fail("signal `%s`: unknown receiver `%s`" % (s["name"], r))
                if r == f["sender"]:
                    fail("signal `%s`: `%s` sends frame `%s`, it cannot also receive it" % (s["name"], r, f["name"]))

# ---- Network Extensions -------------------------------------------------------------

def _fill(kind, what, obj, fields, contributor):
    """Sets fields on obj (a kind object of the base, named what in errors): each
    must be unset."""
    for field, value in fields.items():
        if field not in DEFAULTS[kind]:
            fail("%s: unknown field `%s` (the optional fields of a %s are %s)" % (what, field, kind, ", ".join(DEFAULTS[kind])))
        if field not in obj["unset"]:
            fail("%s: %s is already set (by `%s`), a Network Extension cannot change it" % (what, field, obj["filled"].get(field, obj["origin"])))
        obj["unset"].remove(field)
        obj[field] = value
        obj["filled"][field] = contributor

def _refinement(what, r):
    if type(r) != "dict" or r.get("refine") not in ["any", "receiver"]:
        fail("%s: give refine(...) (or receiver(...) for a receiver)" % what)
    return r["fields"]

def extend(
        base,
        *,
        contributor,
        ecus = [],
        new_ecus = [],
        new_buses = [],
        new_frames = [],
        buses = {},
        frames = {},
        pdus = {},
        signals = {},
        receivers = {}):
    """A Network Extension: base (a network(...) or extend(...) value) with the
    additions of contributor, as a new value; base is left as it is. A
    Contributor never changes a fact already set.

    ecus:        ECUs of base the contributor is responsible for; each can be
                 claimed once. The contributor acts only for these ECUs and for
                 the ones it adds.
    new_ecus:    names of ECUs it adds.
    new_buses:   bus(...) values it adds.
    new_frames:  frame(...) values it adds, sent by its ECUs, received only by its
                 ECUs.
    buses, frames, pdus, signals: name -> refine(field = value, ...), fields left
                 unset in base; frames, PDUs and Signals sent by its ECUs only.
    receivers:   Signal name -> {ECU: receiver(...)}, for its ECUs: sets unset
                 fields of a receiver, or adds the ECU as a receiver."""
    if type(base) != "dict" or "contributors" not in base:
        fail("extend: base must be a network(...) or extend(...) value")
    if base["language"] not in LANGUAGES:
        fail("extend: unknown language %r (this network.star knows %s)" % (base["language"], ", ".join([str(v) for v in LANGUAGES])))
    _contributor(contributor)
    if contributor in base["contributors"]:
        fail("extend: `%s` already contributed to this network" % contributor)
    net = _copy_network(base)
    net["contributors"].append(contributor)
    first = net["contributors"][0]
    ecu_by_name = {e["name"]: e for e in net["ecus"]}

    mine = {}
    for name in ecus:
        e = ecu_by_name.get(name)
        if e == None:
            fail("extend: unknown ecu `%s`" % name)
        if e["origin"] != first:
            fail("extend: ecu `%s` belongs to `%s`, which added it" % (name, e["origin"]))
        if e["claimed_by"] != None:
            fail("extend: ecu `%s` is already claimed by `%s`" % (name, e["claimed_by"]))
        e["claimed_by"] = contributor
        mine[name] = True
    for name in new_ecus:
        _name("ecu", name)
        if name in ecu_by_name:
            fail("ecu `%s` already declared" % name)
        e = {"name": name, "origin": contributor, "claimed_by": None}
        net["ecus"].append(e)
        ecu_by_name[name] = e
        mine[name] = True

    def own(what, ecu):
        if ecu not in mine:
            fail("%s: `%s` is not an ECU of `%s` (claim it in ecus, or add it in new_ecus)" % (what, ecu, contributor))

    for b in new_buses:
        if type(b) != "dict" or "bitrate" not in b:
            fail("extend: new_buses must be bus(...) values")
        b = _copy_object(b)
        b["origin"] = contributor
        net["buses"].append(b)
    for f in new_frames:
        if type(f) != "dict" or "pdu" not in f:
            fail("extend: new_frames must be frame(...) values")
        own("frame `%s`" % f["name"], f["sender"])
        for s in f["pdu"]["signals"]:
            for r in s["receivers"]:
                own("signal `%s`: receiver" % s["name"], r)
        f = _copy_frame(f)
        _stamp(f, contributor)
        net["frames"].append(f)

    bus_by_name = {b["name"]: b for b in net["buses"]}
    frame_by_name = {}
    pdu_by_name = {}
    signal_by_name = {}
    for f in net["frames"]:
        frame_by_name[f["name"]] = f
        pdu_by_name[f["pdu"]["name"]] = f
        for s in f["pdu"]["signals"]:
            signal_by_name[s["name"]] = (s, f)

    for name, r in buses.items():
        if name not in bus_by_name:
            fail("extend: unknown bus `%s`" % name)
        _fill("bus", "bus `%s`" % name, bus_by_name[name], _refinement("bus `%s`" % name, r), contributor)
    for name, r in frames.items():
        f = frame_by_name.get(name)
        if f == None:
            fail("extend: unknown frame `%s`" % name)
        own("frame `%s`" % name, f["sender"])
        _fill("frame", "frame `%s`" % name, f, _refinement("frame `%s`" % name, r), contributor)
    for name, r in pdus.items():
        f = pdu_by_name.get(name)
        if f == None:
            fail("extend: unknown pdu `%s`" % name)
        own("pdu `%s`" % name, f["sender"])
        _fill("pdu", "pdu `%s`" % name, f["pdu"], _refinement("pdu `%s`" % name, r), contributor)
    for name, r in signals.items():
        if name not in signal_by_name:
            fail("extend: unknown signal `%s`" % name)
        s, f = signal_by_name[name]
        own("signal `%s`" % name, f["sender"])
        _fill("signal", "signal `%s`" % name, s, _refinement("signal `%s`" % name, r), contributor)
    for name, by_ecu in receivers.items():
        if name not in signal_by_name:
            fail("extend: unknown signal `%s`" % name)
        if type(by_ecu) != "dict":
            fail("extend: receivers of `%s` must map each ECU to receiver(...)" % name)
        s, f = signal_by_name[name]
        for ecu, r in by_ecu.items():
            if ecu not in ecu_by_name:
                fail("signal `%s`: unknown receiver `%s`" % (name, ecu))
            own("signal `%s`: receiver" % name, ecu)
            what = "signal `%s`: receiver `%s`" % (name, ecu)
            fields = _refinement(what, r)
            if ecu in s["receivers"]:
                _fill("receiver", what, s["receivers"][ecu], fields, contributor)
            else:
                s["receivers"][ecu] = _receiver(ecu, _fields("receiver", fields), contributor)
    _check_network(net)
    return net
