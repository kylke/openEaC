# SPDX-License-Identifier: Apache-2.0
# Target Domain: the values at each limit of its Rules are accepted (the values
# beyond them are refused in test_target.star).

def test_the_lowest_accepted_values_pass():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1, system_timer_isr_priority = 1, system_timer_cycles_max = 1, isr_priority_max = 1, step_timer_irq = "STEP", step_timer_isr_priority = 1)
    can_controller(name = "CAN0", id = 0, transmit_object = 0, receive_object = 1, rx_irq = "RX0", tx_irq = "TX0", isr_priority = 1)
    validate()

def test_the_highest_accepted_values_pass():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 1000, system_timer_isr_priority = 15, system_timer_cycles_max = 16777216, isr_priority_max = 15, step_timer_irq = "STEP", step_timer_isr_priority = 15)
    can_controller(name = "CAN255", id = 255, transmit_object = 65533, receive_object = 65534, rx_irq = "RX0", tx_irq = "TX0", isr_priority = 15)
    validate()
