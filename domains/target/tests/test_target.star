# SPDX-License-Identifier: Apache-2.0
# Target Domain.

def _target(**overrides):
    args = dict(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16777216, isr_priority_max = 15)
    args.update(overrides)
    target(**args)

def test_one_target_passes():
    _target()
    validate()

def test_target_is_declared_once():
    _target()
    _target()
    assert_fails(validate, "target() called more than once")

def test_clock_must_be_positive():
    _target(system_timer_clock_hz = 0)
    assert_fails(validate, "system_timer_clock_hz must be positive")

def test_timer_isr_priority_is_at_least_1():
    _target(system_timer_isr_priority = 0)
    assert_fails(validate, "system_timer_isr_priority must be 1 to 15 (isr_priority_max), got 0")

def test_target_facts_belong_to_the_target_description():
    config_source(_target)
    config_source(lambda: can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1))
    assert_fails(validate, "target() belongs in the Target Description, not in a Config Source")
    assert_fails(validate, "can_controller() belongs in the Target Description, not in a Config Source")

def test_transmit_and_receive_objects_differ():
    can_controller(name = "CAN0", id = 0, transmit_object = 1, receive_object = 1)
    assert_fails(validate, "can_controller `CAN0`: transmit_object and receive_object must be different handles")

def test_controller_names_are_c_identifiers():
    can_controller(name = "CAN 0", id = 0, transmit_object = 0, receive_object = 1)
    assert_fails(validate, "can_controller `CAN 0`: the name must be a C identifier")

def test_controller_names_are_unique():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)  # line 41
    can_controller(name = "CAN0", id = 1, transmit_object = 2, receive_object = 3)
    assert_fails(validate, "can_controller `CAN0` already declared (at ")
    assert_fails(validate, "test_target.star:41:")  # the first declaration, named by "(at"

def test_controller_interrupts_go_together():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0")
    assert_fails(validate, "can_controller `CAN0`: tx_irq and isr_priority go together, and rx_irq needs them")

def test_controller_ids_are_unique():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 0, transmit_object = 2, receive_object = 3)
    assert_fails(validate, "can_controller `CAN1`: id 0 already used by `CAN0` (at ")

def test_hardware_objects_are_unique_across_controllers():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 1, transmit_object = 2, receive_object = 1)
    assert_fails(validate, "can_controller `CAN1`: hardware object 1 already used by `CAN0` (at ")

def test_two_controllers_with_their_own_ids_and_objects_pass():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1)
    can_controller(name = "CAN1", id = 1, transmit_object = 2, receive_object = 3)
    validate()

# Upper limits.

def test_timer_isr_priority_is_at_most_isr_priority_max():
    _target(system_timer_isr_priority = 16)
    assert_fails(validate, "system_timer_isr_priority must be 1 to 15 (isr_priority_max), got 16")

def test_timer_isr_priority_can_be_isr_priority_max():
    _target(system_timer_isr_priority = 15)
    validate()

def test_isr_priority_max_is_at_least_1():
    _target(isr_priority_max = 0, system_timer_isr_priority = 1)
    assert_fails(validate, "isr_priority_max must be at least 1, got 0")

def test_timer_cycles_max_is_positive():
    _target(system_timer_cycles_max = 0)
    assert_fails(validate, "system_timer_cycles_max must be positive, got 0")

def test_controller_isr_priority_is_at_most_isr_priority_max():
    _target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0", tx_irq = "TX0", isr_priority = 16)
    assert_fails(validate, "can_controller `CAN0`: isr_priority must be at most 15 (isr_priority_max), got 16")

def test_controller_isr_priority_can_be_isr_priority_max():
    _target()
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0", tx_irq = "TX0", isr_priority = 15)
    validate()

def test_controller_id_is_at_most_255():
    can_controller(name = "CAN0", id = 256, transmit_object = 0, receive_object = 1)
    assert_fails(validate, "can_controller `CAN0`: id must be 0 to 255")

def test_hardware_objects_fit_can_hw_handle_type():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 65535)
    assert_fails(validate, "can_controller `CAN0`: receive_object must be 0 to 65534 (Can_HwHandleType), got 65535")

def test_hardware_objects_are_not_negative():
    can_controller(name = "CAN0", id = 0, transmit_object = -1, receive_object = 1)
    assert_fails(validate, "can_controller `CAN0`: transmit_object must be 0 to 65534 (Can_HwHandleType), got -1")

def test_the_last_hardware_object_passes():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 65534)
    validate()

def test_controller_isr_priority_is_at_least_1():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0", tx_irq = "TX0", isr_priority = 0)
    assert_fails(validate, "can_controller `CAN0`: isr_priority must be at least 1")

def test_a_controller_that_receives_in_the_step_timers_interrupt():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15, step_timer_irq = "STEP", step_timer_isr_priority = 3)
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, tx_irq = "TX0", isr_priority = 3)
    validate()

def test_a_controller_without_rx_irq_needs_a_step_timer():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 2, system_timer_cycles_max = 16, isr_priority_max = 15)
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, tx_irq = "TX0", isr_priority = 3)
    assert_fails(validate, "can_controller `CAN0`: without rx_irq, it receives in the step timer's interrupt, and target() has no step_timer_irq")

def test_a_controller_with_a_priority_needs_an_interrupt():
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, isr_priority = 3)
    assert_fails(validate, "can_controller `CAN0`: tx_irq and isr_priority go together, and rx_irq needs them")
