/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Stub Config — os-smoke: Port-facing configuration data declarations.
 * Included directly by Port sources (Os_Arch_Irq.c, Os_Arch_Timer.c). Must not be
 * pulled in by Os_CfgData.h: Os_Arch_Irq.h -> ... -> Os_Kernel.h -> Os_CfgData.h
 * would otherwise reach Os_IntInstallType before the Port has defined it.
 */
#ifndef OS_CORE_CFGDATA_H
#define OS_CORE_CFGDATA_H

#include "Os_Types.h"
#include "Os_Interrupt_CfgData.h"
#include "Os_Arch_Irq.h"

/* Interrupt sources to install (handler + priority), indexed by ISR id. */
extern const Os_IntInstallType Os_IntInstall[CFG_ISR_MAX];
/* SysTick reload value per core (timer ticks per OS tick). */
extern const uint32 Os_SysTimerValue[OS_AUTOSAR_CORES];

#endif /* OS_CORE_CFGDATA_H */
