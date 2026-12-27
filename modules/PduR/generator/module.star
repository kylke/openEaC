# SPDX-License-Identifier: Apache-2.0
# PduR Module Generator (adr/0005): the EasyXMen PDU Router share of an
# Application's Config. See ../README.md for how each AUTOSAR parameter maps to
# the Config Source.
#
# Reads the Communication Domain. Every Frame the Application's ECU sends or
# receives carries one PDU (network.star, language 1), which is one Pdu in every
# layer: ecu_frames() assigns their handle ids, and the Com and CanIf Module
# Generators (and Com's Rules) load it, so the layers agree.
#
# Routes are 1:1 interface routes: Com -> CanIf for sent Frames, CanIf -> Com for
# received ones. PduR source ids are the sent Frames then the received ones; its
# destination ids are in the same order.

load("//domains/development/settings.star", "development_policy")

FILES = ["PduR_Cfg.h", "PduR_Cfg.c", "PduR_PBcfg.h", "PduR_PBcfg.c", "PduR_Com.h", "PduR_CanIf.h"]

# Modules at both ends of the routes, in PduR_BswModuleConfigData order.
UPPER = "Com"
LOWER = "CanIf"

# The kinds of objects ecu_frames() reads: a Rule or generator calling it reads them.
ECU_FRAMES_READS = ["implements", "can_controller", "signal", "pdu", "frame"]

def ecu_frames(objects):
    """The Frames of the Application's ECU, for every communication Module
    (objects: reads ECU_FRAMES_READS).
    Returns a struct (with no Frames, ecu None and empty lists, when the
    Application implements no ECU):
      ecu         the ECU name
      tx, rx      sent and received Frames, by CAN controller id then name (so
                  each controller's Frames are contiguous, as CanIf needs); a
                  Frame's index is its handle id in Com and CanIf, which number
                  Tx and Rx separately. Each is a struct with the frame fields
                  (pdu: the name of its PDU), plus send and period_ms of its PDU,
                  signals (the PDU's Signals sorted by start_bit, for rx only
                  those the ECU receives) and controller (the Target's
                  can_controller of its bus). And the ids every layer uses
                  for it, decided here only, so the layers agree:
                    com_ipdu   its I-PDU handle in Com (Rx I-PDUs first, then Tx)
                    canif_pdu  its L-PDU handle in CanIf (Tx and Rx numbered apart)
                    pdur_route its PduR route (Tx routes first), whose number is
                               also that of its source and of its destination Pdu
      controllers the Target's CAN controllers the ECU uses, by id.
    """
    roles = objects.implements
    if not roles:
        return struct(ecu = None, tx = [], rx = [], controllers = [])
    role = roles[0]
    controllers = {c.name: c for c in objects.can_controller}
    signals = objects.signal
    pdus = {p.name: p for p in objects.pdu}

    def described(f, own, com_ipdu, canif_pdu, pdur_route):
        p = pdus[f.pdu]
        return struct(
            com_ipdu = com_ipdu,
            canif_pdu = canif_pdu,
            pdur_route = pdur_route,
            name = f.name,
            bus = f.bus,
            id = f.id,
            sender = f.sender,
            length = f.length,
            pdu = p.name,
            send = p.send,
            period_ms = p.period_ms,
            location = p.location,
            signals = sorted([s for s in signals if s.pdu == f.pdu and own(s)], key = lambda s: s.start_bit),
            controller = controllers[role.buses[f.bus]],
        )

    def sent(f):
        return f.sender == role.ecu

    def received(f):
        return any([s.pdu == f.pdu and role.ecu in s.receivers for s in signals])

    frames = [f for f in objects.frame if sent(f) or received(f)]
    frames = sorted(frames, key = lambda f: (controllers[role.buses[f.bus]].id, f.name))
    sent_frames = [f for f in frames if sent(f)]
    received_frames = [f for f in frames if received(f)]
    n_tx, n_rx = len(sent_frames), len(received_frames)
    tx = [described(f, lambda s: True, com_ipdu = n_rx + i, canif_pdu = i, pdur_route = i) for i, f in enumerate(sent_frames)]
    rx = [described(f, lambda s: role.ecu in s.receivers, com_ipdu = j, canif_pdu = j, pdur_route = n_tx + j) for j, f in enumerate(received_frames)]
    return struct(ecu = role.ecu, tx = tx, rx = rx, controllers = sorted(
        [controllers[c] for c in role.buses.values()],
        key = lambda c: c.id,
    ))

def _generate(objects):
    frames = ecu_frames(objects)
    tx, rx = frames.tx, frames.rx
    policy = development_policy(objects)

    # One route per Frame, in the order of their pdur_route numbers (ecu_frames).
    routes = [struct(
        pdu = f.pdu,
        direction = "tx",
        src_module = 0,
        src_module_pdu = f.com_ipdu,
        dest_module = 1,
        dest_module_pdu = f.canif_pdu,
        length = f.length,
    ) for f in tx] + [struct(
        pdu = f.pdu,
        direction = "rx",
        src_module = 1,
        src_module_pdu = f.canif_pdu,
        dest_module = 0,
        dest_module_pdu = f.com_ipdu,
        length = f.length,
    ) for f in rx]
    for n, f in enumerate(tx + rx):
        if f.pdur_route != n:
            fail("PduR: route %d of `%s` has number %d (ecu_frames and the route order disagree)" % (n, f.pdu, f.pdur_route))

    context = struct(
        dev_error_detect = policy.error_detection,
        version_info_api = policy.version_info_apis,
        modules = [UPPER, LOWER],
        routes = routes,
    )
    return {f: (f + ".j2", context) for f in FILES}

generator(reads = ECU_FRAMES_READS + ["development"], generate = _generate)
