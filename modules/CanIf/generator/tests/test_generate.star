# SPDX-License-Identifier: Apache-2.0
# CanIf Module Generator: controllers, hardware objects and Pdus.

load("../../../../domains/communication/network.star", "bus", "frame", "network", "signal")
load("../../../generator_tests.star", "a_target")

NET = network(
    language = 1,
    contributor = "oem",
    buses = [bus(name = "Body"), bus(name = "Chassis")],
    ecus = ["Door", "Bcm"],
    frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", length = 6, period_ms = 10),
        frame(name = "Speed", bus = "Chassis", id = 0x7FF, sender = "Door", period_ms = 10),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", length = 2, period_ms = 10, signals = [
            signal(name = "CmdValue", start_bit = 0, bits = 8, receivers = ["Door"]),
        ]),
    ],
)

def _network():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN3", id = 3, transmit_object = 4, receive_object = 6)
    implements(network = NET, ecu = "Door", buses = {"Body": "CAN0", "Chassis": "CAN3"})

def _context():
    return generate("CanIf")["CanIf_Cfg.h"][1]

def test_each_controller_has_one_hth_and_one_hrh_with_its_pdus():
    _network()
    ctx = _context()
    assert_eq([(c["name"], c["id"], c["hth"], c["hrh"], c["tx_min"], c["tx_end"], c["rx_min"], c["rx_end"]) for c in ctx["controllers"]], [
        ("CAN0", 0, 0, 1, 0, 1, 0, 1),
        ("CAN3", 3, 4, 6, 1, 2, 0, 0),
    ])

def test_driver_ids_map_to_canif_indexes():
    _network()
    ctx = _context()
    assert_eq(ctx["ctrl_id_count"], 4)
    assert_eq(ctx["ctrl_index_by_id"], [0, None, None, 1])
    # Hardware object -> HRH index; transmit objects and unused handles are invalid.
    assert_eq(ctx["hoh_to_hrh"], [None, 0, None, None, None, None, 1])

def test_pdus_carry_can_ids_lengths_and_pdur_ids():
    _network()
    ctx = _context()
    assert_eq([(p["name"], p["can_id"], p["length"], p["controller"], p["pdur_dest"]) for p in ctx["tx"]], [
        ("Status", "0x120", 6, 0, 0),
        ("Speed", "0x7ff", 8, 1, 1),
    ])
    # PduR source ids of received Frames follow the sent ones.
    assert_eq([(p["name"], p["can_id"], p["length"], p["controller"], p["pdur_src"]) for p in ctx["rx"]], [
        ("Cmd", "0x200", 2, 0, 2),
    ])

def test_ecum_wakeup_type_is_declared_without_ecum():
    a_target()
    assert_eq(_context()["wakeup_source_type"], True)

def test_five_files():
    a_target()
    assert_eq(sorted(generate("CanIf").keys()), [
        "CanIf_Cfg.c", "CanIf_Cfg.h", "CanIf_CfgTypes.h", "CanIf_PBcfg.c", "CanIf_PBcfg.h",
    ])

def _switches():
    ctx = _context()
    return (ctx["dev_error_detect"], ctx["version_info_api"])

def test_error_detection_and_version_info_follow_the_project_policy():
    a_target()
    assert_eq(_switches(), (True, False))  # development()'s defaults
    development(error_detection = False, version_info_apis = True)
    assert_eq(_switches(), (False, True))

def test_a_controller_with_received_frames_only_has_no_tx_pdus():
    rx_only = network(
        language = 1,
        contributor = "oem",
        buses = [bus(name = "Body"), bus(name = "Chassis")],
        ecus = ["Door", "Bcm"],
        frames = [
            frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 10),
            frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", period_ms = 10, signals = [
                signal(name = "CmdValue", start_bit = 0, bits = 8, receivers = ["Door"]),
            ]),
            frame(name = "Brake", bus = "Chassis", id = 0x300, sender = "Bcm", period_ms = 10, signals = [
                signal(name = "BrakeOn", start_bit = 0, bits = 1, receivers = ["Door"]),
            ]),
        ],
    )
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN3", id = 3, transmit_object = 4, receive_object = 6)
    implements(network = rx_only, ecu = "Door", buses = {"Body": "CAN0", "Chassis": "CAN3"})
    ctx = _context()
    assert_eq([(c["name"], c["tx_min"], c["tx_end"], c["rx_min"], c["rx_end"]) for c in ctx["controllers"]], [
        ("CAN0", 0, 1, 0, 1),
        ("CAN3", 0, 0, 1, 2),
    ])
