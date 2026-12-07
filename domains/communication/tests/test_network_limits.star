# SPDX-License-Identifier: Apache-2.0
# Communication Domain: network.star accepts each value at the limit it checks,
# and refuses the one just beyond it; a bus's bitrate defaults to 500000.

load("../network.star", "bus", "frame", "network", "receiver", "signal")

def _a_network(**frame_fields):
    lock = signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"])
    fields = {"name": "Cmd", "bus": "Body", "id": 0x200, "sender": "Bcm", "signals": [lock], "period_ms": 50}
    fields.update(frame_fields)
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [frame(**fields)])

def test_the_smallest_bitrate_timeout_and_period_are_accepted():
    bus(name = "Slow", bitrate = 1)
    assert_fails(lambda: bus(name = "Slow", bitrate = 0), "bus `Slow`: bitrate must be positive")
    signal(name = "S", start_bit = 0, bits = 1, receivers = {"Door": receiver(timeout_ms = 1)})
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 1, receivers = {"Door": receiver(timeout_ms = 0)}), "receiver `Door`: timeout_ms must be positive, got 0")
    _a_network(period_ms = 1)
    assert_fails(lambda: _a_network(period_ms = 0), "pdu `Cmd`: period_ms must be positive, got 0")

def test_both_ends_of_the_11_bit_id_range_are_accepted():
    _a_network(id = 0)
    _a_network(id = 0x7FF)
    assert_fails(lambda: _a_network(id = -1), "is not an 11-bit CAN id")
    assert_fails(lambda: _a_network(id = 0x800), "frame `Cmd`: id 0x800 is not an 11-bit CAN id")

def test_init_may_take_each_end_of_its_range():
    signal(name = "S", start_bit = 0, bits = 8, signed = True, init = 127)
    signal(name = "S", start_bit = 0, bits = 8, signed = True, init = -128)
    signal(name = "U", start_bit = 0, bits = 8, init = 255)
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 8, signed = True, init = 128), "signal `S`: init 128 does not fit in 8 signed bits")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 8, signed = True, init = -129), "signal `S`: init -129 does not fit in 8 signed bits")
    assert_fails(lambda: signal(name = "U", start_bit = 0, bits = 8, init = 256), "signal `U`: init 256 does not fit in 8 unsigned bits")

def test_a_bus_without_a_bitrate_runs_at_500_kbit_s():
    assert_eq(_a_network()["buses"][0]["bitrate"], 500000)
