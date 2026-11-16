/* SPDX-License-Identifier: Apache-2.0 */
/*
 * MCU Layer — mps2-an386: timers.
 * The OS tick uses the core SysTick (Port code). The free-running monitor timer
 * uses CMSDK TIMER1, because QEMU does not model the DWT cycle counter.
 */
#ifndef OS_MCU_TIMER_H
#define OS_MCU_TIMER_H

#include "Os_Arch_Define.h"
#include "Os_Types.h"

#define OS_NS_PER_SEC                        (1000000000ULL)
#define OS_HAL_SYSTEM_TIMER_REG_PER_MS_VALUE CFG_REG_OSTIMER_VALUE_CORE0
#define OS_HAL_HWTICKS2NS(ticks)             (((uint64)(ticks) * OS_NS_PER_SEC) / CFG_SYSTEM_TIMER_FREQ)
#define OS_HAL_HWTIMER_MS_TO_TICKS           (CFG_SYSTEM_TIMER_FREQ / 1000U)
#define OS_HAL_TP_MAX_INCREMENT_VALUE        (0xFFFFFFFFUL)

#define OS_START_SEC_CODE
#include "Os_MemMap.h"
extern void             Os_Mcu_InitMonitorTimer(Os_CoreIdType coreId);
extern Os_TimerTickType Os_Hal_GetHwTimerTicks(Os_CoreIdType coreId);
#define OS_STOP_SEC_CODE
#include "Os_MemMap.h"

#endif /* OS_MCU_TIMER_H */
