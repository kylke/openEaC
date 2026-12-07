# SPDX-License-Identifier: Apache-2.0
# Communication Domain: network.star refuses a name that is not a C identifier
# before reading its characters: empty, not a string, or starting with a digit.

load("../network.star", "bus", "frame", "network", "signal")

def test_an_empty_name_is_refused():
    assert_fails(lambda: bus(name = ""), "bus ``: the name must be a C identifier")
    assert_fails(lambda: signal(name = "", start_bit = 0, bits = 1), "signal ``: the name must be a C identifier")

def test_a_name_starting_with_a_digit_is_refused():
    assert_fails(lambda: bus(name = "1Body"), "bus `1Body`: the name must be a C identifier")
    assert_fails(lambda: frame(name = "2Status", bus = "Body", id = 0x120, sender = "Door", send = "on_change", signals = []), "frame `2Status`: the name must be a C identifier")

def test_a_name_that_is_not_a_string_is_refused():
    assert_fails(lambda: bus(name = 7), "bus `7`: the name must be a C identifier")
    assert_fails(lambda: network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = [42], frames = []), "ecu `42`: the name must be a C identifier")

def test_a_name_may_start_with_an_underscore_and_hold_digits():
    bus(name = "_Body2")
