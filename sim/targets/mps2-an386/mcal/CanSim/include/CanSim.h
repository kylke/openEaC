/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The far end of the simulated CAN bus, for Scenarios: read what the ECU sent,
 * and send it frames as another ECU would.
 *
 * A frame given to Can_Write waits in the driver until the Scenario takes it;
 * taking it completes the transmission (CanIf_TxConfirmation). The driver
 * holds CAN_SIM_TX_DEPTH frames; Can_Write returns CAN_BUSY when full.
 */
#ifndef CANSIM_H
#define CANSIM_H

#include "Can.h"

#define CAN_SIM_TX_DEPTH 8u

typedef struct
{
    Can_IdType id;
    uint8      length;
    uint8      data[8];
} CanSim_FrameType;

/* Oldest frame sent and not yet taken: E_OK and *frame filled, or E_NOT_OK if none. */
Std_ReturnType CanSim_TakeTx(CanSim_FrameType* frame);

/* Frames sent and not yet taken. */
uint8 CanSim_TxPending(void);

/* Delivers a frame to the ECU (CanIf_RxIndication): E_NOT_OK if the controller is not started. */
Std_ReturnType CanSim_Inject(Can_IdType id, const uint8* data, uint8 length);

#endif /* CANSIM_H */
