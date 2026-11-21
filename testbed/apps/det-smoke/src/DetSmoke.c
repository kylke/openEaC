/* SPDX-License-Identifier: Apache-2.0 */
/*
 * det-smoke Scenario: the Default Error Tracer on its own, without an OS.
 *
 *   1. Reports before Det_Init and before Det_Start are ignored.
 *   2. Development errors reach both hooks, in configured order, with the
 *      reported ids; a hook returning E_NOT_OK keeps execution going.
 *   3. Runtime errors and transient faults reach DetSmoke_All only.
 *   4. Det_GetVersionInfo works, and reports DET_E_PARAM_POINTER for NULL.
 *   5. A development error no hook objects to stops execution: Det calls
 *      DetSmoke_Halt, which gives the verdict. It is the only way the run ends.
 */
#include "Det.h"
#include "Det_Externals.h"
#include "Scenario.h"

#define DET_SMOKE_MODULE_ID 4096U
#define DET_SMOKE_MAX_CALLS 4U

typedef struct
{
    uint8  hook; /* 1: DetSmoke_All, 2: DetSmoke_DevelopmentOnly */
    uint16 moduleId;
    uint8  instanceId;
    uint8  apiId;
    uint8  errorId;
} DetSmoke_CallType;

static DetSmoke_CallType DetSmoke_Calls[DET_SMOKE_MAX_CALLS];
static uint32            DetSmoke_CallCount = 0U;
/* What the hooks return: E_NOT_OK keeps Det from halting on development errors. */
static Std_ReturnType DetSmoke_HookResult   = E_NOT_OK;
static boolean        DetSmoke_HaltExpected = FALSE;

static Std_ReturnType DetSmoke_Record(uint8 hook, uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    if (DetSmoke_CallCount < DET_SMOKE_MAX_CALLS)
    {
        DetSmoke_Calls[DetSmoke_CallCount].hook       = hook;
        DetSmoke_Calls[DetSmoke_CallCount].moduleId   = moduleId;
        DetSmoke_Calls[DetSmoke_CallCount].instanceId = instanceId;
        DetSmoke_Calls[DetSmoke_CallCount].apiId      = apiId;
        DetSmoke_Calls[DetSmoke_CallCount].errorId    = errorId;
    }
    DetSmoke_CallCount++;
    return DetSmoke_HookResult;
}

Std_ReturnType DetSmoke_All(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    return DetSmoke_Record(1U, moduleId, instanceId, apiId, errorId);
}

Std_ReturnType DetSmoke_DevelopmentOnly(uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    return DetSmoke_Record(2U, moduleId, instanceId, apiId, errorId);
}

void DetSmoke_Halt(void)
{
    Scenario_Log("det-smoke: Det halted");
    SCENARIO_CHECK(DetSmoke_HaltExpected == TRUE);
    SCENARIO_CHECK(DetSmoke_CallCount == 2U);
    Scenario_Finish();
}

static boolean DetSmoke_CallIs(uint32 index, uint8 hook, uint16 moduleId, uint8 instanceId, uint8 apiId, uint8 errorId)
{
    const DetSmoke_CallType* call = &DetSmoke_Calls[index];
    return ((call->hook == hook) && (call->moduleId == moduleId) && (call->instanceId == instanceId)
            && (call->apiId == apiId) && (call->errorId == errorId))
               ? TRUE
               : FALSE;
}

static void DetSmoke_Reset(void)
{
    DetSmoke_CallCount = 0U;
}

int main(void)
{
    Std_VersionInfoType version = {0};

    Scenario_Log("det-smoke: reports before Det_Init and Det_Start are ignored");
    (void)Det_ReportError(DET_SMOKE_MODULE_ID, 0U, 1U, 1U);
    Det_Init(&Det_Config);
    (void)Det_ReportRuntimeError(DET_SMOKE_MODULE_ID, 0U, 1U, 1U);
    SCENARIO_CHECK(DetSmoke_CallCount == 0U);
    Det_Start();

    Scenario_Log("det-smoke: development error, both hooks, in order");
    (void)Det_ReportError(DET_SMOKE_MODULE_ID, 1U, 2U, 3U);
    SCENARIO_CHECK(DetSmoke_CallCount == 2U);
    SCENARIO_CHECK(DetSmoke_CallIs(0U, 1U, DET_SMOKE_MODULE_ID, 1U, 2U, 3U));
    SCENARIO_CHECK(DetSmoke_CallIs(1U, 2U, DET_SMOKE_MODULE_ID, 1U, 2U, 3U));

    Scenario_Log("det-smoke: runtime error and transient fault, DetSmoke_All only");
    DetSmoke_Reset();
    (void)Det_ReportRuntimeError(DET_SMOKE_MODULE_ID, 0U, 4U, 5U);
    (void)Det_ReportTransientFault(DET_SMOKE_MODULE_ID, 0U, 6U, 7U);
    SCENARIO_CHECK(DetSmoke_CallCount == 2U);
    SCENARIO_CHECK(DetSmoke_CallIs(0U, 1U, DET_SMOKE_MODULE_ID, 0U, 4U, 5U));
    SCENARIO_CHECK(DetSmoke_CallIs(1U, 1U, DET_SMOKE_MODULE_ID, 0U, 6U, 7U));

    Scenario_Log("det-smoke: version info");
    DetSmoke_Reset();
    Det_GetVersionInfo(&version);
    SCENARIO_CHECK(version.vendorID == DET_VENDOR_ID);
    SCENARIO_CHECK(version.moduleID == DET_MODULE_ID);
    Det_GetVersionInfo(NULL_PTR);
    SCENARIO_CHECK(DetSmoke_CallCount == 2U);
    SCENARIO_CHECK(
        DetSmoke_CallIs(0U, 1U, DET_MODULE_ID, DET_INSTANCE_ID, DET_SID_GETVERSIONINFO, DET_E_PARAM_POINTER));

    Scenario_Log("det-smoke: unhandled development error halts");
    DetSmoke_Reset();
    DetSmoke_HookResult   = E_OK;
    DetSmoke_HaltExpected = TRUE;
    (void)Det_ReportError(DET_SMOKE_MODULE_ID, 0U, 8U, 9U);

    Scenario_Fail("Det_ReportError returned instead of halting");
    Scenario_Finish();
}
