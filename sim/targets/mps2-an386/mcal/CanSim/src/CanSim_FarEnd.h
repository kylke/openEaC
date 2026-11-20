/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Between the simulated CAN controller (CanSim.c) and the far end of its bus,
 * picked per Application by the build (adr/0008):
 *   CanSim_Scenario.c  the Scenario, inside the ELF (CanSim.h)
 *   CanSim_Channel.c   a Bus Channel, out of the emulator (spec/bus-channel.md)
 */
#ifndef CANSIM_FAREND_H
#define CANSIM_FAREND_H

#include "Can.h"
#include "ComStack_Types.h"

/* ---- provided by the far end, called by the controller --------------------- */

/* Can_Init: the far end starts empty. */
void CanSim_FarEndInit(void);

/* The controller left STARTED: frames not yet on the bus are dropped, unconfirmed. */
void CanSim_FarEndFlush(void);

/* A started controller sends a frame (length <= 8): E_OK, or CAN_BUSY when the far
 * end holds no more frames. The far end confirms it with CanSim_Confirm. */
Std_ReturnType CanSim_FarEndWrite(const Can_PduType* PduInfo);

/* ---- provided by the controller, called by the far end --------------------- */

/* The frame written with swPduHandle is on the bus (CanIf_TxConfirmation). */
void CanSim_Confirm(PduIdType swPduHandle);

/* A frame from the bus (CanIf_RxIndication): E_NOT_OK if the controller is not
 * started or the frame is longer than 8 bytes. */
Std_ReturnType CanSim_Receive(Can_IdType id, const uint8* data, uint8 length);

#endif /* CANSIM_FAREND_H */
