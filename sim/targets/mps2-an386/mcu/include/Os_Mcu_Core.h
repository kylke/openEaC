/* SPDX-License-Identifier: Apache-2.0 */
/* MCU Layer — mps2-an386: core management (single core). */
#ifndef OS_MCU_CORE_H
#define OS_MCU_CORE_H

#include "Os_Types.h"
#include "Os_Arch_Mpu.h"

typedef enum
{
    OS_CORE_MODE_HALT    = 0U,
    OS_CORE_MODE_RUN     = 1U,
    OS_CORE_MODE_IDLE    = 2U,
    OS_CORE_MODE_SLEEP   = 3U,
    OS_CORE_MODE_STANDBY = 4U,
    OS_CORE_MODE_UNKNOWN = 5U
} Os_CoreModeType;

#define OS_START_SEC_CODE
#include "Os_MemMap.h"
extern void            Os_Hal_CheckCPUInformation(void);
extern void            Os_Hal_StartCore(Os_CoreIdType coreId);
extern Os_CoreModeType Os_Hal_GetCoreMode(Os_CoreIdType core);
extern boolean         Os_Hal_SetCoreMode(Os_CoreIdType core, Os_CoreModeType coreMode);
extern void            Os_Hal_MultiCoreInit(Os_CoreIdType coreId);
extern Os_CoreIdType   Os_Hal_GetCoreID(void);
extern void            Os_Hal_InitCPU(void);
#define OS_STOP_SEC_CODE
#include "Os_MemMap.h"

#endif /* OS_MCU_CORE_H */
