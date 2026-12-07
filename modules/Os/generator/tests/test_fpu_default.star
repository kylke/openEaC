# SPDX-License-Identifier: Apache-2.0
# Os Module Generator: a Target Description that does not say whether C code
# uses the FPU declares a soft-float Target (target(fpu = False) by default),
# so the OS saves no FPU context.

def test_a_target_without_fpu_has_no_fpu_context():
    target(system_timer_irq = "IRQ", system_timer_clock_hz = 25000000, system_timer_isr_priority = 2, system_timer_cycles_max = 16777216, isr_priority_max = 15)
    assert_eq(generate("Os")["Os_Cfg.h"][1]["fpu"], False)
