/* SPDX-License-Identifier: Apache-2.0 */
/*
 * os-minimal Module Test: the smallest OS Config builds and starts. One autostart
 * task and no alarm, event or hook: TaskMain running is the verdict.
 */
#include "Os.h"
#include "ModuleTest.h"

int main(void)
{
    ModuleTest_Log("os-minimal: starting OS");
    StartOS(OSDEFAULTAPPMODE);

    /* StartOS() does not return. */
    ModuleTest_Fail("StartOS returned");
    ModuleTest_Finish();
}

TASK(TaskMain)
{
    ModuleTest_Log("os-minimal: TaskMain running");
    ModuleTest_Finish();
}
