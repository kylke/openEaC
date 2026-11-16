/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: task and event configuration data. */
#include "Os.h"
#include "Os_CfgData.h"

#define OS_CFG_TASK_STACK_WORDS 256U

DeclareTask(TaskWaiter);
DeclareTask(TaskHigh);
DeclareTask(TaskPeriodic);
DeclareTask(Os_IdleTask_Core0);

static uint32 Os_TaskStackTaskWaiter[OS_CFG_TASK_STACK_WORDS] __attribute__((aligned(8)));
static uint32 Os_TaskStackTaskHigh[OS_CFG_TASK_STACK_WORDS] __attribute__((aligned(8)));
static uint32 Os_TaskStackTaskPeriodic[OS_CFG_TASK_STACK_WORDS] __attribute__((aligned(8)));
static uint32 Os_TaskStackIdleCore0[OS_CFG_TASK_STACK_WORDS] __attribute__((aligned(8)));

#define OS_CFG_STACK(arr) {.StackTop = &(arr)[OS_CFG_TASK_STACK_WORDS], .StackBottom = &(arr)[0], .GuardSize = 0U}

const Os_TaskCfgType Os_TaskCfg[CFG_TASK_MAX] = {
    [TaskWaiter] =
        {
            .EventAccessMask   = EvWake,
            .TaskEntry         = &Os_TaskEntry_TaskWaiter,
            .TaskStack         = OS_CFG_STACK(Os_TaskStackTaskWaiter),
            .TaskActivation    = 1U,
            .TaskPriority      = 1U,
            .TaskAutoStartMode = OSDEFAULTAPPMODE,
            .TaskSchedule      = OS_PREEMPTIVE_FULL,
            .HostCore          = OS_CORE_ID_0,
        },
    [TaskHigh] =
        {
            .EventAccessMask   = 0U,
            .TaskEntry         = &Os_TaskEntry_TaskHigh,
            .TaskStack         = OS_CFG_STACK(Os_TaskStackTaskHigh),
            .TaskActivation    = 1U,
            .TaskPriority      = 3U,
            .TaskAutoStartMode = OS_NULL_APPMODE,
            .TaskSchedule      = OS_PREEMPTIVE_FULL,
            .HostCore          = OS_CORE_ID_0,
        },
    [TaskPeriodic] =
        {
            .EventAccessMask   = 0U,
            .TaskEntry         = &Os_TaskEntry_TaskPeriodic,
            .TaskStack         = OS_CFG_STACK(Os_TaskStackTaskPeriodic),
            .TaskActivation    = 1U,
            .TaskPriority      = 2U,
            .TaskAutoStartMode = OS_NULL_APPMODE,
            .TaskSchedule      = OS_PREEMPTIVE_FULL,
            .HostCore          = OS_CORE_ID_0,
        },
    [Os_IdleTask_Core0] =
        {
            .EventAccessMask   = 0U,
            .TaskEntry         = &Os_TaskEntry_Os_IdleTask_Core0,
            .TaskStack         = OS_CFG_STACK(Os_TaskStackIdleCore0),
            .TaskActivation    = 1U,
            .TaskPriority      = 0U,
            .TaskAutoStartMode = OS_ALL_APPMODE,
            .TaskSchedule      = OS_PREEMPTIVE_FULL,
            .HostCore          = OS_CORE_ID_0,
        },
};

static Os_TCBType Os_TCBTaskWaiter;
static Os_TCBType Os_TCBTaskHigh;
static Os_TCBType Os_TCBTaskPeriodic;
static Os_TCBType Os_TCBIdleCore0;

Os_TCBType* const Os_TCB[CFG_TASK_MAX] = {
    &Os_TCBTaskWaiter,
    &Os_TCBTaskHigh,
    &Os_TCBTaskPeriodic,
    &Os_TCBIdleCore0,
};

Os_TaskStateType Os_TaskState[CFG_TASK_MAX] = {
    OS_TASK_STATE_SUSPENDED,
    OS_TASK_STATE_SUSPENDED,
    OS_TASK_STATE_SUSPENDED,
    OS_TASK_STATE_SUSPENDED,
};

/* AllTask, ExtendTask, BasicTask as [Start, End) ranges. */
const Os_TaskPropertyType Os_TaskIdRange[OS_AUTOSAR_CORES] = {
    {{0U, 4U}, {0U, 1U}, {1U, 4U}},
};

const Os_TaskType Os_TASK_IDLE_Inf[OS_AUTOSAR_CORES] = {Os_IdleTask_Core0};

/* ---- events: one control block per extended task ----------------------- */
static Os_ECBType Os_ECBTaskWaiter;

Os_ECBType* const Os_ECB[CFG_TASK_MAX] = {
    &Os_ECBTaskWaiter,
    NULL_PTR,
    NULL_PTR,
    NULL_PTR,
};

/* ---- idle task (generated body) ----------------------------------------- */
TASK(Os_IdleTask_Core0)
{
    for (;;)
    {
    }
}
