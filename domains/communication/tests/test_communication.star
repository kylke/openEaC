# SPDX-License-Identifier: Apache-2.0
# Communication Domain: the Network Description (network.star) and the
# Application's role in it.

load("../network.star", "bus", "frame", "network", "signal")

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
    return network(buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = frames or [_status(), _command()])

def _application(ecu = "Door", buses = {"Body": "CAN0"}):
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = _network(), ecu = ecu, buses = buses)

# ---- Network Description ------------------------------------------------------

def test_a_network_is_plain_data():
    net = _network()
    assert_eq(net["buses"], [{"name": "Body", "bitrate": 500000}])
    assert_eq(net["ecus"], ["Door", "Bcm"])
    assert_eq([f["name"] for f in net["frames"]], ["DoorStatus", "BcmCommand"])
    assert_eq(net["frames"][1]["signals"], [
        {"name": "Lock", "start_bit": 0, "bits": 2, "byte_order": "little", "signed": False, "init": 0, "receivers": ["Door"]},
    ])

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
    assert_fails(lambda: frame(name = "NoPeriod", bus = "Body", id = 0x300, sender = "Bcm", send = "mixed"), "frame `NoPeriod`: a mixed frame needs period_ms")

def test_on_change_frames_have_no_period():
    assert_fails(lambda: frame(name = "Event", bus = "Body", id = 0x300, sender = "Bcm", send = "on_change", period_ms = 10), "frame `Event`: period_ms is only for periodic and mixed frames")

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

# ---- the Application's role -----------------------------------------------------

def test_valid_network_and_role_pass():
    _application()
    communication(main_period_ms = 10)
    receive(signal = "Lock", notify = "Door_LockChanged", timeout_ms = 500, timeout_notify = "Door_LockLost", on_timeout = "init")
    check()

def test_implements_needs_a_network_value():
    assert_fails(lambda: implements(network = {"buses": []}, ecu = "Door", buses = {}), "implements: network must be a network(...) value of a Network Description")

def test_periods_are_multiples_of_the_main_function_period():
    _application()
    communication(main_period_ms = 30)
    assert_fails(check, "frame `DoorStatus`: period_ms (100 ms) is not a multiple of the main function period (30 ms, communication())")

def test_one_ecu_per_application():
    _application()
    implements(network = _network(), ecu = "Bcm", buses = {"Body": "CAN0"})
    assert_fails(check, "implements() called more than once: an Application implements one ECU")

def test_the_ecu_is_in_the_network():
    _application(ecu = "Gateway")
    assert_fails(check, "implements: unknown ECU `Gateway`")

def test_buses_map_to_target_controllers():
    _application(buses = {"Body": "CAN7"})
    assert_fails(check, "implements: bus `Body`: `CAN7` is not a CAN controller of the Target (CAN0)")

def test_every_bus_the_ecu_uses_is_connected():
    _application(buses = {})
    assert_fails(check, "implements: `Door` sends frame `DoorStatus` on bus `Body`, which is not in buses")

def test_receive_needs_a_received_signal():
    _application()
    receive(signal = "DoorOpen", notify = "Door_Echo")
    assert_fails(check, "receive: `Door` is not a receiver of signal `DoorOpen`")

def test_timeout_settings_need_a_timeout():
    _application()
    receive(signal = "Lock", on_timeout = "init")
    assert_fails(check, "receive `Lock`: timeout_notify and on_timeout need timeout_ms")

def test_notify_is_a_c_function():
    _application()
    receive(signal = "Lock", notify = "lock changed")
    assert_fails(check, "receive: notify `lock changed` is not a C function name")

def test_controllers_belong_to_the_target_description():
    can_controller(name = "CAN0", id = 0, transmit_object = 1, receive_object = 1)
    assert_fails(check, "can_controller `CAN0`: transmit_object and receive_object must be different, non-negative handles")

