/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Stub Config — os-smoke: global OS configuration.
 * Hand-written stand-in for Config Generator output (see adr/0002).
 *
 * Profile: SC1, ECC1, single core, full preemption, extended status.
 * Objects: 3 tasks, 1 event, 1 counter (system timer), 1 alarm, 1 ISR (SysTick).
 */
#ifndef OS_CFG_H
#define OS_CFG_H

#include "Std_Types.h"

#define OS_CFG_H_SW_MAJOR_VERSION 2U
#define OS_CFG_H_SW_MINOR_VERSION 0U
#define OS_CFG_H_SW_PATCH_VERSION 0U

/* ---- object id types ---------------------------------------------------- */
typedef uint16 Os_TaskType;
typedef uint16 Os_AlarmType;
typedef uint16 Os_CounterType;
typedef uint16 Os_IsrType;
typedef uint16 Os_ResourceType;
typedef uint16 Os_AppType;
typedef uint16 Os_ScheduleTableType;
typedef uint16 SpinlockIdType;

/* ---- application modes (bit masks) --------------------------------------- */
#define OSDEFAULTAPPMODE ((AppModeType)0x0001U)
#define DONOTCARE        ((AppModeType)0x0000U)

/* ---- invalid ids ------------------------------------------------------------ */
#define INVALID_TASK  ((Os_TaskType)0xFFFFU)
#define INVALID_ALARM ((Os_AlarmType)0xFFFFU)
#define INVALID_ISR   ((Os_IsrType)0xFFFFU)

/* ---- cores ---------------------------------------------------------------- */
#define OS_CORE_ID_0      ((Os_CoreIdType)0U)
#define OS_CORE_ID_MASTER OS_CORE_ID_0
#define CFG_CORE_MAX      1U
#define OS_AUTOSAR_CORES  1U
#define SYNC_POINTS_MAX   4U   /* StartOS uses sync points 0..3 */
#define ENABLE_CLONE_TECH TRUE /* required by the Cortex-M Port: one kernel image, per-core data by index */

/* ---- classes and policy --------------------------------------------------- */
#define CFG_SC           OS_SC1
#define CFG_CC           OS_ECC1
#define CFG_STATUS       OS_STATUS_EXTENDED
#define CFG_SCHED_POLICY OS_PREEMPTIVE_FULL

/* ---- object counts -------------------------------------------------------- */
#define CFG_TASK_MAX                   4U /* incl. idle task */
#define CFG_EXTENDED_TASK_MAX          1U
#define CFG_PRIORITY_MAX               4U
#define CFG_EVENT_MAX                  1U
#define CFG_EVENT_COUNT_FOR_TASK_MAX   1U
#define CFG_COUNTER_MAX                1U
#define CFG_ALARM_MAX                  1U
#define CFG_AUTO_ALARM_MAX             0U
#define CFG_ISR_MAX                    1U
#define CFG_ISR2_MAX                   1U
#define CFG_RESOURCE_MAX               0U
#define CFG_STD_RESOURCE_MAX           0U
#define CFG_INTERNAL_RESOURCE_MAX      0U
#define CFG_SCHEDTBL_MAX               0U
#define CFG_SPINLOCK_MAX               0U
#define CFG_BARRIER_MAX                0U
#define CFG_OSAPPLICATION_MAX          0U
#define CFG_ECUCPARTITION_MAX          0U
#define CFG_TRUSTED_SYSTEM_SERVICE_MAX 0U
#define CFG_PERIPHERAL_MAX             0U
#define CFG_IOC_MAX                    0U
#define CFG_CRITICAL_ZONE_MAX          1U
#define CFG_SYSTEM_STACK_MAX           1U

/* ---- hooks ---------------------------------------------------------------- */
#define CFG_STARTUPHOOK        TRUE
#define CFG_SHUTDOWNHOOK       TRUE
#define CFG_ERRORHOOK          TRUE
#define CFG_PRETASKHOOK        FALSE
#define CFG_POSTTASKHOOK       FALSE
#define CFG_PROTECTIONHOOK     FALSE
#define CFG_APPL_STARTUPHOOK   FALSE
#define CFG_APPL_SHUTDOWNHOOK  FALSE
#define CFG_APPL_ERRORHOOK     FALSE
#define CFG_USEGETSERVICEID    TRUE
#define CFG_USEPARAMETERACCESS TRUE
#define CFG_USERESSCHEDULER    FALSE

/* ---- optional features (all off) ----------------------------------------- */
#define CFG_SERVICE_PROTECTION_ENABLE   FALSE
#define CFG_TIMING_PROTECTION_ENABLE    FALSE
#define CFG_MEMORY_PROTECTION_ENABLE    FALSE
#define CFG_HARDWARE_FAULT_ENABLE       FALSE
#define CFG_FAULT_MANAGEMENT_ENABLE     FALSE
#define CFG_STACK_CHECK                 FALSE
#define CFG_STACK_USAGE_CHECK           FALSE
#define CFG_INT_NEST_ENABLE             FALSE
#define CFG_GLOBAL_TASK_STACK_SHARING   FALSE
#define CFG_RTI_ENABLE                  FALSE
#define CFG_SRV_SHELLOS                 FALSE
#define CFG_OS_MONITOR_ENABLE           FALSE
#define CFG_LOAD_RATIO_CALC_ENABLE      FALSE
#define CFG_SCHEDULE_COUNT_MONITOR      FALSE
#define CFG_TASK_RESPONSE_TIME_ENABLE   FALSE
#define CFG_INTERRUPT_MONITOR_ENABLE    FALSE
#define CFG_INTERRUPT_MIN_RECORD_TIME   0U
#define CFG_EVENT_RESPONSE_TIME_MONITOR FALSE
#define CFG_EVENT_RESPONSE_RATE_MONITOR FALSE
#define CFG_EVENT_RESPONSE_TIME_HOOK    FALSE
#define CFG_EVENT_RESPONSE_RATE_HOOK    FALSE
#define CFG_EVENT_RESPONSE_TIME_LIMIT   0U

/* ---- system timer --------------------------------------------------------- */
#define CFG_SYSTEM_TIMER_ENABLE     TRUE
#define CFG_SYSTEM_TIMER_FREQ       25000000UL                       /* mps2 SYSCLK, Hz */
#define CFG_REG_OSTIMER_VALUE_CORE0 (CFG_SYSTEM_TIMER_FREQ / 1000UL) /* 1 ms tick */

/* ---- object ids (one header per object kind, like generator output) ------- */
#include "Os_Task_Cfg.h"
#include "Os_Event_Cfg.h"
#include "Os_Counter_Cfg.h"
#include "Os_Alarm_Cfg.h"
#include "Os_Interrupt_Cfg.h"

#endif /* OS_CFG_H */
