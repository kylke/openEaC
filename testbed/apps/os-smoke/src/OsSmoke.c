/* SPDX-License-Identifier: Apache-2.0 */
/*
 * os-smoke Scenario: basic OS behaviour on one core.
 *
 *   1. TaskWaiter (extended, prio 1, autostart) activates TaskHigh (prio 3),
 *      which must preempt it immediately.
 *   2. TaskWaiter starts AlarmPeriodic (10 ms cycle) and waits for EvWake.
 *   3. TaskPeriodic (prio 2) runs on each alarm expiry; on the 5th run it cancels
 *      the alarm and sets EvWake.
 *   4. TaskWaiter wakes up, checks the elapsed system time and shuts the OS down.
 *
 * Any OS error fails the Scenario (ErrorHook). The verdict is given by
 * ShutdownHook, which is the only way the run ends.
 */
#include "Os.h"
#include "Scenario.h"

#define OS_SMOKE_ALARM_PERIOD_TICKS 10U
#define OS_SMOKE_PERIODIC_RUNS      5U

static volatile uint32 OsSmoke_Step          = 0U;
static volatile uint32 OsSmoke_PeriodicCount = 0U;

int main(void)
{
    Scenario_Log("os-smoke: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    Scenario_Fail("StartOS returned");
    Scenario_Finish();
}

void StartupHook(void)
{
    Scenario_Log("os-smoke: StartupHook");
}

void ErrorHook(StatusType Error)
{
    Scenario_LogValue("os-smoke: ErrorHook, status ", (uint32)Error);
    Scenario_Fail("OS reported an error");
}

void ShutdownHook(StatusType Error)
{
    Scenario_LogValue("os-smoke: ShutdownHook, status ", (uint32)Error);
    SCENARIO_CHECK(Error == E_OK);
    Scenario_Finish();
}

TASK(TaskWaiter)
{
    TickType      startTicks = 0U;
    TickType      endTicks   = 0U;
    EventMaskType events     = 0U;

    Scenario_Log("TaskWaiter: running");
    SCENARIO_CHECK(OsSmoke_Step == 0U);
    OsSmoke_Step = 1U;

    /* Higher-priority task: must run to completion before ActivateTask returns. */
    SCENARIO_CHECK(ActivateTask(TaskHigh) == E_OK);
    SCENARIO_CHECK(OsSmoke_Step == 2U);

    SCENARIO_CHECK(GetCounterValue(SystemTimer_Core0, &startTicks) == E_OK);
    SCENARIO_CHECK(SetRelAlarm(AlarmPeriodic, OS_SMOKE_ALARM_PERIOD_TICKS, OS_SMOKE_ALARM_PERIOD_TICKS) == E_OK);

    Scenario_Log("TaskWaiter: waiting for EvWake");
    SCENARIO_CHECK(WaitEvent(EvWake) == E_OK);

    SCENARIO_CHECK(GetEvent(TaskWaiter, &events) == E_OK);
    SCENARIO_CHECK((events & EvWake) != 0U);
    SCENARIO_CHECK(ClearEvent(EvWake) == E_OK);
    SCENARIO_CHECK(OsSmoke_PeriodicCount == OS_SMOKE_PERIODIC_RUNS);

    SCENARIO_CHECK(GetCounterValue(SystemTimer_Core0, &endTicks) == E_OK);
    Scenario_LogValue("TaskWaiter: woke up after ticks ", (uint32)(endTicks - startTicks));
    SCENARIO_CHECK((endTicks - startTicks) >= (OS_SMOKE_ALARM_PERIOD_TICKS * OS_SMOKE_PERIODIC_RUNS));

    ShutdownOS(E_OK);
}

TASK(TaskHigh)
{
    Scenario_Log("TaskHigh: running");
    SCENARIO_CHECK(OsSmoke_Step == 1U);
    OsSmoke_Step = 2U;
    (void)TerminateTask();
}

TASK(TaskPeriodic)
{
    OsSmoke_PeriodicCount++;
    Scenario_LogValue("TaskPeriodic: run ", OsSmoke_PeriodicCount);

    if (OsSmoke_PeriodicCount == OS_SMOKE_PERIODIC_RUNS)
    {
        SCENARIO_CHECK(CancelAlarm(AlarmPeriodic) == E_OK);
        SCENARIO_CHECK(SetEvent(TaskWaiter, EvWake) == E_OK);
    }
    (void)TerminateTask();
}
