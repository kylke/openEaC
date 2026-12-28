/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Module Test of the OS (adr/0010): the errors its services return, in extended
 * status, the only one the Module Generator configures. Each check calls a service
 * wrongly, and compares what it returns with the status and the service ErrorHook
 * is given. ErrorHook must run exactly once for each. ErrorHook itself then calls
 * services that a hook must not call.
 *
 * Only for the features the Module supports: no resources, no spinlocks, one core.
 */
#include "Os.h"
#include "Os_Extend.h"
#include "Os_Adapt.h"
#include "ModuleTest.h"

#define OS_ERRORS_NO_TASK    ((TaskType)200u)
#define OS_ERRORS_NO_ALARM   ((AlarmType)200u)
#define OS_ERRORS_NO_COUNTER ((CounterType)200u)

static volatile uint32           OsErrors_HookCount   = 0u;
static volatile StatusType       OsErrors_HookStatus  = E_OK;
static volatile Os_ServiceIdType OsErrors_HookService = OSServiceId_StartOS;

static uint32 OsErrors_Checked = 0u;

/* Set by the test: the next ErrorHook calls services not allowed in a hook. */
static volatile boolean OsErrors_CallFromHook  = FALSE;
static volatile uint32  OsErrors_CheckedInHook = 0u;

static void OsErrors_InHook(void);

