/* SPDX-License-Identifier: Apache-2.0 */
/* Arm semihosting ("Semihosting for AArch32 and AArch64"): Target_Host.h. */
#include "Target_Host.h"

#define TARGET_HOST_SYS_OPEN        (0x01u)
#define TARGET_HOST_SYS_WRITE       (0x05u)
#define TARGET_HOST_SYS_READ        (0x06u)
#define TARGET_HOST_SYS_GET_CMDLINE (0x15u)
#define TARGET_HOST_MODE_READ_WRITE (3u) /* fopen()'s "r+b" */

uint32 Target_HostCall(uint32 operation, void* arguments)
{
    register uint32 r0 __asm__("r0") = operation;
    register void*  r1 __asm__("r1") = arguments;
    __asm__ volatile("bkpt 0xAB" : "+r"(r0) : "r"(r1) : "memory");
    return r0;
}

Std_ReturnType Target_HostCommandLine(char* out, uint32 size)
{
    uint32 arguments[2] = {(uint32)out, size};
    return (Target_HostCall(TARGET_HOST_SYS_GET_CMDLINE, arguments) == 0u) ? E_OK : E_NOT_OK;
}

uint32 Target_HostOpen(const char* path)
{
    uint32 arguments[3] = {(uint32)path, TARGET_HOST_MODE_READ_WRITE, 0u};
    while (path[arguments[2]] != '\0')
    {
        arguments[2]++;
    }
    return Target_HostCall(TARGET_HOST_SYS_OPEN, arguments);
}

uint32 Target_HostRead(uint32 file, uint8* out, uint32 size)
{
    uint32 arguments[3] = {file, (uint32)out, size};
    uint32 not_read     = Target_HostCall(TARGET_HOST_SYS_READ, arguments);
    return (not_read <= size) ? (size - not_read) : 0u;
}

Std_ReturnType Target_HostWrite(uint32 file, const uint8* data, uint32 size)
{
    uint32 done = 0u;
    while (done < size)
    {
        uint32 left         = size - done;
        uint32 arguments[3] = {file, (uint32)&data[done], left};
        uint32 not_written  = Target_HostCall(TARGET_HOST_SYS_WRITE, arguments);
        if (not_written >= left)
        {
            return E_NOT_OK;
        }
        done += left - not_written;
    }
    return E_OK;
}
