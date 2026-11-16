/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Stub Config — os-smoke: kernel-facing configuration data declarations.
 * Included by the kernel (Os_Kernel.h); aggregates the per-object declarations.
 */
#ifndef OS_CFGDATA_H
#define OS_CFGDATA_H

#include "Os_Types.h"

/* System control block per core. With ENABLE_CLONE_TECH this is an array of
 * blocks, not of pointers to blocks. */
extern Os_SCBType                           Os_SCB_FA_Inf[OS_AUTOSAR_CORES];
extern const Os_StackType* const            Os_SystemStack_Inf[OS_AUTOSAR_CORES];
extern const Os_ReadyQueueManageType* const Os_ReadyQueMg_Inf[OS_AUTOSAR_CORES];
extern const uint16                         Os_CfgPriorityMax_Inf[OS_AUTOSAR_CORES];
/* Number of objects of each Os_ObjectTypeType, for id validation. */
extern const uint16 Os_ObjectIDMaxTable[OS_OBJECT_MAX];

/* Called by Os_Panic() with interrupts disabled, before the final endless loop. */
extern void Os_PanicHandler(void);

#include "Os_Task_CfgData.h"
#include "Os_Event_CfgData.h"
#include "Os_Counter_CfgData.h"
#include "Os_Alarm_CfgData.h"
#include "Os_Interrupt_CfgData.h"
#include "Os_Resource_CfgData.h"
#include "Os_ScheduleTable_CfgData.h"
#include "Os_Spinlock_CfgData.h"
#include "Os_Appl_CfgData.h"
#include "Os_ReadyQue_CfgData.h"

#endif /* OS_CFGDATA_H */
