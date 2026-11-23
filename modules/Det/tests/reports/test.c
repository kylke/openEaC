/* SPDX-License-Identifier: Apache-2.0 */
/*
 * det-reports Module Test: the Default Error Tracer on its own, without an OS.
 *
 *   1. Reports before Det_Init and before Det_Start are ignored.
 *   2. Development errors reach both hooks, in configured order, with the
 *      reported ids; a hook returning E_NOT_OK keeps execution going.
 *   3. Runtime errors and transient faults reach DetReports_All only.
 *   4. Det_GetVersionInfo works, and reports DET_E_PARAM_POINTER for NULL.
 *   5. A development error no hook objects to stops execution: Det calls
 *      DetReports_Halt, which gives the verdict. It is the only way the run ends.
 */
#include "Det.h"
#include "Det_Externals.h"
#include "ModuleTest.h"

#define DET_REPORTS_MODULE_ID 4096U
#define DET_REPORTS_MAX_CALLS 4U

typedef struct
{
    uint8  hook; /* 1: DetReports_All, 2: DetReports_DevelopmentOnly */
    uint16 moduleId;
    uint8  instanceId;
    uint8  apiId;
    uint8  errorId;
} DetReports_CallType;

static DetReports_CallType DetReports_Calls[DET_REPORTS_MAX_CALLS];
static uint32              DetReports_CallCount = 0U;
/* What the hooks return: E_NOT_OK keeps Det from halting on development errors. */
static Std_ReturnType DetReports_HookResult   = E_NOT_OK;
static boolean        DetReports_HaltExpected = FALSE;

static Std_ReturnType DetReports_Record(uint8 hook, uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    if (DetReports_CallCount < DET_REPORTS_MAX_CALLS)
    {
        DetReports_Calls[DetReports_CallCount].hook       = hook;
        DetReports_Calls[DetReports_CallCount].moduleId   = moduleId;
        DetReports_Calls[DetReports_CallCount].instanceId = instanceId;
        DetReports_Calls[DetReports_CallCount].apiId      = apiId;
        DetReports_Calls[DetReports_CallCount].errorId    = errorId;
    }
    DetReports_CallCount++;
    return DetReports_HookResult;
}

Std_ReturnType DetReports_All(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    return DetReports_Record(1U, moduleId, instanceId, apiId, errorId);
}

Std_ReturnType DetReports_DevelopmentOnly(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    return DetReports_Record(2U, moduleId, instanceId, apiId, errorId);
}

void DetReports_Halt(void)
{
    ModuleTest_Log("det-reports: Det halted");
    MODULE_TEST_CHECK(DetReports_HaltExpected == TRUE);
    MODULE_TEST_CHECK(DetReports_CallCount == 2U);
    ModuleTest_Finish();
}

static boolean
    DetReports_CallIs(uint32 index, uint8 hook, uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    const DetReports_CallType* call = &DetReports_Calls[index];
    return ((call->hook == hook) && (call->moduleId == moduleId) && (call->instanceId == instanceId)
            && (call->apiId == apiId) && (call->errorId == errorId))
               ? TRUE
               : FALSE;
}

static void DetReports_Reset(void)
{
    DetReports_CallCount = 0U;
}

int main(void)
{
    Std_VersionInfoType version = {0};

    ModuleTest_Log("det-reports: reports before Det_Init and Det_Start are ignored");
    (void)Det_ReportError(DET_REPORTS_MODULE_ID, 0U, 1U, 1U);
    Det_Init(&Det_Config);
    (void)Det_ReportRuntimeError(DET_REPORTS_MODULE_ID, 0U, 1U, 1U);
    MODULE_TEST_CHECK(DetReports_CallCount == 0U);
    Det_Start();

    ModuleTest_Log("det-reports: development error, both hooks, in order");
    (void)Det_ReportError(DET_REPORTS_MODULE_ID, 1U, 2U, 3U);
    MODULE_TEST_CHECK(DetReports_CallCount == 2U);
    MODULE_TEST_CHECK(DetReports_CallIs(0U, 1U, DET_REPORTS_MODULE_ID, 1U, 2U, 3U));
    MODULE_TEST_CHECK(DetReports_CallIs(1U, 2U, DET_REPORTS_MODULE_ID, 1U, 2U, 3U));

    ModuleTest_Log("det-reports: runtime error and transient fault, DetReports_All only");
    DetReports_Reset();
    (void)Det_ReportRuntimeError(DET_REPORTS_MODULE_ID, 0U, 4U, 5U);
    (void)Det_ReportTransientFault(DET_REPORTS_MODULE_ID, 0U, 6U, 7U);
    MODULE_TEST_CHECK(DetReports_CallCount == 2U);
    MODULE_TEST_CHECK(DetReports_CallIs(0U, 1U, DET_REPORTS_MODULE_ID, 0U, 4U, 5U));
    MODULE_TEST_CHECK(DetReports_CallIs(1U, 1U, DET_REPORTS_MODULE_ID, 0U, 6U, 7U));

    ModuleTest_Log("det-reports: version info");
    DetReports_Reset();
    Det_GetVersionInfo(&version);
    MODULE_TEST_CHECK(version.vendorID == DET_VENDOR_ID);
    MODULE_TEST_CHECK(version.moduleID == DET_MODULE_ID);
    Det_GetVersionInfo(NULL_PTR);
    MODULE_TEST_CHECK(DetReports_CallCount == 2U);
    MODULE_TEST_CHECK(
        DetReports_CallIs(0U, 1U, DET_MODULE_ID, DET_INSTANCE_ID, DET_SID_GETVERSIONINFO, DET_E_PARAM_POINTER));

    ModuleTest_Log("det-reports: unhandled development error halts");
    DetReports_Reset();
    DetReports_HookResult   = E_OK;
    DetReports_HaltExpected = TRUE;
    (void)Det_ReportError(DET_REPORTS_MODULE_ID, 0U, 8U, 9U);

    ModuleTest_Fail("Det_ReportError returned instead of halting");
    ModuleTest_Finish();
}
