/* SPDX-License-Identifier: Apache-2.0 */
/*
 * mps2-an386 startup: boot vector table, reset handler, default exception handlers.
 *
 * The boot table only needs to get us to main(). The OS Port builds its own
 * vector table in RAM during StartOS() and points VTOR at it; it reads the
 * initial stack pointer from this table and expects the handlers below to exist.
 */
#include "Target.h"

extern uint32 __data_load__;
extern uint32 __data_start__;
extern uint32 __data_end__;
extern uint32 __bss_start__;
extern uint32 __bss_end__;
extern uint32 __StackTop;

extern int main(void);

void Reset_Handler(void);
void NMI_Handler(void);
void HardFault_Handler(void);
void MemManage_Handler(void);
void BusFault_Handler(void);
void UsageFault_Handler(void);
void SVC_Handler(void);
void DebugMon_Handler(void);
void PendSV_Handler(void);
void SysTick_Handler(void);

/* Unexpected exception before or outside the OS: says which on the console and
 * ends the run with status 2, so a Module Test fails at once instead of at its
 * timeout. It uses no initialized data (it may run before .data and .bss are set
 * up). A debugger can still stop here: break on Target_DefaultHandler. */
static void Target_DefaultHandler(void)
{
    uint32 ipsr;
    __asm__ volatile("mrs %0, ipsr" : "=r"(ipsr));
    char text[] = "unexpected exception 0x000\n";
    for (uint32 i = 0u; i < 3u; i++)
    {
        uint32 digit  = (ipsr >> (4u * (2u - i))) & 0xFu;
        text[23u + i] = (char)((digit < 10u) ? ('0' + digit) : ('a' + digit - 10u));
    }
    Target_ConsoleWrite(text);
    Target_Exit(2u);
}

void NMI_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void HardFault_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void MemManage_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void BusFault_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void UsageFault_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void SVC_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void DebugMon_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void PendSV_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));
void SysTick_Handler(void) __attribute__((weak, alias("Target_DefaultHandler")));

typedef void (*Target_VectorType)(void);

__attribute__((section(".isr_vector"), used)) static const Target_VectorType Target_BootVectors[16] = {
    (Target_VectorType)&__StackTop,
    &Reset_Handler,
    &NMI_Handler,
    &HardFault_Handler,
    &MemManage_Handler,
    &BusFault_Handler,
    &UsageFault_Handler,
    NULL_PTR,
    NULL_PTR,
    NULL_PTR,
    NULL_PTR,
    &SVC_Handler,
    &DebugMon_Handler,
    NULL_PTR,
    &PendSV_Handler,
    &SysTick_Handler,
};

void Reset_Handler(void)
{
    const uint32* src = &__data_load__;
    uint32*       dst = &__data_start__;

    while (dst < &__data_end__)
    {
        *dst = *src;
        dst++;
        src++;
    }
    for (dst = &__bss_start__; dst < &__bss_end__; dst++)
    {
        *dst = 0U;
    }

    (void)main();
    for (;;)
    {
    }
}
