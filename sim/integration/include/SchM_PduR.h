/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Schedule Manager interface of PduR: its exclusive areas block every
 * interrupt through the OS (nestable), like Com's.
 */
#ifndef SCHM_PDUR_H
#define SCHM_PDUR_H

#include "Os.h"

#define SchM_Enter_PduR_ExclusiveArea_Init()  SuspendAllInterrupts()
#define SchM_Exit_PduR_ExclusiveArea_Init()   ResumeAllInterrupts()
#define SchM_Enter_PduR_ExclusiveArea_Route() SuspendAllInterrupts()
#define SchM_Exit_PduR_ExclusiveArea_Route()  ResumeAllInterrupts()
#define SchM_Enter_PduR_ExclusiveArea_Group() SuspendAllInterrupts()
#define SchM_Exit_PduR_ExclusiveArea_Group()  ResumeAllInterrupts()

#endif /* SCHM_PDUR_H */
