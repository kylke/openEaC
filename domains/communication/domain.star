# SPDX-License-Identifier: Apache-2.0
# Communication Domain (adr/0005, adr/0008): which ECU of a Network Description an
# Application implements, and how it uses the Signals it receives. Read by the Com,
# PduR and CanIf Module Generators.
#
# The Network Description itself is a plain Starlark value built with network.star
# (next to this file), which any Starlark engine can read. implements() declares its
# buses, ECUs, Frames and Signals as objects ("bus", "ecu", "frame", "signal"), so
# Module Generators read them like any other declaration.

ON_TIMEOUT = ["keep", "init"]

def implements(*, network: dict, ecu: str, buses: dict[str, str]):
    """The Application is this ECU of network (a network(...) value of a Network
    Description). buses: each bus the ECU is on -> the Target's CAN controller
    connected to it."""
    if type(network) != "dict" or "frames" not in network:
        error(None, "implements: network must be a network(...) value of a Network Description")
    for b in network["buses"]:
        declare("bus", name = b["name"], bitrate = b["bitrate"])
    for e in network["ecus"]:
        declare("ecu", name = e)
    for f in network["frames"]:
        declare(
            "frame",
            name = f["name"],
            bus = f["bus"],
            id = f["id"],
            sender = f["sender"],
            length = f["length"],
            send = f["send"],
            period_ms = f["period_ms"],
        )
        for sig in f["signals"]:
            declare(
                "signal",
                name = sig["name"],
                frame = f["name"],
                start_bit = sig["start_bit"],
                bits = sig["bits"],
                receivers = sig["receivers"],
                byte_order = sig["byte_order"],
                signed = sig["signed"],
                init = sig["init"],
            )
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

_FIRST = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"
_REST = _FIRST + "0123456789"

def _is_c_identifier(name):
    if name == "" or name[0] not in _FIRST:
        return False
    for c in name.elems():
        if c not in _REST:
            return False
    return True

def _check_function(obj, what, name):
    if name != None and not _is_c_identifier(name):
        error(obj, "%s `%s` is not a C function name" % (what, name))

def _check(objects):
    roles = objects.get("implements", [])
    if len(roles) > 1:
        error(roles[1], "implements() called more than once: an Application implements one ECU")
    buses = {b.name: b for b in objects.get("bus", [])}
    ecus = {e.name: e for e in objects.get("ecu", [])}
    frames = {f.name: f for f in objects.get("frame", [])}
    signals = {s.name: s for s in objects.get("signal", [])}
    settings = objects.get("communication", [])
    controllers = {c.name: c for c in objects.get("can_controller", [])}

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

    for f in frames.values():
        if f.period_ms != None:
            multiple_of_main(f, "frame `%s`: period_ms" % f.name, f.period_ms)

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
