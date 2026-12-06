# SPDX-License-Identifier: Apache-2.0
# Communication Domain: Rules on how the Application uses its network (adr/0012).
# Whether a network itself is well formed is network.star's to say, when the
# Network Description is evaluated: every tool reading it needs that.

load(":domain.star", "ON_TIMEOUT")
load(":settings.star", "communication_settings")

def _implements_once(objects):
    if len(objects.implements) > 1:
        error(objects.implements[1], "implements() called more than once: an Application implements one ECU")

rule(name = "implements-once", reads = ["implements"], check = _implements_once)

def _communication_once(objects):
    if len(objects.communication) > 1:
        error(objects.communication[1], "communication() called more than once")

rule(name = "communication-once", reads = ["communication"], check = _communication_once)

def _main_period_positive(objects):
    for s in objects.communication:
        if s.main_period_ms <= 0:
            error(s, "main_period_ms must be positive, got %d" % s.main_period_ms)

rule(name = "main-period-positive", reads = ["communication"], check = _main_period_positive)

def _multiple_of_main(objects, obj, what, ms):
    main_period = communication_settings(objects).main_period_ms
    if ms <= 0:
        error(obj, "%s must be positive, got %d" % (what, ms))
    elif main_period > 0 and ms % main_period != 0:
        error(obj, "%s (%d ms) is not a multiple of the main function period (%d ms, communication())" % (what, ms, main_period))

def _periods_multiple_of_main(objects):
    for p in objects.pdu:
        if p.period_ms != None:
            _multiple_of_main(objects, p, "pdu `%s`: period_ms" % p.name, p.period_ms)

rule(name = "periods-multiple-of-main", reads = ["pdu", "communication"], check = _periods_multiple_of_main)

def _timeouts_multiple_of_main(objects):
    for role in objects.implements[:1]:
        for s in objects.signal:
            if role.ecu in s.timeout_ms:
                _multiple_of_main(objects, s, "signal `%s`: timeout_ms of receiver `%s`" % (s.name, role.ecu), s.timeout_ms[role.ecu])

rule(name = "timeouts-multiple-of-main", reads = ["implements", "signal", "communication"], check = _timeouts_multiple_of_main)

def _ecu_known(objects):
    ecus = [e.name for e in objects.ecu]
    for role in objects.implements[:1]:
        if role.ecu not in ecus:
            error(role, "implements: unknown ECU `%s`" % role.ecu)

rule(name = "ecu-known", reads = ["implements", "ecu"], check = _ecu_known)

def _buses_known(objects):
    buses = [b.name for b in objects.bus]
    for role in objects.implements[:1]:
        for b in role.buses:
            if b not in buses:
                error(role, "implements: unknown bus `%s`" % b)

rule(name = "buses-known", reads = ["implements", "bus"], check = _buses_known)

def _buses_on_controllers(objects):
    controllers = sorted([c.name for c in objects.can_controller])
    for role in objects.implements[:1]:
        seen = {}
        for b, c in role.buses.items():
            if c not in controllers:
                error(role, "implements: bus `%s`: `%s` is not a CAN controller of the Target (%s)" % (b, c, ", ".join(controllers) or "it has none"))
            if c in seen:
                error(role, "implements: buses `%s` and `%s` are both on CAN controller `%s`" % (seen[c], b, c))
            seen[c] = b

rule(name = "buses-on-controllers", reads = ["implements", "can_controller"], check = _buses_on_controllers)

def _frames_on_buses(objects):
    for role in objects.implements[:1]:
        for f in objects.frame:
            sends = f.sender == role.ecu
            receives = [s for s in objects.signal if s.pdu == f.pdu and role.ecu in s.receivers]
            if (sends or receives) and f.bus not in role.buses:
                error(role, "implements: `%s` %s frame `%s` on bus `%s`, which is not in buses" % (role.ecu, "sends" if sends else "receives", f.name, f.bus))

rule(name = "frames-on-buses", reads = ["implements", "frame", "signal"], check = _frames_on_buses)

def _receive_once(objects):
    received = {}
    for r in objects.receive:
        if r.signal in received:
            error(r, "receive: signal `%s` already described (at %s)" % (r.signal, received[r.signal]))
        else:
            received[r.signal] = r.location

rule(name = "receive-once", reads = ["receive"], check = _receive_once)

def _received_signal(objects):
    signals = {s.name: s for s in objects.signal}
    role = objects.implements[0] if objects.implements else None
    for r in objects.receive:
        if r.signal not in signals:
            error(r, "receive: unknown signal `%s`" % r.signal)
        elif role == None:
            error(r, "receive: the Application implements no ECU (implements())")
        elif role.ecu not in signals[r.signal].receivers:
            error(r, "receive: `%s` is not a receiver of signal `%s`" % (role.ecu, r.signal))

rule(name = "received-signal", reads = ["receive", "signal", "implements"], check = _received_signal)

def _receive_functions(objects):
    for r in objects.receive:
        for what, name in [("notify", r.notify), ("timeout_notify", r.timeout_notify)]:
            if name != None and not is_c_identifier(name):
                error(r, "receive: %s `%s` is not a C function name" % (what, name))

rule(name = "receive-functions", reads = ["receive"], check = _receive_functions)

def _receive_timeout(objects):
    signals = {s.name: s for s in objects.signal}
    for role in objects.implements[:1]:
        for r in objects.receive:
            s = signals.get(r.signal)
            if s != None and role.ecu not in s.timeout_ms and (r.timeout_notify != None or r.on_timeout != "keep"):
                error(r, "receive `%s`: timeout_notify and on_timeout need a timeout: `%s`'s receiver of the Signal has no timeout_ms in the network" % (r.signal, role.ecu))

rule(name = "receive-timeout", reads = ["receive", "signal", "implements"], check = _receive_timeout)

def _on_timeout_known(objects):
    for r in objects.receive:
        if r.on_timeout not in ON_TIMEOUT:
            error(r, "receive `%s`: unknown on_timeout `%s` (use %s)" % (r.signal, r.on_timeout, ", ".join(ON_TIMEOUT)))

rule(name = "on-timeout-known", reads = ["receive"], check = _on_timeout_known)
