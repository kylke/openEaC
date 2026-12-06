# SPDX-License-Identifier: Apache-2.0
# PduR Module Generator: the ECU's Frames and the routes between Com and CanIf.

load("../../../../domains/communication/network.star", "bus", "frame", "network", "signal")
load("../../../generator_tests.star", "a_target")

NET = network(
    language = 1,
    contributor = "oem",
    buses = [bus(name = "Body"), bus(name = "Chassis")],
    ecus = ["Door", "Bcm"],
    frames = [
        frame(name = "Zeta", bus = "Body", id = 0x101, sender = "Door", period_ms = 10),
        frame(name = "Alpha", bus = "Chassis", id = 0x102, sender = "Door", period_ms = 10),
        frame(name = "Beta", bus = "Body", id = 0x103, sender = "Door", send = "on_change"),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", period_ms = 10, signals = [
            signal(name = "CmdValue", start_bit = 0, bits = 8, receivers = ["Door"]),
        ]),
        frame(name = "Other", bus = "Body", id = 0x201, sender = "Bcm", period_ms = 10, signals = [
            signal(name = "NotForDoor", start_bit = 0, bits = 8),
        ]),
    ],
)

def _network():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 1, transmit_object = 2, receive_object = 3)

def _context():
    return generate("PduR")["PduR_Cfg.h"][1]

def test_without_an_ecu_there_are_no_routes():
    a_target()
    assert_eq(_context()["routes"], [])

def test_without_an_ecu_every_layer_gets_no_frames():
    """ecu_frames gives empty lists, not None: Com and CanIf generate without Frames."""
    a_target()
    canif = generate("CanIf")["CanIf_Cfg.h"][1]
    assert_eq((canif["tx"], canif["rx"]), ([], []))
    com = generate("Com")["Com_Cfg.h"][1]
    assert_eq((com["tx_ipdus"], com["rx_ipdus"]), ([], []))

def test_frames_are_ordered_by_controller_then_name():
    _network()
    implements(network = NET, ecu = "Door", buses = {"Body": "CAN1", "Chassis": "CAN0"})
    routes = _context()["routes"]
    assert_eq([(r["pdu"], r["direction"]) for r in routes], [
        ("Alpha", "tx"),
        ("Beta", "tx"),
        ("Zeta", "tx"),
        ("Cmd", "rx"),
    ])

def test_routes_connect_com_and_canif_ids():
    _network()
    implements(network = NET, ecu = "Door", buses = {"Body": "CAN0", "Chassis": "CAN1"})
    routes = _context()["routes"]
    # Sent: from Com I-PDU (Rx I-PDUs come first in Com) to CanIf Tx Pdu.
    assert_eq([(r["src_module"], r["src_module_pdu"], r["dest_module"], r["dest_module_pdu"]) for r in routes], [
        (0, 1, 1, 0),  # Beta
        (0, 2, 1, 1),  # Zeta
        (0, 3, 1, 2),  # Alpha
        (1, 0, 0, 0),  # Cmd: from CanIf Rx Pdu 0 to Com Rx I-PDU 0
    ])

def test_frames_of_other_ecus_are_ignored():
    _network()
    implements(network = NET, ecu = "Door", buses = {"Body": "CAN0", "Chassis": "CAN1"})
    assert_eq("Other" in [r["pdu"] for r in _context()["routes"]], False)

def test_switches_follow_the_development_policy():
    a_target()
    development(error_detection = False, version_info_apis = True)
    ctx = _context()
    assert_eq(ctx["dev_error_detect"], False)
    assert_eq(ctx["version_info_api"], True)

def test_six_files():
    a_target()
    assert_eq(sorted(generate("PduR").keys()), [
        "PduR_CanIf.h", "PduR_Cfg.c", "PduR_Cfg.h", "PduR_Com.h", "PduR_PBcfg.c", "PduR_PBcfg.h",
    ])

def test_ecu_frames_gives_every_layer_its_ids():
    """The ids Com, CanIf and PduR use for each Frame, decided by ecu_frames only."""
    _network()
    implements(network = NET, ecu = "Door", buses = {"Body": "CAN0", "Chassis": "CAN1"})
    frames = generate("PduR")["PduR_Cfg.h"][1]["routes"]
    routes = [(r["pdu"], r["direction"], r["src_module_pdu"], r["dest_module_pdu"]) for r in frames]
    # Tx: Com I-PDU (after the one Rx I-PDU) -> CanIf Tx Pdu; Rx: CanIf Rx Pdu -> Com I-PDU.
    assert_eq(routes, [
        ("Beta", "tx", 1, 0),
        ("Zeta", "tx", 2, 1),
        ("Alpha", "tx", 3, 2),
        ("Cmd", "rx", 0, 0),
    ])
    canif = generate("CanIf")["CanIf_Cfg.h"][1]
    assert_eq([(f["name"], f["pdur_dest"]) for f in canif["tx"]], [("Beta", 0), ("Zeta", 1), ("Alpha", 2)])
    assert_eq([(f["name"], f["pdur_src"]) for f in canif["rx"]], [("Cmd", 3)])
    com = generate("Com")["Com_Cfg.h"][1]
    assert_eq([(p["name"], p["pdur_src"]) for p in com["tx_ipdus"]], [("Beta", 0), ("Zeta", 1), ("Alpha", 2)])

def test_pdur_needs_com_and_canif():
    _network()
    set_modules(["CanIf", "Det", "Os", "PduR"])
    assert_fails(lambda: generate("PduR"), "PduR routes between Com and CanIf: the Application needs the Com Module")
