/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: counter configuration data declarations. */
#ifndef OS_COUNTER_CFGDATA_H
#define OS_COUNTER_CFGDATA_H

#include "Os_Types.h"

extern const Os_CounterCfgType   Os_CounterCfg[CFG_COUNTER_MAX];
extern Os_CCBType* const         Os_CCB[CFG_COUNTER_MAX];
extern const Os_CounterRangeType Os_CounterRange[OS_AUTOSAR_CORES];

#endif /* OS_COUNTER_CFGDATA_H */
