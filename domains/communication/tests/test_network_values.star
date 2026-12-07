# SPDX-License-Identifier: Apache-2.0
# Communication Domain: network.star at the limits of a Frame's id, and given an
# object of another kind where it expects a bus, a frame, a PDU or a Signal (each
# is a dict: the check must look at its fields, not only at its type).

load("../network.star", "bus", "extend", "frame", "network", "pdu", "signal")

def _signal():
    return signal(name = "Open", start_bit = 0, bits = 1, receivers = ["Bcm"])

def _frame(id = 0x120):
    return frame(name = "Status", bus = "Body", id = id, sender = "Door", period_ms = 100, signals = [_signal()])

def _network():
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [_frame()])

def test_ids_0_and_0x7ff_are_11_bit_ids():
    assert_eq(_frame(id = 0)["id"], 0)
    assert_eq(_frame(id = 0x7FF)["id"], 0x7FF)
    assert_fails(lambda: _frame(id = 0x800), "frame `Status`: id 0x800 is not an 11-bit CAN id")
    assert_fails(lambda: _frame(id = -1), "is not an 11-bit CAN id")

def test_a_pdu_with_signals_alone_is_refused():
    p = pdu(name = "StatusPdu", period_ms = 100, signals = [_signal()])
    assert_fails(lambda: frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", pdu = p, signals = [_signal()]), "frame `Status`: give either pdu or signals, send and period_ms")

def test_a_signal_must_be_a_signal():
    assert_fails(lambda: pdu(name = "StatusPdu", period_ms = 100, signals = [bus(name = "Body")]), "pdu `StatusPdu`: signals must be signal(...) values")

def test_a_pdu_must_be_a_pdu():
    assert_fails(lambda: frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", pdu = _signal()), "frame `Status`: pdu must be a pdu(...) value")

def test_buses_and_frames_must_be_buses_and_frames():
    assert_fails(lambda: network(language = 1, contributor = "oem", buses = [_signal()], ecus = [], frames = []), "network: buses must be bus(...) values")
    assert_fails(lambda: network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door"], frames = [pdu(name = "P", period_ms = 10)]), "network: frames must be frame(...) values")
    assert_fails(lambda: extend(_network(), contributor = "x", new_buses = [_frame()]), "extend: new_buses must be bus(...) values")
    assert_fails(lambda: extend(_network(), contributor = "x", new_frames = [pdu(name = "P", period_ms = 10)]), "extend: new_frames must be frame(...) values")
