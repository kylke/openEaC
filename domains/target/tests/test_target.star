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
