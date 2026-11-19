# SPDX-License-Identifier: Apache-2.0
# Communication Domain (adr/0005): the Network Description (buses, ECUs, Frames,
# Signals), which ECU an Application implements, and how it uses the Signals it
# receives. Read by the Com, PduR and CanIf Module Generators.
#
# A Network Description is a Config Source file of bus/ecu/frame/signal calls,
# shared by every Application on the network: an Application load()s it, then
# calls implements(). Frames are classic CAN frames (11-bit ids, up to 8 bytes).

SEND = ["periodic", "on_change", "mixed"]
BYTE_ORDERS = ["little", "big"]
ON_TIMEOUT = ["keep", "init"]

def bus(*, name: str, bitrate: int = 500000):
    """A CAN bus of the network. bitrate in bit/s."""
    declare("bus", name = name, bitrate = bitrate)

def ecu(*, name: str):
    """A node of the network."""
    declare("ecu", name = name)

def frame(
        *,
        name: str,
        bus: str,
        id: int,
        sender: str,
        length: int = 8,
        send: str = "periodic",
        period_ms: int | None = None):
    """A frame on a bus, sent by one ECU. id: 11-bit CAN id. length: bytes (1 to 8).
    send: "periodic" (every period_ms), "on_change" (when a Signal written by the
    sender changes value), or "mixed" (both)."""
    declare(
        "frame",
        name = name,
        bus = bus,
        id = id,
        sender = sender,
        length = length,
        send = send,
        period_ms = period_ms,
    )

def signal(
        *,
        name: str,
        frame: str,
        start_bit: int,
        bits: int,
        receivers: list[str] = [],
        byte_order: str = "little",
        signed: bool = False,
        init: int = 0):
    """A value packed in a frame. start_bit: position of its least significant bit
    (bit b of byte n is n * 8 + b), for both byte orders, as AUTOSAR numbers it.
    bits: 1 to 64. byte_order: "little" (Intel) or "big" (Motorola). init: the
    value before anything is written or received."""
    declare(
        "signal",
        name = name,
        frame = frame,
        start_bit = start_bit,
        bits = bits,
        receivers = receivers,
        byte_order = byte_order,
        signed = signed,
        init = init,
    )

def implements(*, ecu: str, buses: dict[str, str]):
    """The Application is this ECU. buses: each bus the ECU is on -> the Target's
    CAN controller connected to it."""
    declare("implements", ecu = ecu, buses = buses)

def receive(
        *,
        signal: str,
        notify: str | None = None,
        timeout_ms: int | None = None,
        timeout_notify: str | None = None,
        on_timeout: str = "keep"):
    """How the Application uses a Signal it receives. notify: void f(void) called
    when the Signal is received. timeout_ms: the Signal is timed out when its frame
    has not been received for that long (after start and after each reception).
    timeout_notify: void f(void) called then. on_timeout: "keep" the last value,
    or go back to "init"."""
    declare(
        "receive",
        signal = signal,
        notify = notify,
        timeout_ms = timeout_ms,
        timeout_notify = timeout_notify,
        on_timeout = on_timeout,
    )

def communication(*, main_period_ms: int = 10):
    """How often the Application runs the communication main functions; every
    period and timeout must be a multiple of it."""
    declare("communication", main_period_ms = main_period_ms)

