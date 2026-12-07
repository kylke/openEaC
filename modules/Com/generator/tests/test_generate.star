# SPDX-License-Identifier: Apache-2.0
# Com Module Generator: Signal layout and buffers, transmission modes, timeouts.

load("../../../../domains/communication/network.star", "bus", "extend", "frame", "network", "receiver", "signal")
load("../../../generator_tests.star", "a_target")

NET = network(
    language = 1,
    contributor = "oem",
    buses = [bus(name = "Body")],
    ecus = ["Door", "Bcm"],
    frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", send = "periodic", period_ms = 100, signals = [
            signal(name = "Open", start_bit = 0, bits = 1, init = 1),
            signal(name = "Angle", start_bit = 16, bits = 12, byte_order = "big", init = 0xABC),
            signal(name = "Temp", start_bit = 24, bits = 8, signed = True, init = -40),
            signal(name = "Odo", start_bit = 32, bits = 20),
        ]),
        frame(name = "Window", bus = "Body", id = 0x121, sender = "Door", length = 2, send = "on_change", signals = [
            signal(name = "Pos", start_bit = 0, bits = 10),
        ]),
        frame(name = "Lights", bus = "Body", id = 0x122, sender = "Door", length = 1, send = "mixed", period_ms = 50, signals = [
            signal(name = "Lamp", start_bit = 0, bits = 2),
        ]),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", length = 4, period_ms = 50, signals = [
            signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"]),
            signal(name = "Speed", start_bit = 8, bits = 16, receivers = ["Door"]),
        ]),
        frame(name = "Time", bus = "Body", id = 0x201, sender = "Bcm", length = 8, period_ms = 50, signals = [
            signal(name = "Clock", start_bit = 0, bits = 64, receivers = ["Door"]),
        ]),
    ],
)

# The Door's supplier gives the Door's receivers their timeouts.
TIMED = extend(NET, contributor = "door-supplier", ecus = ["Door"], receivers = {
    "Lock": {"Door": receiver(timeout_ms = 200)},
    "Speed": {"Door": receiver(timeout_ms = 100)},
})

def _network(net = NET):
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = net, ecu = "Door", buses = {"Body": "CAN0"})
    communication(main_period_ms = 10)

def _context():
    return generate("Com")["Com_Cfg.h"][1]

def _signal(ctx, name):
    for s in ctx["rx_signals"] + ctx["tx_signals"]:
        if s["base"]["name"] == name:
            return s["base"]
    fail("no signal " + name)

def test_signal_types_follow_size_and_sign():
    _network()
    ctx = _context()
    assert_eq([(n, _signal(ctx, n)["type"]) for n in ["Open", "Angle", "Temp", "Odo", "Lamp", "Clock"]], [
        ("Open", "COM_BOOLEAN"),
        ("Angle", "COM_UINT16"),
        ("Temp", "COM_SINT8"),
        ("Odo", "COM_UINT32"),
        ("Lamp", "COM_UINT8"),
        ("Clock", "COM_UINT64"),
    ])

def test_signal_layout_starts_at_the_least_significant_bit():
    _network()
    ctx = _context()
    angle = _signal(ctx, "Angle")
    assert_eq((angle["lsb_byte"], angle["pos_in_byte"], angle["byte_length"], angle["endianness"]), (2, 0, 2, "COM_BIG_ENDIAN"))
    odo = _signal(ctx, "Odo")
    assert_eq((odo["lsb_byte"], odo["pos_in_byte"], odo["byte_length"], odo["endianness"]), (4, 0, 3, "COM_LITTLE_ENDIAN"))

def test_initial_frame_bytes_pack_every_signal():
    _network()
    status = _context()["tx_ipdus"][1]
    assert_eq(status["name"], "Status")
    # Open 1; Angle 0xABC big endian: 0x0A in byte 1, 0xBC in byte 2; Temp -40 = 0xD8.
    assert_eq(status["init"], [0x01, 0x0A, 0xBC, 0xD8, 0, 0, 0, 0])

