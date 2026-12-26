/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The host computer's files, for the drivers of an emulated Target: Arm
 * semihosting (QEMU: -semihosting-config enable=on). The emulator and its clock
 * stand still until each call returns. Without semihosting, a call is a fault.
 */
#ifndef TARGET_HOST_H
#define TARGET_HOST_H

#include "Std_Types.h"

#define TARGET_HOST_NO_FILE (0xFFFFFFFFu)

/** One semihosting call; returns its result. */
uint32 Target_HostCall(uint32 operation, void* arguments);

/** The command line the emulator was started with, NUL-terminated: E_NOT_OK if longer than size - 1. */
Std_ReturnType Target_HostCommandLine(char* out, uint32 size);

/** Opens an existing file for reading and writing: its handle, or TARGET_HOST_NO_FILE. */
uint32 Target_HostOpen(const char* path);

/** Waits for bytes and reads up to size of them: how many, 0 at the end of the file or on an error. */
uint32 Target_HostRead(uint32 file, uint8* out, uint32 size);

/** Writes all bytes, waiting for room: E_NOT_OK on an error. */
Std_ReturnType Target_HostWrite(uint32 file, const uint8* data, uint32 size);

#endif /* TARGET_HOST_H */
