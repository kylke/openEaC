/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Ending the run through Arm semihosting (QEMU: -semihosting-config enable=on).
 * SYS_EXIT_EXTENDED carries the exit status to the emulator's process exit code.
 */
#include "Target.h"

#define TARGET_SEMIHOST_SYS_EXIT_EXTENDED    (0x20UL)
#define TARGET_SEMIHOST_ADP_STOPPED_APP_EXIT (0x20026UL)

void Target_Exit(uint32 status)
{
    volatile uint32 block[2]          = {TARGET_SEMIHOST_ADP_STOPPED_APP_EXIT, status};
    register uint32 op __asm__("r0")  = TARGET_SEMIHOST_SYS_EXIT_EXTENDED;
    register uint32 arg __asm__("r1") = (uint32)&block[0];

    __asm__ volatile("bkpt 0xAB" : : "r"(op), "r"(arg) : "memory");

    /* Not reached under an emulator with semihosting; spin otherwise. */
    for (;;)
    {
    }
}
