/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: interrupt configuration data declarations. */
#ifndef OS_INTERRUPT_CFGDATA_H
#define OS_INTERRUPT_CFGDATA_H

#include "Os_Types.h"

extern const Os_IsrCfgType      Os_IsrCfg[CFG_ISR_MAX];
extern const Os_IsrPropertyType Os_IsrIdRange[OS_AUTOSAR_CORES];
/* MSP used while a category 2 ISR runs, indexed by ISR id. */
extern const Os_StackType Os_ISR2Stack[CFG_ISR_MAX];
extern Os_IsrType* const  Os_SysIsrNestQueue_Inf[OS_AUTOSAR_CORES];
extern const uint16       Os_CfgIsrMax_Inf[OS_AUTOSAR_CORES];
extern const uint16       Os_CfgIsr2Max_Inf[OS_AUTOSAR_CORES];
/* Interrupt priority level that masks every category 2 ISR. */
extern const Os_IPLType Os_CfgIsr2ExcludeTplMax_Inf[OS_AUTOSAR_CORES];

#endif /* OS_INTERRUPT_CFGDATA_H */
