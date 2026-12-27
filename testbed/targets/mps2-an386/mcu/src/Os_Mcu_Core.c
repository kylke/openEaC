/* SPDX-License-Identifier: Apache-2.0 */
/* MCU Layer — mps2-an386: core management (single core). */
#include "Std_Types.h"
#include "Os_Arch_Define.h"
#include "Os_Arch_Irq.h"
#include "Os_Arch_Timer.h"
#include "Os_Mcu_Core.h"
#include "Os_Mcu_Config.h"
#include "Os_Mcu_Timer.h"
#include "Target_Numbers.h"

#define OS_MCU_SYSTICK_RELOAD_MAX (0x00FFFFFFU) /* SYST_RVR is 24 bits */

_Static_assert(
    TARGET_ISR_PRIORITY_MAX == ((1U << OS_MCU_NVIC_PRIO_BITS) - 1U),
    "target.star: isr_priority_max is not 2^OS_MCU_NVIC_PRIO_BITS - 1");

#define OS_START_SEC_CODE
#include "Os_MemMap.h"

void Os_Hal_MultiCoreInit(Os_CoreIdType coreId)
{
    UNUSED_PARAMETER(coreId);
}

void Os_Hal_CheckCPUInformation(void)
{
    if (OS_MCU_SCB_CPUID_VALUE != OS_REG_SCB_CPUID)
    {
        for (;;)
        {
        }
    }
}

void Os_Hal_StartCore(Os_CoreIdType coreId)
{
    UNUSED_PARAMETER(coreId);
}

Os_CoreIdType Os_Hal_GetCoreID(void)
{
    return (Os_CoreIdType)OS_NUM_0;
}

Os_CoreModeType Os_Hal_GetCoreMode(Os_CoreIdType core)
{
    UNUSED_PARAMETER(core);
    return OS_CORE_MODE_UNKNOWN;
}

/* The CPU has no idle mode of its own to set. */
boolean Os_Hal_SetCoreMode(Os_CoreIdType core, Os_CoreModeType coreMode)
{
    UNUSED_PARAMETER(core);
    UNUSED_PARAMETER(coreMode);
    return TRUE;
}

void Os_Hal_InitCPU(void)
{
    OS_REG_SCB_CCR |= OS_SCB_CCR_NONBASETHDENA_MASK;
#if (TRUE == OS_CFG_ASM_FPU_ENABLE)
    Os_Arch_FpuInit();
#endif
    Os_Arch_InterruptInit(OS_CORE_ID_0);
#if (TRUE == CFG_SYSTEM_TIMER_ENABLE)
    /* Os_Arch_InitIntPrio enables every ISR source, SysTick too, before
     * Os_Arch_InitSysTimer has given it a reload value: QEMU stops a SysTick
     * enabled with reload 0 ("Timer with delta zero, disabling"). A full-range
     * reload keeps that short enable from expiring; Os_Arch_InitSysTimer then
     * stops SysTick and sets the real period. */
    OS_ARCH_SYSTICK_COUNTER_REG = OS_NUM_0;
    OS_ARCH_SYSTICK_RELOAD_REG  = OS_MCU_SYSTICK_RELOAD_MAX;
#endif
    Os_Arch_InitIntPrio(OS_CORE_ID_0);
#if (TRUE == CFG_SYSTEM_TIMER_ENABLE)
    Os_Arch_InitSysTimer(OS_CORE_ID_0);
#endif
    Os_Mcu_InitMonitorTimer(OS_CORE_ID_0);
}

#define OS_STOP_SEC_CODE
#include "Os_MemMap.h"