def test_value_buffers_hold_rx_then_tx_signals_by_type():
    _network()
    ctx = _context()
    buffers = {b["kind"]: [(v["signal"], v["value"]) for v in b["values"]] for b in ctx["buffers"]}
    assert_eq(buffers["8"], [("Lock", "0x0u"), ("Lamp", "0x0u"), ("Temp", "0xd8u")])
    assert_eq(buffers["16"], [("Speed", "0x0u"), ("Angle", "0xabcu"), ("Pos", "0x0u")])
    assert_eq(buffers["bool"], [("Open", "TRUE")])
    assert_eq(buffers["64"], [("Clock", "0x0ULL")])

def test_init_values_use_the_whole_buffer_width():
    a_target()
    net = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Wide", bus = "Body", id = 0x120, sender = "Door", period_ms = 100, signals = [
            signal(name = "Max", start_bit = 0, bits = 32, init = 0xFFFFFFFF),
            signal(name = "Neg", start_bit = 32, bits = 32, signed = True, init = -1),
        ]),
        frame(name = "Clock", bus = "Body", id = 0x200, sender = "Bcm", period_ms = 50, signals = [
            signal(name = "Top", start_bit = 0, bits = 64, init = 0x8000000000000000, receivers = ["Door"]),
        ]),
    ])
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = net, ecu = "Door", buses = {"Body": "CAN0"})
    ctx = _context()
    buffers = {b["kind"]: [(v["signal"], v["value"]) for v in b["values"]] for b in ctx["buffers"]}
    assert_eq(buffers["32"], [("Max", "0xffffffffu"), ("Neg", "0xffffffffu")])
    assert_eq(buffers["64"], [("Top", "0x8000000000000000ULL")])

def test_send_modes_map_to_tx_modes_and_transfer_properties():
    _network()
    ctx = _context()
    assert_eq([(p["name"], p["mode"], p["mode_ref"]) for p in ctx["tx_ipdus"]], [
        ("Lights", "COM_TX_MODE_MIXED_WITHOUT_REPETITION", 0),
        ("Status", "COM_TX_MODE_PERIODIC", 1),
        ("Window", "COM_TX_MODE_DIRECT_WITHOUT_REPETITION", 0),
    ])
    assert_eq([(t["pdu"], t["cycles"]) for t in ctx["periods"]], [("Lights", 5), ("Status", 10)])
    assert_eq({s["base"]["name"]: s["transfer"] for s in ctx["tx_signals"]}, {
        "Lamp": "COM_TRIGGERED_ON_CHANGE",
        "Open": "COM_PENDING",
        "Angle": "COM_PENDING",
        "Temp": "COM_PENDING",
        "Odo": "COM_PENDING",
        "Pos": "COM_TRIGGERED_ON_CHANGE",
    })

def test_tx_ipdus_transmit_through_their_pdur_route():
    _network()
    assert_eq([p["pdur_src"] for p in _context()["tx_ipdus"]], [0, 1, 2])

def test_timeouts_come_from_the_network_and_reactions_from_receive():
    _network(TIMED)
    receive(signal = "Lock", notify = "App_Lock", timeout_notify = "App_LockLost", on_timeout = "init")
    ctx = _context()
    assert_eq([(t["name"], t["cycles"], t["action"], t["notify"]) for t in ctx["timeouts"]], [
        ("Lock", 20, "COM_TIMEOUT_ACTION_REPLACE", "App_LockLost"),
        ("Speed", 10, "COM_TIMEOUT_ACTION_NONE", None),
    ])
    cmd = ctx["rx_ipdus"][0]
    # The I-PDU monitors the shortest timeout of its Signals.
    assert_eq((cmd["name"], cmd["dm_cycles"], cmd["timeout_start"], cmd["timeout_end"]), ("Cmd", 10, 0, 2))
    time = ctx["rx_ipdus"][1]
    assert_eq((time["dm_cycles"], time["timeout_start"], time["timeout_end"]), (0, None, 0))
    assert_eq(ctx["notifications"], ["App_Lock"])
    assert_eq(ctx["timeout_notifications"], ["App_LockLost"])

