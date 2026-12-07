# SPDX-License-Identifier: Apache-2.0
# Communication Domain: the checks network.star makes on each object it builds
# (signal, pdu, frame, bus, conversions, network, extend), each with its message.

load("../network.star", "bus", "extend", "frame", "linear", "network", "pdu", "receiver", "refine", "signal", "values")

def _network():
    lock = signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"])
    command = frame(name = "BcmCommand", bus = "Body", id = 0x200, sender = "Bcm", length = 2, send = "on_change", signals = [lock])
    return network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [command])

def test_signal_shape_is_checked():
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 0), "signal `S`: bits must be 1 to 64, got 0")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 65), "signal `S`: bits must be 1 to 64, got 65")
    assert_fails(lambda: signal(name = "S", start_bit = -1, bits = 1), "signal `S`: start_bit must not be negative")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 1, byte_order = "motorola"), "signal `S`: unknown byte_order `motorola` (use little, big)")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 2, signed = 1), "signal `S`: signed must be True or False")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 1, signed = True), "signal `S`: a 1-bit signal cannot be signed")
    assert_fails(lambda: signal(name = "S", start_bit = "0", bits = 1), "signal `S`: start_bit must be an integer, got \"0\"")

def test_init_range_holds_at_64_bits():
    signal(name = "S64", start_bit = 0, bits = 64, signed = True, init = -9223372036854775808)
    signal(name = "U64", start_bit = 0, bits = 64, init = 18446744073709551615)
    assert_fails(lambda: signal(name = "Over", start_bit = 0, bits = 64, signed = True, init = 9223372036854775808), "signal `Over`: init 9223372036854775808 does not fit in 64 signed bits")

def test_receivers_are_names_or_receiver_values():
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 1, receivers = {"Door": 200}), "signal `S`: receivers must map each ECU to receiver(...)")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 1, receivers = "Door"), "signal `S`: receivers must be a list of ECU names or a dict ECU -> receiver(...)")

def test_conversions_are_checked():
    assert_fails(lambda: linear(factor = "x"), "linear: factor must be a number, got \"x\"")
    assert_fails(lambda: linear(unit = 3), "linear: unit must be a string")
    assert_fails(lambda: values({}), "values: give a dict of raw value -> name")
    assert_fails(lambda: values({0: ""}), "values: the name of 0 must be a non-empty string")

def test_pdus_are_checked():
    assert_fails(lambda: pdu(name = "P", send = "cyclic", period_ms = 10), "pdu `P`: unknown send `cyclic` (use periodic, on_change, mixed)")
    assert_fails(lambda: pdu(name = "P", period_ms = 0), "pdu `P`: period_ms must be positive, got 0")
    assert_fails(lambda: pdu(name = "P", period_ms = 10, signals = "Lock"), "pdu `P`: signals must be a list of signal(...) values")
    assert_fails(lambda: pdu(name = "P", period_ms = 10, signals = ["Lock"]), "pdu `P`: signals must be signal(...) values")

def test_frame_length_is_1_to_8_bytes():
    assert_fails(lambda: frame(name = "F", bus = "Body", id = 0x300, sender = "Bcm", length = 0, period_ms = 10), "frame `F`: length must be 1 to 8 bytes, got 0")
    assert_fails(lambda: frame(name = "F", bus = "Body", id = 0x300, sender = "Bcm", length = 9, period_ms = 10), "frame `F`: length must be 1 to 8 bytes, got 9")
    assert_fails(lambda: frame(name = "F", bus = "Body", id = 0x300, sender = "Bcm", pdu = "P"), "frame `F`: pdu must be a pdu(...) value")

def test_buses_and_networks_are_checked():
    assert_fails(lambda: bus(name = "Body", bitrate = 0), "bus `Body`: bitrate must be positive")
    assert_fails(lambda: bus(name = "Body", bitrate = "fast"), "bus `Body`: bitrate must be an integer, got \"fast\"")
    assert_fails(lambda: network(language = 1, contributor = "", buses = [], ecus = [], frames = []), "contributor must be a non-empty name, got \"\"")
    assert_fails(lambda: network(language = 1, contributor = "oem", buses = ["Body"], ecus = [], frames = []), "network: buses must be bus(...) values")
    assert_fails(lambda: network(language = 1, contributor = "oem", buses = [], ecus = [], frames = ["DoorStatus"]), "network: frames must be frame(...) values")

def test_extend_names_known_objects():
    assert_fails(lambda: extend(_network(), contributor = "x", buses = {"Chassis": refine(bitrate = 250000)}), "extend: unknown bus `Chassis`")
    assert_fails(lambda: extend(_network(), contributor = "x", frames = {"Nope": refine(length = 4)}), "extend: unknown frame `Nope`")
    assert_fails(lambda: extend(_network(), contributor = "x", pdus = {"Nope": refine(period_ms = 10)}), "extend: unknown pdu `Nope`")
    assert_fails(lambda: extend(_network(), contributor = "x", buses = {"Body": 250000}), "bus `Body`: give refine(...) (or receiver(...) for a receiver)")
    assert_fails(lambda: extend(_network(), contributor = "x", new_buses = ["Chassis"]), "extend: new_buses must be bus(...) values")
    assert_fails(lambda: extend(_network(), contributor = "x", new_frames = ["Extra"]), "extend: new_frames must be frame(...) values")
    assert_fails(lambda: extend(_network(), contributor = "x", ecus = ["Door"], receivers = {"Lock": 500}), "extend: receivers of `Lock` must map each ECU to receiver(...)")

def test_a_name_starts_with_a_letter_or_an_underscore():
    assert_fails(lambda: bus(name = "0Body"), "bus `0Body`: the name must be a C identifier")
    assert_fails(lambda: bus(name = ""), "bus ``: the name must be a C identifier")

def test_buses_and_ecus_are_declared_once():
    assert_fails(lambda: network(language = 1, contributor = "oem", buses = [bus(name = "Body"), bus(name = "Body")], ecus = [], frames = []), "bus `Body` already declared")
    assert_fails(lambda: network(language = 1, contributor = "oem", buses = [], ecus = ["Door", "Door"], frames = []), "ecu `Door` already declared")
    assert_fails(lambda: extend(_network(), contributor = "x", new_ecus = ["Door"]), "ecu `Door` already declared")

def test_extend_checks_its_receivers_and_its_base():
    assert_fails(lambda: extend(_network(), contributor = "x", ecus = ["Door"], receivers = {"Lock": {"Gateway": receiver(timeout_ms = 10)}}), "signal `Lock`: unknown receiver `Gateway`")
    assert_fails(lambda: extend({"contributors": ["oem"], "language": 2}, contributor = "x"), "extend: unknown language 2 (this network.star knows 1)")
