/* SPDX-License-Identifier: Apache-2.0 */
/*
 * os-minimal Scenario: the smallest OS Config builds and starts. One autostart
 * task and no alarm, event or hook: TaskMain running is the verdict.
 */
#include "Os.h"
#include "Scenario.h"

int main(void)
{
    Scenario_Log("os-minimal: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    Scenario_Fail("StartOS returned");
    Scenario_Finish();
}

TASK(TaskMain)
{
    Scenario_Log("os-minimal: TaskMain running");
    Scenario_Finish();
}
