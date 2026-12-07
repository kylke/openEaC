# SPDX-License-Identifier: Apache-2.0
# Communication Domain: the network model (network.star: Network Descriptions and
# Network Extensions) and the Application's role in it.

load("../network.star", "bus", "extend", "frame", "linear", "network", "pdu", "receiver", "refine", "signal", "values")

def _status(signals = None):
    return frame(name = "DoorStatus", bus = "Body", id = 0x120, sender = "Door", send = "periodic", period_ms = 100, signals = signals or [
        signal(name = "DoorOpen", start_bit = 0, bits = 1, receivers = ["Bcm"]),
        signal(name = "DoorAngle", start_bit = 16, bits = 12, byte_order = "big", receivers = ["Bcm"]),
    ])

def _command(signals = None):
    return frame(name = "BcmCommand", bus = "Body", id = 0x200, sender = "Bcm", length = 2, send = "on_change", signals = signals or [
        signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"]),
    ])

def _network(frames = None):
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = frames or [_status(), _command()])

def _application(ecu = "Door", buses = {"Body": "CAN0"}, net = None):
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = net or _network(), ecu = ecu, buses = buses)

def _timed():
    return _door(receivers = {"Lock": {"Door": receiver(timeout_ms = 500)}})

# ---- Network Description ------------------------------------------------------

def test_a_network_is_plain_data():
    net = _network()
    assert_eq(net["language"], 1)
    assert_eq(net["contributors"], ["oem"])
    assert_eq([b["name"] for b in net["buses"]], ["Body"])
    assert_eq(net["ecus"], [
        {"name": "Door", "origin": "oem", "claimed_by": None},
        {"name": "Bcm", "origin": "oem", "claimed_by": None},
    ])
    assert_eq([f["name"] for f in net["frames"]], ["DoorStatus", "BcmCommand"])
    command = net["frames"][1]
    assert_eq((command["length"], command["unset"], command["origin"]), (2, [], "oem"))
    # The shortcut: one PDU named like its Frame.
    assert_eq((command["pdu"]["name"], command["pdu"]["send"], command["pdu"]["period_ms"]), ("BcmCommand", "on_change", None))
    assert_eq(command["pdu"]["signals"], [{
        "name": "Lock", "start_bit": 0, "bits": 2, "byte_order": "little", "signed": False, "init": 0, "conversion": None,
        "receivers": {"Door": {"timeout_ms": None, "origin": "oem", "unset": ["timeout_ms"], "filled": {}}},
        "origin": "oem", "unset": ["byte_order", "signed", "init", "conversion"], "filled": {},
    }])

def test_the_language_is_known():
    assert_fails(lambda: network(language = 2, contributor = "oem", buses = [], ecus = [], frames = []), "network: unknown language 2 (this network.star knows 1)")

def test_a_frame_carries_a_pdu():
    f = frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", pdu = pdu(name = "StatusPdu", period_ms = 10, signals = [
        signal(name = "A", start_bit = 0, bits = 4),
    ]))
    assert_eq((f["pdu"]["name"], f["pdu"]["send"]), ("StatusPdu", "periodic"))
    assert_fails(lambda: frame(name = "Both", bus = "Body", id = 0x1, sender = "Door", pdu = f["pdu"], period_ms = 10), "frame `Both`: give either pdu or signals, send and period_ms")

def test_pdu_names_are_unique_in_the_network():
    def twice():
        _network([_status(), frame(name = "Copy", bus = "Body", id = 0x121, sender = "Door", pdu = pdu(name = "DoorStatus", period_ms = 10))])
    assert_fails(twice, "pdu `DoorStatus` already declared (in frame `DoorStatus`)")

