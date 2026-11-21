/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Schedule Manager interface of Com. Its exclusive areas protect data shared
 * between the Application's API calls, the main functions and the PduR
 * callbacks: they block every interrupt through the OS (nestable).
 */
#ifndef SCHM_COM_H
#define SCHM_COM_H

#include "Os.h"

#define SchM_Enter_Com_Context()        SuspendAllInterrupts()
#define SchM_Exit_Com_Context()         ResumeAllInterrupts()
#define SchM_Enter_Com_MultiCore_Lock() SuspendAllInterrupts()
#define SchM_Exit_Com_MultiCore_Lock()  ResumeAllInterrupts()

#endif /* SCHM_COM_H */