def test_without_a_timeout_in_the_network_there_is_none():
    _network()
    receive(signal = "Lock", notify = "App_Lock")
    ctx = _context()
    assert_eq(ctx["timeouts"], [])
    assert_eq(ctx["signal_notification"], True)

def test_a_timeout_without_receive_keeps_the_value_silently():
    _network(TIMED)
    assert_eq([(t["name"], t["action"], t["notify"]) for t in _context()["timeouts"]], [
        ("Lock", "COM_TIMEOUT_ACTION_NONE", None),
        ("Speed", "COM_TIMEOUT_ACTION_NONE", None),
    ])

def test_four_files():
    a_target()
    assert_eq(sorted(generate("Com").keys()), ["Com_Cfg.c", "Com_Cfg.h", "Com_PBcfg.c", "Com_PBcfg.h"])

def test_an_ecu_must_send_and_receive():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    only_sends = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 10),
    ])
    implements(network = only_sends, ecu = "Door", buses = {"Body": "CAN0"})
    assert_fails(lambda: generate("Com"), "Com needs at least one Frame that `Door` sends and one it receives")

def test_an_ecu_that_only_receives_is_refused_at_its_implements():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    only_receives = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", period_ms = 10, signals = [
            signal(name = "CmdValue", start_bit = 0, bits = 8, receivers = ["Door"]),
        ]),
    ])
    implements(network = only_receives, ecu = "Door", buses = {"Body": "CAN0"})  # line 183
    assert_fails(lambda: generate("Com"), "Com needs at least one Frame that `Door` sends and one it receives")
    assert_fails(lambda: generate("Com"), "test_generate.star:183:")

def test_periods_and_timeouts_fit_16_bits():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    late = extend(NET, contributor = "door-supplier", ecus = ["Door"], receivers = {"Lock": {"Door": receiver(timeout_ms = 65536)}})
    implements(network = late, ecu = "Door", buses = {"Body": "CAN0"})
    communication(main_period_ms = 1)
    assert_fails(lambda: generate("Com"), "signal `Lock`: timeout_ms (65536 ms) is more than 65535 main function periods")

def _slow(period_ms, timeout_ms):
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    slow = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = period_ms),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", period_ms = 10, signals = [
            signal(name = "Lock", start_bit = 0, bits = 2, receivers = {"Door": receiver(timeout_ms = timeout_ms)}),
        ]),
    ])
    implements(network = slow, ecu = "Door", buses = {"Body": "CAN0"})
    communication(main_period_ms = 10)

def test_periods_and_timeouts_count_at_most_65535_main_function_periods():
    _slow(period_ms = 655350, timeout_ms = 655350)
    ctx = _context()
    assert_eq([(p["pdu"], p["cycles"]) for p in ctx["periods"]], [("Status", 65535)])
    assert_eq([(t["name"], t["cycles"]) for t in ctx["timeouts"]], [("Lock", 65535)])

def test_a_period_of_more_than_65535_main_function_periods_is_refused():
    _slow(period_ms = 655360, timeout_ms = 100)
    assert_fails(lambda: generate("Com"), "pdu `Status`: period_ms (655360 ms) is more than 65535 main function periods")

def _switches():
    ctx = _context()
    return (ctx["dev_error_detect"], ctx["version_info_api"])

def test_error_detection_and_version_info_follow_the_project_policy():
    _network()
    assert_eq(_switches(), (True, False))  # development()'s defaults
    development(error_detection = False, version_info_apis = True)
    assert_eq(_switches(), (False, True))

def test_a_count_that_does_not_fit_points_at_the_implements_line():
    a_target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    slow = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 655360),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", period_ms = 10, signals = [signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"])]),
    ])
    implements(network = slow, ecu = "Door", buses = {"Body": "CAN0"})  # line 234
    assert_fails(lambda: generate("Com"), "pdu `Status`: period_ms (655360 ms) is more than 65535 main function periods")
    assert_fails(lambda: generate("Com"), "test_generate.star:234:")