def test_physical_values():
    s = signal(name = "Speed", start_bit = 0, bits = 16, conversion = linear(factor = 0.01, unit = "km/h"))
    assert_eq(s["conversion"], {"kind": "linear", "factor": 0.01, "offset": 0, "unit": "km/h"})
    s = signal(name = "Open", start_bit = 0, bits = 1, conversion = values({0: "closed", 1: "open"}))
    assert_eq(s["conversion"]["values"][1], "open")
    assert_fails(lambda: signal(name = "Bad", start_bit = 0, bits = 1, conversion = {"kind": "table"}), "signal `Bad`: conversion must be linear(...) or values(...)")
    assert_fails(lambda: linear(factor = 0), "linear: factor must not be 0")

def test_receivers_can_carry_a_timeout():
    s = signal(name = "Lock", start_bit = 0, bits = 2, receivers = {"Door": receiver(timeout_ms = 200)})
    assert_eq((s["receivers"]["Door"]["timeout_ms"], s["receivers"]["Door"]["unset"]), (200, []))
    assert_fails(lambda: receiver(timeout = 200), "receiver: unknown field `timeout` (the optional fields of a receiver are timeout_ms)")
    assert_fails(lambda: signal(name = "Lock", start_bit = 0, bits = 2, receivers = {"Door": receiver(timeout_ms = 0)}), "receiver `Door`: timeout_ms must be positive, got 0")

def test_names_are_unique_per_kind():
    def twice():
        _network([_status(), _command(), frame(name = "DoorStatus", bus = "Body", id = 0x121, sender = "Door", period_ms = 10)])
    assert_fails(twice, "frame `DoorStatus` already declared")

def test_signal_names_are_unique_in_the_network():
    def twice():
        _network([_status(), _command([signal(name = "DoorOpen", start_bit = 0, bits = 1, receivers = ["Door"])])])
    assert_fails(twice, "signal `DoorOpen` already declared (in frame `DoorStatus`)")

def test_names_are_c_identifiers():
    assert_fails(lambda: bus(name = "Body bus"), "bus `Body bus`: the name must be a C identifier")

def test_frames_refer_to_known_buses_and_ecus():
    assert_fails(lambda: _network([frame(name = "Lost", bus = "Chassis", id = 0x1, sender = "Door", period_ms = 10)]), "frame `Lost`: unknown bus `Chassis`")
    assert_fails(lambda: _network([frame(name = "Lost", bus = "Body", id = 0x1, sender = "Gateway", period_ms = 10)]), "frame `Lost`: unknown sender `Gateway`")

def test_frame_ids_are_unique_on_a_bus():
    other = frame(name = "Other", bus = "Body", id = 0x120, sender = "Bcm", period_ms = 10)
    assert_fails(lambda: _network([_status(), other]), "frame `Other`: id 0x120 already used on bus `Body` by `DoorStatus`")

def test_extended_ids_are_not_supported_yet():
    assert_fails(lambda: frame(name = "Ext", bus = "Body", id = 0x800, sender = "Bcm", period_ms = 10), "frame `Ext`: id 0x800 is not an 11-bit CAN id (extended ids are not supported yet)")

def test_periodic_frames_need_a_period():
    assert_fails(lambda: frame(name = "NoPeriod", bus = "Body", id = 0x300, sender = "Bcm", send = "mixed"), "pdu `NoPeriod`: a mixed PDU needs period_ms")

def test_on_change_frames_have_no_period():
    assert_fails(lambda: frame(name = "Event", bus = "Body", id = 0x300, sender = "Bcm", send = "on_change", period_ms = 10), "pdu `Event`: period_ms is only for periodic and mixed PDUs")

def test_signals_fit_in_their_frame():
    wide = signal(name = "Wide", start_bit = 8, bits = 9)
    assert_fails(lambda: _command([wide]), "signal `Wide`: does not fit in the 2 bytes of frame `BcmCommand`")

def test_big_endian_signals_grow_towards_the_first_byte():
    # LSB at byte 0, bit 4: 12 bits need byte -1.
    early = signal(name = "Early", start_bit = 4, bits = 12, byte_order = "big")
    assert_fails(lambda: _command([early]), "signal `Early`: does not fit in the 2 bytes of frame `BcmCommand`")

