# SPDX-License-Identifier: Apache-2.0
# Target Domain: where its errors point, the line of the declaration at fault.

def test_a_second_controller_with_the_same_id_points_at_it():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 0, transmit_object = 2, receive_object = 3)  # line 6
    assert_fails(validate, "can_controller `CAN1`: id 0 already used by `CAN0` (at ")
    assert_fails(validate, "test_locations.star:6:")

def test_a_second_target_points_at_it():
    args = dict(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15)
    target(**args)
    target(**args)  # line 13
    assert_fails(validate, "target() called more than once")
    assert_fails(validate, "test_locations.star:13:")

# An error points at the innermost line of the test file that declared the object:
# each target() below is written out on the line the test names.

def test_a_target_in_a_config_source_points_at_it():
    config_source(lambda: target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15))  # line 21
    assert_fails(validate, "target() belongs in the Target Description, not in a Config Source")
    assert_fails(validate, "test_locations.star:21:")

def test_a_timer_clock_points_at_its_target():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 0, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15)  # line 26
    assert_fails(validate, "system_timer_clock_hz must be positive, got 0")
    assert_fails(validate, "test_locations.star:26:")

def test_a_timer_range_points_at_its_target():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 0, isr_priority_max = 15)  # line 31
    assert_fails(validate, "system_timer_cycles_max must be positive, got 0")
    assert_fails(validate, "test_locations.star:31:")

def test_isr_priority_max_points_at_its_target():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 0)  # line 36
    assert_fails(validate, "isr_priority_max must be at least 1, got 0")
    assert_fails(validate, "test_locations.star:36:")

def test_the_timer_isr_priority_points_at_its_target():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 16, system_timer_cycles_max = 16, isr_priority_max = 15)  # line 41
    assert_fails(validate, "system_timer_isr_priority must be 1 to 15 (isr_priority_max), got 16")
    assert_fails(validate, "test_locations.star:41:")

def test_a_controller_name_points_at_its_controller():
    can_controller(name = "CAN 0", id = 0, transmit_object = 0, receive_object = 1)  # line 46
    assert_fails(validate, "can_controller `CAN 0`: the name must be a C identifier")
    assert_fails(validate, "test_locations.star:46:")

def test_a_second_controller_of_the_same_name_points_at_it():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN0", id = 1, transmit_object = 2, receive_object = 3)  # line 52
    assert_fails(validate, "can_controller `CAN0` already declared (at ")
    assert_fails(validate, "test_locations.star:52:")

def test_a_controller_id_points_at_its_controller():
    can_controller(name = "CAN0", id = 256, transmit_object = 0, receive_object = 1)  # line 57
    assert_fails(validate, "can_controller `CAN0`: id must be 0 to 255")
    assert_fails(validate, "test_locations.star:57:")

def test_a_shared_handle_points_at_its_controller():
    can_controller(name = "CAN0", id = 0, transmit_object = 1, receive_object = 1)  # line 62
    assert_fails(validate, "can_controller `CAN0`: transmit_object and receive_object must be different handles")
    assert_fails(validate, "test_locations.star:62:")

def test_a_handle_out_of_range_points_at_its_controller():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 65535)  # line 67
    assert_fails(validate, "can_controller `CAN0`: receive_object must be 0 to 65534 (Can_HwHandleType), got 65535")
    assert_fails(validate, "test_locations.star:67:")

def test_a_handle_already_used_points_at_the_second_controller():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 1, transmit_object = 2, receive_object = 1)  # line 73
    assert_fails(validate, "can_controller `CAN1`: hardware object 1 already used by `CAN0` (at ")
    assert_fails(validate, "test_locations.star:73:")

def test_interrupts_given_in_part_point_at_their_controller():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0")  # line 78
    assert_fails(validate, "can_controller `CAN0`: tx_irq and isr_priority go together, and rx_irq needs them")
    assert_fails(validate, "test_locations.star:78:")

def test_a_low_controller_isr_priority_points_at_its_controller():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0", tx_irq = "TX0", isr_priority = 0)  # line 83
    assert_fails(validate, "can_controller `CAN0`: isr_priority must be at least 1")
    assert_fails(validate, "test_locations.star:83:")

def test_a_high_controller_isr_priority_points_at_its_controller():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15)
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0", tx_irq = "TX0", isr_priority = 16)  # line 89
    assert_fails(validate, "can_controller `CAN0`: isr_priority must be at most 15 (isr_priority_max), got 16")
    assert_fails(validate, "test_locations.star:89:")

def test_a_step_timer_given_in_part_points_at_its_target():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15, step_timer_irq = "STEP")  # line 94
    assert_fails(validate, "step_timer_irq and step_timer_isr_priority go together")
    assert_fails(validate, "test_locations.star:94:")

def test_a_low_step_timer_isr_priority_points_at_its_target():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15, step_timer_irq = "STEP", step_timer_isr_priority = 0)  # line 99
    assert_fails(validate, "step_timer_isr_priority must be 1 to 15 (isr_priority_max), got 0")
    assert_fails(validate, "test_locations.star:99:")

def test_a_high_step_timer_isr_priority_points_at_its_target():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15, step_timer_irq = "STEP", step_timer_isr_priority = 16)  # line 104
    assert_fails(validate, "step_timer_isr_priority must be 1 to 15 (isr_priority_max), got 16")
    assert_fails(validate, "test_locations.star:104:")
