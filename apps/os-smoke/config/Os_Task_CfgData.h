/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: task configuration data declarations. */
#ifndef OS_TASK_CFGDATA_H
#define OS_TASK_CFGDATA_H

#include "Os_Types.h"

extern const Os_TaskCfgType      Os_TaskCfg[CFG_TASK_MAX];
extern Os_TCBType* const         Os_TCB[CFG_TASK_MAX];
extern Os_TaskStateType          Os_TaskState[CFG_TASK_MAX];
extern const Os_TaskPropertyType Os_TaskIdRange[OS_AUTOSAR_CORES];
extern const Os_TaskType         Os_TASK_IDLE_Inf[OS_AUTOSAR_CORES];

#endif /* OS_TASK_CFGDATA_H */
