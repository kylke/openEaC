/* SPDX-License-Identifier: Apache-2.0 */
/*
 * A Module Test that fails: one check passes, one fails, and one failure is
 * recorded unconditionally. verdict.cmake checks how the run ends.
 */
#include "ModuleTest.h"

int main(void)
{
    MODULE_TEST_CHECK(1u == 1u);
    if (ModuleTest_HasFailed() != FALSE)
    {
        ModuleTest_Log("HasFailed before any failure");
    }
    MODULE_TEST_CHECK(1u == 2u);
    ModuleTest_Fail("on purpose");
    if (ModuleTest_HasFailed() == TRUE)
    {
        ModuleTest_Log("HasFailed after a failure");
    }
    ModuleTest_LogValue("zero: ", 0u);
    ModuleTest_LogValue("largest: ", 4294967295u);
    ModuleTest_Finish();
}
