# SPDX-License-Identifier: Apache-2.0
# Communication Domain: the Network Description and the Application's role in it.

def _network():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    bus(name = "Body")
    ecu(name = "Door")
    ecu(name = "Bcm")
    frame(name = "DoorStatus", bus = "Body", id = 0x120, sender = "Door", send = "periodic", period_ms = 100)
    signal(name = "DoorOpen", frame = "DoorStatus", start_bit = 0, bits = 1, receivers = ["Bcm"])
    signal(name = "DoorAngle", frame = "DoorStatus", start_bit = 16, bits = 12, byte_order = "big", receivers = ["Bcm"])
    frame(name = "BcmCommand", bus = "Body", id = 0x200, sender = "Bcm", length = 2, send = "on_change")
    signal(name = "Lock", frame = "BcmCommand", start_bit = 0, bits = 2, receivers = ["Door"])

def test_valid_network_and_role_pass():
    _network()
    implements(ecu = "Door", buses = {"Body": "CAN0"})
    communication(main_period_ms = 10)
    receive(signal = "Lock", notify = "Door_LockChanged", timeout_ms = 500, timeout_notify = "Door_LockLost", on_timeout = "init")
    check()

def test_names_are_unique_per_kind():
    _network()
    frame(name = "DoorStatus", bus = "Body", id = 0x121, sender = "Door", period_ms = 10)
    assert_fails(check, "frame `DoorStatus` already declared (at ")

def test_frame_ids_are_unique_on_a_bus():
    _network()
    frame(name = "Other", bus = "Body", id = 0x120, sender = "Bcm", period_ms = 10)
    assert_fails(check, "frame `Other`: id 0x120 already used on bus `Body` by `DoorStatus`")

def test_extended_ids_are_not_supported_yet():
    _network()
    frame(name = "Ext", bus = "Body", id = 0x800, sender = "Bcm", period_ms = 10)
    assert_fails(check, "frame `Ext`: id 0x800 is not an 11-bit CAN id (extended ids are not supported yet)")

def test_periodic_frames_need_a_period():
    _network()
    frame(name = "NoPeriod", bus = "Body", id = 0x300, sender = "Bcm", send = "mixed")
    assert_fails(check, "frame `NoPeriod`: a mixed frame needs period_ms")

def test_on_change_frames_have_no_period():
    _network()
    frame(name = "Event", bus = "Body", id = 0x300, sender = "Bcm", send = "on_change", period_ms = 10)
    assert_fails(check, "frame `Event`: period_ms is only for periodic and mixed frames")

def test_periods_are_multiples_of_the_main_function_period():
    _network()
    communication(main_period_ms = 30)
    assert_fails(check, "frame `DoorStatus`: period_ms (100 ms) is not a multiple of the main function period (30 ms, communication())")

def test_signals_fit_in_their_frame():
    _network()
    signal(name = "Wide", frame = "BcmCommand", start_bit = 8, bits = 9)
    assert_fails(check, "signal `Wide`: does not fit in the 2 bytes of frame `BcmCommand`")

def test_big_endian_signals_grow_towards_the_first_byte():
    _network()
    # LSB at byte 0, bit 4: 12 bits need byte -1.
    signal(name = "Early", frame = "BcmCommand", start_bit = 4, bits = 12, byte_order = "big")
    assert_fails(check, "signal `Early`: does not fit in the 2 bytes of frame `BcmCommand`")

def test_signals_do_not_overlap():
    _network()
    # DoorAngle (big endian, LSB at byte 2 bit 0) covers byte 2 and bits 0..3 of byte 1.
    signal(name = "Clash", frame = "DoorStatus", start_bit = 11, bits = 1)
    assert_fails(check, "signal `Clash`: overlaps signal `DoorAngle` in frame `DoorStatus`")

def test_init_fits_in_the_signal():
    _network()
    signal(name = "Small", frame = "BcmCommand", start_bit = 8, bits = 3, signed = True, init = 4)
    assert_fails(check, "signal `Small`: init 4 does not fit in 3 signed bits")

def test_the_sender_does_not_receive_its_frame():
    _network()
    signal(name = "Echo", frame = "BcmCommand", start_bit = 8, bits = 1, receivers = ["Bcm"])
    assert_fails(check, "signal `Echo`: `Bcm` sends frame `BcmCommand`, it cannot also receive it")

def test_one_ecu_per_application():
    _network()
    implements(ecu = "Door", buses = {"Body": "CAN0"})
    implements(ecu = "Bcm", buses = {"Body": "CAN0"})
    assert_fails(check, "implements() called more than once: an Application implements one ECU")

def test_buses_map_to_target_controllers():
    _network()
    implements(ecu = "Door", buses = {"Body": "CAN7"})
    assert_fails(check, "implements: bus `Body`: `CAN7` is not a CAN controller of the Target (CAN0)")

def test_every_bus_the_ecu_uses_is_connected():
    _network()
    implements(ecu = "Door", buses = {})
    assert_fails(check, "implements: `Door` sends frame `DoorStatus` on bus `Body`, which is not in buses")

def test_receive_needs_a_received_signal():
    _network()
    implements(ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "DoorOpen", notify = "Door_Echo")
    assert_fails(check, "receive: `Door` is not a receiver of signal `DoorOpen`")

def test_timeout_settings_need_a_timeout():
    _network()
    implements(ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "Lock", on_timeout = "init")
    assert_fails(check, "receive `Lock`: timeout_notify and on_timeout need timeout_ms")

def test_notify_is_a_c_function():
    _network()
    implements(ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "Lock", notify = "lock changed")
    assert_fails(check, "receive: notify `lock changed` is not a C function name")

def test_controllers_belong_to_the_target_description():
    can_controller(name = "CAN0", id = 0, transmit_object = 1, receive_object = 1)
    assert_fails(check, "can_controller `CAN0`: transmit_object and receive_object must be different, non-negative handles")
