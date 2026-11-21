/* SPDX-License-Identifier: Apache-2.0 */
/*
 * MCU Layer — mps2-an386: monitor timer on CMSDK TIMER1 (free-running, counts
 * down at SYSCLK). Extended to a 64-bit tick count in software.
 */
#include "Os_Mcu_Timer.h"
#include "Os_Arch_Irq.h"
#include "Os_CfgData.h"

#define OS_MCU_TIMER1_BASE  (0x40001000U)
#define OS_MCU_TIMER_CTRL   OS_ARCH_REG32(OS_MCU_TIMER1_BASE + 0x0U)
#define OS_MCU_TIMER_VALUE  OS_ARCH_REG32(OS_MCU_TIMER1_BASE + 0x4U)
#define OS_MCU_TIMER_RELOAD OS_ARCH_REG32(OS_MCU_TIMER1_BASE + 0x8U)
#define OS_MCU_TIMER_ENABLE (0x1U)

#define OS_START_SEC_VAR_CLEARED_GLOBAL_32
#include "Os_MemMap.h"
static Os_MonitorTimerType Os_MonitorTimer[OS_AUTOSAR_CORES];
#define OS_STOP_SEC_VAR_CLEARED_GLOBAL_32
#include "Os_MemMap.h"

#define OS_START_SEC_CODE
#include "Os_MemMap.h"

void Os_Mcu_InitMonitorTimer(Os_CoreIdType coreId)
{
    OS_MCU_TIMER_CTRL   = 0U;
    OS_MCU_TIMER_RELOAD = 0xFFFFFFFFU;
    OS_MCU_TIMER_VALUE  = 0xFFFFFFFFU;
    OS_MCU_TIMER_CTRL   = OS_MCU_TIMER_ENABLE;

    Os_MonitorTimer[coreId].lastTicks  = 0xFFFFFFFFU;
    Os_MonitorTimer[coreId].totalTicks = 0U;
}

Os_TimerTickType Os_Hal_GetHwTimerTicks(Os_CoreIdType coreId)
{
    Os_TimerTickType curTicks;
    uint32           nowValue;
    uint32           elapsed;
    OS_HAL_DECLARE_CRITICAL();

    OS_HAL_ENTRY_CRITICAL();
    nowValue = OS_MCU_TIMER_VALUE;
    /* Down-counter: elapsed = previous - current (modulo 2^32). */
    elapsed                            = (uint32)Os_MonitorTimer[coreId].lastTicks - nowValue;
    curTicks                           = Os_MonitorTimer[coreId].totalTicks + (Os_TimerTickType)elapsed;
    Os_MonitorTimer[coreId].lastTicks  = nowValue;
    Os_MonitorTimer[coreId].totalTicks = curTicks;
    OS_HAL_EXIT_CRITICAL();

    return curTicks;
}

#define OS_STOP_SEC_CODE
#include "Os_MemMap.h"
