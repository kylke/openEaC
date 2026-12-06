# SPDX-License-Identifier: Apache-2.0
# Communication Domain: where its errors point. An object implements() declares
# (a PDU, a Signal) points at the implements() line; a receive() or a
# communication() at its own; a check of network.star at the network file's line.

load("../network.star", "bus", "frame", "network", "signal")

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
