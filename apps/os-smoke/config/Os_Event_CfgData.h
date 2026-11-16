/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: event configuration data declarations. */
#ifndef OS_EVENT_CFGDATA_H
#define OS_EVENT_CFGDATA_H

#include "Os_Types.h"

/* One event control block per task; NULL_PTR for basic tasks. */
extern Os_ECBType* const Os_ECB[CFG_TASK_MAX];

#endif /* OS_EVENT_CFGDATA_H */
