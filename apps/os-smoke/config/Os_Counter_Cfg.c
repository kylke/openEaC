/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: counter and alarm configuration data. */
#include "Os.h"
#include "Os_CfgData.h"

/* ---- counters ------------------------------------------------------------ */
const Os_CounterCfgType Os_CounterCfg[CFG_COUNTER_MAX] = {
    [SystemTimer_Core0] =
        {
            .CounterMaxAllowedValue = OSMAXALLOWEDVALUE_SystemTimer_Core0,
            .CounterMinCycle        = OSMINCYCLE_SystemTimer_Core0,
            .CounterTicksPerBase    = OSTICKSPERBASE_SystemTimer_Core0,
            .SecondsPerTick         = OSTICKDURATION_SystemTimer_Core0,
            .HostCore               = OS_CORE_ID_0,
            .CounterProperty        = OS_COUNTER_HARDWARE,
        },
};

static Os_CCBType Os_CCBSystemTimerCore0;

Os_CCBType* const Os_CCB[CFG_COUNTER_MAX] = {&Os_CCBSystemTimerCore0};

const Os_CounterRangeType Os_CounterRange[OS_AUTOSAR_CORES] = {{0U, 1U}};

/* ---- alarms ---------------------------------------------------------------- */
/* Alarm actions are generated as callbacks. */
static void Os_AlarmAction_AlarmPeriodic(void)
{
    (void)ActivateTask(TaskPeriodic);
}

const Os_AlarmCfgType Os_AlarmCfg[CFG_ALARM_MAX] = {
    [AlarmPeriodic] =
        {
            .AlarmAutostartRef = NULL_PTR,
            .AlarmCallback     = &Os_AlarmAction_AlarmPeriodic,
            .HostCore          = OS_CORE_ID_0,
            .AlarmCounter      = SystemTimer_Core0,
        },
};

static Os_ACBType Os_ACBAlarmPeriodic;

Os_ACBType* const Os_ACB[CFG_ALARM_MAX] = {&Os_ACBAlarmPeriodic};

const Os_AlarmIndexType Os_AlarmIdRange[OS_AUTOSAR_CORES] = {{0U, 1U}};
