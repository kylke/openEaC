/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Module Test Library: on-target checks and a single pass/fail verdict.
 *
 * A Module Test records failed checks as it runs and ends with ModuleTest_Finish(),
 * which prints the verdict and ends the run through the Target (exit status 0 on
 * pass, 1 on fail). Depends only on Target.h, so it works on every Target.
 */
#ifndef MODULE_TEST_H
#define MODULE_TEST_H

#include "Std_Types.h"

/** Print a line to the console. */
void ModuleTest_Log(const char* text);

/** Print "<label><value>" with value in decimal. */
void ModuleTest_LogValue(const char* label, uint32 value);

/** Record a failure (and print it) when cond is FALSE. */
void ModuleTest_Check(boolean cond, const char* what, const char* file, uint32 line);

#define MODULE_TEST_CHECK(cond) ModuleTest_Check(((cond) ? TRUE : FALSE), #cond, __FILE__, (uint32)__LINE__)

/** Record an unconditional failure. */
void ModuleTest_Fail(const char* why);

/** TRUE once any check failed. */
boolean ModuleTest_HasFailed(void);

/** Print the verdict and end the run. */
void ModuleTest_Finish(void) __attribute__((noreturn));

#endif /* MODULE_TEST_H */