def test_signals_do_not_overlap():
    # DoorAngle (big endian, LSB at byte 2 bit 0) covers byte 2 and bits 0..3 of byte 1.
    angle = signal(name = "DoorAngle", start_bit = 16, bits = 12, byte_order = "big")
    clash = signal(name = "Clash", start_bit = 11, bits = 1)
    assert_fails(lambda: _status([angle, clash]), "signal `Clash`: overlaps signal `DoorAngle` in frame `DoorStatus`")

def test_init_fits_in_the_signal():
    assert_fails(lambda: signal(name = "Small", start_bit = 8, bits = 3, signed = True, init = 4), "signal `Small`: init 4 does not fit in 3 signed bits")

def test_init_range_holds_at_31_and_32_bits():
    # starlark-rust gives 1 << 31 == -2147483648: the range must not use shifts.
    signal(name = "S32", start_bit = 0, bits = 32, signed = True, init = -2147483648)
    signal(name = "U31", start_bit = 0, bits = 31, init = 2147483647)
    signal(name = "U32", start_bit = 0, bits = 32, init = 4294967295)
    assert_fails(lambda: signal(name = "Over", start_bit = 0, bits = 32, signed = True, init = 2147483648), "signal `Over`: init 2147483648 does not fit in 32 signed bits")

def test_receivers_are_known_ecus_other_than_the_sender():
    echo = signal(name = "Echo", start_bit = 8, bits = 1, receivers = ["Bcm"])
    assert_fails(lambda: _network([_command([echo])]), "signal `Echo`: `Bcm` sends frame `BcmCommand`, it cannot also receive it")
    ghost = signal(name = "Ghost", start_bit = 8, bits = 1, receivers = ["Gateway"])
    assert_fails(lambda: _network([_command([ghost])]), "signal `Ghost`: unknown receiver `Gateway`")

# ---- Network Extensions ----------------------------------------------------------

def _door(**kwargs):
    return extend(_network(), contributor = "door-supplier", ecus = ["Door"], **kwargs)

def test_an_extension_fills_what_is_unset():
    net = _door(receivers = {"Lock": {"Door": receiver(timeout_ms = 200)}}, signals = {"DoorAngle": refine(init = 5)})
    assert_eq(net["contributors"], ["oem", "door-supplier"])
    lock = net["frames"][1]["pdu"]["signals"][0]["receivers"]["Door"]
    assert_eq((lock["timeout_ms"], lock["unset"], lock["filled"], lock["origin"]), (200, [], {"timeout_ms": "door-supplier"}, "oem"))
    angle = net["frames"][0]["pdu"]["signals"][1]
    assert_eq((angle["init"], angle["filled"]), (5, {"init": "door-supplier"}))
    assert_eq(net["ecus"][0]["claimed_by"], "door-supplier")

def test_the_base_is_left_as_it_is():
    base = _network()
    extend(base, contributor = "door-supplier", ecus = ["Door"], receivers = {"Lock": {"Door": receiver(timeout_ms = 200)}})
    assert_eq(base["frames"][1]["pdu"]["signals"][0]["receivers"]["Door"]["timeout_ms"], None)
    assert_eq(base["contributors"], ["oem"])

def test_an_extension_never_changes_a_fact_already_set():
    assert_fails(lambda: _door(signals = {"DoorAngle": refine(byte_order = "little")}), "signal `DoorAngle`: byte_order is already set (by `oem`), a Network Extension cannot change it")
    assert_fails(lambda: _door(pdus = {"DoorStatus": refine(period_ms = 50)}), "pdu `DoorStatus`: period_ms is already set (by `oem`)")
    # DoorStatus left its length unset: the door supplier may set it.
    assert_eq(_door(frames = {"DoorStatus": refine(length = 4)})["frames"][0]["length"], 4)

