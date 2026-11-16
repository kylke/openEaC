/* SPDX-License-Identifier: Apache-2.0 */
#include "Scenario.h"
#include "Target.h"

static uint32 Scenario_FailureCount = 0U;

static void Scenario_WriteDecimal(uint32 value)
{
    char   digits[11];
    uint32 index = (uint32)sizeof(digits) - 1U;

    digits[index] = '\0';
    do
    {
        index--;
        digits[index] = (char)('0' + (value % 10U));
        value /= 10U;
    } while ((value != 0U) && (index > 0U));

    Target_ConsoleWrite(&digits[index]);
}

void Scenario_Log(const char* text)
{
    Target_ConsoleWrite(text);
    Target_ConsoleWrite("\n");
}

void Scenario_LogValue(const char* label, uint32 value)
{
    Target_ConsoleWrite(label);
    Scenario_WriteDecimal(value);
    Target_ConsoleWrite("\n");
}

void Scenario_Check(boolean cond, const char* what, const char* file, uint32 line)
{
    if (cond == FALSE)
    {
        Scenario_FailureCount++;
        Target_ConsoleWrite("CHECK FAILED: ");
        Target_ConsoleWrite(what);
        Target_ConsoleWrite(" (");
        Target_ConsoleWrite(file);
        Target_ConsoleWrite(":");
        Scenario_WriteDecimal(line);
        Target_ConsoleWrite(")\n");
    }
}

void Scenario_Fail(const char* why)
{
    Scenario_FailureCount++;
    Target_ConsoleWrite("FAILED: ");
    Scenario_Log(why);
}

boolean Scenario_HasFailed(void)
{
    return (Scenario_FailureCount != 0U) ? TRUE : FALSE;
}

void Scenario_Finish(void)
{
    if (Scenario_FailureCount == 0U)
    {
        Scenario_Log("SCENARIO PASS");
        Target_Exit(0U);
    }
    Scenario_LogValue("SCENARIO FAIL, failures: ", Scenario_FailureCount);
    Target_Exit(1U);
}
