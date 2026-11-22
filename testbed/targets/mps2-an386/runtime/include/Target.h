/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Target Services for Applications: the small, board-independent interface every
 * Target implements (console output, ending the run). Applications and the Module
 * Test Library depend on this header only, never on board registers.
 */
#ifndef TARGET_H
#define TARGET_H

#include "Std_Types.h"

/** Write a NUL-terminated string to the console (blocking, polled). */
void Target_ConsoleWrite(const char* text);

/** End the run with an exit status (0 = pass). On emulated Targets the emulator exits. */
void Target_Exit(uint32 status) __attribute__((noreturn));

#endif /* TARGET_H */
