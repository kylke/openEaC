/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Far end for Scenarios (CanSim.h): the bus stays inside the ELF and the
 * Scenario is the other ECU. Everything happens in the caller's context.
 *
 * The Os Config installs ISRs for the controller's interrupts (target.star); this
 * far end never enables the UART, so they never run.
 */
#include "CanSim.h"
#include "CanSim_FarEnd.h"

typedef struct
{
    CanSim_FrameType frame;
    PduIdType        swPduHandle;
} CanSim_TxSlotType;

static CanSim_TxSlotType CanSim_Tx[CAN_SIM_TX_DEPTH];
static uint8             CanSim_TxHead  = 0u;
static uint8             CanSim_TxCount = 0u;

void CanSim_FarEndInit(void)
{
    CanSim_TxHead  = 0u;
    CanSim_TxCount = 0u;
}

void CanSim_FarEndFlush(void)
{
    CanSim_TxCount = 0u;
}

Std_ReturnType CanSim_FarEndWrite(const Can_PduType* PduInfo)
{
    Std_ReturnType result = CAN_BUSY;
    if (CanSim_TxCount < CAN_SIM_TX_DEPTH)
    {
        CanSim_TxSlotType* slot = &CanSim_Tx[(CanSim_TxHead + CanSim_TxCount) % CAN_SIM_TX_DEPTH];
        slot->frame.id          = PduInfo->id;
        slot->frame.length      = PduInfo->length;
        for (uint8 i = 0u; i < PduInfo->length; i++)
        {
            slot->frame.data[i] = PduInfo->sdu[i];
        }
        slot->swPduHandle = PduInfo->swPduHandle;
        CanSim_TxCount++;
        result = E_OK;
    }
    return result;
}

Std_ReturnType CanSim_TakeTx(CanSim_FrameType* frame)
{
    Std_ReturnType result = E_NOT_OK;
    if (CanSim_TxCount > 0u)
    {
        const CanSim_TxSlotType* slot = &CanSim_Tx[CanSim_TxHead];
        *frame                        = slot->frame;
        CanSim_TxHead                 = (uint8)((CanSim_TxHead + 1u) % CAN_SIM_TX_DEPTH);
        CanSim_TxCount--;
        CanSim_Confirm(slot->swPduHandle);
        result = E_OK;
    }
    return result;
}

uint8 CanSim_TxPending(void)
{
    return CanSim_TxCount;
}

Std_ReturnType CanSim_Inject(Can_IdType id, const uint8* data, uint8 length)
{
    return CanSim_Receive(id, data, length);
}

void Can_CAN0_RxInterrupt(void);
void Can_CAN0_TxInterrupt(void);

void Can_CAN0_RxInterrupt(void)
{
}

void Can_CAN0_TxInterrupt(void)
{
}