def test_a_field_is_filled_once():
    # Three Contributors in a chain: the second sets the bus bitrate the OEM left unset.
    net = extend(_network(), contributor = "integrator", buses = {"Body": refine(bitrate = 250000)})
    assert_fails(lambda: extend(net, contributor = "door-supplier", buses = {"Body": refine(bitrate = 125000)}), "bus `Body`: bitrate is already set (by `integrator`), a Network Extension cannot change it")
    net = extend(net, contributor = "door-supplier", ecus = ["Door"], receivers = {"Lock": {"Door": receiver(timeout_ms = 200)}})
    assert_eq(net["contributors"], ["oem", "integrator", "door-supplier"])
    assert_eq((net["buses"][0]["bitrate"], net["buses"][0]["filled"]), (250000, {"bitrate": "integrator"}))

def test_only_the_ecus_contributor_fills_its_receivers():
    net = _door(receivers = {"Lock": {"Door": receiver(timeout_ms = 200)}})
    assert_fails(lambda: extend(net, contributor = "test-bench", receivers = {"Lock": {"Door": receiver(timeout_ms = 100)}}), "signal `Lock`: receiver: `Door` is not an ECU of `test-bench`")

def test_filled_fields_are_checked_with_the_rest():
    assert_fails(lambda: _door(signals = {"DoorAngle": refine(init = 5000)}), "signal `DoorAngle`: init 5000 does not fit in 12 unsigned bits")
    assert_fails(lambda: _door(signals = {"DoorOpen": refine(colour = "red")}), "signal `DoorOpen`: unknown field `colour` (the optional fields of a signal are byte_order, signed, init, conversion)")

def test_names_must_exist():
    assert_fails(lambda: _door(signals = {"Ghost": refine(init = 1)}), "extend: unknown signal `Ghost`")
    assert_fails(lambda: _door(receivers = {"Ghost": {"Door": receiver(timeout_ms = 10)}}), "extend: unknown signal `Ghost`")
    assert_fails(lambda: extend(_network(), contributor = "x", ecus = ["Gateway"]), "extend: unknown ecu `Gateway`")

def test_a_contributor_acts_only_for_its_ecus():
    # Bcm sends BcmCommand and is not the door supplier's.
    assert_fails(lambda: _door(pdus = {"BcmCommand": refine(period_ms = 10)}), "pdu `BcmCommand`: `Bcm` is not an ECU of `door-supplier` (claim it in ecus, or add it in new_ecus)")
    assert_fails(lambda: _door(receivers = {"DoorOpen": {"Bcm": receiver(timeout_ms = 10)}}), "signal `DoorOpen`: receiver: `Bcm` is not an ECU of `door-supplier`")

def test_an_ecu_is_claimed_once():
    net = _door()
    assert_fails(lambda: extend(net, contributor = "other", ecus = ["Door"]), "extend: ecu `Door` is already claimed by `door-supplier`")

def test_ecus_added_by_a_contributor_are_its_own():
    net = extend(_network(), contributor = "door-supplier", new_ecus = ["XcpMaster"])
    assert_fails(lambda: extend(net, contributor = "other", ecus = ["XcpMaster"]), "extend: ecu `XcpMaster` belongs to `door-supplier`, which added it")

def test_a_contributor_never_claims_twice_in_a_chain():
    net = _door()
    assert_fails(lambda: extend(net, contributor = "door-supplier"), "extend: `door-supplier` already contributed to this network")

def test_a_receiver_can_be_added_for_its_ecus():
    base = _network([_status(), _command([
        signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"]),
        signal(name = "Speed", start_bit = 8, bits = 8),
    ])])
    net = extend(base, contributor = "door-supplier", ecus = ["Door"], receivers = {"Speed": {"Door": receiver()}})
    speed = net["frames"][1]["pdu"]["signals"][1]
    assert_eq((list(speed["receivers"]), speed["receivers"]["Door"]["origin"]), (["Door"], "door-supplier"))
    # Door sends DoorStatus: it cannot also receive DoorAngle.
    assert_fails(lambda: _door(receivers = {"DoorAngle": {"Door": receiver()}}), "signal `DoorAngle`: `Door` sends frame `DoorStatus`, it cannot also receive it")

