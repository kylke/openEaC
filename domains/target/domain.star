# SPDX-License-Identifier: Apache-2.0
# Target Domain: facts about the board, declared once in a Target Description
# (adr/0005). Its Rules are in rules.star (adr/0012).

def target(
        *,
        system_timer_irq: str,
        system_timer_clock_hz: int,
        system_timer_isr_priority: int,
        system_timer_cycles_max: int,
        isr_priority_max: int,
        fpu: bool = False,
        step_timer_irq: str | None = None,
        step_timer_isr_priority: int | None = None):
    """The board: system timer interrupt source (a Port symbol) and clock, the
    logical priority of its ISR (1 lowest), and whether C code uses the FPU.
    system_timer_cycles_max: the most timer cycles one OS tick can last (the
    timer's reload register). isr_priority_max: the highest logical priority a
    category-2 ISR can have (the Port masks them all below the CPU's top level).
    step_timer_irq, step_timer_isr_priority: the interrupt of the timer that ends a
    Step of Simulation time (adr/0013), for a Target whose CAN driver speaks the
    step protocol. The Os Module then installs a category-2 ISR that calls the
    driver's Can_StepInterrupt(), in which the driver may also receive."""
    declare(
        "target",
        system_timer_irq = system_timer_irq,
        system_timer_clock_hz = system_timer_clock_hz,
        system_timer_isr_priority = system_timer_isr_priority,
        system_timer_cycles_max = system_timer_cycles_max,
        isr_priority_max = isr_priority_max,
        fpu = fpu,
        step_timer_irq = step_timer_irq,
        step_timer_isr_priority = step_timer_isr_priority,
    )

def can_controller(
        *,
        name: str,
        id: int,
        transmit_object: int,
        receive_object: int,
        rx_irq: str | None = None,
        tx_irq: str | None = None,
        isr_priority: int | None = None):
    """A CAN controller of the board, as its CAN driver numbers it: the controller
    id, the hardware object the CAN Interface transmits with (HTH) and the one it
    receives with (HRH, which accepts every frame: CanIf filters in software).
    rx_irq, tx_irq: the interrupt sources (MCU Layer symbols) of a driver that
    transmits in interrupts, at logical priority isr_priority (1 lowest): the Os
    Module then installs category-2 ISRs that call the driver's
    Can_<name>_RxInterrupt() and Can_<name>_TxInterrupt(). Without rx_irq, the
    driver receives in the step timer's interrupt."""
    declare(
        "can_controller",
        name = name,
        id = id,
        transmit_object = transmit_object,
        receive_object = receive_object,
        rx_irq = rx_irq,
        tx_irq = tx_irq,
        isr_priority = isr_priority,
    )

# Can_HwHandleType is uint16 (Integration Glue, Can_GeneralTypes.h) and CanIf
# keeps 0xFFFF for "no hardware object" (CANIF_HOHID_INVALID).
HARDWARE_OBJECT_MAX = 65534
