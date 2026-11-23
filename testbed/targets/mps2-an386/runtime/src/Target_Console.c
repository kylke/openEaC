/* SPDX-License-Identifier: Apache-2.0 */
/* mps2-an386 console on CMSDK APB UART0 (QEMU: -serial / -nographic stdio). */
#include "Target.h"

#define TARGET_UART0_BASE     (0x40004000UL)
#define TARGET_UART_DATA      (*(volatile uint32*)(TARGET_UART0_BASE + 0x00UL))
#define TARGET_UART_STATE     (*(volatile uint32*)(TARGET_UART0_BASE + 0x04UL))
#define TARGET_UART_CTRL      (*(volatile uint32*)(TARGET_UART0_BASE + 0x08UL))
#define TARGET_UART_BAUDDIV   (*(volatile uint32*)(TARGET_UART0_BASE + 0x10UL))
#define TARGET_UART_TX_FULL   (0x1UL)
#define TARGET_UART_TX_ENABLE (0x1UL)

static void Target_ConsolePut(char c)
{
    while ((TARGET_UART_STATE & TARGET_UART_TX_FULL) != 0UL)
    {
    }
    TARGET_UART_DATA = (uint32)(uint8)c;
}

void Target_ConsoleWrite(const char* text)
{
    /* Set up at every call: no state, so it also works before .data and .bss are
     * initialized (Target_DefaultHandler). */
    TARGET_UART_BAUDDIV = 16UL;
    TARGET_UART_CTRL    = TARGET_UART_TX_ENABLE;
    while (*text != '\0')
    {
        if (*text == '\n')
        {
            Target_ConsolePut('\r');
        }
        Target_ConsolePut(*text);
        text++;
    }
}