def test_new_objects():
    net = extend(_network(), contributor = "door-supplier", ecus = ["Door"],
        new_ecus = ["XcpMaster"],
        new_buses = [bus(name = "DoorPrivate")],
        new_frames = [
            frame(name = "XcpRes", bus = "Body", id = 0x7F1, sender = "Door", send = "on_change", signals = [
                signal(name = "XcpByte", start_bit = 0, bits = 8, receivers = ["XcpMaster"]),
            ]),
            frame(name = "MirrorCmd", bus = "DoorPrivate", id = 0x10, sender = "XcpMaster", period_ms = 20, signals = [
                signal(name = "Mirror", start_bit = 0, bits = 4, receivers = ["Door"]),
            ]),
        ],
        receivers = {"Lock": {"Door": receiver(timeout_ms = 200)}, "DoorOpen": {"XcpMaster": receiver()}},
    )
    assert_eq([(f["name"], f["origin"]) for f in net["frames"]], [("DoorStatus", "oem"), ("BcmCommand", "oem"), ("XcpRes", "door-supplier"), ("MirrorCmd", "door-supplier")])
    assert_eq([b["origin"] for b in net["buses"]], ["oem", "door-supplier"])
    door_open = net["frames"][0]["pdu"]["signals"][0]
    assert_eq({e: r["origin"] for e, r in door_open["receivers"].items()}, {"Bcm": "oem", "XcpMaster": "door-supplier"})

def test_new_frames_are_sent_and_received_by_its_ecus():
    assert_fails(lambda: _door(new_frames = [frame(name = "Fake", bus = "Body", id = 0x7F0, sender = "Bcm", period_ms = 10)]), "frame `Fake`: `Bcm` is not an ECU of `door-supplier`")
    listen = frame(name = "Tell", bus = "Body", id = 0x7F0, sender = "Door", period_ms = 10, signals = [signal(name = "Told", start_bit = 0, bits = 1, receivers = ["Bcm"])])
    assert_fails(lambda: _door(new_frames = [listen]), "signal `Told`: receiver: `Bcm` is not an ECU of `door-supplier`")

def test_new_frames_cannot_clash_with_the_base():
    clash = frame(name = "Mine", bus = "Body", id = 0x200, sender = "Door", period_ms = 10)
    assert_fails(lambda: _door(new_frames = [clash]), "frame `Mine`: id 0x200 already used on bus `Body` by `BcmCommand`")
    same = frame(name = "DoorStatus", bus = "Body", id = 0x7F0, sender = "Door", period_ms = 10)
    assert_fails(lambda: _door(new_frames = [same]), "frame `DoorStatus` already declared")

def test_extend_needs_a_network():
    assert_fails(lambda: extend({"frames": []}, contributor = "x"), "extend: base must be a network(...) or extend(...) value")

# ---- the Application's role -----------------------------------------------------

def test_valid_network_and_role_pass():
    _application(net = _timed())
    communication(main_period_ms = 10)
    receive(signal = "Lock", notify = "Door_LockChanged", timeout_notify = "Door_LockLost", on_timeout = "init")
    validate()

def test_implements_needs_a_network_value():
    assert_fails(lambda: implements(network = {"buses": []}, ecu = "Door", buses = {}), "implements: network must be a network(...) or extend(...) value")

def test_periods_are_multiples_of_the_main_function_period():
    _application()
    communication(main_period_ms = 30)
    assert_fails(validate, "pdu `DoorStatus`: period_ms (100 ms) is not a multiple of the main function period (30 ms, communication())")

def test_timeouts_are_multiples_of_the_main_function_period():
    _application(net = _door(receivers = {"Lock": {"Door": receiver(timeout_ms = 250)}}))
    communication(main_period_ms = 20)
    assert_fails(validate, "signal `Lock`: timeout_ms of receiver `Door` (250 ms) is not a multiple of the main function period (20 ms, communication())")

