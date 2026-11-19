# SPDX-License-Identifier: Apache-2.0
# Target Domain: facts about the board, declared once in a Target Description (adr/0005).

def target(
        *,
        system_timer_irq: str,
        system_timer_clock_hz: int,
        system_timer_isr_priority: int,
        fpu: bool = False):
    """The board: system timer interrupt source (a Port symbol) and clock, the
    logical priority of its ISR (1 lowest), and whether C code uses the FPU."""
    declare(
        "target",
        system_timer_irq = system_timer_irq,
        system_timer_clock_hz = system_timer_clock_hz,
        system_timer_isr_priority = system_timer_isr_priority,
        fpu = fpu,
    )

def _check(objects):
    targets = objects.get("target", [])
    for t in targets:
        if t.role == "config":
            error(t, "target() belongs in the Target Description, not in a Config Source")
        if t.system_timer_clock_hz <= 0:
            error(t, "system_timer_clock_hz must be positive, got %d" % t.system_timer_clock_hz)
        if t.system_timer_isr_priority < 0:
            error(t, "system_timer_isr_priority must not be negative")
    if len(targets) > 1:
        error(targets[1], "target() called more than once")