int main(void)
{
    ModuleTest_Log("os-errors: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

void ErrorHook(StatusType Error)
{
    OsErrors_HookCount++;
    OsErrors_HookStatus = Error;

    /* Upstream's way to tell which service failed: it has no OSErrorGetServiceId(). */
    Os_ErrorInformationType info;
    if (Os_GetDetailedError(&info) == E_OK)
    {
        OsErrors_HookService = info.Service;
    }

    if (OsErrors_CallFromHook == TRUE)
    {
        const uint32 count    = OsErrors_HookCount;
        OsErrors_CallFromHook = FALSE;
        OsErrors_InHook();
        OsErrors_HookCount   = count;
        OsErrors_HookStatus  = Error;
        OsErrors_HookService = info.Service;
    }
}

/* Only what they return: whether they call ErrorHook again, from itself, is not said. */
static void OsErrors_InHook(void)
{
    MODULE_TEST_CHECK(WaitEvent(EvMain) == E_OS_CALLEVEL);
    MODULE_TEST_CHECK(ClearEvent(EvMain) == E_OS_CALLEVEL);
    MODULE_TEST_CHECK(TerminateTask() == E_OS_CALLEVEL);
    MODULE_TEST_CHECK(ChainTask(TaskBasic) == E_OS_CALLEVEL);
    MODULE_TEST_CHECK(Schedule() == E_OS_CALLEVEL);
    OsErrors_CheckedInHook++;
}

static void OsErrors_Check(StatusType returned, StatusType expected, Os_ServiceIdType service, const char* call)
{
    if ((returned != expected) || (OsErrors_HookCount != 1u) || (OsErrors_HookStatus != expected)
        || (OsErrors_HookService != service))
    {
        ModuleTest_LogValue("os-errors: returned ", (uint32)returned);
        ModuleTest_LogValue("  expected ", (uint32)expected);
        ModuleTest_LogValue("  ErrorHook calls ", OsErrors_HookCount);
        ModuleTest_LogValue("  ErrorHook status ", (uint32)OsErrors_HookStatus);
        ModuleTest_LogValue("  ErrorHook service ", (uint32)OsErrors_HookService);
        ModuleTest_Fail(call);
    }
    OsErrors_HookCount = 0u;
    OsErrors_Checked++;
}

/* service(arguments) returns status, and ErrorHook hears of it. */
#define OS_ERRORS_CHECK(status, service, ...) \
    OsErrors_Check(service(__VA_ARGS__), (status), OSServiceId_##service, #service "(" #__VA_ARGS__ "): " #status)

static void OsErrors_Tasks(void)
{
    TaskStateType state = SUSPENDED;

    OS_ERRORS_CHECK(E_OS_ID, ActivateTask, OS_ERRORS_NO_TASK);
    OS_ERRORS_CHECK(E_OS_LIMIT, ActivateTask, TaskMain); /* it runs, and may be activated once */
    OS_ERRORS_CHECK(E_OS_ID, ChainTask, OS_ERRORS_NO_TASK);
    OS_ERRORS_CHECK(E_OS_ID, GetTaskState, OS_ERRORS_NO_TASK, &state);
}

static void OsErrors_Events(void)
{
    EventMaskType events = 0u;

    OS_ERRORS_CHECK(E_OS_ID, SetEvent, OS_ERRORS_NO_TASK, EvMain);
    OS_ERRORS_CHECK(E_OS_ACCESS, SetEvent, TaskBasic, EvMain);
    OS_ERRORS_CHECK(E_OS_STATE, SetEvent, TaskSuspended, EvOther);
    OS_ERRORS_CHECK(E_OS_ID, GetEvent, OS_ERRORS_NO_TASK, &events);
    OS_ERRORS_CHECK(E_OS_ACCESS, GetEvent, TaskBasic, &events);
    OS_ERRORS_CHECK(E_OS_STATE, GetEvent, TaskSuspended, &events);
    OS_ERRORS_CHECK(E_OS_ILLEGAL_ADDRESS, GetEvent, TaskMain, NULL_PTR);
    OS_ERRORS_CHECK(E_OS_ACCESS, WaitEvent, EvOther); /* another task's */
}

static void OsErrors_Alarms(void)
{
    TickType      ticks = 0u;
    AlarmBaseType base;

    OS_ERRORS_CHECK(E_OS_ID, SetRelAlarm, OS_ERRORS_NO_ALARM, 1u, 0u);
    OS_ERRORS_CHECK(E_OS_VALUE, SetRelAlarm, AlarmMain, 0u, 0u);
    OS_ERRORS_CHECK(E_OS_VALUE, SetRelAlarm, AlarmMain, OSMAXALLOWEDVALUE_SystemTimer_Core0 + 1u, 0u);
    OS_ERRORS_CHECK(E_OS_VALUE, SetRelAlarm, AlarmMain, 1u, OSMAXALLOWEDVALUE_SystemTimer_Core0 + 1u);
    OS_ERRORS_CHECK(E_OS_ID, SetAbsAlarm, OS_ERRORS_NO_ALARM, 1u, 0u);
    OS_ERRORS_CHECK(E_OS_VALUE, SetAbsAlarm, AlarmMain, OSMAXALLOWEDVALUE_SystemTimer_Core0 + 1u, 0u);
    OS_ERRORS_CHECK(E_OS_ID, GetAlarm, OS_ERRORS_NO_ALARM, &ticks);
    OS_ERRORS_CHECK(E_OS_NOFUNC, GetAlarm, AlarmMain, &ticks);
    OS_ERRORS_CHECK(E_OS_ILLEGAL_ADDRESS, GetAlarm, AlarmMain, NULL_PTR);
    OS_ERRORS_CHECK(E_OS_ID, GetAlarmBase, OS_ERRORS_NO_ALARM, &base);
    OS_ERRORS_CHECK(E_OS_ILLEGAL_ADDRESS, GetAlarmBase, AlarmMain, NULL_PTR);
    OS_ERRORS_CHECK(E_OS_ID, CancelAlarm, OS_ERRORS_NO_ALARM);
    OS_ERRORS_CHECK(E_OS_NOFUNC, CancelAlarm, AlarmMain);

    /* Set already. */
    MODULE_TEST_CHECK(SetRelAlarm(AlarmMain, 1000u, 0u) == E_OK);
    OS_ERRORS_CHECK(E_OS_STATE, SetRelAlarm, AlarmMain, 1u, 0u);
    OS_ERRORS_CHECK(E_OS_STATE, SetAbsAlarm, AlarmMain, 1u, 0u);
    MODULE_TEST_CHECK(CancelAlarm(AlarmMain) == E_OK);
}

static void OsErrors_Counters(void)
{
    TickType value   = 0u;
    TickType elapsed = 0u;

    OS_ERRORS_CHECK(E_OS_ID, GetCounterValue, OS_ERRORS_NO_COUNTER, &value);
    OS_ERRORS_CHECK(E_OS_ID, GetElapsedValue, OS_ERRORS_NO_COUNTER, &value, &elapsed);
    value = OSMAXALLOWEDVALUE_SystemTimer_Core0 + 1u;
    OS_ERRORS_CHECK(E_OS_VALUE, GetElapsedValue, SystemTimer_Core0, &value, &elapsed);
    OS_ERRORS_CHECK(E_OS_ID, IncrementCounter, SystemTimer_Core0); /* the hardware's */
}

/* A basic task has no events: it cannot wait for one, nor clear one. */
TASK(TaskBasic)
{
    OS_ERRORS_CHECK(E_OS_ACCESS, WaitEvent, EvMain);
    OS_ERRORS_CHECK(E_OS_ACCESS, ClearEvent, EvMain);
    (void)TerminateTask();
}

TASK(TaskSuspended)
{
    ModuleTest_Fail("TaskSuspended ran");
    (void)TerminateTask();
}

TASK(TaskMain)
{
    OsErrors_Tasks();
    OsErrors_Events();
    OsErrors_Alarms();
    OsErrors_Counters();
    MODULE_TEST_CHECK(ActivateTask(TaskBasic) == E_OK); /* preempts this task */

    OsErrors_CallFromHook = TRUE;
    OS_ERRORS_CHECK(E_OS_ID, ActivateTask, OS_ERRORS_NO_TASK);
    MODULE_TEST_CHECK(OsErrors_CheckedInHook == 1u);

    ModuleTest_LogValue("os-errors: errors checked ", OsErrors_Checked);
    MODULE_TEST_CHECK(OsErrors_Checked == 34u);
    MODULE_TEST_CHECK(OsErrors_HookCount == 0u);
    ModuleTest_Finish();
}
