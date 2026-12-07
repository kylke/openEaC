# SPDX-License-Identifier: Apache-2.0
# Communication Domain: receive-timeout on each side of its condition, with
# timeout_notify alone and with notify alone (the other tests set on_timeout).

load("../network.star", "bus", "frame", "network", "signal")

def _network():
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [
        frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 100, signals = [
            signal(name = "Open", start_bit = 0, bits = 1, receivers = ["Bcm"]),
        ]),
        frame(name = "Cmd", bus = "Body", id = 0x200, sender = "Bcm", length = 1, send = "on_change", signals = [
            signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"]),
        ]),
    ])

def _application():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    implements(network = _network(), ecu = "Door", buses = {"Body": "CAN0"})

def test_timeout_notify_alone_needs_a_timeout():
    _application()
    receive(signal = "Lock", timeout_notify = "Door_LockLost")
    assert_fails(validate, "receive `Lock`: timeout_notify and on_timeout need a timeout")

def test_notify_alone_needs_no_timeout():
    _application()
    receive(signal = "Lock", notify = "Door_LockChanged")
    validate()
