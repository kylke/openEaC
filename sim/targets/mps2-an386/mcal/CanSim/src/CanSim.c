/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Simulated CAN controller: the AUTOSAR CAN Driver API (Can.h) on top of a far
 * end (CanSim_FarEnd.h), which carries the frames.
 */
#include "CanSim_FarEnd.h"
#include "CanIf_Cbk.h"

const Can_ConfigType Can_Config = {0u};

static volatile Can_ControllerStateType CanSim_State = CAN_CS_UNINIT;

void Can_Init(const Can_ConfigType* Config)
{
    (void)Config;
    CanSim_State = CAN_CS_STOPPED;
    CanSim_FarEndInit();
}

Std_ReturnType Can_SetControllerMode(uint8 Controller, Can_ControllerStateType Transition)
{
    Std_ReturnType result = E_NOT_OK;
    if ((Controller == CAN_SIM_CONTROLLER) && (CanSim_State != CAN_CS_UNINIT) && (Transition != CAN_CS_UNINIT))
    {
        CanSim_State = Transition;
        if (Transition != CAN_CS_STARTED)
        {
            CanSim_FarEndFlush();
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
        result = CanSim_FarEndWrite(PduInfo);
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

void CanSim_Confirm(PduIdType swPduHandle)
{
    CanIf_TxConfirmation(swPduHandle);
}

Std_ReturnType CanSim_Receive(Can_IdType id, const uint8* data, uint8 length)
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
