/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Module Test of the OS (adr/0010): priorities 1, 40, 100 and 254, and an alarm
 * that sets an event.
 *
 *   1. TaskEvent (100) starts before TaskLow (1), though both autostart, and waits.
 *   2. TaskLow activates TaskMid (40), which activates TaskTop (254): each
 *      preempts the one that activated it, at once.
 *   3. AlarmEvent sets EvAlarm every 3 ticks: TaskEvent runs each time.
 */
#include "Os.h"
#include "ModuleTest.h"

#define OS_PRIORITIES_ALARM_TICKS 3u
#define OS_PRIORITIES_ALARMS      5u

static volatile uint32 OsPriorities_Step   = 0u;
static volatile uint32 OsPriorities_Alarms = 0u;

int main(void)
{
    ModuleTest_Log("os-priorities: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

void ErrorHook(StatusType Error)
{
    ModuleTest_LogValue("os-priorities: ErrorHook, status ", (uint32)Error);
    ModuleTest_Fail("OS reported an error");
}

/* The tasks run in this order: each step only follows the one before. */
static void OsPriorities_Next(uint32 step)
{
    MODULE_TEST_CHECK(OsPriorities_Step == (step - 1u));
    OsPriorities_Step = step;
}

TASK(TaskEvent)
{
    OsPriorities_Next(1u);
    while (OsPriorities_Alarms < OS_PRIORITIES_ALARMS)
    {
        MODULE_TEST_CHECK(WaitEvent(EvAlarm) == E_OK);
        MODULE_TEST_CHECK(ClearEvent(EvAlarm) == E_OK);
        OsPriorities_Alarms++;
    }
    MODULE_TEST_CHECK(CancelAlarm(AlarmEvent) == E_OK);
    (void)TerminateTask();
}

TASK(TaskLow)
{
    TickType start = 0u;
    TickType end   = 0u;

    OsPriorities_Next(2u);
    MODULE_TEST_CHECK(ActivateTask(TaskMid) == E_OK);
    OsPriorities_Next(6u);

    MODULE_TEST_CHECK(GetCounterValue(SystemTimer_Core0, &start) == E_OK);
    MODULE_TEST_CHECK(SetRelAlarm(AlarmEvent, OS_PRIORITIES_ALARM_TICKS, OS_PRIORITIES_ALARM_TICKS) == E_OK);
    while (OsPriorities_Alarms < OS_PRIORITIES_ALARMS)
    {
        /* TaskEvent preempts this loop; if it never does, the Module Test times out. */
    }
    MODULE_TEST_CHECK(GetCounterValue(SystemTimer_Core0, &end) == E_OK);
    ModuleTest_LogValue("os-priorities: five alarms, in ticks ", (uint32)(end - start));
    MODULE_TEST_CHECK((end - start) == (OS_PRIORITIES_ALARM_TICKS * OS_PRIORITIES_ALARMS));
    ModuleTest_Finish();
}

TASK(TaskMid)
{
    OsPriorities_Next(3u);
    MODULE_TEST_CHECK(ActivateTask(TaskTop) == E_OK);
    OsPriorities_Next(5u);
    (void)TerminateTask();
}

TASK(TaskTop)
{
    OsPriorities_Next(4u);
    (void)TerminateTask();
}