def test_one_ecu_per_application():
    _application()
    implements(network = _network(), ecu = "Bcm", buses = {"Body": "CAN0"})
    assert_fails(validate, "implements() called more than once: an Application implements one ECU")

def test_the_ecu_is_in_the_network():
    _application(ecu = "Gateway")
    assert_fails(validate, "implements: unknown ECU `Gateway`")

def test_buses_map_to_target_controllers():
    _application(buses = {"Body": "CAN7"})
    assert_fails(validate, "implements: bus `Body`: `CAN7` is not a CAN controller of the Target (CAN0)")

def test_every_bus_the_ecu_uses_is_connected():
    _application(buses = {})
    assert_fails(validate, "implements: `Door` sends frame `DoorStatus` on bus `Body`, which is not in buses")

def test_a_target_without_can_controllers_says_so():
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})
    assert_fails(validate, "implements: bus `Body`: `CAN0` is not a CAN controller of the Target (it has none)")

def _two_buses(command_bus = "Body"):
    command = frame(name = "BcmCommand", bus = command_bus, id = 0x200, sender = "Bcm", length = 2, send = "on_change", signals = [
        signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"]),
    ])
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body"), bus(name = "Chassis")], ecus = ["Door", "Bcm"], frames = [_status(), command])

def test_two_buses_are_not_on_one_controller():
    _application(buses = {"Body": "CAN0", "Chassis": "CAN0"}, net = _two_buses())
    assert_fails(validate, "implements: buses `Body` and `Chassis` are both on CAN controller `CAN0`")

def test_every_bus_the_ecu_receives_on_is_connected():
    _application(buses = {"Body": "CAN0"}, net = _two_buses(command_bus = "Chassis"))
    assert_fails(validate, "implements: `Door` receives frame `BcmCommand` on bus `Chassis`, which is not in buses")

def test_receive_needs_a_received_signal():
    _application()
    receive(signal = "DoorOpen", notify = "Door_Echo")
    assert_fails(validate, "receive: `Door` is not a receiver of signal `DoorOpen`")

def test_timeout_settings_need_a_timeout():
    _application()
    receive(signal = "Lock", on_timeout = "init")
    assert_fails(validate, "receive `Lock`: timeout_notify and on_timeout need a timeout: `Door`'s receiver of the Signal has no timeout_ms in the network")

def test_an_unknown_on_timeout_is_named_even_without_a_timeout():
    # Each Rule reports: the missing timeout does not hide the unknown value.
    _application()
    receive(signal = "Lock", on_timeout = "reset")
    assert_fails(validate, "receive `Lock`: unknown on_timeout `reset` (use keep, init)")
    assert_fails(validate, "timeout_notify and on_timeout need a timeout")

def test_notify_is_a_c_function():
    _application()
    receive(signal = "Lock", notify = "lock changed")
    assert_fails(validate, "receive: notify `lock changed` is not a C function name")

def test_communication_is_declared_once():
    communication()
    communication()
    assert_fails(validate, "communication() called more than once")

def test_main_period_must_be_positive():
    communication(main_period_ms = 0)
    assert_fails(validate, "main_period_ms must be positive, got 0")

def test_buses_are_in_the_network():
    _application(buses = {"Body": "CAN0", "Chassis": "CAN0"})
    assert_fails(validate, "implements: unknown bus `Chassis`")

def test_a_signal_is_described_once():
    _application()
    receive(signal = "Lock")
    receive(signal = "Lock", notify = "Door_Lock")
    assert_fails(validate, "receive: signal `Lock` already described (at ")

def test_on_timeout_is_keep_or_init():
    _application(net = _timed())
    receive(signal = "Lock", on_timeout = "zero")
    assert_fails(validate, "receive `Lock`: unknown on_timeout `zero` (use keep, init)")

