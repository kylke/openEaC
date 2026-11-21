/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Scenario Library: on-target checks and a single pass/fail verdict.
 *
 * A Scenario records failed checks as it runs and ends with Scenario_Finish(),
 * which prints the verdict and ends the run through the Target (exit status 0 on
 * pass, 1 on fail). Depends only on Target.h, so it works on every Target.
 */
#ifndef SCENARIO_H
#define SCENARIO_H

#include "Std_Types.h"

/** Print a line to the console. */
void Scenario_Log(const char* text);

/** Print "<label><value>" with value in decimal. */
void Scenario_LogValue(const char* label, uint32 value);

/** Record a failure (and print it) when cond is FALSE. */
void Scenario_Check(boolean cond, const char* what, const char* file, uint32 line);

#define SCENARIO_CHECK(cond) Scenario_Check(((cond) ? TRUE : FALSE), #cond, __FILE__, (uint32)__LINE__)

/** Record an unconditional failure. */
void Scenario_Fail(const char* why);

/** TRUE once any check failed. */
boolean Scenario_HasFailed(void);

/** Print the verdict and end the run. */
void Scenario_Finish(void) __attribute__((noreturn));

#endif /* SCENARIO_H */
