# SPDX-License-Identifier: Apache-2.0
# Target Domain.

def _target(**overrides):
    args = dict(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2)
    args.update(overrides)
    target(**args)

def test_one_target_passes():
    _target()
    check()

def test_target_is_declared_once():
    _target()
    _target()
    assert_fails(check, "target() called more than once")

def test_clock_must_be_positive():
    _target(system_timer_clock_hz = 0)
    assert_fails(check, "system_timer_clock_hz must be positive")

def test_timer_isr_priority_is_at_least_1():
    _target(system_timer_isr_priority = 0)
    assert_fails(check, "system_timer_isr_priority must be at least 1")

def test_controller_names_are_c_identifiers():
    can_controller(name = "CAN 0", id = 0, transmit_object = 0, receive_object = 1)
    assert_fails(check, "can_controller `CAN 0`: the name must be a C identifier")

def test_controller_interrupts_go_together():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0")
    assert_fails(check, "can_controller `CAN0`: rx_irq, tx_irq and isr_priority go together")

def test_controller_ids_are_unique():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 0, transmit_object = 2, receive_object = 3)
    assert_fails(check, "can_controller `CAN1`: id 0 already used by `CAN0` (at ")

def test_hardware_objects_are_unique_across_controllers():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 1, transmit_object = 2, receive_object = 1)
    assert_fails(check, "can_controller `CAN1`: hardware object 1 already used by `CAN0` (at ")

def test_two_controllers_with_their_own_ids_and_objects_pass():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 1, transmit_object = 2, receive_object = 3)
    check()
