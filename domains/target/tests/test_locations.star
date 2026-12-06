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
