# SPDX-License-Identifier: Apache-2.0
# Communication Domain: where its errors point. An object implements() declares
# (a PDU, a Signal) points at the implements() line; a receive() or a
# communication() at its own; a check of network.star at the network file's line.

load("../network.star", "bus", "frame", "network", "receiver", "signal")

def _network(period_ms = 100):
    lock = signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"])
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = period_ms),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", length = 1, send = "on_change", signals = [lock]),
    ])

def _controller():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)

def test_an_error_of_a_pdu_points_at_implements():
    _controller()
    implements(network = _network(period_ms = 15), ecu = "Door", buses = {"Body": "CAN0"})  # line 20
    assert_fails(validate, "pdu `Status`: period_ms (15 ms) is not a multiple")
    assert_fails(validate, "test_locations.star:20:")

def test_an_error_of_a_receive_points_at_it():
    _controller()
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "Nope")  # line 27
    assert_fails(validate, "receive: unknown signal `Nope`")
    assert_fails(validate, "test_locations.star:27:")

def test_communication_twice_points_at_the_second():
    communication(main_period_ms = 10)
    communication(main_period_ms = 20)  # line 33
    assert_fails(validate, "communication() called more than once")
    assert_fails(validate, "test_locations.star:33:")

def test_a_role_on_a_bus_without_a_controller_points_at_implements():
    _controller()
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN9"})  # line 39
    assert_fails(validate, "implements: bus `Body`: `CAN9` is not a CAN controller of the Target (CAN0)")
    assert_fails(validate, "test_locations.star:39:")

def test_a_check_of_network_star_points_at_the_network_file():
    assert_fails(lambda: frame(name = "F", bus = "Body", id = 0x300, sender = "Bcm", length = 9, period_ms = 10), "test_locations.star:44, in ")  # line 44

def _timed():
    lock = signal(name = "Lock", start_bit = 0, bits = 2, receivers = {"Door": receiver(timeout_ms = 100)})
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 100),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", length = 1, send = "on_change", signals = [lock]),
    ])

def test_a_second_implements_points_at_it():
    _controller()
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})
    implements(network = _network(), ecu = "Bcm", buses = {"Body": "CAN0"})  # line 56
    assert_fails(validate, "implements() called more than once: an Application implements one ECU")
    assert_fails(validate, "test_locations.star:56:")

def test_a_main_period_points_at_its_communication():
    communication(main_period_ms = 0)  # line 61
    assert_fails(validate, "main_period_ms must be positive, got 0")
    assert_fails(validate, "test_locations.star:61:")

def test_an_unknown_ecu_points_at_implements():
    _controller()
    implements(network = _network(), ecu = "Gateway", buses = {"Body": "CAN0"})  # line 67
    assert_fails(validate, "implements: unknown ECU `Gateway`")
    assert_fails(validate, "test_locations.star:67:")

def test_an_unknown_bus_points_at_implements():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 1, transmit_object = 2, receive_object = 3)
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0", "Chassis": "CAN1"})  # line 74
    assert_fails(validate, "implements: unknown bus `Chassis`")
    assert_fails(validate, "test_locations.star:74:")

def test_two_buses_on_one_controller_point_at_implements():
    _controller()
    net = network(language = 1, contributor = "oem", buses = [bus(name = "Body"), bus(name = "Chassis")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 100),
    ])
    implements(network = net, ecu = "Door", buses = {"Body": "CAN0", "Chassis": "CAN0"})  # line 83
    assert_fails(validate, "implements: buses `Body` and `Chassis` are both on CAN controller `CAN0`")
    assert_fails(validate, "test_locations.star:83:")

def test_a_frame_on_a_bus_not_connected_points_at_implements():
    _controller()
    implements(network = _network(), ecu = "Door", buses = {})  # line 89
    assert_fails(validate, "implements: `Door` sends frame `Status` on bus `Body`, which is not in buses")
    assert_fails(validate, "test_locations.star:89:")

def test_a_second_receive_of_a_signal_points_at_it():
    _controller()
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "Lock")
    receive(signal = "Lock", notify = "Door_Lock")  # line 97
    assert_fails(validate, "receive: signal `Lock` already described (at ")
    assert_fails(validate, "test_locations.star:97:")

def test_a_receive_of_a_signal_not_received_points_at_it():
    _controller()
    implements(network = _network(), ecu = "Bcm", buses = {"Body": "CAN0"})
    receive(signal = "Lock")  # line 104
    assert_fails(validate, "receive: `Bcm` is not a receiver of signal `Lock`")
    assert_fails(validate, "test_locations.star:104:")

def test_a_notify_that_is_no_c_function_points_at_its_receive():
    _controller()
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "Lock", notify = "lock changed")  # line 111
    assert_fails(validate, "receive: notify `lock changed` is not a C function name")
    assert_fails(validate, "test_locations.star:111:")

def test_a_timeout_setting_without_a_timeout_points_at_its_receive():
    _controller()
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "Lock", on_timeout = "init")  # line 118
    assert_fails(validate, "receive `Lock`: timeout_notify and on_timeout need a timeout")
    assert_fails(validate, "test_locations.star:118:")

def test_an_unknown_on_timeout_points_at_its_receive():
    _controller()
    implements(network = _timed(), ecu = "Door", buses = {"Body": "CAN0"})
    receive(signal = "Lock", on_timeout = "zero")  # line 125
    assert_fails(validate, "receive `Lock`: unknown on_timeout `zero` (use keep, init)")
    assert_fails(validate, "test_locations.star:125:")
