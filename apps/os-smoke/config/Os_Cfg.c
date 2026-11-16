/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Stub Config — os-smoke: system-level configuration data (core 0).
 * Hand-written stand-in for Config Generator output (see adr/0002).
 */
#include "Os.h"
#include "Os_CfgData.h"
#include "Os_Core_CfgData.h"
#include "Os_ReadyQue.h"

#define OS_CFG_SYSTEM_STACK_WORDS 256U

/* ---- system control block --------------------------------------------- */
Os_SCBType Os_SCB_FA_Inf[OS_AUTOSAR_CORES];

/* ---- system stack (MSP while the kernel runs outside tasks) ------------ */
static uint32 Os_SystemStackCore0[OS_CFG_SYSTEM_STACK_WORDS] __attribute__((aligned(8)));

static const Os_StackType Os_SystemStackCfgCore0 = {
    .StackTop    = &Os_SystemStackCore0[OS_CFG_SYSTEM_STACK_WORDS], /* initial SP; stacks grow down */
    .StackBottom = &Os_SystemStackCore0[0],
    .GuardSize   = 0U,
};

const Os_StackType* const Os_SystemStack_Inf[OS_AUTOSAR_CORES] = {&Os_SystemStackCfgCore0};

/* ---- ready queue: one slot per priority (ECC1: one task per priority) --- */
static Os_ReadyQueueType    Os_ReadyQueueMarkCore0[CFG_PRIORITY_MAX];
static const uint32         Os_ReadyQueueSizeCore0[CFG_PRIORITY_MAX] = {1U, 1U, 1U, 1U};
static Os_TaskType          Os_ReadyQueuePrio0Core0[1]               = {OS_TASK_INVALID};
static Os_TaskType          Os_ReadyQueuePrio1Core0[1]               = {OS_TASK_INVALID};
static Os_TaskType          Os_ReadyQueuePrio2Core0[1]               = {OS_TASK_INVALID};
static Os_TaskType          Os_ReadyQueuePrio3Core0[1]               = {OS_TASK_INVALID};
static const Os_TaskRefType Os_ReadyQueueCore0[CFG_PRIORITY_MAX]     = {
    Os_ReadyQueuePrio0Core0,
    Os_ReadyQueuePrio1Core0,
    Os_ReadyQueuePrio2Core0,
    Os_ReadyQueuePrio3Core0,
};
static Os_PriorityType Os_ReadyMapCore0[READY_MAP_SIZE(CFG_PRIORITY_MAX)];

static const Os_ReadyQueueManageType Os_ReadyQueueMgCore0 = {
    .Mark        = Os_ReadyQueueMarkCore0,
    .QueueSize   = Os_ReadyQueueSizeCore0,
    .Queue       = Os_ReadyQueueCore0,
    .Map         = Os_ReadyMapCore0,
    .PriorityMax = (uint8)CFG_PRIORITY_MAX,
};

const Os_ReadyQueueManageType* const Os_ReadyQueMg_Inf[OS_AUTOSAR_CORES]     = {&Os_ReadyQueueMgCore0};
const uint16                         Os_CfgPriorityMax_Inf[OS_AUTOSAR_CORES] = {CFG_PRIORITY_MAX};

/* ---- object id limits, indexed by Os_ObjectTypeType --------------------- */
const uint16 Os_ObjectIDMaxTable[OS_OBJECT_MAX] = {
    CFG_TASK_MAX,          /* OS_OBJECT_TASK */
    CFG_ISR_MAX,           /* OS_OBJECT_ISR */
    CFG_ALARM_MAX,         /* OS_OBJECT_ALARM */
    CFG_COUNTER_MAX,       /* OS_OBJECT_COUNTER */
    CFG_SCHEDTBL_MAX,      /* OS_OBJECT_SCHEDULETABLE */
    CFG_OSAPPLICATION_MAX, /* OS_OBJECT_APP */
    CFG_RESOURCE_MAX,      /* OS_OBJECT_RESOURCE */
    CFG_SPINLOCK_MAX,      /* OS_OBJECT_SPINLOCK */
};

/* ---- system timer ------------------------------------------------------ */
const uint32 Os_SysTimerValue[OS_AUTOSAR_CORES] = {CFG_REG_OSTIMER_VALUE_CORE0};

/* ---- panic ---------------------------------------------------------------- */
void Os_PanicHandler(void)
{
    /* Nothing to report through: the OS is unusable. The caller spins forever. */
}
