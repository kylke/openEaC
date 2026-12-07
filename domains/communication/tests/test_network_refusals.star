# SPDX-License-Identifier: Apache-2.0
# Communication Domain: network.star refuses a field of the wrong type with its
# own message, a bus or an ECU declared twice, and what extend() refuses before
# it adds anything.

load("../network.star", "bus", "extend", "frame", "linear", "network", "receiver", "signal", "values")

def _cmd(**fields):
    lock = signal(name = "Lock", start_bit = 0, bits = 2, receivers = ["Door"])
    given = {"name": "Cmd", "bus": "Body", "id": 0x200, "sender": "Bcm", "signals": [lock], "period_ms": 50}
    given.update(fields)
    return frame(**given)

def test_numbers_of_the_wrong_type_are_refused():
    assert_fails(lambda: linear(offset = "1"), "linear: offset must be a number, got \"1\"")
    assert_fails(lambda: values({"a": "closed"}), "values: raw value must be an integer, got \"a\"")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = "8"), "signal `S`: bits must be an integer, got \"8\"")
    assert_fails(lambda: signal(name = "S", start_bit = 0, bits = 8, init = 1.5), "signal `S`: init must be an integer, got 1.5")
    assert_fails(
        lambda: signal(name = "S", start_bit = 0, bits = 1, receivers = {"Door": receiver(timeout_ms = "5")}),
        "receiver `Door`: timeout_ms must be an integer, got \"5\"",
    )
    assert_fails(lambda: _cmd(period_ms = "10"), "pdu `Cmd`: period_ms must be an integer, got \"10\"")
    assert_fails(lambda: _cmd(id = "0x200"), "frame `Cmd`: id must be an integer, got \"0x200\"")
    assert_fails(lambda: _cmd(length = 8.0), "frame `Cmd`: length must be an integer, got 8.0")

def test_a_bus_or_an_ecu_declared_twice_is_refused():
    assert_fails(
        lambda: network(language = 1, contributor = "oem", buses = [bus(name = "Body"), bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [_cmd()]),
        "bus `Body` already declared",
    )
    assert_fails(
        lambda: network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm", "Door"], frames = [_cmd()]),
        "ecu `Door` already declared",
    )

def test_extend_refuses_an_unknown_language_a_bad_contributor_and_a_bad_new_ecu():
    body = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door", "Bcm"], frames = [_cmd()])
    assert_fails(lambda: extend({"language": 2, "contributors": ["oem"]}, contributor = "x"), "extend: unknown language 2 (this network.star knows 1)")
    assert_fails(lambda: extend(body, contributor = ""), "contributor must be a non-empty name, got \"\"")
    assert_fails(lambda: extend(body, contributor = "seat-supplier", new_ecus = ["1Seat"]), "ecu `1Seat`: the name must be a C identifier")
