/* SPDX-License-Identifier: Apache-2.0 */
/* cansim-driver: the CanIf callbacks CanSim.c calls, played by the test (test.c). */
#ifndef CANIF_CBK_H
#define CANIF_CBK_H

#include "Can_GeneralTypes.h"

void CanIf_TxConfirmation(PduIdType CanTxPduId);
void CanIf_RxIndication(const Can_HwType* Mailbox, const PduInfoType* PduInfoPtr);
void CanIf_ControllerModeIndication(uint8 ControllerId, Can_ControllerStateType ControllerMode);

#endif /* CANIF_CBK_H */
