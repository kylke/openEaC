# SPDX-License-Identifier: Apache-2.0
# Target Description of QEMU mps2-an386 (Cortex-M4, single core): facts every
# Config built for this Target needs (see adr/0003).

target(
    system_timer_irq = "OS_ISR_SysTick_IRQn",  # Cortex-M SysTick exception
    system_timer_clock_hz = 25000000,  # mps2 SYSCLK
    system_timer_isr_priority = 2,  # logical: 1 lowest
    system_timer_cycles_max = 16777216,  # SysTick: 24-bit reload register, 2^24 cycles
    # 2^OS_MCU_NVIC_PRIO_BITS - 1 (mcu/include/Os_Mcu_Config.h; Os_Mcu_Core.c checks it):
    # the Port masks category-2 ISRs with BASEPRI, which cannot mask the top level.
    isr_priority_max = 15,
    fpu = False,  # C code is built soft-float
    # CMSDK TIMER0 ends a Step of Simulation time (adr/0013, mcal/README.md), at the
    # CAN controller's priority: the driver's interrupts never interrupt each other.
    step_timer_irq = "OS_ISR_TIMER0_ADDR",
    step_timer_isr_priority = 3,
)

# The simulated CAN controller (mcal/CanSim, Can.h): one controller, its bus outside
# the emulator (adr/0013). It transmits in the interrupt of CMSDK UART1, which
# nothing else uses, and receives in the step timer's: both above the system timer.
# The driver takes its id, its hardware objects and the clock from here
# (Target_Numbers.h, written by target.cmake).
can_controller(
    name = "CAN0",
    id = 0,
    transmit_object = 0,
    receive_object = 1,
    tx_irq = "OS_ISR_UART1_TX_ADDR",
    isr_priority = 3,
)
