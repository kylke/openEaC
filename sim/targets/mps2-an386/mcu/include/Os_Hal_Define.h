/* SPDX-License-Identifier: Apache-2.0 */
/*
 * MCU Layer — mps2-an386 (QEMU, Cortex-M4).
 * Aggregates the Port (Upstream ARMV7/CortexM) and MCU Layer headers; this is the
 * single header the kernel includes to reach the hardware adaptation.
 */
#ifndef OS_HAL_DEFINE_H
#define OS_HAL_DEFINE_H

#include "Os_Arch_Define.h"
#include "Os_Arch_Irq.h"
#include "Os_Arch_Trap.h"
#include "Os_Arch_Timer.h"
#include "Os_Arch_Processor.h"
#include "Os_Hal_Types.h"
#include "Os_Mcu_Core.h"
#include "Os_Mcu_Irq.h"
#include "Os_Mcu_Timer.h"
#include "Os_Mcu_Mpu.h"

#endif /* OS_HAL_DEFINE_H */
