/* SPDX-License-Identifier: Apache-2.0 */
/*
 * CAN driver of the simulated bus: see Can.h and CanSim.h. No interrupts:
 * everything happens in the caller's context.
 *
 * The Os Config installs ISRs for the controller's interrupts (target.star,
 * adr/0008); with the Scenario as far end the UART is never enabled, so they
 * never run.
 */
#include "CanSim.h"
#include "CanIf_Cbk.h"

typedef struct
{
    CanSim_FrameType frame;
    PduIdType        swPduHandle;
} CanSim_TxSlotType;

const Can_ConfigType Can_Config = {0u};

static Can_ControllerStateType CanSim_State = CAN_CS_UNINIT;
static CanSim_TxSlotType       CanSim_Tx[CAN_SIM_TX_DEPTH];
static uint8                   CanSim_TxHead  = 0u;
static uint8                   CanSim_TxCount = 0u;

void Can_Init(const Can_ConfigType* Config)
{
    (void)Config;
    CanSim_State   = CAN_CS_STOPPED;
    CanSim_TxHead  = 0u;
    CanSim_TxCount = 0u;
}

Std_ReturnType Can_SetControllerMode(uint8 Controller, Can_ControllerStateType Transition)
{
    Std_ReturnType result = E_NOT_OK;
    if ((Controller == CAN_SIM_CONTROLLER) && (CanSim_State != CAN_CS_UNINIT) && (Transition != CAN_CS_UNINIT))
    {
        CanSim_State = Transition;
        if (Transition != CAN_CS_STARTED)
        {
            /* Frames not yet on the bus are lost. */
            CanSim_TxCount = 0u;
        }
        CanIf_ControllerModeIndication(Controller, Transition);
        result = E_OK;
    }
    return result;
}

Std_ReturnType Can_Write(Can_HwHandleType Hth, const Can_PduType* PduInfo)
{
    Std_ReturnType result = E_NOT_OK;
    if ((Hth == CAN_SIM_HTH) && (CanSim_State == CAN_CS_STARTED) && (PduInfo->length <= 8u))
    {
        if (CanSim_TxCount == CAN_SIM_TX_DEPTH)
        {
            result = CAN_BUSY;
        }
        else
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
    }
    return result;
}

Std_ReturnType Can_GetControllerErrorState(uint8 ControllerId, Can_ErrorStateType* ErrorStatePtr)
{
    (void)ControllerId;
    *ErrorStatePtr = CAN_ERRORSTATE_ACTIVE;
    return E_OK;
}

Std_ReturnType Can_GetControllerRxErrorCounter(uint8 ControllerId, uint8* RxErrorCounterPtr)
{
    (void)ControllerId;
    *RxErrorCounterPtr = 0u;
    return E_OK;
}

Std_ReturnType Can_GetControllerTxErrorCounter(uint8 ControllerId, uint8* TxErrorCounterPtr)
{
    (void)ControllerId;
    *TxErrorCounterPtr = 0u;
    return E_OK;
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
        CanIf_TxConfirmation(slot->swPduHandle);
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
    Std_ReturnType result = E_NOT_OK;
    if ((CanSim_State == CAN_CS_STARTED) && (length <= 8u))
    {
        uint8 sdu[8];
        for (uint8 i = 0u; i < length; i++)
        {
            sdu[i] = data[i];
        }
        const Can_HwType  mailbox = {.CanId = id, .Hoh = CAN_SIM_HRH, .ControllerId = CAN_SIM_CONTROLLER};
        const PduInfoType pdu     = {.SduDataPtr = sdu, .MetaDataPtr = NULL_PTR, .SduLength = length};
        CanIf_RxIndication(&mailbox, &pdu);
        result = E_OK;
    }
    return result;
}

void Can_CAN0_RxInterrupt(void);
void Can_CAN0_TxInterrupt(void);

void Can_CAN0_RxInterrupt(void) {}

void Can_CAN0_TxInterrupt(void) {}
