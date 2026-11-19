# SPDX-License-Identifier: Apache-2.0
# CanIf Module Generator (adr/0005): the EasyXMen CAN Interface share of an
# Application's Config. See ../README.md for how each AUTOSAR parameter maps to
# the Config Source.
#
# Reads the Communication Domain (through PduR's ecu_frames, so ids agree with
# PduR and Com) and the Target's CAN controllers. Each controller the ECU uses
# gets one transmit (HTH) and one receive (HRH) hardware object, BASIC-CAN: CanIf
# filters received ids in software. Upper layer: PduR only.

load("@PduR", "ecu_frames")

FILES = ["CanIf_Cfg.h", "CanIf_CfgTypes.h", "CanIf_Cfg.c", "CanIf_PBcfg.h", "CanIf_PBcfg.c"]

# Ids of the Upper layer functions (CanIf_Up*Array); PduR is the only upper layer.
UPPER = "PduR"

def _policy(objects):
    settings = objects.get("development", [])
    return settings[0] if settings else struct(error_detection = True, version_info_apis = False)

def generate(objects):
    if UPPER not in modules():
        error(None, "CanIf passes Frames to PduR: the Application needs the PduR Module")
    frames = ecu_frames(objects)
    tx = frames.tx if frames else []
    rx = frames.rx if frames else []
    used = frames.controllers if frames else []
    policy = _policy(objects)

    # Controller i, its HTH i and its HRH i; its Frames are contiguous (ecu_frames order).
    controllers = []
    for i, c in enumerate(used):
        tx_ids = [n for n, f in enumerate(tx) if f.controller.name == c.name]
        rx_ids = [n for n, f in enumerate(rx) if f.controller.name == c.name]
        controllers.append(struct(
            index = i,
            name = c.name,
            id = c.id,
            hth = c.transmit_object,
            hrh = c.receive_object,
            tx_min = tx_ids[0] if tx_ids else 0,
            tx_end = tx_ids[-1] + 1 if tx_ids else 0,
            rx_min = rx_ids[0] if rx_ids else 0,
            rx_end = rx_ids[-1] + 1 if rx_ids else 0,
        ))
    index = {c.name: c.index for c in controllers}

    # Driver hardware object -> CanIf HRH index (CanIf_CanHoh2Hrh); others invalid.
    hoh_count = max([c.hth for c in controllers] + [c.hrh for c in controllers] + [-1]) + 1
    hoh_to_hrh = [None] * hoh_count
    for c in controllers:
        hoh_to_hrh[c.hrh] = c.index

    context = struct(
        dev_error_detect = policy.error_detection,
        version_info_api = policy.version_info_apis,
        wakeup_source_type = "EcuM" not in modules(),
        controllers = controllers,
        ctrl_id_count = max([c.id for c in controllers] + [-1]) + 1,
        ctrl_index_by_id = [index.get(n) for n in _names_by_id(controllers)],
        hoh_to_hrh = hoh_to_hrh,
        tx = [struct(
            name = f.name,
            can_id = hex(f.id),
            length = f.length,
            controller = index[f.controller.name],
            pdur_dest = n,  # PduR destination Pdu of the route to CanIf Tx Pdu n
        ) for n, f in enumerate(tx)],
        rx = [struct(
            name = f.name,
            can_id = hex(f.id),
            length = f.length,
            controller = index[f.controller.name],
            pdur_src = len(tx) + n,  # PduR source Pdu of the route from CanIf Rx Pdu n
        ) for n, f in enumerate(rx)],
    )
    return {f: (f + ".j2", context) for f in FILES}

def _names_by_id(controllers):
    """Controller names indexed by controller id (None where no controller)."""
    out = [None] * (max([c.id for c in controllers] + [-1]) + 1)
    for c in controllers:
        out[c.id] = c.name
    return out
