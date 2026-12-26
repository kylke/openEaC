# SPDX-License-Identifier: Apache-2.0
# Shared by the Module Generators' tests (modules/*/generator/tests/).

def a_target(clock_hz = 25000000, fpu = False, **kwargs):
    """Declares a Target: every Application has the Os Module, whose Rules need the
    Target's system timer."""
    target(system_timer_irq = "IRQ", system_timer_clock_hz = clock_hz, system_timer_isr_priority = 2, system_timer_cycles_max = 16777216, isr_priority_max = 15, fpu = fpu, **kwargs)
