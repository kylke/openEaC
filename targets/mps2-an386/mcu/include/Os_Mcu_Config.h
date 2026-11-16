/* SPDX-License-Identifier: Apache-2.0 */
/* MCU Layer — mps2-an386: interrupt controller and MPU dimensions. */
#ifndef OS_MCU_CONFIG_H
#define OS_MCU_CONFIG_H

#include "Os_Types.h"

/* Highest exception number: 16 system exceptions + 32 external IRQs on QEMU's mps2. */
#define OS_MCU_NVIC_NUM           (47U)
#define OS_MCU_NVIC_PRIO_BITS     (4U)
/* VTOR alignment: the (OS_MCU_NVIC_NUM + 1) word table rounded up to a power of two. */
#define OS_MCU_NVIC_VECTOR_ALIGNE (256U)
/* CPUID of QEMU's cortex-m4 (r0p0). */
#define OS_MCU_SCB_CPUID_VALUE    (0x410FC240U)

/* Use the Cortex-M core MPU (Port code), 8 regions on Cortex-M4. */
#define OS_MCU_EXTERNAL_MPU_USED       (FALSE)
#define OS_MCU_CFG_REGION_NUM          (8U)
#define OS_MCU_MPU_REGION_USEMAX_NUM   (4U)
#define OS_MCU_NONCACHEABLE_REGION_NUM (0xFFU)

#define OS_START_SEC_CODE
#include "Os_MemMap.h"
extern Os_CoreIdType Os_Hal_GetCoreID(void);
#define OS_STOP_SEC_CODE
#include "Os_MemMap.h"

#endif /* OS_MCU_CONFIG_H */
