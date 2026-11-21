/* SPDX-License-Identifier: Apache-2.0 */
/* MCU Layer — mps2-an386: hardware-dependent OS types. */
#ifndef OS_HAL_TYPES_H
#define OS_HAL_TYPES_H

#include "Std_Types.h"
#include "Os_Debug_Cfg.h"
#include "Os_Cfg_S.h"

#define OS_DATA_REG_NUM (4UL)
#define OS_FPU_REG_NUM  (17UL)

typedef uint32        Os_HalMsrType;
typedef Os_HalMsrType Os_ArchMsrType;

#if (TRUE == CFG_FAULT_MANAGEMENT_ENABLE)
typedef uint32 Os_RegisterType;

struct Os_ExceptionContextType_Tag
{
    uint32 GeneralRegisters[OS_DATA_REG_NUM]; /* r0-r3 */
#if (OS_CFG_ASM_FPU_ENABLE == TRUE)
    uint32 GeneralFpuRegister[OS_FPU_REG_NUM]; /* s0-s15, fpscr */
#endif
    uint32 Ra;
    uint32 Psw;
    uint32 Sp;
    uint32 ExceptionSource;
    uint32 CFSR;
};
typedef struct Os_ExceptionContextType_Tag Os_ExceptionContextType;
typedef Os_ExceptionContextType*           Os_ExceptionContextRefType;
typedef Os_ExceptionContextType            Os_TrapRegsType;
#endif /* TRUE == CFG_FAULT_MANAGEMENT_ENABLE */

#endif /* OS_HAL_TYPES_H */
