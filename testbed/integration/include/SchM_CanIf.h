/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Schedule Manager interface of CanIf: its exclusive area blocks every
 * interrupt through the OS (nestable), like Com's.
 */
#ifndef SCHM_CANIF_H
#define SCHM_CANIF_H

#include "Os.h"

#define SchM_Enter_CanIf_ExclusiveArea_Channel() SuspendAllInterrupts()
#define SchM_Exit_CanIf_ExclusiveArea_Channel()  ResumeAllInterrupts()

#endif /* SCHM_CANIF_H */
