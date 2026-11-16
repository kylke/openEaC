/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Stub Config — os-smoke: interrupt configuration data.
 *
 * Interrupt priorities are logical: 1 is the lowest, higher is more urgent
 * (see OS_ARCH_NVIC_CONVERT_SET_PRIO in the Port).
 */
#include "Os.h"
#include "Os_CfgData.h"
#include "Os_Core_CfgData.h"
#include "Os_Counter.h"
#include "Os_Interrupt.h"

#define OS_CFG_ISR2_STACK_WORDS  256U
#define OS_CFG_SYSTIMER_ISR_PRIO 2U

const Os_IsrCfgType Os_IsrCfg[CFG_ISR_MAX] = {
    [Os_SysTimerIsr_Core0] =
        {
            .IsrSrc       = OS_ISR_SysTick_IRQn, /* exception number */
            .IsrSrcType   = OS_ARCH_INT_CPU0,
            .HostCore     = OS_CORE_ID_0,
            .IsrCatType   = OS_ISR_CATEGORY2,
            .NestedEnable = FALSE,
        },
};

/* AllIsr, Isr1, Isr2 as [Start, End) ranges. */
const Os_IsrPropertyType Os_IsrIdRange[OS_AUTOSAR_CORES] = {
    {{0U, 1U}, {0U, 0U}, {0U, 1U}},
};

static uint32 Os_ISR2StackSysTimerCore0[OS_CFG_ISR2_STACK_WORDS] __attribute__((aligned(8)));

const Os_StackType Os_ISR2Stack[CFG_ISR_MAX] = {
    [Os_SysTimerIsr_Core0] =
        {
            .StackTop    = &Os_ISR2StackSysTimerCore0[OS_CFG_ISR2_STACK_WORDS],
            .StackBottom = &Os_ISR2StackSysTimerCore0[0],
            .GuardSize   = 0U,
        },
};

static Os_IsrType Os_SysIsrNestQueueCore0[CFG_ISR2_MAX];

Os_IsrType* const Os_SysIsrNestQueue_Inf[OS_AUTOSAR_CORES]      = {Os_SysIsrNestQueueCore0};
const uint16      Os_CfgIsrMax_Inf[OS_AUTOSAR_CORES]            = {CFG_ISR_MAX};
const uint16      Os_CfgIsr2Max_Inf[OS_AUTOSAR_CORES]           = {CFG_ISR2_MAX};
const Os_IPLType  Os_CfgIsr2ExcludeTplMax_Inf[OS_AUTOSAR_CORES] = {OS_CFG_SYSTIMER_ISR_PRIO};

/* ---- ISR bodies (generated) ---------------------------------------------- */
/* Entered from Os_Arch_DefaultIntEntry; leaves through the epilogue, never by return. */
ISR(Os_Isr_SysTimer_Core0)
{
    OS_HAL_ISR2_PROLOGUE(Os_SysTimerIsr_Core0);
    Os_IncrementHardCounter(SystemTimer_Core0);
    OS_HAL_ISR2_EPILOGUE(Os_SysTimerIsr_Core0);
}

const Os_IntInstallType Os_IntInstall[CFG_ISR_MAX] = {
    [Os_SysTimerIsr_Core0] = {.ISR = &Os_Isr_SysTimer_Core0, .IntPrio = OS_CFG_SYSTIMER_ISR_PRIO},
};
