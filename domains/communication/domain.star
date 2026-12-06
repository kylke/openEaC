# SPDX-License-Identifier: Apache-2.0
# Communication Domain (adr/0005, adr/0008): which ECU of a Network Description an
# Application implements, and how it uses the Signals it receives. Read by the Com,
# PduR and CanIf Module Generators and Com's Rules, and by the Os Module (the ISRs
# of the CAN controllers in implements(buses)).
#
# The network itself is a plain Starlark value built with network.star (next to
# this file): a Network Description, possibly extended by Network Extensions
# (adr/0009). implements() declares its objects ("bus", "ecu", "frame", "pdu",
# "signal"), so Module Generators read them like any other declaration. The
# Rules on how the Application uses the network are in rules.star (adr/0012).

load("//domains/communication/settings.star", _DEFAULTS = "DEFAULTS")

ON_TIMEOUT = ["keep", "init"]

def implements(*, network: dict, ecu: str, buses: dict[str, str]):
    """The Application is this ECU of network (a network(...) or extend(...)
    value). buses: each bus the ECU is on -> the Target's CAN controller
    connected to it."""
    if type(network) != "dict" or "frames" not in network or "contributors" not in network:
        error(None, "implements: network must be a network(...) or extend(...) value")
    for b in network["buses"]:
        declare("bus", name = b["name"], bitrate = b["bitrate"])
    for e in network["ecus"]:
        declare("ecu", name = e["name"])
    for f in network["frames"]:
        p = f["pdu"]
        declare(
            "frame",
            name = f["name"],
            bus = f["bus"],
            id = f["id"],
            sender = f["sender"],
            length = f["length"],
            pdu = p["name"],
        )
        declare("pdu", name = p["name"], frame = f["name"], send = p["send"], period_ms = p["period_ms"])
        for sig in p["signals"]:
            declare(
                "signal",
                name = sig["name"],
                pdu = p["name"],
                start_bit = sig["start_bit"],
                bits = sig["bits"],
                receivers = list(sig["receivers"]),
                timeout_ms = {e: r["timeout_ms"] for e, r in sig["receivers"].items() if r["timeout_ms"] != None},
                byte_order = sig["byte_order"],
                signed = sig["signed"],
                init = sig["init"],
            )
    declare("implements", ecu = ecu, buses = buses)

def receive(
        *,
        signal: str,
        notify: str | None = None,
        timeout_notify: str | None = None,
        on_timeout: str = "keep"):
    """How the Application's software uses a Signal it receives. notify: void
    f(void) called when the Signal is received. timeout_notify: void f(void)
    called when the Signal times out (the timeout of the ECU's receiver in the
    network). on_timeout: "keep" the last value, or go back to "init"."""
    declare(
        "receive",
        signal = signal,
        notify = notify,
        timeout_notify = timeout_notify,
        on_timeout = on_timeout,
    )

def communication(*, main_period_ms: int = _DEFAULTS.main_period_ms):
    """How often the Application runs the communication main functions; every
    period and timeout must be a multiple of it."""
    declare("communication", main_period_ms = main_period_ms)
