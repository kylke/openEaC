/* SPDX-License-Identifier: Apache-2.0 */
/*
 * os-full Module Test: basic OS behaviour on one core.
 *
 *   1. TaskWaiter (extended, prio 1, autostart) checks the CPU against the MCU
 *      Layer's CPUID (OSCheckCPUInformation: a wrong one would hang it), then
 *      activates TaskHigh (prio 3), which must preempt it immediately.
 *   2. TaskWaiter starts AlarmPeriodic (10 ms cycle) and waits for EvWake.
 *   3. TaskPeriodic (prio 2) runs on each alarm expiry; on the 5th run it cancels
 *      the alarm and sets EvWake.
 *   4. TaskWaiter wakes up, checks the elapsed system time and shuts the OS down.
 *
 * PreTaskHook and PostTaskHook must come in pairs around each task's time on the
 * CPU: TaskHigh runs once and TaskPeriodic five times, each without preemption.
 *
 * Any OS error fails the Module Test (ErrorHook). The verdict is given by
 * ShutdownHook, which is the only way the run ends.
 */
#include "Os.h"
#include "Os_Extend.h"
#include "ModuleTest.h"

#define OS_FULL_ALARM_PERIOD_TICKS 10U
#define OS_FULL_PERIODIC_RUNS      5U

static volatile uint32 OsFull_Step          = 0U;
static volatile uint32 OsFull_PeriodicCount = 0U;
static volatile uint32 OsFull_PreCount      = 0U; /* PreTaskHook calls, all tasks */
static volatile uint32 OsFull_PostCount     = 0U;
static volatile uint32 OsFull_PreHigh       = 0U; /* PreTaskHook calls for TaskHigh */
static volatile uint32 OsFull_PrePeriodic   = 0U;

int main(void)
{
    ModuleTest_Log("os-full: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

void StartupHook(void)
{
    ModuleTest_Log("os-full: StartupHook");
}

void ErrorHook(StatusType Error)
{
    ModuleTest_LogValue("os-full: ErrorHook, status ", (uint32)Error);
    ModuleTest_Fail("OS reported an error");
}

void PreTaskHook(void)
{
    TaskType task = INVALID_TASK;
    MODULE_TEST_CHECK(OsFull_PreCount == OsFull_PostCount);
    OsFull_PreCount++;
    MODULE_TEST_CHECK(GetTaskID(&task) == E_OK);
    if (task == TaskHigh)
    {
        OsFull_PreHigh++;
    }
    else if (task == TaskPeriodic)
    {
        OsFull_PrePeriodic++;
    }
    else
    {
        /* TaskWaiter or the idle task */
    }
}

void PostTaskHook(void)
{
    OsFull_PostCount++;
    MODULE_TEST_CHECK(OsFull_PreCount == OsFull_PostCount);
}

void ShutdownHook(StatusType Error)
{
    ModuleTest_LogValue("os-full: ShutdownHook, status ", (uint32)Error);
    MODULE_TEST_CHECK(Error == E_OK);
    ModuleTest_Finish();
}

TASK(TaskWaiter)
{
    TickType      startTicks = 0U;
    TickType      endTicks   = 0U;
    EventMaskType events     = 0U;

    ModuleTest_Log("TaskWaiter: running");
    MODULE_TEST_CHECK(OsFull_Step == 0U);
    OsFull_Step = 1U;

    /* Returns only when the CPU is the one the MCU Layer names (Os_Mcu_Config.h):
     * otherwise it loops forever, and the Module Test times out. */
    OSCheckCPUInformation();
    ModuleTest_Log("TaskWaiter: CPU checked");

    /* Higher-priority task: must run to completion before ActivateTask returns. */
    MODULE_TEST_CHECK(ActivateTask(TaskHigh) == E_OK);
    MODULE_TEST_CHECK(OsFull_Step == 2U);

    MODULE_TEST_CHECK(GetCounterValue(SystemTimer_Core0, &startTicks) == E_OK);
    MODULE_TEST_CHECK(SetRelAlarm(AlarmPeriodic, OS_FULL_ALARM_PERIOD_TICKS, OS_FULL_ALARM_PERIOD_TICKS) == E_OK);

    ModuleTest_Log("TaskWaiter: waiting for EvWake");
    MODULE_TEST_CHECK(WaitEvent(EvWake) == E_OK);

    MODULE_TEST_CHECK(GetEvent(TaskWaiter, &events) == E_OK);
    MODULE_TEST_CHECK((events & EvWake) != 0U);
    MODULE_TEST_CHECK(ClearEvent(EvWake) == E_OK);
    MODULE_TEST_CHECK(OsFull_PeriodicCount == OS_FULL_PERIODIC_RUNS);

    MODULE_TEST_CHECK(GetCounterValue(SystemTimer_Core0, &endTicks) == E_OK);
    ModuleTest_LogValue("TaskWaiter: woke up after ticks ", (uint32)(endTicks - startTicks));
    MODULE_TEST_CHECK((endTicks - startTicks) >= (OS_FULL_ALARM_PERIOD_TICKS * OS_FULL_PERIODIC_RUNS));

    ModuleTest_LogValue("TaskWaiter: PreTaskHook calls ", OsFull_PreCount);
    MODULE_TEST_CHECK(OsFull_PreCount == (OsFull_PostCount + 1U)); /* TaskWaiter is running */
    MODULE_TEST_CHECK(OsFull_PreHigh == 1U);
    MODULE_TEST_CHECK(OsFull_PrePeriodic == OS_FULL_PERIODIC_RUNS);

    ShutdownOS(E_OK);
}

TASK(TaskHigh)
{
    ModuleTest_Log("TaskHigh: running");
    MODULE_TEST_CHECK(OsFull_Step == 1U);
    OsFull_Step = 2U;
    (void)TerminateTask();
}

TASK(TaskPeriodic)
{
    OsFull_PeriodicCount++;
    ModuleTest_LogValue("TaskPeriodic: run ", OsFull_PeriodicCount);

    if (OsFull_PeriodicCount == OS_FULL_PERIODIC_RUNS)
    {
        MODULE_TEST_CHECK(CancelAlarm(AlarmPeriodic) == E_OK);
        MODULE_TEST_CHECK(SetEvent(TaskWaiter, EvWake) == E_OK);
    }
    (void)TerminateTask();
}
