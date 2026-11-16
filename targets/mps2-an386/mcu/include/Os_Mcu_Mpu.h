/* SPDX-License-Identifier: Apache-2.0 */
/* MCU Layer — mps2-an386: memory map used by memory protection (not enabled yet). */
#ifndef OS_MCU_MPU_H
#define OS_MCU_MPU_H

#include "Std_Types.h"

/* QEMU mps2-an386: SSRAM1 (code) at 0x0, SSRAM2/3 (data) at 0x20000000, 4 MiB each. */
#define OS_FLASH_START (0x00000000u)
#define OS_FLASH_END   (0x003FFFFFu)
#define OS_SRAM_START  (0x20000000u)
#define OS_SRAM_END    (0x203FFFFFu)

#define RODATA_START ((uint8*)OS_FLASH_START)
#define RODATA_END   ((uint8*)OS_FLASH_END)

#endif /* OS_MCU_MPU_H */
