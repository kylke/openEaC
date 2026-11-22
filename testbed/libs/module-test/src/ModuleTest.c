/* SPDX-License-Identifier: Apache-2.0 */
#include "ModuleTest.h"
#include "Target.h"

static uint32 ModuleTest_FailureCount = 0U;

static void ModuleTest_WriteDecimal(uint32 value)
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

void ModuleTest_Log(const char* text)
{
    Target_ConsoleWrite(text);
    Target_ConsoleWrite("\n");
}

void ModuleTest_LogValue(const char* label, uint32 value)
{
    Target_ConsoleWrite(label);
    ModuleTest_WriteDecimal(value);
    Target_ConsoleWrite("\n");
}

void ModuleTest_Check(boolean cond, const char* what, const char* file, uint32 line)
{
    if (cond == FALSE)
    {
        ModuleTest_FailureCount++;
        Target_ConsoleWrite("CHECK FAILED: ");
        Target_ConsoleWrite(what);
        Target_ConsoleWrite(" (");
        Target_ConsoleWrite(file);
        Target_ConsoleWrite(":");
        ModuleTest_WriteDecimal(line);
        Target_ConsoleWrite(")\n");
    }
}

void ModuleTest_Fail(const char* why)
{
    ModuleTest_FailureCount++;
    Target_ConsoleWrite("FAILED: ");
    ModuleTest_Log(why);
}

boolean ModuleTest_HasFailed(void)
{
    return (ModuleTest_FailureCount != 0U) ? TRUE : FALSE;
}

void ModuleTest_Finish(void)
{
    if (ModuleTest_FailureCount == 0U)
    {
        ModuleTest_Log("MODULE TEST PASS");
        Target_Exit(0U);
    }
    ModuleTest_LogValue("MODULE TEST FAIL, failures: ", ModuleTest_FailureCount);
    Target_Exit(1U);
}
