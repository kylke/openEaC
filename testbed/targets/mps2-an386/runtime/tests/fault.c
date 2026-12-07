/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Says whether .data and .bss were set up, then raises an exception nothing
 * expects (SVC, exception 11). fault.cmake checks how the run ends.
 */
#include "Target.h"

static volatile uint32 Fault_Initialized = 0x12345678u;
static volatile uint32 Fault_Zeroed;

int main(void)
{
    if ((Fault_Initialized == 0x12345678u) && (Fault_Zeroed == 0u))
    {
        Target_ConsoleWrite(".data and .bss set up\n");
    }
    __asm__ volatile("svc 0" : : : "memory");
    Target_ConsoleWrite("returned from SVC\n");
    Target_Exit(0u);
}
