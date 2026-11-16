/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: alarm configuration data declarations. */
#ifndef OS_ALARM_CFGDATA_H
#define OS_ALARM_CFGDATA_H

#include "Os_Types.h"

extern const Os_AlarmCfgType   Os_AlarmCfg[CFG_ALARM_MAX];
extern Os_ACBType* const       Os_ACB[CFG_ALARM_MAX];
extern const Os_AlarmIndexType Os_AlarmIdRange[OS_AUTOSAR_CORES];

#endif /* OS_ALARM_CFGDATA_H */
