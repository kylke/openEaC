# SPDX-License-Identifier: Apache-2.0
# Target Description of QEMU mps2-an386 (Cortex-M4, single core): facts every
# Config built for this Target needs (see adr/0003).

target(
    system_timer_irq = "OS_ISR_SysTick_IRQn",  # Cortex-M SysTick exception
    system_timer_clock_hz = 25000000,  # mps2 SYSCLK
    system_timer_isr_priority = 2,  # logical: 1 lowest
    fpu = False,  # C code is built soft-float
)

# The simulated CAN bus (mcal/CanSim, Can.h): one controller. Its far end is the
# Scenario, or a Bus Channel on CMSDK UART1 for an ECU Application (adr/0008), which
# runs in the UART's interrupts, above the system timer.
can_controller(
    name = "CAN0",
    id = 0,
    transmit_object = 0,
    receive_object = 1,
    rx_irq = "OS_ISR_UART1_RX_ADDR",
    tx_irq = "OS_ISR_UART1_TX_ADDR",
    isr_priority = 3,
)
