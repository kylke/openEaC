# SPDX-License-Identifier: Apache-2.0
# Communication Domain, Rule frames-on-buses: an ECU needs a CAN controller on
# each bus where it sends or receives a Frame, and on no other.

load("../network.star", "bus", "frame", "network", "signal")

def _network():
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body"), bus(name = "Chassis")], ecus = ["Door", "Bcm", "Abs"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 100),
        # On Chassis, between the Bcm and the Abs: nothing of the Door's.
        frame(name = "Wheel", bus = "Chassis", id = 0x300, sender = "Abs", period_ms = 10, signals = [
            signal(name = "Speed", start_bit = 0, bits = 16, receivers = ["Bcm"]),
        ]),
    ])

def test_a_bus_where_the_ecu_neither_sends_nor_receives_needs_no_controller():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})
    validate()