def _signal_bits(s):
    """The bits of Signal s as frame bit numbers (byte * 8 + bit), least
    significant first; a negative number when s goes before the first byte."""
    if s.byte_order == "little":
        return list(range(s.start_bit, s.start_bit + s.bits))
    out = []
    p = s.start_bit
    for _ in range(s.bits):
        out.append(p)
        p = p + 1 if p % 8 != 7 else (p // 8 - 1) * 8
    return out

_FIRST = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"
_REST = _FIRST + "0123456789"

def _is_c_identifier(name):
    if name == "" or name[0] not in _FIRST:
        return False
    for c in name.elems():
        if c not in _REST:
            return False
    return True

def _unique(kind, objs):
    seen = {}
    for o in objs:
        if not _is_c_identifier(o.name):
            error(o, "%s `%s`: the name must be a C identifier" % (kind, o.name))
        if o.name in seen:
            error(o, "%s `%s` already declared (at %s)" % (kind, o.name, seen[o.name]))
        seen[o.name] = o.location
    return {o.name: o for o in objs}

def _check_function(obj, what, name):
    if name != None and not _is_c_identifier(name):
        error(obj, "%s `%s` is not a C function name" % (what, name))

def _check(objects):
    buses = _unique("bus", objects.get("bus", []))
    ecus = _unique("ecu", objects.get("ecu", []))
    frames = _unique("frame", objects.get("frame", []))
    signals = _unique("signal", objects.get("signal", []))
    settings = objects.get("communication", [])
    roles = objects.get("implements", [])
    controllers = {c.name: c for c in objects.get("can_controller", [])}

    for b in buses.values():
        if b.bitrate <= 0:
            error(b, "bus `%s`: bitrate must be positive" % b.name)

    if len(settings) > 1:
        error(settings[1], "communication() called more than once")
    main_period = settings[0].main_period_ms if settings else 10
    for s in settings:
        if s.main_period_ms <= 0:
            error(s, "main_period_ms must be positive, got %d" % s.main_period_ms)

    def multiple_of_main(obj, what, ms):
        if ms <= 0:
            error(obj, "%s must be positive, got %d" % (what, ms))
        if ms % main_period != 0:
            error(obj, "%s (%d ms) is not a multiple of the main function period (%d ms, communication())" % (what, ms, main_period))

    ids = {}
    for f in frames.values():
        if f.bus not in buses:
            error(f, "frame `%s`: unknown bus `%s`" % (f.name, f.bus))
        if f.sender not in ecus:
            error(f, "frame `%s`: unknown sender `%s`" % (f.name, f.sender))
        if f.id < 0 or f.id > 0x7FF:
            error(f, "frame `%s`: id %s is not an 11-bit CAN id (extended ids are not supported yet)" % (f.name, hex(f.id)))
        key = (f.bus, f.id)
        if key in ids:
            error(f, "frame `%s`: id %s already used on bus `%s` by `%s`" % (f.name, hex(f.id), f.bus, ids[key]))
        ids[key] = f.name
        if f.length < 1 or f.length > 8:
            error(f, "frame `%s`: length must be 1 to 8 bytes, got %d" % (f.name, f.length))
        if f.send not in SEND:
            error(f, "frame `%s`: unknown send `%s` (use %s)" % (f.name, f.send, ", ".join(SEND)))
        if f.send == "on_change":
            if f.period_ms != None:
                error(f, "frame `%s`: period_ms is only for periodic and mixed frames" % f.name)
        elif f.period_ms == None:
            error(f, "frame `%s`: a %s frame needs period_ms" % (f.name, f.send))
        else:
            multiple_of_main(f, "frame `%s`: period_ms" % f.name, f.period_ms)

    used_bits = {}
    for s in signals.values():
        if s.frame not in frames:
            error(s, "signal `%s`: unknown frame `%s`" % (s.name, s.frame))
        f = frames[s.frame]
        if s.bits < 1 or s.bits > 64:
            error(s, "signal `%s`: bits must be 1 to 64, got %d" % (s.name, s.bits))
        if s.byte_order not in BYTE_ORDERS:
            error(s, "signal `%s`: unknown byte_order `%s` (use %s)" % (s.name, s.byte_order, ", ".join(BYTE_ORDERS)))
        if s.signed and s.bits == 1:
            error(s, "signal `%s`: a 1-bit signal cannot be signed" % s.name)
        if s.start_bit < 0:
            error(s, "signal `%s`: start_bit must not be negative" % s.name)
        for b in _signal_bits(s):
            if b < 0 or b >= f.length * 8:
                error(s, "signal `%s`: does not fit in the %d bytes of frame `%s`" % (s.name, f.length, f.name))
            key = (f.name, b)
            if key in used_bits:
                error(s, "signal `%s`: overlaps signal `%s` in frame `%s`" % (s.name, used_bits[key], f.name))
            used_bits[key] = s.name
        low = -(1 << (s.bits - 1)) if s.signed else 0
        high = (1 << (s.bits - 1)) - 1 if s.signed else (1 << s.bits) - 1
        if s.init < low or s.init > high:
            error(s, "signal `%s`: init %d does not fit in %d %s bits" % (s.name, s.init, s.bits, "signed" if s.signed else "unsigned"))
        for r in s.receivers:
            if r not in ecus:
                error(s, "signal `%s`: unknown receiver `%s`" % (s.name, r))
            if r == f.sender:
                error(s, "signal `%s`: `%s` sends frame `%s`, it cannot also receive it" % (s.name, r, f.name))

    if len(roles) > 1:
        error(roles[1], "implements() called more than once: an Application implements one ECU")
    role = roles[0] if roles else None
    if role != None:
        if role.ecu not in ecus:
            error(role, "implements: unknown ECU `%s`" % role.ecu)
        for b, c in role.buses.items():
            if b not in buses:
                error(role, "implements: unknown bus `%s`" % b)
            if c not in controllers:
                error(role, "implements: bus `%s`: `%s` is not a CAN controller of the Target (%s)" % (b, c, ", ".join(sorted(controllers)) or "it has none"))
        seen = {}
        for b, c in role.buses.items():
            if c in seen:
                error(role, "implements: buses `%s` and `%s` are both on CAN controller `%s`" % (seen[c], b, c))
            seen[c] = b
        for f in frames.values():
            sends = f.sender == role.ecu
            receives = [s for s in signals.values() if s.frame == f.name and role.ecu in s.receivers]
            if (sends or receives) and f.bus not in role.buses:
                error(role, "implements: `%s` %s frame `%s` on bus `%s`, which is not in buses" % (role.ecu, "sends" if sends else "receives", f.name, f.bus))

    received = {}
    for r in objects.get("receive", []):
        if r.signal not in signals:
            error(r, "receive: unknown signal `%s`" % r.signal)
        if r.signal in received:
            error(r, "receive: signal `%s` already described (at %s)" % (r.signal, received[r.signal]))
        received[r.signal] = r.location
        if role == None:
            error(r, "receive: the Application implements no ECU (implements())")
        if role.ecu not in signals[r.signal].receivers:
            error(r, "receive: `%s` is not a receiver of signal `%s`" % (role.ecu, r.signal))
        _check_function(r, "receive: notify", r.notify)
        _check_function(r, "receive: timeout_notify", r.timeout_notify)
        if r.timeout_ms != None:
            multiple_of_main(r, "receive `%s`: timeout_ms" % r.signal, r.timeout_ms)
        elif r.timeout_notify != None or r.on_timeout != "keep":
            error(r, "receive `%s`: timeout_notify and on_timeout need timeout_ms" % r.signal)
        if r.on_timeout not in ON_TIMEOUT:
            error(r, "receive `%s`: unknown on_timeout `%s` (use %s)" % (r.signal, r.on_timeout, ", ".join(ON_TIMEOUT)))
