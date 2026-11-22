/* SPDX-License-Identifier: Apache-2.0 */
/*
 * The CAN driver API (AUTOSAR SWS CAN Driver) as the canif-frames Module Test
 * plays it: test.c defines these functions and records each call. One controller
 * (id 0), transmit object 0, receive object 1, as the Target Description says.
 */
#ifndef CAN_H
#define CAN_H

#include "Can_GeneralTypes.h"

Std_ReturnType Can_SetControllerMode(uint8 Controller, Can_ControllerStateType Transition);
Std_ReturnType Can_Write(Can_HwHandleType Hth, const Can_PduType* PduInfo);
Std_ReturnType Can_GetControllerErrorState(uint8 ControllerId, Can_ErrorStateType* ErrorStatePtr);
Std_ReturnType Can_GetControllerRxErrorCounter(uint8 ControllerId, uint8* RxErrorCounterPtr);
Std_ReturnType Can_GetControllerTxErrorCounter(uint8 ControllerId, uint8* TxErrorCounterPtr);

#endif /* CAN_H */
