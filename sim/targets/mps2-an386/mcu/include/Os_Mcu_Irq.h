/* SPDX-License-Identifier: Apache-2.0 */
/* MCU Layer — mps2-an386: interrupt source numbers (exception numbers, as the Port uses them). */
#ifndef OS_MCU_IRQ_H
#define OS_MCU_IRQ_H

#include "Std_Types.h"

#define OS_IRQ_ID_OFFSET (16U)

/* CMSDK peripherals on QEMU mps2-an385/an386 (see QEMU hw/arm/mps2.c). */
#define OS_ISR_UART0_RX_ADDR (OS_IRQ_ID_OFFSET + 0U)
#define OS_ISR_UART0_TX_ADDR (OS_IRQ_ID_OFFSET + 1U)
#define OS_ISR_UART1_RX_ADDR (OS_IRQ_ID_OFFSET + 2U)
#define OS_ISR_UART1_TX_ADDR (OS_IRQ_ID_OFFSET + 3U)
#define OS_ISR_UART2_RX_ADDR (OS_IRQ_ID_OFFSET + 4U)
#define OS_ISR_UART2_TX_ADDR (OS_IRQ_ID_OFFSET + 5U)
#define OS_ISR_TIMER0_ADDR   (OS_IRQ_ID_OFFSET + 8U)
#define OS_ISR_TIMER1_ADDR   (OS_IRQ_ID_OFFSET + 9U)

#endif /* OS_MCU_IRQ_H */
